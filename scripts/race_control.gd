# Loaded with preload() (no class_name).
extends RefCounted
## Race control: watches every kart (you and the AI) during a race and hands out Club 100 style penalties.
## Owned by DriveSession (session.control), stepped once per physics tick from DriveSession.step_input, and told about
## kart-to-kart hits by AIField.collide. Pure logic, no nodes: penalty_hud.gd draws the flags, results_screen.gd lists them.
##
## The rules come from the Club 100 rules and regulations PDF (2021 SP60 championship edition, Rule 13 flags and Rule 15
## penalties; see claude/club100_penalties.md). Club 100 has no penalty points and no bumper/nose-cone penalty: sanctions
## are warnings (black and white flag), position deductions, a stop/go (black flag) and exclusion. The game has no pit
## lane, so a stop/go becomes seconds added to the race time, and exclusions become a big time penalty.

const MODE_OFF := 0
const MODE_LENIENT := 1
const MODE_STRICT := 2
const MODE_NAMES := ["Off", "Lenient", "Club 100 strict"]

# Per mode. tl_free / contact_free = warnings before a penalty. pos_scale shrinks position penalties (min 1 place).
const RULES := {
	MODE_LENIENT: {"tl_free": 4, "tl_pos": 1, "contact_free": 99, "contact_hit": 2.0, "pos_scale": 0.5, "jump_s": 3.0,
		"block": false, "black_s": 5.0, "gain_pen": false},
	MODE_STRICT: {"tl_free": 2, "tl_pos": 2, "contact_free": 2, "contact_hit": 1.0, "pos_scale": 1.0, "jump_s": 5.0,
		"block": true, "black_s": 10.0, "gain_pen": true},
}

const OFF_MARGIN := 0.7        # kart centre this far beyond the white line = all four wheels over it (m)
const OFF_TIME := 0.25         # must stay out this long to count (s)
const BACK_ON_TIME := 1.0      # and be back on this long before it can count again
const INCIDENT_WINDOW := 2.5   # a hit is judged this long after it happened (did anyone gain a place, run wide, stop?)
const PAIR_COOLDOWN := 1.5     # one hit between two karts is one incident
const START_GRACE := 6.0      # no contact penalties in the first seconds after the lights
const BANNER_TIME := 4.5
const BLOCK_WINDOW := 6.0
const FEED_MAX := 4

var session
var mode := MODE_STRICT
var ents: Array = []                 # per kart: {id, name, colour, kart, player, s, lat, prog, ...rules state}
var by_id := {}
var by_kart := {}                    # KartPhysics instance id -> ent
var incidents: Array = []            # everything that was handed out, in order (results screen, replay links)
var open: Array = []                 # hits waiting for their verdict
var pair_cd := {}
var prev_vel := {}                   # ent id -> velocity last tick (before this tick's contacts)
var feed: Array = []                 # recent events for the HUD: {text, kind, left}
var banner := {}                     # the player's current flag: {kind, text, left}
var _acc := 0.0
var _jump_checked := false


func setup(p_session, p_mode: int) -> void:
	session = p_session
	mode = clampi(p_mode, 0, 2)
	ents.clear()
	by_id.clear()
	by_kart.clear()
	incidents.clear()
	open.clear()
	pair_cd.clear()
	prev_vel.clear()
	feed.clear()
	banner = {}
	_jump_checked = false
	_add_ent("player", "YOU", Color(1.0, 0.18, 0.12), session.kart, true)
	if session.field != null:
		for a in session.field.karts:
			_add_ent(a.id, a.display_name, a.colour, a.kart, false, a)


func _add_ent(id: String, nm: String, col: Color, kart, is_player: bool, ai = null) -> void:
	var e := {"id": id, "name": nm, "colour": col, "kart": kart, "player": is_player, "ai": ai,
		"s": 0.0, "lat": 0.0, "prog": 0.0, "finished": false,
		"off_t": 0.0, "on_t": 99.0, "tl_active": false, "tl_count": 0,
		"contact_count": 0, "gain_count": 0, "block_count": 0, "warnings": 0,
		"pos_drop": 0, "secs": 0.0,
		"b_dir": 0, "b_move": 0.0, "b_changes": 0, "b_t": 0.0, "b_prev_lat": 0.0, "b_done": false}
	ents.append(e)
	by_id[id] = e
	by_kart[kart.get_instance_id()] = e


## Rules are on in a race (not free practice or the arena) with penalties switched on.
func enabled() -> bool:
	return mode != MODE_OFF and session != null and session.race_laps > 0 and not session.arena


func rules() -> Dictionary:
	return RULES[mode] if RULES.has(mode) else RULES[MODE_LENIENT]


# ------------------------------------------------------------------ per tick

func step(dt: float) -> void:
	if session == null:
		return
	for f in feed:
		f["left"] -= dt
	while not feed.is_empty() and feed[0]["left"] <= 0.0:
		feed.pop_front()
	if not banner.is_empty():
		banner["left"] -= dt
		if banner["left"] <= 0.0:
			banner = {}
	if not enabled():
		return
	_gather()
	if session.grid_hold:
		_check_jump_start(dt)
		return
	_acc += dt
	for e in ents:
		if e["finished"]:
			continue
		_check_limits(e, dt)
	if _acc >= 0.05:   # blocking and incident verdicts need no more than 20 Hz
		_check_blocking(_acc)
		_judge_incidents()
		_acc = 0.0
	for e in ents:
		prev_vel[e["id"]] = e["kart"].velocity


func _gather() -> void:
	var L: float = session.track.length
	for e in ents:
		if e["player"]:
			e["s"] = session.track_s
			e["lat"] = session.track_lateral
			e["prog"] = session.field.player_progress if session.field != null else float(session.race_lap_count) * L + session.track_s
			e["finished"] = session.player_finish >= 0.0
		else:
			var a = e["ai"]
			e["s"] = a.track_s
			e["lat"] = a.lateral
			e["prog"] = a.progress
			e["finished"] = a.finish_time >= 0.0 or a.held


## Pressing the throttle in the last moments before the lights go out is a jump start (the kart's clutch would take it
## away). main3d keeps session.lights_remaining up to date; < 0 means there is no start sequence running.
func _check_jump_start(_dt: float) -> void:
	if _jump_checked or session.lights_remaining < 0.0:
		return
	var p: Dictionary = by_id["player"]
	var raw: Dictionary = session.raw_override
	if raw.is_empty():
		raw = session.read_raw()
	var thr := float(session.compute_input(raw, 0.0)["throttle"])
	if thr > 0.6 and session.lights_remaining < 0.4 and session.lights_remaining > 0.0:
		_jump_checked = true
		var r := rules()
		var flag := "black" if float(r["jump_s"]) >= 5.0 else "bw"
		_penalise(p, "jump_start", "7j", "Jump start", 0, float(r["jump_s"]), flag)


## Track limits: the whole kart beyond the white line. Warnings first (black and white flag), then positions (15t).
func _check_limits(e: Dictionary, dt: float) -> void:
	var k: KartPhysics = e["kart"]
	var half: float = session.track.half_at_s(e["s"])
	var off: bool = absf(float(e["lat"])) > half + OFF_MARGIN and k.speed > 4.0
	if off:
		e["off_t"] += dt
		e["on_t"] = 0.0
		if e["off_t"] >= OFF_TIME and not e["tl_active"]:
			e["tl_active"] = true
			_track_limits_offence(e)
	else:
		e["off_t"] = 0.0
		e["on_t"] += dt
		if e["on_t"] >= BACK_ON_TIME:
			e["tl_active"] = false


func _track_limits_offence(e: Dictionary) -> void:
	var r := rules()
	e["tl_count"] += 1
	if e["tl_count"] <= int(r["tl_free"]):
		e["warnings"] += 1
		_penalise(e, "track_limits", "15t", "Track limits: warning %d of %d" % [e["tl_count"], int(r["tl_free"])], 0, 0.0, "bw")
	else:
		_penalise(e, "track_limits", "15t", "Track limits", _scaled(int(r["tl_pos"])), 0.0, "bw")


func _scaled(n: int) -> int:
	return maxi(1, int(round(float(n) * float(rules()["pos_scale"])))) if n > 0 else 0


## Blocking (15m): moving across the track more than once on a straight to keep a kart behind you. A move one way and
## a move back is one change of direction; a third move is the offence. (The real penalty is exclusion: here a black
## flag and seconds, and only in strict mode.)
func _check_blocking(dt: float) -> void:
	var r := rules()
	if not bool(r["block"]):
		return
	for e in ents:
		var k: KartPhysics = e["kart"]
		var d: float = float(e["lat"]) - float(e["b_prev_lat"])
		e["b_prev_lat"] = e["lat"]
		if e["finished"] or k.speed < 12.0 or absf(k.yaw_rate) > 0.45:
			_reset_block(e)   # slow or cornering: not a straight
			continue
		if not _chased(e):
			e["b_t"] += dt
			if e["b_t"] > 1.5:
				_reset_block(e)
			continue
		e["b_t"] += dt
		var v := d / maxf(dt, 0.001)
		if absf(v) > 0.5:
			var dir := 1 if v > 0.0 else -1
			if dir == int(e["b_dir"]):
				e["b_move"] += absf(d)
			else:
				if int(e["b_dir"]) != 0 and float(e["b_move"]) >= 0.8:
					e["b_changes"] += 1
					if e["b_changes"] >= 2 and not e["b_done"]:
						e["b_done"] = true
						_blocking_offence(e)
				e["b_dir"] = dir
				e["b_move"] = absf(d)
		if e["b_t"] > BLOCK_WINDOW:
			_reset_block(e)


func _reset_block(e: Dictionary) -> void:
	e["b_dir"] = 0
	e["b_move"] = 0.0
	e["b_changes"] = 0
	e["b_t"] = 0.0
	e["b_done"] = false


## True when another kart is close behind and roughly in line (the kart being "defended" against).
func _chased(e: Dictionary) -> bool:
	var L: float = session.track.length
	for o in ents:
		if o == e or o["finished"]:
			continue
		var behind := fposmod(float(e["s"]) - float(o["s"]) + L * 0.5, L) - L * 0.5
		if behind > 1.5 and behind < 14.0 and absf(float(o["lat"]) - float(e["lat"])) < 2.6:
			return true
	return false


func _blocking_offence(e: Dictionary) -> void:
	e["block_count"] += 1
	var r := rules()
	if e["block_count"] == 1:
		e["warnings"] += 1
		_penalise(e, "blocking", "15m", "Blocking: changed direction more than once on a straight", 0, 0.0, "bw")
	else:
		_penalise(e, "blocking", "15m", "Blocking: changed direction more than once on a straight", 0, float(r["black_s"]), "black")


# ------------------------------------------------------------------ contact

## Called by AIField.collide for every hit between two karts (hit = closing speed in m/s). The kart that caused it is
## worked out from who was behind (rear-end) or who was moving into the other (side by side). The verdict comes
## INCIDENT_WINDOW later, when we can see whether it gained a place, forced the other kart wide or stopped it.
func on_contact(ka: KartPhysics, kb: KartPhysics, hit: float) -> void:
	if not enabled() or session.grid_hold:
		return
	var a = by_kart.get(ka.get_instance_id())
	var b = by_kart.get(kb.get_instance_id())
	if a == null or b == null:
		return
	var key := "%s|%s" % [a["id"], b["id"]]
	if pair_cd.get(key, 0.0) > session.race_clock:
		pair_cd[key] = session.race_clock + PAIR_COOLDOWN   # still rubbing: the same incident carries on
		for inc in open:
			if inc["key"] == key:
				inc["hit"] = maxf(inc["hit"], hit)
		return
	if hit < float(rules()["contact_hit"]):
		return
	pair_cd[key] = session.race_clock + PAIR_COOLDOWN
	if session.race_clock < START_GRACE:
		return   # the first seconds off the grid are a scramble: nobody is blamed
	var att = _at_fault(a, b)
	var rec_t := _rec_time()
	if att == null:
		_log_feed("Racing incident: %s and %s" % [a["name"], b["name"]], "info", a["player"] or b["player"])
		return
	var vic = b if att == a else a
	var fwd := Vector2.from_angle(att["kart"].heading)
	open.append({"key": key, "att": att["id"], "vic": vic["id"], "hit": hit, "due": session.race_clock + INCIDENT_WINDOW,
		"behind": float(att["prog"]) < float(vic["prog"]), "vic_off": false,
		"vic_speed": (prev_vel.get(vic["id"], Vector2.ZERO) as Vector2).length(), "rec_t": rec_t, "fwd": fwd})


func _at_fault(a: Dictionary, b: Dictionary):
	var ka: KartPhysics = a["kart"]
	var kb: KartPhysics = b["kart"]
	var fa := Vector2.from_angle(ka.heading)
	var fb := Vector2.from_angle(kb.heading)
	var along_b := (ka.position - kb.position).dot(fb)   # how far a is ahead of b, along b's heading
	var along_a := (kb.position - ka.position).dot(fa)
	if along_b > 1.0 and along_a < 0.0:
		return b
	if along_a > 1.0 and along_b < 0.0:
		return a
	var n := (kb.position - ka.position).normalized()
	var va: float = (prev_vel.get(a["id"], ka.velocity) as Vector2).dot(n)
	var vb: float = -(prev_vel.get(b["id"], kb.velocity) as Vector2).dot(n)
	if va - vb > 0.7:
		return a
	if vb - va > 0.7:
		return b
	return null


func _judge_incidents() -> void:
	var still: Array = []
	for inc in open:
		var v: Dictionary = by_id[inc["vic"]]
		var half: float = session.track.half_at_s(v["s"])
		if absf(float(v["lat"])) > half + OFF_MARGIN:
			inc["vic_off"] = true
		if session.race_clock < inc["due"]:
			still.append(inc)
			continue
		_verdict(inc)
	open = still


func _verdict(inc: Dictionary) -> void:
	var r := rules()
	var att: Dictionary = by_id[inc["att"]]
	var vic: Dictionary = by_id[inc["vic"]]
	var vk: KartPhysics = vic["kart"]
	var gained: bool = bool(inc["behind"]) and float(att["prog"]) > float(vic["prog"])
	var stopped: bool = vk.speed < 2.5 and not vic["finished"] and float(inc["vic_speed"]) > 6.0   # it was moving before the hit
	var pos := 0
	var secs := 0.0
	var art := "15i"
	var text := ""
	var flag := "bw"
	if stopped and (gained or float(inc["hit"]) > 2.5):
		pos = 6
		art = "15c"
		text = "Contact with %s, stopped them" % vic["name"]
	elif inc["vic_off"]:
		pos = 4
		art = "15b"
		text = "Forced %s off the track" % vic["name"]
	elif gained and bool(r["gain_pen"]):
		att["gain_count"] += 1
		art = "15a"
		if att["gain_count"] >= 2:
			secs = float(r["black_s"])
			flag = "black"
			text = "Contact with %s to gain a place (second offence)" % vic["name"]
		else:
			pos = 4
			text = "Contact with %s to gain a place" % vic["name"]
	else:
		att["contact_count"] += 1
		if att["contact_count"] <= int(r["contact_free"]):
			att["warnings"] += 1
			_penalise(att, "contact", "15i", "Contact with %s: warning %d of %d" % [vic["name"], att["contact_count"], int(r["contact_free"])], 0, 0.0, "bw", inc["rec_t"])
			return
		pos = 2
		text = "Repeated contact with %s" % vic["name"]
	if pos > 0 and mode == MODE_LENIENT:
		pos = _scaled(pos)
	_penalise(att, "contact", art, text, pos, secs, flag, inc["rec_t"])


# ------------------------------------------------------------------ handing out penalties

func _rec_time() -> float:
	var f: Callable = session.replay_seconds
	return float(f.call()) if f.is_valid() else -1.0


func _penalise(e: Dictionary, kind: String, art: String, text: String, pos: int, secs: float, flag: String, rec_t := -1.0) -> void:
	e["pos_drop"] += pos
	e["secs"] += secs
	var effect := ""
	if pos > 0:
		effect = "-%d place%s" % [pos, "" if pos == 1 else "s"]
	if secs > 0.0:
		effect += ("  " if effect != "" else "") + "+%.0f s" % secs
	if effect == "":
		effect = "warning"
	var lap := int(floor(float(e["prog"]) / session.track.length)) + 1
	var inc := {"id": e["id"], "name": e["name"], "player": e["player"], "kind": kind, "article": art, "text": text,
		"pos": pos, "secs": secs, "effect": effect, "flag": flag, "t": session.race_clock, "lap": lap,
		"rec_t": rec_t if rec_t >= 0.0 else _rec_time()}
	incidents.append(inc)
	var label := "%s: %s (%s)" % [e["name"], text, effect]
	_log_feed(label, flag, true)
	if e["player"]:
		banner = {"kind": flag, "text": text, "effect": effect, "left": BANNER_TIME}


func _log_feed(text: String, kind: String, show: bool) -> void:
	if not show:
		return
	feed.append({"text": text, "kind": kind, "left": 6.0})
	while feed.size() > FEED_MAX:
		feed.pop_front()


# ------------------------------------------------------------------ for the results and the HUD

## What this kart has been handed so far: {pos, secs, warnings, count}.
func summary(id: String) -> Dictionary:
	var e = by_id.get(id)
	if e == null:
		return {"pos": 0, "secs": 0.0, "warnings": 0, "count": 0}
	var n := 0
	for inc in incidents:
		if inc["id"] == id:
			n += 1
	return {"pos": int(e["pos_drop"]), "secs": float(e["secs"]), "warnings": int(e["warnings"]), "count": n}


## Short text for the player's HUD strip: warnings and penalties so far ("" when clean).
func player_status() -> String:
	if not enabled():
		return ""
	var e: Dictionary = by_id["player"]
	var r := rules()
	var parts: Array = []
	if int(e["tl_count"]) > 0:
		parts.append("LIMITS %d/%d" % [mini(int(e["tl_count"]), int(r["tl_free"])), int(r["tl_free"])])
	if int(r["contact_free"]) < 99 and int(e["contact_count"]) > 0:
		parts.append("CONTACT %d/%d" % [mini(int(e["contact_count"]), int(r["contact_free"])), int(r["contact_free"])])
	if int(e["pos_drop"]) > 0:
		parts.append("-%d PLACES" % int(e["pos_drop"]))
	if float(e["secs"]) > 0.0:
		parts.append("+%.0f s" % float(e["secs"]))
	return "   ".join(parts)

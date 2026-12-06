# Loaded with preload() (no class_name).
extends RefCounted
## The AI grid: builds the opponents for a track, steps them with the player, handles kart-to-kart contact, and
## ranks everyone. Owned by DriveSession (session.field). No nodes: main3d's AIVisuals draws it.

const AIKart := preload("res://scripts/ai_kart.gd")
const RacingLine := preload("res://scripts/racing_line.gd")

const MAX_AI := 11
# (slowest, fastest) fraction of the planned speed across the field, per difficulty.
const LEVELS := [[0.80, 0.90], [0.88, 0.95], [0.93, 0.985], [0.965, 1.0]]
const LEVEL_NAMES := ["Rookie", "Club", "Fast", "Pro"]
const NAMES := ["Alfie B", "Maya T", "Leo H", "Ruby S", "Finn D", "Isla M", "Noah W", "Evie C", "Theo R", "Lola P", "Jude K"]
const COLOURS := [Color(0.10, 0.38, 0.95), Color(1.0, 0.78, 0.05), Color(0.1, 0.72, 0.28), Color(1.0, 0.46, 0.05),
	Color(0.62, 0.2, 0.85), Color(0.1, 0.8, 0.85), Color(0.95, 0.35, 0.65), Color(0.6, 0.85, 0.1),
	Color(0.9, 0.9, 0.9), Color(0.55, 0.32, 0.15), Color(0.45, 0.55, 0.65)]
const TOW_MAX := 0.22               # most drag a kart can lose in the tow (ESTIMATE, see KartPhysics.draft)
const START_NAMES := ["Front", "Middle", "Back"]

# Contact: each kart is two circles (nose end and tail end). Karts have bumpers and bounce off each other.
const R := 0.62
const OFF := 0.33
const RESTITUTION := 0.3
const FRICTION := 0.25

var session
var track: TrackData
var line
var tab := {}
var karts: Array = []          # AIKart
var count := 0
var level := 1
var player_slot := 0
var released := false
var player_progress := 0.0
var player_prev_s := 0.0
var contacts := 0              # kart-to-kart hits so far (HUD and tests)
var last_hit := 0.0            # strength of the latest hit, m/s of closing speed
var snap: Array = []
var _seed := 1
const Weather := preload("res://scripts/weather.gd")
var weather = null             # session.weather
var plan_grip := 1.0           # weather grip on the racing line that the speed plan was built for
var plan_compound := 0


func active() -> bool:
	return not karts.is_empty()


## (Re)builds the grid for the session's current track. count 0 = no opponents.
func setup(p_session, p_count: int, p_level: int, p_start: int, seed_ := 0) -> bool:
	session = p_session
	track = session.track
	karts.clear()
	snap.clear()
	count = clampi(p_count, 0, MAX_AI)
	level = clampi(p_level, 0, LEVELS.size() - 1)
	if count == 0 or session.arena:
		count = 0
		return false
	line = RacingLine.new()
	if not line.setup(track, session.TRACK_PATHS[session.track_index]):
		count = 0
		return false
	tab = build_table(track, line)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_ if seed_ != 0 else Time.get_ticks_usec()
	var total := count + 1
	player_slot = [0, total / 2, total - 1][clampi(p_start, 0, 2)]
	var lo: float = LEVELS[level][0]
	var hi: float = LEVELS[level][1]
	var names := NAMES.duplicate()
	var cols := COLOURS.duplicate()
	var order := []   # indices 0..count-1, grid order = pace with some qualifying noise
	var skills := []
	for k in count:
		skills.append(lerpf(hi, lo, float(k) / maxf(count - 1, 1)) + rng.randf_range(-0.01, 0.01))
	for k in count:
		order.append([float(k) + rng.randf_range(-1.2, 1.2), k])
	order.sort_custom(func(a, b): return a[0] < b[0])
	var slot := 0
	for e in order:
		if slot == player_slot:
			slot += 1
		var k: int = e[1]
		var a = AIKart.new()
		a.rng.seed = rng.randi()
		a.id = "ai%d" % k
		a.display_name = names[k % names.size()]
		a.colour_idx = k
		a.colour = cols[k % cols.size()]
		a.skill = skills[k]
		a.line_pref = rng.randf_range(-0.7, 0.7)
		a.aggression = rng.randf_range(0.2, 0.95)
		a.consistency = clampf(0.82 + 0.17 * (skills[k] - 0.8) / 0.2 + rng.randf_range(-0.05, 0.05), 0.7, 0.995)
		a.reaction = rng.randf_range(0.05, 0.35)
		a.setup(line, tab, session.kart.preset_name, session.arcade_handling, session.kart.profile_id)
		a.set_meta("slot", slot)
		karts.append(a)
		slot += 1
	line.build_plan(karts[0].kart, 1.0)
	place_all()
	apply_weather(session.weather)
	return true


## Season mode: puts the karts on the grid in this order of ids ("player", "ai3", ...), pole first. Ids not listed go last.
func apply_grid(order: Array) -> void:
	var all: Array = ["player"]
	for a in karts:
		all.append(a.id)
	var full: Array = []
	for id in order:
		if id in all and not (id in full):
			full.append(id)
	for id in all:
		if not (id in full):
			full.append(id)
	for i in full.size():
		if full[i] == "player":
			player_slot = i
		else:
			for a in karts:
				if a.id == full[i]:
					a.set_meta("slot", i)
	place_all()


## Re-plans the speeds after the handling preset or the look changed.
func replan() -> void:
	if karts.is_empty():
		return
	for a in karts:
		a.kart.apply_preset(session.kart.preset_name)
		var Style = load("res://scripts/style.gd")
		Style.apply_handling(a.kart, session.arcade_handling)
	_plan()


## Fits the right tyres for the conditions and plans speeds for the grip on the line. Called at every restart and track change.
func apply_weather(w) -> void:
	weather = w
	if karts.is_empty():
		return
	plan_compound = w.best_compound() if w != null else 0
	for a in karts:
		a.weather = w
		a.set_compound(plan_compound)
	plan_grip = -1.0
	_plan()


## Builds the speed plan for the grip the field finds on the racing line. The drivers take a little off in the wet (they
## have no data on how much grip is left) and re-plan as the track dries.
func _plan() -> void:
	var g := 1.0
	var pace := 1.0
	if weather != null:
		var mid: float = weather.local_w(0.0, 4.0)   # the middle of the track: where the line runs
		g = Weather.grip(plan_compound, mid)
		pace = 1.0 - 0.03 * clampf(mid, 0.0, 1.0)
	plan_grip = g
	line.build_plan(karts[0].kart, pace, g)


## Called each tick: as the track dries the AI re-plans (and swaps to slicks once it is dry enough: a pit stop is not modelled).
func _weather_tick() -> void:
	if weather == null or weather.mode == 0 or weather.mode == 2:
		return
	var swap: bool = plan_compound == 1 and weather.mode == 3 and weather.wetness < 0.22
	var mid: float = weather.local_w(0.0, 4.0)
	var g: float = Weather.grip(plan_compound, mid)
	if swap:
		plan_compound = 0
		for a in karts:
			a.set_compound(0)
		_plan()
	elif absf(g - plan_grip) > 0.03:
		_plan()


## Grid slot k: two columns, staggered, 7.5 m between rows (the painted slots in main3d._build_grid).
## Returns {pos, heading, s}.
func grid_slot(k: int) -> Dictionary:
	var s0 := -(6.0 + 7.5 * float(k / 2) + (3.75 if k % 2 == 1 else 0.0))
	var s := fposmod(s0, track.length)
	var half := track.half_at_s(s)
	var lat := (-1.0 if k % 2 == 0 else 1.0) * half * 0.42
	var p := track.point_at(s)
	var tg := (track.point_at(s + 0.5) - track.point_at(s - 0.5)).normalized()
	return {"pos": p + tg.rotated(PI * 0.5) * lat, "heading": tg.angle(), "s": s, "s0": s0}


func place_all() -> void:
	released = false
	contacts = 0
	for a in karts:
		var g := grid_slot(int(a.get_meta("slot")))
		a.place(g["pos"], g["heading"], g["s"], g["s0"])
	var pg := grid_slot(player_slot)
	player_progress = pg["s0"]
	player_prev_s = pg["s"]


## Where the player starts when there are opponents (the session calls this from reset()).
func player_start() -> Dictionary:
	return grid_slot(player_slot)


func release() -> void:
	released = true
	for a in karts:
		a.release()


## Shared lookup along the racing line: track distance, offset from the centreline, tarmac half width, height, slope.
static func build_table(trk: TrackData, ln) -> Dictionary:
	var n: int = ln.pts.size()
	var ts := PackedFloat32Array()
	var lat := PackedFloat32Array()
	var half := PackedFloat32Array()
	var y := PackedFloat32Array()
	var sl := PackedFloat32Array()
	ts.resize(n)
	lat.resize(n)
	half.resize(n)
	y.resize(n)
	sl.resize(n)
	var m := trk.points.size()
	var hint: int = trk.query(ln.pts[0])["seg"]
	var has_elev := trk.has_elevation()
	for i in n:
		var p: Vector2 = ln.pts[i]
		var best := INF
		var bj := hint
		var bt := 0.0
		var bside := 1.0
		for w in range(-30, 31):
			var j := (hint + w + m) % m
			var a: Vector2 = trk.points[j]
			var ab: Vector2 = trk.points[(j + 1) % m] - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-9), 0.0, 1.0)
			var d := p - (a + ab * t)
			var d2 := d.length_squared()
			if d2 < best:
				best = d2
				bj = j
				bt = t
				bside = signf(ab.cross(d))
		hint = bj
		ts[i] = trk.cum[bj] + bt * trk.seg_len[bj]
		lat[i] = bside * sqrt(best)
		half[i] = trk.half_at_s(ts[i]) if trk.half_widths.size() > 0 else trk.width * 0.5
		if has_elev:
			y[i] = _height(trk, ts[i])
			sl[i] = (_height(trk, ts[i] + 2.0) - _height(trk, ts[i] - 2.0)) / 4.0
	return {"n": n, "ts": ts, "lat": lat, "half": half, "y": y, "slope": sl, "length": trk.length}


static func _height(trk: TrackData, s: float) -> float:
	var m := trk.points.size()
	s = fposmod(s, trk.length)
	var i := clampi(trk.cum.bsearch(s) - 1, 0, m - 1)
	return lerpf(trk.elevation[i], trk.elevation[(i + 1) % m], clampf((s - trk.cum[i]) / maxf(trk.seg_len[i], 0.0001), 0.0, 1.0))


## One tick, called after the player's kart has stepped.
func step(dt: float) -> void:
	if karts.is_empty():
		return
	_weather_tick()
	_update_player()
	_snapshot()
	_update_drafts(dt)
	for a in karts:
		a.player_gap = player_progress - a.progress
		a.step(dt, snap)
		var n := int(floor(a.progress / track.length))
		if n > a.laps_done and not a.held:
			var lt: float = session.race_clock - a.lap_start
			if a.laps_done >= 0 and (a.best_lap < 0.0 or lt < a.best_lap):
				a.best_lap = lt   # (the first crossing from the grid starts lap 1, it is not a lap)
			a.lap_start = session.race_clock
			a.laps_done = n
			if session.race_laps > 0 and n >= session.race_laps and a.finish_time < 0.0:
				a.finish_time = session.race_clock
	_collide_all()


## Slipstream (tow) of kart `b` (ahead) on kart `a` (behind), as the fraction of air drag `a` loses: 0 beyond about 9 m, more
## than 1.3 m off line, or when the leader is slow. Pure function of the two karts, so it is easy to test.
static func tow(a: KartPhysics, b: KartPhysics) -> float:
	if a.speed < 8.0 or b.speed < 8.0:
		return 0.0
	var fa := Vector2.from_angle(a.heading)
	var d := b.position - a.position
	var ahead := d.dot(fa)
	if ahead <= 0.0:
		return 0.0
	var lat := absf(d.dot(fa.rotated(PI * 0.5)))
	if Vector2.from_angle(b.heading).dot(fa) < 0.8:
		return 0.0
	var gap := ahead - 1.85          # nose to tail: the kart is about 1.85 m long
	var along := 1.0 - smoothstep(1.0, 9.0, gap)
	var side := 1.0 - smoothstep(0.55, 1.3, lat)
	return TOW_MAX * along * side


func _update_drafts(dt: float) -> void:
	var ks := _all_karts()
	var k := 1.0 - exp(-dt / 0.25)   # the tow builds and dies away over a fraction of a second
	for i in ks.size():
		var a: KartPhysics = ks[i]
		var best := 0.0
		if not session.grid_hold:
			for j in ks.size():
				if j == i:
					continue
				var b: KartPhysics = ks[j]
				if a.position.distance_squared_to(b.position) < 150.0:
					best = maxf(best, tow(a, b))
		a.draft += (best - a.draft) * k


func _update_player() -> void:
	var k: KartPhysics = session.kart
	var d: float = session.track_s - player_prev_s
	var L := track.length
	if d > L * 0.5:
		d -= L
	elif d < -L * 0.5:
		d += L
	if released:
		player_progress += d
	else:
		player_progress = float(grid_slot(player_slot)["s0"])
	player_prev_s = session.track_s


func _snapshot() -> void:
	if snap.size() != karts.size() + 1:
		snap.clear()
		for i in karts.size() + 1:
			snap.append({"id": "", "pos": Vector2.ZERO, "s": 0.0, "lat": 0.0, "speed": 0.0})
	var k: KartPhysics = session.kart
	var e: Dictionary = snap[0]
	e["id"] = "player"
	e["pos"] = k.position
	e["s"] = session.track_s
	e["lat"] = session.track_lateral
	e["speed"] = k.speed
	for i in karts.size():
		var a = karts[i]
		var d: Dictionary = snap[i + 1]
		d["id"] = a.id
		d["pos"] = a.kart.position
		d["s"] = a.track_s
		d["lat"] = a.lateral
		d["speed"] = a.kart.speed


func _all_karts() -> Array:
	var out: Array = [session.kart]
	for a in karts:
		out.append(a.kart)
	return out


func _collide_all() -> void:
	var ks := _all_karts()
	var n := ks.size()
	for i in n:
		var a: KartPhysics = ks[i]
		for j in range(i + 1, n):
			var b: KartPhysics = ks[j]
			if a.position.distance_squared_to(b.position) > 7.0:
				continue
			collide(a, b)


## Contact between two karts (positions, velocities and yaw rates change). Returns the closing speed, 0 if no hit.
func collide(a: KartPhysics, b: KartPhysics) -> float:
	var fa := Vector2.from_angle(a.heading)
	var fb := Vector2.from_angle(b.heading)
	var ia := a.mass * a.yaw_gyration * a.yaw_gyration * 1.6
	var ib := b.mass * b.yaw_gyration * b.yaw_gyration * 1.6
	var hit := 0.0
	for ca in [OFF, -OFF]:
		for cb in [OFF, -OFF]:
			var pa := a.position + fa * float(ca)
			var pb := b.position + fb * float(cb)
			var dv := pb - pa
			var dist := dv.length()
			if dist >= 2.0 * R:
				continue
			var n := dv / dist if dist > 0.001 else Vector2.RIGHT
			var pen := 2.0 * R - dist
			var cp := pa + n * R
			var ra := cp - a.position
			var rb := cp - b.position
			var va := a.velocity + Vector2(-a.yaw_rate * ra.y, a.yaw_rate * ra.x)
			var vb := b.velocity + Vector2(-b.yaw_rate * rb.y, b.yaw_rate * rb.x)
			var vrel := vb - va
			var vn := vrel.dot(n)
			# Push them apart (a bit at a time, so a kart is never thrown across the track)
			var push := minf(pen * 0.6, 0.15)
			a.position -= n * push * 0.5
			b.position += n * push * 0.5
			if vn >= 0.0:
				continue
			var rac := ra.x * n.y - ra.y * n.x
			var rbc := rb.x * n.y - rb.y * n.x
			var denom := 1.0 / a.mass + 1.0 / b.mass + rac * rac / ia + rbc * rbc / ib
			var j := -(1.0 + RESTITUTION) * vn / denom
			var imp := n * j
			a.velocity -= imp / a.mass
			b.velocity += imp / b.mass
			a.yaw_rate -= (ra.x * imp.y - ra.y * imp.x) / ia
			b.yaw_rate += (rb.x * imp.y - rb.y * imp.x) / ib
			# Rubbing: friction along the contact
			var tg := Vector2(-n.y, n.x)
			var vt := vrel.dot(tg)
			var rat := ra.x * tg.y - ra.y * tg.x
			var rbt := rb.x * tg.y - rb.y * tg.x
			var denom_t := 1.0 / a.mass + 1.0 / b.mass + rat * rat / ia + rbt * rbt / ib
			var jt := clampf(-vt / denom_t, -FRICTION * j, FRICTION * j)
			var impt := tg * jt
			a.velocity -= impt / a.mass
			b.velocity += impt / b.mass
			a.yaw_rate -= (ra.x * impt.y - ra.y * impt.x) / ia
			b.yaw_rate += (rb.x * impt.y - rb.y * impt.x) / ib
			hit = maxf(hit, -vn)
	a.yaw_rate = clampf(a.yaw_rate, -7.0, 7.0)
	b.yaw_rate = clampf(b.yaw_rate, -7.0, 7.0)
	if hit > 0.3:
		contacts += 1
		last_hit = hit
		if session != null and session.control != null:
			session.control.on_contact(a, b, hit)
	return hit


## Everyone ranked by distance covered, leader first. Each entry: {id, name, colour, progress, speed, player, lap, pos, gap_ahead}.
## gap_ahead is the time gap in seconds to the kart in front (0 for the leader).
func standings() -> Array:
	var list: Array = [{"id": "player", "name": "YOU", "colour": Color(1.0, 0.18, 0.12), "progress": player_progress,
		"speed": session.kart.speed, "player": true}]
	for a in karts:
		list.append({"id": a.id, "name": a.display_name, "colour": a.colour, "progress": a.progress,
			"speed": a.kart.speed, "player": false})
	list.sort_custom(func(x, y): return x["progress"] > y["progress"])
	for i in list.size():
		var e: Dictionary = list[i]
		e["pos"] = i + 1
		e["lap"] = maxi(1, int(floor(float(e["progress"]) / track.length)) + 1)
		e["gap_ahead"] = 0.0 if i == 0 else (float(list[i - 1]["progress"]) - float(e["progress"])) / maxf(float(e["speed"]), 8.0)
	return list


func player_position() -> int:
	for e in standings():
		if e["player"]:
			return e["pos"]
	return 1

extends Node
## Game sound effects: everything that is not the engine, tyres or wind. It watches the game's state each frame and plays
## the right sound from scripts/sfx.gd (built in code, no files):
##   kart-to-kart bumps and side rubs, tyre-wall / concrete / barrier hits, kerb strikes, start-light beeps, marshal flags,
##   the chequered flag with a crowd cheer, crowd and PA near the start line, pit-area noise, wet-weather rain and tyre spray,
##   the indoor venue's reverb and the replay camera's distant, softer mix.
## Hooks for other threads: `wetness` (0..1, the weather thread sets it), play(name, ...) for any one-shot,
## and `ui(name)` (static) for menu sounds.
## Use: add as a child of the 3D game, set `game`, call update(delta) every frame. Tests call the pure functions directly.

const Sfx := preload("res://scripts/sfx.gd")
const IndoorVenue := preload("res://scripts/indoor_venue.gd")

const POOL := 10
const CROWD_RANGE := 140.0         # m from the start line inside which the crowd and PA are heard
const RUB_DIST := 1.35             # m between kart centres under which bumpers and side pods rub
const BED_DB := [["crowd", -22.0], ["pit", -24.0], ["rain", -20.0], ["spray", -20.0], ["kart_rub", -14.0]]

var game = null
var volume := 1.0                  # 0..1 mix slider
var muted := false
var wetness := 0.0                 # 0 dry .. 1 pouring; set by the weather
var start_beeps := true

var _pool: Array[AudioStreamPlayer3D] = []
var _flat: Array[AudioStreamPlayer] = []
var _beds := {}
var _contacts := 0
var _impact_serial := -1
var _kerb_serial := -1
var _lit := 0
var _was_counting := false
var _banner_key := ""
var _finish_done := false
var _pa_t := 6.0
var _reverb: AudioEffectReverb = null
var _lpf: AudioEffectLowPassFilter = null
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	for i in POOL:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 6.0
		p.max_distance = 220.0
		add_child(p)
		_pool.append(p)
		var f := AudioStreamPlayer.new()
		add_child(f)
		_flat.append(f)
	for b in BED_DB:
		var pl := AudioStreamPlayer.new()
		pl.stream = Sfx.wav(b[0])
		pl.volume_db = -80.0
		add_child(pl)
		pl.play()
		_beds[b[0]] = pl


func _exit_tree() -> void:
	_set_master_fx(false, false)


## One-shot. `pos` null = not positional (menu, flags, beeps). `db` is relative loudness.
func play(name: String, db := 0.0, pos = null, opts := {}) -> void:
	if muted:
		return
	var pl = null
	if pos != null:
		for p in _pool:
			if not p.playing:
				pl = p
				break
		if pl == null:
			return
		pl.global_position = pos
	else:
		for p in _flat:
			if not p.playing:
				pl = p
				break
		if pl == null:
			return
	pl.stream = Sfx.wav(name, opts)
	pl.volume_db = db + linear_to_db(maxf(volume, 0.0001)) - 3.0
	pl.play()


## Menu click sounds from anywhere: GameSfx.ui(tree, "ui_move"). A single shared player lives under the scene root.
static func ui(tree: SceneTree, name: String) -> void:
	if tree == null:
		return
	var root := tree.root
	var pl := root.get_node_or_null("UiSfxPlayer") as AudioStreamPlayer
	if pl == null:
		pl = AudioStreamPlayer.new()
		pl.name = "UiSfxPlayer"
		root.add_child(pl)
	pl.stream = Sfx.wav(name)
	pl.volume_db = -6.0
	pl.play()


func _p3(v: Vector2, y := 0.0) -> Vector3:
	return Vector3(v.x, y, v.y)


func update(delta: float) -> void:
	if game == null or game.session == null:
		return
	var s = game.session
	var k: KartPhysics = s.kart
	var ppos := _p3(k.position, 0.0)
	# --- start lights: a beep per light, a high tone as they go out
	if start_beeps:
		var lc: float = game.lights_clock
		if lc >= 0.0:
			var lit := 0 if lc >= game.lights_out_at else clampi(int(lc / 0.8), 0, 5)
			if lit > _lit and lit <= 5:
				play("beep_light", -4.0)
			if lc >= game.lights_out_at and _was_counting:
				play("beep_go", -2.0)
			_lit = lit
			_was_counting = lc < game.lights_out_at
		else:
			if _was_counting:
				play("beep_go", -2.0)
			_lit = 0
			_was_counting = false
	# --- kart-to-kart contact and rubbing
	var rub := 0.0
	var f = s.field
	if f != null:
		if f.contacts != _contacts:
			if f.contacts > _contacts:
				var near := _nearest_ai(k.position, f)
				play("kart_bump", 0.0, _p3(near[0].position if near[0] != null else k.position), {"strength": clampf(f.last_hit / 5.0, 0.25, 1.0)})
			_contacts = f.contacts
		var nd := _nearest_ai(k.position, f)
		if nd[0] != null and nd[1] < RUB_DIST:
			var rel: Vector2 = (nd[0].velocity - k.velocity)
			rub = clampf((RUB_DIST - nd[1]) / 0.4, 0.0, 1.0) * clampf(rel.length() / 3.0, 0.0, 1.0) * clampf(k.speed / 3.0, 0.0, 1.0)
	# --- walls and kerbs
	if _impact_serial < 0:
		_impact_serial = s.impact_serial
		_kerb_serial = s.kerb_hit_serial
	if s.impact_serial != _impact_serial:
		_impact_serial = s.impact_serial
		var st := clampf(s.last_impact / 14.0, 0.2, 1.0)
		var indoor: bool = IndoorVenue.is_indoor(s.track)
		if s.last_impact_hard:
			play("barrier" if indoor else "concrete", 0.0, ppos + Vector3(0, 0.3, 0), {"strength": st})
			if st > 0.6 and not indoor:
				play("fence", -8.0, ppos + Vector3(0, 1.0, 0), {"strength": st})
		else:
			play("tyre_wall", 0.0, ppos + Vector3(0, 0.3, 0), {"strength": st})
	if s.kerb_hit_serial != _kerb_serial:
		_kerb_serial = s.kerb_hit_serial
		play("kerb_clack", -4.0, ppos, {"strength": clampf(s.kerb_hit_strength / 0.6, 0.2, 1.0)})
	# --- flags and the chequered flag
	var c = s.control
	if c != null:
		var key := ""
		if not c.banner.is_empty():
			key = "%s|%s" % [c.banner.get("kind", ""), c.banner.get("text", "")]
		if key != _banner_key:
			if key != "":
				play("flag_flap", -2.0)
			_banner_key = key
	if s.player_finish >= 0.0 and not _finish_done:
		_finish_done = true
		play("chequered", -2.0)
	elif s.player_finish < 0.0:
		_finish_done = false
	# --- crowd, PA and pit area near the start line
	var d_line := 1e9
	if s.track.points.size() > 0:
		d_line = k.position.distance_to(s.track.points[0])
	var near_line := clampf(1.0 - d_line / CROWD_RANGE, 0.0, 1.0)
	var indoor_now: bool = IndoorVenue.is_indoor(s.track)
	_bed("crowd", near_line * (0.4 if indoor_now else 1.0))
	_bed("pit", near_line * 0.8 * near_line)
	_pa_t -= delta
	if _pa_t <= 0.0:
		_pa_t = _rng.randf_range(18.0, 40.0)
		if near_line > 0.1:
			play("pa_phrase", -22.0 + 12.0 * near_line, null, {"seed": _rng.randi_range(1, 6)})
	# --- wet weather
	_bed("rain", wetness * (0.3 if indoor_now else 1.0))
	_bed("spray", wetness * clampf(k.speed / 20.0, 0.0, 1.0))
	_bed("kart_rub", rub)
	# --- venue and replay mix
	var in_replay: bool = game.replay != null and game.replay.active
	_set_master_fx(indoor_now, in_replay)


## Sets a looping bed's level from 0..1 (silent at 0).
func _bed(name: String, level: float) -> void:
	var pl: AudioStreamPlayer = _beds.get(name)
	if pl == null:
		return
	var base := -24.0
	for b in BED_DB:
		if b[0] == name:
			base = b[1]
	var target := -80.0 if (level < 0.01 or muted) else base + linear_to_db(clampf(level, 0.01, 1.0)) + linear_to_db(maxf(volume, 0.0001))
	pl.volume_db = lerpf(pl.volume_db, target, 0.15)


## Indoor venues get a hall reverb; the replay camera is a bit duller (heard from the trackside).
func _set_master_fx(indoor: bool, replay: bool) -> void:
	if _reverb == null and indoor:
		_reverb = AudioEffectReverb.new()
		_reverb.room_size = 0.55
		_reverb.damping = 0.5
		_reverb.wet = 0.22
		_reverb.dry = 0.85
		AudioServer.add_bus_effect(0, _reverb)
	elif _reverb != null and not indoor:
		_remove_fx(_reverb)
		_reverb = null
	if _lpf == null and replay:
		_lpf = AudioEffectLowPassFilter.new()
		_lpf.cutoff_hz = 5500.0
		AudioServer.add_bus_effect(0, _lpf)
	elif _lpf != null and not replay:
		_remove_fx(_lpf)
		_lpf = null


func _remove_fx(fx: AudioEffect) -> void:
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) == fx:
			AudioServer.remove_bus_effect(0, i)
			return


## Nearest AI kart to `pos`: [KartPhysics or null, distance].
func _nearest_ai(pos: Vector2, f) -> Array:
	var best = null
	var bd := 1e9
	for a in f.karts:
		var d: float = (a.kart.position - pos).length()
		if d < bd:
			bd = d
			best = a.kart
	return [best, bd]

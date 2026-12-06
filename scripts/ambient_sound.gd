extends Node
## Wind, drivetrain whine and the clutch "clunk", synthesised like the engine and tyre sounds (no sample files).
##   - wind: rushing noise past the helmet that grows with speed (about speed^1.5), with slow gusts. Quiet in the chase view.
##   - drivetrain: a faint chain / sprocket whine whose pitch follows road speed.
##   - clutch clunk: a short low thud when the centrifugal clutch bites as the revs climb through 4,000 rpm,
##     only when the throttle is open.
## Use: add as a child, call update(kart, view) every frame. For tests call render() directly: no audio device needed.

const MIX_RATE := 22050.0
const BUFFER_LENGTH := 0.12
const WIND_LEVEL := 0.30
const WHINE_LEVEL := 0.012
const WHINE_HZ_PER_MS := 22.0      # chain whine pitch: Hz per m/s of road speed
const CLUNK_LEVEL := 0.6
const TUCK_WIND_CUT := 0.35       # head down behind the screen: wind noise drops by this much at full tuck
const DRAFT_LEVEL := 0.18         # buffeting in another kart's slipstream (kart.draft runs 0..about 0.22)
const PASS_LEVEL := 0.35          # air thump and whoosh as another kart goes by within a few metres
const PASS_RANGE := 6.0           # metres
const ENGAGE_RPM := 4000.0         # the clutch starts to bite here (Club 100 spec)

var player := AudioStreamPlayer.new()
var playback: AudioStreamGeneratorPlayback = null
var volume := 1.0                  # level multiplier from the menu (0..1)
var muted := false

var _rng := RandomNumberGenerator.new()
var _wind := 0.0
var _lp_a := 0.0
var _lp_b := 0.0
var _gust := 0.0
var _gust_t := 0.0
var _phase := 0.0
var _clunk := 0.0
var _lp_c := 0.0
var _last_rpm := 0.0
## Set each frame by the AI karts' code (ai_visuals.gd): distance (m) to the nearest other kart and its closing speed (m/s,
## positive = coming together). Far away = 999 and 0.
var near_dist := 999.0
var near_closing := 0.0
var _draft := 0.0
var _buf_lp := 0.0
var _buf_ph := 0.0
var _pass := 0.0
var _pass_lp := 0.0
var _tuck := 0.0


func _ready() -> void:
	_rng.seed = 777
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = BUFFER_LENGTH
	player.stream = gen
	player.volume_db = -6.0
	add_child(player)
	player.play()
	playback = player.get_stream_playback() as AudioStreamGeneratorPlayback


func update(kart, view := "onboard") -> void:
	if playback == null or muted:
		return
	var n := playback.get_frames_available()
	if n <= 0:
		return
	playback.push_buffer(render(n, params_from(kart), view))


func params_from(kart) -> Dictionary:
	var p := {"speed": absf(kart.speed), "throttle": kart.throttle, "clunk": 0.0, "tuck": kart.tuck, "draft": kart.draft,
		"near": clampf(1.0 - near_dist / PASS_RANGE, 0.0, 1.0) * clampf(absf(near_closing) / 8.0 + 0.2, 0.0, 1.0)}
	# The clutch bites as the revs climb through ENGAGE_RPM with the throttle open (a standing start, or after a stall-ish crawl).
	if _last_rpm < ENGAGE_RPM and kart.rpm >= ENGAGE_RPM and kart.throttle > 0.3 and absf(kart.speed) < 8.0:
		p["clunk"] = clampf(kart.throttle, 0.3, 1.0)
	_last_rpm = kart.rpm
	return p


func render(frames: int, p: Dictionary, view := "onboard") -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(frames)
	var dt := 1.0 / MIX_RATE
	var speed: float = p.get("speed", 0.0)
	var sf := clampf(speed / 25.0, 0.0, 1.4)
	var onboard := view == "onboard"
	var tuck_t := clampf(float(p.get("tuck", 0.0)), 0.0, 1.0)
	var wind_t := pow(sf, 1.5) * WIND_LEVEL * (1.0 if onboard else 0.3) * (1.0 - TUCK_WIND_CUT * tuck_t)
	var draft_t := clampf(float(p.get("draft", 0.0)) / 0.2, 0.0, 1.0) * DRAFT_LEVEL * clampf(speed / 12.0, 0.0, 1.0) * (1.0 if onboard else 0.3)
	var pass_t := float(p.get("near", 0.0)) * PASS_LEVEL * clampf(speed / 8.0, 0.0, 1.0) * (1.0 if onboard else 0.6)
	var whine_t := clampf(speed / 10.0, 0.0, 1.0) * WHINE_LEVEL * (1.0 if onboard else 0.4)
	var hz := WHINE_HZ_PER_MS * speed
	if float(p.get("clunk", 0.0)) > 0.0:
		_clunk = float(p["clunk"])
	var k := 1.0 - exp(-dt / 0.15)
	var bright := 0.25 + 0.3 * clampf(sf, 0.0, 1.0)     # wind gets hissier as it speeds up
	for i in frames:
		_wind += (wind_t - _wind) * k
		_gust_t -= dt
		if _gust_t <= 0.0:
			_gust_t = _rng.randf_range(0.15, 0.6)
			_gust = _rng.randf_range(0.6, 1.0)
		var white := _rng.randf() * 2.0 - 1.0
		_lp_a += (white - _lp_a) * bright
		_lp_b += (_lp_a - _lp_b) * 0.5
		var s := (_lp_a - _lp_b * 0.6) * _wind * (0.6 + 0.4 * _gust) * 2.0
		if whine_t > 0.0005:
			_phase += hz * dt
			_phase -= floorf(_phase)
			s += (sin(_phase * TAU) + 0.4 * sin(_phase * TAU * 2.0)) * whine_t
		_draft += (draft_t - _draft) * k
		_pass += (pass_t - _pass) * (k * 3.0)
		if _draft > 0.002:
			# Turbulent air behind another kart: low rumble that pulses at about 8-13 Hz.
			_buf_ph += (8.0 + 5.0 * _gust) * dt
			_buf_ph -= floorf(_buf_ph)
			_buf_lp += (white - _buf_lp) * 0.04
			s += _buf_lp * (0.55 + 0.45 * sin(_buf_ph * TAU)) * _draft * 6.0
		if _pass > 0.002:
			_pass_lp += (white - _pass_lp) * 0.12
			s += (white * 0.4 + _pass_lp * 1.4) * _pass
		if _clunk > 0.002:
			_lp_c += (white - _lp_c) * 0.04
			s += (_lp_c * 4.0 + sin(_clunk * 90.0) * 0.3) * _clunk * CLUNK_LEVEL
			_clunk *= 1.0 - minf(dt * 25.0, 1.0)
		s = clampf(s * volume * 2.0, -1.0, 1.0)
		s = s / (1.0 + absf(s) * 0.5)
		out[i] = Vector2(s, s)
	return out

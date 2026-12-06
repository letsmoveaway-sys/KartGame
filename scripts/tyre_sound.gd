extends Node
## I1b: procedural tyre / surface / contact sounds, layered on top of the engine. Everything is synthesised from the
## DriveSession's state, so it always matches what the kart is doing:
##   - tyre squeal: rises with the larger of the two axles' slip beyond the grip peak (and with lateral/longitudinal load)
##   - surface bed: tarmac hiss, gravel crunch, grass swish, scaled by speed and the surface under the wheels
##   - kerb rumble: low buzz at a rate set by speed while a wheel is on a kerb (raised kerbs louder)
##   - wall impact: a thump on a tyre stack (soft, short), a crack on concrete (sharp, longer), scaled by impact speed
##   - wall scrape: filtered noise while sliding along the wall
##
## Use: add as a child of the scene, call update(session, view) every frame. For tests call render() directly: it needs
## no audio device. The levels are set by guess (no reference recording of the tyres yet), tune the constants below.

const MIX_RATE := 22050.0
const BUFFER_LENGTH := 0.12

const SQUEAL_START := 6.0          # slip angle (deg, larger of the two axles) at which squeal begins
const SQUEAL_FULL := 15.0          # ... and is at full level
const IMPACT_FULL_SPEED := 16.0    # impact speed (m/s) that gives a full-level thump
const SQUEAL_HZ_LOW := 900.0
const SQUEAL_HZ_HIGH := 1700.0
const SQUEAL_LEVEL := 0.22
const SQUEAL_TONE := 0.10          # share of pure tone in the squeal (was 0.5: sounded like a whistle); the rest is band-passed scrub noise
const SURFACE_LEVEL := [0.05, 0.05, 0.05, 0.05, 0.22, 0.12]       # bed level by surface (tarmac, kerb, raised, run-off, gravel, grass)
const SURFACE_CUT := [0.55, 0.45, 0.40, 0.45, 0.30, 0.15]         # noise brightness 0..1 (higher = brighter)
const LOCK_LEVEL := 0.30           # brake lock-up scrub: steady, bright rubber drag
const SPIN_LEVEL := 0.28           # wheelspin: lower, rougher growl that chatters at the wheel rotation rate
const RUMBLE_LEVEL := 0.35
const RUMBLE_HZ_PER_MS := 3.0      # kerb rumble rate: Hz per m/s of speed
const IMPACT_LEVEL := 0.9
const SCRAPE_LEVEL := 0.25
const ENVELOPE_TAU := 0.05         # s smoothing of levels

var player := AudioStreamPlayer.new()
var playback: AudioStreamGeneratorPlayback = null
var volume := 0.5
var muted := false

var _rng := RandomNumberGenerator.new()
var _squeal := 0.0
var _bed := 0.0
var _rumble := 0.0
var _lock := 0.0
var _spin := 0.0
var _bp3 := 0.0
var _bp4 := 0.0
var _phase_wh := 0.0
var _scrape := 0.0
var _thump := 0.0            # impact envelope
var _thump_hard := false
var _thump_gain := 0.0
var _phase_sq := 0.0
var _phase_rb := 0.0
var _lp := 0.0
var _lp_bed := 0.0
var _lp_thump := 0.0
var _bp_lo := 0.0
var _bp_hi := 0.0
var _jit := 0.0
var _last_impact_serial := 0
var _last_kerb_serial := 0
var _kerb_thump := 0.0
var _init_done := false


func _ready() -> void:
	_rng.seed = 4321
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = BUFFER_LENGTH
	player.stream = gen
	player.volume_db = -8.0
	add_child(player)
	player.play()
	playback = player.get_stream_playback() as AudioStreamGeneratorPlayback


## Call once per rendered frame with the DriveSession (kept untyped: no class_name dependency).
func update(session, view := "onboard") -> void:
	if playback == null or muted:
		return
	var n := playback.get_frames_available()
	if n <= 0:
		return
	playback.push_buffer(render(n, params_from(session), view))


## Reduces a DriveSession to the numbers the synth needs. Pure: no audio device.
func params_from(s) -> Dictionary:
	if not _init_done:
		_last_impact_serial = s.impact_serial
		_last_kerb_serial = s.kerb_hit_serial
		_init_done = true
	var p := {
		"speed": absf(s.kart.speed),
		"slip": rad_to_deg(maxf(absf(s.kart.slip_front), absf(s.kart.slip_rear))),
		"surface": s.surface_id,
		"rumble": s.rumble,
		"scrape": s.wall_scrape if s.wall_contact else 0.0,
		"spin": s.kart.wheelspin,
		"lock": s.kart.wheel_lock,
		"impact": 0.0,
		"hard": s.last_impact_hard,
		"kerb_hit": 0.0,
	}
	if s.impact_serial != _last_impact_serial:
		_last_impact_serial = s.impact_serial
		p["impact"] = clampf(s.last_impact / IMPACT_FULL_SPEED, 0.05, 1.0)
	if s.kerb_hit_serial != _last_kerb_serial:
		_last_kerb_serial = s.kerb_hit_serial
		p["kerb_hit"] = clampf(s.kerb_hit_strength / 0.6, 0.05, 1.0)
	return p


## Pure synth step: `frames` stereo frames from the parameter dictionary (see params_from). Advances the state.
func render(frames: int, p: Dictionary, view := "onboard") -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(frames)
	var dt := 1.0 / MIX_RATE
	var k := 1.0 - exp(-dt / ENVELOPE_TAU)
	var speed: float = p.get("speed", 0.0)
	var surf := clampi(int(p.get("surface", 0)), 0, 5)
	var sf := clampf(speed / 25.0, 0.0, 1.0)
	var slip: float = p.get("slip", 0.0)
	var sq_t := clampf((slip - SQUEAL_START) / (SQUEAL_FULL - SQUEAL_START), 0.0, 1.0) * clampf(speed / 6.0, 0.0, 1.0)
	var bed_t: float = SURFACE_LEVEL[surf] * (0.2 + 0.8 * sf)
	var rb_t: float = float(p.get("rumble", 0.0)) * RUMBLE_LEVEL
	var sc_t: float = clampf(float(p.get("scrape", 0.0)) / 8.0, 0.0, 1.0) * SCRAPE_LEVEL
	var lock_t: float = clampf(float(p.get("lock", 0.0)), 0.0, 1.0) * LOCK_LEVEL * clampf(speed / 4.0, 0.0, 1.0)
	var spin_t: float = clampf(float(p.get("spin", 0.0)), 0.0, 1.0) * SPIN_LEVEL
	var impact: float = p.get("impact", 0.0)
	if impact > 0.0:
		_thump = 1.0
		_thump_hard = bool(p.get("hard", false))
		_thump_gain = impact
	if float(p.get("kerb_hit", 0.0)) > 0.0:
		_kerb_thump = maxf(_kerb_thump, float(p["kerb_hit"]))
	var cut: float = SURFACE_CUT[surf]
	var chase := view != "onboard"
	var dist := 0.7 if chase else 1.0
	for i in frames:
		_squeal += (sq_t - _squeal) * k
		_bed += (bed_t - _bed) * k
		_rumble += (rb_t - _rumble) * k
		_scrape += (sc_t - _scrape) * k
		_lock += (lock_t - _lock) * k
		_spin += (spin_t - _spin) * k
		var white := _rng.randf() * 2.0 - 1.0
		var s := 0.0
		_phase_wh += (speed / 0.14 + 30.0) * dt     # wheel rotation (rad)
		_phase_wh -= floorf(_phase_wh / TAU) * TAU
		# Squeal: mostly band-passed scrub noise (rough, like rubber on tarmac) with a faint, wandering tone.
		if _squeal > 0.001:
			_bp_lo += (white - _bp_lo) * 0.30
			_bp_hi += (white - _bp_hi) * 0.06
			var band := (_bp_lo - _bp_hi) * 2.5
			_jit += (white * 0.5 - _jit) * 0.002
			var hz := lerpf(SQUEAL_HZ_LOW, SQUEAL_HZ_HIGH, clampf(sf + 0.3 * _squeal, 0.0, 1.0))
			_phase_sq += (hz * (1.0 + 0.08 * _jit + 0.03 * sin(_phase_rb * 0.7))) * dt
			_phase_sq -= floorf(_phase_sq)
			var tone := sin(_phase_sq * TAU) + 0.5 * sin(_phase_sq * TAU * 2.0 + 0.4)
			s += (tone * SQUEAL_TONE + band * (1.0 - SQUEAL_TONE)) * _squeal * SQUEAL_LEVEL
		# Brake lock-up: the rear tyres drag along the ground, a steady bright scrub with a slow shudder.
		if _lock > 0.001:
			_bp3 += (white - _bp3) * 0.35
			_bp4 += (white - _bp4) * 0.08
			var sh := 0.75 + 0.25 * sin(_phase_wh * 0.35)
			s += (_bp3 - _bp4) * 2.2 * _lock * sh
		# Wheelspin: lower, rougher growl whose loudness chatters at the wheel rotation rate (speed / wheel radius).
		if _spin > 0.001:
			_bp3 += (white - _bp3) * 0.15
			_bp4 += (white - _bp4) * 0.03
			s += (_bp3 - _bp4) * 3.0 * _spin * (0.65 + 0.35 * sin(_phase_wh))
		# Surface bed: low-passed noise whose brightness depends on the surface.
		_lp_bed += (white - _lp_bed) * cut
		s += _lp_bed * _bed
		# Kerb / gravel rumble: amplitude-modulated low noise at a speed-dependent rate.
		if _rumble > 0.001:
			_phase_rb += (RUMBLE_HZ_PER_MS * speed + 12.0) * dt
			_phase_rb -= floorf(_phase_rb)
			var am := 0.5 + 0.5 * sin(_phase_rb * TAU)
			_lp += (white - _lp) * 0.08
			s += _lp * am * _rumble * 3.0
		# Wall scrape
		if _scrape > 0.001:
			s += (_lp_bed * 0.7 + white * 0.3) * _scrape
		# Impact: thump on tyres (low, soft), crack on concrete (bright, sharp, longer).
		if _thump > 0.002:
			_lp_thump += (white - _lp_thump) * (0.5 if _thump_hard else 0.07)
			var body := sin(_thump * (60.0 if _thump_hard else 40.0)) * 0.3
			s += (_lp_thump + body) * _thump * _thump_gain * IMPACT_LEVEL
			_thump *= 1.0 - minf(dt * (14.0 if _thump_hard else 22.0), 1.0)
		if _kerb_thump > 0.002:
			s += _lp * _kerb_thump * 3.0
			_kerb_thump *= 1.0 - minf(dt * 40.0, 1.0)
		s = clampf(s * volume * 2.0 * dist, -1.0, 1.0)
		s = s / (1.0 + absf(s) * 0.5)
		out[i] = Vector2(s, s)
	return out

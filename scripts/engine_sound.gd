extends Node
## I1: procedural Rotax-style two-stroke sound. No sample files: the sound is synthesised from the kart's rpm and
## throttle with an AudioStreamGenerator, so it always matches what the engine is doing.
##
## This is "v2": the version Dan judged better. A fancier v3 (body resonances, jitter, noise bed) was tried and
## rejected (whistled at speed), so improvements from here go in small steps on top of this one.
##
## A single-cylinder two-stroke fires once per crank turn, so the pulse rate is rpm / 60 (3,000 rpm = 50 Hz,
## 14,000 rpm = 233 Hz). Each pulse is a sharp exhaust bark (harmonics plus a burst of noise).
##
## Use: add as a child, call update(kart, view) every frame (view: "onboard" or "chase"). For tests, call
## render(frames, rpm, throttle, view) directly: it needs no audio device.

const MIX_RATE := 22050.0
const BUFFER_LENGTH := 0.12        # seconds of audio buffered ahead
const MAX_FRAMES := 1500           # most audio frames synthesised in one call, so a slow frame cannot snowball

const POP_RPM_MIN := 9000.0        # lift-off crackle only happens when the engine is revving hard
const POP_CHANCE := 0.5            # chance per firing of starting a crackle burst on lift-off
const RPM_RISE := 4000.0           # rpm per second the sound's revs can climb (steady, roughly linear sweeps)
const RPM_FALL := 3500.0           # rpm per second they can fall
const RPM_TAU := 0.25              # s: the requested rpm is smoothed first, so changes in sweep rate are rounded off
const SLIP_START_RPM := 4500.0     # revs at a standing start, climbing to the clutch rpm as the kart gets up to speed
const LOAD_RATE := 10.0            # 1/s smoothing of the throttle into the tone (about 0.1 s)
const WIND := 0.05                 # wind / chain / tyre noise bed level

var player := AudioStreamPlayer.new()
var playback: AudioStreamGeneratorPlayback = null

# Synth state (kept between buffers so the sound is continuous)
var _phase := 0.0            # crank phase, 0..1
## Engine kind from the kart profile: "two_stroke" (the fitted Rotax sound), "four_stroke" (fires every second turn, so
## half the pulse rate and a duller bark) or "electric" (a motor whine that rises with revs, no exhaust).
var kind := "two_stroke"
var _tgt := 3000.0           # smoothed requested rpm
var _rpm := 3000.0           # rpm used by the synth (rate-limited)
var _load := 0.0             # smoothed throttle
var _burst := 0.0            # envelope of the current exhaust bark, 0..1
var _lift := 0.0             # lift-off crackle window (1 = just lifted, fades over about a second)
var _last_throttle := 0.0
var _pop := 0.0              # envelope of a lift-off crackle burst
var _lp1 := 0.0              # low-pass states
var _lp2 := 0.0
var _noise_lp := 0.0
var _wind_lp := 0.0
var _rng := RandomNumberGenerator.new()
var volume := 0.5            # master level 0..1
var muted := false


func _ready() -> void:
	_rng.seed = 1234
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = BUFFER_LENGTH
	player.stream = gen
	player.volume_db = -6.0
	add_child(player)
	player.play()
	playback = player.get_stream_playback() as AudioStreamGeneratorPlayback


## Call once per rendered frame. `view` is "onboard" (close, loud) or "chase" (duller, quieter).
func update(kart: KartPhysics, view: String) -> void:
	if playback == null or muted:
		return
	var n := mini(playback.get_frames_available(), MAX_FRAMES)
	if n <= 0:
		return
	kind = kart.engine_kind
	playback.push_buffer(render(n, rpm_target(kart), kart.throttle, view, kart.speed))


## The rpm the sound should chase. The physics holds the revs flat at the clutch rpm (7,000) until the wheels catch up,
## which sounds like a step. Here, while the clutch is slipping, the target instead climbs steadily from a standing-start
## rpm to the clutch rpm as the kart gains speed; above that it follows the wheels, as the physics does.
static func rpm_target(kart: KartPhysics) -> float:
	if kart.throttle > 0.02 and kart.rpm <= kart.clutch_rpm + 1.0:
		var engage_v := kart.clutch_rpm * kart.wheel_radius * TAU / (kart.overall_ratio * 60.0)   # m/s at which the wheels reach clutch rpm
		return lerpf(minf(SLIP_START_RPM, kart.clutch_rpm), kart.clutch_rpm, clampf(kart.speed / engage_v, 0.0, 1.0))
	return kart.rpm


## Pure synth step: returns `frames` stereo frames and advances the synth state. `speed` (m/s, -1 = unknown)
## scales the wind and mechanical noise bed.
## The tone settings were fitted to the audio of the Club100 onboard video (Silverstone hot lap, 1:12.1): harmonic
## levels of the firing frequency, how much energy sits in each frequency band, and how little the overall loudness
## changes over a lap (about 4 dB). Real revs on that lap run roughly 5,500 to 11,700 and change smoothly.
func render(frames: int, rpm: float, throttle: float, view: String, speed := -1.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(frames)
	var onboard := view == "onboard"
	# Onboard (microphone on the kart) is the fitted sound. Chase is the same engine heard from a few metres away:
	# duller overall, a little quieter.
	var cut := 0.18 if onboard else 0.14
	var cut2 := cut * 3.0
	var gain := 1.0 if onboard else 0.75
	var dt := 1.0 / MIX_RATE
	var wind_amt := WIND * (1.0 if speed < 0.0 else (0.35 + 0.65 * clampf(speed / 25.0, 0.0, 1.0)))
	var load_k := 1.0 - exp(-dt * LOAD_RATE)
	var rpm_k := 1.0 - exp(-dt / RPM_TAU)
	# A lift-off (throttle shut from open at high rpm) opens a window of about a second in which the pipe crackles.
	if _last_throttle > 0.4 and throttle < 0.1 and rpm > POP_RPM_MIN:
		_lift = 1.0
	_last_throttle = throttle
	for i in frames:
		# Revs rise and fall at a limited rate (a real engine cannot jump from 3,000 to 7,000 rpm instantly).
		_tgt += (rpm - _tgt) * rpm_k
		_rpm = move_toward(_rpm, _tgt, (RPM_RISE if _tgt > _rpm else RPM_FALL) * dt)
		_load += (throttle - _load) * load_k
		var f := _rpm / 60.0                        # firings per second
		if kind == "four_stroke":
			f *= 0.5
		elif kind == "electric":
			f *= 6.0                                # motor whine, a few times the shaft speed
		_phase += f * dt
		if _phase >= 1.0:
			_phase -= 1.0
			_burst = 1.0
			if _lift > 0.0 and _rpm > POP_RPM_MIN * 0.6 and _rng.randf() < POP_CHANCE * _lift:
				_pop = 1.0
		_lift = maxf(_lift - dt, 0.0)
		_burst *= 1.0 - minf(dt * (900.0 + f * 12.0), 1.0)      # bark decays faster at high rpm
		_pop *= 1.0 - minf(dt * 160.0, 1.0)
		var p := _phase * TAU
		var l := _load
		var h := sin(p) + 0.99 * sin(2.0 * p + 0.6) + (0.33 + 0.56 * l) * sin(3.0 * p + 1.1) \
			+ (0.13 + 0.43 * l) * sin(4.0 * p + 2.0) + 0.26 * sin(5.0 * p + 1.7) + 0.38 * l * sin(6.0 * p + 0.3) \
			+ 0.12 * sin(7.0 * p + 0.9) + 0.01 * sin(8.0 * p + 2.6)
		var white := _rng.randf() * 2.0 - 1.0
		_noise_lp += (white - _noise_lp) * 0.5
		var bark := _noise_lp * _burst * (0.16 + 1.06 * l)       # exhaust bark, stronger under load
		var pop := white * _pop * 0.9                            # lift-off crackle
		var hiss := white * 0.071 * (0.3 + _rpm / 14000.0)       # mechanical and intake hiss
		var raw := (h * (0.26 + 0.40 * l) + bark + pop + hiss) * 0.85 * gain
		if kind == "electric":
			raw = ((sin(p) + 0.35 * sin(2.0 * p + 0.6) + 0.12 * sin(3.0 * p)) * (0.10 + 0.14 * l) + hiss * 0.5) * 0.85 * gain
		elif kind == "four_stroke":
			raw *= 0.8
		_lp1 += (raw - _lp1) * cut
		_lp2 += (_lp1 - _lp2) * minf(cut2, 0.95)
		_wind_lp += (white - _wind_lp) * 0.71
		var s := clampf(_lp2 * 0.8 * volume * 2.0 + _wind_lp * wind_amt * volume, -1.0, 1.0)
		s = s / (1.0 + absf(s) * 0.6)                            # soft clip: a little grit at full load
		out[i] = Vector2(s, s)
	return out

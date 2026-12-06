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

# ---- Sampled engine (optional). tools/build_engine_bank.py cuts a real onboard recording into one-pulse "grains" tagged with
# rpm and on/off throttle; the engine is rebuilt at any rpm by laying grains at the right spacing (pitch-synchronous overlap-add).
# Used for the two-stroke when local_audio/engine_bank.* exists (the real recordings are not in git); otherwise the code-built
# synth below runs, so a fresh checkout still has sound.
const BANK_PATH := "res://local_audio/engine_bank"
const BANK_DELAY := 512            # samples of latency so a grain's first half can start before the pulse
const RING := 8192
static var bank_checked := false
static var bank_samples := PackedFloat32Array()
static var bank_len := PackedInt32Array()
static var bank_tl := PackedInt32Array()
static var bank_off := PackedInt32Array()
static var bank_by_class: Array = [[], []]      # per class: Array of [rpm, grain index] sorted by rpm
var use_bank := true
var _ring := PackedFloat32Array()
var _rd := 0
var _bank_lp := 0.0


static func load_bank(path := BANK_PATH) -> bool:
	bank_checked = true
	bank_by_class = [[], []]
	bank_samples = PackedFloat32Array()
	if not (FileAccess.file_exists(path + ".json") and FileAccess.file_exists(path + ".bin")):
		return false
	var meta = JSON.parse_string(FileAccess.get_file_as_string(path + ".json"))
	if typeof(meta) != TYPE_DICTIONARY:
		return false
	var f := FileAccess.open(path + ".bin", FileAccess.READ)
	bank_samples = f.get_buffer(f.get_length()).to_float32_array()
	var rows: Array = meta["grains"]
	bank_len.resize(rows.size())
	bank_tl.resize(rows.size())
	bank_off.resize(rows.size())
	for i in rows.size():
		var r: Dictionary = rows[i]
		bank_len[i] = int(r["l"])
		bank_tl[i] = int(r["tl"])
		bank_off[i] = int(r["o"])
		bank_by_class[int(r["c"])].append([float(r["r"]), i])
	for c in 2:
		bank_by_class[c].sort_custom(func(a, b): return a[0] < b[0])
	return bank_by_class[0].size() + bank_by_class[1].size() > 50


static func bank_ready() -> bool:
	if not bank_checked:
		load_bank()
	return bank_samples.size() > 0


## Picks a grain near `rpm` for the on (1) or off (0) throttle class; a little random choice among the closest avoids a machine-gun loop.
func _pick_grain(rpm: float, cls: int) -> int:
	var list: Array = bank_by_class[cls]
	if list.size() < 20:
		list = bank_by_class[1 - cls]
	var lo := 0
	var hi := list.size() - 1
	while lo < hi:
		var mid := (lo + hi) / 2
		if list[mid][0] < rpm:
			lo = mid + 1
		else:
			hi = mid
	var j := clampi(lo + _rng.randi_range(-3, 3), 0, list.size() - 1)
	return int(list[j][1])


func _render_bank(frames: int, rpm: float, throttle: float, view: String) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(frames)
	if _ring.size() != RING:
		_ring.resize(RING)
	var dt := 1.0 / MIX_RATE
	var rpm_k := 1.0 - exp(-dt / RPM_TAU)
	var load_k := 1.0 - exp(-dt * LOAD_RATE)
	var chase := view != "onboard"
	var lp_k := 0.35 if chase else 1.0
	var gain := 0.8 * volume * 2.0 * (0.8 if chase else 1.0)
	for i in frames:
		_tgt += (rpm - _tgt) * rpm_k
		_rpm = move_toward(_rpm, _tgt, (RPM_RISE if _tgt > _rpm else RPM_FALL) * dt)
		_load += (throttle - _load) * load_k
		_phase += _rpm / 60.0 * dt
		if _phase >= 1.0:
			_phase -= 1.0
			var g := _pick_grain(_rpm, 1 if _load > 0.2 else 0)
			var n := bank_len[g]
			var start := _rd + BANK_DELAY - bank_tl[g]
			var o := bank_off[g]
			for j in n:
				var ix := (start + j) & (RING - 1)
				_ring[ix] += bank_samples[o + j]
		var v := _ring[_rd]
		_ring[_rd] = 0.0
		_rd = (_rd + 1) & (RING - 1)
		_bank_lp += (v - _bank_lp) * lp_k
		var sv := clampf(_bank_lp * gain * 10.0, -1.0, 1.0)
		sv = sv / (1.0 + absf(sv) * 0.6)
		out[i] = Vector2(sv, sv)
	return out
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
	if use_bank and kind == "two_stroke" and bank_ready():
		return _render_bank(frames, rpm, throttle, view)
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

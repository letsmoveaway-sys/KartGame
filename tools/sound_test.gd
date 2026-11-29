extends SceneTree
## I1 engine sound test. Renders the synth straight to a buffer (no audio device needed) and checks it is sane:
## finite and bounded, silent-ish never, louder under load, pitch follows rpm, lift-off crackles, chase is brighter than onboard.
## Also writes engine_idle.wav / engine_full.wav / engine_lift.wav next to the project so you can listen without driving.
## Run via run_sound.bat -> sound_results.txt

const EngineSound := preload("res://scripts/engine_sound.gd")
var fails := 0
var checks := 0


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _mono(buf: PackedVector2Array) -> PackedFloat32Array:
	var m := PackedFloat32Array()
	m.resize(buf.size())
	for i in buf.size():
		m[i] = buf[i].x
	return m


func _rms(m: PackedFloat32Array, from := 0) -> float:
	var s := 0.0
	for i in range(from, m.size()):
		s += m[i] * m[i]
	return sqrt(s / maxf(m.size() - from, 1))


func _peak(m: PackedFloat32Array) -> float:
	var p := 0.0
	for v in m:
		p = maxf(p, absf(v))
	return p


func _finite(m: PackedFloat32Array) -> bool:
	for v in m:
		if is_nan(v) or is_inf(v):
			return false
	return true


## Energy of the sample-to-sample difference: a simple measure of brightness / harshness.
func _rough(m: PackedFloat32Array, from := 0) -> float:
	var s := 0.0
	for i in range(from + 1, m.size()):
		var d := m[i] - m[i - 1]
		s += d * d
	return sqrt(s / maxf(m.size() - from, 1))


func _autocorr(m: PackedFloat32Array, lag: int, from: int) -> float:
	var s := 0.0
	var e := 0.0
	for i in range(from, m.size() - lag):
		s += m[i] * m[i + lag]
		e += m[i] * m[i]
	return s / maxf(e, 1e-9)


func _best_lag(m: PackedFloat32Array, lo: int, hi: int, from: int) -> float:
	var best := -1e9
	for lag in range(lo, hi + 1):
		best = maxf(best, _autocorr(m, lag, from))
	return best


func _write_wav(path: String, m: PackedFloat32Array) -> void:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(EngineSound.MIX_RATE)
	w.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(m.size() * 2)
	for i in m.size():
		bytes.encode_s16(i * 2, int(clampf(m[i], -1.0, 1.0) * 32767.0))
	w.data = bytes
	w.save_to_wav(path)


## A synth already running at `rpm` (the sound limits how fast its revs change, so tests start it at speed).
func _synth(rpm: float, ld := 0.0):
	var s = EngineSound.new()
	s._rpm = rpm
	s._tgt = rpm
	s._load = ld
	return s


func _initialize() -> void:
	print("== engine sound test (I1) ==")
	var rate := int(EngineSound.MIX_RATE)

	# Idle: 3,000 rpm, no throttle. Full: 12,000 rpm, full throttle. Chase view first.
	var s1 = _synth(3000.0)
	var idle := _mono(s1.render(rate, 3000.0, 0.0, "onboard"))
	var s2 = _synth(12000.0, 1.0)
	var full := _mono(s2.render(rate, 12000.0, 1.0, "onboard"))
	_check("idle output is finite", _finite(idle))
	_check("full-throttle output is finite", _finite(full))
	_check("output stays within -1..1", _peak(idle) <= 1.0 and _peak(full) <= 1.0, "peaks %.2f / %.2f" % [_peak(idle), _peak(full)])
	_check("idle is audible (rms above 0.005)", _rms(idle, rate / 4) > 0.005, "rms %.4f" % _rms(idle, rate / 4))
	# The real onboard audio stays within about 4 dB over a lap, so full throttle must not be wildly louder than idle.
	var ratio := _rms(full, rate / 4) / maxf(_rms(idle, rate / 4), 1e-6)
	_check("loudness changes only moderately between idle and full throttle (0.7x to 3x)", ratio > 0.7 and ratio < 3.0, "ratio %.2f" % ratio)
	_check("full throttle is not clipping flat out", _peak(full) < 0.98, "peak %.2f" % _peak(full))

	# Pitch follows rpm: at 6,000 rpm the pulse rate is 100 Hz, so the waveform repeats every 220.5 samples.
	var s3 = _synth(6000.0, 0.6)
	var steady := _mono(s3.render(rate, 6000.0, 0.6, "onboard"))
	var from := rate / 2
	var main := _best_lag(steady, 200, 240, from)
	var half := _best_lag(steady, 100, 120, from)
	_check("waveform repeats at the firing period (6,000 rpm = 100 Hz)", main > half, "autocorr %.2f at 1 period vs %.2f at half" % [main, half])

	# Lift-off crackle: from full throttle at high rpm to closed, the next second is rougher than steady closed throttle.
	var s4 = _synth(13000.0, 1.0)
	var _warm := s4.render(rate / 2, 13000.0, 1.0, "onboard")
	var lift := _mono(s4.render(rate, 12500.0, 0.0, "onboard"))
	var s5 = _synth(12500.0, 0.0)
	var _warm2 := s5.render(rate / 2, 12500.0, 0.0, "onboard")
	var coast := _mono(s5.render(rate, 12500.0, 0.0, "onboard"))
	_check("lift-off crackle makes the next second rougher than coasting", _rough(lift) > _rough(coast) * 1.1, "%.4f vs %.4f" % [_rough(lift), _rough(coast)])
	_check("lift-off output is finite and bounded", _finite(lift) and _peak(lift) <= 1.0)

	# Chase view (heard from a few metres away) is duller than the onboard microphone at the same rpm and throttle.
	var s6 = _synth(9000.0, 0.8)
	var on := _mono(s6.render(rate, 9000.0, 0.8, "onboard"))
	var s7 = _synth(9000.0, 0.8)
	var ch := _mono(s7.render(rate, 9000.0, 0.8, "chase"))
	_check("chase view is duller than onboard", _rough(ch, rate / 4) / maxf(_rms(ch, rate / 4), 1e-6) < _rough(on, rate / 4) / maxf(_rms(on, rate / 4), 1e-6))

	# Revs cannot jump: asking for 12,000 rpm from 3,000 must take most of a second, not a few milliseconds.
	var s9 = _synth(3000.0)
	var _b := s9.render(rate / 10, 12000.0, 1.0, "onboard")
	_check("revs rise at a limited rate (0.1 s after the request they are still below 5,000)", s9._rpm < 5000.0, "%.0f rpm" % s9._rpm)

	# A long run at a changing rpm stays stable (no runaway filter state).
	var s8 = _synth(3000.0)
	var ok := true
	for i in 40:
		var b := _mono(s8.render(441, 3000.0 + 11000.0 * absf(sin(i * 0.2)), fmod(i * 0.1, 1.0), "chase"))
		if not _finite(b) or _peak(b) > 1.0:
			ok = false
	_check("stays finite and bounded through changing rpm and throttle", ok)

	_write_wav("res://engine_idle.wav", idle)
	_write_wav("res://engine_full.wav", full)
	_write_wav("res://engine_lift.wav", lift)
	print("wrote engine_idle.wav, engine_full.wav, engine_lift.wav")
	print("== done: %d checks, %d failed ==" % [checks, fails])
	quit(1 if fails > 0 else 0)

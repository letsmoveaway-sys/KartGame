extends SceneTree
## Checks every code-built sound effect (scripts/sfx.gd): finite, bounded, audible, sensible length, loops that join up,
## and the character each should have (bright vs dull, long ring vs short thump). Writes sound_clips/sfx_<name>.wav to listen to.
## Run: godot --headless --path . -s res://tools/sfx_test.gd   (run_sfx.bat)

const Sfx := preload("res://scripts/sfx.gd")
var fails := 0
var checks := 0


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _rms(d: PackedFloat32Array, a := 0, b := -1) -> float:
	if b < 0:
		b = d.size()
	var s := 0.0
	for i in range(a, b):
		s += d[i] * d[i]
	return sqrt(s / maxf(b - a, 1))


func _peak(d: PackedFloat32Array) -> float:
	var p := 0.0
	for v in d:
		p = maxf(p, absf(v))
	return p


func _bright(d: PackedFloat32Array) -> float:    # high-frequency share: rms of the first difference over rms
	var s := 0.0
	for i in range(1, d.size()):
		s += (d[i] - d[i - 1]) * (d[i] - d[i - 1])
	return sqrt(s / d.size()) / maxf(_rms(d), 1e-9)


func _initialize() -> void:
	print("== sound effects test ==")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://sound_clips"))
	var rate := float(Sfx.MIX_RATE)
	var all := {}
	for n in Sfx.names():
		var d: PackedFloat32Array = Sfx.samples(n)
		all[n] = d
		var finite := true
		for v in d:
			if is_nan(v) or is_inf(v):
				finite = false
				break
		_check("%s: finite, audible, within -1..1" % n, finite and _peak(d) > 0.05 and _peak(d) <= 1.0, "peak %.2f rms %.3f" % [_peak(d), _rms(d)])
		var sec := d.size() / rate
		var is_bed: bool = Sfx.is_loop(n)
		_check("%s: length %.2f s is sensible" % [n, sec], sec > 0.02 and sec < (8.0 if is_bed else 4.0))
		if is_bed:
			var jump := absf(d[d.size() - 1] - d[0])
			var typ := 0.0
			for i in range(1, d.size()):
				typ += (d[i] - d[i - 1]) * (d[i] - d[i - 1])
			typ = sqrt(typ / d.size())
			_check("%s: loop joins without a click" % n, jump < 5.0 * typ + 0.01, "jump %.3f, typical step %.3f" % [jump, typ])
		_write("res://sound_clips/sfx_%s.wav" % n, d)
	_check("concrete crack is brighter than a tyre-wall thump", _bright(all["concrete"]) > _bright(all["tyre_wall"]))
	_check("barrier rings on long after the hit", _rms(all["barrier"], int(0.4 * rate), int(0.6 * rate)) > 0.03 * _peak(all["barrier"]))
	_check("tyre-wall thump dies away fast compared with the barrier", _rms(all["tyre_wall"], int(0.6 * rate), int(0.8 * rate)) < _rms(all["barrier"], int(0.6 * rate), int(0.8 * rate)))
	_check("fence rattle is brighter than a kart bump", _bright(all["fence"]) > _bright(all["kart_bump"]))
	_check("harder bump is louder than a soft one", _peak(Sfx.samples("kart_bump", {"strength": 1.0})) > 1.8 * _peak(Sfx.samples("kart_bump", {"strength": 0.3})))
	_check("go tone is higher than a light beep", _zc(all["beep_go"]) > 1.5 * _zc(all["beep_light"]), "%.0f vs %.0f Hz" % [_zc(all["beep_go"]), _zc(all["beep_light"])])
	_check("light beep is near 880 Hz", absf(_zc(all["beep_light"]) - 880.0) < 60.0)
	_check("chequered flag is longer than a flag wave", all["chequered"].size() > 2 * all["flag_flap"].size())
	_check("rain hiss is brighter than the crowd", _bright(all["rain"]) > 2.0 * _bright(all["crowd"]))
	_check("pit area is mostly low frequencies (duller than rain spray)", _bright(all["pit"]) < _bright(all["spray"]))
	_check("PA phrase has speech-like pulsing (level varies a lot)", _rms(all["pa_phrase"], 0, int(0.4 * rate)) != _rms(all["pa_phrase"], int(0.8 * rate), int(1.2 * rate)))
	_check("ui move tick is short and quiet", all["ui_move"].size() < 0.06 * rate and _peak(all["ui_move"]) < 0.25)
	print("== done: %d checks, %d failed ==" % [checks, fails])
	quit(1 if fails > 0 else 0)


func _zc(d: PackedFloat32Array) -> float:     # frequency from zero crossings
	var z := 0
	for i in range(1, d.size()):
		if (d[i - 1] < 0.0) != (d[i] < 0.0):
			z += 1
	return z / 2.0 / (d.size() / float(Sfx.MIX_RATE))


func _write(path: String, m: PackedFloat32Array) -> void:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = Sfx.MIX_RATE
	w.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(m.size() * 2)
	for i in m.size():
		bytes.encode_s16(i * 2, int(clampf(m[i], -1.0, 1.0) * 32767.0))
	w.data = bytes
	w.save_to_wav(path)

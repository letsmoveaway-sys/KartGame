extends RefCounted
## Sound-effect library: every one-shot and loop the game needs besides the engine, tyres and wind, built in code (our own
## synthesis, so there is nothing to license or credit). Each function returns mono float samples at MIX_RATE; wav() wraps
## them for an AudioStreamPlayer. Results are cached by name. Seeded noise: the same sound every run.
##
## One-shots: beep_light, beep_go, kart_bump, tyre_wall, barrier, concrete, fence, kerb_clack, flag_flap, chequered, ui_*.
## Loops (loop = true): kart_rub, crowd, pit, rain, spray, pa_phrase is a one-shot.
## Review notes: sounds are checked for level, length, loop seams and rough spectrum by tools/sound_test.gd; judged by ear
## against real footage by Dan (no real recordings are bundled).

const MIX_RATE := 22050
static var _cache := {}


static func _rng(seed_: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_
	return r


## Gets (builds once) a named sound as an AudioStreamWAV. `opts` (optional) is passed to the builder, e.g. {"strength": 0.7}.
static func wav(name: String, opts := {}) -> AudioStreamWAV:
	var key := name + str(opts)
	if _cache.has(key):
		return _cache[key]
	var d: PackedFloat32Array = samples(name, opts)
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = MIX_RATE
	w.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(d.size() * 2)
	for i in d.size():
		bytes.encode_s16(i * 2, int(clampf(d[i], -1.0, 1.0) * 32767.0))
	w.data = bytes
	if is_loop(name):
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = d.size()
	_cache[key] = w
	return w


static func is_loop(name: String) -> bool:
	return name in ["kart_rub", "crowd", "pit", "rain", "spray"]


static func names() -> Array:
	return ["beep_light", "beep_go", "kart_bump", "tyre_wall", "barrier", "concrete", "fence", "kerb_clack", "flag_flap",
		"chequered", "pa_phrase", "ui_move", "ui_select", "ui_back", "ui_error", "kart_rub", "crowd", "pit", "rain", "spray"]


static func samples(name: String, opts := {}) -> PackedFloat32Array:
	var d := _build(name, opts)
	if name.begins_with("beep") or name.begins_with("ui_"):
		return d
	var st := clampf(float(opts.get("strength", 1.0)), 0.1, 1.0)
	_norm(d, 0.9 * (st if not is_loop(name) else 1.0) if name != "pa_phrase" else 0.5)
	return d


## Scales so the loudest sample is `peak`; relative levels inside the sound are kept. (Strength keeps soft hits quieter.)
static func _norm(d: PackedFloat32Array, peak: float) -> void:
	var m := 0.0
	for v in d:
		m = maxf(m, absf(v))
	if m < 1e-6:
		return
	var g := peak / m
	for i in d.size():
		d[i] *= g


static func _build(name: String, opts := {}) -> PackedFloat32Array:
	var st: float = clampf(float(opts.get("strength", 1.0)), 0.1, 1.0)
	match name:
		"beep_light": return _tone([880.0], 0.16, 0.3)
		"beep_go": return _tone([1760.0, 2640.0], 0.55, 0.3)
		"ui_move": return _tone([1500.0], 0.03, 0.16)
		"ui_select": return _concat([_tone([880.0], 0.06, 0.22), _tone([1320.0], 0.10, 0.22)])
		"ui_back": return _concat([_tone([1100.0], 0.06, 0.2), _tone([740.0], 0.10, 0.2)])
		"ui_error": return _tone([180.0, 187.0], 0.22, 0.3)
		"kart_bump": return _bump(st)
		"tyre_wall": return _tyre_wall(st)
		"barrier": return _barrier(st)
		"concrete": return _concrete(st)
		"fence": return _fence(st)
		"kerb_clack": return _kerb_clack(st)
		"flag_flap": return _flag(1.3, 0.0)
		"chequered": return _flag(3.2, 1.0)
		"pa_phrase": return _pa(int(opts.get("seed", 1)))
		"kart_rub": return _loopify(_rub(), 0.12)
		"crowd": return _loopify(_crowd(), 0.5)
		"pit": return _loopify(_pit(), 0.5)
		"rain": return _loopify(_rain(), 0.3)
		"spray": return _loopify(_spray(), 0.2)
	return PackedFloat32Array()


# ------------------------------------------------------------------ helpers

static func _n(sec: float) -> int:
	return int(sec * MIX_RATE)


static func _concat(parts: Array) -> PackedFloat32Array:
	var o := PackedFloat32Array()
	for p in parts:
		o.append_array(p)
	return o


static func _tone(freqs: Array, sec: float, level: float) -> PackedFloat32Array:
	var n := _n(sec)
	var o := PackedFloat32Array()
	o.resize(n)
	for i in n:
		var t := float(i) / MIX_RATE
		var env := minf(t / 0.004, 1.0) * minf((sec - t) / 0.01, 1.0)
		var s := 0.0
		for f in freqs:
			s += sin(TAU * f * t) / freqs.size()
		o[i] = s * env * level
	return o


## Seamless loop: the last `xf` seconds are faded into the start and cut off.
static func _loopify(d: PackedFloat32Array, xf: float) -> PackedFloat32Array:
	var k := _n(xf)
	var n := d.size() - k
	var o := PackedFloat32Array()
	o.resize(n)
	for i in n:
		o[i] = d[i]
	for i in k:
		var a := float(i) / k
		o[i] = d[i] * a + d[n + i] * (1.0 - a)
	return o


## One-pole low-pass, in place (k = 0..1, higher = brighter).
static func _lp(d: PackedFloat32Array, k: float) -> PackedFloat32Array:
	var y := 0.0
	for i in d.size():
		y += (d[i] - y) * k
		d[i] = y
	return d


static func _noise(n: int, r: RandomNumberGenerator) -> PackedFloat32Array:
	var o := PackedFloat32Array()
	o.resize(n)
	for i in n:
		o[i] = r.randf() * 2.0 - 1.0
	return o


## Adds a decaying sinusoid (a ringing mode) to `o` starting at sample `at`.
static func _ring(o: PackedFloat32Array, at: int, f: float, decay: float, amp: float) -> void:
	var n := mini(o.size() - at, _n(decay * 6.0))
	var ph := 0.0
	for i in n:
		var t := float(i) / MIX_RATE
		o[at + i] += sin(TAU * f * t + ph) * amp * exp(-t / decay)


# ------------------------------------------------------------------ collisions

## Kart-to-kart bump: plastic bumper and tube-frame knock, a low body thump and a short rattle.
static func _bump(st: float) -> PackedFloat32Array:
	var r := _rng(11)
	var o := PackedFloat32Array()
	o.resize(_n(0.45))
	var nz := _lp(_noise(o.size(), r), 0.5)
	for i in o.size():
		var t := float(i) / MIX_RATE
		o[i] += nz[i] * exp(-t / 0.012) * 0.8 * st
	_ring(o, 0, 95.0, 0.05, 0.9 * st)
	_ring(o, 0, 420.0, 0.03, 0.4 * st)
	_ring(o, 0, 780.0, 0.04, 0.25 * st)
	_ring(o, _n(0.035), 260.0, 0.05, 0.25 * st)     # second knock as the bumpers rebound
	return o


static func _tyre_wall(st: float) -> PackedFloat32Array:
	var r := _rng(21)
	var o := PackedFloat32Array()
	o.resize(_n(0.9))
	var nz := _lp(_noise(o.size(), r), 0.18)
	for i in o.size():
		var t := float(i) / MIX_RATE
		o[i] += nz[i] * (exp(-t / 0.06) * 1.2 + exp(-t / 0.3) * 0.25) * st
	_ring(o, 0, 55.0, 0.12, 1.0 * st)
	_ring(o, 0, 120.0, 0.08, 0.5 * st)
	for k in 4:                                                 # the stacked tyres shuffle and settle
		_ring(o, _n(0.08 + 0.07 * k + r.randf() * 0.03), 150.0 + r.randf() * 120.0, 0.04, 0.12 * st)
	return o


static func _barrier(st: float) -> PackedFloat32Array:
	var r := _rng(31)
	var o := PackedFloat32Array()
	o.resize(_n(1.6))
	var nz := _lp(_noise(o.size(), r), 0.6)
	for i in o.size():
		var t := float(i) / MIX_RATE
		o[i] += nz[i] * exp(-t / 0.01) * 0.9 * st
	_ring(o, 0, 70.0, 0.15, 0.9 * st)
	for m in [[182.0, 0.5], [311.0, 0.4], [547.0, 0.3], [893.0, 0.22], [1380.0, 0.15], [2210.0, 0.1]]:     # Armco rails ring, inharmonic
		_ring(o, 0, m[0] * (0.97 + r.randf() * 0.06), 0.25 + 0.5 / (1.0 + m[0] / 300.0), m[1] * st)
	return o


static func _concrete(st: float) -> PackedFloat32Array:
	var r := _rng(41)
	var o := PackedFloat32Array()
	o.resize(_n(0.9))
	var nz := _noise(o.size(), r)
	_lp(nz, 0.7)
	for i in o.size():
		var t := float(i) / MIX_RATE
		o[i] += nz[i] * exp(-t / 0.015) * 1.0 * st
	_ring(o, 0, 62.0, 0.16, 1.0 * st)
	_ring(o, 0, 240.0, 0.05, 0.5 * st)
	for k in 5:
		_ring(o, _n(0.02 + 0.04 * k), 900.0 + r.randf() * 1500.0, 0.012, 0.15 * st)    # chips and debris
	return o


static func _fence(st: float) -> PackedFloat32Array:
	var r := _rng(51)
	var o := PackedFloat32Array()
	o.resize(_n(1.1))
	for k in 18:
		var at := _n(r.randf() * 0.35)
		_ring(o, at, 1500.0 + r.randf() * 3500.0, 0.02 + r.randf() * 0.05, (0.12 + r.randf() * 0.15) * st)
	var nz := _noise(o.size(), r)
	for i in o.size():
		var t := float(i) / MIX_RATE
		o[i] += nz[i] * exp(-t / 0.2) * 0.05 * st
	_ring(o, 0, 130.0, 0.08, 0.5 * st)
	return o


static func _kerb_clack(st: float) -> PackedFloat32Array:
	var r := _rng(61)
	var o := PackedFloat32Array()
	o.resize(_n(0.2))
	var nz := _lp(_noise(o.size(), r), 0.4)
	for i in o.size():
		var t := float(i) / MIX_RATE
		o[i] += nz[i] * exp(-t / 0.01) * 0.6 * st
	_ring(o, 0, 110.0, 0.04, 0.9 * st)
	_ring(o, 0, 330.0, 0.02, 0.3 * st)
	return o


## Kart-to-kart rubbing: stick-slip scrape of plastic bumpers and side pods (about 30 Hz modulation).
static func _rub() -> PackedFloat32Array:
	var r := _rng(71)
	var n := _n(2.0)
	var nz := _noise(n, r)
	var a := _lp(nz.duplicate(), 0.45)
	var b := _lp(nz.duplicate(), 0.05)
	var o := PackedFloat32Array()
	o.resize(n)
	for i in n:
		var t := float(i) / MIX_RATE
		var slip := 0.55 + 0.45 * sin(TAU * 29.0 * t) * sin(TAU * 3.0 * t + 1.0)
		o[i] = (a[i] - b[i]) * 1.8 * slip
	return o


# ------------------------------------------------------------------ flags, voices, ambience

## Flag waved: noise whooshes at the flap rate (about 6 Hz). With cheer > 0 a crowd swell rises under it (chequered flag).
static func _flag(sec: float, cheer: float) -> PackedFloat32Array:
	var r := _rng(81)
	var n := _n(sec)
	var nz := _noise(n, r)
	var a := _lp(nz.duplicate(), 0.25)
	var b := _lp(nz.duplicate(), 0.03)
	var c := _lp(_noise(n, r), 0.1)
	var o := PackedFloat32Array()
	o.resize(n)
	for i in n:
		var t := float(i) / MIX_RATE
		var env := minf(t / 0.08, 1.0) * minf((sec - t) / 0.3, 1.0)
		var flap := pow(0.5 + 0.5 * sin(TAU * 6.5 * t), 3.0)
		o[i] = (a[i] - b[i]) * 1.5 * flap * env * 0.7
		if cheer > 0.0:
			var swell := pow(sin(PI * clampf(t / sec, 0.0, 1.0)), 1.5)
			o[i] += c[i] * 1.6 * swell * (0.7 + 0.3 * sin(TAU * 2.3 * t)) * cheer * 0.5
	return o


static func _crowd() -> PackedFloat32Array:
	var r := _rng(91)
	var n := _n(6.0)
	var o := _lp(_lp(_noise(n, r), 0.12), 0.25)
	for i in n:
		var t := float(i) / MIX_RATE
		o[i] *= 3.0 * (0.7 + 0.2 * sin(TAU * 0.37 * t) + 0.1 * sin(TAU * 1.3 * t + 2.0))
	return o


## Pit area: several karts idling and revving a long way off, with the odd clank.
static func _pit() -> PackedFloat32Array:
	var r := _rng(101)
	var n := _n(6.0)
	var o := PackedFloat32Array()
	o.resize(n)
	var phs := [0.0, 0.3, 0.7]
	var f0 := [51.0, 58.0, 44.0]
	for i in n:
		var t := float(i) / MIX_RATE
		var s := 0.0
		for k in 3:
			var f: float = f0[k] * (1.0 + 0.5 * pow(maxf(0.0, sin(TAU * (0.11 + 0.05 * k) * t + k)), 6.0))   # an occasional rev
			phs[k] += f / MIX_RATE
			var p: float = fposmod(phs[k], 1.0)
			s += exp(-p * 9.0) * sin(TAU * p * 3.0) * 0.5
		o[i] = s
	_lp(o, 0.12)
	var nz := _lp(_noise(n, r), 0.3)
	for i in n:
		o[i] = o[i] * 1.2 + nz[i] * 0.08
	for k in 5:
		_ring(o, _n(r.randf() * 5.5), 700.0 + r.randf() * 900.0, 0.03, 0.12)       # a spanner on metal
	return o


## Public-address speech heard from a loudspeaker a long way off: syllables of a vowel-like buzz through a narrow band.
static func _pa(seed_: int) -> PackedFloat32Array:
	var r := _rng(200 + seed_)
	var n := _n(3.0)
	var o := PackedFloat32Array()
	o.resize(n)
	var t := 0.15
	var ph := 0.0
	var f1 := 500.0
	var f2 := 1500.0
	while t < 2.7:
		var syl := 0.09 + r.randf() * 0.12
		var pitch := 105.0 + r.randf() * 35.0
		f1 = 350.0 + r.randf() * 450.0
		f2 = 900.0 + r.randf() * 1400.0
		var i0 := _n(t)
		var m := _n(syl)
		for i in m:
			if i0 + i >= n:
				break
			var tt := float(i) / m
			var env := sin(PI * tt)
			ph += pitch / MIX_RATE
			var g := fposmod(ph, 1.0)
			var src := (1.0 - g * 2.0)                                # sawtooth voice source
			var form := sin(TAU * f1 * float(i) / MIX_RATE) * 0.6 + sin(TAU * f2 * float(i) / MIX_RATE) * 0.3
			o[i0 + i] += src * form * env * 0.5
		t += syl + (0.03 if r.randf() < 0.8 else 0.25)
	for i in n:
		o[i] = clampf(o[i] * 0.8, -1.0, 1.0)
	_lp(o, 0.5)
	return o


static func _rain() -> PackedFloat32Array:
	var r := _rng(111)
	var n := _n(4.0)
	var a := _noise(n, r)
	var o := PackedFloat32Array()
	o.resize(n)
	var lp := 0.0
	for i in n:                                   # high-passed hiss: white minus its low-pass
		lp += (a[i] - lp) * 0.2
		o[i] = (a[i] - lp) * 0.35
	for k in 90:                                  # larger drops on hard surfaces
		_ring(o, _n(r.randf() * 3.8), 2500.0 + r.randf() * 3000.0, 0.004, 0.08 + r.randf() * 0.1)
	return o


## Tyre spray on a wet surface: a bright hiss, steady.
static func _spray() -> PackedFloat32Array:
	var r := _rng(121)
	var n := _n(2.0)
	var a := _noise(n, r)
	var lp := 0.0
	var lp2 := 0.0
	var o := PackedFloat32Array()
	o.resize(n)
	for i in n:
		lp += (a[i] - lp) * 0.5
		lp2 += (a[i] - lp2) * 0.08
		o[i] = (lp - lp2) * 1.4
	return o

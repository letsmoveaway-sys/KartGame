extends SceneTree
## AI driving checks: defending, pace form, catch-up. Headless. Run via run_aicraft.bat -> aicraft_results.txt.
const DT := 1.0 / 120.0
var fails := 0
var checks := 0


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _initialize() -> void:
	var s := DriveSession.new()
	s.raw_override = {"key_steer": 0.0, "key_throttle": 0.0, "key_brake": 0.0}
	s.load_track(0)
	s.set_field(3, 1, 2)
	var f = s.field
	s.release_grid()
	s.set_ai(true)
	for i in 120 * 20:
		s.step_input(DT)
	print("-- defending")
	var a = f.karts[0]
	# find a moment on a straight at speed
	var guard := 0
	while not (a.driver.straight and a.kart.speed > 14.0) and guard < 120 * 60:
		s.step_input(DT)
		guard += 1
	_check("found a straight to test on", guard < 120 * 60)
	a.aggression = 0.9
	a.defend_cool = 0.0
	a.defend_clock = 0.0
	a.pass_dir = 0.0
	var behind := {"id": "x", "pos": a.kart.position, "s": fposmod(a.track_s - 4.0, a.tab["length"]), "lat": a.lateral + 0.8, "speed": a.kart.speed + 1.5}
	a._racecraft(0.016, [behind])
	_check("a quick kart close behind makes it defend", a.defend_clock > 0.0)
	_check("it covers the side the chaser is on", a.defend_dir > 0.0, "dir %.0f" % a.defend_dir)
	a.mistake_clock = 0.0
	a.consistency = 1.0
	a.offset_now = a.line_pref - 0.6
	var d0: float = a.offset_now
	for i in 60:
		a._racecraft(0.016, [behind])
	_check("the line moves towards the chaser", a.offset_now > d0 + 0.2, "%.2f -> %.2f" % [d0, a.offset_now])
	a.defend_clock = 0.0
	a.defend_cool = 6.0
	a._racecraft(0.016, [behind])
	_check("no second move during the cool-down (no weaving)", a.defend_clock <= 0.0)
	a.defend_cool = 0.0
	a.aggression = 0.2
	a._racecraft(0.016, [behind])
	_check("a timid driver does not defend", a.defend_clock <= 0.0)
	a.aggression = 0.9
	var slow := {"id": "x", "pos": a.kart.position, "s": fposmod(a.track_s - 4.0, a.tab["length"]), "lat": a.lateral + 0.8, "speed": a.kart.speed - 4.0}
	a._racecraft(0.016, [slow])
	_check("a slower kart behind is not defended against", a.defend_clock <= 0.0)

	print("-- pace form and catch-up")
	var lo := 9.0
	var hi := -9.0
	for k in f.karts:
		k.form_phase = 0.0
	for i in 400:
		for k in f.karts:
			k._racecraft(0.5, [])
			lo = minf(lo, k.form)
			hi = maxf(hi, k.form)
	_check("form wanders both ways but stays within about 1.3%", lo < -0.004 and hi > 0.004 and lo > -0.0135 and hi < 0.0135, "%.4f .. %.4f" % [lo, hi])
	var b = f.karts[1]
	b.laps_done = 0
	b.player_gap = 300.0
	for i in 200:
		b._racecraft(0.5, [])
	_check("player far ahead: the AI is a little quicker (at most 2%)", b.catchup > 1.005 and b.catchup <= 1.0201, "%.4f" % b.catchup)
	b.player_gap = -300.0
	for i in 400:
		b._racecraft(0.5, [])
	_check("player far behind: the AI eases off (at most 2%)", b.catchup < 0.995 and b.catchup >= 0.9799, "%.4f" % b.catchup)
	b.player_gap = 10.0
	for i in 400:
		b._racecraft(0.5, [])
	_check("a close race is left alone", absf(b.catchup - 1.0) < 0.001, "%.4f" % b.catchup)
	print("== %d checks, %d failed ==" % [checks, fails])
	print("ALL PASS" if fails == 0 else "SOME FAILED")
	quit()

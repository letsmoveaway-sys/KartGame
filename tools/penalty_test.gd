extends SceneTree
## Race control (penalties) test: Club 100 rules for track limits, contact, blocking and jump starts, the three modes,
## results ordering, and a whole AI race to see what the AI karts get. Run via run_penalties.bat -> penalty_results.txt.

const DT := 1.0 / 120.0
var fails := 0
var checks := 0


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _session(count: int, mode: int, laps := 3) -> DriveSession:
	var s := DriveSession.new()
	s.raw_override = {"key_steer": 0.0, "key_throttle": 0.0, "key_brake": 0.0}
	s.load_track(0)
	s.penalty_mode = mode
	s.race_laps = laps
	s.set_field(count, 1, 1)
	s.release_grid()
	return s


func _offence(c, e: Dictionary) -> void:
	# one trip over the white line: out for 0.4 s, back on for 1.2 s
	e["lat"] = 20.0
	for i in 40:
		c._check_limits(e, 0.01)
	e["lat"] = 0.0
	for i in 120:
		c._check_limits(e, 0.01)


func _initialize() -> void:
	print("-- modes")
	var s0 := _session(3, 0)
	_check("off: rules not enabled", not s0.control.enabled())
	var sp := _session(3, 2, 0)
	_check("free practice: rules not enabled", not sp.control.enabled())
	var se := _session(3, 2)
	_check("strict in a race: enabled", se.control.enabled())

	print("-- track limits (15t): 2 warnings, then 2 places")
	var c = se.control
	var p: Dictionary = c.by_id["player"]
	p["kart"].speed = 20.0
	_offence(c, p)
	_check("first time over the line: a warning only", c.incidents.size() == 1 and c.incidents[0]["pos"] == 0 and c.banner.get("kind", "") == "bw")
	_offence(c, p)
	_check("second: still a warning", c.incidents.size() == 2 and c.incidents[1]["pos"] == 0)
	_offence(c, p)
	_check("third: 2 places", c.incidents.size() == 3 and c.incidents[2]["pos"] == 2 and c.summary("player")["pos"] == 2, str(c.incidents.back()))
	p["lat"] = 20.0
	for i in 200:
		c._check_limits(p, 0.01)
	_check("staying out counts once, not every tick", c.incidents.size() == 4, str(c.incidents.size()))
	p["lat"] = 0.0
	var ai0: Dictionary = c.by_id["ai0"]
	ai0["kart"].speed = 20.0
	_offence(c, ai0)
	_check("AI karts are judged too", c.summary("ai0")["warnings"] == 1)
	var sl := _session(3, 1)
	var pl: Dictionary = sl.control.by_id["player"]
	pl["kart"].speed = 20.0
	for i in 4:
		_offence(sl.control, pl)
	_check("lenient: 4 warnings and nothing else", sl.control.incidents.size() == 4 and sl.control.summary("player")["pos"] == 0)
	_offence(sl.control, pl)
	_check("lenient: 5th costs 1 place", sl.control.summary("player")["pos"] == 1)
	var pk: Dictionary = c.by_id["player"]
	var slow := _session(3, 2)
	var ps: Dictionary = slow.control.by_id["player"]
	ps["kart"].speed = 1.0
	_offence(slow.control, ps)
	_check("a stopped kart off the track is not a track-limits offence", slow.control.incidents.is_empty())

	print("-- contact (15a-15c, 15i)")
	var sc := _session(3, 2)
	sc.race_clock = 10.0
	var cc = sc.control
	var a: Dictionary = cc.by_id["ai0"]
	var b: Dictionary = cc.by_id["ai1"]
	for e in [a, b]:
		e["kart"].heading = 0.0
		e["kart"].velocity = Vector2(15.0, 0.0)
		e["kart"].speed = 15.0
		e["lat"] = 0.0
		e["s"] = 100.0
	a["kart"].position = Vector2(0.0, 0.0)
	b["kart"].position = Vector2(2.0, 0.0)   # b is 2 m ahead of a
	a["prog"] = 500.0
	b["prog"] = 502.0
	cc.prev_vel["ai0"] = Vector2(15.0, 0.0)
	cc.prev_vel["ai1"] = Vector2(15.0, 0.0)
	cc.on_contact(a["kart"], b["kart"], 3.0)
	_check("a hit opens an incident, nothing handed out yet", cc.open.size() == 1 and cc.incidents.is_empty())
	_check("the kart behind is at fault", cc.open[0]["att"] == "ai0", str(cc.open[0]["att"]))
	b["kart"].speed = 0.0   # the victim is stopped
	sc.race_clock += 3.0
	cc._judge_incidents()
	_check("stopping the kart ahead: 6 places (15c)", cc.summary("ai0")["pos"] == 6 and cc.incidents.back()["article"] == "15c", str(cc.incidents.back()))
	# forced wide
	b["kart"].speed = 15.0
	b["lat"] = 30.0
	a["prog"] = 500.0
	sc.race_clock += 5.0
	cc.on_contact(a["kart"], b["kart"], 3.0)
	cc._judge_incidents()
	sc.race_clock += 3.0
	cc._judge_incidents()
	_check("running a kart off the track: 4 places (15b)", cc.incidents.back()["article"] == "15b" and cc.incidents.back()["pos"] == 4, str(cc.incidents.back()))
	# gaining a place
	b["lat"] = 0.0
	sc.race_clock += 5.0
	cc.on_contact(a["kart"], b["kart"], 3.0)
	a["prog"] = 503.0   # a is now ahead
	sc.race_clock += 3.0
	cc._judge_incidents()
	_check("contact that gains a place: 4 places (15a)", cc.incidents.back()["article"] == "15a" and cc.incidents.back()["pos"] == 4, str(cc.incidents.back()))
	sc.race_clock += 5.0
	a["prog"] = 500.0
	cc.on_contact(a["kart"], b["kart"], 3.0)
	a["prog"] = 503.0
	sc.race_clock += 3.0
	cc._judge_incidents()
	_check("second time: black flag and 10 s", cc.incidents.back()["secs"] == 10.0 and cc.incidents.back()["flag"] == "black", str(cc.incidents.back()))
	# harmless bump: warnings
	var sw := _session(3, 2)
	sw.race_clock = 10.0
	var cw = sw.control
	var a2: Dictionary = cw.by_id["ai0"]
	var b2: Dictionary = cw.by_id["ai1"]
	for e in [a2, b2]:
		e["kart"].heading = 0.0
		e["kart"].velocity = Vector2(15.0, 0.0)
		e["kart"].speed = 15.0
	a2["kart"].position = Vector2(0.0, 0.0)
	b2["kart"].position = Vector2(2.0, 0.0)
	a2["prog"] = 500.0
	b2["prog"] = 502.0
	for i in 3:
		sw.race_clock += 5.0
		cw.on_contact(a2["kart"], b2["kart"], 1.5)
		sw.race_clock += 3.0
		cw._judge_incidents()
	_check("minor contact: two warnings, then 2 places", cw.incidents.size() == 3 and cw.incidents[0]["pos"] == 0 and cw.incidents[1]["pos"] == 0 and cw.incidents[2]["pos"] == 2, str(cw.incidents.size()))
	# side by side, neither moving in: racing incident
	a2["kart"].position = Vector2(0.0, 0.0)
	b2["kart"].position = Vector2(0.0, 1.2)
	a2["kart"].velocity = Vector2(15.0, 0.0)
	b2["kart"].velocity = Vector2(15.0, 0.0)
	cw.prev_vel["ai0"] = Vector2(15.0, 0.0)
	cw.prev_vel["ai1"] = Vector2(15.0, 0.0)
	var n_before: int = cw.incidents.size() + cw.open.size()
	sw.race_clock += 5.0
	cw.on_contact(a2["kart"], b2["kart"], 1.5)
	_check("side by side with nobody turning in: racing incident, no penalty", cw.incidents.size() + cw.open.size() == n_before)
	# one kart steers into the other
	cw.prev_vel["ai0"] = Vector2(15.0, 2.0)   # a moving toward b (b is at +y)
	sw.race_clock += 5.0
	cw.on_contact(a2["kart"], b2["kart"], 1.5)
	_check("side by side, one turns in: that kart is at fault", cw.open.size() == 1 and cw.open[0]["att"] == "ai0")
	var sl2 := _session(3, 1)
	sl2.race_clock = 10.0
	var cl = sl2.control
	var a3: Dictionary = cl.by_id["ai0"]
	var b3: Dictionary = cl.by_id["ai1"]
	for e in [a3, b3]:
		e["kart"].heading = 0.0
		e["kart"].velocity = Vector2(15.0, 0.0)
	a3["kart"].position = Vector2(0.0, 0.0)
	b3["kart"].position = Vector2(2.0, 0.0)
	cl.on_contact(a3["kart"], b3["kart"], 1.5)
	_check("lenient ignores a 1.5 m/s bump", cl.open.is_empty())

	print("-- blocking (15m)")
	var sb := _session(3, 2)
	var cb = sb.control
	var bl: Dictionary = cb.by_id["ai0"]
	var ch: Dictionary = cb.by_id["ai1"]
	bl["kart"].speed = 25.0
	bl["kart"].yaw_rate = 0.0
	bl["s"] = 200.0
	ch["s"] = 190.0   # 10 m behind
	ch["lat"] = 0.0
	bl["lat"] = 0.0
	bl["b_prev_lat"] = 0.0
	var dirn := 1.0
	var n_moves := 0
	for move in 3:
		for i in 10:
			bl["lat"] += dirn * 0.12   # 1.2 m in 0.5 s
			cb._check_blocking(0.05)
		dirn = -dirn
	_check("move, move back, move again on a straight: blocking warning", cb.summary("ai0")["count"] >= 1 and cb.incidents[0]["kind"] == "blocking", str(cb.incidents.size()))
	var sb2 := _session(3, 2)
	var cb2 = sb2.control
	var bl2: Dictionary = cb2.by_id["ai0"]
	var ch2: Dictionary = cb2.by_id["ai1"]
	bl2["kart"].speed = 25.0
	bl2["s"] = 200.0
	ch2["s"] = 190.0
	for move in 2:
		for i in 10:
			bl2["lat"] += (1.0 if move == 0 else -1.0) * 0.12
			cb2._check_blocking(0.05)
	_check("one move and back to the line is fine (a defence)", cb2.incidents.is_empty())
	var sb3 := _session(3, 2)
	var bl3: Dictionary = sb3.control.by_id["ai0"]
	bl3["kart"].speed = 25.0
	bl3["s"] = 200.0
	sb3.control.by_id["ai1"]["s"] = 100.0   # nobody behind
	for move in 4:
		for i in 10:
			bl3["lat"] += (1.0 if move % 2 == 0 else -1.0) * 0.12
			sb3.control._check_blocking(0.05)
	_check("weaving with nobody behind is fine", sb3.control.incidents.is_empty())
	var sb4 := _session(3, 1)
	var bl4: Dictionary = sb4.control.by_id["ai0"]
	bl4["kart"].speed = 25.0
	bl4["s"] = 200.0
	sb4.control.by_id["ai1"]["s"] = 190.0
	for move in 4:
		for i in 10:
			bl4["lat"] += (1.0 if move % 2 == 0 else -1.0) * 0.12
			sb4.control._check_blocking(0.05)
	_check("lenient: no blocking rule", sb4.control.incidents.is_empty())

	print("-- jump start")
	var sj := _session(3, 2)
	sj.reset()   # back on the grid, held
	sj.raw_override = {"key_steer": 0.0, "key_throttle": 1.0, "key_brake": 0.0}
	sj.lights_remaining = 0.2
	sj.control.step(DT)
	_check("full throttle just before lights out: jump start, 5 s", sj.control.incidents.size() == 1 and sj.control.incidents[0]["kind"] == "jump_start" and sj.control.incidents[0]["secs"] == 5.0, str(sj.control.incidents))
	sj.control.step(DT)
	_check("only counted once", sj.control.incidents.size() == 1)
	var sj2 := _session(3, 2)
	sj2.reset()
	sj2.raw_override = {"key_steer": 0.0, "key_throttle": 1.0, "key_brake": 0.0}
	sj2.lights_remaining = 2.0
	sj2.control.step(DT)
	_check("throttle early in the light sequence is fine", sj2.control.incidents.is_empty())
	sj2.lights_remaining = 0.05
	sj2.raw_override = {"key_steer": 0.0, "key_throttle": 0.0, "key_brake": 0.0}
	sj2.control.step(DT)
	_check("waiting for the lights: no penalty", sj2.control.incidents.is_empty())

	print("-- results: seconds and places")
	var sr := _session(3, 2, 2)
	sr.set_ai(true)
	var n := 0
	while sr.player_finish < 0.0 and n < int(400.0 / DT):
		sr.step_input(DT)
		n += 1
	for i in int(25.0 / DT):
		sr.step_input(DT)
	var base: Array = sr.results()
	print("   penalties in a clean-ish AI race: %d" % sr.control.incidents.size())
	for inc in sr.control.incidents:
		print("     %s L%d  %s  [%s]" % [inc["name"], inc["lap"], inc["text"], inc["effect"]])
	var all_fin := true
	for r in base:
		if r["finish"] < 0.0:
			all_fin = false
		_check_row(r)
	_check("every kart finished", all_fin)
	# hand the winner 2 places and 10 s, and see the table follow
	var winner: Dictionary = {}
	for r in base:
		if winner.is_empty() or float(r["raw_finish"]) < float(winner["raw_finish"]):
			winner = r
	print("   before: ", base.map(func(r): return "%s P%d fin %.1f pp %d ps %.0f" % [r["name"], r["pos"], r["finish"], r["pen_pos"], r["pen_secs"]]))
	var wid: String = winner["id"]
	var wraw: float = winner["raw_finish"]
	sr.control._penalise(sr.control.by_id[wid], "test", "15a", "test penalty", 2, 10.0, "black")
	var after: Array = sr.results()
	print("   after:  ", after.map(func(r): return "%s P%d fin %.1f pp %d ps %.0f" % [r["name"], r["pos"], r["finish"], r["pen_pos"], r["pen_secs"]]))
	var wrow: Dictionary = {}
	for r in after:
		if r["id"] == wid:
			wrow = r
	_check("the penalised winner drops places", wrow["pos"] >= 2, "P%d" % wrow["pos"])
	_check("their time carries the 10 s", absf(wrow["finish"] - (wraw + 10.0)) < 0.01, "%.2f vs %.2f" % [wrow["finish"], wraw])
	_check("the rest of the table moved up", after[0]["id"] != wid)
	var pen_col := false
	for r in after:
		if r["id"] == wid and float(r["pen_secs"]) >= 10.0 and int(r["pen_pos"]) >= 2:
			pen_col = true
	_check("results rows carry pen_secs and pen_pos", pen_col)

	print("-- a whole 3-lap race with 11 AI (strict): what do the AI get?")
	var sf := _session(11, 2, 3)
	sf.set_ai(true)
	n = 0
	while sf.player_finish < 0.0 and n < int(600.0 / DT):
		sf.step_input(DT)
		n += 1
	var kinds := {}
	for inc in sf.control.incidents:
		kinds[inc["kind"]] = int(kinds.get(inc["kind"], 0)) + 1
	print("   race took %.0f s, contacts %d, penalties %d: %s" % [sf.race_clock, sf.field.contacts, sf.control.incidents.size(), str(kinds)])
	for inc in sf.control.incidents:
		print("     %s L%d  %s  [%s]" % [inc["name"], inc["lap"], inc["text"], inc["effect"]])
	var per_kart: float = float(sf.control.incidents.size()) / 12.0
	_check("penalties are not handed out like confetti (under 3 per kart on average)", per_kart < 3.0, "%.2f per kart" % per_kart)
	var heavy := 0
	for inc in sf.control.incidents:
		if inc["secs"] > 0.0:
			heavy += 1
	_check("few black flags in a normal AI race", heavy <= 4, str(heavy))

	print("%d checks, %d failed" % [checks, fails])
	quit(1 if fails > 0 else 0)


func _check_row(r: Dictionary) -> void:
	if not (r.has("pen_secs") and r.has("pen_pos") and r.has("id")):
		_check("results row has penalty fields", false, str(r))

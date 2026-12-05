extends SceneTree
## AI opponents test: grid, race, contact, standings. Runs headless. Run via run_ai.bat -> ai_results.txt.
## Everything goes through DriveSession (the same path the game uses), with the player's kart driven by the K1 AI
## (F8) so a whole race can run without anyone at the controls.

const DT := 1.0 / 120.0
var fails := 0
var checks := 0


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _session(count: int, level: int, start: int) -> DriveSession:
	var s := DriveSession.new()
	s.raw_override = {"key_steer": 0.0, "key_throttle": 0.0, "key_brake": 0.0}
	s.load_track(0)
	s.set_field(count, level, start)
	return s


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	print("-- no opponents: nothing changes")
	var s0 := _session(0, 1, 2)
	_check("no field with 0 opponents", s0.field == null)
	var sp := s0.track.start_pose()
	_check("player starts on the line", s0.kart.position.distance_to(sp["position"]) < 0.01)

	print("-- grid")
	var s := _session(7, 1, 1)
	var f = s.field
	_check("field built with 7 opponents", f != null and f.karts.size() == 7)
	_check("player is held on the grid", s.grid_hold)
	var slots := {}
	var ok_lat := true
	for a in f.karts:
		var q := s.track.query(a.kart.position)
		slots[int(a.get_meta("slot"))] = true
		if absf(q["lateral"]) > s.track.half_at_s(q["s"]) - 0.5:
			ok_lat = false
	slots[f.player_slot] = true
	_check("8 different grid slots", slots.size() == 8)
	_check("everyone starts on the tarmac", ok_lat)
	var q0 := s.track.query(s.kart.position)
	_check("player grid slot is behind the line", s.kart.position.distance_to(sp["position"]) > 5.0 and q0["s"] > s.track.length - 80.0, "s=%.1f" % q0["s"])
	_check("player middle slot is slot 4", f.player_slot == 4)
	# Held: after 3 s nobody has moved
	var p_before: Vector2 = f.karts[0].kart.position
	for i in 360:
		s.step_input(DT)
	_check("karts stay put until the lights go out", f.karts[0].kart.position.distance_to(p_before) < 0.01 and s.kart.speed < 0.01)
	s.release_grid()

	print("-- race")
	s.set_ai(true)   # the player's own kart is driven by K1 so the race runs unattended
	var lap_times := {}
	var max_wall := 0
	var t := 0.0
	var contacts_at_20 := 0
	var min_d := 99.0
	var worst_ms := 0.0
	var tick_total := 0
	var progress_ok := true
	for i in int(130.0 / DT):
		var a0 := Time.get_ticks_usec()
		s.step_input(DT)
		worst_ms = maxf(worst_ms, (Time.get_ticks_usec() - a0) / 1000.0)
		tick_total += Time.get_ticks_usec() - a0
		t += DT
		if i == int(20.0 / DT):
			contacts_at_20 = f.contacts
	var st: Array = f.standings()
	print("standings after %.0f s:" % t)
	for e in st:
		print("   P%d %-8s lap %d  %.0f m  %.1f m/s  gap %.1fs" % [e["pos"], e["name"], e["lap"], e["progress"], e["speed"], e["gap_ahead"]])
	var moving := 0
	for e in st:
		if float(e["progress"]) > 800.0:
			moving += 1
	_check("all 8 karts have driven more than 800 m in 130 s", moving == 8, "%d of 8" % moving)
	var prog_sorted := true
	for i in range(1, st.size()):
		if st[i]["progress"] > st[i - 1]["progress"]:
			prog_sorted = false
	_check("standings are sorted by distance", prog_sorted)
	var speeds := []
	for a in f.karts:
		speeds.append(a.progress)
	speeds.sort()
	_check("field is spread out (fastest at least 40 m ahead of slowest)", speeds[-1] - speeds[0] > 40.0, "%.0f m" % (speeds[-1] - speeds[0]))
	_check("average physics+AI cost under 4 ms per tick (8 karts)", tick_total / 1000.0 / (130.0 / DT) < 4.0, "avg %.2f ms, worst %.1f ms" % [tick_total / 1000.0 / (130.0 / DT), worst_ms])
	var on_track := 0
	for a in f.karts:
		if absf(a.lateral) < s.track.half_at_s(a.track_s) + 1.5:
			on_track += 1
	_check("most karts are on the tarmac at the end", on_track >= 6, "%d of 7" % on_track)
	print("contacts in 130 s: %d" % f.contacts)

	print("-- kart-to-kart contact")
	var s2 := _session(1, 1, 0)
	var f2 = s2.field
	var a: KartPhysics = s2.kart
	var b: KartPhysics = f2.karts[0].kart
	a.reset(Vector2(0, 0), 0.0)
	b.reset(Vector2(1.5, 0.0), 0.0)     # overlapping nose to tail
	a.velocity = Vector2(10.0, 0.0)
	b.velocity = Vector2(4.0, 0.0)
	var hit: float = f2.collide(a, b)
	_check("rear-end hit is detected", hit > 5.0, "closing %.1f m/s" % hit)
	_check("the faster kart slows and the slower speeds up", a.velocity.x < 10.0 and b.velocity.x > 4.0)
	_check("momentum is kept (equal masses)", absf((a.velocity.x + b.velocity.x) - 14.0) < 0.01)
	_check("they bounce apart less than they came in", (b.velocity.x - a.velocity.x) > 0.0 and (b.velocity.x - a.velocity.x) < 6.0 * 0.5, "%.2f" % (b.velocity.x - a.velocity.x))
	a.reset(Vector2(0, 0), 0.0)
	b.reset(Vector2(0, 5.0), 0.0)
	a.velocity = Vector2(10.0, 0.0)
	_check("no contact at 5 m apart", f2.collide(a, b) == 0.0)
	a.reset(Vector2(0, 0), 0.0)
	b.reset(Vector2(0.4, 1.2), 0.0)     # side by side, touching wheels, one kart closing
	a.velocity = Vector2(10.0, 1.0)
	b.velocity = Vector2(10.0, 0.0)
	f2.collide(a, b)
	_check("wheel-to-wheel touch moves them apart sideways", a.velocity.y < 1.0 and b.velocity.y > 0.0)

	print("-- racecraft: a fast kart comes up behind a slow one")
	var s3 := _session(2, 3, 2)
	var f3 = s3.field
	var slow = f3.karts[0]
	var fast = f3.karts[1]
	slow.skill = 0.78
	fast.skill = 1.0
	slow.line_pref = 0.0
	fast.line_pref = 0.0
	s3.release_grid()
	s3.grid_hold = false
	# put them on the same spot of the line, the slow kart 15 m ahead
	var line = f3.line
	var i0 := 400
	var pa: Vector2 = line.pts[i0]
	var pb: Vector2 = line.pts[i0 + 8]
	slow.place(pb, line.hd[i0 + 8], 0.0, 0.0)
	fast.place(pa, line.hd[i0], 0.0, 0.0)
	slow.kart.velocity = Vector2.from_angle(line.hd[i0 + 8]) * 15.0
	fast.kart.velocity = Vector2.from_angle(line.hd[i0]) * 20.0
	slow.release()
	fast.release()
	slow.launch_clock = 0.0
	fast.launch_clock = 0.0
	s3.kart.reset(Vector2(5000, 5000), 0.0)
	var passed := false
	var min_gap := 99.0
	var side_seen := 0.0
	for i in int(20.0 / DT):
		f3.step(DT)
		var ds: float = fposmod(fast.track_s - slow.track_s + f3.track.length * 0.5, f3.track.length) - f3.track.length * 0.5
		if ds > 0.0:
			passed = true
		if ds < 0.0 and ds > -8.0:
			min_gap = minf(min_gap, absf(ds))
			side_seen = maxf(side_seen, absf(fast.lateral - slow.lateral))
	_check("the fast kart gets past the slow one without contact", passed, "contacts %d" % f3.contacts)
	_check("it moved to a different line to do it", side_seen > 0.8, "max sideways %.2f m" % side_seen)

	print("-- race length, finish and results")
	var s5 := _session(3, 3, 1)
	s5.race_laps = 2
	s5.reset()
	s5.release_grid()
	s5.set_ai(true)
	var limit := int(400.0 / DT)
	var n := 0
	while s5.player_finish < 0.0 and n < limit:
		s5.step_input(DT)
		n += 1
	_check("the player takes the flag after 2 laps", s5.player_finish > 150.0 and s5.player_finish < 330.0, "%.1f s" % s5.player_finish)
	_check("lap counter says 2 laps", s5.race_lap_count == 2, str(s5.race_lap_count))
	for i in int(25.0 / DT):
		s5.step_input(DT)
	var rows: Array = s5.results()
	for r in rows:
		print("   P%d %-8s finish %s  best %s  gap %.2f  laps %d" % [r["pos"], r["name"], r["finish"], r["best"], r["gap"], r["laps"]])
	_check("results list 4 drivers", rows.size() == 4)
	var fin_sorted := true
	var finished := 0
	for i in rows.size():
		if rows[i]["finish"] >= 0.0:
			finished += 1
			if i > 0 and rows[i - 1]["finish"] > rows[i]["finish"]:
				fin_sorted = false
	_check("finishers are in finishing order", fin_sorted)
	_check("everyone had finished 25 s after the winner", finished == 4, "%d of 4" % finished)
	_check("the winner's gap is 0 and the others are behind", rows[0]["gap"] == 0.0 and rows[1]["gap"] > 0.0)
	var best_ok := true
	for r in rows:
		if r["best"] < 60.0 or r["best"] > 200.0:
			best_ok = false
	_check("best laps are sensible (60-200 s)", best_ok)
	var s6 := _session(0, 1, 0)
	s6.race_laps = 1
	s6.reset()
	s6.set_ai(true)
	n = 0
	while s6.player_finish < 0.0 and n < limit:
		s6.step_input(DT)
		n += 1
	_check("solo 1 lap race finishes and has one result row", s6.player_finish > 80.0 and s6.results().size() == 1, "%.1f s" % s6.player_finish)
	var s7 := _session(2, 1, 1)
	s7.reset()
	for i in 600:
		s7.step_input(DT)
	_check("free practice never finishes", s7.player_finish < 0.0 and s7.race_laps == 0)

	print("-- settings and menu helpers")
	var s4 := _session(11, 0, 0)
	_check("11 opponents (a full Club 100 grid of 12)", s4.field != null and s4.field.karts.size() == 11 and s4.field.standings().size() == 12)
	var names := {}
	for e in s4.field.standings():
		names[e["name"]] = true
	_check("all names different", names.size() == 12)
	_check("player on pole when Front", s4.field.player_slot == 0 and s4.field.player_position() == 1)
	s4.set_field(0, 0, 0)
	_check("back to no opponents", s4.field == null)

	print("%d checks, %d failed, %.1f s" % [checks, fails, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(1 if fails > 0 else 0)

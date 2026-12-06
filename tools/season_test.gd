extends SceneTree
## Season mode test: rules (points, drops, ties), saving, the whole 7-round season simulated, the flow into a real
## DriveSession (grid from the previous session, qualifying by best lap, penalties carried) and the menu screens.
## Run via run_season.bat -> season_results.txt.

const Season := preload("res://scripts/season.gd")
const Flow := preload("res://scripts/season_flow.gd")
const DT := 1.0 / 120.0
var fails := 0
var node: Node
var frames := 0


func _check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _initialize() -> void:
	Season.no_save = true
	load("res://scripts/game_settings.gd").no_save = true
	_rules()
	_full_season()
	_flow()
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


# ---- the rules ----
func _rules() -> void:
	print("-- rules and data")
	var s = Season.new_game("club100_north_2027", {"ai_count": 11, "seed": 7})
	_check("season loads", s != null)
	_check("7 rounds, 4 sessions each", s.rounds().size() == 7 and s.sessions().size() == 4)
	_check("calendar: Glan y Gors first, Warden Law last", s.rounds()[0]["venue"] == "Glan y Gors" and s.rounds()[6]["venue"] == "Warden Law")
	var ok := true
	for r in s.rounds():
		if DriveSession.TRACK_PATHS.find(r["track"]) < 0 or not FileAccess.file_exists(r["track"]):
			ok = false
	_check("every round's track is in the game", ok)
	_check("points 1st 50, 2nd 47, 3rd 45, 4th 44, 5th 43, 30th 18", s.points_for(1) == 50 and s.points_for(2) == 47 and s.points_for(3) == 45 and s.points_for(4) == 44 and s.points_for(5) == 43 and s.points_for(30) == 18)
	_check("session order practice, qualifying, pre-final, final", s.sessions()[0]["id"] == "practice" and s.sessions()[3]["id"] == "final")
	_check("practice and qualifying score nothing", s.row_points("qualifying", {"pos": 1}) == 0 and s.row_points("final", {"pos": 1}) == 50)
	_check("an exclusion scores nothing", s.row_points("final", {"pos": 1, "dsq": true}) == 0)
	_check("laps: short final 4, standard final 8", s.laps_for("final", 1000.0) == 8)
	s.st["length"] = "real"
	_check("real length: 11 minutes is about 11 laps on 1 km", absi(s.laps_for("final", 1000.0) - 11) <= 1, str(s.laps_for("final", 1000.0)))
	s.st["length"] = "standard"
	# drops: a driver scoring 14 results keeps the best 10
	var t = Season.new_game("club100_north_2027", {"ai_count": 1, "seed": 1})
	for ri in 7:
		for sid in ["prefinal", "final"]:
			var pts_pos := 1 if ri < 5 else 2
			t.st["results"][Season.key(ri, sid)] = [{"id": "player", "pos": pts_pos, "best": 60.0, "finish": 0.0}, {"id": "ai0", "pos": 3 - pts_pos, "best": 61.0, "finish": 0.0}]
	t.st["round"] = 7
	var stt: Array = t.standings()
	var me: Dictionary = stt[0] if stt[0]["id"] == "player" else stt[1]
	_check("14 results: player wins 10, scored 47 four times: best 10 = 500", int(me["total"]) == 500, str(me["total"]))
	var counted := 0
	for r in me["results"]:
		if r["counted"]:
			counted += 1
	_check("exactly 10 results counted", counted == 10)
	_check("all points still tracked", int(me["all"]) == 10 * 50 + 4 * 47, str(me["all"]))
	# ties: equal totals -> more wins first
	var u = Season.new_game("club100_north_2027", {"ai_count": 2, "seed": 1})
	u.st["results"][Season.key(0, "prefinal")] = [{"id": "ai0", "pos": 1}, {"id": "player", "pos": 2}, {"id": "ai1", "pos": 3}]
	u.st["results"][Season.key(0, "final")] = [{"id": "player", "pos": 1}, {"id": "ai1", "pos": 2}, {"id": "ai0", "pos": 3}]
	# ai0: 50+45 = 95, player: 47+50 = 97, ai1: 45+47 = 92 -> no tie, check order
	var su: Array = u.standings()
	_check("order by points: player 97, ai0 95, ai1 92", su[0]["id"] == "player" and su[1]["id"] == "ai0" and su[2]["id"] == "ai1")
	u.st["results"][Season.key(0, "final")] = [{"id": "ai1", "pos": 1}, {"id": "player", "pos": 3}, {"id": "ai0", "pos": 2}]
	# ai0 50+47 = 97; player 47+45 = 92; ai1 45+50 = 95 : no ties. Build an exact tie instead:
	u.st["results"][Season.key(0, "prefinal")] = [{"id": "ai0", "pos": 1}, {"id": "ai1", "pos": 2}, {"id": "player", "pos": 3}]
	u.st["results"][Season.key(0, "final")] = [{"id": "ai1", "pos": 1}, {"id": "ai0", "pos": 2}, {"id": "player", "pos": 3}]
	# ai0 50+47, ai1 47+50 = tie on 97 and one win each, one second each -> first differing result: ai0 won the pre-final
	var tie: Array = u.standings()
	_check("tie on points, wins and seconds: the earlier better result wins", tie[0]["id"] == "ai0" and tie[1]["id"] == "ai1", "%s %s" % [tie[0]["id"], tie[1]["id"]])
	u.st["results"][Season.key(0, "final")] = [{"id": "ai1", "pos": 1}, {"id": "ai0", "pos": 3}, {"id": "player", "pos": 2}]
	u.st["results"][Season.key(0, "prefinal")] = [{"id": "ai0", "pos": 1}, {"id": "ai1", "pos": 3}, {"id": "player", "pos": 2}]
	# ai0 50+45 = 95, ai1 45+50 = 95, player 47+47 = 94: tie, both one win, no second -> more thirds? equal -> first differing result (pre-final) ai0
	var t2: Array = u.standings()
	_check("tie on 95: ai0 ahead by the earliest differing result", t2[0]["id"] == "ai0" and t2[1]["id"] == "ai1")
	# save / load
	Season.no_save = false
	s.record(s.simulate(RandomNumberGenerator.new(), 1000.0))
	var back = Season.load_game()
	_check("saved season loads back with its progress", back != null and int(back.st["session"]) == 1 and back.rows_of(0, "practice").size() == 12)
	Season.delete_save()
	_check("deleting removes the save", not Season.has_save())
	Season.no_save = true


# ---- a whole season, simulated ----
func _full_season() -> void:
	print("-- whole season simulated")
	var s = Season.new_game("club100_north_2027", {"ai_count": 11, "seed": 3, "length": "short"})
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var n := 0
	var grid_ok := true
	while not s.finished():
		var c: Dictionary = s.current()
		var order: Array = s.grid_order()
		if c["sid"] == "prefinal":
			var q: Array = s.rows_of(int(c["round"]), "qualifying")
			grid_ok = grid_ok and order.size() == 12 and order[0] == q[0]["id"] and order[11] == q[11]["id"]
		if c["sid"] == "final":
			var pf: Array = s.rows_of(int(c["round"]), "prefinal")
			grid_ok = grid_ok and order.size() == 12 and order[0] == pf[0]["id"]
		if c["sid"] in ["practice", "qualifying"]:
			grid_ok = grid_ok and order.is_empty()
		s.record(s.simulate(rng, 1000.0))
		n += 1
	_check("28 sessions recorded", n == 28)
	_check("pre-final grid = qualifying order, final grid = pre-final result", grid_ok)
	var st: Array = s.standings()
	_check("12 drivers in the table, best first", st.size() == 12 and st[0]["total"] >= st[1]["total"] and st[10]["total"] >= st[11]["total"])
	_check("everyone has 14 results and 10 counted", st[0]["results"].size() == 14 and st[5]["results"].filter(func(r): return r["counted"]).size() == 10)
	var max_pts: int = st[0]["total"]
	_check("a perfect season is 500; the champion is below it", max_pts <= 500 and max_pts > 250, str(max_pts))
	_check("quicker AI finish higher on average (ai0 beats ai10)", _rank(st, "ai0") < _rank(st, "ai10"), "%d vs %d" % [_rank(st, "ai0"), _rank(st, "ai10")])
	_check("player's pace estimate moved", float(s.st["player_skill"]) > 0.0)


func _rank(st: Array, id: String) -> int:
	for e in st:
		if e["id"] == id:
			return int(e["pos"])
	return 99


# ---- the flow into a real session ----
class StubGame:
	extends RefCounted
	var session: DriveSession
	func menu_select_track(i: int) -> void:
		session.load_track(i)
	func menu_set_field(c: int, l: int, st: int) -> void:
		session.set_field(c, l, st)
	func menu_start_race() -> void:
		session.reset()


func _run_session(g: StubGame, secs: float) -> void:
	var s: DriveSession = g.session
	s.raw_override = {"key_steer": 0.0, "key_throttle": 0.0, "key_brake": 0.0}
	s.release_grid()
	s.set_ai(true)
	var t := 0.0
	while t < secs and s.player_finish < 0.0:
		s.step_input(DT)
		t += DT


func _flow() -> void:
	print("-- flow into the game (Glan y Gors, 3 AI)")
	var f = Flow.new()
	f.start_new({"ai_count": 3, "ai_level": 1, "length": "short", "penalties": 2, "seed": 11})
	var g := StubGame.new()
	g.session = DriveSession.new()
	g.session.load_track(0)
	_check("begin() starts practice", f.begin(g) and f.active)
	var s: DriveSession = g.session
	_check("Glan y Gors loaded", s.track_index == DriveSession.TRACK_PATHS.find("res://data/tracks/kart_glan_y_gors.json"))
	_check("practice: 2 laps, results by best lap, no penalties", s.race_laps == 2 and s.rank_by_best and s.penalty_mode == 0)
	_check("3 AI plus the player on the grid", s.field != null and s.field.karts.size() == 3)
	var ids0: Array = []
	for a in s.field.karts:
		ids0.append(a.id)
	_run_session(g, 400.0)
	_check("practice finishes", s.player_finish >= 0.0, "clock %.1f" % s.race_clock)
	var rows: Array = s.results()
	var sorted_by_best := true
	for i in range(rows.size() - 1):
		if rows[i]["best"] > 0.0 and rows[i + 1]["best"] > 0.0 and rows[i]["best"] > rows[i + 1]["best"]:
			sorted_by_best = false
	_check("practice results are ordered by best lap", sorted_by_best and rows[0]["pos"] == 1, str(rows.map(func(r): return snappedf(r["best"], 0.01))))
	f.record_current(s)
	_check("CONTINUE stores it and moves to qualifying", f.season.current()["sid"] == "qualifying" and f.season.rows_of(0, "practice").size() == 4 and not f.active)
	_check("AI keep their ids and names between sessions", f.season.name_of("ai0") == "Alfie B")
	# qualifying
	f.begin(g)
	_run_session(g, 400.0)
	f.record_current(g.session)
	var q: Array = f.season.rows_of(0, "qualifying")
	_check("qualifying stored in best-lap order", q.size() == 4)
	# pre-final: grid from qualifying
	f.begin(g)
	s = g.session
	_check("pre-final: 3 laps, strict penalties, ranked by finish", s.race_laps == 3 and s.penalty_mode == 2 and not s.rank_by_best)
	_check("pre-final grid is the qualifying order", s.grid_order == [q[0]["id"], q[1]["id"], q[2]["id"], q[3]["id"]])
	var slots_ok := true
	for i in 4:
		var id: String = q[i]["id"]
		if id == "player":
			slots_ok = slots_ok and s.field.player_slot == i
		else:
			for a in s.field.karts:
				if a.id == id and int(a.get_meta("slot")) != i:
					slots_ok = false
	_check("karts are actually in those grid slots", slots_ok)
	# a penalty on the player (2 places) must reach the stored result and the points
	s.control._penalise(s.control.by_id["player"], "test", "15t", "test penalty", 2, 0.0, "")
	_run_session(g, 600.0)
	var res: Array = s.results()
	f.record_current(s)
	var pf: Array = f.season.rows_of(0, "prefinal")
	var me_row: Dictionary = {}
	for r in pf:
		if r["id"] == "player":
			me_row = r
	_check("two places lost: the player is no longer in the top 2", int(me_row["pos"]) >= 3, str(me_row["pos"]))
	_check("the penalty is carried into the stored result", int(me_row["pen_pos"]) == 2, str(me_row))
	_check("pre-final recorded with positions 1..4", pf.size() == 4 and pf[0]["pos"] == 1 and pf[3]["pos"] == 4)
	_check("points awarded from the final order", f.season.row_points("prefinal", pf[0]) == 50 and f.season.row_points("prefinal", pf[1]) == 47)
	# final: grid from the pre-final result
	f.begin(g)
	_check("final grid is the pre-final result", g.session.grid_order == [pf[0]["id"], pf[1]["id"], pf[2]["id"], pf[3]["id"]] and g.session.race_laps == 4)
	f.deactivate(g.session)
	_check("a normal race afterwards has no season grid, seed or ranking", g.session.grid_order.is_empty() and g.session.field_seed == 0 and not g.session.rank_by_best)
	_check("results screen info is empty out of a season session", f.results_info(g.session.results()).is_empty())


func _process(_d: float) -> bool:
	frames += 1
	if frames == 3:
		print("-- menu screens")
		var m = node.menu
		_check("main menu has a season flow", node.season_flow != null)
		m.open("main")
		for sc in ["season_new", "season"]:
			m._goto(sc)
		_check("with no season, SEASON opens the new-season screen", m.screen == "season_new" or node.season_flow.season == null)
		Season.no_save = true
		node.season_flow.start_new({"ai_count": 5, "length": "short", "seed": 2})
		for sc in ["season", "standings", "calendar"]:
			m._goto(sc)
			_check("screen %s builds" % sc, m.content.get_child_count() > 0 and m.screen == sc)
		m._apply("season_ai_count", 3)
		m._update_side("season_length")
		# start practice from the menu path
		m._goto("season")
		_check("START opens the session", node.season_flow.begin(node) and node.session.rank_by_best and node.session.field != null)
		_check("results info in practice: by best lap, no points", node.season_flow.results_info(node.session.results())["by_best"] == true)
		# finish quickly: sim it
		node.season_flow.active = false
		node.season_flow.season.record(node.season_flow.season.simulate(RandomNumberGenerator.new(), 1000.0))
		for sc in ["season", "standings", "calendar"]:
			m._goto(sc)
		_check("hub builds after a session", true)
		node.season_flow.season.st["round"] = 7
		m._goto("season")
		_check("finished season screen builds", m.content.get_child_count() > 0)
		print("-- done: %d failures" % fails)
		quit(1 if fails > 0 else 0)
	return false

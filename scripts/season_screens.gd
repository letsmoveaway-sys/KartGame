# Loaded with preload() (no class_name).
extends RefCounted
## The Season screens inside the main menu (scripts/game_menu.gd draws them with its own helpers so the look matches):
## "season" (the hub: next session, start, sim, standings, calendar), "standings", "calendar", "season_new".

const Season := preload("res://scripts/season.gd")

static var new_opts := {"ai_count": 11, "ai_level": 1, "length": "standard", "penalties": 1}
const LENGTHS := ["short", "standard", "real"]
const LENGTH_NAMES := ["Short", "Standard", "Real (11 min)"]
const LEVEL_NAMES := ["Rookie", "Club", "Fast", "Pro"]
const PEN_NAMES := ["Off", "Lenient", "Club 100 strict"]
static var _confirm_delete := false


static func build(m, screen: String) -> void:
	var f = m.game.season_flow
	if screen == "season" and f.season == null:
		f.load_saved()
	if f.season == null and screen != "season_new":
		screen = "season_new"
		m.screen = "season_new"
	match screen:
		"season": _hub(m, f)
		"standings": _standings(m, f.season)
		"calendar": _calendar(m, f.season)
		_: _new(m)


static func _side(m, title: String, text: String, track_path := "") -> void:
	m.side.visible = true
	m.side_map.visible = false
	if track_path != "":
		for t in m.tracks:
			if m.game.session.TRACK_PATHS[t["index"]] == track_path:
				m.side_map.visible = true
				m.side_map.set_track(t["track"])
	m.side_title.text = title
	m.side_text.text = text


static func _new(m) -> void:
	m._heading("NEW SEASON")
	m._btn("START SEASON", func():
		m.game.season_flow.start_new(new_opts)
		m._goto("season"), true)
	m._spacer(4)
	var counts: Array = []
	for n in range(1, 12):
		counts.append(str(n))
	m._selector("Opponents", counts, int(new_opts["ai_count"]) - 1, "season_ai_count")
	m._selector("AI pace", LEVEL_NAMES, int(new_opts["ai_level"]), "season_ai_level")
	m._selector("Sessions", LENGTH_NAMES, LENGTHS.find(str(new_opts["length"])), "season_length")
	m._selector("Penalties", PEN_NAMES, int(new_opts["penalties"]), "season_pen")
	m._spacer(4)
	m._btn("BACK", m._goto.bind("root"))
	_side(m, "CLUB 100 NORTH 2027", "Junior Super-Lightweight. Seven rounds from Glan y Gors in April to Warden Law in November; each weekend is Practice, Qualifying, Pre-Final and Trophy Final. Your points, the other drivers' points and your penalties carry through to the end.\n\nThe 2027 Junior regulations are not published yet, so the points table and tie-breaks are the 2021 Club 100 championship rules.")


static func apply(m, key: String, i: int) -> void:
	match key:
		"season_ai_count": new_opts["ai_count"] = i + 1
		"season_ai_level": new_opts["ai_level"] = i
		"season_length": new_opts["length"] = LENGTHS[i]
		"season_pen": new_opts["penalties"] = i
	hint(m, key)


static func hint(m, key: String) -> void:
	match key:
		"season_ai_count":
			_side(m, "OPPONENTS: %d" % int(new_opts["ai_count"]), "Other drivers in every session. The same drivers race you all season and score points.")
		"season_ai_level":
			_side(m, "AI PACE: " + LEVEL_NAMES[int(new_opts["ai_level"])].to_upper(), "How quick the field is. Club is a mixed grid; Pro is everyone at the limit.")
		"season_length":
			var txt := ["Practice 2 laps, Qualifying 3, Pre-Final 3, Final 4. A quick way through a season.", "Practice 3 laps, Qualifying 4, Pre-Final 5, Final 8.", "Every session lasts 11 minutes like the real thing, so about 11 laps on a 1 km track."]
			_side(m, "SESSIONS: " + LENGTH_NAMES[LENGTHS.find(str(new_opts["length"]))].to_upper(), txt[LENGTHS.find(str(new_opts["length"]))])
		"season_pen":
			_side(m, "PENALTIES: " + PEN_NAMES[int(new_opts["penalties"])].to_upper(), "Race control in the Pre-Final and Final. Practice and Qualifying have no penalties. Places lost to a penalty cost championship points.")


static func _hub(m, f) -> void:
	var s = f.season
	m._heading("SEASON  -  " + str(s.def["name"]).to_upper())
	if s.finished():
		var ps: Dictionary = s.player_standing()
		var top: Array = s.standings()
		m.content.add_child(m._label("Season complete. You finished P%d with %d points." % [int(ps.get("pos", 0)), int(ps.get("total", 0))], 22, m.pal["accent"], true))
		m._spacer(6)
		m._btn("STANDINGS", m._goto.bind("standings"), true)
		m._btn("CALENDAR AND RESULTS", m._goto.bind("calendar"))
		m._btn("NEW SEASON", func(): _delete_and_new(m))
		m._btn("BACK", m._goto.bind("root"))
		_side(m, "CHAMPION: " + str(top[0]["name"]).to_upper(), "%d points" % int(top[0]["total"]))
		return
	var c: Dictionary = s.current()
	var rounds: Array = s.rounds()
	m.content.add_child(m._label("%s of %d  -  %s  -  %s" % [c["round_name"], rounds.size(), c["venue"], Season.date_text(str(c["date"]))], 22, m.pal["text"], true))
	var sess_line: String = "Next: %s" % c["name"]
	m.content.add_child(m._label(sess_line, 22, m.pal["accent"], true))
	m._spacer(6)
	m._btn("START " + str(c["name"]).to_upper(), func():
		if f.begin(m.game):
			m.close(), true)
	m._btn("SIM THIS SESSION", func():
		_sim(m, f))
	m._btn("STANDINGS", m._goto.bind("standings"))
	m._btn("CALENDAR AND RESULTS", m._goto.bind("calendar"))
	m._btn("NEW SEASON", func(): _delete_and_new(m))
	m._btn("BACK", m._goto.bind("root"))
	var txt := ""
	if f.last.size() > 0:
		var me := 0
		for r in f.last["rows"]:
			if r["player"]:
				me = int(r["pos"])
		txt += "Last: %s at %s, you were P%d.\n\n" % [f.last["name"], f.last["venue"], me]
	var st: Array = s.standings()
	txt += "Championship:\n"
	for i in mini(5, st.size()):
		txt += "%d.  %s  -  %d pts\n" % [i + 1, st[i]["name"], st[i]["total"]]
	var ps2: Dictionary = s.player_standing()
	if int(ps2.get("pos", 0)) > 5:
		txt += "...\n%d.  YOU  -  %d pts\n" % [int(ps2["pos"]), int(ps2["total"])]
	var laps: int = s.laps_for(str(c["sid"]), 1000.0)
	_side(m, str(c["venue"]).to_upper(), "%s%s" % [txt, ("\n%s: %d laps, grid from %s." % [c["name"], laps, s.session_def(str(c["grid"]))["name"]]) if c["grid"] != "" else ""], str(c["track"]))


static func _delete_and_new(m) -> void:
	if not _confirm_delete:
		_confirm_delete = true
		m.side_title.text = "START AGAIN?"
		m.side_text.text = "This deletes the season you are in. Press NEW SEASON again to confirm."
		return
	_confirm_delete = false
	Season.delete_save()
	m.game.season_flow.season = null
	m._goto("season_new")


## Simulates the session instead of driving it (AI result for you too, from your pace so far).
static func _sim(m, f) -> void:
	var s = f.season
	var c: Dictionary = s.current()
	var len := 1000.0
	for t in m.tracks:
		if m.game.session.TRACK_PATHS[t["index"]] == str(c["track"]):
			len = float(t["length"])
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var rows: Array = s.simulate(rng, len)
	f.last = {"sid": c["sid"], "name": c["name"], "round_name": c["round_name"], "venue": c["venue"], "rows": rows}
	for r in rows:
		r["player"] = r["id"] == Season.PLAYER
		r["name"] = s.name_of(str(r["id"]))
	s.record(rows)
	m._goto("season")


static func _standings(m, s) -> void:
	m._heading("CHAMPIONSHIP STANDINGS")
	var sc: Array = s.scoring_sessions()
	var best_n := int(s.def["count_best"])
	m.content.add_child(m._label("Best %d of %d finals count (%d run so far). Dropped scores are in brackets." % [best_n, s.rounds().size() * s.def["scoring"].size(), sc.size()], 16, m.pal["muted"]))
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 20)
	g.add_theme_constant_override("v_separation", 3)
	m.content.add_child(g)
	for h in ["", "DRIVER", "POINTS", "RESULTS"]:
		g.add_child(m._label(h, 15, m.pal["muted"]))
	for e in s.standings():
		var me: bool = e["id"] == Season.PLAYER
		var col: Color = Color(1.0, 0.9, 0.3) if me else m.pal["text"]
		g.add_child(m._label(str(e["pos"]), 20, col))
		g.add_child(m._label(str(e["name"]), 20, col))
		g.add_child(m._label(str(e["total"]), 20, col))
		var parts: Array = []
		for r in e["results"]:
			parts.append(str(r["pts"]) if r["counted"] else "(%d)" % int(r["pts"]))
		var rl: Label = m._label(" ".join(parts), 14, m.pal["muted"])
		g.add_child(rl)
	m._spacer()
	m._btn("BACK", m._goto.bind("season"), true)
	_side(m, "POINTS", "1st 50, 2nd 47, 3rd 45, 4th 44, then one less a place down to 18 for 30th. Pre-Final and Trophy Final both score.\n\nTies: most wins, then most seconds, and so on, then the first result where the two differ.")


static func _calendar(m, s) -> void:
	m._heading("CALENDAR AND RESULTS")
	var g := GridContainer.new()
	g.columns = 5
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 4)
	m.content.add_child(g)
	for h in ["ROUND", "VENUE", "DATE", "YOU", "WINNER"]:
		g.add_child(m._label(h, 15, m.pal["muted"]))
	var cur: int = int(s.st["round"])
	for i in s.rounds().size():
		var r: Dictionary = s.rounds()[i]
		var done: bool = i < cur
		var col: Color = m.pal["text"] if (done or i == cur) else m.pal["muted"]
		g.add_child(m._label(("> " if i == cur and not s.finished() else "") + str(r["name"]), 18, col))
		g.add_child(m._label(str(r["venue"]), 18, col))
		g.add_child(m._label(Season.date_text(str(r["date"])), 18, col))
		var mine := ""
		var winner := ""
		var fin: Array = s.rows_of(i, "final")
		if not fin.is_empty():
			for row in fin:
				if row["id"] == Season.PLAYER:
					mine = "P%d, %d pts" % [int(row["pos"]), s.round_points(i, Season.PLAYER)]
			winner = s.name_of(str(fin[0]["id"]))
		elif i == cur:
			mine = "%d of %d sessions" % [int(s.st["session"]), s.sessions().size()]
		g.add_child(m._label(mine, 18, col))
		g.add_child(m._label(winner, 18, col))
	m._spacer()
	m._btn("BACK", m._goto.bind("season"), true)
	_side(m, "2027 CALENDAR", "Dates are the Junior Super-Lightweight days. The two Academy days at Shenington are not scored and Shenington is not in the game yet.")

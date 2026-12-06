# Loaded with preload() (no class_name).
extends RefCounted
## Season mode: the rules and the book-keeping, with no scenes in it so it can be tested headless and reused by Story mode.
## A season is a DEFINITION (data/seasons/*.json: calendar, sessions, points table, drops) plus a STATE (who is in it,
## which session is next, every recorded result). The state saves to user://season.json.
##
## Club 100 North 2027 (Junior Super-Lightweight): seven rounds, each Practice, Qualifying, Pre-Final, Trophy Final.
## The Pre-Final grid is the qualifying order, the Final grid is the Pre-Final result. The 14 finals (7 Pre-Finals and
## 7 Finals) score points and the best 10 count. Ties: most wins, then most seconds and so on, then the first
## result that differs. Points table and tie-breaks are the Club100 2021 championship rules (the 2027 Junior regulations
## are not published yet), so they live in the JSON and can be changed there.

const DEF_DIR := "res://data/seasons/"
const SAVE_PATH := "user://season.json"
const PLAYER := "player"
const EST_SPEED := 16.5          # m/s, average over a lap, used to turn "11 minutes" into a lap count
const VERSION := 1

static var no_save := false      # tests set this so they never touch the real save

var def: Dictionary = {}
var st: Dictionary = {}          # the saved state, see new_game()


static func definition_ids() -> Array:
	return ["club100_north_2027"]


static func load_definition(id: String) -> Dictionary:
	var f := FileAccess.open(DEF_DIR + id + ".json", FileAccess.READ)
	if f == null:
		return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if typeof(d) == TYPE_DICTIONARY else {}


## Starts a fresh season. opts: ai_count (1..11), ai_level (0..3), length ("short"/"standard"/"real"), penalties (0..2), seed.
static func new_game(id: String, opts := {}):
	var s = load("res://scripts/season.gd").new()
	s.def = load_definition(id)
	if s.def.is_empty():
		return null
	var count := clampi(int(opts.get("ai_count", 11)), 1, 11)
	var names := {}
	var ai_names: Array = load("res://scripts/ai_field.gd").NAMES
	for k in count:
		names["ai%d" % k] = str(ai_names[k % ai_names.size()])
	names[PLAYER] = "YOU"
	s.st = {
		"version": VERSION, "id": id, "seed": int(opts.get("seed", Time.get_ticks_usec() % 1000000 + 1)),
		"ai_count": count, "ai_level": clampi(int(opts.get("ai_level", 1)), 0, 3),
		"length": str(opts.get("length", "standard")), "penalties": clampi(int(opts.get("penalties", 1)), 0, 2),
		"names": names, "player_skill": -1.0,
		"round": 0, "session": 0,
		"results": {},   # "round/session id" -> Array of rows (see record())
	}
	s.save()
	return s


static func load_game():
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return null
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY or not d.has("id") or int(d.get("version", 0)) != VERSION:
		return null
	var s = load("res://scripts/season.gd").new()
	s.def = load_definition(str(d["id"]))
	if s.def.is_empty():
		return null
	s.st = d
	return s


static func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


static func delete_save() -> void:
	if not no_save and FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


func save() -> void:
	if no_save:
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(st))


# ---------------------------------------------------------------- calendar and session order

func rounds() -> Array:
	return def["rounds"]


func sessions() -> Array:
	return def["sessions"]


func session_def(sid: String) -> Dictionary:
	for s in sessions():
		if s["id"] == sid:
			return s
	return {}


func finished() -> bool:
	return int(st["round"]) >= rounds().size()


## The next thing to drive: {round (index), session (index), sid, name, round_name, venue, date, track, laps, kind, points}.
func current() -> Dictionary:
	if finished():
		return {}
	var r: Dictionary = rounds()[int(st["round"])]
	var sd: Dictionary = sessions()[int(st["session"])]
	return {"round": int(st["round"]), "session": int(st["session"]), "sid": sd["id"], "name": sd["name"],
		"round_name": r["name"], "venue": r["venue"], "date": r["date"], "track": r["track"],
		"kind": sd["kind"], "points": bool(sd["points"]), "grid": str(sd["grid"]),
		"laps": laps_for(sd["id"], 1000.0)}


## Laps for a session. The lap length matters only for the "N minutes" style; callers that know the track pass it.
func laps_for(sid: String, track_length: float) -> int:
	var L: Dictionary = def["lengths"].get(str(st["length"]), def["lengths"]["standard"])
	if L.has("minutes"):
		var lap_s: float = maxf(track_length, 300.0) / EST_SPEED
		return maxi(3, int(round(float(L["minutes"]) * 60.0 / lap_s)))
	return int(L.get(sid, 3))


func advance() -> void:
	st["session"] = int(st["session"]) + 1
	if int(st["session"]) >= sessions().size():
		st["session"] = 0
		st["round"] = int(st["round"]) + 1


static func key(round_i: int, sid: String) -> String:
	return "%d/%s" % [round_i, sid]


func rows_of(round_i: int, sid: String) -> Array:
	return st["results"].get(key(round_i, sid), [])


## Everyone, in id order: the player first.
func ids() -> Array:
	var a: Array = [PLAYER]
	for k in int(st["ai_count"]):
		a.append("ai%d" % k)
	return a


func name_of(id: String) -> String:
	return str(st["names"].get(id, id))


## Grid for the current session as a list of ids, pole first. Practice and qualifying use the default grid (empty list).
func grid_order() -> Array:
	var c := current()
	if c.is_empty() or c["grid"] == "":
		return []
	var order: Array = []
	for r in rows_of(int(c["round"]), str(c["grid"])):
		order.append(r["id"])
	return order if order.size() == int(st["ai_count"]) + 1 else []


## Seed handed to the AI field so the same drivers keep the same pace all season.
func field_seed() -> int:
	return int(st["seed"])


# ---------------------------------------------------------------- results

## Stores a finished session and moves on. rows come from DriveSession.results() (already ordered, penalties applied):
## each {id, pos, best, finish, pen_secs, pen_pos, laps}. Anything not a row field is dropped.
func record(rows: Array) -> void:
	if finished():
		return
	var c := current()
	var out: Array = []
	for r in rows:
		var id := str(r.get("id", ""))
		if id == "":
			id = PLAYER if bool(r.get("player", false)) else str(r.get("name", ""))
		out.append({"id": id, "pos": int(r["pos"]), "best": float(r.get("best", -1.0)), "finish": float(r.get("finish", -1.0)),
			"pen_secs": float(r.get("pen_secs", 0.0)), "pen_pos": int(r.get("pen_pos", 0)), "laps": int(r.get("laps", 0)),
			"dsq": bool(r.get("dsq", false))})
	out.sort_custom(func(a, b): return int(a["pos"]) < int(b["pos"]))
	st["results"][key(int(c["round"]), str(c["sid"]))] = out
	_learn_player_skill(out)
	advance()
	save()


func points_for(pos: int) -> int:
	var t: Array = def["points"]
	if pos < 1:
		return 0
	return int(t[mini(pos, t.size()) - 1]) if pos <= t.size() else maxi(1, int(t[t.size() - 1]) - (pos - t.size()))


## Points a row earned in a session (0 for sessions that do not score, and for an exclusion).
func row_points(sid: String, row: Dictionary) -> int:
	if not (sid in def["scoring"]) or bool(row.get("dsq", false)):
		return 0
	return points_for(int(row["pos"]))


## Every scoring result so far, in the order they were driven: [{round, sid, rows}].
func scoring_sessions() -> Array:
	var out: Array = []
	for ri in rounds().size():
		for sid in def["scoring"]:
			var rows := rows_of(ri, str(sid))
			if not rows.is_empty():
				out.append({"round": ri, "sid": str(sid), "rows": rows})
	return out


## The championship table, best first. Each: {id, name, total (best N), all (every point scored), results: [{pts, pos, counted}],
## wins (positions 1..n counts), pos}. count_best of the finals count; the rest are dropped (lowest first, the latest drops first on a tie).
func standings() -> Array:
	var sc := scoring_sessions()
	var best_n := int(def["count_best"])
	var out: Array = []
	for id in ids():
		var res: Array = []
		for s in sc:
			var found := false
			for r in s["rows"]:
				if r["id"] == id:
					res.append({"pts": row_points(s["sid"], r), "pos": int(r["pos"]), "counted": false, "round": s["round"], "sid": s["sid"]})
					found = true
			if not found:
				res.append({"pts": 0, "pos": 99, "counted": false, "round": s["round"], "sid": s["sid"]})
		var idx := range(res.size())
		idx.sort_custom(func(a, b):
			if res[a]["pts"] != res[b]["pts"]:
				return res[a]["pts"] > res[b]["pts"]
			return a < b)
		var total := 0
		var all_pts := 0
		var places := []
		places.resize(ids().size() + 1)
		places.fill(0)
		for r in res:
			all_pts += int(r["pts"])
			if int(r["pos"]) < places.size():
				places[int(r["pos"])] += 1
		for k in mini(best_n, idx.size()):
			res[idx[k]]["counted"] = true
			total += int(res[idx[k]]["pts"])
		out.append({"id": id, "name": name_of(id), "total": total, "all": all_pts, "results": res, "places": places})
	out.sort_custom(_standing_less)
	for i in out.size():
		out[i]["pos"] = i + 1
	return out


## Higher total first; then most 1sts, most 2nds and so on; then the earliest result where the two differ (better position wins).
func _standing_less(a: Dictionary, b: Dictionary) -> bool:
	if a["total"] != b["total"]:
		return a["total"] > b["total"]
	var pa: Array = a["places"]
	var pb: Array = b["places"]
	for i in range(1, pa.size()):
		if pa[i] != pb[i]:
			return pa[i] > pb[i]
	var ra: Array = a["results"]
	var rb: Array = b["results"]
	for i in mini(ra.size(), rb.size()):
		if ra[i]["pos"] != rb[i]["pos"]:
			return ra[i]["pos"] < rb[i]["pos"]
	return str(a["id"]) < str(b["id"])


func player_standing() -> Dictionary:
	for s in standings():
		if s["id"] == PLAYER:
			return s
	return {}


## Points one competitor scored at one round (both finals), for the calendar view.
func round_points(round_i: int, id: String) -> int:
	var t := 0
	for sid in def["scoring"]:
		for r in rows_of(round_i, str(sid)):
			if r["id"] == id:
				t += row_points(str(sid), r)
	return t


# ---------------------------------------------------------------- the AI's pace and simulated sessions

## Pace of AI k at this season's level: the same spread AIField uses, 1.0 = quickest possible.
func ai_skill(k: int) -> float:
	var lv: Array = load("res://scripts/ai_field.gd").LEVELS[int(st["ai_level"])]
	var n := int(st["ai_count"])
	return lerpf(float(lv[1]), float(lv[0]), float(k) / maxf(n - 1, 1))


func player_skill() -> float:
	var ps := float(st["player_skill"])
	if ps > 0.0:
		return ps
	return ai_skill(int(st["ai_count"]) / 2)   # a new player is assumed to be mid-field


## After a driven session the player's pace estimate moves towards the skill that matches the place they got.
func _learn_player_skill(rows: Array) -> void:
	var n := rows.size()
	if n < 2:
		return
	for r in rows:
		if r["id"] == PLAYER:
			var p := int(r["pos"]) - 1
			var implied := lerpf(ai_skill(0) + 0.004, ai_skill(int(st["ai_count"]) - 1) - 0.004, clampf(float(p) / float(n - 1), 0.0, 1.0))
			st["player_skill"] = lerpf(player_skill(), implied, 0.5)


## Result rows for the current session without driving it (the SIM button, and the tests). The player is rated by
## player_skill() so a player who keeps winning keeps simulating well. Returns rows in DriveSession.results() shape.
func simulate(rng: RandomNumberGenerator, track_length := 1000.0) -> Array:
	var c := current()
	var list: Array = []
	var base_lap := track_length / EST_SPEED
	for id in ids():
		var skill := player_skill() if id == PLAYER else ai_skill(int(str(id).substr(2)))
		var perf := skill + rng.randfn(0.0, 0.010)
		list.append({"id": id, "perf": perf})
	if c["grid"] != "" and not grid_order().is_empty():
		# a race starts in grid order: the front row gets a small head start
		var order := grid_order()
		for e in list:
			e["perf"] = float(e["perf"]) + 0.004 * float(order.size() - order.find(e["id"])) / float(order.size())
	list.sort_custom(func(a, b): return a["perf"] > b["perf"])
	var rows: Array = []
	var laps := int(c["laps"])
	for i in list.size():
		var best: float = base_lap / float(list[i]["perf"]) * 0.97
		rows.append({"id": list[i]["id"], "pos": i + 1, "best": best,
			"finish": best * (laps + 0.4) if c["kind"] == "race" else -1.0, "pen_secs": 0.0, "pen_pos": 0, "laps": laps})
	return rows


# ---------------------------------------------------------------- text for the menus

static func date_text(iso: String) -> String:
	var p := iso.split("-")
	if p.size() != 3:
		return iso
	var months := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%d %s %s" % [int(p[2]), months[clampi(int(p[1]) - 1, 0, 11)], p[0]]

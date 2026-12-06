# Loaded with preload() (no class_name).
extends RefCounted
## Season mode inside the game: turns the season's next session into a normal race on the right track with the right grid,
## and stores the result when the player presses CONTINUE on the results screen. The rules and book-keeping are in
## season.gd; this file only touches the session. `game` is main3d (or any object with the same four menu_* methods).

const Season := preload("res://scripts/season.gd")

var season = null            # Season, or null when no season is loaded
var active := false          # a season session is on track or on the results screen right now
var last := {}               # the session just recorded: {sid, name, round_name, venue, rows}


func load_saved() -> bool:
	season = Season.load_game()
	return season != null


func start_new(opts: Dictionary) -> void:
	season = Season.new_game("club100_north_2027", opts)


func track_index(path: String) -> int:
	return DriveSession.TRACK_PATHS.find(path)


## Sets up the next session on the game and starts it (lights sequence included).
func begin(game) -> bool:
	if season == null or season.finished():
		return false
	var c: Dictionary = season.current()
	var ti := track_index(str(c["track"]))
	if ti < 0:
		return false
	var s = game.session
	if s.track_index != ti:
		game.menu_select_track(ti)
	apply(s)
	game.menu_set_field(int(season.st["ai_count"]), int(season.st["ai_level"]), 2)
	game.menu_start_race()
	active = true
	return true


## The session-only part of begin() (laps, penalties, grid, seed). The track must already be loaded.
func apply(s) -> void:
	var c: Dictionary = season.current()
	s.race_laps = season.laps_for(str(c["sid"]), s.track.length)
	s.penalty_mode = int(season.st["penalties"]) if c["kind"] == "race" else 0
	s.rank_by_best = c["kind"] == "best"
	s.settle_all = true
	s.field_seed = season.field_seed()
	s.grid_order = season.grid_order()


## Back to ordinary racing: the next plain race has no season grid, seed or ranking.
func deactivate(s) -> void:
	active = false
	s.rank_by_best = false
	s.settle_all = false
	s.field_seed = 0
	s.grid_order = []


## Stores the session shown on the results screen and moves the season on. Called by the CONTINUE button.
func record_current(s) -> void:
	if season == null or season.finished() or not active:
		return
	var c: Dictionary = season.current()
	var rows: Array = s.results()
	last = {"sid": c["sid"], "name": c["name"], "round_name": c["round_name"], "venue": c["venue"], "rows": rows}
	season.record(rows)
	active = false


## What the results screen needs in season mode: {title, points {id: pts}}. Empty when not in a season session.
func results_info(rows: Array) -> Dictionary:
	if season == null or not active or season.finished():
		return {}
	var c: Dictionary = season.current()
	var pts := {}
	for r in rows:
		var id := str(r.get("id", ""))
		pts[id] = season.row_points(str(c["sid"]), {"pos": r["pos"]}) if c["points"] else -1
	return {"title": "%s  -  %s  -  %s" % [str(c["name"]).to_upper(), str(c["round_name"]).to_upper(), str(c["venue"]).to_upper()],
		"points": pts, "by_best": c["kind"] == "best", "scores": c["points"]}

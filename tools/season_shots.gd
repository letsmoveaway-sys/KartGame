extends SceneTree
## Screenshots of the Season screens into res://shots/season/. Needs a real window (not --headless): run_season_shots.bat.
const GameSettings := preload("res://scripts/game_settings.gd")
const Season := preload("res://scripts/season.gd")
var node: Node
var frames := 0
var step := 0


func _initialize() -> void:
	GameSettings.no_save = true
	Season.no_save = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://shots/season"))
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _snap(n: String) -> void:
	root.get_texture().get_image().save_png("res://shots/season/" + n + ".png")


func _process(_d: float) -> bool:
	frames += 1
	if frames < 20 or frames % 8 != 0:
		return false
	var m = node.menu
	var f = node.season_flow
	match step:
		0:
			m.open("main")
		1:
			m._goto("season_new")
		2:
			_snap("season_new")
			f.start_new({"ai_count": 11, "length": "short", "seed": 4})
			var rng := RandomNumberGenerator.new()
			rng.seed = 9
			for i in 11:   # two and a half rounds
				f.season.record(f.season.simulate(rng, 1000.0))
			m._goto("season")
		3:
			_snap("season_hub")
			m._goto("standings")
		4:
			_snap("season_standings")
			m._goto("calendar")
		5:
			_snap("season_calendar")
			m._goto("season")
		6:
			f.begin(node)    # next session: qualifying (round 3 starts at the 12th session)
			m.close()
			node.session.release_grid()
			node.session.set_ai(true)
			for i in 60000:
				node.session.step_input(1.0 / 120.0)
				if node.session.player_finish >= 0.0:
					break
		7:
			node.results_ui.state = "panel"
			node.results_ui.panel.visible = true
		9:
			_snap("season_results")
			quit()
	step += 1
	return false

extends SceneTree
## Screenshots of the penalty flags, the Setup option and the results list into res://shots/pen_*.png. Needs a real window.
## Run via run_penalty_shots.bat.
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var step := 0


func _initialize() -> void:
	GameSettings.no_save = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://shots"))
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _snap(n: String) -> void:
	root.get_texture().get_image().save_png("res://shots/" + n + ".png")


func _process(_d: float) -> bool:
	frames += 1
	if frames < 20 or frames % 6 != 0:
		return false
	var m = node.menu
	var s = node.session
	match step:
		0:
			m.open("pause")
			m._goto("setup")
		1:
			m._apply("penalties", 2)
			m._rebuild()
			m._goto("setup")
		2:
			_snap("pen_menu_setup")
			m.close()
			s.raw_override = {"key_steer": 0.0, "key_throttle": 0.0, "key_brake": 0.0}
			node.menu_set_race(1)
			node.menu_set_field(5, 1, 1)
			s.release_grid()
			s.set_ai(true)
		3:
			for i in 120 * 20:
				s.step_input(1.0 / 120.0)
			var c = s.control
			c._penalise(c.by_id["player"], "track_limits", "15t", "Track limits: warning 1 of 2", 0, 0.0, "bw")
			c._penalise(c.by_id["ai1"], "contact", "15b", "Forced YOU off the track", 4, 0.0, "bw")
		4:
			_snap("pen_flag_warning")
			var c = s.control
			c._penalise(c.by_id["player"], "blocking", "15m", "Blocking: changed direction more than once on a straight", 0, 10.0, "black")
		5:
			_snap("pen_flag_black")
			node._set_style(1)
		6:
			_snap("pen_flag_arcade")
			node._set_style(0)
			var n := 0
			while s.player_finish < 0.0 and n < 120 * 300:
				s.step_input(1.0 / 120.0)
				n += 1
		7:
			for i in 120 * 20:
				s.step_input(1.0 / 120.0)
		8, 9, 10, 11:
			node._check_finish()
		12:
			if node.results_ui.state != "panel":
				step -= 1
				return false
			_snap("pen_results")
			quit()
	step += 1
	return false

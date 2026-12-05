extends SceneTree
## Screenshots of the AI grid, a race and the Setup screen into res://shots/ai_*.png. Needs a real window (not --headless).
## Run via run_ai_shots.bat.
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


func _advance(seconds: float) -> void:
	# Runs the race faster than real time: the game's own physics tick plus the opponents, with the player on the K1 AI.
	for i in int(seconds * 120.0):
		node.session.step_input(1.0 / 120.0)


func _process(_d: float) -> bool:
	frames += 1
	if frames < 20 or frames % 6 != 0:
		return false
	var m = node.menu
	match step:
		0:
			m.open("pause")
			m._goto("setup")
		1:
			m._apply("ai_count", 8)
			m._rebuild()
			m._goto("setup")
		2:
			_snap("ai_menu_setup")
			m.close()
			node.cam_mode = 0
		3:
			node.session.raw_override = {"key_steer": 0.0, "key_throttle": 0.0, "key_brake": 0.0}
		4:
			_snap("ai_grid_chase")
		5:
			node.cam_mode = 1
		6:
			_snap("ai_grid_behind")
			node.cam_mode = 0
			node.session.release_grid()
			node.session.set_ai(true)
		7:
			_advance(3.0)
		8:
			_snap("ai_start_3s")
		9:
			_advance(25.0)
		10:
			_snap("ai_race_25s")
		11:
			node.session.set_ai(false)
			node._set_style(1)
		12:
			_snap("ai_race_arcade")
			node._set_style(0)
			node.cam_mode = 2
		13:
			_snap("ai_driver_view")
			node.cam_mode = 0
			node.menu_set_race(1)
			node.session.race_laps = 1
			node.session.release_grid()
			node.session.set_ai(true)
		14:
			var n := 0
			while node.session.player_finish < 0.0 and n < 120 * 200:
				node.session.step_input(1.0 / 120.0)
				n += 1
		15:
			_snap("ai_flag")
		16:
			_snap("ai_flag2")
		17, 18, 19, 20:
			pass
		21:
			if node.results_ui.state != "panel":
				step -= 1
				return false

			_snap("ai_results")
			node.menu_closed()
			m.open("pause")
			m._goto("setup")
		22:
			_snap("ai_menu_setup2")
			print("contacts: ", node.session.field.contacts, "  finish: ", node.session.player_finish)
			quit()
	step += 1
	return false

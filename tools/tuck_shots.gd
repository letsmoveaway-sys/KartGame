extends SceneTree
## Screenshots of the tuck and the slipstream (HUD shows TOW and TUCK) into res://shots/tuck_*.png. Needs a real window.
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
	var s = node.session
	match step:
		0:
			node.menu_set_field(5, 2, 2)
			node.menu_set_race(0)
			s.raw_override = {"key_steer": 0.0, "key_throttle": 1.0, "key_brake": 0.0, "tuck": 0.0}
			s.release_grid()
		1:
			for i in 360:
				s.step_input(1.0 / 120.0)
		2:
			_snap("tuck_up")
			s.raw_override["tuck"] = 1.0
			for i in 120:
				s.step_input(1.0 / 120.0)
		3:
			node.cam_mode = 0
		4:
			_snap("tuck_down")
			node.cam_mode = 1
		5:
			_snap("tuck_behind_head")
			print("tuck ", s.kart.tuck, " draft ", s.kart.draft)
			quit()
	step += 1
	return false

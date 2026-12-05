extends SceneTree
## Screenshots of the main menu, setup, pause menu and the HUD track map into res://shots/. Needs a real window (not --headless).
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
	if frames < 20 or frames % 8 != 0:
		return false
	var m = node.menu
	match step:
		0:
			m.open("main")
		1:
			_snap("menu_main_photo")
			m._goto("setup")
		2:
			_snap("menu_setup_photo")
			m._apply("look", 1)
		3:
			m._goto("setup")
		4:
			_snap("menu_setup_arcade")
			m._goto("controls")
		5:
			_snap("menu_controls_arcade")
			m._goto("root")
			m.mode = "pause"
			m._rebuild()
		6:
			_snap("menu_pause_arcade")
			m._apply("look", 0)
		7:
			m.close()
			node.session.kart.reset(node.track.point_at(300.0), node.track.tangent_at_s(300.0).angle())
			node.kart.speed = 14.0 if "speed" in node.kart else 0.0
		8:
			node.track_map.set_marker("ghost", node.track.point_at(380.0), 0.5, Color(0.2, 0.9, 1.0), "GHOST")
			node.track_map.set_marker("ai1", node.track.point_at(260.0), 0.5, Color(1.0, 0.8, 0.1), "")
		9:
			_snap("hud_map_photo")
			node._set_style(1)
		10:
			_snap("hud_map_arcade")
			quit()
	step += 1
	return false

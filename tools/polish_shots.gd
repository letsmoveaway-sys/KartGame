extends SceneTree
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var step := 0
func _initialize() -> void:
	GameSettings.no_save = true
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
		0: _snap("polish_main")
		1: m.open("pause"); m._goto("setup")
		2: _snap("polish_setup")
		3: m._goto("controls")
		4: _snap("polish_controls")
		5: m.close(); node.cam_mode = 0
		6: pass
		7: _snap("polish_hud_chase")
		8: node.session.kart.velocity = Vector2.from_angle(node.session.kart.heading) * 22.0
		9: pass
		10: _snap("polish_hud_moving")
		_: quit()
	step += 1
	return false

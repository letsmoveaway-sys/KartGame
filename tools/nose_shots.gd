extends SceneTree
## Nose-camera screenshots on Silverstone GP at the same spots as reference/m1a/real_*.png, for look comparison.
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var step := 0
func _initialize() -> void:
	GameSettings.no_save = true
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)
func _process(_d: float) -> bool:
	frames += 1
	if frames < 30 or frames % 6 != 0:
		return false
	var s = node.session
	var spots := [150.0, 330.0, 520.0, 760.0]
	if step == 0:
		node.menu.close() if node.menu.visible else null
		node.menu_select_track(0)
		node.menu_set_field(0, 1, 2)
		node.cam_mode = 1
		node.menu_set_camera(1)
	elif step >= 1 and step <= spots.size() * 3:
		var k := (step - 1) / 3
		var ph := (step - 1) % 3
		if ph == 0:
			var d: float = spots[k]
			var p: Vector2 = node.track.point_at(d)
			var q: Vector2 = node.track.point_at(d + 3.0)
			s.kart.position = p
			s.kart.heading = (q - p).angle()
			s.kart.velocity = (q - p).normalized() * 20.0
			s.kart.speed = 20.0
		elif ph == 2:
			root.get_texture().get_image().save_png("res://shots_real/nose_%d.png" % int(spots[k]))
	else:
		quit()
	step += 1
	return false

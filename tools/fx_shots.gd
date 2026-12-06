extends SceneTree
## Tyre smoke and dust screenshots (physics frozen, state forced), plus the frame straight after a track switch.
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var step := 0
func _initialize() -> void:
	GameSettings.no_save = true
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)
func _snap(n: String) -> void:
	root.get_texture().get_image().save_png("res://shots_real/" + n + ".png")
func _process(_d: float) -> bool:
	frames += 1
	if frames < 30:
		return false
	var s = node.session
	var k = s.kart
	if step == 0:
		node.menu.close() if node.menu.visible else null
		node.menu_set_field(0, 1, 2)
		node.set_physics_process(false)
		node.cam_mode = 0
		var p: Vector2 = node.track.point_at(300.0)
		var q: Vector2 = node.track.point_at(303.0)
		k.position = p
		k.heading = (q - p).angle()
		node.chase_ready = false
	if step < 80:
		k.position += Vector2.from_angle(k.heading) * 0.15
		k.speed = 13.0
		k.velocity = Vector2.from_angle(k.heading) * 13.0
		k.slip_rear = 0.38 if step < 40 else 0.0
		k.throttle = 1.0
		if step >= 40:
			s.surface_id = 4
		if step == 38:
			_snap("fx_smoke")
	elif step == 80:
		_snap("fx_dust")
	elif step == 81:
		node.menu_select_track(2)
		_snap("switch_0")
	elif step == 83:
		_snap("switch_2")
	elif step == 86:
		_snap("switch_5")
	elif step > 90:
		quit()
	step += 1
	return false

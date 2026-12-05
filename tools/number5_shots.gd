extends SceneTree
## Screenshots for the trees / buildings / tarmac pass: shots_n5/ (tag from KG_TAG).
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var step := 0
func _initialize() -> void:
	GameSettings.no_save = true
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)
func _snap(n: String) -> void:
	root.get_texture().get_image().save_png("res://shots_n5/" + OS.get_environment("KG_TAG") + n + ".png")
func _process(_d: float) -> bool:
	frames += 1
	if frames < 20 or frames % 8 != 0:
		return false
	var s = node.session
	match step:
		0:
			node.menu.close() if node.menu.visible else null
			node.cam_mode = 0
		2: _snap("_a")
		3:
			s.kart.velocity = Vector2.from_angle(s.kart.heading) * 22.0
			node.cam_mode = 2 if false else node.cam_mode
		5: _snap("_b")
		6:
			var tp := Vector3(-60.0, 12.0, -20.0)
			node.cam.global_position = s.kart.position.x * Vector3.RIGHT + Vector3(0, 9, 0) + Vector3.BACK * s.kart.position.y + Vector3(25, 0, 55)
			node.cam.look_at(Vector3(s.kart.position.x, 6, s.kart.position.y + 100.0))
		8: _snap("_c")
		9:
			var lo := Vector2(INF, INF)
			var hi := Vector2(-INF, -INF)
			for p in node.track.points:
				lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
				hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
			var c := (lo + hi) * 0.5
			var south := c.y + (hi.y - lo.y) * 0.5 + 75.0
			node.cam.global_position = Vector3(c.x - 70.0, 5.0, south - 50.0)
			node.cam.look_at(Vector3(c.x - 110.0, 7.0, south + 10.0))
			node.set_process(false)
		11: _snap("_d")
		12:
			var lo2 := Vector2(INF, INF)
			var hi2 := Vector2(-INF, -INF)
			for p in node.track.points:
				lo2 = Vector2(minf(lo2.x, p.x), minf(lo2.y, p.y))
				hi2 = Vector2(maxf(hi2.x, p.x), maxf(hi2.y, p.y))
			var c2 := (lo2 + hi2) * 0.5
			var south2 := c2.y + (hi2.y - lo2.y) * 0.5 + 75.0
			node.cam.global_position = Vector3(c2.x + 80.0, 4.0, south2 - 25.0)
			node.cam.look_at(Vector3(c2.x + 95.0, 4.0, south2 + 10.0))
			node.set_process(false)
		14: _snap("_e")
		_:
			if step > 14:
				quit()
	step += 1
	return false

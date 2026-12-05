extends SceneTree
## Windowed screenshots of each replay shot (shots_replay/).
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var step := 0
func _initialize() -> void:
	GameSettings.no_save = true
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)
func _snap(n: String) -> void:
	root.get_texture().get_image().save_png("res://shots_replay/" + n + ".png")
func _process(_d: float) -> bool:
	frames += 1
	if frames < 20:
		return false
	var s = node.session
	var r = node.replay
	if step == 0:
		s.set_field(5, 1, 2)
		node._field_visible()
		s.release_grid()
		s.set_ai(true)
		r.clear()
		for i in 120 * 25:
			s.step_input(1.0 / 120.0)
			r.record()
		r.begin("pause")
		r.t = 8.0
		r.lock_shot(0)
	elif step >= 1 and step <= 6:
		if frames % 12 == 0:
			_snap("shot%d" % (step - 1))
			step += 1
			if step <= 6:
				r.lock_shot(step - 1)
		return false
	else:
		r.end()
		quit()
		return false
	step += 1
	return false

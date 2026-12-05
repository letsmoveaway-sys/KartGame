extends SceneTree
## Replay checks: recording, playback, camera shots and a clean return. Run via run_replay.bat -> replay_results.txt.
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var fails := 0
var checks := 0


func _check(ok: bool, what: String, extra := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("PASS  " if ok else "FAIL  ") + what + (("   (" + extra + ")") if extra != "" else ""))


func _initialize() -> void:
	GameSettings.no_save = true
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _process(_d: float) -> bool:
	frames += 1
	if frames < 20:
		return false
	var s = node.session
	var r = node.replay
	print("== replay test ==")
	_check(r != null and r.is_inside_tree(), "replay node exists")
	_check(not r.can_replay(), "nothing to replay before driving")
	s.set_field(3, 1, 2)
	node._field_visible()
	s.release_grid()
	s.set_ai(true)
	r.clear()
	for i in 120 * 14:
		s.step_input(1.0 / 120.0)
		r.record()
	_check(r.can_replay(), "replay available after some driving", "%.1f s" % r.seconds())
	_check(absf(r.seconds() - 14.0) < 0.5, "about 14 s recorded at 60 Hz", "%.2f" % r.seconds())
	var pos0: Vector2 = s.kart.position
	var heading0: float = s.kart.heading
	var ai0: Vector2 = s.field.karts[0].kart.position
	_check(r.begin("pause"), "replay begins")
	_check(r.active and r.visible, "replay active and visible")
	var moved := 0.0
	var last: Vector2 = s.kart.position
	var cams := {}
	for i in 600:
		r.update(1.0 / 60.0)
		moved += last.distance_to(s.kart.position)
		last = s.kart.position
		cams[snappedf(node.cam.global_position.x, 0.5)] = true
	_check(moved > 20.0, "the kart moves during playback", "%.1f m" % moved)
	_check(cams.size() > 20, "the camera moves", str(cams.size()))
	for sh in 6:
		r.lock_shot(sh)
		for i in 30:
			r.update(1.0 / 60.0)
		_check(is_finite(node.cam.global_position.x) and node.cam.global_position.distance_to(Vector3(s.kart.position.x, 0, s.kart.position.y)) < 400.0, "shot %d places the camera sensibly" % sh)
	r.end()
	_check(not r.active and not r.visible, "replay ends")
	_check(s.kart.position.distance_to(pos0) < 0.01 and absf(s.kart.heading - heading0) < 0.001, "the player kart is back where it was")
	_check(s.field.karts[0].kart.position.distance_to(ai0) < 0.01, "an AI kart is back where it was")
	print("== %d checks, %d failed ==" % [checks, fails])
	print("ALL PASS" if fails == 0 else "SOME FAILED")
	quit()
	return true

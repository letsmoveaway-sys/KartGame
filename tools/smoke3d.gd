extends SceneTree
## Headless smoke test of the 3D scene: loads it, holds throttle, steers, switches track and arena, prints state.
var frames := 0
var node: Node


func _initialize() -> void:
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _process(_d: float) -> bool:
	frames += 1
	if frames == 5:
		Input.action_press("throttle")
	if frames >= 40 and frames < 44:
		node.cam_mode = frames - 40
		node._pose_kart(0.016)
		node._update_camera(0.016, true)
		var fwd := Vector3(cos(node.kart.heading), 0.0, sin(node.kart.heading))
		var rel: Vector3 = node.cam.global_position - node.kart_node.global_position
		var look: Vector3 = -node.cam.global_transform.basis.z
		print("camera %s: %.2f m behind CG, %.2f m up, %.2f m sideways, looks %.0f deg from heading, helmet visible %s" % [
			node.CAM_NAMES[node.cam_mode], -rel.dot(fwd), rel.y, rel.dot(fwd.rotated(Vector3.UP, PI * 0.5)),
			rad_to_deg(fwd.angle_to(look)), str(node.hidden_in_pov[1].visible)])
	if frames == 44:
		node.cam_mode = 0
	if frames == 100:
		Input.action_press("steer_right")
	if frames == 160:
		Input.action_release("steer_right")
	if frames == 200:
		node.session.next_track()
		node._build_track()
	if frames == 230:
		node.session.toggle_arena()
		node._apply_arena()
	if frames == 260:
		var k: KartPhysics = node.kart
		print("3D scene after %d frames: speed %.1f km/h, pos (%.1f, %.1f), track '%s', arena %s, children %d" % [
			frames, k.speed * 3.6, k.position.x, k.position.y, node.track.track_name, str(node.session.arena), node.track_root.get_child_count()])
		print("kart node pos %s, camera pos %s" % [str(node.kart_node.position), str(node.cam.position)])
		print("== 3D smoke done ==")
		quit()
	return false

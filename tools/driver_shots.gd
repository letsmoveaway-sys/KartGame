extends SceneTree
## Renders screenshots of the 3D view from set places and cameras into res://shots/.
## Needs a real window (not --headless). Run via run_shots.bat.
## Camera mode -1 = showcase: a free camera placed relative to the kart (offset in kart-local metres, +x forward,
## +z right), looking at the kart. Used to check the Blender models up close.

const SHOTS := [
	# [name, distance along lap (m), camera mode, speed m/s, camera offset, target offset, steer, yaw rate, tuck, throttle]
	["drv_rear34", 20.0, -1, 0.0, Vector3(-1.5, 0.95, -1.2), Vector3(-0.2, 0.6, 0.0), 0.0, 0.0, 0.0, 0.0],
	["drv_front34", 20.0, -1, 0.0, Vector3(1.9, 0.85, 1.3), Vector3(-0.1, 0.55, 0.0), 0.0, 0.0, 0.0, 0.0],
	["drv_side", 20.0, -1, 0.0, Vector3(-0.1, 0.6, 2.0), Vector3(-0.1, 0.5, 0.0), 0.0, 0.0, 0.0, 0.0],
	["drv_helmet", 20.0, -1, 0.0, Vector3(1.0, 0.85, 0.7), Vector3(-0.3, 0.72, 0.0), 0.0, 0.0, 0.0, 0.0],
	["drv_helmet_side", 20.0, -1, 0.0, Vector3(-0.3, 0.80, 0.85), Vector3(-0.31, 0.72, 0.0), 0.0, 0.0, 0.0, 0.0],
	["drv_helmet_front34", 20.0, -1, 0.0, Vector3(0.7, 0.85, 0.7), Vector3(-0.31, 0.72, 0.0), 0.0, 0.0, 0.0, 0.0],
	["drv_hands", 20.0, -1, 0.0, Vector3(-0.15, 0.95, 0.65), Vector3(0.15, 0.45, 0.0), 0.0, 0.0, 0.0, 0.0],
	["drv_feet", 20.0, -1, 0.0, Vector3(0.9, 0.45, 0.8), Vector3(0.5, 0.15, 0.0), 0.0, 0.0, 0.0, 1.0],
	["drv_left_turn_rear", 20.0, -1, 0.0, Vector3(-1.5, 0.95, -1.2), Vector3(-0.2, 0.6, 0.0), 0.35, 5.0, 0.0, 0.0],
	["drv_right_turn_front", 20.0, -1, 0.0, Vector3(1.9, 0.85, 1.3), Vector3(-0.1, 0.55, 0.0), -0.35, -5.0, 0.0, 0.0],
	["drv_tuck_side", 20.0, -1, 0.0, Vector3(-0.1, 0.6, 2.0), Vector3(-0.1, 0.5, 0.0), 0.0, 0.0, 1.0, 1.0],
	["drv_tuck_rear34", 20.0, -1, 0.0, Vector3(-1.5, 0.95, -1.2), Vector3(-0.2, 0.6, 0.0), 0.0, 0.0, 1.0, 1.0],
	["drv_chase", 150.0, 0, 12.0, null, null, 0.0, 0.0, 0.0, 0.0],
	["drv_pov", 150.0, 2, 12.0, null, null, 0.0, 0.0, 0.0, 0.0],
	["drv_nose", 150.0, 3, 12.0, null, null, 0.0, 0.0, 0.0, 0.0],
]
var node: Node
var frames := 0
var idx := 0
var phase := 0
var wait := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://shots"))
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _process(_d: float) -> bool:
	frames += 1
	if frames < 5:
		return false
	if idx >= SHOTS.size():
		print("== shots done ==")
		quit()
		return false
	var sh: Array = SHOTS[idx]
	if phase == 0:
		var tr: TrackData = node.track
		var p := tr.point_at(sh[1])
		var h := (tr.point_at(sh[1] + 1.0) - p).angle()
		node.session.kart.reset(p, h)
		node.session.kart.velocity = Vector2.from_angle(h) * float(sh[3])
		node.session.kart.steer = sh[6]
		node.session.kart.yaw_rate = sh[7]
		node.session.kart.throttle = sh[9]
		if node.rig != null:
			node.rig.tuck_override = sh[8]
		print("rig ", node.rig != null, " tuck ", sh[8], " ", node.rig._tuck, " ", node.rig._neck_pivot.transform.basis.get_euler())
		node.cam_mode = maxi(sh[2], 0)
		node.chase_ready = false
		node._pose_kart(0.0)
		node._update_camera(0.0, true)
		node.set_process(sh[2] != -1)   # showcase: stop the scene's own camera from overriding ours
		phase = 1
		wait = 8
	elif phase == 1:
		if sh[2] == -1:
			# Showcase camera after the scene's own camera update, every frame until the capture.
			for n in node.hidden_in_pov:
				n.visible = true
			var kn: Node3D = node.kart_node
			var eye: Vector3 = kn.global_transform * sh[4]
			var target: Vector3 = kn.global_transform * sh[5]
			node.cam.global_position = eye
			node.cam.look_at(target, Vector3.UP)
			node.cam.fov = 45.0
		wait -= 1
		if wait <= 0:
			var img := root.get_viewport().get_texture().get_image()
			img.save_png(ProjectSettings.globalize_path("res://shots/%s.png" % sh[0]))
			print("saved %s" % sh[0], " ", node.rig._tuck, " ", node.rig._neck_pivot.transform.basis.get_euler())
			node.set_process(true)
			idx += 1
			phase = 0
	return false

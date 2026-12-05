extends SceneTree
## Renders screenshots of the 3D view from set places and cameras into res://shots/.
## Needs a real window (not --headless). Run via run_shots.bat.
## Camera mode -1 = showcase: a free camera placed relative to the kart (offset in kart-local metres, +x forward,
## +z right), looking at the kart. Used to check the Blender models up close.

const SHOTS := [
	# [name, distance along lap (m), camera mode, speed m/s, showcase offset]
	["start_chase", 20.0, 0, 0.0, null],
	["start_head", 20.0, 1, 15.0, null],
	["start_pov", 20.0, 2, 20.0, null],
	["start_nose", 20.0, 3, 20.0, null],
	["kart_front34", 20.0, -1, 0.0, Vector3(2.1, 0.55, 1.5)],
	["kart_rear34", 20.0, -1, 0.0, Vector3(-1.9, 0.75, -1.4)],
	["kart_side_low", 20.0, -1, 0.0, Vector3(0.1, 0.25, 2.3)],
	["gantry", -14.0, -1, 0.0, Vector3(-6.0, 1.6, 3.0)],
	["corner1_chase", 150.0, 0, 12.0, null],
	["spiral_chase", 520.0, 0, 10.0, null],
	["spiral_pov", 520.0, 2, 10.0, null],
	["corner1_pov", 150.0, 2, 12.0, null],   # B5: apex kerb, run-off, gravel from the driver's eyes
	["tarmac_low", 300.0, -1, 0.0, Vector3(2.6, 0.18, 0.9)],   # B3: tarmac grain, edge line and rubbered line close up
	["straight_chase", 1250.0, 0, 22.0, null],
	["overview", 700.0, -1, 0.0, Vector3(-60.0, 45.0, 40.0)],
	# M1a reference set: driver-eye views at the distances matched to the onboard video (speeds from the real speed trace)
	["ref_pov_020", 20.0, 3, 25.5, null],
	["ref_pov_150", 150.0, 3, 17.4, null],
	["ref_pov_330", 330.0, 3, 18.8, null],
	["ref_pov_520", 520.0, 3, 23.2, null],
	["ref_pov_760", 760.0, 3, 20.9, null],
	["ref_pov_1000", 1000.0, 3, 21.8, null],
	["ref_pov_1250", 1250.0, 3, 17.2, null],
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
		node.session.kart.steer = 0.15 if sh[2] == -1 else 0.0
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
			var target: Vector3 = kn.global_transform * Vector3(0.0, 0.3, 0.0)
			node.cam.global_position = eye
			node.cam.look_at(target, Vector3.UP)
			node.cam.fov = 50.0 if sh[0].begins_with("kart") else 70.0
		wait -= 1
		if wait <= 0:
			var img := root.get_viewport().get_texture().get_image()
			img.save_png(ProjectSettings.globalize_path("res://shots/%s.png" % sh[0]))
			print("saved %s  (%.0f fps)" % [sh[0], Engine.get_frames_per_second()])
			node.set_process(true)
			idx += 1
			phase = 0
	return false

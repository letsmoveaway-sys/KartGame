extends SceneTree
const GameSettings := preload("res://scripts/game_settings.gd")
## Screenshots of one real track: start line (chase and driver eye), the tightest corner, the middle of the longest
## straight and a high overview, into res://shots/<slug>_<name>.png. Needs a real window (xvfb-run on Linux with
## --rendering-driver opengl3, or run_track_shots.bat on Windows). Track index from env KG_TRACK (default 2).
var node: Node
var shots := []
var idx := 0
var frames := 0
var phase := 0
var wait := 0
var slug := ""


func _initialize() -> void:
	GameSettings.no_save = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://shots"))
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _build() -> void:
	var ti := int(OS.get_environment("KG_TRACK")) if OS.get_environment("KG_TRACK") != "" else 2
	node.menu_select_track(ti)
	node.menu.close()
	if OS.get_environment("KG_INDOOR") != "":   # preview any track as an indoor venue
		node.track.environment = "indoor"
		node.track.wall_offset = 1.0
		node._build_track()
	var tr: TrackData = node.track
	slug = DriveSession.TRACK_PATHS[ti].get_file().get_basename() + ("_indoor" if OS.get_environment("KG_INDOOR") != "" else "")
	# tightest corner: biggest heading change over 24 m
	var n := tr.points.size()
	var worst := 0.0
	var worst_s := 0.0
	var step := 6.0
	var s := 0.0
	while s < tr.length:
		var a := (tr.point_at(s + step) - tr.point_at(s)).angle()
		var b := (tr.point_at(s + 4.0 * step) - tr.point_at(s + 3.0 * step)).angle()
		var d := absf(angle_difference(a, b))
		if d > worst:
			worst = d
			worst_s = s
		s += step
	# longest straight: window with least heading change over 160 m
	var best := INF
	var best_s := 0.0
	s = 0.0
	while s < tr.length:
		var d2 := absf(angle_difference((tr.point_at(s + 2.0) - tr.point_at(s)).angle(), (tr.point_at(s + 160.0) - tr.point_at(s + 158.0)).angle()))
		if d2 < best:
			best = d2
			best_s = s
		s += 10.0
	shots = [
		["start_chase", 20.0, 0, 0.0, null],
		["start_pov", 20.0, 3, 20.0, null],
		["corner_chase", worst_s - 10.0, 0, 12.0, null],
		["corner_pov", worst_s - 10.0, 3, 12.0, null],
		["straight_chase", best_s + 60.0, 0, 22.0, null],
		["overview", 0.0, -2, 0.0, null],
	]


func _process(_d: float) -> bool:
	frames += 1
	if frames < 20:
		return false
	if shots.is_empty():
		_build()
		return false
	if idx >= shots.size():
		print("== track shots done ==")
		quit()
		return false
	var sh: Array = shots[idx]
	var tr: TrackData = node.track
	if phase == 0:
		var p := tr.point_at(sh[1])
		var h := (tr.point_at(sh[1] + 1.0) - p).angle()
		node.session.kart.reset(p, h)
		node.session.kart.velocity = Vector2.from_angle(h) * float(sh[3])
		node.cam_mode = maxi(sh[2], 0)
		node.chase_ready = false
		node._pose_kart(0.0)
		node._update_camera(0.0, true)
		node.set_process(sh[2] >= 0)
		phase = 1
		wait = 8
	elif phase == 1:
		if sh[2] == -2:
			var c := Vector2.ZERO
			for q in tr.points:
				c += q
			c /= float(tr.points.size())
			var r := 0.0
			for q in tr.points:
				r = maxf(r, q.distance_to(c))
			node.cam.global_position = Vector3(c.x, r * 2.3, c.y + r * 0.08)
			node.cam.look_at(Vector3(c.x, 0.0, c.y), Vector3.UP)
			node.cam.fov = 55.0
		wait -= 1
		if wait <= 0:
			root.get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path("res://shots/%s_%s.png" % [slug, sh[0]]))
			print("saved %s_%s" % [slug, sh[0]])
			node.set_process(true)
			idx += 1
			phase = 0
	return false

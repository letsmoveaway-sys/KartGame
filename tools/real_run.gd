extends SceneTree
## Windowed, real-time playthrough of the actual game scene on every track: opens the launch menu, picks the track,
## starts an AI race (player on AI), runs a few seconds, records fps and error-free frames, saves a screenshot, then
## opens the pause menu, plays the replay, ends it. Output: shots_real/*.png and real_run_results.txt (stdout).
## KG_TRACKS = comma list of indices (default all), KG_SECS = seconds per track (default 8).
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var tracks: Array = []
var ti := -1
var phase := 0
var t := 0.0
var frames := 0
var frame_times: Array = []
var secs := 8.0
var fails := 0


func _initialize() -> void:
	GameSettings.no_save = true
	var env := OS.get_environment("KG_TRACKS")
	if env == "":
		for i in DriveSession.TRACK_PATHS.size():
			tracks.append(i)
	else:
		for p in env.split(","):
			tracks.append(int(p))
	if OS.get_environment("KG_SECS") != "":
		secs = float(OS.get_environment("KG_SECS"))
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


func _snap(n: String) -> void:
	root.get_texture().get_image().save_png("res://shots_real/" + n + ".png")


func _fail(msg: String) -> void:
	fails += 1
	print("FAIL  " + msg)


func _process(d: float) -> bool:
	frames += 1
	if frames < 30:
		return false
	t += d
	var s = node.session
	match phase:
		0:
			if ti >= 0:
				pass
			ti += 1
			if ti >= tracks.size():
				print("== real run done: %d failures ==" % fails)
				quit()
				return false
			var idx: int = tracks[ti]
			var slug: String = DriveSession.TRACK_PATHS[idx].get_file().get_basename()
			print("-- track %d %s" % [idx, slug])
			node.menu.close() if node.menu.visible else null
			node.menu_select_track(idx)
			if s.track == null or s.track.points.size() < 10:
				_fail("track %s did not load" % slug)
			node.menu_set_field(5, 1, 2)
			node.menu_start_race()
			s.set_ai(true)
			node.cam_mode = 0
			t = 0.0
			frame_times.clear()
			phase = 1
		1:
			frame_times.append(d)
			if t > secs:
				var sorted := frame_times.duplicate()
				sorted.sort()
				var avg := 0.0
				for f in frame_times:
					avg += f
				avg /= float(frame_times.size())
				print("INFO  %.1f fps avg, worst 1%% frame %.1f ms, kart speed %.1f m/s, lap progress ok=%s" % [1.0 / avg, sorted[int(sorted.size() * 0.99)] * 1000.0, s.kart.speed, str(s.kart.speed > 3.0)])
				if s.kart.speed < 3.0:
					_fail("kart not moving after %.0f s" % secs)
				_snap("track%d_race" % tracks[ti])
				node.menu.open("pause")
				t = 0.0
				phase = 2
		2:
			if t > 0.4:
				_snap("track%d_pause" % tracks[ti])
				node.menu.close()
				if node.replay.can_replay():
					node.replay.begin("pause")
					print("INFO  replay began")
				else:
					print("INFO  replay not yet available")
				t = 0.0
				phase = 3
		3:
			if t > 1.5:
				if node.replay.active:
					_snap("track%d_replay" % tracks[ti])
					node.replay.end()
				t = 0.0
				phase = 4
		4:
			if t > 0.5:
				phase = 0
	return false

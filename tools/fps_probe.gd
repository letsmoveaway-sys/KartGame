extends SceneTree
## Frame-rate probe: a full 12-kart race in a window with vsync off, six seconds per setting. Needs a real window.
## Run: Godot --path . --resolution 1280x720 -s res://tools/fps_probe.gd (no .bat: it is a developer tool)
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var times: Array = []
var phase := 0
var phase_t := 0.0
func _initialize() -> void:
	GameSettings.no_save = true
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)
func _cfg(p: int) -> String:
	node.quality = 0
	node._apply_quality()
	var e: Environment = node.env_ref
	var vp = node.get_viewport()
	match p:
		0: return "full (new)"
		1: e.ssao_enabled = false; return "full, SSAO off"
		2: vp.use_taa = false; return "full, TAA off"
		3: node.sun_ref.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS; return "full, 2 shadow splits"
		4: e.glow_enabled = false; return "full, glow off"
		5: e.ssao_enabled = false; vp.use_taa = false; return "full, SSAO+TAA off"
		6: e.ssao_enabled = false; vp.use_taa = false; node.sun_ref.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS; return "full, SSAO+TAA off, 2 splits"
		7: node.quality = 1; node._apply_quality(); return "balanced"
		8: node.quality = 2; node._apply_quality(); return "light"
	return ""
var label := ""
func _process(d: float) -> bool:
	frames += 1
	if frames == 5:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	if frames == 30:
		node.menu_set_field(11, 2, 2)
		node.menu_set_race(1)
		node.menu_closed()
		node.session.release_grid()
		node.session.set_ai(true)
		label = _cfg(0)
	if frames > 60:
		times.append(d)
		phase_t += d
		if phase_t > 6.0:
			times.sort()
			var avg := 0.0
			for x in times: avg += x
			avg /= times.size()
			print("%-34s avg %.1f ms (%.0f fps) p99 %.1f ms" % [label, avg*1000, 1.0/avg, times[int(times.size()*0.99)]*1000])
			times.clear(); phase_t = 0.0; phase += 1
			label = _cfg(phase)
			if label == "": quit()
	return false

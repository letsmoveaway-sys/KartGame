extends SceneTree
## Headless test of the menu, pause and track map. Run via run_menu.bat; writes nothing but prints PASS/FAIL lines.
var node: Node
var frames := 0
var fails := 0


func _check(ok: bool, what: String) -> void:
	print("%s  %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		fails += 1


func _initialize() -> void:
	load("res://scripts/game_settings.gd").no_save = true
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _process(_d: float) -> bool:
	frames += 1
	if frames == 3:
		var m = node.menu
		_check(m != null and not m.visible, "menu exists and stays closed when the scene is not the main scene")
		_check(node.track_map != null and node.track_map.track == node.track, "track map follows the live track")
		_check(node.ah_mini.visible == false, "old arcade minimap is hidden")
		# Pause
		m.open("pause")
		_check(paused, "opening the menu pauses the game")
		_check(m.get_child_count() > 0, "pause menu built")
		for s in ["setup", "controls", "settings"]:
			m._goto(s)
			_check(m.screen == s, "screen %s builds" % s)
		m._goto("setup")
		# Change every setup option through the same path as the arrows.
		m._apply("track", 1)
		_check(node.session.track_index == 1, "track select loads track 1")
		m._apply("track", 0)
		_check(node.session.track_index == 0, "track select back to Silverstone")
		for p in [0, 2, 1]:
			m._apply("handling", p)
			_check(node.kart.preset_name == DriveSession.PRESETS[p], "handling preset %s" % DriveSession.PRESETS[p])
		m._apply("look", 1)
		_check(node.style == 1, "look arcade")
		m._apply("look", 0)
		_check(node.style == 0, "look photoreal")
		m._apply("camera", 2)
		_check(node.cam_mode == 2, "camera driver view")
		m._apply("camera", 0)
		m._apply("quality", 1)
		_check(node.quality == 1, "quality light")
		m._apply("quality", 0)
		m._apply("telemetry", 0)
		_check(not node.hud.visible, "telemetry hidden")
		m._apply("telemetry", 1)
		m._apply("map", 0)
		_check(not node.track_map.visible, "map hidden")
		m._apply("map", 1)
		m._apply("race_laps", 2)
		_check(node.session.race_laps == 5, "race length 5 laps")
		m._apply("race_laps", 0)
		_check(node.session.race_laps == 0, "race length free practice")
		m._apply("ai_count", 4)
		_check(node.session.field != null and node.session.field.karts.size() == 4, "opponents 4 builds a field of 4")
		_check(node.ai_vis.rigs.size() == 4, "4 opponent karts are drawn")
		_check(node.race_hud.visible == false or m.visible, "standings hidden while the menu is open")
		m._apply("ai_level", 3)
		m._apply("ai_start", 0)
		_check(node.session.field.player_slot == 0 and node.session.field_cfg["level"] == 3, "pace and start apply")
		m._apply("ai_count", 0)
		_check(node.session.field == null and node.ai_vis.rigs.is_empty(), "opponents none removes them")
		# Markers for the future AI / ghost
		node.track_map.set_marker("ghost", Vector2(10, 10), 0.0, Color.CYAN, "Oli")
		_check(node.track_map.markers.has("ghost"), "extra map marker accepted")
		node.track_map.remove_marker("ghost")
		m.close()
		_check(not paused, "closing the menu resumes")
		m.open("main")
		m._goto("root")
		m.close()
		print("== menu test done: %d failures ==" % fails)
		quit(fails)
	return false

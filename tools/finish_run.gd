extends SceneTree
## Windowed: a 2-lap AI race on a short track through to the results screen, then the results-screen replay and back.
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var phase := 0
var t := 0.0
var fails := 0
func _initialize() -> void:
	GameSettings.no_save = true
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)
func _snap(n: String) -> void:
	root.get_texture().get_image().save_png("res://shots_real/" + n + ".png")
func _chk(ok: bool, what: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + what)
	if not ok:
		fails += 1
func _process(d: float) -> bool:
	frames += 1
	if frames < 30:
		return false
	t += d
	var s = node.session
	var ui = node.results_ui
	match phase:
		0:
			node.menu.close() if node.menu.visible else null
			node.menu_select_track(7)
			s.race_laps = 2
			node.menu_set_field(5, 1, 2)
			node.menu_start_race()
			s.set_ai(true)
			t = 0.0
			phase = 1
		1:
			if ui.state == "flag" and t > 0.0:
				_snap("finish_flag")
				print("INFO  flag shown at %.0f s" % t)
				phase = 2
			elif t > 200.0:
				_chk(false, "race did not finish in 200 s (state %s, laps %d)" % [ui.state, s.race_lap_count])
				quit()
		2:
			if ui.state == "panel":
				_snap("finish_panel")
				_chk(true, "results panel appears after the flag")
				_chk(ui.btn_replay != null and ui.btn_replay.visible, "results panel has WATCH REPLAY")
				ui.replay_pressed.emit()
				_chk(node.replay.active, "replay starts from the results screen")
				t = 0.0
				phase = 3
		3:
			if t > 2.0:
				_snap("finish_replay")
				var ev := InputEventKey.new()
				ev.physical_keycode = KEY_ESCAPE
				ev.keycode = KEY_ESCAPE
				ev.pressed = true
				Input.parse_input_event(ev)
				phase = 4
				t = 0.0
		4:
			if t > 0.5:
				_chk(not node.replay.active, "Esc ends the replay")
				_chk(ui.state == "panel" and ui.modulate.a > 0.9, "results panel is back after the replay")
				_snap("finish_back")
				print("== %d failures ==" % fails)
				quit()
	return false

extends SceneTree
## C1 input test: dead zone, speed-sensitive steering curve, keyboard fallback, keyboard+pad combining,
## action registration, and a short drive through DriveSession.step_input() with synthetic pad values.
## Runs headless with no pad attached. Run via run_input.bat -> input_results.txt

var fails := 0
var checks := 0


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _initialize() -> void:
	print("== input test (C1) ==")
	var s := DriveSession.new()

	print("-- constants: steer dz %.2f, expo %.2f -> %.2f, gain at speed %.2f, curve speed %.0f m/s, pedal dz %.2f" % [
		DriveSession.STEER_DEADZONE, DriveSession.STEER_EXPO_LOW, DriveSession.STEER_EXPO_HIGH,
		DriveSession.STEER_GAIN_HIGH, DriveSession.STEER_CURVE_SPEED, DriveSession.PEDAL_DEADZONE])

	print("-- dead zone")
	_check("stick inside dead zone gives 0", DriveSession.shape_steer(DriveSession.STEER_DEADZONE * 0.9, 0.0) == 0.0)
	_check("negative stick inside dead zone gives 0", DriveSession.shape_steer(-DriveSession.STEER_DEADZONE * 0.9, 10.0) == 0.0)
	_check("just outside dead zone is small and positive",
		DriveSession.shape_steer(DriveSession.STEER_DEADZONE + 0.02, 0.0) > 0.0 and DriveSession.shape_steer(DriveSession.STEER_DEADZONE + 0.02, 0.0) < 0.1)
	_check("full stick at standstill = 1.0", is_equal_approx(DriveSession.shape_steer(1.0, 0.0), 1.0))
	_check("full left stick at standstill = -1.0", is_equal_approx(DriveSession.shape_steer(-1.0, 0.0), -1.0))
	_check("steering is symmetric", is_equal_approx(DriveSession.shape_steer(0.4, 15.0), -DriveSession.shape_steer(-0.4, 15.0)))
	_check("pedal inside dead zone gives 0", DriveSession.shape_pedal(DriveSession.PEDAL_DEADZONE * 0.5) == 0.0)
	_check("pedal fully pressed = 1.0", is_equal_approx(DriveSession.shape_pedal(1.0), 1.0))
	_check("pedal half pressed is between 0.3 and 0.6", DriveSession.shape_pedal(0.5) > 0.3 and DriveSession.shape_pedal(0.5) < 0.6)

	print("-- speed-sensitive curve (applied steer for a given stick, at 20 / 60 / 100 km/h)")
	for stick in [0.25, 0.5, 0.75, 1.0]:
		var row := []
		for kmh in [0.0, 20.0, 60.0, 100.0]:
			row.append(snappedf(DriveSession.shape_steer(stick, kmh / 3.6), 0.001))
		print("   stick %.2f -> 0 km/h %.3f   20 km/h %.3f   60 km/h %.3f   100 km/h %.3f" % [stick, row[0], row[1], row[2], row[3]])
		_check("stick %.2f: steering never grows with speed" % stick,
			row[0] >= row[1] - 1e-6 and row[1] >= row[2] - 1e-6 and row[2] >= row[3] - 1e-6)
	_check("half stick at 100 km/h is gentler than half stick at standstill",
		DriveSession.shape_steer(0.5, 100.0 / 3.6) < DriveSession.shape_steer(0.5, 0.0))
	_check("full stick at STEER_CURVE_SPEED = STEER_GAIN_HIGH", is_equal_approx(DriveSession.shape_steer(1.0, DriveSession.STEER_CURVE_SPEED), DriveSession.STEER_GAIN_HIGH))
	_check("curve is monotonic in stick at 60 km/h", DriveSession.shape_steer(0.3, 16.7) < DriveSession.shape_steer(0.6, 16.7) and DriveSession.shape_steer(0.6, 16.7) < DriveSession.shape_steer(0.9, 16.7))

	print("-- keyboard fallback (no pad)")
	var r := s.compute_input({"key_steer": 1.0, "key_throttle": 1.0, "key_brake": 0.0}, 10.0)
	_check("keyboard right + throttle passes straight through", r["steer"] == 1.0 and r["throttle"] == 1.0 and r["brake"] == 0.0)
	_check("device reads keyboard", r["device"] == "keyboard", r["device"])
	r = s.compute_input({"key_steer": -1.0, "key_throttle": 0.0, "key_brake": 1.0}, 25.0)
	_check("keyboard left + brake at 90 km/h is not curved or scaled", r["steer"] == -1.0 and r["brake"] == 1.0)
	r = s.compute_input({}, 10.0)
	_check("no input at all gives zeros", r["steer"] == 0.0 and r["throttle"] == 0.0 and r["brake"] == 0.0)

	print("-- pad only")
	r = s.compute_input({"pad_steer": 0.6, "pad_throttle": 1.0, "pad_brake": 0.0, "pad_name": "Test Pad"}, 0.0)
	_check("pad steer 0.6 at standstill is shaped (positive, below 0.6)", r["steer"] > 0.0 and r["steer"] < 0.6, "%.3f" % r["steer"])
	_check("pad throttle full = 1.0", is_equal_approx(r["throttle"], 1.0))
	_check("device names the pad", String(r["device"]).begins_with("pad: Test Pad"), r["device"])
	_check("raw values kept for the HUD", is_equal_approx(s.raw_steer, 0.6) and is_equal_approx(s.raw_throttle, 1.0))
	r = s.compute_input({"pad_steer": 0.02, "pad_throttle": 0.01, "pad_brake": 0.0}, 0.0)
	_check("pad resting (inside dead zones) gives zeros", r["steer"] == 0.0 and r["throttle"] == 0.0)
	r = s.compute_input({"pad_steer": 0.0, "pad_steer_alt": -0.9}, 0.0)
	_check("right stick works as steering when the left is centred", r["steer"] < -0.5, "%.3f" % r["steer"])
	r = s.compute_input({"pad_steer": 0.3, "pad_steer_alt": -0.9}, 0.0)
	_check("the larger of the two sticks wins", r["steer"] < -0.5, "%.3f" % r["steer"])

	print("-- keyboard and pad together")
	r = s.compute_input({"key_steer": -1.0, "pad_steer": 0.5}, 10.0)
	_check("keyboard full left beats pad half right", r["steer"] == -1.0)
	r = s.compute_input({"key_steer": 0.0, "pad_steer": 1.0}, 0.0)
	_check("pad full right with idle keys gives about full right", r["steer"] > 0.99)
	r = s.compute_input({"key_throttle": 1.0, "pad_throttle": 0.4}, 10.0)
	_check("throttle takes the larger of key and pad", r["throttle"] == 1.0)
	r = s.compute_input({"key_brake": 0.0, "pad_brake": 0.7}, 10.0)
	_check("analogue brake 0.7 passes as partial brake", r["brake"] > 0.5 and r["brake"] < 0.8, "%.3f" % r["brake"])
	r = s.compute_input({"key_steer": 1.0, "pad_steer": 0.0, "pad_name": "Test Pad"}, 10.0)
	_check("device flips back to keyboard when only keys are used", r["device"] == "keyboard", r["device"])

	print("-- actions registered")
	DriveSession.setup_input()
	DriveSession.setup_input()   # second call must not duplicate events
	var wanted := {"reset": JOY_BUTTON_Y, "camera": JOY_BUTTON_X, "preset": JOY_BUTTON_LEFT_SHOULDER,
		"throttle": JOY_BUTTON_A, "brake": JOY_BUTTON_B, "next_track": JOY_BUTTON_RIGHT_SHOULDER, "assists": JOY_BUTTON_START}
	for a in wanted:
		var found := 0
		var keys := 0
		for e in InputMap.action_get_events(a):
			if e is InputEventJoypadButton and (e as InputEventJoypadButton).button_index == wanted[a]:
				found += 1
			if e is InputEventKey:
				keys += 1
		_check("action '%s' has exactly one matching pad button" % a, found == 1, "found %d" % found)
		_check("action '%s' still has its keyboard key" % a, keys >= 1, "keys %d" % keys)
	_check("steering actions are keyboard only (analogue is read as raw axes)",
		InputMap.action_get_events("steer_left").size() == 2 and InputMap.action_get_events("steer_right").size() == 2)

	print("-- drive through step_input() with a synthetic pad")
	var d := DriveSession.new()
	if not d.load_track(0):
		_check("track loads", false)
	else:
		d.raw_override = {"pad_throttle": 1.0, "pad_name": "Test Pad"}
		for i in 240:
			d.step_input(1.0 / 120.0)
		_check("2 s of full pad throttle accelerates the kart", d.kart.speed > 4.0, "%.1f m/s" % d.kart.speed)
		_check("kart steer unchanged with a centred stick", absf(d.kart.steer) < 0.001, "%.4f" % d.kart.steer)
		d.raw_override = {"pad_throttle": 1.0, "pad_steer": 1.0, "pad_name": "Test Pad"}
		for i in 60:
			d.step_input(1.0 / 120.0)
		_check("full pad right turns the front wheels right", d.kart.steer > 0.01, "%.3f rad" % d.kart.steer)
		var steer_full := d.kart.steer
		d.raw_override = {"pad_throttle": 1.0, "pad_steer": 0.3, "pad_name": "Test Pad"}
		for i in 120:
			d.step_input(1.0 / 120.0)
		_check("a small stick deflection gives less lock than full", d.kart.steer < steer_full, "%.3f vs %.3f" % [d.kart.steer, steer_full])
		_check("HUD shows the pad name", d.hud_text("").find("pad: Test Pad") >= 0)
		d.raw_override = {"pad_brake": 1.0, "pad_name": "Test Pad"}
		var v0 := d.kart.speed
		for i in 120:
			d.step_input(1.0 / 120.0)
		_check("analogue brake slows the kart", d.kart.speed < v0, "%.1f -> %.1f m/s" % [v0, d.kart.speed])
		d.raw_override = {"key_throttle": 1.0}
		d.step_input(1.0 / 120.0)
		_check("HUD shows keyboard when keys are used", d.hud_text("").find("input: keyboard") >= 0)

	print("-- assists switch")
	var asst := DriveSession.new()
	_check("assists start on", asst.assists_on())
	asst.toggle_assists()
	_check("toggle turns them all off", not asst.assists_on() and not asst.kart.steer_assist and not asst.kart.brake_assist
		and not asst.kart.front_tyre.lateral_priority and not asst.kart.rear_tyre.lateral_priority)
	asst.toggle_assists()
	_check("toggle again turns them back on", asst.assists_on())

	print("== done: %d checks, %d failed ==" % [checks, fails])
	quit(1 if fails > 0 else 0)

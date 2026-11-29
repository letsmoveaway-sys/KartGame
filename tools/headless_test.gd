extends SceneTree
## Headless smoke test. Run via run_tests.bat; output goes to test_results.txt.
## Part 1: physics scenarios (same as tools/sim_check.py, so numbers can be compared).
## Part 2: loads the real main scene, holds throttle for ~300 frames, reports state.

const DT := 1.0 / 120.0

var frames := 0
var main_node: Node


func _initialize() -> void:
	print("== physics tests (GDScript) ==")
	_straight()
	_brake()
	for sp in [30, 50, 70, 90]:
		_full_lock(sp)
	print("== mid-corner brake/throttle (spin test) ==")
	for sp in [40, 60, 80]:
		for action in ["none", "brake", "throttle"]:
			_corner(sp, action)
	print("== left-right weave (spin test, peak rear slip; >30 deg = spin) ==")
	for sp in [60, 80, 95]:
		for hz in [0.75, 1.0, 1.5]:
			_weave(sp, hz)
	print("== scene test ==")
	main_node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main_node)


func _process(_delta: float) -> bool:
	frames += 1
	if frames == 5:
		Input.action_press("throttle")
	if frames == 300:
		var k: KartPhysics = main_node.kart
		print("scene after %d frames: speed %.1f km/h, rpm %.0f, pos (%.1f, %.1f)" % [
			frames, k.speed * 3.6, k.rpm, k.position.x, k.position.y])
		print("track: %d points, %.0f m, width %.1f m" % [
			main_node.track.points.size(), main_node.track.length, main_node.track.width])
		print("== done ==")
		quit()
	return false


func _straight() -> void:
	var k := KartPhysics.new()
	k.throttle = 1.0
	var t := 0.0
	var marks := {}
	for i in 3000:
		k.step(DT)
		t += DT
		var v := k.speed * 3.6
		for m in [30, 60, 80]:
			if v >= m and not marks.has(m):
				marks[m] = t
	print("straight line: 0-30 %.1fs, 0-60 %.1fs, 0-80 %.1fs; at 25 s %.0f km/h, %.0f rpm, %.0f m" % [
		marks.get(30, -1.0), marks.get(60, -1.0), marks.get(80, -1.0), k.speed * 3.6, k.rpm, k.position.x])


func _brake() -> void:
	var k := KartPhysics.new()
	k.velocity = Vector2(25.0, 0.0)
	k.brake = 1.0
	var n := 0
	while k.velocity.length() > 0.5 and n < 1200:
		k.step(DT)
		n += 1
	print("braking 90 km/h to stop: %.1f s, %.0f m" % [n * DT, k.position.x])


func _full_lock(speed_kmh: int) -> void:
	var k := KartPhysics.new()
	var target := speed_kmh / 3.6
	k.velocity = Vector2(target, 0.0)
	k.steer_input = 1.0
	var max_slip_rear := 0.0
	var max_slip_front := 0.0
	for i in 360:
		k.throttle = 0.4 if k.velocity.length() < target else 0.0
		k.step(DT)
		max_slip_rear = maxf(max_slip_rear, absf(rad_to_deg(k.slip_rear)))
		max_slip_front = maxf(max_slip_front, absf(rad_to_deg(k.slip_front)))
	var sp := k.velocity.length()
	print("full-lock step at %d km/h assist=true: after 3 s %.0f km/h, yaw %.0f deg/s, lat g %.2f, peak slip F %.1f R %.1f deg" % [
		speed_kmh, sp * 3.6, rad_to_deg(k.yaw_rate), sp * absf(k.yaw_rate) / 9.81, max_slip_front, max_slip_rear])


func _corner(speed_kmh: int, action: String) -> void:
	var k := KartPhysics.new()
	var target := speed_kmh / 3.6
	k.velocity = Vector2(target, 0.0)
	k.steer_input = 0.6
	for i in 240:
		k.throttle = 0.35 if k.velocity.length() < target else 0.0
		k.step(DT)
	var h0 := k.heading
	k.brake = 1.0 if action == "brake" else 0.0
	k.throttle = 1.0 if action == "throttle" else 0.0
	var max_slip := 0.0
	for i in 240:
		k.step(DT)
		max_slip = maxf(max_slip, absf(rad_to_deg(k.slip_rear)))
	print("corner at %d km/h, %s at t=2 s: yaw change %.0f deg, peak rear slip %.1f deg, final %.0f km/h" % [
		speed_kmh, action, absf(rad_to_deg(k.heading - h0)), max_slip, k.velocity.length() * 3.6])


func _weave(speed_kmh: int, hz: float) -> void:
	var k := KartPhysics.new()
	var target := speed_kmh / 3.6
	k.velocity = Vector2(target, 0.0)
	var max_slip := 0.0
	for i in 600:
		var t := i * DT
		k.steer_input = (1.0 if int(floor(t * 2.0 * hz)) % 2 == 0 else -1.0) if t > 0.5 else 0.0
		k.throttle = 0.35 if k.velocity.length() < target else 0.0
		k.step(DT)
		max_slip = maxf(max_slip, absf(rad_to_deg(k.slip_rear)))
	print("weave at %d km/h, %.2f Hz: peak rear slip %.1f deg%s" % [
		speed_kmh, hz, max_slip, "  <-- SPIN" if max_slip > 30.0 else ""])

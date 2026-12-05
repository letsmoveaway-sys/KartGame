extends SceneTree
## Part 2 physics test: clutch, rear-only brake, real values, solid axle (inner wheel lift), tyre temperature and wear,
## marbles. Headless. Run via run_physics.bat -> physics_results.txt.

const DT := 1.0 / 120.0
var fails := 0
var checks := 0


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


## Flat ground, kart going `v` m/s straight ahead.
func _kart(v: float, preset := "balanced") -> KartPhysics:
	var k := KartPhysics.new()
	k.apply_preset(preset)
	k.reset(Vector2.ZERO, 0.0)
	k.velocity = Vector2(v, 0.0)
	return k


func _initialize() -> void:
	print("== physics test (part 2) ==")
	_values()
	_clutch()
	_power()
	_brake()
	_axle()
	_tyres()
	_marbles()
	print("== %d checks, %d failed ==" % [checks, fails])
	print("ALL PASS" if fails == 0 else "SOME FAILED")
	quit()


func _values() -> void:
	print("-- sourced values and flags")
	var k := KartPhysics.new()
	_check("mass is 130 kg (Super-LW 60 kg driver + 70 kg kart)", is_equal_approx(k.mass, 130.0))
	_check("wheelbase is the Birel N-35 1.07 m", is_equal_approx(k.wheelbase, 1.07))
	_check("clutch engages at 4000 rpm", is_equal_approx(k.clutch_engage_rpm, 4000.0))
	_check("braking is rear only", k.front_brake_share == 0.0)
	for key in ["mass", "overall_ratio", "rev_limit", "clutch_rpm", "torque_curve"]:
		_check("unconfirmed value flagged: %s" % key, KartPhysics.UNCONFIRMED_VALUES.has(key))


func _clutch() -> void:
	print("-- centrifugal clutch")
	var k := _kart(0.0)
	k.throttle = 1.0
	k.step(DT)
	_check("full throttle from rest revs the engine to the lock-up speed while it slips", absf(k.rpm - k.clutch_rpm) < 1.0, "%.0f rpm" % k.rpm)
	k.throttle = 0.0
	k.step(DT)
	_check("off throttle the clutch drops out (idle revs)", k.rpm < 4000.0, "%.0f rpm" % k.rpm)
	var t_feather := 0.0
	var t_full := 0.0
	for th in [0.05, 1.0]:
		var kk := _kart(0.0)
		kk.throttle = th
		for i in 120:
			kk.step(DT)
		if th < 0.5:
			t_feather = kk.velocity.length()
		else:
			t_full = kk.velocity.length()
	print("   speed after 1 s: feather %.2f m/s, full %.2f m/s" % [t_feather, t_full])
	_check("a feather of throttle does not engage the clutch (barely moves)", t_feather < 0.3)
	_check("full throttle launches the kart", t_full > 1.5)


func _power() -> void:
	print("-- power refit")
	var k := _kart(0.0)
	k.throttle = 1.0
	var v_at := {}
	var t := 0.0
	var a14_20 := []
	var last_v := 0.0
	while t < 30.0:
		k.step(DT)
		t += DT
		var v := k.velocity.length()
		if int(t * 120.0) % 120 == 0:
			if v > 14.0 and v < 20.0:
				a14_20.append(v - last_v)
			last_v = v
	var top := k.velocity.length() * 3.6
	var avg := 0.0
	for a in a14_20:
		avg += a
	avg /= maxf(a14_20.size(), 1)
	print("   top speed %.0f km/h, average acceleration 14-20 m/s: %.2f m/s2 (video best-acceleration envelope 1.7-2.1)" % [top, avg])
	_check("top speed 90-98 km/h (video 93)", top > 90.0 and top < 98.0, "%.0f" % top)
	_check("acceleration at 14-20 m/s is in the video envelope (1.4-2.6)", avg > 1.4 and avg < 2.6, "%.2f" % avg)


func _brake() -> void:
	print("-- rear-only braking")
	for preset in ["forgiving", "balanced", "lively"]:
		var k := _kart(25.0, preset)
		k.brake = 1.0
		var t := 0.0
		while k.velocity.length() > 0.5 and t < 8.0:
			k.step(DT)
			t += DT
		var g := 25.0 / t / 9.81
		print("   %s: 90 km/h to stop in %.2f s, average %.2f g" % [preset, t, g])
		_check("%s: rear-only brake still stops at 0.8-1.2 g" % preset, g > 0.8 and g < 1.2, "%.2f g" % g)


func _circle(k: KartPhysics, v: float, steer: float, secs: float) -> Dictionary:
	var peak_ay := 0.0
	var lift_max := 0.0
	for i in int(secs * 120.0):
		k.steer_input = steer
		k.throttle = 1.0 if k.velocity.length() < v else 0.0
		k.step(DT)
		peak_ay = maxf(peak_ay, absf(k.ay_body))
		lift_max = maxf(lift_max, k.inner_lift)
	return {"ay": peak_ay / 9.81, "lift": lift_max}


func _axle() -> void:
	print("-- solid axle and inner wheel lift")
	var slow := _circle(_kart(10.0), 10.0, 0.15, 4.0)
	print("   slow corner: %.2f g, lift %.2f" % [slow["ay"], slow["lift"]])
	_check("a gentle corner keeps both rear wheels down", slow["lift"] < 0.05, "%.2f" % slow["lift"])
	var k := _kart(20.0)
	var fast := _circle(k, 20.0, 1.0, 4.0)
	print("   fast corner right: %.2f g, lift %.2f, side %+.0f" % [fast["ay"], fast["lift"], k.inner_lift_side])
	_check("the fast corner reaches over 1.3 g", fast["ay"] > 1.3, "%.2f g" % fast["ay"])
	_check("the inner rear wheel lifts in it", fast["lift"] > 0.5, "%.2f" % fast["lift"])
	_check("turning right lifts the right wheel", k.inner_lift_side > 0.0)
	var kl := _kart(20.0)
	_circle(kl, 20.0, -1.0, 4.0)
	_check("turning left lifts the left wheel", kl.inner_lift_side < 0.0)
	# The axle drag: with it off, the same slow corner turns the kart faster (the axle was resisting yaw).
	var a := _kart(10.0)
	var b := _kart(10.0)
	b.solid_axle = false
	_circle(a, 10.0, 0.25, 4.0)
	_circle(b, 10.0, 0.25, 4.0)
	print("   slow corner yaw rate: solid axle %.3f rad/s, free axle %.3f rad/s" % [a.yaw_rate, b.yaw_rate])
	_check("the solid axle resists turning in a slow corner (lower yaw rate than a free axle)", absf(a.yaw_rate) < absf(b.yaw_rate))


func _tyres() -> void:
	print("-- tyre temperature and wear")
	var k := _kart(15.0)
	k.front_tyre.temp = 20.0
	k.rear_tyre.temp = 20.0
	var cold := k.rear_tyre.grip_factor()
	var warm := _kart(15.0).rear_tyre.grip_factor()
	print("   grip factor at 20 C %.3f, at start temperature %.3f" % [cold, warm])
	_check("cold tyres grip less than warm ones", cold < warm - 0.04)
	_check("a session-start tyre is close to full grip", warm > 0.98)
	var hot := _kart(15.0)
	hot.rear_tyre.temp = 95.0
	_check("overheated tyres lose grip", hot.rear_tyre.grip_factor() < warm - 0.05)
	# Five laps of the Silverstone GP with the AI driver: temperatures and wear after each lap.
	var ses := DriveSession.new()
	ses.load_track(0)
	ses.raw_override = {"key_steer": 0.0}
	ses.set_ai(true)
	var t := 0.0
	var laps_done := 0
	var tmax := 0.0
	var tmin := 99.0
	var rows := []
	while laps_done < 5 and t < 700.0:
		ses.step_input(DT)
		t += DT
		tmax = maxf(tmax, maxf(ses.kart.front_tyre.temp, ses.kart.rear_tyre.temp))
		tmin = minf(tmin, minf(ses.kart.front_tyre.temp, ses.kart.rear_tyre.temp))
		if ses.laps > laps_done:
			laps_done = ses.laps
			rows.append("lap %d: front %.0f C rear %.0f C, wear F %.1f%% R %.1f%%" % [laps_done, ses.kart.front_tyre.temp, ses.kart.rear_tyre.temp, ses.kart.front_tyre.wear * 100.0, ses.kart.rear_tyre.wear * 100.0])
	for r in rows:
		print("   ", r)
	var ft := ses.kart.front_tyre
	var rt := ses.kart.rear_tyre
	_check("the AI completed five laps", laps_done >= 5, "%d laps" % laps_done)
	_check("driving warms the tyres above the start temperature", maxf(ft.temp, rt.temp) > 52.0)
	_check("temperatures stay in a sane range (40-85 C)", tmin > 40.0 and tmax < 85.0, "%.0f-%.0f C" % [tmin, tmax])
	_check("wear builds", rt.wear > 0.002 or ft.wear > 0.002)
	_check("five laps cost under 3% grip", rt.grip_factor() > 0.97 and ft.grip_factor() > 0.97, "F %.3f R %.3f" % [ft.grip_factor(), rt.grip_factor()])
	var s := _kart(15.0)
	s.rear_tyre.thermal = false
	s.rear_tyre.temp = 5.0
	_check("thermal off gives full grip", is_equal_approx(s.rear_tyre.grip_factor(), 1.0))


func _marbles() -> void:
	print("-- marbles")
	var d := DriveSession.new()
	d.load_track(1)
	var half := d.track.half_at_s(100.0)
	_check("no marbles on the racing line (centre)", d.marble_density(100.0, 0.0) == 0.0)
	_check("marbles at the edge of the tarmac", d.marble_density(100.0, half) > 0.99)
	_check("marbles build gradually", d.marble_density(100.0, half * 0.75) > 0.1 and d.marble_density(100.0, half * 0.75) < 0.9)
	var at := 100.0
	var t := d.track.tangent_at_s(at)
	var side := t.rotated(PI * 0.5)
	var scales := []
	for lat in [0.0, half - 1.5]:
		d.reset_surface_state()
		d.tyre_dirt = 0.0
		d.kart.reset(d.track.point_at(at) + side * lat, t.angle())
		d.kart.velocity = t * 15.0
		for i in 60:
			d.kart.position = d.track.point_at(at) + side * lat
			d.kart.velocity = t * 15.0
			d.step(DT, 0.0, 0.0, 0.0)
		scales.append([d.kart.mu_rear_scale, d.marble_under, d.tyre_dirt])
	print("   centre: rear grip scale %.3f, marbles %.2f, dirt %.3f | edge: %.3f, %.2f, %.3f" % [scales[0][0], scales[0][1], scales[0][2], scales[1][0], scales[1][1], scales[1][2]])
	_check("grip is full on the racing line", scales[0][0] > 0.999)
	_check("grip is down off the line", scales[1][0] < scales[0][0] - 0.03)
	_check("the HUD flags marbles off the line", scales[1][1] > 0.1)
	d.marble_buildup = 0.0
	d.tyre_dirt = 0.0
	d.reset_surface_state()
	d.kart.position = d.track.point_at(at) + side * (half - 1.5)
	d.step(DT, 0.0, 0.0, 0.0)
	_check("a swept track (buildup 0) has no marble grip loss", d.kart.mu_rear_scale > 0.999, "%.4f, dirt %.4f, upset %.3f, surface %d" % [d.kart.mu_rear_scale, d.tyre_dirt, d.kerb_upset, d.surface_id])
	d.marble_buildup = 1.0
	d.tyre_dirt = 0.0
	for i in 1200:
		d.kart.position = d.track.point_at(at) + side * (half - 1.5)
		d.kart.velocity = t * 15.0
		d.step(DT, 0.0, 0.0, 0.0)
	print("   after 10 s in full marbles: tyre dirt %.2f" % d.tyre_dirt)
	_check("marbles dirty the tyres but only up to the cap", d.tyre_dirt > 0.05 and d.tyre_dirt <= DriveSession.MARBLE_DIRT_CAP + 0.001)

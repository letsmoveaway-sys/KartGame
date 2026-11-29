extends SceneTree
## C9 / C10 / C11 / I1b contact test: tyre and concrete walls, kerbs and kerb hop, surfaces (gravel, grass, dirt),
## braking (stop distance, brake then turn-in), determinism, and the tyre sound. Runs headless, no audio device.
## Run via run_contact.bat -> contact_results.txt. Constants are printed so a FAIL can be read against the numbers.

const SoundScript := preload("res://scripts/tyre_sound.gd")

var fails := 0
var checks := 0


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _session(track_index := 1) -> DriveSession:
	var s := DriveSession.new()
	s.load_track(track_index)
	return s


## Puts the kart at distance s along the lap, `lateral` m to the right of the centreline (+), heading `yaw` radians
## off the track direction, moving at `speed` m/s along its heading.
func _place(s: DriveSession, at_s: float, lateral: float, yaw: float, speed: float) -> void:
	var t := s.track.tangent_at_s(at_s)
	var side := t.rotated(PI * 0.5)
	var pos := s.track.point_at(at_s) + side * lateral
	var h := t.angle() + yaw
	s.kart.reset(pos, h)
	s.kart.velocity = Vector2.from_angle(h) * speed
	s.reset_surface_state()
	s.wall_hits = 0


## A stretch of track where the centreline is straight for `span` m (so a wall test is a wall test, not a corner).
func _straight_s(s: DriveSession, span := 40.0) -> float:
	var best := 0.0
	var best_c := INF
	var L := s.track.length
	var at := 0.0
	while at < L:
		var a := s.track.tangent_at_s(at).angle()
		var b := s.track.tangent_at_s(at + span).angle()
		var c := absf(angle_difference(a, b))
		if c < best_c:
			best_c = c
			best = at
		at += 10.0
	return best


func _run(s: DriveSession, secs: float, steer: float, throttle: float, brake: float) -> Dictionary:
	var peak_yaw := 0.0
	var max_lat := 0.0
	var peak_rear := 0.0
	for i in int(secs * 120.0):
		s.step(1.0 / 120.0, steer, throttle, brake)
		peak_yaw = maxf(peak_yaw, absf(s.kart.yaw_rate))
		max_lat = maxf(max_lat, absf(s.track_lateral))
		peak_rear = maxf(peak_rear, absf(s.kart.slip_rear))
	return {"peak_yaw": peak_yaw, "max_lat": max_lat, "peak_rear": rad_to_deg(peak_rear)}


func _initialize() -> void:
	print("== contact test (C9 walls, C10 kerbs, C11 surfaces, braking, tyre sound) ==")
	print("-- constants: wall offset %.1f m, tyre wall K %.0f C %.0f give %.2f m, brake max %.0f N front share %.2f, analog steer scale %.2f" % [
		DriveSession.WALL_OFFSET, DriveSession.TYRE_WALL_K, DriveSession.TYRE_WALL_C, DriveSession.TYRE_WALL_GIVE,
		KartPhysics.new().brake_force_max, KartPhysics.new().front_brake_share, KartPhysics.new().analog_steer_k_scale])
	_test_surface_lookup()
	_test_walls()
	_test_kerbs()
	_test_surfaces_and_dirt()
	_test_braking()
	_test_determinism()
	_test_sound()
	print("== %d checks, %d failed ==" % [checks, fails])
	print("ALL PASS" if fails == 0 else "SOME FAILED")
	quit(1 if fails > 0 else 0)


func _test_surface_lookup() -> void:
	print("-- surface lookup by offset from the centreline")
	var s := _session()
	var at := _straight_s(s)
	var e := s.track.width * 0.5
	_check("on the track = tarmac", s.track.surface_at(at, 0.0) == TrackData.SURF_TARMAC)
	_check("just past the edge = a kerb", s.track.surface_at(at, e + 0.2) in [TrackData.SURF_KERB_FLAT, TrackData.SURF_KERB_RAISED])
	_check("1.5 m past the edge is run-off or loose", s.track.surface_at(at, e + 1.5) >= TrackData.SURF_RUNOFF)
	_check("beside the wall is gravel or grass", s.track.surface_at(at, e + DriveSession.WALL_OFFSET - 0.1) >= TrackData.SURF_GRAVEL)
	_check("both sides are symmetric on tarmac", s.track.surface_at(at, -(e - 0.1)) == TrackData.SURF_TARMAC)
	var q := s.track.query(s.track.point_at(at) + s.track.tangent_at_s(at).rotated(PI * 0.5) * 2.0)
	_check("query reports + lateral on the right and a tangent", q["lateral"] > 1.9 and q["lateral"] < 2.1 and q.has("tangent"), "lateral %.2f" % q["lateral"])


func _wall_case(wall: String, kmh: float, yaw_deg: float, secs := 2.5) -> Dictionary:
	var s := _session()
	s.track.wall_type = wall
	var at := _straight_s(s)
	var e := s.track.width * 0.5
	_place(s, at, e + DriveSession.WALL_OFFSET - 1.5, deg_to_rad(yaw_deg), kmh / 3.6)
	var v0 := s.kart.velocity.length()
	var r := _run(s, secs, 0.0, 0.0, 0.0)
	r["v_frac"] = s.kart.velocity.length() / v0
	r["hits"] = s.wall_hits
	r["dent"] = s.wall_deflection
	r["edge"] = r["max_lat"] - e
	r["impact"] = s.last_impact
	return r


func _test_walls() -> void:
	print("-- walls (kart coasting into the right-hand wall, steering straight)")
	for wall in ["tyres", "concrete"]:
		var r := _wall_case(wall, 60.0, 20.0)
		print("   %s 60 km/h 20 deg: hits %d, impact %.1f m/s, kept %.0f%% speed, farthest %.2f m past the edge (wall at %.1f), peak yaw %.0f deg/s" % [
			wall, r["hits"], r["impact"], r["v_frac"] * 100.0, r["edge"], DriveSession.WALL_OFFSET, rad_to_deg(r["peak_yaw"])])
		_check("%s: the kart hits the wall" % wall, r["hits"] >= 1)
		_check("%s: the kart does not go through" % wall, r["edge"] < DriveSession.WALL_OFFSET + (DriveSession.TYRE_WALL_GIVE if wall == "tyres" else 0.2) + 0.15)
		_check("%s: the impact speed is plausible (about 60 km/h x sin 20 = 5.7 m/s)" % wall, r["impact"] > 3.0 and r["impact"] < 9.0)
		_check("%s: a shallow hit keeps most of the speed" % wall, r["v_frac"] > 0.3, "%.2f" % r["v_frac"])
	var a := _wall_case("tyres", 60.0, 90.0)
	var b := _wall_case("concrete", 60.0, 90.0)
	print("   head-on 60 km/h: tyres dent %.2f m, kept %.0f%%, peak yaw %.0f deg/s | concrete kept %.0f%%, peak yaw %.0f deg/s" % [
		a["dent"], a["v_frac"] * 100.0, rad_to_deg(a["peak_yaw"]), b["v_frac"] * 100.0, rad_to_deg(b["peak_yaw"])])
	_check("head-on on a tyre stack stops the kart", a["v_frac"] < 0.2)
	_check("head-on does not spin a tyre stack kart much", rad_to_deg(a["peak_yaw"]) < 200.0, "%.0f deg/s" % rad_to_deg(a["peak_yaw"]))
	_check("concrete is harder than tyres (more rebound or more spin)", b["v_frac"] >= a["v_frac"] - 0.02 or b["peak_yaw"] >= a["peak_yaw"])
	var g := _wall_case("tyres", 20.0, 10.0, 1.5)
	print("   glance 20 km/h 10 deg on tyres: kept %.0f%% speed" % (g["v_frac"] * 100.0))
	_check("a gentle glance keeps most of the speed", g["v_frac"] > 0.4, "%.2f" % g["v_frac"])
	var slow := _wall_case("tyres", 5.0, 30.0, 1.0)
	_check("a very slow nudge does not count as a hit sound spam (<= 2 hits)", slow["hits"] <= 2, "%d" % slow["hits"])
	var s := _session()
	var at := _straight_s(s)
	_place(s, at, 0.0, 0.0, 20.0)
	_run(s, 1.0, 0.0, 0.0, 0.0)
	_check("no contact in the middle of the track", not s.wall_contact and s.wall_hits == 0)


func _test_kerbs() -> void:
	print("-- kerbs (C10)")
	var s := _session(0)
	var found := -1.0
	var side := 1.0
	var at := 0.0
	while at < s.track.length:
		for sd in [1.0, -1.0]:
			if s.track.kerb_raise(sd, at) > 0.9 and s.track.kerb_raise(sd, at + 6.0) > 0.9:
				found = at
				side = sd
				break
		if found >= 0.0:
			break
		at += 5.0
	_check("the circuit has raised kerbs", found >= 0.0)
	if found < 0.0:
		return
	var e := s.track.width * 0.5
	_place(s, found, side * (e - 0.4), 0.0, 15.0)
	s.kart.steer_input = 0.0
	var max_lift := 0.0
	var rumble := 0.0
	var serial0 := s.kerb_hit_serial
	var surf_seen := {}
	# Drive diagonally onto the kerb: slight steer towards it.
	for i in 150:
		s.step(1.0 / 120.0, side * 0.12, 0.2, 0.0)
		for l in s.wheel_lift:
			max_lift = maxf(max_lift, l)
		rumble = maxf(rumble, s.rumble)
		surf_seen[s.surface_id] = true
	print("   raised kerb at s=%.0f (side %+.0f): peak wheel lift %.3f m, peak rumble %.2f, kerb strikes %d, surfaces seen %s" % [found, side, max_lift, rumble, s.kerb_hit_serial - serial0, str(surf_seen.keys())])
	_check("a wheel on a raised kerb lifts it", max_lift > 0.005, "%.3f" % max_lift)
	_check("a raised kerb shakes the kart", rumble > 0.3, "%.2f" % rumble)
	_check("a kerb strike was registered", s.kerb_hit_serial > serial0)
	_check("one kerb hop does not flip the kart (lift under 0.25 m)", max_lift < 0.25)
	_check("tarmac, flat and raised kerb tables agree with surface_at", s.track.surface_at(found, side * (e + 0.3)) == TrackData.SURF_KERB_RAISED)


func _test_surfaces_and_dirt() -> void:
	print("-- surfaces and dirt (C11)")
	var s := _session()
	var at := _straight_s(s)
	var e := s.track.width * 0.5
	_place(s, at, e + 1.8, 0.0, 15.0)
	_run(s, 0.1, 0.0, 0.0, 0.0)
	var surf := s.surface_id
	print("   at %.1f m past the edge: surface %s, mu scales front %.2f rear %.2f" % [1.8, DriveSession.SURFACE_NAMES[surf], s.kart.mu_front_scale, s.kart.mu_rear_scale])
	_check("beside the track is a loose surface", surf >= TrackData.SURF_RUNOFF)
	if surf >= TrackData.SURF_GRAVEL:
		_check("gravel has less grip than tarmac", s.kart.mu_front_scale < 0.7)
		var v0 := 15.0
		_run(s, 0.8, 0.0, 0.0, 0.0)
		_check("gravel slows a coasting kart faster than tarmac would", s.kart.velocity.length() < v0 * 0.88, "%.1f m/s" % s.kart.velocity.length())
	var d := _session()
	d.update_dirt(10.0, [TrackData.SURF_GRAVEL, TrackData.SURF_GRAVEL, TrackData.SURF_GRAVEL, TrackData.SURF_GRAVEL])
	var picked := d.tyre_dirt
	_check("driving on gravel picks up dirt", picked > 0.3, "%.2f" % picked)
	d.update_dirt(100.0, [0, 0, 0, 0])
	_check("tarmac cleans dirt slowly", d.tyre_dirt < picked and d.tyre_dirt > 0.0, "%.2f" % d.tyre_dirt)
	d.update_dirt(2000.0, [0, 0, 0, 0])
	_check("2 km of tarmac cleans the tyres fully", is_zero_approx(d.tyre_dirt))
	var dirty := _session()
	_place(dirty, _straight_s(dirty), 0.0, 0.0, 15.0)
	dirty.tyre_dirt = 1.0
	_run(dirty, 0.1, 0.0, 0.0, 0.0)
	var clean := _session()
	_place(clean, _straight_s(clean), 0.0, 0.0, 15.0)
	_run(clean, 0.1, 0.0, 0.0, 0.0)
	_check("dirty tyres grip less than clean ones", dirty.kart.mu_front_scale < clean.kart.mu_front_scale - 0.1, "%.2f vs %.2f" % [dirty.kart.mu_front_scale, clean.kart.mu_front_scale])
	_check("clean tyres on tarmac have full grip", clean.kart.mu_front_scale > 0.97)
	var f := _session()
	f.track.outer_surface = "grass"
	_check("outer_surface 'grass' switches the outer ground", f.track.surface_at(_straight_s(f), f.track.width * 0.5 + 2.0) in [TrackData.SURF_GRASS, TrackData.SURF_RUNOFF])


func _brake_stop(kmh: float, preset := "balanced") -> Dictionary:
	var s := DriveSession.new()
	s.arena = true
	s.load_track(1)
	s.arena = true
	s.kart.apply_preset(preset)
	s.kart.reset(Vector2.ZERO, 0.0)
	s.kart.velocity = Vector2(kmh / 3.6, 0.0)
	var t := 0.0
	var peak_g := 0.0
	while s.kart.velocity.length() > 0.2 and t < 8.0:
		var v_before := s.kart.velocity.length()
		s.step(1.0 / 120.0, 0.0, 0.0, 1.0)
		peak_g = maxf(peak_g, (v_before - s.kart.velocity.length()) * 120.0 / 9.81)
		t += 1.0 / 120.0
	return {"t": t, "dist": s.kart.position.x, "avg_g": (kmh / 3.6) / t / 9.81, "peak_g": peak_g}


func _test_braking() -> void:
	print("-- braking (calibrated to the Club100 onboard video: about 0.9-1.0 g from 90 km/h; not Club100 hardware)")
	for p in ["forgiving", "balanced", "lively"]:
		var r := _brake_stop(90.0, p)
		print("   %s: 90 km/h to stop %.2f s, %.1f m, average %.2f g" % [p, r["t"], r["dist"], r["avg_g"]])
		_check("%s: 90 km/h full brake averages 0.85-1.15 g" % p, r["avg_g"] > 0.85 and r["avg_g"] < 1.15, "%.2f g" % r["avg_g"])
	var b90 := _brake_stop(90.0)
	var b60 := _brake_stop(60.0)
	_check("stop distance from 90 km/h is 28-38 m", b90["dist"] > 28.0 and b90["dist"] < 38.0, "%.1f m" % b90["dist"])
	_check("stop distance from 60 km/h is 14-18 m", b60["dist"] > 14.0 and b60["dist"] < 18.0, "%.1f m" % b60["dist"])
	_check("60 km/h stops in under half the 90 km/h distance + 5 m", b60["dist"] < b90["dist"] * 0.5 + 5.0)
	# Brake, then turn in at hairpin entry speed.
	for p in ["forgiving", "balanced", "lively"]:
		for analog in [false, true]:
			var s := DriveSession.new()
			s.arena = true
			s.load_track(1)
			s.arena = true
			s.kart.apply_preset(p)
			s.kart.analog_input = analog
			s.kart.reset(Vector2.ZERO, 0.0)
			s.kart.velocity = Vector2(80.0 / 3.6, 0.0)
			for i in 90:
				s.step(1.0 / 120.0, 0.0, 0.0, 1.0)      # brake 0.75 s with the wheel straight
			var v_entry := s.kart.velocity.length()
			var h0 := s.kart.heading
			# The steering assist caps the lock at speed (well below steer_max), so measure how fast the steering
			# reaches 90% of the lock it actually ends up using in the first second, not 90% of steer_max.
			var t90 := -1.0
			var peak_rear := 0.0
			var t := 0.0
			var steer_series: Array[float] = []
			for i in 240:
				s.step(1.0 / 120.0, 1.0, 0.0, 0.3)       # full lock, light brake (trail)
				t += 1.0 / 120.0
				peak_rear = maxf(peak_rear, absf(s.kart.slip_rear))
				steer_series.append(absf(s.kart.steer))
			var plateau := 0.0
			for i in 120:
				plateau = maxf(plateau, steer_series[i])
			for i in 120:
				if steer_series[i] >= 0.9 * plateau:
					t90 = float(i + 1) / 120.0
					break
			var turned := rad_to_deg(absf(angle_difference(h0, s.kart.heading)))
			print("   %s %s: entry %.0f km/h, 90%% lock after %.2f s, heading change %.0f deg in 2 s, peak rear slip %.0f deg" % [
				p, "pad" if analog else "keys", v_entry * 3.6, t90, turned, rad_to_deg(peak_rear)])
			_check("%s %s: turn-in after braking reaches the lock" % [p, "pad" if analog else "keys"], t90 > 0.0 and t90 < 0.8, "%.2f s" % t90)
			_check("%s %s: the kart turns at least 70 deg in 2 s after braking" % [p, "pad" if analog else "keys"], turned > 70.0, "%.0f deg" % turned)
			_check("%s %s: no spin (rear slip under 40 deg)" % [p, "pad" if analog else "keys"], rad_to_deg(peak_rear) < 40.0, "%.0f deg" % rad_to_deg(peak_rear))


func _test_determinism() -> void:
	print("-- determinism")
	var out := []
	for k in 2:
		var s := _session()
		_place(s, _straight_s(s), 3.0, deg_to_rad(15.0), 18.0)
		_run(s, 3.0, 0.05, 0.4, 0.0)
		out.append([s.kart.position, s.kart.heading, s.wall_hits, s.tyre_dirt])
	_check("two identical runs end in the same state", out[0] == out[1], str(out[0]) + " vs " + str(out[1]))


func _test_sound() -> void:
	print("-- tyre sound (no audio device)")
	var snd = SoundScript.new()
	var quiet = snd.render(2205, {"speed": 0.0, "surface": 0, "slip": 0.0})
	var q := _rms(quiet)
	var squeal = snd.render(4410, {"speed": 20.0, "surface": 0, "slip": 14.0})
	var sq := _rms(squeal)
	var gravel = snd.render(4410, {"speed": 20.0, "surface": 4, "slip": 0.0})
	var gr := _rms(gravel)
	var tar = snd.render(4410, {"speed": 20.0, "surface": 0, "slip": 0.0})
	var ta := _rms(tar)
	var soft = SoundScript.new().render(3000, {"speed": 10.0, "surface": 0, "impact": 1.0, "hard": false})
	var hard = SoundScript.new().render(3000, {"speed": 10.0, "surface": 0, "impact": 1.0, "hard": true})
	var kerb = SoundScript.new().render(4410, {"speed": 20.0, "surface": 2, "rumble": 1.0})
	print("   rms: standing %.4f, squealing %.4f, gravel %.4f, tarmac %.4f, tyre thump %.4f, concrete crack %.4f, kerb %.4f" % [q, sq, gr, ta, _rms(soft), _rms(hard), _rms(kerb)])
	_check("a standing kart is practically silent (rms under 0.005)", q < 0.005)
	_check("squeal is much louder than quiet rolling", sq > ta * 3.0 and sq > 0.01)
	_check("gravel is louder than tarmac", gr > ta * 1.5)
	_check("impacts make a sound", _rms(soft) > 0.01 and _rms(hard) > 0.01)
	_check("a raised kerb rumbles", _rms(kerb) > 0.01)
	var ok := true
	for buf in [squeal, soft, hard, kerb]:
		for fr in buf:
			if not is_finite(fr.x) or absf(fr.x) > 1.0:
				ok = false
	_check("all samples finite and within -1..1", ok)
	snd.free()


func _rms(buf: PackedVector2Array) -> float:
	var acc := 0.0
	for fr in buf:
		acc += fr.x * fr.x
	return sqrt(acc / maxf(buf.size(), 1))

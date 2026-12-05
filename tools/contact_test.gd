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
	_test_driver_feedback()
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
	var e := s.track.half_at_s(at)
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
	var e := s.track.half_at_s(at)
	_place(s, at, e + DriveSession.WALL_OFFSET - 1.5, deg_to_rad(yaw_deg), kmh / 3.6)
	var v0 := s.kart.velocity.length()
	# The kart crosses run-off before the wall, so the speed kept over the whole run mixes grass drag with the wall. Also
	# record the speed at the first hit and 0.4 s later: that isolates what the wall itself took.
	var v_hit := -1.0
	var v_after := -1.0
	var t_hit := 0.0
	var r := {"peak_yaw": 0.0, "max_lat": 0.0, "peak_rear": 0.0}
	for i in int(secs * 120.0):
		s.step(1.0 / 120.0, 0.0, 0.0, 0.0)
		r["peak_yaw"] = maxf(r["peak_yaw"], absf(s.kart.yaw_rate))
		r["max_lat"] = maxf(r["max_lat"], absf(s.track_lateral))
		r["peak_rear"] = maxf(r["peak_rear"], rad_to_deg(absf(s.kart.slip_rear)))
		if v_hit < 0.0 and (s.wall_hits > 0 or s.wall_contact):
			v_hit = s.kart.velocity.length()
			t_hit = i / 120.0
		if v_hit >= 0.0 and v_after < 0.0 and i / 120.0 >= t_hit + 0.4:
			v_after = s.kart.velocity.length()
	r["v_frac"] = s.kart.velocity.length() / v0
	r["v_wall_frac"] = (v_after / v_hit) if (v_hit > 0.0 and v_after >= 0.0) else r["v_frac"]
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
	print("   glance 20 km/h 10 deg on tyres: kept %.0f%% speed over the run, %.0f%% in the 0.4 s after the hit" % [g["v_frac"] * 100.0, g["v_wall_frac"] * 100.0])
	_check("a gentle glance keeps most of the speed through the hit", g["v_wall_frac"] > 0.5, "%.2f" % g["v_wall_frac"])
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
	var e := s.track.half_at_s(found)   # the track widens and narrows, so ask for the width at this spot
	_place(s, found, side * (e - 0.4), 0.0, 15.0)
	s.kart.steer_input = 0.0
	var max_lift := 0.0
	var rumble := 0.0
	var serial0 := s.kerb_hit_serial
	var surf_seen := {}
	var peak_upset := 0.0
	var min_mu := 9.0
	var peak_shake := 0.0
	# Drive diagonally onto the kerb: slight steer towards it.
	for i in 150:
		s.step(1.0 / 120.0, side * 0.12, 0.2, 0.0)
		for l in s.wheel_lift:
			max_lift = maxf(max_lift, l)
		rumble = maxf(rumble, s.rumble)
		peak_upset = maxf(peak_upset, s.kerb_upset)
		min_mu = minf(min_mu, minf(s.kart.mu_front_scale, s.kart.mu_rear_scale))
		peak_shake = maxf(peak_shake, s.shake)
		surf_seen[s.surface_id] = true
	print("   raised kerb at s=%.0f (side %+.0f): peak wheel lift %.3f m, peak rumble %.2f, kerb strikes %d, surfaces seen %s" % [found, side, max_lift, rumble, s.kerb_hit_serial - serial0, str(surf_seen.keys())])
	_check("a wheel on a raised kerb lifts it", max_lift > 0.005, "%.3f" % max_lift)
	_check("a raised kerb shakes the kart", rumble > 0.3, "%.2f" % rumble)
	_check("a kerb strike was registered", s.kerb_hit_serial > serial0)
	_check("one kerb hop does not flip the kart (lift under 0.25 m)", max_lift < 0.25)
	print("   kerb: peak upset %.2f, lowest grip scale %.2f, peak shake %.2f" % [peak_upset, min_mu, peak_shake])
	_check("a raised kerb unsettles the kart (grip upset above 0.5)", peak_upset > 0.5, "%.2f" % peak_upset)
	_check("a raised kerb costs grip (a wheel on it: below 0.9 of tarmac)", min_mu < 0.9, "%.2f" % min_mu)
	_check("a raised kerb is not worse than gravel (grip above 0.6)", min_mu > 0.6, "%.2f" % min_mu)
	_check("tarmac, flat and raised kerb tables agree with surface_at", s.track.surface_at(found, side * (e + 0.3)) == TrackData.SURF_KERB_RAISED)


## Dan's son's feedback, 2026-12-05: width varies, steering can be flicked at speed, kerbs bite, run-off is rippled and slows.
# Flick time grows with speed on purpose (steer_flick_speed_k = 2, added after full-lock weaves at 60-95 km/h spun the kart):
# about 0.4 s to 90% lock at 90 km/h. These two checks used to demand 0.15 s / 0.25 s, from before that change.
func _test_driver_feedback() -> void:
	print("-- driver feedback 2026-12-05 (width, flick steering, kerbs, run-off)")
	var s := _session(0)
	var hmin := INF
	var hmax := 0.0
	var narrow := 0.0
	var at := 0.0
	while at < s.track.length:
		var h := s.track.half_at_s(at)
		if h < hmin:
			hmin = h
			narrow = at
		hmax = maxf(hmax, h)
		at += 5.0
	print("   track width %.1f-%.1f m (narrowest at s=%.0f)" % [hmin * 2.0, hmax * 2.0, narrow])
	_check("track width varies around the lap (at least 1.5 m between narrowest and widest)", (hmax - hmin) * 2.0 >= 1.5, "%.2f m" % ((hmax - hmin) * 2.0))
	_check("the start line is the nominal width", is_equal_approx(s.track.half_at_s(0.0), s.track.width * 0.5))
	_check("no section is narrower than 9 m or wider than the nominal width", hmin * 2.0 >= 9.0 and hmax <= s.track.width * 0.5 + 0.01)
	_check("at the narrowest point the kerb starts at the local edge", s.track.surface_at(narrow, hmin + 0.2) in [TrackData.SURF_KERB_FLAT, TrackData.SURF_KERB_RAISED] and s.track.surface_at(narrow, hmin - 0.2) == TrackData.SURF_TARMAC)
	# Flick steering: time for the front wheels to swing to 90% of the lock the assist allows, at 90 km/h.
	for analog in [true, false]:
		var k := KartPhysics.new()
		k.apply_preset("balanced")
		k.analog_input = analog
		k.velocity = Vector2(25.0, 0.0)
		k.steer_input = 1.0
		k.throttle = 0.4
		var steer_t := []
		for i in 60:
			k.step(1.0 / 120.0)
			steer_t.append(k.steer)
		var lock_end: float = steer_t[59]
		var t90 := -1.0
		for i in 60:
			if float(steer_t[i]) >= 0.9 * lock_end:
				t90 = float(i + 1) / 120.0
				break
		print("   %s at 90 km/h: lock %.3f rad, 90%% of it in %.2f s" % ["stick" if analog else "keys", lock_end, t90])
		_check("%s: steering can be flicked at 90 km/h (90%% of the lock in under %.2f s)" % ["stick" if analog else "keys", 0.5 if analog else 0.5], t90 > 0.0 and t90 < 0.5, "%.2f s" % t90)
	# Run-off: a rippled strip that shakes and slows. Found on the outside of a corner, coasting at 20 m/s.
	var ro_at := -1.0
	var ro_side := 1.0
	at = 0.0
	while at < s.track.length and ro_at < 0.0:
		for sd in [1.0, -1.0]:
			if s.track.kerb_raise(-sd, at) > 0.95 and s.track.kerb_raise(-sd, at + 8.0) > 0.95 and s.track.kerb_raise(-sd, at - 8.0) > 0.95:
				ro_at = at
				ro_side = sd
				break
		at += 5.0
	_check("the circuit has a stretch of painted run-off", ro_at >= 0.0)
	if ro_at >= 0.0:
		var e := s.track.half_at_s(ro_at)
		var lat := ro_side * (e + TrackData.KERB_WIDTH + 0.7)
		var ra := _ride(ro_at - 4.0, lat, 20.0, 0.8)
		var rb := _ride(ro_at - 4.0, 0.0, 20.0, 0.8)
		var va: float = ra["v"]
		var vb: float = rb["v"]
		var rum: float = ra["rumble"]
		var lift: float = ra["lift"]
		print("   riding the run-off for 0.8 s from 20 m/s: %.1f m/s (tarmac %.1f), rumble %.2f, peak wheel lift %.3f m, surfaces %s" % [va, vb, rum, lift, str(ra["surfaces"])])
		_check("run-off is felt as rumble", rum > 0.4, "%.2f" % rum)
		_check("run-off slows the kart more than tarmac (at least 1.0 m/s more in 0.8 s)", vb - va > 1.0, "%.1f vs %.1f" % [va, vb])
		_check("run-off bumps are small (wheel lift under 0.06 m; the hop was raised on purpose after the 2026-12-05 feedback that run-off was too soft)", lift < 0.06, "%.3f" % lift)


## Coasts a kart along the track at lateral offset `lat` for `secs`, keeping it parallel to the centreline (it turns with
## the track, so it stays on a corner's run-off strip). Returns the final speed, peak rumble, peak wheel lift and surfaces seen.
func _ride(start_s: float, lat: float, v0: float, secs: float) -> Dictionary:
	var d := _session(0)
	var v := v0
	var sp := start_s
	var seen := {}
	var rum := 0.0
	var lift := 0.0
	for i in int(secs * 120.0):
		var t := d.track.tangent_at_s(sp)
		d.kart.position = d.track.point_at(sp) + t.rotated(PI * 0.5) * lat
		d.kart.heading = t.angle()
		d.kart.velocity = t * v
		d.kart.yaw_rate = 0.0
		d.step(1.0 / 120.0, 0.0, 0.0, 0.0)
		v = d.kart.velocity.length()
		sp += v / 120.0
		seen[d.surface_id] = true
		rum = maxf(rum, d.rumble)
		for l in d.wheel_lift:
			lift = maxf(lift, l)
	return {"v": v, "rumble": rum, "lift": lift, "surfaces": seen.keys()}


func _test_surfaces_and_dirt() -> void:
	print("-- surfaces and dirt (C11)")
	var s := _session()
	var at := _straight_s(s)
	var e := s.track.half_at_s(at)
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
	_check("stop distance from 90 km/h is 25-38 m (pedal-limited near 1.1 g, video 1.13 g)", b90["dist"] > 25.0 and b90["dist"] < 38.0, "%.1f m" % b90["dist"])
	_check("stop distance from 60 km/h is 11-18 m", b60["dist"] > 11.0 and b60["dist"] < 18.0, "%.1f m" % b60["dist"])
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
			# 1.0 s, not 0.8: the allowed lock grows as the braking kart slows, so a high-grip preset keeps winding on for longer.
			_check("%s %s: turn-in after braking reaches the lock" % [p, "pad" if analog else "keys"], t90 > 0.0 and t90 < 1.0, "%.2f s" % t90)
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
	_check("squeal is clearly louder than quiet rolling (over 2x)", sq > ta * 2.0 and sq > 0.01)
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

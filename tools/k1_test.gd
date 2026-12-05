extends SceneTree
## K1 test: racing line, speed plan and the AI driver on Kart Silverstone GP. Runs headless.
## Run via run_k1.bat -> k1_results.txt. The AI drives through DriveSession.step_input() (the same path F8 uses),
## so surfaces, kerbs, walls and lap timing are the real game code.
##
## The lap-time target in the roadmap (near the real Club100 1:12) is NOT checked here: on the current OSM trace and
## physics the best possible lap is about 95 s (see the plan line). D2 (track overlay/width) and C14 (grip) close
## that gap; this test checks that the AI laps CLEANLY and close to what the physics allows.

const RacingLine := preload("res://scripts/racing_line.gd")
const DT := 1.0 / 120.0
const VIDEO_LAP := 72.0

var fails := 0
var checks := 0


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _initialize() -> void:
	var t0 := Time.get_ticks_msec()
	_line_checks()
	var bal := _ai_laps("balanced", 3, true)
	_ai_laps("forgiving", 3, false)
	_ai_laps("lively", 3, false)
	print("-- determinism")
	var again := _ai_laps("balanced", 2, false, true)
	_check("two identical AI runs give the same lap times", again.size() >= 2 and bal.size() >= 2 and absf(again[1] - bal[1]) < 0.0005,
		"%s vs %s" % [str(again), str(bal)])
	print("-- F8 toggle")
	var s := DriveSession.new()
	s.load_track(0)
	_check("set_ai(true) works on Silverstone GP", s.set_ai(true) and s.ai_enabled)
	_check("HUD says the AI is driving", s.hud_text("").find("AI DRIVING") >= 0)
	s.set_ai(false)
	_check("set_ai(false) hands the kart back", not s.ai_enabled)
	s.load_track(1)
	_check("the AI also builds a line on the test circuit (fallback solver if no line file)", s.set_ai(true), s.ai_line.source if s.ai_line else "none")
	s.toggle_arena()
	_check("no AI in the open arena", not s.set_ai(true))
	print("== %d checks, %d failed ==" % [checks, fails])
	print("ALL PASS" if fails == 0 else "SOME FAILED")
	print("(%.1f s)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	quit()


func _line_checks() -> void:
	print("-- racing line")
	var track := TrackData.new()
	track.load_json("res://data/tracks/kart_silverstone_gp.json")
	var l := RacingLine.new()
	var ok := l.setup(track, "res://data/tracks/kart_silverstone_gp.json")
	_check("line loads from data/lines/kart_silverstone_gp.line.json", ok and l.source == "file", l.source)
	var worst := -99.0   # how far the line's centre is past its limit (the local half width minus the margin); <= 0 = inside
	for p in l.pts:
		var q := track.query(p)
		worst = maxf(worst, absf(float(q["lateral"])) - (track.half_from_query(q) - RacingLine.DEFAULT_MARGIN))
	_check("line stays inside the track (centre at least %.1f m from the local edge)" % RacingLine.DEFAULT_MARGIN, worst <= 0.05, "worst %.2f m past the limit" % worst)
	var kmax := 0.0
	for c in l.k:
		kmax = maxf(kmax, absf(c))
	print("   line %.0f m (centreline %.0f m), %d points, tightest radius %.1f m" % [l.length, track.length, l.pts.size(), 1.0 / kmax])
	_check("line is shorter than the centreline", l.length < track.length)
	var kart := KartPhysics.new()
	kart.apply_preset("balanced")
	l.build_plan(kart)
	var vmin := 99.0
	var vmax := 0.0
	for x in l.v:
		vmin = minf(vmin, x)
		vmax = maxf(vmax, x)
	print("   plan (balanced): %.1f s, %.0f-%.0f km/h, limits %.2f g cornering / %.2f g braking; full-throttle accel %.2f m/s2 at 10 m/s, %.2f at 22" % [
		l.plan_time, vmin * 3.6, vmax * 3.6, l.lat_g, l.brake_g, l.accel_at(10.0), l.accel_at(22.0)])
	_check("plan lap is a sane number (70-110 s on today's track and physics; video lap 72 s)", l.plan_time > 70.0 and l.plan_time < 110.0, "%.1f s" % l.plan_time)
	_check("full-throttle accel matches the video calibration (1.4-2.4 m/s2 at 10 m/s; the video best-acceleration envelope is 1.7-2.7 there)", l.accel_at(10.0) > 1.4 and l.accel_at(10.0) < 2.4, "%.2f" % l.accel_at(10.0))
	# Fallback solver against the exact file line
	var t0 := Time.get_ticks_msec()
	var f := RacingLine.new()
	f.setup(track, "res://data/no_such_dir/x/kart_silverstone_gp.json")
	var ms := Time.get_ticks_msec() - t0
	f.build_plan(kart)
	var fworst := -99.0
	for p in f.pts:
		var fq := track.query(p)
		fworst = maxf(fworst, absf(float(fq["lateral"])) - (track.half_from_query(fq) - RacingLine.DEFAULT_MARGIN))
	print("   fallback solver: %.0f m, plan %.1f s, %d ms" % [f.length, f.plan_time, ms])
	_check("fallback line stays inside the track", fworst <= 0.1, "worst %.2f m past the limit" % fworst)
	_check("fallback plan within 3% of the exact line's plan", absf(f.plan_time - l.plan_time) / l.plan_time < 0.03, "%.1f vs %.1f s" % [f.plan_time, l.plan_time])


## Runs the AI for `laps` laps with one preset. Returns the lap times. main = the balanced run with the strict checks.
func _ai_laps(preset: String, laps: int, main: bool, quiet := false) -> Array:
	if not quiet:
		print("-- AI laps, %s" % preset)
	var s := DriveSession.new()
	s.load_track(0)
	s.kart.apply_preset(preset)
	s.raw_override = {"key_steer": 0.0}   # no keyboard or pad polling: the AI drives
	s.set_ai(true)
	var plan: float = s.ai_line.plan_time
	var times := []
	var t := 0.0
	var off_t := 0.0        # any wheel on run-off, gravel or grass
	var kerb_t := 0.0       # any wheel on a kerb
	var e_max := 0.0
	var slip_max := 0.0
	var spins := 0
	var spun := false
	var walls0 := 0
	var vmin := 99.0
	var vmax := 0.0
	var kerb_hits0 := s.kerb_hit_serial
	var lap_rows := []      # telemetry of lap 2 (the first flying lap)
	var bins := {}
	var ref := _video()
	while t < 140.0 * laps and times.size() < laps:
		var before := s.laps
		s.step_input(DT)
		t += DT
		var w := 0
		var on_kerb := false
		for sf in s.wheel_surface:
			if int(sf) == TrackData.SURF_KERB_FLAT or int(sf) == TrackData.SURF_KERB_RAISED:
				on_kerb = true
			elif int(sf) != TrackData.SURF_TARMAC:
				w += 1
		if t > 2.0:
			e_max = maxf(e_max, absf(s.ai.e))
		if w > 0:
			off_t += DT
		if on_kerb:
			kerb_t += DT
		var sl := absf(rad_to_deg(s.kart.slip_rear))
		slip_max = maxf(slip_max, sl)
		if sl > 25.0 and not spun:
			spins += 1
			spun = true
		elif sl < 10.0:
			spun = false
		var spd := s.kart.velocity.length()
		if times.size() >= 1:
			vmin = minf(vmin, spd)
			vmax = maxf(vmax, spd)
		if times.size() == 1:
			lap_rows.append([s.lap_time, s.track_s, s.track_lateral, s.kart.position.x, s.kart.position.y, s.kart.heading,
				spd, s.ai.steer, s.ai.throttle, s.ai.brake])
			var b := int(s.track_s / 100.0)
			if not bins.has(b):
				bins[b] = [0.0, 0.0, 0]
			bins[b][0] += spd
			bins[b][1] += _ref_at(ref, s.track_s)
			bins[b][2] += 1
		if s.laps > before:
			times.append(s.last_lap)
	var walls := s.wall_hits - walls0
	var kerb_hits := s.kerb_hit_serial - kerb_hits0
	if quiet:
		return times
	var ts := PackedStringArray()
	for x in times:
		ts.append("%.2f" % x)
	print("   laps %s s (lap 1 from a standing start), plan %.1f s; tracking error max %.2f m; speed %.0f-%.0f km/h" % [
		", ".join(ts), plan, e_max, vmin * 3.6, vmax * 3.6])
	print("   wheels on kerbs %.1f s, off the tarmac %.1f s, kerb strikes %d, wall hits %d, max rear slip %.1f deg, spins %d" % [
		kerb_t, off_t, kerb_hits, walls, slip_max, spins])
	var tag := preset + ": "
	_check(tag + "completes %d laps" % laps, times.size() == laps, "%d" % times.size())
	_check(tag + "no wall hits", walls == 0, "%d" % walls)
	_check(tag + "never on run-off, gravel or grass", off_t == 0.0, "%.2f s" % off_t)
	_check(tag + "no spins (rear slip under 25 deg)", spins == 0, "max %.1f deg" % slip_max)
	if main and times.size() >= 3:
		_check(tag + "stays on the line (tracking error under 1.0 m)", e_max < 1.0, "%.2f m" % e_max)
		_check(tag + "wheels on kerbs under 1 s a lap", kerb_t / laps < 1.0, "%.2f s/lap" % (kerb_t / laps))
		var fly := float(times[1])
		_check(tag + "flying lap within 3% of the plan", absf(fly - plan) / plan < 0.03, "%.2f vs %.2f s" % [fly, plan])
		_check(tag + "consistent: laps 2 and 3 within 0.3 s", absf(float(times[2]) - float(times[1])) < 0.3, "%.2f / %.2f" % [times[1], times[2]])
		print("   vs the Club100 video lap %.1f s: %+.1f s (%+.0f%%). Gap is track geometry (D2) and grip (C14), not the AI." % [
			VIDEO_LAP, fly - VIDEO_LAP, (fly - VIDEO_LAP) / VIDEO_LAP * 100.0])
		var row := "   avg km/h per 100 m, AI/video:"
		for b in range(0, 14):
			if bins.has(b):
				row += " %d:%.0f/%.0f" % [b * 100, bins[b][0] / bins[b][2] * 3.6, bins[b][1] / bins[b][2] * 3.6]
		print(row)
		_write_lap(preset, lap_rows, fly)
	return times


func _video() -> PackedFloat32Array:
	var f := FileAccess.open("res://data/reference/club100_speed.json", FileAccess.READ)
	if f == null:
		return PackedFloat32Array()
	var d = JSON.parse_string(f.get_as_text())
	return PackedFloat32Array(d["speed_ms"])


func _ref_at(ref: PackedFloat32Array, at_s: float) -> float:
	if ref.is_empty():
		return 0.0
	var x := at_s / 4.0
	var i := int(x)
	return lerpf(ref[i % ref.size()], ref[(i + 1) % ref.size()], x - float(i))


## Lap trace for later ghost work (E3) and C3: one row per tick (120 Hz). Provisional format until C3 fixes it.
func _write_lap(preset: String, rows: Array, lap: float) -> void:
	DirAccess.make_dir_recursive_absolute("user://laps")   # not res://data/laps: running the test must not change tracked files
	var path := "user://laps/ai_%s_kart_silverstone_gp.csv" % preset
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		print("   (could not write %s)" % path)
		return
	f.store_line("# AI lap (K1), %s preset, %.3f s. Track projection: same metres as data/tracks/kart_silverstone_gp.json (2D, y down)." % [preset, lap])
	f.store_line("# columns: t_s, track_s_m, lateral_m (+ right of centreline), x_m, y_m, heading_rad, speed_ms, steer (-1..1), throttle, brake")
	f.store_line("t,s,lateral,x,y,heading,speed,steer,throttle,brake")
	for r in rows:
		f.store_line("%.4f,%.2f,%.3f,%.3f,%.3f,%.4f,%.3f,%.3f,%.3f,%.3f" % r)
	f.close()
	print("   lap trace written: %s (%d rows)" % [path, rows.size()])

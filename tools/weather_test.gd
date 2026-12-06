extends SceneTree
## Weather test: grip numbers, track water over time, braking distance, AI lap times on slicks and wets (dry / damp / wet /
## drying), tyre temperature, the AI's tyre choice, and the 3D scene with weather on. Run via run_weather.bat -> weather_results.txt.

const Weather := preload("res://scripts/weather.gd")
const DT := 1.0 / 120.0
var fails := 0
var checks := 0


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _session(mode: int, tyres: int, count := 0) -> DriveSession:
	var s := DriveSession.new()
	s.raw_override = {"key_steer": 0.0, "key_throttle": 0.0, "key_brake": 0.0}
	s.weather_mode = mode
	s.tyre_choice = tyres
	s.load_track(0)
	if count > 0:
		s.set_field(count, 3, 1)
		s.release_grid()
	return s


## Best AI lap (s) over `laps` laps for a one-kart field, with the weather and tyres given.
func _ai_lap(mode: int, compound_override := -1, laps := 2) -> float:
	var s := _session(mode, 0, 1)
	var f = s.field
	if compound_override >= 0:
		f.plan_compound = compound_override
		for a in f.karts:
			a.set_compound(compound_override)
		f._plan()
	var guard := 0
	while f.karts[0].laps_done < laps and guard < 120 * 200:
		s.step_input(DT)
		guard += 1
	return f.karts[0].best_lap


func _brake_distance(g: float) -> float:
	var k := KartPhysics.new()
	k.reset(Vector2.ZERO, 0.0)
	k.velocity = Vector2(22.0, 0.0)
	k.weather_grip = g
	k.brake = 1.0
	k.throttle = 0.0
	var d := 0.0
	for i in 2000:
		k.step(DT, 1.0)
		d += k.velocity.x * DT
		if k.velocity.x < 1.0:
			break
	return d


func _initialize() -> void:
	print("-- grip table (relative to a dry slick = 1.0)")
	_check("slick on dry track = 1.0", is_equal_approx(Weather.grip(0, 0.0), 1.0))
	_check("slick in a full wet loses about 50%", absf(Weather.grip(0, 1.0) - 0.50) < 0.02, str(Weather.grip(0, 1.0)))
	_check("wet tyre in a full wet about 70%", absf(Weather.grip(1, 1.0) - 0.70) < 0.02, str(Weather.grip(1, 1.0)))
	_check("wet tyre beats slick when wet, loses when dry", Weather.grip(1, 1.0) > Weather.grip(0, 1.0) and Weather.grip(1, 0.0) < Weather.grip(0, 0.0))
	_check("crossover is in the damp: slick still ahead at 0.2, wet ahead at 0.5", Weather.grip(0, 0.2) > Weather.grip(1, 0.2) and Weather.grip(1, 0.5) > Weather.grip(0, 0.5))
	_check("aquaplaning in a deep puddle: slick under 20%", Weather.grip(0, 1.3) < 0.2, str(Weather.grip(0, 1.3)))

	print("-- track water over time")
	var w = Weather.new()
	w.setup(2, 0, 1373.0, 6.0)
	_check("wet: stays at 1.0 and never dries", w.wetness == 1.0)
	for i in 6000:
		w.advance(0.5)
	_check("wet after 50 min: still wet, line partly clear", w.wetness == 1.0 and w.line_dry > 0.3 and w.line_dry <= 0.35 + 1e-6, str(w.line_dry))
	_check("wet: the line is wetter than... less wet than the edge", w.local_w(0.0, 6.0) < w.local_w(5.5, 6.0))
	var d = Weather.new()
	d.setup(3, 0, 1373.0, 6.0)
	_check("drying starts wet", d.wetness > 0.8 and d.best_compound() == 1)
	for i in 480:
		d.advance(1.0)
	_check("drying: after 8 min the line is clear and the edges still damp", d.local_w(0.0, 6.0) < 0.01 and d.local_w(5.5, 6.0) > 0.0 and d.wetness < 0.15, "w %.3f" % d.wetness)
	for i in 200:
		d.advance(1.0)
	_check("drying: fully dry after about 9 min, puddles gone", d.wetness == 0.0 and d.puddle_amount() == 0.0 and d.best_compound() == 0)
	var pw = Weather.new()
	pw.setup(2, 0, 1373.0, 6.0)
	var pmax := 0.0
	for i in 1373:
		pmax = maxf(pmax, pw.puddle_at(float(i), pw.puddles[0].y, 6.0))
	_check("puddles exist in the wet", pmax > 0.9, str(pmax))
	var dm = Weather.new()
	dm.setup(1, 0, 1373.0, 6.0)
	_check("damp: no puddles", dm.puddle_amount() < 0.01 and dm.best_compound() == 0)

	print("-- braking from 79 km/h")
	var bd := _brake_distance(1.0)
	var bw := _brake_distance(Weather.grip(1, 1.0))
	var bs := _brake_distance(Weather.grip(0, 1.0))
	print("   dry %.1f m, wet tyres in the wet %.1f m, slicks in the wet %.1f m" % [bd, bw, bs])
	_check("braking is longer in the wet and longest on slicks", bw > bd * 1.15 and bs > bw * 1.2)

	print("-- session wiring")
	var sw := _session(2, 0)
	_check("auto tyres pick wets in the wet", sw.player_compound == 1 and sw.kart.front_tyre.compound == 1)
	var sd := _session(0, 0)
	_check("auto tyres pick slicks when dry", sd.player_compound == 0)
	var sf := _session(0, 2)
	_check("forced wet tyres on a dry track", sf.player_compound == 1)
	var sdry := _session(0, 0)
	var swet := _session(2, 0)
	for sx in [sdry, swet]:
		sx.step(DT, 0.0, 0.0, 0.0)
	_check("wet: grip scales on the kart are lower", swet.kart.mu_rear_scale < sdry.kart.mu_rear_scale * 0.8, "%.2f vs %.2f" % [swet.kart.mu_rear_scale, sdry.kart.mu_rear_scale])
	var sslick := _session(2, 1)
	sslick.step(DT, 0.0, 0.0, 0.0)
	_check("slicks in the wet grip less than wets", sslick.kart.mu_rear_scale < swet.kart.mu_rear_scale)
	var sg := _session(2, 0, 3)
	var all_wet := true
	for a in sg.field.karts:
		all_wet = all_wet and a.compound == 1
	_check("the AI starts a wet race on wets", all_wet)
	var sg2 := _session(0, 0, 3)
	var all_dry := true
	for a in sg2.field.karts:
		all_dry = all_dry and a.compound == 0
	_check("the AI starts a dry race on slicks", all_dry)

	print("-- tyre temperature (60 s of hard driving)")
	var ts := TyreModel.new()
	var tw := TyreModel.new()
	tw.set_compound(1)
	for pair in [[ts, 0.0], [tw, 0.0]]:
		pair[0].water = pair[1]
		for i in 7200:
			pair[0].update_state(DT, Vector2(0.0, 1600.0), 0.12, 20.0)
	print("   slick dry: %.0f C wear %.3f | wet tyre on a dry track: %.0f C wear %.3f" % [ts.temp, ts.wear, tw.temp, tw.wear])
	_check("a wet tyre on a dry track overheats and wears faster", tw.temp > ts.temp + 10.0 and tw.wear > ts.wear * 2.0)
	_check("and its grip drops", tw.grip_factor() < ts.grip_factor() - 0.05, "%.2f vs %.2f" % [tw.grip_factor(), ts.grip_factor()])
	var tc := TyreModel.new()
	tc.water = 1.0
	tc.ambient = 9.0
	for i in 7200:
		tc.update_state(DT, Vector2(0.0, 600.0), 0.05, 12.0)
	print("   slick in the wet, gentle: %.0f C" % tc.temp)
	var tdry := TyreModel.new()
	for i in 7200:
		tdry.update_state(DT, Vector2(0.0, 600.0), 0.05, 12.0)
	_check("slicks run much cooler in the wet", tc.temp < tdry.temp - 8.0, "%.0f vs %.0f" % [tc.temp, tdry.temp])

	print("-- AI lap times (Silverstone GP, Pro, one kart)")
	var l_dry := _ai_lap(0)
	var l_damp := _ai_lap(1)
	var l_wet := _ai_lap(2)
	var l_wet_slick := _ai_lap(2, 0)
	print("   dry %.1f s | damp %.1f s | wet on wets %.1f s | wet on slicks %.1f s" % [l_dry, l_damp, l_wet, l_wet_slick])
	_check("dry lap sane (70-85 s)", l_dry > 70.0 and l_dry < 85.0)
	_check("damp is 3-8% slower than dry", l_damp > l_dry * 1.02 and l_damp < l_dry * 1.08)
	var pct := (l_wet / l_dry - 1.0) * 100.0
	print("   wet on wets is %.1f%% slower than dry" % pct)
	_check("wet on wets is 8-16% slower", pct > 8.0 and pct < 16.0)
	_check("slicks in the wet are much slower than wets", l_wet_slick > l_wet * 1.08)

	print("-- drying race: the AI switches to slicks")
	var sdr := _session(3, 0, 2)
	var swapped := false
	for i in 120 * 560:
		sdr.step_input(DT)
		if sdr.field.plan_compound == 0:
			swapped = true
			break
	_check("the AI changes to slicks once the track is dry enough", swapped and sdr.weather.wetness < 0.25, "after %.0f s, wetness %.2f" % [sdr.race_clock, sdr.weather.wetness])

	print("-- indoor venues stay dry")
	var si := DriveSession.new()
	si.raw_override = {"key_steer": 0.0, "key_throttle": 0.0, "key_brake": 0.0}
	si.weather_mode = 2
	var indoor_idx := -1
	for i in DriveSession.TRACK_PATHS.size():
		if "sheffield" in str(DriveSession.TRACK_PATHS[i]).to_lower() or "indoor" in str(DriveSession.TRACK_PATHS[i]).to_lower():
			indoor_idx = i
	if indoor_idx >= 0:
		si.load_track(indoor_idx)
		_check("an indoor track ignores the weather", si.weather.mode == 0 and si.track.environment == "indoor")
	else:
		print("   (no indoor track found, skipped)")

	print("-- 3D scene with weather")
	var node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)
	await process_frame
	await process_frame
	var base_sun: float = node.sun_ref.light_energy
	node.menu_set_weather(2, 0, 0)
	for i in 30:
		await process_frame
	_check("scene runs in the wet", node.session.weather.mode == 2 and node.weather_fx != null)
	_check("rain on, sky rain, sun dim", node.weather_fx._rain.emitting and node.sun_ref.light_energy < base_sun and not node.sun_ref.shadow_enabled, str(node.sun_ref.light_energy))
	node.menu_set_weather(2, 1, 0)
	for i in 5:
		await process_frame
	_check("sunny sky over a wet track works", node.sun_ref.light_energy > base_sun * 1.5 and node.sky_ref.sky_material == node.weather_fx._sunny_mat)
	node.menu_set_weather(0, 0, 0)
	for i in 5:
		await process_frame
	_check("back to dry: rain off, the normal sun back", not node.weather_fx._rain.emitting and absf(node.sun_ref.light_energy - base_sun) < 0.01 and node.sun_ref.shadow_enabled, str(node.sun_ref.light_energy))
	print("== %d checks, %d failed ==" % [checks, fails])
	quit(1 if fails > 0 else 0)

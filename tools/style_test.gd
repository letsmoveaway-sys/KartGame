extends SceneTree
## Look/feel style test (photoreal vs arcade, F6) and B4 furniture smoke test. Headless. Run via run_style.bat -> style_results.txt
## Part A (physics only): the three presets keep their numbers, arcade handling is a pure modifier on top of them (no compounding,
##   restored exactly when switching back), and in a skid-pad and a left-right weave the arcade kart grips more and is not less stable.
## Part B (scene): builds the 3D scene, checks the furniture exists, switches style both ways and checks the environment, shader flags,
##   recoloured tyre walls and handling all change and come back to exactly the photoreal values.
## It cannot judge how anything LOOKS. Press F6 in the game and look.

const Style := preload("res://scripts/style.gd")
var fails := 0
var checks := 0
var node: Node
var frames := 0
var orig := {}


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", name, ("   (" + detail + ")") if detail != "" else ""])


func _snap(k: KartPhysics) -> Dictionary:
	return {"cg": k.cg_height, "fB": k.front_tyre.B, "fmu": k.front_tyre.mu, "rmu": k.rear_tyre.mu, "rB": k.rear_tyre.B,
		"k": k.steer_rate_speed_k, "margin": k.steer_margin, "brake": k.brake_force_max, "steer_max": k.steer_max, "power": k.power_scale, "cda": k.cda}


func _same(a: Dictionary, b: Dictionary) -> bool:
	for key in a:
		if not is_equal_approx(a[key], b[key]):
			return false
	return true


func _initialize() -> void:
	print("== style test ==")
	_part_a()
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _part_a() -> void:
	print("-- A. presets and arcade handling (physics only)")
	var docs := {"forgiving": [0.09, 9.0, 1.5 * KartPhysics.GRIP_SCALE, 6.0], "balanced": [0.13, 10.5, 1.57 * KartPhysics.GRIP_SCALE, 8.0], "lively": [0.12, 11.0, 1.6 * KartPhysics.GRIP_SCALE, 12.0]}
	for p in docs:
		var k := KartPhysics.new()
		k.apply_preset(p)
		var d: Array = docs[p]
		_check("preset %s keeps its numbers (cg, front B, front mu, steer-rate k)" % p,
			is_equal_approx(k.cg_height, d[0]) and is_equal_approx(k.front_tyre.B, d[1]) and is_equal_approx(k.front_tyre.mu, d[2]) and is_equal_approx(k.steer_rate_speed_k, d[3]))
	for p in docs:
		var k := KartPhysics.new()
		k.apply_preset(p)
		var base := _snap(k)
		Style.apply_handling(k, true)
		var a1 := _snap(k)
		Style.apply_handling(k, true)
		var a2 := _snap(k)
		_check("%s: arcade applied twice does not compound" % p, _same(a1, a2))
		_check("%s: arcade raises grip and braking, leaves power, drag, steering and cg alone" % p,
			a1["fmu"] > base["fmu"] and a1["rmu"] > base["rmu"] and a1["brake"] > base["brake"]
			and is_equal_approx(a1["power"], base["power"]) and is_equal_approx(a1["cda"], base["cda"]) and is_equal_approx(a1["steer_max"], base["steer_max"])
			and is_equal_approx(a1["cg"], base["cg"]) and is_equal_approx(a1["k"], base["k"]),
			"front mu %.3f -> %.3f, rear mu %.3f -> %.3f" % [base["fmu"], a1["fmu"], base["rmu"], a1["rmu"]])
		# Changing preset while arcade is on (what the F1 key does): re-apply on top of the new preset.
		var other := "lively" if p != "lively" else "balanced"
		k.preset_name = other
		Style.apply_handling(k, true)
		var k2 := KartPhysics.new()
		k2.apply_preset(other)
		var b2 := _snap(k2)
		_check("%s -> %s while arcade: front mu is the new preset's x%.2f" % [p, other, Style.ARCADE_FRONT_GRIP],
			is_equal_approx(k.front_tyre.mu, b2["fmu"] * Style.ARCADE_FRONT_GRIP))
		k.preset_name = p
		Style.apply_handling(k, false)
		_check("%s: photoreal restored exactly after arcade and a preset change" % p, _same(_snap(k), base))

	print("-- A. skid pad and weave, balanced preset (photoreal vs arcade)")
	var res := {}
	for mode in ["photoreal", "arcade"]:
		var k := KartPhysics.new()
		k.apply_preset("balanced")
		Style.apply_handling(k, mode == "arcade")
		# Skid pad: 14 m/s, half throttle, held steering, 6 s; lateral acceleration over the last second.
		k.reset(Vector2.ZERO, 0.0)
		k.velocity = Vector2(14.0, 0.0)
		var alat := 0.0
		var n := 0
		for i in 720:
			k.steer_input = 0.7
			k.throttle = 0.5
			k.brake = 0.0
			k.step(1.0 / 120.0, 1.0)
			if i >= 600:
				alat += k.speed * absf(k.yaw_rate)
				n += 1
		alat /= float(n)
		# Weave: 20 m/s, 0.6 throttle, full left-right every 0.45 s for 8 s.
		var w := KartPhysics.new()
		w.apply_preset("balanced")
		Style.apply_handling(w, mode == "arcade")
		w.reset(Vector2.ZERO, 0.0)
		w.velocity = Vector2(20.0, 0.0)
		var worst := 0.0
		var min_speed := 99.0
		for i in 960:
			var t := float(i) / 120.0
			w.steer_input = 1.0 if int(t / 0.45) % 2 == 0 else -1.0
			w.throttle = 0.6
			w.brake = 0.0
			w.step(1.0 / 120.0, 1.0)
			worst = maxf(worst, absf(rad_to_deg(w.slip_rear)))
			min_speed = minf(min_speed, w.speed)
		res[mode] = {"alat": alat, "slip": worst, "vmin": min_speed}
		print("   %s: skid pad lateral accel %.2f m/s2, weave worst rear slip %.1f deg, lowest speed %.1f m/s" % [mode, alat, worst, min_speed])
	_check("arcade holds more lateral grip than photoreal on the skid pad", res["arcade"]["alat"] > res["photoreal"]["alat"] * 1.02)
	_check("arcade weave is not less stable (rear slip no worse than photoreal + 2 deg)", res["arcade"]["slip"] <= res["photoreal"]["slip"] + 2.0)
	_check("arcade weave never spins (rear slip under 30 deg and speed stays up)", res["arcade"]["slip"] < 30.0 and res["arcade"]["vmin"] > 8.0)


func _quality_ok(n: Node) -> bool:
	n.quality = 1
	n._apply_quality()
	var low_ok: bool = not n.env_ref.ssao_enabled and n.sun_ref.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	n.quality = 0
	n._apply_quality()
	return low_ok and n.env_ref.ssao_enabled and n.sun_ref.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS


func _arcade_hidden(n: Node) -> bool:
	for fm in n.fb_meshes:
		if int(fm[1]) == 1 and (fm[0] as MeshInstance3D).visible:
			return false
	for a in n.arcade_only:
		if a.visible:
			return false
	return true


func _env_snapshot(n: Node) -> Dictionary:
	var e: Environment = n.env_ref
	return {"amb": e.ambient_light_energy, "exp": e.tonemap_exposure, "fogd": e.fog_density, "fogp": e.fog_aerial_perspective,
		"glow": e.glow_intensity, "bloom": e.glow_bloom, "sat": e.adjustment_saturation, "con": e.adjustment_contrast,
		"sun_e": n.sun_ref.light_energy, "blur": n.sun_ref.shadow_blur}


func _process(_d: float) -> bool:
	frames += 1
	if frames == 6:
		print("-- B. scene")
		var n := node
		_check("scene starts in photoreal", n.style == 0)
		_check("furniture built (style materials registered)", n.style_mats.size() >= 2 and n.fb_meshes.size() > 3, "%d materials, %d merged box meshes" % [n.style_mats.size(), n.fb_meshes.size()])
		_check("tyre walls recolourable", n.tyre_mm != null and n.tyre_cols_arcade.size() == n.tyre_cols_photo.size() and n.tyre_cols_photo.size() > 100,
			"%d instances in the largest of %d chunks" % [n.tyre_cols_photo.size(), n.tyre_chunks.size()])
		var signs := 0
		var mmis := 0
		for c in n.track_root.find_children("*", "Label3D", true, false):
			signs += 1
		for c in n.track_root.find_children("*", "MultiMeshInstance3D", true, false):
			mmis += 1
		_check("pit entry/exit signs exist", signs == 2, "%d" % signs)
		print("   track_root has %d children, %d multimeshes (tyres, trees, fence posts, crowd)" % [n.track_root.get_child_count(), mmis])
		_check("spectators built on the bank", n.crowd_mm != null, "%d people" % (n.crowd_mm.instance_count if n.crowd_mm else 0))
		_check("photoreal environment is AgX with SSAO on", n.env_ref.tonemap_mode == Environment.TONE_MAPPER_AGX and n.env_ref.ssao_enabled)
		_check("surface shader starts with arcade off", is_equal_approx(float(n.surface_mat.get_shader_parameter("arcade")), 0.0))
		orig = {"env": _env_snapshot(n), "kart": _snap(n.kart), "tyre0": n.tyre_applied_first, "mat0": (n.style_mats[0][0] as StandardMaterial3D).albedo_color, "sky": n.sky_ref.sky_material}
		n._set_style(1)
		_check("arcade: environment is linear tonemap, SSAO off, saturation up", n.env_ref.tonemap_mode == Environment.TONE_MAPPER_LINEAR and not n.env_ref.ssao_enabled and n.env_ref.adjustment_saturation > 1.2)
		_check("arcade: sky material swapped", n.sky_ref.sky_material != orig["sky"])
		_check("arcade: surface and grass shaders switched", is_equal_approx(float(n.surface_mat.get_shader_parameter("arcade")), 1.0) and is_equal_approx(float(n.grass_mat.get_shader_parameter("arcade")), 1.0))
		_check("arcade: tyre wall colours change", not n.tyre_applied_first.is_equal_approx(orig["tyre0"]) and n.tyre_applied_first.is_equal_approx(n.tyre_cols_arcade[0]))
		_check("arcade: furniture material colours change", not (n.style_mats[0][0] as StandardMaterial3D).albedo_color.is_equal_approx(orig["mat0"]))
		_check("arcade: handling modifiers applied", n.kart.front_tyre.mu > orig["kart"]["fmu"])
		# Track rebuild while in arcade (F3 and back) keeps the style on the new furniture.
		n.session.next_track()
		n._build_track()
		_check("arcade survives a track change", n.style == 1 and n.style_mats.size() > 0 and (n.style_mats[0][0] as StandardMaterial3D).albedo_color.is_equal_approx(n.style_mats[0][2]))
		n.session.next_track()
		n._build_track()
		n._set_style(0)
		var e2 := _env_snapshot(n)
		var same_env := true
		for key in e2:
			if not is_equal_approx(e2[key], orig["env"][key]):
				same_env = false
		_check("back to photoreal: environment and sun numbers identical to the start", same_env and n.env_ref.tonemap_mode == Environment.TONE_MAPPER_AGX and n.env_ref.ssao_enabled)
		_check("back to photoreal: original sky restored", n.sky_ref.sky_material == orig["sky"])
		_check("back to photoreal: shaders off, tyre walls original colours", is_equal_approx(float(n.surface_mat.get_shader_parameter("arcade")), 0.0) and n.tyre_applied_first.is_equal_approx(orig["tyre0"]) and n.tyre_applied_first.is_equal_approx(n.tyre_cols_photo[0]))
		_check("back to photoreal: handling numbers identical to the start", _same(_snap(n.kart), orig["kart"]))
		_check("back to photoreal: furniture colours restored", (n.style_mats[0][0] as StandardMaterial3D).albedo_color.is_equal_approx(n.style_mats[0][1]))
		_check("F7 quality toggle works and back", _quality_ok(n))
		_check("arcade-only dressing hidden again in photoreal", _arcade_hidden(n))
		print("== done: %d checks, %d failed ==" % [checks, fails])
		quit(1 if fails > 0 else 0)
	return false

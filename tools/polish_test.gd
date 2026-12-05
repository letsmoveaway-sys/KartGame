extends SceneTree
## First-run polish and sense-of-speed checks (items 2-5 of the review): settings defaults, scrolling menu, player HUD,
## quality settings and camera buzz. Run via run_polish.bat (headless).
const GameSettings := preload("res://scripts/game_settings.gd")
var node: Node
var frames := 0
var fails := 0
var checks := 0


func _check(ok: bool, what: String, extra := "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print(("PASS  " if ok else "FAIL  ") + what + (("   (" + extra + ")") if extra != "" else ""))


func _initialize() -> void:
	GameSettings.no_save = true
	node = load("res://scenes/main3d.tscn").instantiate()
	root.add_child(node)


func _process(_d: float) -> bool:
	frames += 1
	if frames < 20:
		return false
	print("== polish test ==")
	_check(GameSettings.values["telemetry"] == false, "developer text is off by default")
	_check(node.driver_hud != null and node.driver_hud.is_inside_tree(), "player HUD exists")
	_check(DriverHudFmt.call(83.456) == "1:23.456" and DriverHudFmt.call(-1.0) == "--:--.---", "lap time format")
	var m = node.menu
	m.open("pause")
	m._goto("setup")
	_check(m.scroll != null and m.scroll.get_child(0) == m.content, "menu list sits in a scroll container")
	_check(not node.driver_hud.visible, "player HUD hides while a menu is open")
	m.close()
	_check(node.driver_hud.visible, "player HUD returns when the menu closes")
	# quality settings: full keeps SSAO, neither uses SSIL, light drops tree shadows
	node.quality = 0
	node._apply_quality()
	_check(node.env_ref.ssao_enabled and not node.env_ref.ssil_enabled, "full quality: SSAO on, SSIL off")
	_check(not node.get_viewport().use_taa, "TAA is off (it cost 8-10 ms a frame)")
	var casting := 0
	for tc in node.tree_chunks:
		if (tc[0] as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			casting += 1
	_check(casting == node.tree_chunks.size() and casting > 0, "full quality: trees cast shadows", str(casting))
	node.quality = 2
	node._apply_quality()
	casting = 0
	for tc in node.tree_chunks:
		if (tc[0] as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			casting += 1
	_check(casting == 0, "light quality: trees do not cast shadows")
	_check(not node.env_ref.ssao_enabled, "light quality: SSAO off")
	node.quality = 1
	node._apply_quality()
	var bal_casting := 0
	for tc in node.tree_chunks:
		if (tc[0] as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			bal_casting += 1
	_check(not node.env_ref.ssao_enabled and node.env_ref.glow_enabled and bal_casting > 0, "balanced quality: no SSAO, still glow and tree shadows")
	node.quality = 0
	node._apply_quality()
	_check(node.env_ref.ssao_enabled, "back to full: SSAO on")
	node.quality = 0
	node._apply_quality()
	# camera buzz: a fast kart on the throttle shakes the picture a little, a parked one hardly at all
	node.cam_mode = 2
	node.session.kart.velocity = Vector2.from_angle(node.session.kart.heading) * 24.0
	node.session.kart.speed = 24.0
	node.session.in_throttle = 1.0
	var peak := 0.0
	for i in 60:
		node._update_camera(0.016)
		peak = maxf(peak, absf(node.cam.h_offset) + absf(node.cam.v_offset))
		OS.delay_msec(5)
	_check(peak > 0.0015 and peak < 0.02, "fast onboard camera buzzes by a small amount", "%.4f" % peak)
	node.session.kart.velocity = Vector2.ZERO
	node.session.kart.speed = 0.0
	node.session.in_throttle = 0.0
	var idle := 0.0
	for i in 60:
		node._update_camera(0.016)
		idle = maxf(idle, absf(node.cam.h_offset) + absf(node.cam.v_offset))
		OS.delay_msec(5)
	_check(idle < peak * 0.4, "a parked kart buzzes much less", "%.4f" % idle)
	var sm := node.speed_vignette.material as ShaderMaterial
	node.session.kart.velocity = Vector2.from_angle(node.session.kart.heading) * 26.0
	node.session.kart.speed = 26.0
	node._update_camera(0.016)
	_check(float(sm.get_shader_parameter("amount")) > 0.1, "speed vignette grows with speed")
	print("== %d checks, %d failed ==" % [checks, fails])
	print("ALL PASS" if fails == 0 else "SOME FAILED")
	quit()
	return false


static var DriverHudFmt := func(t: float) -> String: return preload("res://scripts/driver_hud.gd").fmt_time(t)

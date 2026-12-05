extends Node2D
## Glue only: reads input, steps the DriveSession at the fixed physics tick, draws the
## track/kart top-down and the HUD. Game logic lives in DriveSession.
## Controls: W/Up throttle, S/Down brake, A/D or Left/Right steer, R reset, F1 handling preset,
## F2 track/open arena, F3 next track, F4 switch to the 3D view.

const PX_PER_M := 14.0

var session := DriveSession.new()
var kart: KartPhysics:
	get: return session.kart
var track: TrackData:
	get: return session.track
var cam := Camera2D.new()
var hud := Label.new()

var left_edge := PackedVector2Array()
var right_edge := PackedVector2Array()


func _ready() -> void:
	DriveSession.setup_input()
	if not session.load_track(0):
		return
	_build_edges()
	cam.zoom = Vector2(PX_PER_M, PX_PER_M)
	cam.position_smoothing_enabled = false
	add_child(cam)
	cam.make_current()
	var layer := CanvasLayer.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 18)
	layer.add_child(hud)
	add_child(layer)


func _build_edges() -> void:
	left_edge.clear()
	right_edge.clear()
	var n := track.points.size()
	for i in n:
		var tangent := (track.points[(i + 1) % n] - track.points[(i - 1 + n) % n]).normalized()
		var normal := tangent.rotated(PI * 0.5)
		var hw := track.half_widths[i] if i < track.half_widths.size() else track.width * 0.5
		left_edge.append(track.points[i] - normal * hw)
		right_edge.append(track.points[i] + normal * hw)


func _physics_process(delta: float) -> void:
	if track.points.is_empty():
		return
	if Input.is_action_just_pressed("switch_view"):
		get_tree().change_scene_to_file("res://scenes/main3d.tscn")
		return
	if Input.is_action_just_pressed("reset"):
		session.reset()
	if Input.is_action_just_pressed("preset"):
		session.cycle_preset()
	if Input.is_action_just_pressed("next_track"):
		session.next_track()
		_build_edges()
	if Input.is_action_just_pressed("arena"):
		session.toggle_arena()
	session.step_input(delta)   # keyboard + gamepad/wheel (C1)


func _process(delta: float) -> void:
	# Camera looks ahead along the velocity and zooms out with speed so you can see what is coming.
	var f := clampf(kart.speed / 28.0, 0.0, 1.0)
	var z := PX_PER_M * lerpf(1.0, 0.6, f)
	cam.zoom = cam.zoom.lerp(Vector2(z, z), 1.0 - exp(-4.0 * delta))
	cam.position = cam.position.lerp(kart.position + kart.velocity * 0.35, 1.0 - exp(-8.0 * delta))
	queue_redraw()
	hud.text = session.hud_text("F1 handling  F2 arena  F3 track  F4 3D view  R reset")


func _draw_ground() -> void:
	var half := get_viewport_rect().size / cam.zoom * 0.5 + Vector2(20, 20)
	var c := cam.position
	var r := Rect2(c - half, half * 2.0)
	draw_rect(r, Color(0.25, 0.25, 0.28) if session.arena else Color(0.16, 0.30, 0.16))
	# 10 m grid (50 m lines brighter) so speed and distance are visible everywhere.
	var x0 := floorf(r.position.x / 10.0) * 10.0
	var y0 := floorf(r.position.y / 10.0) * 10.0
	var x := x0
	while x < r.end.x:
		draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(1, 1, 1, 0.30 if fposmod(x, 50.0) < 0.1 else 0.10), 0.12)
		x += 10.0
	var y := y0
	while y < r.end.y:
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color(1, 1, 1, 0.30 if fposmod(y, 50.0) < 0.1 else 0.10), 0.12)
		y += 10.0
	if session.arena:
		# 25 m radius skidpad ring for steady-state cornering feel.
		draw_arc(Vector2(0, 80), 25.0, 0.0, TAU, 96, Color(1, 0.8, 0.2, 0.6), 0.2)


func _draw() -> void:
	if track.points.is_empty():
		return
	_draw_ground()
	if not session.arena:
		_draw_track()
	_draw_kart()


func _draw_track() -> void:
	var n := left_edge.size()
	for i in n:
		var j := (i + 1) % n
		draw_colored_polygon(
			PackedVector2Array([left_edge[i], left_edge[j], right_edge[j], right_edge[i]]),
			Color(0.25, 0.25, 0.28))
	draw_line(left_edge[0], right_edge[0], Color.WHITE, 0.4)   # start line
	draw_polyline(left_edge + PackedVector2Array([left_edge[0]]), Color(0.8, 0.8, 0.8), 0.15)
	draw_polyline(right_edge + PackedVector2Array([right_edge[0]]), Color(0.8, 0.8, 0.8), 0.15)


func _draw_kart() -> void:
	# Kart: 1.4 m x 1.0 m box, nose marked.
	draw_set_transform(kart.position, kart.heading, Vector2.ONE)
	draw_rect(Rect2(-0.7, -0.5, 1.4, 1.0), Color(0.9, 0.2, 0.1))
	draw_rect(Rect2(0.4, -0.35, 0.3, 0.7), Color(1, 1, 1))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

# Loaded with preload() (no class_name).
extends Node3D
## Tyre smoke (wheelspin, lock-ups, big slides) and dust (gravel and grass) behind the player's rear wheels. Two world-space
## CPU particle emitters, switched on and off by how hard the tyres are being worked. Purely visual.

var game = null            # main3d
var _smoke: Array = []     # two emitters (left, right rear wheel)
var _dust: Array = []
var _tex: Texture2D


func _ready() -> void:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var r := Vector2(x - 31.5, y - 31.5).length() / 32.0
			var a := clampf(1.0 - r, 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	_tex = ImageTexture.create_from_image(img)
	for i in 2:
		_smoke.append(_make(Color(0.75, 0.75, 0.78, 0.30), 1.5, 0.7, 0.5, 1.2))
		_dust.append(_make(Color(0.62, 0.54, 0.38, 0.22), 1.1, 0.6, 0.4, 1.6))


func _make(col: Color, life: float, size0: float, size1: float, spread: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = 20
	p.lifetime = life
	p.emitting = false
	p.local_coords = false
	p.direction = Vector3(0, 1, 0)
	p.spread = 25.0
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = spread
	p.gravity = Vector3(0, 0.25, 0)
	p.damping_min = 0.6
	p.damping_max = 1.2
	p.scale_amount_min = size0
	p.scale_amount_max = size0 * 1.5
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.35))
	sc.add_point(Vector2(1, 1.0))
	p.scale_amount_curve = sc
	var ramp := Gradient.new()
	ramp.set_color(0, Color(col.r, col.g, col.b, col.a))
	ramp.set_color(1, Color(col.r, col.g, col.b, 0.0))
	p.color_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _tex
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD   # alpha blending left a black halo round the kart; additive reads fine as haze
	m.no_depth_test = false
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


## intensities 0..1 from the kart's state; call every rendered frame with the kart_node transform ready.
func update(kart: KartPhysics, surface_id: int, kart_node: Node3D) -> void:
	if _smoke.is_empty():
		return
	var slide := clampf((absf(kart.slip_rear) - 0.17) / 0.14, 0.0, 1.0) if kart.speed > 2.5 else 0.0
	var spin := clampf((kart.throttle - 0.85) * 6.0, 0.0, 1.0) * clampf((6.5 - kart.speed) / 4.0, 0.0, 1.0) if kart.speed < 7.0 else 0.0
	var lock := clampf((kart.brake - 0.9) * 8.0, 0.0, 1.0) * clampf((kart.speed - 6.0) / 8.0, 0.0, 1.0) * (1.0 if absf(kart.slip_front) > 0.12 else 0.0)
	var smoke_i := maxf(maxf(slide, spin), lock)
	var off := surface_id >= TrackData.SURF_GRAVEL
	var dust_i := clampf((kart.speed - 3.0) / 14.0, 0.0, 1.0) if off else 0.0
	var rear_x := -kart.wheelbase * (1.0 - kart.rear_weight_share)
	for i in 2:
		var z := (0.6 if i == 0 else -0.6)
		var wp := kart_node.to_global(Vector3(rear_x, 0.1, z))
		for e in [_smoke[i], _dust[i]]:
			(e as Node3D).global_position = wp
		(_smoke[i] as CPUParticles3D).emitting = smoke_i > 0.05
		(_smoke[i] as CPUParticles3D).scale_amount_max = 0.8 + smoke_i * 0.9
		(_dust[i] as CPUParticles3D).emitting = dust_i > 0.05
		(_dust[i] as CPUParticles3D).scale_amount_max = 0.7 + dust_i * 0.6

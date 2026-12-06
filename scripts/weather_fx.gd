# Loaded with preload() (no class_name).
extends Node3D
## Everything you see and hear of the weather, driven by session.weather (see weather.gd): the sky (sunny, overcast, rain),
## light and fog, wet tarmac, kerbs and grass, puddles, falling rain, drops on the camera lens or visor, spray behind karts, and
## the rain and spray sound. main3d owns one and calls update(delta) every rendered frame; nothing here touches the physics.

const Weather := preload("res://scripts/weather.gd")
const GameSettingsRef := preload("res://scripts/game_settings.gd")

const SUNNY_SKY := """
shader_type sky;
uniform vec3 sun_dir = vec3(0.5, 0.6, 0.6);
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 4; i++) { v += a * vnoise(p); p = p * 2.03 + vec2(1.7, 9.2); a *= 0.5; } return v; }
void sky() {
	vec3 d = EYEDIR;
	float h = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(vec3(0.62, 0.78, 0.96), vec3(0.13, 0.36, 0.80), pow(h, 0.55));
	if (d.y > 0.0) {
		vec2 uv = d.xz / (d.y + 0.25) * 1.2;
		float c = smoothstep(0.55, 0.85, fbm(uv + vec2(4.0, 2.0)));
		col = mix(col, vec3(1.0), c * 0.85 * smoothstep(0.0, 0.25, d.y));
	} else {
		col = vec3(0.55, 0.62, 0.68);
	}
	float sd = max(dot(d, normalize(sun_dir)), 0.0);
	col += vec3(1.0, 0.92, 0.75) * (pow(sd, 400.0) * 6.0 + pow(sd, 12.0) * 0.18);
	COLOR = col;
}
"""

const RAIN_SKY := """
shader_type sky;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) { float v = 0.0; float a = 0.5; for (int i = 0; i < 4; i++) { v += a * vnoise(p); p = p * 2.03 + vec2(1.7, 9.2); a *= 0.5; } return v; }
void sky() {
	vec3 d = EYEDIR;
	float h = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(vec3(0.62, 0.65, 0.69), vec3(0.36, 0.39, 0.43), pow(h, 0.45));
	if (d.y > 0.0) {
		vec2 uv = d.xz / (d.y + 0.3) * 1.1;
		float c = fbm(uv + vec2(8.0, 3.0));
		col *= 0.72 + 0.55 * c;
	} else {
		col = vec3(0.45, 0.48, 0.51);
	}
	COLOR = col;
}
"""

const DROPS_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float amount = 1.0;
uniform float aspect = 1.78;
uniform float streak = 0.0;
float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
// One layer of round drops: a grid of cells, each with a drop that swells, sits (sagging a little) and clears.
vec3 layer(vec2 uv, float cells, float t, float seed) {
	vec2 g = uv * cells;
	g.y += t * 0.0;
	vec2 id = floor(g);
	vec2 f = fract(g) - 0.5;
	float r = h21(id + seed);
	float life = fract(t * (0.025 + 0.03 * h21(id + seed + 3.1)) + r);
	float grow = smoothstep(0.0, 0.12, life) * (1.0 - smoothstep(0.72, 1.0, life));
	vec2 c = (vec2(h21(id + seed + 7.7), h21(id + seed + 1.3)) - 0.5) * 0.5;
	c.y -= life * 0.18;                                       // slides down a little as it grows heavy
	float present = step(h21(id + seed + 9.9), amount * 0.9);
	float rad = (0.10 + 0.13 * h21(id + seed + 5.5)) * grow * present;
	vec2 d = f - c;
	d.y *= 1.12;                                              // slightly tall: drops sag
	float dist = length(d);
	float m = rad > 0.004 ? smoothstep(rad, rad * 0.78, dist) : 0.0;
	return vec3(-d * m / max(rad, 0.004), m);                 // lens offset (inverts the picture), mask
}
void fragment() {
	vec2 uv = vec2(SCREEN_UV.x * aspect, SCREEN_UV.y);
	vec3 a = layer(uv, 5.5, TIME, 0.0);
	vec3 b = layer(uv * 1.0 + 3.7, 11.0, TIME * 1.3, 40.0);
	vec3 c = layer(uv + 9.1, 23.0, TIME * 1.7, 90.0);
	vec2 off = (a.xy * 0.045 + b.xy * 0.030 + c.xy * 0.018) / vec2(aspect, 1.0);
	float mask = clamp(a.z + b.z * 0.9 + c.z * 0.8, 0.0, 1.0);
	// A fine film of water over the whole lens: slightly soft picture.
	vec2 px = vec2(1.0 / 960.0, 1.0 / 540.0) * 2.0;
	vec3 sharp = texture(screen_tex, SCREEN_UV).rgb;
	vec3 soft = (texture(screen_tex, SCREEN_UV + vec2(px.x, px.y)).rgb + texture(screen_tex, SCREEN_UV + vec2(-px.x, px.y)).rgb
		+ texture(screen_tex, SCREEN_UV + vec2(px.x, -px.y)).rgb + texture(screen_tex, SCREEN_UV + vec2(-px.x, -px.y)).rgb) * 0.25;
	vec3 seen = texture(screen_tex, SCREEN_UV + off).rgb;
	vec3 col = mix(sharp, soft, 0.30 * amount);
	col = mix(col, seen * 0.96 + vec3(0.012), mask);
	COLOR = vec4(col, 1.0);
}
"""

const SPRAY_TEX_SIZE := 64

var game                                  # main3d
var _key := ""
var _sunny_mat: ShaderMaterial
var _rain_mat: ShaderMaterial
var _rain: GPUParticles3D
var _rain_pm: ParticleProcessMaterial
var _drops_layer: CanvasLayer
var _drops: ColorRect
var _drops_amt := 0.0
var _spray: GPUParticles3D                # the player's
var _spray_mat: StandardMaterial3D
var _ai_spray := {}                       # rig node -> GPUParticles3D
var _ai_rigs_id := 0
var _rain_snd: AudioStreamPlayer
var _hiss_snd: AudioStreamPlayer
var _u_acc := 0.0
var _last_style := -1
var _sky_k := 1.0                         # how bright the scene is (spray colour)
var _lit := 1.0
var shot_override := false                # tests/screenshots: keep weather visuals running even without a track (unused)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var ss := Shader.new()
	ss.code = SUNNY_SKY
	_sunny_mat = ShaderMaterial.new()
	_sunny_mat.shader = ss
	var rs := Shader.new()
	rs.code = RAIN_SKY
	_rain_mat = ShaderMaterial.new()
	_rain_mat.shader = rs
	_build_rain()
	_build_drops()
	_build_spray()
	_build_sound()


func _wx():
	return game.session.weather


func _indoor() -> bool:
	return game.track != null and game.track.environment == "indoor"


# ------------------------------------------------------------------ building the effects

func _quad_cross() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := 0.004
	var h := 0.2
	for ang in [0.0, PI * 0.5]:
		var ax := Vector3(cos(ang), 0.0, sin(ang)) * w
		var vs := [-ax - Vector3(0, h, 0), ax - Vector3(0, h, 0), ax + Vector3(0, h, 0), -ax + Vector3(0, h, 0)]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.add_vertex(vs[idx])
	return st.commit()


func _build_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.top_level = true
	_rain.amount = 3400
	_rain.lifetime = 0.9
	_rain.local_coords = false
	_rain.emitting = false
	_rain.visibility_aabb = AABB(Vector3(-40, -14, -40), Vector3(80, 28, 80))
	_rain.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY
	_rain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rain_pm = ParticleProcessMaterial.new()
	_rain_pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	_rain_pm.emission_box_extents = Vector3(16.0, 0.3, 16.0)
	_rain_pm.direction = Vector3(0.0, -1.0, 0.0)
	_rain_pm.spread = 2.0
	_rain_pm.initial_velocity_min = 13.0
	_rain_pm.initial_velocity_max = 16.0
	_rain_pm.gravity = Vector3.ZERO
	_rain.process_material = _rain_pm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(0.85, 0.88, 0.94, 0.34)
	m.disable_fog = false
	_rain.material_override = m
	_rain.draw_pass_1 = _quad_cross()
	add_child(_rain)


func _build_drops() -> void:
	_drops_layer = CanvasLayer.new()
	_drops_layer.layer = -1                # over the 3D picture, under the HUD
	var sh := Shader.new()
	sh.code = DROPS_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_drops = ColorRect.new()
	_drops.material = mat
	_drops.set_anchors_preset(Control.PRESET_FULL_RECT)
	_drops.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drops.visible = false
	_drops_layer.add_child(_drops)
	add_child(_drops_layer)


func _spray_particles(count: int) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = count
	p.lifetime = 0.85
	p.local_coords = false
	p.emitting = false
	p.explosiveness = 0.0
	p.visibility_aabb = AABB(Vector3(-8, -1, -8), Vector3(16, 6, 16))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.12, 0.02, 0.62)
	pm.direction = Vector3(-1.0, 0.55, 0.0)    # back and up (kart axes: +x is forward)
	pm.spread = 38.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 3.2
	pm.gravity = Vector3(0.0, -1.2, 0.0)
	pm.damping_min = 0.6
	pm.damping_max = 1.4
	pm.scale_min = 0.5
	pm.scale_max = 1.1
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.45))
	sc.add_point(Vector2(1.0, 1.6))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.38))
	g.set_color(1, Color(1, 1, 1, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	p.process_material = pm
	if _spray_mat == null:
		_spray_mat = StandardMaterial3D.new()
		_spray_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_spray_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_spray_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		_spray_mat.vertex_color_use_as_albedo = true
		_spray_mat.albedo_color = Color(0.82, 0.85, 0.90)
		var tex := GradientTexture2D.new()
		var gr := Gradient.new()
		gr.set_color(0, Color(1, 1, 1, 1))
		gr.set_color(1, Color(1, 1, 1, 0))
		tex.gradient = gr
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = SPRAY_TEX_SIZE
		tex.height = SPRAY_TEX_SIZE
		_spray_mat.albedo_texture = tex
	var q := QuadMesh.new()
	q.size = Vector2(0.45, 0.45)
	p.material_override = _spray_mat
	p.draw_pass_1 = q
	return p


func _build_spray() -> void:
	_spray = _spray_particles(90)
	# behind the rear axle, at wheel height; kart_node's origin is the centre of gravity
	var k: KartPhysics = game.kart
	_spray.position = Vector3(-k.wheelbase * (1.0 - k.rear_weight_share) - 0.1, 0.12, 0.0)
	game.kart_node.add_child(_spray)


## Looping noise built in code (no sample files): `rain` is a bed of fine drops with a few louder patters, `hiss` is tyre spray.
func _noise_loop(seconds: float, kind: String) -> AudioStreamWAV:
	var rate := 22050
	var n := int(seconds * rate)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242 if kind == "rain" else 777
	var lp := 0.0
	var lp2 := 0.0
	var prev := 0.0
	var patter := 0.0
	for i in n:
		var w := rng.randf() * 2.0 - 1.0
		var v := 0.0
		if kind == "rain":
			lp += (w - lp) * 0.55                       # a bright hiss ...
			var hp := lp - lp2
			lp2 += (lp - lp2) * 0.05
			if rng.randf() < 0.0016:
				patter = rng.randf_range(0.5, 1.0)    # ... and the odd drop landing on the helmet or the ground
			patter *= 0.985
			v = hp * 0.5 + (w * patter) * 0.5
		else:
			lp += (w - lp) * 0.35
			lp2 += (lp - lp2) * 0.012
			v = (lp - lp2) * 0.9                        # wide hiss, no low rumble
		prev = v
		var s := clampi(int(v * 9000.0), -32000, 32000)
		data.encode_s16(i * 2, s)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = n
	return wav


func _build_sound() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_rain_snd = AudioStreamPlayer.new()
	_rain_snd.stream = _noise_loop(3.0, "rain")
	_rain_snd.volume_db = -80.0
	add_child(_rain_snd)
	_hiss_snd = AudioStreamPlayer.new()
	_hiss_snd.stream = _noise_loop(2.0, "hiss")
	_hiss_snd.volume_db = -80.0
	add_child(_hiss_snd)


# ------------------------------------------------------------------ per frame

func update(delta: float) -> void:
	if game == null or game.session == null:
		return
	var wx = _wx()
	var s = game.session
	var indoor := _indoor()
	var sky: int = Weather.SKY_OVERCAST if indoor else wx.sky()
	var wet: float = 0.0 if indoor else wx.wetness
	var rain: float = 0.0 if indoor else wx.rain()
	var cam: Camera3D = game.cam
	# --- environment follows the sky choice, the look and the quality tier
	var key := "%d|%d|%d|%d" % [sky, game.style, game.quality, 1 if indoor else 0]
	if key != _key:
		var style_changed: bool = game.style != _last_style
		_last_style = game.style
		_key = key
		if not style_changed and game.env_ref != null:
			game._apply_style()       # back to the baseline look first, so a change away from rain or sun restores everything
		_apply_env(sky, indoor)
	# --- wet tarmac, kerbs and grass
	_u_acc += delta
	if _u_acc >= 0.2:
		_u_acc = 0.0
		_push_surface(wx, wet, rain)
	# --- rain
	var rain_on: bool = rain > 0.01 and not indoor
	_rain.emitting = rain_on
	if rain_on and cam != null:
		var kv := Vector3(game.kart.velocity.x, 0.0, game.kart.velocity.y)
		_rain.global_position = cam.global_position + Vector3(0.0, 9.0, 0.0) + kv * 0.35
		_rain_pm.direction = Vector3(-kv.x * 0.022, -1.0, -kv.z * 0.022).normalized()
		_rain.amount_ratio = 1.0 if game.quality < 2 else 0.45
	# --- drops on the lens or visor (not in the chase view: there is no lens near the driver)
	var in_lens: bool = game.cam_mode != 0 and rain_on and game.style == 0
	var target: float = rain * 1.0 if in_lens else 0.0
	_drops_amt = move_toward(_drops_amt, target, delta * (0.5 if target > _drops_amt else 0.15))   # clears slowly once out of the rain
	_drops.visible = _drops_amt > 0.02 and not (game.menu != null and game.menu.visible)
	if _drops.visible:
		var mat := _drops.material as ShaderMaterial
		mat.set_shader_parameter("amount", _drops_amt)
		var vs := get_viewport().get_visible_rect().size
		mat.set_shader_parameter("aspect", vs.x / maxf(vs.y, 1.0))
	# --- spray
	_update_spray(wx, wet)
	# --- sound
	_update_sound(rain, wet, s)


func _apply_env(sky: int, indoor: bool) -> void:
	var env: Environment = game.env_ref
	var sun: DirectionalLight3D = game.sun_ref
	if env == null or sun == null or indoor:
		return
	var arcade: bool = game.style == 1
	_lit = 1.0
	if sky == Weather.SKY_SUNNY:
		if not arcade:
			_sunny_mat.set_shader_parameter("sun_dir", sun.global_transform.basis.z)
			game.sky_ref.sky_material = _sunny_mat
			env.ambient_light_energy = 0.9
			env.fog_light_color = Color(0.62, 0.76, 0.95)
			env.fog_density = 0.00045
			env.fog_aerial_perspective = 0.35
			env.adjustment_saturation = 1.04
			sun.light_color = Color(1.0, 0.94, 0.82)
			sun.light_energy = 1.7
			sun.shadow_blur = 1.0
		else:
			sun.light_energy = 1.6
		sun.shadow_enabled = true
		_lit = 1.1
	elif sky == Weather.SKY_RAIN:
		if not arcade:
			game.sky_ref.sky_material = _rain_mat
			env.ambient_light_energy = 1.25
			env.fog_light_color = Color(0.58, 0.61, 0.66)
			env.fog_density = 0.0026
			env.fog_aerial_perspective = 0.6
			env.tonemap_exposure = 1.2
			env.adjustment_saturation = 0.80
		else:
			env.fog_light_color = Color(0.62, 0.65, 0.72)
			env.fog_density = 0.0020
			env.ambient_light_energy = 0.8
		sun.light_energy = 0.45
		sun.shadow_enabled = false        # no hard shadows in the rain (and it saves the shadow passes)
		_lit = 0.85
	else:
		sun.shadow_enabled = true
	if _spray_mat != null:
		_spray_mat.albedo_color = Color(0.82, 0.85, 0.90) * _lit
		_spray_mat.albedo_color.a = 1.0


func _push_surface(wx, wet: float, rain: float) -> void:
	var sm: ShaderMaterial = game.surface_mat
	var gm: ShaderMaterial = game.grass_mat
	if sm == null:
		return
	sm.set_shader_parameter("wet_level", wet)
	sm.set_shader_parameter("line_dry", wx.line_dry)
	sm.set_shader_parameter("puddle_amt", wx.puddle_amount())
	sm.set_shader_parameter("rain_amt", rain)
	sm.set_shader_parameter("lap_len", wx.track_len)
	if wx.puddles.size() > 0:
		var pv := PackedVector4Array()
		for p in wx.puddles:
			pv.append(p)
		while pv.size() < 10:
			pv.append(Vector4(-9999.0, 0.0, 1.0, 1.0))
		sm.set_shader_parameter("puddles", pv)
	if gm != null:
		gm.set_shader_parameter("wet_level", wet)


func _spray_amount(kart: KartPhysics, water: float, puddle: float) -> float:
	var sp := clampf((kart.speed - 5.0) / 16.0, 0.0, 1.0)
	return sp * clampf(water * 1.1 + puddle * 0.6, 0.0, 1.0)


func _update_spray(wx, wet: float) -> void:
	var s = game.session
	var show: bool = wet > 0.05 and not _indoor()
	# the player's kart: hidden in the driver's own view (the camera is in it), shown in chase
	var amt := _spray_amount(game.kart, s.water_here, s.puddle_here)
	_spray.emitting = show and amt > 0.03 and game.cam_mode == 0
	_spray.amount_ratio = clampf(amt, 0.05, 1.0)
	# AI karts: only the nearest ones and only when wet
	var vis = game.ai_vis
	if vis == null:
		return
	if vis.rigs.hash() != _ai_rigs_id:
		for k in _ai_spray:
			if is_instance_valid(_ai_spray[k]):
				_ai_spray[k].queue_free()
		_ai_spray.clear()
		_ai_rigs_id = vis.rigs.hash()
	var cp: Vector3 = game.cam.global_position
	for r in vis.rigs:
		var node: Node3D = r["node"]
		if not is_instance_valid(node):
			continue
		var sp: GPUParticles3D = _ai_spray.get(node)
		if sp == null:
			if not show:
				continue
			sp = _spray_particles(50)
			var k: KartPhysics = r["ai"].kart
			sp.position = Vector3(-k.wheelbase * (1.0 - k.rear_weight_share) - 0.1, 0.12, 0.0)
			node.add_child(sp)
			_ai_spray[node] = sp
		var kart: KartPhysics = r["ai"].kart
		var near := node.global_position.distance_to(cp) < 70.0
		var a2 := _spray_amount(kart, kart.front_tyre.water, 0.0)
		sp.emitting = show and near and a2 > 0.03
		sp.amount_ratio = clampf(a2, 0.05, 1.0)


func _update_sound(rain: float, wet: float, s) -> void:
	if _rain_snd == null:
		return
	var muted: bool = bool(GameSettingsRef.values["muted"]) or (game.engine_sound != null and game.engine_sound.muted)
	var mix := float(GameSettingsRef.values["vol_wind"]) / 10.0
	var in_menu: bool = game.menu != null and game.menu.visible
	var on: bool = rain > 0.01 and not muted and not in_menu
	if on:
		if not _rain_snd.playing:
			_rain_snd.play()
		# in the chase view the rain is out in the open; behind the visor it is a close, muffled drumming
		var db := -17.0 + 6.0 * (1.0 if game.cam_mode != 0 else 0.0)
		_rain_snd.volume_db = linear_to_db(maxf(0.0001, rain * mix)) + db
	else:
		_rain_snd.volume_db = -80.0
		if _rain_snd.playing:
			_rain_snd.stop()
	var spray := _spray_amount(game.kart, s.water_here, s.puddle_here)
	var on2: bool = spray > 0.02 and not muted and not in_menu
	if on2:
		if not _hiss_snd.playing:
			_hiss_snd.play()
		_hiss_snd.volume_db = linear_to_db(maxf(0.0001, spray * mix)) - 20.0
		_hiss_snd.pitch_scale = 0.8 + 0.5 * clampf(game.kart.speed / 25.0, 0.0, 1.0)
	else:
		_hiss_snd.volume_db = -80.0
		if _hiss_snd.playing:
			_hiss_snd.stop()

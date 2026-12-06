extends Node3D
## 3D view. Glue only: the physics is the same 2D KartPhysics on the ground plane
## (2D x -> world x, 2D y -> world z, heading h -> yaw -h). This script only builds the
## world from the track data, poses the kart model, and runs the chase camera.
## Controls: W/Up throttle, S/Down brake, A/D or Left/Right steer, R reset, F1 handling preset,
## F2 track/open arena, F3 next track, F4 switch to the 2D view.

const Glb := preload("res://scripts/glb_loader.gd")   # Blender .glb loader
const DriverRig := preload("res://scripts/driver_rig.gd")   # driver lean, head turn and arm IK (A5)
const EngineSound := preload("res://scripts/engine_sound.gd")   # I1: synthesised two-stroke engine sound
const AmbientSound := preload("res://scripts/ambient_sound.gd")   # wind, chain whine, clutch clunk
const AIVisuals := preload("res://scripts/ai_visuals.gd")   # K2: the AI opponents in the 3D world
const RaceHud := preload("res://scripts/race_hud.gd")
const ResultsScreen := preload("res://scripts/results_screen.gd")
const SeasonFlow := preload("res://scripts/season_flow.gd")
const TyreSound := preload("res://scripts/tyre_sound.gd")       # I1b: tyre squeal, surfaces, kerbs, wall hits
const KartFx := preload("res://scripts/kart_fx.gd")
const Style := preload("res://scripts/style.gd")   # look and feel styles: photoreal (default) and arcade (F6)
const TrackLook := preload("res://scripts/track_look.gd")
const GameSettings := preload("res://scripts/game_settings.gd")   # saved player settings (menu)
const GameMenu := preload("res://scripts/game_menu.gd")           # main menu and pause menu
const TrackMap := preload("res://scripts/track_map.gd")           # HUD track map (draws every kart, ready for AI and ghost)   # surface textures, kerbs, run-off, HDRI sky, tree lines
const PenaltyHud := preload("res://scripts/penalty_hud.gd")
const WeatherFX := preload("res://scripts/weather_fx.gd")          # sky, rain, drops, spray, wet tarmac, rain sound
const DriverHud := preload("res://scripts/driver_hud.gd")           # speed, lap times and the first-seconds hint
const Replay := preload("res://scripts/replay.gd")                 # replay with TV-style cameras
var WALL_OFFSET := DriveSession.WALL_OFFSET   # tyre wall distance from the track edge, m (collision uses the same); set per track in _build_track (indoor circuits are close)
const WALL_HEIGHT := 0.7
const GROUND_SIZE := 3000.0

var session := DriveSession.new()
var kart: KartPhysics:
	get: return session.kart
var track: TrackData:
	get: return session.track

var cam := Camera3D.new()
var hud := Label.new()
var track_root := Node3D.new()
var ground := MeshInstance3D.new()
var terrain_root := Node3D.new()      # hilly ground (B7), only used when the track has elevation
var grass_mat: ShaderMaterial
var arena_mat: ShaderMaterial
var surface_mat: ShaderMaterial
var steering_wheel: Node3D            # turns with the steering (Blender model only)
var rig = null                        # driver animation (A5, an instance of DriverRig); null when the model has no arm parts
var steering_rest := Basis()
var pov_eye := Vector3(-0.17, 0.84, 0.0)   # driver's-eye camera, kart-local; moved to the helmet when the model loads
const FURNITURE := true               # false = leave out the B4 track furniture (grid, pit lane, tower, bank, fences, banners)
const DEFAULT_STYLE := 0              # 0 = photoreal (the default and the rollback), 1 = arcade. F6 switches in game.
var style := DEFAULT_STYLE
var _style_touched := false           # true once F6 has been used: from then on the handling is restored when going back
var env_ref: Environment
var sun_ref: DirectionalLight3D
var sky_ref: Sky
var photo_sky_mat: Material
var arcade_sky_mat: Material
var style_mats: Array = []            # [StandardMaterial3D, photoreal colour, arcade colour] for furniture
var tyre_mm: MultiMesh                # the largest tyre-wall chunk (kept for the tests); all chunks are in tyre_chunks
var tyre_applied_first := Color(0, 0, 0, 0)
var tyre_chunks: Array = []           # [MultiMesh, photo colours, arcade colours] per map cell
var tree_chunks: Array = []           # [MultiMeshInstance3D, MultiMesh, is_pine, ids] per map cell
var autumn_mat: StandardMaterial3D
var fb: Dictionary = {}               # batched furniture boxes: key -> [layer, positions, normals, photo colours, arcade colours]
var arcade_only: Array[Node3D] = []     # separate furniture nodes shown only in the arcade style
var fb_meshes: Array = []             # [MeshInstance3D, layer] after _flush_boxes()
var quality := 0                      # 0 = full, 1 = lighter (F7): fewer shadow cascades, no SSAO
var hud_acc := 1.0
var hud_text_cache := ""
var vignette: ColorRect
var arcade_hud: Control
var ah_pos: Label
var ah_times: Label
var ah_big: Label
var ah_mini: Control
var mini_pts := PackedVector2Array()
var big_clock := 0.0
var last_laps := 0
var helmet_node: Node3D
var mini_lo := Vector2.ZERO
var mini_sc := 1.0
var msaa_default := -1
var tyre_cols_photo: Array[Color] = []
var tyre_cols_arcade: Array[Color] = []
var crowd_mm: MultiMesh
var crowd_mi: MultiMeshInstance3D
var crowd_photo: Array[Color] = []
var crowd_arcade: Array[Color] = []
var engine_sound = null               # EngineSound instance (M key mutes)
var ambient_sound = null            # AmbientSound instance
var tyre_sound = null                 # TyreSound instance (M key mutes)
var kart_fx = null
var start_lights: Array[MeshInstance3D] = []
var light_on_mat: StandardMaterial3D
var light_off_mat: StandardMaterial3D
var lights_clock := -1.0              # seconds since the start sequence began, -1 = idle
var lights_out_at := 4.0

var prop_templates := {}             # glb path -> parsed scene (not in the tree), duplicated by _place

const ASSETS := "res://assets/"
const STEER_RATIO := 3.0              # steering-wheel turn per road-wheel angle (visual only)
var kart_node := Node3D.new()
var front_pivots: Array[Node3D] = []   # steer about Y
var spinners: Array[Node3D] = []       # roll about the axle (Z)
var wheel_radius: Array[float] = []

const CAM_NAMES := ["chase", "behind head", "driver view", "nose"]
var cam_mode := 0
var hidden_in_pov: Array[Node3D] = []   # helmet and torso: hidden in the driver's-eye view

var chase_heading := 0.0
var chase_ready := false

# M0c spring chase camera: critically damped springs set by half-life (frame-rate independent).
const CAM_EFFECTS := true              # false = no spring lag, look-ahead, FOV kick or shake (rollback; also the VR setting, V1)
const CAM_POS_HALFLIFE := 0.10         # s, sideways/forward position lag
const CAM_HEIGHT_HALFLIFE := 0.22      # s, vertical lag (damped more, so kerb hops do not bounce the picture)
const CAM_YAW_HALFLIFE := 0.20         # s, how slowly the camera swings round behind the kart
const CAM_LOOK_AHEAD := 0.35           # s of travel the aim point moves ahead along the velocity (about 8 m at 80 km/h)
const CAM_FOV_BASE := 72.0             # degrees, standing still (photoreal chase)
const CAM_FOV_KICK := 9.0              # extra degrees at CAM_FOV_SPEED
const CAM_FOV_SPEED := 28.0            # m/s (about 100 km/h)
var cam_vel := Vector3.ZERO            # spring state: camera position velocity
var cam_yaw_vel := 0.0                 # spring state: yaw rate
var cam_look := Vector3.ZERO           # smoothed aim point
var cam_look_vel := Vector3.ZERO
var cam_fov := CAM_FOV_BASE

# M0a contact shadows: soft dark decals under each tyre and the body, on the ground, fading as the kart lifts.
const CONTACT_SHADOWS := true          # false = M0a off (rollback)
const CS_LAYER := 1 << 19              # visual layer the kart meshes move to, so the decals never land on the kart
const CS_TYRE_ALPHA := 0.75            # darkness under each tyre
const CS_BODY_ALPHA := 0.45            # darkness of the larger patch under the body
const CS_FADE_LIFT := 0.12             # m of lift at which a contact shadow has faded to about a third
var cs_root := Node3D.new()            # follows the kart's position and yaw, but stays on the ground (no hop, roll or pitch)
var cs_decals: Array = []              # [Decal, base alpha]
var pitch := 0.0
var roll := 0.0


func _ready() -> void:
	DriveSession.setup_input()
	if not session.load_track(0):
		return
	_build_environment()
	_build_ground()
	add_child(track_root)
	_build_track()
	_build_kart()
	add_child(kart_node)
	_build_contact_shadows()
	cam.near = 0.1
	cam.far = 2500.0
	add_child(cam)
	cam.make_current()
	var layer := CanvasLayer.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 18)
	hud.add_theme_color_override("font_outline_color", Color.BLACK)
	hud.add_theme_constant_override("outline_size", 6)
	layer.add_child(hud)
	add_child(layer)
	_build_arcade_overlay()
	engine_sound = EngineSound.new()
	add_child(engine_sound)
	kart_fx = KartFx.new()
	kart_fx.game = self
	add_child(kart_fx)
	tyre_sound = TyreSound.new()
	add_child(tyre_sound)
	ambient_sound = AmbientSound.new()
	add_child(ambient_sound)
	ai_vis = AIVisuals.new()
	ai_vis.game = self
	add_child(ai_vis)
	_pose_kart(0.0)
	_update_camera(0.0, true)
	_apply_style()
	_build_game_ui()


# ---------------------------------------------------------------- world

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var ssh := Shader.new()
	ssh.code = """
shader_type sky;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}
void sky() {
	vec3 d = EYEDIR;
	float h = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(vec3(0.70, 0.82, 0.94), vec3(0.14, 0.36, 0.78), pow(h, 0.5));
	if (d.y > 0.0) {
		vec2 uv = d.xz / (d.y + 0.2) * 1.4;
		float c = smoothstep(0.50, 0.80, fbm(uv + vec2(4.0, 2.0)));
		col = mix(col, vec3(1.0), c * 0.9 * smoothstep(0.0, 0.2, d.y));
	} else {
		col = vec3(0.62, 0.70, 0.78);
	}
	COLOR = col;
}
"""
	var skym := ShaderMaterial.new()
	skym.shader = ssh
	var sky_sun_dir := Vector3.ZERO
	var sky_info: Dictionary = TrackLook.sky_material()   # HDRI sky (B3); empty when assets/textures/sky.hdr is missing
	if not sky_info.is_empty():
		skym = sky_info["material"]
		sky_sun_dir = sky_info["sun_dir"]
	sky.sky_material = skym
	sky_ref = sky
	photo_sky_mat = skym
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_exposure = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.fog_enabled = true
	env.fog_light_color = Color(0.68, 0.77, 0.88)
	env.fog_density = 0.0007
	env.fog_aerial_perspective = 0.5
	# Contact shadows under the kart, tyre stacks and props, and a soft bloom on the paint and lights.
	env.ssao_enabled = true
	env.ssao_radius = 0.8
	env.ssao_intensity = 1.6
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.2
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.96
	env.adjustment_contrast = 1.13
	var we := WorldEnvironment.new()
	we.environment = env
	env_ref = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -35.0, 0.0)
	if sky_sun_dir != Vector3.ZERO:
		sun.transform = Transform3D(Basis.looking_at(-sky_sun_dir, Vector3.UP), Vector3.ZERO)   # light comes from the HDRI's sun
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 0.72
	sun.shadow_enabled = true
	sun.shadow_blur = 2.5   # overcast: soft, faint shadows
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	# M0a: shadows packed tighter near the camera so the kart's own shadow is sharp and touches the ground.
	sun.directional_shadow_max_distance = 110.0
	sun.directional_shadow_split_1 = 0.04
	sun.directional_shadow_split_2 = 0.14
	sun.directional_shadow_split_3 = 0.4
	sun.shadow_normal_bias = 1.4
	sun.shadow_bias = 0.03
	RenderingServer.directional_shadow_atlas_set_size(4096, true)
	sun_ref = sun
	add_child(sun)


func _build_ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(GROUND_SIZE, GROUND_SIZE)
	ground.mesh = plane
	ground.position = Vector3(0.0, -0.03, 0.0)
	# Grass: mown stripes (two greens, 12 m wide, diagonal) plus fine noise-free variation.
	var gsh := Shader.new()
	gsh.code = """
shader_type spatial;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float band = step(0.5, fract((wpos.x + wpos.z * 0.35) / 12.0));
	float fine = fract(sin(dot(floor(wpos.xz * 1.5), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 c = mix(vec3(0.12, 0.30, 0.08), vec3(0.15, 0.36, 0.10), band);
	ALBEDO = c * (0.94 + 0.06 * fine);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""
	grass_mat = ShaderMaterial.new()
	grass_mat.shader = gsh
	# Arena: dark tarmac with a 10 m grid.
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 u = wpos.xz / 10.0;
	vec2 g = abs(fract(u - 0.5) - 0.5) / max(fwidth(u), vec2(0.0001));
	float line = 1.0 - min(min(g.x, g.y), 1.0);
	ALBEDO = mix(vec3(0.20, 0.20, 0.22), vec3(0.85), line * 0.5);
	ROUGHNESS = 0.9;
	SPECULAR = 0.0;
}
"""
	arena_mat = ShaderMaterial.new()
	arena_mat.shader = sh
	ground.material_override = grass_mat
	add_child(ground)
	# Tarmac, gravel, kerbs and lines share one shader: the strip's vertex colour is the tint, the shader adds
	# aggregate grain, patchy wear and a darker rubbered band, fading the fine grain out with distance.
	var ssh := Shader.new()
	ssh.code = """
shader_type spatial;
render_mode cull_disabled;
varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec2 p = wpos.xz;
	float fade = clamp(1.0 - length(fwidth(p)) * 18.0, 0.0, 1.0);
	float grain = (hash(floor(p * 45.0)) - 0.5) * fade;
	float patch = vnoise(p * 0.12) * 0.6 + vnoise(p * 0.7) * 0.4;
	vec3 c = COLOR.rgb * (0.82 + 0.32 * patch) * (1.0 + 0.30 * grain);
	ALBEDO = c;
	ROUGHNESS = clamp(0.78 + 0.18 * patch - 0.15 * grain, 0.0, 1.0);
	SPECULAR = 0.35;
}
"""
	surface_mat = ShaderMaterial.new()
	surface_mat.shader = ssh
	TrackLook.setup_materials(surface_mat, grass_mat)   # textured tarmac/gravel/kerb/grass shaders (B3), procedural fallback


## Ground height at a 2D world point (0 on a flat track, so nothing changes there).
func _gy(p: Vector2) -> float:
	return track.height_at(p, WALL_OFFSET) if session.has_elev else 0.0


## Hilly ground (B7). When the track has elevation the flat ground plane is replaced by a height-field around the
## circuit (nearest centreline height, easing to 0 beyond the walls: TrackData.height_at) plus four flat strips that
## reach the horizon. Under the track and walls it sits a few cm low so the 4 m grid never pokes through the asphalt.
func _build_terrain() -> void:
	if terrain_root.get_parent() == null:
		add_child(terrain_root)
	for c in terrain_root.get_children():
		c.queue_free()
	ground.visible = session.arena or not session.has_elev
	terrain_root.visible = session.has_elev and not session.arena
	if not session.has_elev:
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in track.points:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var edge := track.width * 0.5 + WALL_OFFSET
	var margin := edge + TrackData.GROUND_FALLOFF + 6.0
	lo -= Vector2(margin, margin)
	hi += Vector2(margin, margin)
	var cell := 4.0
	var nx := int(ceil((hi.x - lo.x) / cell))
	var nz := int(ceil((hi.y - lo.y) / cell))
	var hts := PackedFloat32Array()
	hts.resize((nx + 1) * (nz + 1))
	for j in nz + 1:
		for i in nx + 1:
			var wp := Vector2(lo.x + i * cell, lo.y + j * cell)
			var q := track.query(wp)
			var under := clampf(1.0 - (absf(q["lateral"]) - (track.half_from_query(q) + WALL_OFFSET)) / 6.0, 0.0, 1.0)   # 1 inside the walls, 0 six metres beyond
			hts[j * (nx + 1) + i] = track.height_from_query(q, WALL_OFFSET) - 0.03 - 0.08 * under
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vtx := func(i: int, j: int) -> Vector3:
		return Vector3(lo.x + i * cell, hts[j * (nx + 1) + i], lo.y + j * cell)
	var nrm := func(i: int, j: int) -> Vector3:
		var i0 := maxi(i - 1, 0)
		var i1 := mini(i + 1, nx)
		var j0 := maxi(j - 1, 0)
		var j1 := mini(j + 1, nz)
		var dx := (hts[j * (nx + 1) + i1] - hts[j * (nx + 1) + i0]) / (float(i1 - i0) * cell)
		var dz := (hts[j1 * (nx + 1) + i] - hts[j0 * (nx + 1) + i]) / (float(j1 - j0) * cell)
		return Vector3(-dx, 1.0, -dz).normalized()
	for j in nz:
		for i in nx:
			var a: Vector3 = vtx.call(i, j)
			var b: Vector3 = vtx.call(i + 1, j)
			var c: Vector3 = vtx.call(i, j + 1)
			var d: Vector3 = vtx.call(i + 1, j + 1)
			var na: Vector3 = nrm.call(i, j)
			var nb: Vector3 = nrm.call(i + 1, j)
			var nc: Vector3 = nrm.call(i, j + 1)
			var nd: Vector3 = nrm.call(i + 1, j + 1)
			_tri_n(st, a, b, c, na, nb, nc)
			_tri_n(st, b, d, c, nb, nd, nc)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = grass_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	terrain_root.add_child(mi)
	# Flat strips from the height-field out to the edge of the ground plane (same height, -0.03).
	var half_g := GROUND_SIZE * 0.5
	var strips := [
		[Vector2(-half_g, -half_g), Vector2(lo.x, half_g)],
		[Vector2(hi.x, -half_g), Vector2(half_g, half_g)],
		[Vector2(lo.x, -half_g), Vector2(hi.x, lo.y)],
		[Vector2(lo.x, hi.y), Vector2(hi.x, half_g)],
	]
	for r in strips:
		var a2: Vector2 = r[0]
		var b2: Vector2 = r[1]
		var pm := PlaneMesh.new()
		pm.size = Vector2(b2.x - a2.x, b2.y - a2.y)
		var sm := MeshInstance3D.new()
		sm.mesh = pm
		sm.material_override = grass_mat
		sm.position = Vector3((a2.x + b2.x) * 0.5, -0.03, (a2.y + b2.y) * 0.5)
		terrain_root.add_child(sm)


## Triangle with per-vertex normals, ordered so the front face points up (same rule as _tri).
func _tri_n(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, n0: Vector3, n1: Vector3, n2: Vector3) -> void:
	if (p2 - p0).cross(p1 - p0).dot(Vector3.UP) < 0.0:
		var tp := p1
		p1 = p2
		p2 = tp
		var tn := n1
		n1 = n2
		n2 = tn
	st.set_normal(n0)
	st.add_vertex(p0)
	st.set_normal(n1)
	st.add_vertex(p1)
	st.set_normal(n2)
	st.add_vertex(p2)


func _apply_arena() -> void:
	track_root.visible = not session.arena
	ground.material_override = arena_mat if session.arena else grass_mat
	ground.visible = session.arena or not session.has_elev
	terrain_root.visible = session.has_elev and not session.arena


func _build_track() -> void:
	for c in track_root.get_children():
		c.queue_free()
	style_mats.clear()
	fb.clear()
	arcade_only.clear()
	fb_meshes.clear()
	tyre_chunks.clear()
	tree_chunks.clear()
	tyre_mm = null
	crowd_mm = null
	WALL_OFFSET = track.wall_offset
	grass_mat.set_shader_parameter("dry", float(track.look.get("dry", 0.0)))
	var gc = track.look.get("grass_col", [0.38, 0.34, 0.15])
	grass_mat.set_shader_parameter("grass_col", Vector3(float(gc[0]), float(gc[1]), float(gc[2])))
	surface_mat.set_shader_parameter("tarmac_light", float(track.look.get("tarmac", 1.0)))
	var indoor := IndoorVenue.is_indoor(track)
	_build_terrain()
	if indoor:
		ground.visible = false
		terrain_root.visible = false
		track_root.add_child(IndoorVenue.build(track))
	_indoor_env(indoor)
	var half := track.width * 0.5
	var asphalt := func(_i: int) -> Color: return Color(0.075, 0.075, 0.08)
	var kerb := func(i: int) -> Color: return Color(0.70, 0.04, 0.04) if i % 2 == 0 else Color(0.85, 0.85, 0.85)
	var line := func(_i: int) -> Color: return Color(0.85, 0.85, 0.85)
	var wall := func(i: int) -> Color: return Color(0.9, 0.9, 0.9) if (i / 6) % 5 == 0 else Color(0.06, 0.06, 0.06)
	var gravel := func(i: int) -> Color: return Color(0.40, 0.29, 0.19) * (0.94 + 0.06 * float(i % 3))
	# B5: tarmac (edge lines painted in the shader), raised apex kerbs with rumble ribs, gravel and painted run-off.
	# The old flat strips (asphalt/kerb/line/gravel above) are no longer used; kerb profile constants: TrackLook.KERB_PROFILE.
	TrackLook.build_surfaces(track_root, track, surface_mat, WALL_OFFSET)
	_build_tyre_walls(half)
	# Start/finish line across the track at point 0: a chequered band.
	var sp := track.start_pose()
	var sp3 := Vector3(sp["position"].x, 0.0, sp["position"].y)
	var line_root := Node3D.new()
	line_root.position = sp3 + Vector3(0.0, _gy(sp["position"]), 0.0)
	line_root.rotation.y = -sp["heading"]
	track_root.add_child(line_root)
	var sq := 0.35
	var cols := int(track.width / sq)
	for r in 2:
		for c in cols:
			var sqm := _box(Vector3(sq, 0.02, sq), Vector3((float(r) - 0.5) * sq, 0.014, (float(c) + 0.5) * sq - track.width * 0.5),
				Color.WHITE if (r + c) % 2 == 0 else Color(0.03, 0.03, 0.03), line_root)
			sqm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_build_gantry(half, sp3, sp["heading"])
	if not indoor:
		if bool(track.look.get("lamps", true)):
			_build_lamps(half)
		_build_props(half)
		_build_scenery()
	if FURNITURE and not session.arena and not indoor:
		_build_furniture(half)   # B4: grid, pit lane, timing tower, spectator bank, fences, banners
	_flush_boxes()
	_build_minimap_points()
	_recolour()


## Stacked tyre barriers (3 high) on both sides, black with white-painted runs. One MultiMesh, about 15,000 tyres.
## Tyres that would sit close to another part of the track (the spiral) are skipped.
## Switches the lighting between an indoor venue and the outdoor sky (the style code is re-applied for outdoors).
func _indoor_env(on: bool) -> void:
	if env_ref == null:
		return
	IndoorVenue.apply_env(env_ref, sun_ref, on)
	if not on and _was_indoor:
		_apply_style()
	_was_indoor = on


var _was_indoor := false


func _build_tyre_walls(half: float) -> void:
	var tmode := str(track.look.get("tyres", "full"))   # venue look: "sparse" = only on the outsides of corners, "none" = open run-off
	if tmode == "none":
		return
	var spacing := 0.55
	var base_y := 0.0 if FileAccess.file_exists(ASSETS + "props/tyre_barrier.glb") else 0.1
	var count := int(track.length / spacing)
	var xf: Array[Transform3D] = []
	var cols: Array[Color] = []
	var cols_arc: Array[Color] = []
	for side in [-1.0, 1.0]:
		for i in count:
			var sdist := float(i) * spacing
			var hl := track.half_at_s(sdist)   # the track widens and narrows: the wall follows it
			var d: float = (hl + WALL_OFFSET + 0.26) * side
			var p := track.point_at(sdist)
			var t := (track.point_at(sdist + 0.5) - track.point_at(sdist - 0.5)).normalized()
			var nr := t.rotated(PI * 0.5)
			var pos := p + nr * d
			if absf(track.query(pos)["lateral"]) < hl + 1.2:
				continue
			if tmode == "sparse":
				var turn := angle_difference((track.point_at(sdist) - track.point_at(sdist - 12.0)).angle(), (track.point_at(sdist + 12.0) - track.point_at(sdist)).angle())
				if absf(turn) < 0.35 or side != -signf(turn):
					continue
			var white := (i / 14) % 6 == 0
			var col := Color(0.88, 0.88, 0.86) if white else Color(0.05, 0.05, 0.05)
			var acol := Color(0.93, 0.10, 0.08) if (i / 9) % 2 == 0 else Color(0.97, 0.97, 0.99)   # arcade: red and white blocks
			var y0 := track.elevation[int(sdist / track.length * track.points.size()) % track.points.size()]
			for level in 3:
				var off := 0.0 if level % 2 == 0 else 0.13
				xf.append(Transform3D(Basis(Vector3.UP, float(i) * 1.7), Vector3(pos.x + nr.x * off, y0 + base_y + 0.2 * level, pos.y + nr.y * off)))
				cols.append(col)
				cols_arc.append(acol)
	var tyre_mesh: Mesh = Glb.mesh(ASSETS + "props/tyre_barrier.glb")
	if tyre_mesh == null:
		var tm := TorusMesh.new()
		tm.inner_radius = 0.13
		tm.outer_radius = 0.27
		tm.rings = 14
		tm.ring_segments = 8
		tyre_mesh = tm
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	mat.metallic_specular = 0.2
	# Chunked by map cell so the GPU culls the walls that are off screen (one big MultiMesh is never culled).
	var chunks := _add_chunked(tyre_mesh, xf, cols, mat, 150.0, 450.0, false)
	var best := -1
	for ch in chunks:
		var ids: Array = ch[1]
		var pc: Array[Color] = []
		var ac: Array[Color] = []
		for id in ids:
			pc.append(cols[id])
			ac.append(cols_arc[id])
		tyre_chunks.append([ch[0], pc, ac])
		if ids.size() > best:
			best = ids.size()
			tyre_mm = ch[0]
			tyre_cols_photo = pc
			tyre_cols_arcade = ac


## Splits instances into MultiMeshInstance3D chunks by map cell (cell m square). Returns [[MultiMesh, instance ids], ...].
## Each chunk is culled by the frustum and disappears beyond vis_end metres. colours may be empty.
func _add_chunked(mesh: Mesh, xf: Array, colours: Array, mat: Material, cell: float, vis_end: float, shadow: bool) -> Array:
	var groups := {}
	for i in xf.size():
		var o: Vector3 = (xf[i] as Transform3D).origin
		var key := Vector2i(floori(o.x / cell), floori(o.z / cell))
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(i)
	var out: Array = []
	for key in groups:
		var ids: Array = groups[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = ids.size()
		for j in ids.size():
			mm.set_instance_transform(j, xf[ids[j]])
			mm.set_instance_color(j, colours[ids[j]] if not colours.is_empty() else Color.WHITE)
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		if mat:
			mi.material_override = mat
		mi.visibility_range_end = vis_end
		if not shadow:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		track_root.add_child(mi)
		out.append([mm, ids, mi])
	return out


## Distant scenery: tree belts ring the circuit and buildings stand beyond it, as in the drone footage.
## Uses the Blender trees and clubhouse when present, else spheres and boxes.
func _build_scenery() -> void:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in track.points:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var c := (lo + hi) * 0.5
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var tree_files := ["tree_oak0", "tree_oak1", "tree_pine0", "tree_pine1"]
	var tree_meshes: Array[Mesh] = []
	for f in tree_files:
		var m: Mesh = Glb.mesh(ASSETS + "props/%s.glb" % f, "", true)
		if m:
			tree_meshes.append(m)
	var buckets: Array = []
	for i in tree_meshes.size():
		buckets.append([])
	var bcols: Array = []
	for i in tree_meshes.size():
		bcols.append([])
	var leaf := StandardMaterial3D.new()
	leaf.albedo_color = Color(0.13, 0.28, 0.10)
	leaf.roughness = 1.0
	leaf.metallic_specular = 0.0
	var no_trees := str(track.look.get("trees", "belts")) == "none"   # venue look: open airfield circuits have no tree belts
	for i in (0 if no_trees else 110):   # a few small copses; most trees are in the tree lines below (B2)
		var a := rng.randf() * TAU
		var r := 1.0 + rng.randf() * 0.55
		var pos := c + Vector2(cos(a) * (hi.x - lo.x) * 0.5 * r + cos(a) * 95.0, sin(a) * (hi.y - lo.y) * 0.5 * r + sin(a) * 95.0)
		# Small copses: a few trees around each seed point.
		for k in 3:
			var tp := pos + Vector2(rng.randf_range(-9.0, 9.0), rng.randf_range(-9.0, 9.0))
			if absf(track.query(tp)["lateral"]) < 40.0:
				continue
			if tree_meshes.is_empty():
				if k > 0 or i >= 140:
					continue
				var sm := SphereMesh.new()
				var rad := 4.0 + rng.randf() * 4.0
				sm.radius = rad
				sm.height = rad * 1.8
				var m := MeshInstance3D.new()
				m.mesh = sm
				m.material_override = leaf
				m.position = Vector3(tp.x, rad * 1.3 + _gy(tp), tp.y)
				track_root.add_child(m)
			else:
				var kind := rng.randi() % tree_meshes.size()
				var sc := rng.randf_range(0.8, 1.35)
				bcols[kind].append(_tree_tint(rng))
				buckets[kind].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sc, sc * rng.randf_range(0.9, 1.15), sc)),
					Vector3(tp.x, _gy(tp), tp.y)))
	# Tree lines (B2): rows parallel to the track with gaps, as in the drone footage (about two thirds oaks).
	var south_y := c.y + (hi.y - lo.y) * 0.5 + 75.0
	if not tree_meshes.is_empty() and not no_trees:
		for tp in TrackLook.tree_line_points(track, 21):
			if tp.y > south_y - 22.0 and tp.x > c.x - 150.0 and tp.x < c.x + 125.0:
				continue   # keep clear of the clubhouse, hall and workshop
			if rng.randf() < 0.32:
				continue   # thin the tree lines: the real circuits are open, with gaps and few trees
			var tkind := (rng.randi() % 2) if rng.randf() < 0.65 else (2 + rng.randi() % 2)
			tkind = mini(tkind, tree_meshes.size() - 1)
			var tsc := rng.randf_range(0.85, 1.4)
			bcols[tkind].append(_tree_tint(rng))
			buckets[tkind].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(tsc, tsc * rng.randf_range(0.9, 1.15), tsc)),
				Vector3(tp.x, _gy(tp), tp.y)))
	for kind in buckets.size():
		var list: Array = buckets[kind]
		if list.is_empty():
			continue
		for ch in _add_chunked(tree_meshes[kind], list, bcols[kind], null, 200.0, 900.0, true):
			var pcols: Array = []
			for id in ch[1]:
				pcols.append(bcols[kind][id])
			tree_chunks.append([ch[2], ch[0], kind >= 2, ch[1], pcols])
			if quality == 2:
				(ch[2] as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Buildings: a glass-fronted clubhouse facing the circuit, a blue hall and a low workshop.
	var south := c.y + (hi.y - lo.y) * 0.5 + 75.0
	var club := _place(ASSETS + "props/clubhouse.glb", Vector3(c.x, 0.0, south), PI)
	if club == null:
		_box(Vector3(150.0, 14.0, 26.0), Vector3(c.x, 7.0, south), Color(0.80, 0.82, 0.86), track_root)
		_box(Vector3(150.0, 4.0, 0.6), Vector3(c.x, 9.0, south - 13.2), Color(0.25, 0.45, 0.65), track_root)
	_dress_building(Vector3(c.x - 110.0, 0.0, south + 30.0), Vector3(60.0, 18.0, 40.0), Color(0.42, 0.45, 0.50), 2)
	_dress_building(Vector3(c.x + 95.0, 0.0, south + 10.0), Vector3(40.0, 8.0, 25.0), Color(0.75, 0.75, 0.72), 1)


# ---------------------------------------------------------------- B4: track furniture (grid, pit lane, tower, banking, fences)
## Built from the reference footage (reference/): a long, wide main straight with painted grid slots, a pit lane
## alongside it with garages, a tall timing building, spectators on a grassy bank, catch fences behind the tyre walls and
## red feather banners. All of it is dressing: the collision walls and the track itself are unchanged.
## Colours come in pairs (photoreal, arcade) so F6 recolours it without rebuilding.

## A material whose colour follows the style: `photo` now, `arcade` after F6. Colours with alpha < 1 make it transparent.
func _fmat(photo: Color, arcade: Color, rough := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = photo
	m.roughness = rough
	m.metallic_specular = 0.2
	if photo.a < 0.99 or arcade.a < 0.99:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	style_mats.append([m, photo, arcade])
	return m


## Curvature (1/m) of the centreline at distance d, as used by the prop placement.
func _curv_at(d: float) -> float:
	var a := (track.point_at(d + 6.0) - track.point_at(d)).angle()
	var b := (track.point_at(d) - track.point_at(d - 6.0)).angle()
	return absf(angle_difference(a, b)) / 6.0


## How far (m) the track stays straight from the start line, going forward (dir = 1) or back (dir = -1).
func _straight_extent(dir: float, limit := 140.0) -> float:
	var d := 0.0
	while d < limit and _curv_at(dir * d) < 0.012:
		d += 2.0
	return maxf(d - 6.0, 0.0)


## World point (x, ground + y, z) at distance s along the lap and lateral offset lat (m, + = right).
func _gpt(s: float, lat: float, y: float) -> Vector3:
	var f := _frame_at(s)
	var p: Vector2 = f[0]
	var nr: Vector2 = f[1]
	var wp := p + nr * lat
	return Vector3(wp.x, _gy(wp) + y, wp.y)


## A box lined up with the track at (s, lat). size = (along the track, up, across the track); y = height of its centre.
## Plain opaque boxes are merged into per-cell vertex-coloured meshes (see _flush_boxes) instead of one node each;
## transparent ones, ones with a parent and `real` ones stay separate nodes. layer 1 = arcade style only.
func _fbox(s: float, lat: float, y: float, size: Vector3, photo: Color, arcade: Color, parent: Node3D = null, real := false, layer := 0) -> MeshInstance3D:
	var f := _frame_at(s)
	var nr: Vector2 = f[1]
	if parent == null and not real and photo.a > 0.99 and arcade.a > 0.99:
		var t := nr.rotated(-PI * 0.5)
		_batch_box(_gpt(s, lat, y), Vector3(t.x, 0.0, t.y), Vector3(-t.y, 0.0, t.x), size, photo, arcade, layer)
		return null
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	m.material_override = _fmat(photo, arcade)
	m.position = _gpt(s, lat, y)
	m.rotation.y = -nr.rotated(-PI * 0.5).angle()
	if layer == 1:
		arcade_only.append(m)
	(parent if parent else track_root).add_child(m)
	return m


func _batch_box(c: Vector3, ex: Vector3, ez: Vector3, size: Vector3, cp: Color, ca: Color, layer: int) -> void:
	var key := "%d_%d_%d" % [layer, floori(c.x / 200.0), floori(c.z / 200.0)]
	if not fb.has(key):
		fb[key] = [layer, PackedVector3Array(), PackedVector3Array(), PackedColorArray(), PackedColorArray()]
	var e: Array = fb[key]
	var pos: PackedVector3Array = e[1]
	var nrm: PackedVector3Array = e[2]
	var colp: PackedColorArray = e[3]
	var cola: PackedColorArray = e[4]
	var axes: Array[Vector3] = [ex * size.x * 0.5, Vector3.UP * size.y * 0.5, ez * size.z * 0.5]
	for a in 3:
		var u: Vector3 = axes[(a + 1) % 3]
		var v: Vector3 = axes[(a + 2) % 3]
		for sg in [-1.0, 1.0]:
			var h: Vector3 = axes[a] * sg
			var n := h.normalized()
			var q: Array[Vector3] = [c + h - u - v, c + h + u - v, c + h + u + v, c + h - u + v]
			for tri in [[0, 1, 2], [0, 2, 3]]:
				var p0: Vector3 = q[tri[0]]
				var p1: Vector3 = q[tri[1]]
				var p2: Vector3 = q[tri[2]]
				if (p1 - p0).cross(p2 - p0).dot(n) > 0.0:
					var tmp := p1
					p1 = p2
					p2 = tmp
				for p in [p0, p1, p2]:
					pos.append(p)
					nrm.append(n)
					colp.append(cp)
					cola.append(ca)
	e[1] = pos
	e[2] = nrm
	e[3] = colp
	e[4] = cola


## Turns the batched boxes into one MeshInstance3D per map cell and layer.
func _flush_boxes() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	mat.metallic_specular = 0.2
	for key in fb:
		var e: Array = fb[key]
		var mi := MeshInstance3D.new()
		mi.mesh = ArrayMesh.new()
		mi.material_override = mat
		mi.visibility_range_end = 600.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		track_root.add_child(mi)
		fb_meshes.append([mi, e[0], e])
	_refill_boxes()


func _refill_boxes() -> void:
	var arcade := style == 1
	for fm in fb_meshes:
		var mi: MeshInstance3D = fm[0]
		var e: Array = fm[2]
		var am := mi.mesh as ArrayMesh
		am.clear_surfaces()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = e[1]
		arr[Mesh.ARRAY_NORMAL] = e[2]
		arr[Mesh.ARRAY_COLOR] = e[4] if arcade else e[3]
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		mi.visible = arcade or int(fm[1]) == 0


## Flat strip between lateral offsets lat_a and lat_b from s0 to s1, y metres above the ground.
func _flat_ribbon(s0: float, s1: float, lat_a: float, lat_b: float, y: float, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := s0
	while s < s1 - 0.001:
		var s2 := minf(s + 3.0, s1)
		var a0 := _gpt(s, lat_a, y)
		var b0 := _gpt(s, lat_b, y)
		var a1 := _gpt(s2, lat_a, y)
		var b1 := _gpt(s2, lat_b, y)
		_tri(st, a0, a1, b0, Vector3.UP, Color.WHITE)
		_tri(st, a1, b1, b0, Vector3.UP, Color.WHITE)
		s = s2
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	track_root.add_child(mi)


func _build_furniture(half: float) -> void:
	var back := _straight_extent(-1.0)
	var fwd := _straight_extent(1.0)
	_build_grid(half, back)
	_build_pit_lane(half, back, fwd)
	_build_timing_tower(half, fwd)
	_build_banking(half, fwd)
	_build_fences(half)
	_build_banners(half, back, fwd)


## Painted grid slots behind the start line: two columns, staggered, 7.5 m between rows.
func _build_grid(half: float, back: float) -> void:
	var rows := mini(int((back - 8.0) / 7.5), 10)
	var white := Color(0.82, 0.82, 0.80)
	var awhite := Color(1.0, 1.0, 1.0)
	for k in rows:
		for side in 2:
			var sd := -1.0 if side == 0 else 1.0
			var s0 := -(6.0 + 7.5 * float(k) + (3.75 if side == 1 else 0.0))
			var lat := sd * half * 0.42
			_fbox(s0, lat, 0.018, Vector3(0.12, 0.012, 1.15), white, awhite)            # bar across the front of the slot
			for e in 2:
				_fbox(s0 - 0.5, lat + (float(e) * 2.0 - 1.0) * 0.52, 0.018, Vector3(1.0, 0.012, 0.1), white, awhite)   # side ticks


## Pit lane behind a low pit wall, on the right of the main straight, with garages. It is behind the tyre wall, so
## it is scenery only (no entry or exit you can drive through).
func _build_pit_lane(half: float, back: float, fwd: float) -> void:
	var s_a := -minf(back, 70.0)
	var s_b := minf(fwd, 100.0)
	if s_b - s_a < 50.0:
		return
	var lat_wall := half + WALL_OFFSET + 4.4
	var lane_a := lat_wall + 0.5
	var lane_b := lane_a + 4.0
	for k in 6:
		if not _clear_of_track(_gpt_xz(lerpf(s_a, s_b, float(k) / 5.0), lane_b + 8.0), 6.0):
			return
	var tar := _fmat(Color(0.085, 0.085, 0.09), Color(0.30, 0.31, 0.37), 0.9)
	var paint := _fmat(Color(0.80, 0.80, 0.78), Color(1.0, 1.0, 1.0), 0.8)
	_flat_ribbon(s_a, s_b, lane_a, lane_b, 0.012, tar)
	_flat_ribbon(s_a, s_b, lane_a, lane_a + 0.14, 0.02, paint)
	_flat_ribbon(s_a, s_b, lane_b - 0.14, lane_b, 0.02, paint)
	var s := s_a
	while s + 6.0 <= s_b:
		_fbox(s + 3.0, lat_wall, 0.3, Vector3(6.0, 0.6, 0.3), Color(0.62, 0.62, 0.60), Color(0.95, 0.95, 0.98))
		s += 6.0
	# Garages: concrete boxes with a dark door recess and a roof overhang (red and white in the arcade style).
	var bay := 11.0
	var gs := -34.0
	var idx := 0
	while gs + bay <= minf(s_b - 10.0, 62.0):
		var cx := gs + bay * 0.5
		var gl := lane_b + 0.6 + 3.2
		var wall_photo := Color(0.74, 0.75, 0.77)
		var wall_arcade := Color(0.95, 0.12, 0.10) if idx % 2 == 0 else Color(0.97, 0.97, 1.0)
		_fbox(cx, gl, 1.6, Vector3(bay - 0.4, 3.2, 6.4), wall_photo, wall_arcade)
		_fbox(cx, gl - 3.25, 1.2, Vector3(bay * 0.7, 2.4, 0.15), Color(0.05, 0.05, 0.06), Color(0.10, 0.14, 0.34))
		_fbox(cx, gl - 0.6, 3.3, Vector3(bay - 0.2, 0.25, 7.6), Color(0.35, 0.36, 0.38), Color(0.12, 0.38, 0.95))
		gs += bay
		idx += 1
	_build_sign(s_a + 2.0, lane_a - 0.4, "PIT ENTRY")
	_build_sign(s_b - 2.0, lane_a - 0.4, "PIT EXIT")


## A board on a post facing the track, with text.
func _build_sign(s: float, lat: float, text: String) -> void:
	_fbox(s, lat, 1.3, Vector3(0.1, 2.6, 0.1), Color(0.35, 0.36, 0.38), Color(0.95, 0.95, 0.98))
	var board := _fbox(s, lat, 2.6, Vector3(2.4, 0.9, 0.08), Color(0.10, 0.25, 0.55), Color(0.10, 0.45, 1.0), null, true)
	var lb := Label3D.new()
	lb.text = text
	lb.font_size = 56
	lb.pixel_size = 0.0095
	lb.outline_size = 8
	lb.modulate = Color.WHITE
	lb.position = Vector3(0.0, 0.0, -0.05)   # the side facing the track (the pit lane is on the + side)
	lb.rotation.y = PI
	board.add_child(lb)


## Timing building behind the garages, near the start line: concrete base, glass floors, roof slab and a mast.
func _build_timing_tower(half: float, fwd: float) -> void:
	var lat := half + WALL_OFFSET + 4.4 + 0.5 + 4.0 + 0.6 + 6.4 + 5.0
	var s := 10.0
	var f := _frame_at(s)
	var nr: Vector2 = f[1]
	if fwd < 40.0 or not _clear_of_track((f[0] as Vector2) + nr * lat, 10.0):
		return
	_fbox(s, lat, 2.0, Vector3(7.0, 4.0, 7.0), Color(0.72, 0.73, 0.75), Color(0.97, 0.97, 1.0))
	_fbox(s, lat, 5.6, Vector3(7.4, 3.2, 7.4), Color(0.10, 0.20, 0.32, 0.92), Color(0.15, 0.62, 1.0, 0.92))
	_fbox(s, lat, 7.4, Vector3(7.6, 0.4, 7.6), Color(0.60, 0.61, 0.63), Color(0.96, 0.12, 0.10))
	_fbox(s, lat, 9.1, Vector3(6.0, 3.0, 6.0), Color(0.10, 0.20, 0.32, 0.92), Color(0.15, 0.62, 1.0, 0.92))
	_fbox(s, lat, 10.8, Vector3(7.0, 0.4, 7.0), Color(0.60, 0.61, 0.63), Color(0.96, 0.12, 0.10))
	_fbox(s, lat, 13.3, Vector3(0.15, 5.0, 0.15), Color(0.5, 0.5, 0.52), Color(1.0, 1.0, 1.0))


## Grassy spectator bank on the left of the main straight, with a crowd on it. It only goes where the whole slope is
## clear of the rest of the circuit (the double spiral runs close beside part of the straight), so it can be short.
func _build_banking(half: float, fwd: float) -> void:
	var l0 := -(half + WALL_OFFSET + 4.5)
	var prof := [Vector2(l0, 0.0), Vector2(l0 - 11.5, 3.2), Vector2(l0 - 15.0, 3.2), Vector2(l0 - 21.0, 0.2)]
	var lo_s := -minf(_straight_extent(-1.0), 70.0)
	var hi_s := minf(fwd - 4.0, 105.0)
	var best_a := 0.0
	var best_b := 0.0
	var run_a := 0.0
	var run_on := false
	var sc := lo_s
	while sc <= hi_s:
		var ok := true
		for q in prof:
			var qq: Vector2 = q
			if not _clear_of_track(_gpt_xz(sc, qq.x), 4.5):
				ok = false
				break
		if ok:
			if not run_on:
				run_on = true
				run_a = sc
			if sc - run_a > best_b - best_a:
				best_a = run_a
				best_b = sc
		else:
			run_on = false
		sc += 3.0
	var s_a := best_a
	var s_b := best_b
	if s_b - s_a < 24.0:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := s_a
	while s < s_b - 0.001:
		var s2 := minf(s + 3.0, s_b)
		for k in prof.size() - 1:
			var pa: Vector2 = prof[k]
			var pb: Vector2 = prof[k + 1]
			var a0 := _gpt(s, pa.x, pa.y)
			var b0 := _gpt(s, pb.x, pb.y)
			var a1 := _gpt(s2, pa.x, pa.y)
			var b1 := _gpt(s2, pb.x, pb.y)
			var n := (b0 - a0).cross(a1 - a0).normalized()
			if n.y < 0.0:
				n = -n
			_tri_n(st, a0, a1, b0, n, n, n)
			_tri_n(st, a1, b1, b0, n, n, n)
		s = s2
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = grass_mat   # same shader as the ground, so it follows the style
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	track_root.add_child(mi)
	# Spectators: capsules in rows up the slope. Colours come in pairs like the rest of the furniture.
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var photo_pal := [Color(0.10, 0.12, 0.25), Color(0.25, 0.25, 0.27), Color(0.05, 0.05, 0.06), Color(0.78, 0.78, 0.76),
		Color(0.50, 0.10, 0.10), Color(0.15, 0.32, 0.20), Color(0.48, 0.38, 0.28)]
	var arcade_pal := [Color(0.95, 0.10, 0.10), Color(0.10, 0.45, 0.98), Color(1.0, 0.85, 0.10), Color(1.0, 1.0, 1.0),
		Color(0.10, 0.80, 0.35), Color(0.95, 0.40, 0.80), Color(1.0, 0.55, 0.10)]
	var xf: Array[Transform3D] = []
	crowd_photo.clear()
	crowd_arcade.clear()
	for row in 5:
		var d := 2.0 + float(row) * 2.2                       # distance up the slope's lateral run
		var lat_row := l0 - d
		var yy := minf(d / 11.5, 1.0) * 3.2
		var ss := s_a + 3.0 + rng.randf() * 1.0
		while ss < s_b - 3.0:
			if rng.randf() < 0.65:
				var pos := _gpt(ss, lat_row + rng.randf_range(-0.4, 0.4), yy + 0.72)
				xf.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.9, 1.1)), pos))
				var ci := rng.randi() % photo_pal.size()
				crowd_photo.append(photo_pal[ci])
				crowd_arcade.append(arcade_pal[ci])
			ss += 1.3
	if xf.is_empty():
		return
	var cap := CapsuleMesh.new()
	cap.radius = 0.2
	cap.height = 1.45
	cap.radial_segments = 8
	cap.rings = 2
	crowd_mm = MultiMesh.new()
	crowd_mm.transform_format = MultiMesh.TRANSFORM_3D
	crowd_mm.use_colors = true
	crowd_mm.mesh = cap
	crowd_mm.instance_count = xf.size()
	for i in xf.size():
		crowd_mm.set_instance_transform(i, xf[i])
		crowd_mm.set_instance_color(i, crowd_photo[i])
	var cm := StandardMaterial3D.new()
	cm.vertex_color_use_as_albedo = true
	cm.roughness = 0.9
	var ci2 := MultiMeshInstance3D.new()
	ci2.multimesh = crowd_mm
	ci2.material_override = cm
	ci2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ci2.visibility_range_end = 350.0
	crowd_mi = ci2
	track_root.add_child(ci2)


## 2D world point at (s, lat), for clearance tests.
func _gpt_xz(s: float, lat: float) -> Vector2:
	var v := _gpt(s, lat, 0.0)
	return Vector2(v.x, v.z)


## Catch fences behind the tyre walls on both sides: posts every 3 m and a see-through mesh panel, wherever nothing else
## of the circuit is close.
func _build_fences(half: float) -> void:
	var lat := half + WALL_OFFSET + 1.9
	var xf: Array[Transform3D] = []
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st2 := SurfaceTool.new()   # arcade: a tall chain-link fence
	st2.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sd in [-1.0, 1.0]:
		var prev_ok := false
		var prev_lo := Vector3.ZERO
		var prev_hi := Vector3.ZERO
		var s := 0.0
		while s <= track.length:
			var f := _frame_at(s)
			var nr: Vector2 = f[1]
			var p: Vector2 = (f[0] as Vector2) + nr * lat * sd
			var ok := absf(track.query(p)["lateral"]) > lat - 0.5
			if ok:
				var lo := Vector3(p.x, _gy(p), p.y)
				var hi := lo + Vector3(0.0, 1.9, 0.0)
				xf.append(Transform3D(Basis(), lo + Vector3(0.0, 0.95, 0.0)))
				if prev_ok:
					var n := (hi - lo).cross(prev_lo - lo).normalized()
					for tri in [[prev_lo, prev_hi, lo], [prev_hi, hi, lo]]:
						for v in tri:
							st.set_normal(n)
							st.add_vertex(v)
					var tall := Vector3(0.0, 4.2, 0.0)   # tall chain-link panels, arcade style only
					for tri2 in [[prev_lo, prev_lo + tall, lo], [prev_lo + tall, lo + tall, lo]]:
						for v2 in tri2:
							st2.set_normal(n)
							st2.add_vertex(v2)
				prev_ok = true
				prev_lo = lo
				prev_hi = hi
			else:
				prev_ok = false
			s += 3.0
	if xf.is_empty():
		return
	var panel := MeshInstance3D.new()
	panel.mesh = st.commit()
	panel.visibility_range_end = 500.0
	panel.material_override = _fmat(Color(0.65, 0.68, 0.72, 0.22), Color(0.85, 0.92, 1.0, 0.30), 0.6)
	panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	track_root.add_child(panel)
	var tallp := MeshInstance3D.new()
	tallp.mesh = st2.commit()
	tallp.material_override = _fmat(Color(0.65, 0.68, 0.72, 0.22), Color(0.80, 0.84, 0.90, 0.35), 0.6)
	tallp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tallp.visibility_range_end = 500.0
	track_root.add_child(tallp)
	arcade_only.append(tallp)
	var pm := BoxMesh.new()
	pm.size = Vector3(0.07, 1.9, 0.07)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = pm
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = _fmat(Color(0.42, 0.44, 0.47), Color(0.55, 0.57, 0.62))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 400.0
	track_root.add_child(mi)
	_build_arcade_edge(half)


## Arcade-only trackside dressing (layer 1, hidden in photoreal): grey Armco rails, striped bollard rows in the distance
## and red-and-white feather banners along the whole lap where the ground is clear.
func _build_arcade_edge(half: float) -> void:
	var lat_rail := half + WALL_OFFSET + 0.9
	var lat_bol := half + WALL_OFFSET + 10.0
	var lat_ban := half + WALL_OFFSET + 5.0
	var s := 0.0
	var k := 0
	while s < track.length:
		for sd in [-1.0, 1.0]:
			if absf(track.query(_gpt_xz(s, lat_rail * sd))["lateral"]) > lat_rail - 0.5:
				_fbox(s + 1.5, lat_rail * sd, 0.62, Vector3(3.05, 0.32, 0.12), Color(0.72, 0.74, 0.78), Color(0.72, 0.74, 0.78), null, false, 1)
				_fbox(s, lat_rail * sd, 0.30, Vector3(0.12, 0.60, 0.12), Color(0.45, 0.46, 0.50), Color(0.45, 0.46, 0.50), null, false, 1)
			if k % 2 == 0 and _clear_of_track(_gpt_xz(s, lat_bol * sd), 8.0):
				_fbox(s, lat_bol * sd, 0.45, Vector3(0.35, 0.9, 0.35), Color(0.97, 0.45, 0.10), Color(0.97, 0.45, 0.10), null, false, 1)
				_fbox(s, lat_bol * sd, 0.55, Vector3(0.37, 0.22, 0.37), Color.WHITE, Color.WHITE, null, false, 1)
		if k % 8 == 3:
			var sb := -1.0 if (k / 8) % 2 == 0 else 1.0
			if _clear_of_track(_gpt_xz(s, lat_ban * sb), 6.0):
				var red := Color(0.90, 0.10, 0.10)
				_fbox(s, lat_ban * sb, 1.8, Vector3(0.07, 3.6, 0.07), Color(0.9, 0.9, 0.9), Color(0.9, 0.9, 0.9), null, false, 1)
				_fbox(s + 0.28, lat_ban * sb, 2.9, Vector3(0.55, 1.4, 0.05), red, red, null, false, 1)
				_fbox(s + 0.34, lat_ban * sb, 2.0, Vector3(0.40, 1.0, 0.05), Color.WHITE, Color.WHITE, null, false, 1)
				_fbox(s + 0.40, lat_ban * sb, 1.3, Vector3(0.26, 0.6, 0.05), red, red, null, false, 1)
		s += 3.0
		k += 1


## Red feather banners along the main straight, as in the drone and onboard footage.
func _build_banners(half: float, back: float, fwd: float) -> void:
	var lat := half + WALL_OFFSET + 6.4
	var s := -minf(back, 60.0) + 8.0
	var k := 0
	while s < minf(fwd, 100.0) - 8.0:
		var sd := -1.0 if k % 2 == 0 else 1.0
		if _clear_of_track(_gpt_xz(s, lat * sd), 7.0):
			_fbox(s, lat * sd, 1.8, Vector3(0.06, 3.6, 0.06), Color(0.55, 0.56, 0.58), Color(1.0, 1.0, 1.0))
			_fbox(s + 0.4, lat * sd, 2.5, Vector3(0.75, 2.0, 0.03), Color(0.70, 0.08, 0.10), Color(1.0, 0.18, 0.18))
		s += 17.0
		k += 1


# ---------------------------------------------------------------- arcade overlay (HUD, vignette), quality

func _build_arcade_overlay() -> void:
	var vl := CanvasLayer.new()
	vl.layer = -1
	vignette = ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nvoid fragment() {\n\tvec2 uv = UV - 0.5;\n\tfloat v = smoothstep(0.30, 0.80, length(uv * vec2(1.0, 0.85)));\n\tCOLOR = vec4(0.16, 0.07, 0.10, v * 0.42);\n}\n"
	var sm := ShaderMaterial.new()
	sm.shader = sh
	vignette.material = sm
	vignette.visible = false
	vl.add_child(vignette)
	add_child(vl)
	var al := CanvasLayer.new()
	al.layer = 2
	arcade_hud = Control.new()
	arcade_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	arcade_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arcade_hud.visible = false
	var mk := func(size: int, pos: Vector2, anchor_right: bool) -> Label:
		var l := Label.new()
		l.add_theme_font_size_override("font_size", size)
		l.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.2))
		l.add_theme_constant_override("outline_size", 10)
		if anchor_right:
			l.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			l.offset_left = -pos.x - 320.0
			l.offset_right = -pos.x
			l.offset_top = pos.y
			l.offset_bottom = pos.y + 130.0
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		else:
			l.position = pos
		arcade_hud.add_child(l)
		return l
	ah_pos = mk.call(54, Vector2(24, 150), false)
	ah_times = mk.call(26, Vector2(24, 20), true)
	ah_big = Label.new()
	ah_big.add_theme_font_size_override("font_size", 110)
	ah_big.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.2))
	ah_big.add_theme_constant_override("outline_size", 16)
	ah_big.set_anchors_preset(Control.PRESET_CENTER_TOP)
	ah_big.offset_left = -300.0
	ah_big.offset_right = 300.0
	ah_big.offset_top = 120.0
	ah_big.offset_bottom = 260.0
	ah_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ah_big.visible = false
	arcade_hud.add_child(ah_big)
	ah_mini = Control.new()
	ah_mini.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	ah_mini.offset_left = -230.0
	ah_mini.offset_top = -230.0
	ah_mini.offset_right = -30.0
	ah_mini.offset_bottom = -30.0
	ah_mini.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ah_mini.draw.connect(_draw_minimap)
	arcade_hud.add_child(ah_mini)
	al.add_child(arcade_hud)
	add_child(al)


## Track outline scaled into a 200 x 200 box (every 3rd point), for the arcade minimap.
func _build_minimap_points() -> void:
	mini_pts = PackedVector2Array()
	if track == null or track.points.is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in track.points:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var sc := 180.0 / maxf(maxf(hi.x - lo.x, hi.y - lo.y), 1.0)
	mini_lo = lo
	mini_sc = sc
	for i in range(0, track.points.size(), 3):
		mini_pts.append((track.points[i] - lo) * sc + Vector2(10, 10))
	if mini_pts.size() > 1:
		mini_pts.append(mini_pts[0])


func _draw_minimap() -> void:
	if mini_pts.size() < 2:
		return
	ah_mini.draw_polyline(mini_pts, Color(0.1, 0.05, 0.2, 0.8), 9.0, true)
	ah_mini.draw_polyline(mini_pts, Color(1.0, 1.0, 1.0, 0.95), 5.0, true)
	var kp := (kart.position - mini_lo) * mini_sc + Vector2(10, 10)
	ah_mini.draw_circle(kp, 7.0, Color(0.1, 0.05, 0.2))
	ah_mini.draw_circle(kp, 5.0, Color(1.0, 0.25, 0.15))


func _update_arcade_hud(delta: float) -> void:
	if style != 1:
		return
	var fmt := func(t: float) -> String: return "--.---" if t < 0.0 else "%.3f" % t
	ah_pos.text = "LAP %d" % (session.laps + 1)
	var dif := ""
	if session.last_lap >= 0.0 and session.best_lap >= 0.0:
		dif = "%+.3f" % (session.last_lap - session.best_lap)
	ah_times.text = "BEST %s\nLAP  %.3f\nDIF  %s" % [fmt.call(session.best_lap), session.lap_time, dif if dif != "" else "--.---"]
	if session.laps != last_laps:
		last_laps = session.laps
		big_clock = 2.2
		ah_big.text = "LAP %d" % session.laps
	big_clock = maxf(big_clock - delta, 0.0)
	ah_big.visible = big_clock > 0.0
	ah_mini.queue_redraw()


## F7: a lighter look for slower machines. Photoreal and arcade both keep their colours; only shadows, SSAO and glow change.
func _apply_quality() -> void:
	var low := quality == 2   # 0 full, 1 balanced (no SSAO), 2 light
	var full := quality == 0
	if sun_ref:
		sun_ref.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if full else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		sun_ref.directional_shadow_max_distance = 90.0 if full else (75.0 if not low else 60.0)
		RenderingServer.directional_shadow_atlas_set_size(2048 if low else 3072, true)
	if env_ref:
		env_ref.ssao_enabled = (style == 0) and full
		env_ref.glow_enabled = not low
		env_ref.ssil_enabled = false   # screen-space indirect light cost about 8 ms a frame on an integrated GPU for a barely visible bounce: off in both modes
		env_ref.ssr_enabled = false
	if msaa_default < 0:
		msaa_default = int(get_viewport().msaa_3d)
	get_viewport().msaa_3d = Viewport.MSAA_DISABLED   # MSAA cost about 3 ms a frame; TAA (full quality) already smooths the edges
	for tc in tree_chunks:   # tree shadows are a big share of the shadow draw calls and barely show under overcast light
		(tc[0] as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if low else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	get_viewport().use_taa = false   # TAA cost 8-10 ms a frame on an integrated GPU; FXAA keeps the edges clean for a fraction of that
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_VERY_LOW, true, 0.5, 1, 50.0, 300.0)   # half-resolution, few samples: most of the contact shading for a fraction of the cost


# ---------------------------------------------------------------- style (F6)

func _set_style(new_style: int) -> void:
	style = new_style
	_style_touched = true
	_apply_style()


## Applies the current style: environment, sun, sky, surface shaders, recoloured props and (in arcade) the handling.
## Photoreal sets exactly the values _build_environment() started with.
func _apply_style() -> void:
	var arcade := style == 1
	if env_ref:
		if arcade:
			sky_ref.sky_material = Style.arcade_sky_material() if arcade_sky_mat == null else arcade_sky_mat
			arcade_sky_mat = sky_ref.sky_material
			env_ref.ambient_light_energy = 0.95
			env_ref.tonemap_mode = Environment.TONE_MAPPER_LINEAR
			env_ref.tonemap_exposure = 0.95
			env_ref.fog_light_color = Color(0.86, 0.88, 0.94)   # warm, slightly hazy
			env_ref.fog_density = 0.0006
			env_ref.fog_aerial_perspective = 0.2
			env_ref.ssao_enabled = false
			env_ref.glow_intensity = 0.2
			env_ref.glow_bloom = 0.02
			env_ref.glow_hdr_threshold = 1.2
			env_ref.adjustment_saturation = 1.22
			env_ref.adjustment_contrast = 1.08
		else:
			sky_ref.sky_material = photo_sky_mat
			env_ref.ambient_light_energy = 1.0
			env_ref.tonemap_mode = Environment.TONE_MAPPER_AGX
			env_ref.tonemap_exposure = 1.0
			env_ref.fog_light_color = Color(0.68, 0.77, 0.88)
			env_ref.fog_density = 0.0007
			env_ref.fog_aerial_perspective = 0.5
			env_ref.ssao_enabled = true
			env_ref.glow_intensity = 0.35
			env_ref.glow_bloom = 0.04
			env_ref.glow_hdr_threshold = 1.2
			env_ref.adjustment_saturation = 0.96
			env_ref.adjustment_contrast = 1.13
	if sun_ref:
		sun_ref.light_color = Color(1.0, 0.93, 0.82) if arcade else Color(1.0, 0.95, 0.86)
		sun_ref.light_energy = 1.35 if arcade else 0.72
		sun_ref.shadow_blur = 2.5 if arcade else 1.5
	surface_mat.set_shader_parameter("arcade", 1.0 if arcade else 0.0)
	grass_mat.set_shader_parameter("arcade", 1.0 if arcade else 0.0)
	_recolour()
	_apply_quality()
	if vignette:
		vignette.visible = arcade
		arcade_hud.visible = arcade
	if IndoorVenue.is_indoor(track):
		IndoorVenue.apply_env(env_ref, sun_ref, true)
	if helmet_node:
		helmet_node.scale = Vector3.ONE * (1.5 if arcade else 1.0)
	if arcade or _style_touched:
		Style.apply_handling(kart, arcade)
	session.arcade_handling = arcade
	if session.field != null:
		session.field.replan()


## Sets every style-dependent colour (furniture materials, tyre walls, crowd) for the current style.
func _recolour() -> void:
	var arcade := style == 1
	for e in style_mats:
		(e[0] as StandardMaterial3D).albedo_color = e[2] if arcade else e[1]
	for ch in tyre_chunks:
		var tm: MultiMesh = ch[0]
		var cols: Array[Color] = ch[2] if arcade else ch[1]
		for i in mini(tm.instance_count, cols.size()):
			tm.set_instance_color(i, cols[i])
	if tyre_mm and not tyre_cols_photo.is_empty():
		tyre_applied_first = (tyre_cols_arcade if arcade else tyre_cols_photo)[0]   # what tyre_mm instance 0 was just set to (readable even where the renderer keeps no copy)
	if arcade and autumn_mat == null:
		autumn_mat = StandardMaterial3D.new()
		autumn_mat.vertex_color_use_as_albedo = true
		autumn_mat.roughness = 1.0
		autumn_mat.metallic_specular = 0.0
	var autumn := [Color(0.95, 0.50, 0.10), Color(0.85, 0.20, 0.10), Color(0.35, 0.65, 0.15), Color(0.98, 0.72, 0.15), Color(0.20, 0.52, 0.18)]
	for tc in tree_chunks:
		var tmi: GeometryInstance3D = tc[0]
		var tmm: MultiMesh = tc[1]
		tmi.material_override = autumn_mat if arcade else null
		if arcade:
			var ids: Array = tc[3]
			for j in ids.size():
				var pick: int = (ids[j] * 7 + j) % autumn.size()
				tmm.set_instance_color(j, autumn[4 if (tc[2] and pick < 2) else pick])
		else:
			var pc: Array = tc[4]
			for j in mini(tmm.instance_count, pc.size()):
				tmm.set_instance_color(j, pc[j])
	for n in arcade_only:
		n.visible = arcade
	_refill_boxes()
	if crowd_mm:
		var cc: Array[Color] = crowd_arcade if arcade else crowd_photo
		for i in mini(crowd_mm.instance_count, cc.size()):
			crowd_mm.set_instance_color(i, cc[i])


## Instance a Blender prop under track_root at pos, turned by yaw (radians about Y). Null if the file is missing.
func _place(path: String, pos: Vector3, yaw: float, parent: Node3D = null) -> Node3D:
	if not prop_templates.has(path):
		prop_templates[path] = Glb.scene(path)   # parsed once, then duplicated
	var tpl: Node3D = prop_templates[path]
	if tpl == null:
		return null
	var n := tpl.duplicate() as Node3D
	n.position = pos + Vector3(0.0, _gy(Vector2(pos.x, pos.z)), 0.0)   # B7: stand on the ground
	n.rotation.y = yaw
	(parent if parent else track_root).add_child(n)
	return n


## Point and outward normal (unit, 2D) of the centreline at distance s.
func _frame_at(s: float) -> Array:
	var p := track.point_at(s)
	var t := (track.point_at(s + 0.5) - track.point_at(s - 0.5)).normalized()
	return [p, t.rotated(PI * 0.5)]


## Yaw that turns a prop's +X (its front in Blender) to face along the 2D direction d.
func _yaw_facing(d: Vector2) -> float:
	return -atan2(d.y, d.x)


## True when a spot is clear of every part of the track by at least `margin` beyond the edge.
func _clear_of_track(p: Vector2, margin: float) -> bool:
	var q := track.query(p)
	return absf(q["lateral"]) > track.half_from_query(q) + margin


## Tall floodlights beside the track every ~70 m, alternating sides, as seen in the reference video.
func _build_lamps(half: float) -> void:
	var have_model := FileAccess.file_exists(ASSETS + "props/lamp_post.glb")
	var k := 0
	var s := 10.0
	while s < track.length:
		var f := _frame_at(s)
		var side := 1.0 if k % 2 == 0 else -1.0
		var nr: Vector2 = f[1]
		var p2: Vector2 = f[0] + nr * (track.half_at_s(s) + WALL_OFFSET + 3.0) * side
		if _clear_of_track(p2, WALL_OFFSET + 1.5):
			var base := Vector3(p2.x, 0.0, p2.y)
			if have_model:
				_place(ASSETS + "props/lamp_post.glb", base, _yaw_facing(-nr * side))
			else:
				_box(Vector3(0.15, 9.0, 0.15), base + Vector3(0, 4.5, 0), Color(0.6, 0.62, 0.65), track_root)
				_box(Vector3(0.9, 0.15, 0.4), base + Vector3(0, 9.0, 0), Color(0.9, 0.9, 0.85), track_root)
		k += 1
		s += 70.0


## Start/finish gantry over the line with five start lights facing the grid. Lights run on reset.
func _build_gantry(half: float, at: Vector3, heading: float) -> void:
	start_lights.clear()
	var g := _place(ASSETS + "props/gantry.glb", at, -heading)
	if g == null:
		return
	g.scale = Vector3(1.0, 1.0, (half + WALL_OFFSET - 0.4) / 6.0)
	light_on_mat = StandardMaterial3D.new()
	light_on_mat.albedo_color = Color(1.0, 0.1, 0.05)
	light_on_mat.emission_enabled = true
	light_on_mat.emission = Color(1.0, 0.08, 0.03)
	light_on_mat.emission_energy_multiplier = 6.0
	light_off_mat = StandardMaterial3D.new()
	light_off_mat.albedo_color = Color(0.12, 0.02, 0.02)
	light_off_mat.roughness = 0.2
	for i in 5:
		var l := g.find_child("StartLight_%d" % i, true, false) as MeshInstance3D
		if l:
			l.material_override = light_off_mat
			start_lights.append(l)
	_start_lights_sequence()


func _start_lights_sequence() -> void:
	if replay != null:
		replay.clear()   # a new start is a new recording
	lights_clock = 0.0
	lights_out_at = 0.8 * 5.0 + randf_range(0.3, 1.2)


func _update_start_lights(delta: float) -> void:
	if lights_clock < 0.0:
		return
	lights_clock += delta
	session.lights_remaining = maxf(lights_out_at - lights_clock, 0.0001)
	var lit := 0 if lights_clock >= lights_out_at else clampi(int(lights_clock / 0.8), 0, 5)
	for i in start_lights.size():
		start_lights[i].material_override = light_on_mat if i < lit else light_off_mat
	if lights_clock >= lights_out_at:
		lights_clock = -1.0
		session.lights_remaining = -1.0
		session.release_grid()   # lights out: the opponents (and you) are away


## Trackside dressing: advertising boards on the straights, marshal posts and cones at the corners.
func _build_props(half: float) -> void:
	var boards: Node3D = Glb.scene(ASSETS + "props/ad_boards.glb")
	var board_meshes: Array[Mesh] = []
	if boards:
		for i in 4:
			var bn := boards.find_child("AdBoard_%d" % i, true, false) as MeshInstance3D
			if bn:
				board_meshes.append(bn.mesh)
		boards.free()
	var curv := func(d: float) -> float:
		var a := (track.point_at(d + 6.0) - track.point_at(d)).angle()
		var b := (track.point_at(d) - track.point_at(d - 6.0)).angle()
		return absf(angle_difference(a, b)) / 6.0
	var bi := 0
	var s := 25.0
	var last_marshal := -999.0
	while s < track.length:
		var f := _frame_at(s)
		var p: Vector2 = f[0]
		var nr: Vector2 = f[1]
		var k: float = curv.call(s)
		if k < 0.01 and not board_meshes.is_empty():
			# Straight: a pair of boards behind the tyre wall, on the outside of the lap's next bend.
			var side := 1.0 if bi % 2 == 0 else -1.0
			var bp := p + nr * (track.half_at_s(s) + WALL_OFFSET + 1.1) * side
			if _clear_of_track(bp, WALL_OFFSET + 0.6):
				var mi := MeshInstance3D.new()
				mi.mesh = board_meshes[bi % board_meshes.size()]
				mi.position = Vector3(bp.x, _gy(bp), bp.y)
				mi.rotation.y = _yaw_facing(-nr * side)
				track_root.add_child(mi)
				bi += 1
			s += 18.0
			continue
		if k > 0.05 and s - last_marshal > 160.0:
			# Corner: marshal post on the outside, two cones at the apex kerb.
			var turn_sign := signf(angle_difference((track.point_at(s) - track.point_at(s - 4.0)).angle(),
				(track.point_at(s + 4.0) - track.point_at(s)).angle()))
			var outside := -turn_sign if turn_sign != 0.0 else 1.0
			var mp := p + nr * (track.half_at_s(s) + WALL_OFFSET + 3.5) * outside
			if _clear_of_track(mp, WALL_OFFSET + 2.0):
				if _place(ASSETS + "props/marshal_post.glb", Vector3(mp.x, 0.0, mp.y), _yaw_facing(-nr * outside)):
					last_marshal = s
			for j in 2:
				var cp := track.point_at(s + float(j) * 2.0) + nr * (track.half_at_s(s) + 1.3) * -outside
				if _clear_of_track(cp, 0.9):
					_place(ASSETS + "props/cone.glb", Vector3(cp.x, 0.0, cp.y), randf() * TAU)
		s += 6.0


## A strip along the centreline between lateral offsets a and b (m, + = right) and heights y0..y1.
## wall_dir is 0 for flat strips (normal up), else +1/-1 = which way the wall faces (toward the track).
func _strip(a: float, b: float, y0: float, y1: float, color_fn: Callable, wall_dir: float) -> MeshInstance3D:
	var pts := track.points
	var n := pts.size()
	var pa: Array[Vector3] = []
	var pb: Array[Vector3] = []
	var nm: Array[Vector3] = []
	for i in n:
		var t := (pts[(i + 1) % n] - pts[(i - 1 + n) % n]).normalized()
		var nr := t.rotated(PI * 0.5)
		pa.append(Vector3(pts[i].x + nr.x * a, track.elevation[i] + y0, pts[i].y + nr.y * a))
		pb.append(Vector3(pts[i].x + nr.x * b, track.elevation[i] + y1, pts[i].y + nr.y * b))
		nm.append(Vector3.UP if wall_dir == 0.0 else Vector3(nr.x, 0.0, nr.y) * wall_dir)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in n:
		var j := (i + 1) % n
		var col: Color = color_fn.call(i)
		_tri(st, pa[i], pb[i], pa[j], nm[i], col)
		_tri(st, pb[i], pb[j], pa[j], nm[i], col)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = surface_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Adds one triangle, ordering the vertices so its front face (clockwise in Godot) points along `up`.
func _tri(st: SurfaceTool, p0: Vector3, p1: Vector3, p2: Vector3, up: Vector3, col: Color) -> void:
	if (p2 - p0).cross(p1 - p0).dot(up) < 0.0:
		var tmp := p1
		p1 = p2
		p2 = tmp
	for p in [p0, p1, p2]:
		st.set_color(col)
		st.set_normal(up)
		st.add_vertex(p)


# ---------------------------------------------------------------- kart model

func _box(size: Vector3, pos: Vector3, col: Color, parent: Node3D) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	m.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.8
	mat.metallic_specular = 0.2
	m.material_override = mat
	m.position = pos
	parent.add_child(m)
	return m


func _wheel(parent: Node3D, pos: Vector3, radius: float, width: float, steered: bool) -> void:
	var pivot := Node3D.new()
	pivot.position = pos
	parent.add_child(pivot)
	var spin := Node3D.new()
	pivot.add_child(spin)
	var cm := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = width
	cm.mesh = cyl
	cm.rotation_degrees = Vector3(90.0, 0.0, 0.0)   # cylinder axis Y -> Z (the axle)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.05, 0.05, 0.05)
	mat.roughness = 0.9
	mat.metallic_specular = 0.2
	cm.material_override = mat
	spin.add_child(cm)
	# White mark on each sidewall so rotation is visible.
	for side in [-1.0, 1.0]:
		_box(Vector3(0.03, radius * 1.5, 0.01), Vector3(0.0, 0.0, side * (width * 0.5 + 0.002)), Color(0.9, 0.9, 0.9), spin)
	spinners.append(spin)
	wheel_radius.append(radius)
	if steered:
		front_pivots.append(pivot)


## Blender kart (assets/kart.glb) when present, else the box model. Wheels are re-parented under a steer pivot
## and a spin node so _pose_kart drives them the same way for both models.
func _build_kart() -> void:
	var model: Node3D = Glb.scene(ASSETS + "kart.glb")
	if model == null:
		_build_box_kart()
		return
	var wb := kart.wheelbase
	var fx := wb * kart.rear_weight_share
	var rx := -wb * (1.0 - kart.rear_weight_share)
	model.position.x = (fx + rx) * 0.5          # model origin is mid-wheelbase, kart_node origin is the CG
	kart_node.add_child(model)
	# Bodywork livery is vertex-painted in Blender: make sure those materials read the vertex colours.
	for mi in Glb._all_meshes(model):
		for si in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(si) as BaseMaterial3D
			if m and (m.resource_name.begins_with("Livery") or m.resource_name.begins_with("Tree")):
				m.vertex_color_use_as_albedo = true
				m.albedo_color = Color.WHITE
			elif m and m.resource_name.begins_with("Paint") and m.albedo_texture != null:
				# Livery image texture (A3): make sure it has mipmaps and is sampled anisotropically.
				var img := m.albedo_texture.get_image()
				if img != null:
					if img.is_compressed():
						img.decompress()
					if not img.has_mipmaps():
						img.generate_mipmaps()
					m.albedo_texture = ImageTexture.create_from_image(img)
				m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	for wn in ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]:
		var w := model.find_child(wn, true, false) as Node3D
		if w == null:
			continue
		var pivot := Node3D.new()
		pivot.name = wn + "_pivot"
		pivot.transform = w.transform
		w.get_parent().add_child(pivot)
		var spin := Node3D.new()
		pivot.add_child(spin)
		w.get_parent().remove_child(w)
		spin.add_child(w)
		w.transform = Transform3D.IDENTITY
		spinners.append(spin)
		wheel_radius.append(0.1275 if wn.begins_with("Wheel_F") else 0.14)
		if wn.begins_with("Wheel_F"):
			front_pivots.append(pivot)
	steering_wheel = model.find_child("SteeringWheel", true, false) as Node3D
	if steering_wheel:
		steering_rest = steering_wheel.transform.basis
	for hn in ["Helmet", "Driver_Torso"]:
		var h := model.find_child(hn, true, false) as Node3D
		if h:
			hidden_in_pov.append(h)
			if hn == "Helmet":
				helmet_node = h
	var dr := DriverRig.new()
	if dr.setup(model, steering_wheel):
		rig = dr
	pov_eye = Vector3(model.position.x - 0.20, 0.72, 0.0)   # just behind the visor
	var eye := model.find_child("EyePoint", true, false) as Node3D
	if eye:
		pov_eye = model.position + eye.position             # exported from Blender (build_driver.py)


func _build_box_kart() -> void:
	# Model origin = centre of gravity, facing +x. Front axle 0.55*wheelbase ahead, rear axle 0.45*wheelbase behind.
	var wb := kart.wheelbase
	var fx := wb * kart.rear_weight_share
	var rx := -wb * (1.0 - kart.rear_weight_share)
	var red := Color(0.85, 0.1, 0.08)
	_box(Vector3(1.55, 0.06, 0.62), Vector3(0.0, 0.14, 0.0), red, kart_node)          # floor pan
	_box(Vector3(0.5, 0.07, 0.5), Vector3(fx + 0.12, 0.17, 0.0), red, kart_node)      # nose cone
	_box(Vector3(0.12, 0.1, 1.0), Vector3(fx + 0.38, 0.16, 0.0), Color(0.1, 0.1, 0.1), kart_node)  # front bumper
	_box(Vector3(0.9, 0.12, 0.14), Vector3(0.0, 0.18, 0.5), red, kart_node)           # side pods
	_box(Vector3(0.9, 0.12, 0.14), Vector3(0.0, 0.18, -0.5), red, kart_node)
	_box(Vector3(0.12, 0.12, 1.1), Vector3(rx - 0.45, 0.2, 0.0), Color(0.1, 0.1, 0.1), kart_node)  # rear bumper
	_box(Vector3(0.1, 0.22, 0.34), Vector3(-0.38, 0.32, 0.0), Color(0.15, 0.15, 0.15), kart_node)  # seat back
	hidden_in_pov.append(_box(Vector3(0.22, 0.36, 0.34), Vector3(-0.2, 0.44, 0.0), Color(0.1, 0.25, 0.6), kart_node))     # driver torso
	var helmet := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.15
	sm.height = 0.3
	helmet.mesh = sm
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(0.95, 0.85, 0.1)
	helmet.material_override = hmat
	helmet.position = Vector3(-0.2, 0.74, 0.0)
	kart_node.add_child(helmet)
	hidden_in_pov.append(helmet)
	_box(Vector3(0.03, 0.03, 0.28), Vector3(0.28, 0.5, 0.0), Color(0.1, 0.1, 0.1), kart_node)  # steering wheel
	_box(Vector3(0.04, 0.14, 0.28), Vector3(fx + 0.22, 0.28, 0.0), Color(0.95, 0.95, 0.95), kart_node)  # front number plate
	_box(Vector3(0.28, 0.05, 0.05), Vector3(fx + 0.12, 0.25, 0.0), Color(0.5, 0.5, 0.52), kart_node)  # nose bar
	_box(Vector3(0.3, 0.26, 0.3), Vector3(rx + 0.35, 0.33, 0.0), Color(0.55, 0.56, 0.6), kart_node)  # engine
	_box(Vector3(0.5, 0.08, 0.12), Vector3(0.0, 0.26, 0.5), red, kart_node)  # upper side pod
	_box(Vector3(0.5, 0.08, 0.12), Vector3(0.0, 0.26, -0.5), red, kart_node)
	# Wheels: front 10x4.5, rear 11x7.1 inch tyres (about); the rear axle is wider.
	_wheel(kart_node, Vector3(fx, 0.125, 0.56), 0.125, 0.115, true)
	_wheel(kart_node, Vector3(fx, 0.125, -0.56), 0.125, 0.115, true)
	_wheel(kart_node, Vector3(rx, 0.14, 0.62), 0.14, 0.18, false)
	_wheel(kart_node, Vector3(rx, 0.14, -0.62), 0.14, 0.18, false)
	_box(Vector3(0.05, 0.05, 1.2), Vector3(rx, 0.14, 0.0), Color(0.5, 0.5, 0.5), kart_node)  # rear axle


## M0a: five soft decals (one per tyre, one under the body). Decals follow kerbs and run-off bumps,
## and the kart's meshes are moved to CS_LAYER so the decals skip them.
func _build_contact_shadows() -> void:
	if not CONTACT_SHADOWS:
		return
	for mi in _meshes_under(kart_node):
		mi.layers = CS_LAYER
	var tex := _blob_texture()
	var wb := kart.wheelbase
	var fx := wb * kart.rear_weight_share
	var rx := -wb * (1.0 - kart.rear_weight_share)
	# [kart-local x, z, length (x), width (z), alpha]
	var spots := [
		[fx, 0.56, 0.36, 0.22, CS_TYRE_ALPHA], [fx, -0.56, 0.36, 0.22, CS_TYRE_ALPHA],
		[rx, 0.62, 0.42, 0.32, CS_TYRE_ALPHA], [rx, -0.62, 0.42, 0.32, CS_TYRE_ALPHA],
		[(fx + rx) * 0.5, 0.0, wb + 0.5, 1.25, CS_BODY_ALPHA]]
	for sp in spots:
		var d := Decal.new()
		d.texture_albedo = tex
		d.size = Vector3(sp[2], 0.5, sp[3])
		d.position = Vector3(sp[0], 0.1, sp[1])
		d.cull_mask = 0xFFFFF & ~CS_LAYER
		d.albedo_mix = 1.0
		d.normal_fade = 0.5                 # nothing on walls or the tyre stacks' sides
		d.upper_fade = 0.15
		d.lower_fade = 0.3
		d.modulate = Color(1, 1, 1, sp[4])
		d.distance_fade_enabled = true
		d.distance_fade_begin = 60.0
		d.distance_fade_length = 20.0
		cs_root.add_child(d)
		cs_decals.append([d, sp[4]])
	add_child(cs_root)


func _meshes_under(n: Node) -> Array:
	var out := []
	for c in n.get_children():
		if c is VisualInstance3D:
			out.append(c)
		out.append_array(_meshes_under(c))
	return out


## Soft radial blob: black, alpha falling off smoothly to zero at the edge.
func _blob_texture() -> Texture2D:
	var n := 64
	var img := Image.create(n, n, true, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var u := (x + 0.5) / n * 2.0 - 1.0
			var v := (y + 0.5) / n * 2.0 - 1.0
			var r := clampf(sqrt(u * u + v * v), 0.0, 1.0)
			var a := pow(1.0 - r * r, 2.0)
			img.set_pixel(x, y, Color(0, 0, 0, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _update_contact_shadows() -> void:
	if cs_decals.is_empty():
		return
	cs_root.position = Vector3(kart.position.x, session.ground_y, kart.position.y)
	cs_root.rotation = Vector3(0.0, -kart.heading, 0.0)
	var lift: float = max(session.hop_lift, 0.0)
	var f := exp(-lift / CS_FADE_LIFT)
	var arcade := style == 1
	for e in cs_decals:
		(e[0] as Decal).modulate.a = e[1] * f * (0.8 if arcade else 1.0)


func _pose_kart(delta: float) -> void:
	var fwd := Vector2.from_angle(kart.heading)
	var vf := kart.velocity.dot(fwd)
	var a_lat := kart.yaw_rate * kart.speed
	var k := 1.0 - exp(-10.0 * delta) if delta > 0.0 else 1.0
	pitch = lerpf(pitch, clampf(kart.ax_body * 0.0015, -0.025, 0.025) + atan(kart.ground_grad.dot(fwd)), k)   # + the slope under the nose
	roll = lerpf(roll, clampf(-a_lat * 0.0012, -0.02, 0.02), k)
	# Kerb hops (C10): the kart rises and tilts with the wheels that are up (rotation about +x lifts the left side, so the sign flips).
	kart_node.position = Vector3(kart.position.x, session.ground_y + session.hop_lift, kart.position.y)
	kart_node.rotation = Vector3(roll - session.hop_roll, -kart.heading, pitch)
	# Solid axle (physics): the inner rear wheel comes up in quick corners. spinners 2 and 3 are the rear wheels.
	for i in [2, 3]:
		if i < spinners.size():
			var piv := spinners[i].get_parent() as Node3D
			if piv:
				if not piv.has_meta("rest_y"):
					piv.set_meta("rest_y", piv.position.y)
				var up := 0.0
				if signf(piv.position.z) == kart.inner_lift_side:
					up = kart.inner_lift * 0.035
				piv.position.y = float(piv.get_meta("rest_y")) + up
	for p in front_pivots:
		p.rotation.y = -kart.steer
	if steering_wheel:
		steering_wheel.transform.basis = steering_rest * Basis(Vector3.UP, -kart.steer * STEER_RATIO)
	if rig:
		rig.update(delta, kart, steering_wheel)
	for i in spinners.size():
		spinners[i].rotation.z -= vf / wheel_radius[i] * delta
	_update_contact_shadows()


## Critically damped spring towards goal, set by half-life (Holden's damper). Returns [x, v].
func _spring(x: float, v: float, goal: float, halflife: float, dt: float) -> Array:
	var y := 2.0 * 0.6931472 / maxf(halflife, 1e-4)
	var j0 := x - goal
	var j1 := v + j0 * y
	var e := exp(-y * dt)
	return [e * (j0 + j1 * dt) + goal, e * (v - j1 * y * dt)]


func _spring3(x: Vector3, v: Vector3, goal: Vector3, h_xz: float, h_y: float, dt: float) -> Array:
	var ax := _spring(x.x, v.x, goal.x, h_xz, dt)
	var ay := _spring(x.y, v.y, goal.y, h_y, dt)
	var az := _spring(x.z, v.z, goal.z, h_xz, dt)
	return [Vector3(ax[0], ay[0], az[0]), Vector3(ax[1], ay[1], az[1])]


## M0c chase camera: springs on yaw, position and aim point, look-ahead along the velocity, FOV widening with speed.
func _update_chase(delta: float, snap: bool) -> void:
	var arc := style == 1
	var kp := Vector3(kart.position.x, session.ground_y, kart.position.y)
	var vel3 := Vector3(kart.velocity.x, 0.0, kart.velocity.y)
	var fx := CAM_EFFECTS and not snap and delta > 0.0
	if not chase_ready or not fx:
		if not chase_ready or snap:
			chase_heading = kart.heading
			cam_yaw_vel = 0.0
			cam_vel = Vector3.ZERO
			cam_look_vel = Vector3.ZERO
		chase_ready = true
	if fx:
		var goal_h := chase_heading + angle_difference(chase_heading, kart.heading)
		var r := _spring(chase_heading, cam_yaw_vel, goal_h, CAM_YAW_HALFLIFE, delta)
		chase_heading = r[0]
		cam_yaw_vel = r[1]
	else:
		chase_heading = kart.heading
	var dir := Vector3(cos(chase_heading), 0.0, sin(chase_heading))
	var want := kp - dir * (1.8 if arc else 2.3) + Vector3.UP * (0.72 if arc else 1.0)
	var look_goal := kp + dir * 3.0 + Vector3.UP * (0.25 if arc else 0.3)
	if CAM_EFFECTS:
		look_goal += vel3 * CAM_LOOK_AHEAD * 0.5   # half the look-ahead goes into the aim, so the kart stays in frame
	if fx:
		var p := _spring3(cam.position, cam_vel, want, CAM_POS_HALFLIFE, CAM_HEIGHT_HALFLIFE, delta)
		cam.position = p[0]
		cam_vel = p[1]
		var l := _spring3(cam_look, cam_look_vel, look_goal, CAM_POS_HALFLIFE, CAM_HEIGHT_HALFLIFE, delta)
		cam_look = l[0]
		cam_look_vel = l[1]
	else:
		cam.position = want
		cam_look = look_goal
	cam.look_at(cam_look, Vector3.UP)
	var base := (88.0 if arc else CAM_FOV_BASE)
	var fov_goal := base + (CAM_FOV_KICK * clampf(kart.speed / CAM_FOV_SPEED, 0.0, 1.0) if CAM_EFFECTS else 0.0)
	cam_fov = fov_goal if not fx else lerpf(cam_fov, fov_goal, 1.0 - exp(-3.0 * delta))
	cam.fov = cam_fov
	if arc:
		cam.rotate_object_local(Vector3.FORWARD, clampf(angle_difference(kart.heading, chase_heading) * 1.4, -0.28, 0.28))   # leans into corners


func _update_camera(delta: float, snap := false) -> void:
	cam.fov = 88.0 if (style == 1 and cam_mode == 0) else 80.0
	cam.near = 0.05
	# Kerb strikes, wall hits and rough surfaces shake the picture (frustum offset, so it does not feed the chase smoothing).
	var shake_amt := (session.shake * 0.08 + session.rumble * 0.02) if CAM_EFFECTS else 0.0
	if shake_amt > 0.0005:
		cam.h_offset = randf_range(-1.0, 1.0) * shake_amt
		cam.v_offset = randf_range(-1.0, 1.0) * shake_amt
	else:
		cam.h_offset = 0.0
		cam.v_offset = 0.0
	var pov := cam_mode == 2
	# Sense of speed: a constant fine engine and road buzz on the picture (stronger when the kart is fast and on the
	# throttle, and strongest in the onboard views where the camera is bolted to the kart), as in the GoPro footage.
	if CAM_EFFECTS:
		var sp := clampf(kart.speed / 26.0, 0.0, 1.0)
		var buzz_k := 0.0028 if cam_mode != 0 else 0.0011
		var buzz := buzz_k * (0.25 + 0.75 * sp) * (0.55 + 0.45 * clampf(session.in_throttle, 0.0, 1.0)) * (1.0 if kart.speed > 0.8 else 0.5)
		var t := Time.get_ticks_msec() * 0.001
		cam.h_offset += buzz * (sin(t * 91.0) * 0.6 + sin(t * 57.3 + 1.7) * 0.4)
		cam.v_offset += buzz * (sin(t * 83.0 + 0.6) * 0.6 + sin(t * 131.0) * 0.4)
		if speed_vignette:
			var vig := clampf((kart.speed - 6.0) / 22.0, 0.0, 1.0)
			(speed_vignette.material as ShaderMaterial).set_shader_parameter("amount", vig * 0.30 if style == 0 else 0.0)
			(speed_vignette.material as ShaderMaterial).set_shader_parameter("grain", 0.055 if style == 0 else 0.0)   # faint film grain, like the action-camera footage
	for n in hidden_in_pov:
		n.visible = not pov
	if cam_mode == 0:
		_update_chase(delta, snap)
		return
	# Camera fixed to the kart (in kart-local coordinates, model faces +x). Eye positions:
	# behind head just behind the helmet, driver view at the eyes, nose ahead of the front axle.
	var local := Vector3(-1.05, 1.0, 0.0)
	var tilt := -0.12
	if cam_mode == 2:
		local = pov_eye
		tilt = -0.22   # looks down far enough to see the boots on the pedals (driver-model pass)
	elif cam_mode == 3:
		local = Vector3(kart.wheelbase * kart.rear_weight_share - 0.05, 0.64, 0.0)
		tilt = -0.25
	var basis := Basis(Vector3.UP, -PI * 0.5) * Basis(Vector3.RIGHT, tilt)
	cam.global_transform = kart_node.global_transform * Transform3D(basis, local)


# ---------------------------------------------------------------- loop

func _unhandled_key_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k and k.pressed and not k.echo and k.physical_keycode == KEY_M and engine_sound:
		engine_sound.muted = not engine_sound.muted
		engine_sound.player.stream_paused = engine_sound.muted
		menu_set_mute(engine_sound.muted)
	if k and k.pressed and not k.echo and k.physical_keycode == KEY_F6:
		_set_style(1 - style)
	if k and k.pressed and not k.echo and k.physical_keycode == KEY_F7:
		quality = (quality + 1) % 3
		_apply_quality()
	if k and k.pressed and not k.echo and k.physical_keycode == KEY_F12:
		_save_screenshot()


func _exit_tree() -> void:
	for t in prop_templates.values():
		if t:
			t.free()
	prop_templates.clear()


func _physics_process(delta: float) -> void:
	if track.points.is_empty() or (replay != null and replay.active):
		return
	if Input.is_action_just_pressed("switch_view"):
		get_tree().change_scene_to_file("res://scenes/main.tscn")
		return
	if Input.is_action_just_pressed("camera"):
		cam_mode = (cam_mode + 1) % CAM_NAMES.size()
		chase_ready = false
	if Input.is_action_just_pressed("reset"):
		_clear_finish()
		session.reset()
		_start_lights_sequence()
	if Input.is_action_just_pressed("preset"):
		session.cycle_preset()
		if style == 1 or _style_touched:
			Style.apply_handling(kart, style == 1)   # re-apply the arcade modifiers on top of the new preset
		if session.field != null:
			session.field.replan()
	if Input.is_action_just_pressed("next_track"):
		session.next_track()
		if replay != null:
			replay.clear()
		_build_track()
		ai_vis.sync()
		chase_ready = false
	if Input.is_action_just_pressed("arena"):
		session.toggle_arena()
		_apply_arena()
		chase_ready = false
	session.step_input(delta)   # keyboard + gamepad/wheel (C1)
	if replay != null:
		replay.record()


func _process(delta: float) -> void:
	if track.points.is_empty():
		return
	var in_replay: bool = replay != null and replay.active
	if in_replay:
		replay.update(delta)   # writes the recorded states into the karts and aims the camera
	_pose_kart(delta)
	if not in_replay:
		_update_camera(delta)
	_update_start_lights(delta)
	if engine_sound:
		engine_sound.update(kart, "chase" if cam_mode == 0 else "onboard")
	if tyre_sound:
		tyre_sound.update(session, "chase" if cam_mode == 0 else "onboard")
	if ambient_sound:
		ambient_sound.update(kart, "chase" if cam_mode == 0 else "onboard")
	if kart_fx:
		kart_fx.update(kart, session.surface_id if not in_replay else 0, kart_node)
	ai_vis.update(delta)
	if weather_fx != null:
		weather_fx.update(delta)
	hud_acc += delta
	if hud_acc >= 0.1:   # the debug text is rebuilt 10 times a second, not every frame
		hud_acc = 0.0
		if session.field != null:
			race_hud.laps_total = session.race_laps
			race_hud.set_rows(session.field.standings(), style == 1)
		_check_finish()
		hud.text = session.hud_text("C camera (%s)  F1 handling  F2 arena  F3 track  F4 2D view  R reset  M mute  F6 style  F7 quality" % CAM_NAMES[cam_mode]) + "\nstyle: %s   quality: %s" % [Style.NAMES[style], ["full", "balanced", "light"][quality]]
		_update_arcade_hud(0.1)


# ---------------------------------------------------------------- menu, track map and saved settings
# Everything the menu needs is here, in one block (the menu itself is scripts/game_menu.gd).

var menu                      # GameMenu
var weather_fx: Node3D        # WeatherFX
var ai_vis: Node3D            # AIVisuals: the opponent karts
var race_hud: Control         # RaceHud: standings
var penalty_hud: Control      # PenaltyHud: flags, warnings, penalties (reads session.control)
var results_ui: Control       # ResultsScreen: chequered flag and results
var season_flow = SeasonFlow.new()   # Season mode: next session setup, result recording (scripts/season_flow.gd)
var _auto_finish := false     # the AI is rolling the player's kart round after the flag
var driver_hud: Control      # DriverHud: speed, lap times, controls hint
var speed_vignette: ColorRect # edge darkening that grows with speed
var replay: Control            # Replay: records the race and plays it back with cinematic cameras
var track_map: Control        # TrackMap; other code adds AI / ghost markers with track_map.set_marker(...)


func _build_game_ui() -> void:
	GameSettings.load_file()
	var fresh_launch: bool = get_tree().current_scene == self and not GameSettings.launched
	if fresh_launch:
		_apply_saved_settings()
	var svl := CanvasLayer.new()   # soft darkening at the edges that grows with speed (photoreal only): the world feels like it is rushing past
	svl.layer = 1
	speed_vignette = ColorRect.new()
	speed_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	speed_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var svs := Shader.new()
	svs.code = "shader_type canvas_item;\nuniform float amount = 0.0;\nuniform float grain = 0.0;\nvoid fragment() {\n\tvec2 uv = UV - 0.5;\n\tfloat v = smoothstep(0.28, 0.85, length(uv * vec2(1.0, 0.8)));\n\tfloat n = fract(sin(dot(floor(UV * vec2(1280.0, 720.0)) + fract(TIME) * 61.0, vec2(12.9898, 78.233))) * 43758.5453);\n\tfloat ga = abs(n - 0.5) * grain;\n\tfloat a = v * amount + ga * (1.0 - v * amount);\n\tvec3 col = (vec3(0.02, 0.025, 0.035) * v * amount + vec3(step(0.5, n)) * ga * (1.0 - v * amount)) / max(a, 0.0001);\n\tCOLOR = vec4(col, a);\n}\n"
	var svm := ShaderMaterial.new()
	svm.shader = svs
	speed_vignette.material = svm
	svl.add_child(speed_vignette)
	add_child(svl)
	var ml := CanvasLayer.new()
	ml.layer = 3
	driver_hud = DriverHud.new()
	driver_hud.game = self
	ml.add_child(driver_hud)
	track_map = TrackMap.new()
	track_map.game = self
	track_map.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	track_map.offset_left = -270.0
	track_map.offset_top = -270.0
	track_map.offset_right = -20.0
	track_map.offset_bottom = -20.0
	ml.add_child(track_map)
	penalty_hud = PenaltyHud.new()
	penalty_hud.session = session
	ml.add_child(penalty_hud)
	race_hud = RaceHud.new()
	race_hud.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	race_hud.offset_left = -250.0
	race_hud.offset_right = -16.0
	race_hud.offset_top = 14.0
	race_hud.offset_bottom = 340.0
	race_hud.visible = false
	ml.add_child(race_hud)
	results_ui = ResultsScreen.new()
	results_ui.game = self
	results_ui.restart_pressed.connect(func(): menu_restart())
	results_ui.menu_pressed.connect(func(): menu._on_main_menu())
	results_ui.continue_pressed.connect(func():
		season_flow.record_current(session)
		menu._on_main_menu()
		menu._goto("season"))
	results_ui.replay_at.connect(func(t: float): if replay != null and replay.can_replay(): replay.begin("results", maxf(0.0, t - 5.0)))
	results_ui.replay_pressed.connect(func(): if replay != null and replay.can_replay(): replay.begin("results"))
	ml.add_child(results_ui)
	add_child(ml)
	var rl := CanvasLayer.new()   # above the HUD, below the menu (layer 20)
	rl.layer = 4
	replay = Replay.new()
	session.replay_seconds = replay.seconds
	replay.game = self
	rl.add_child(replay)
	add_child(rl)
	weather_fx = WeatherFX.new()
	weather_fx.game = self
	add_child(weather_fx)
	ah_mini.visible = false   # the map replaces the old arcade-only minimap
	menu = GameMenu.new()
	menu.game = self
	add_child(menu)
	menu_apply_hud()
	if fresh_launch:
		var sv: Dictionary = GameSettings.values
		session.penalty_mode = clampi(int(sv["penalties"]), 0, 2)
		session.weather_mode = clampi(int(sv["weather"]), 0, 3)
		session.sky_choice = clampi(int(sv["sky"]), 0, 3)
		session.tyre_choice = clampi(int(sv["tyres"]), 0, 2)
		session.race_laps = DriveSession.RACE_LAP_CHOICES[clampi(int(sv["race_laps"]), 0, DriveSession.RACE_LAP_CHOICES.size() - 1)]
		if int(sv["ai_count"]) > 0:
			menu_set_field(int(sv["ai_count"]), int(sv["ai_level"]), int(sv["ai_start"]))
		GameSettings.launched = true
		menu.open("main")


func _apply_saved_settings() -> void:
	var v: Dictionary = GameSettings.values
	var ti := int(v["track"])
	if ti > 0 and ti < DriveSession.TRACK_PATHS.size():
		menu_select_track(ti)
	if DriveSession.PRESETS.has(v["preset"]):
		menu_set_preset(v["preset"])
	if str(v["kart"]) != "auto" and KartProfiles.PROFILES.has(str(v["kart"])):
		menu_set_kart(str(v["kart"]))
	if int(v["style"]) != style:
		_set_style(int(v["style"]))
	quality = int(v["quality"])
	_apply_quality()
	cam_mode = clampi(int(v["camera"]), 0, CAM_NAMES.size() - 1)
	menu_set_mute(bool(v["muted"]))
	menu_apply_mix()
	GameSettings.apply_system(get_tree())



func menu_apply_hud() -> void:
	var in_menu: bool = (menu != null and menu.visible) or (replay != null and replay.active)   # the replay hides the HUD like a menu does
	hud.visible = bool(GameSettings.values["telemetry"]) and not in_menu
	track_map.visible = bool(GameSettings.values["map"]) and not in_menu
	if driver_hud != null:
		driver_hud.visible = not in_menu
	if penalty_hud != null:
		penalty_hud.visible = not in_menu
	race_hud.visible = session.field != null and not in_menu
	if results_ui != null:
		results_ui.modulate.a = 0.0 if in_menu else 1.0


func menu_select_track(i: int) -> void:
	if replay != null:
		replay.clear()
	if not session.load_track(i):
		return
	_build_track()
	ai_vis.sync()
	_field_visible()
	chase_ready = false
	_pose_kart(0.0)
	_update_camera(0.0, true)


func menu_set_kart(choice: String) -> void:
	session.set_kart_choice(choice)
	if style == 1 or _style_touched:
		Style.apply_handling(kart, style == 1)
	chase_ready = false
	_pose_kart(0.0)
	_update_camera(0.0, true)


func menu_set_preset(name: String) -> void:
	session.kart.apply_preset(name)
	if style == 1 or _style_touched:
		Style.apply_handling(kart, style == 1)
	if session.ai_enabled and session.ai_line != null:
		session.ai_line.build_plan(kart, session.ai_pace)
	if session.field != null:
		session.field.replan()


## Opponents from the menu: count 0..11, difficulty 0..3, start position 0..2. Puts everyone on the grid and starts the lights.
func menu_set_field(count: int, level: int, start: int) -> void:
	session.arcade_handling = style == 1
	session.set_field(count, level, start)
	ai_vis.sync()
	_field_visible()
	_start_lights_sequence()
	chase_ready = false
	_pose_kart(0.0)
	_update_camera(0.0, true)


func _field_visible() -> void:
	if race_hud == null:
		return
	race_hud.visible = session.field != null and not (menu != null and menu.visible)


func menu_set_camera(i: int) -> void:
	cam_mode = clampi(i, 0, CAM_NAMES.size() - 1)
	chase_ready = false


## Applies the three sound-mix sliders (engine, tyres and surfaces, wind and drivetrain). The synths have their own base levels,
## so the slider only scales them: 10 = as designed.
func menu_apply_mix() -> void:
	var v: Dictionary = GameSettings.values
	if engine_sound:
		engine_sound.volume = 0.5 * float(v["vol_engine"]) / 10.0
	if tyre_sound:
		tyre_sound.volume = 0.5 * float(v["vol_tyres"]) / 10.0
	if ambient_sound:
		ambient_sound.volume = float(v["vol_wind"]) / 10.0


func menu_set_mute(muted: bool) -> void:
	for snd in [engine_sound, tyre_sound, ambient_sound]:
		if snd:
			snd.muted = muted
			snd.player.stream_paused = muted


func menu_start_race() -> void:
	_clear_finish()
	session.reset()
	_start_lights_sequence()


func menu_restart() -> void:
	_clear_finish()
	session.reset()
	_start_lights_sequence()


## Race length from the menu: index into DriveSession.RACE_LAP_CHOICES. Restarts the race.
func menu_set_penalties(i: int) -> void:
	session.penalty_mode = clampi(i, 0, 2)
	menu_restart()


## Weather, sky and tyre choice from the Setup menu (Weather.MODE_NAMES / SKY_NAMES / TYRE_NAMES). Restarts the race.
func menu_set_weather(mode: int, sky: int, tyres: int) -> void:
	session.weather_mode = clampi(mode, 0, 3)
	session.sky_choice = clampi(sky, 0, 3)
	session.tyre_choice = clampi(tyres, 0, 2)
	menu_restart()


func menu_set_race(i: int) -> void:
	session.race_laps = DriveSession.RACE_LAP_CHOICES[clampi(i, 0, DriveSession.RACE_LAP_CHOICES.size() - 1)]
	menu_restart()


func _clear_finish() -> void:
	if results_ui != null:
		results_ui.hide_all()
	if _auto_finish:
		session.set_ai(false)
		_auto_finish = false


## Chequered flag: when the player finishes, the flag banner shows, the AI rolls the kart on, then the results appear.
func _check_finish() -> void:
	if results_ui == null or session.race_laps <= 0:
		return
	if session.player_finish >= 0.0 and results_ui.state == "hidden":
		var pos := 1
		for r in session.results():
			if r["player"]:
				pos = r["pos"]
		results_ui.show_flag(pos, style == 1)
		if not session.ai_enabled and not session.arena:
			_auto_finish = session.set_ai(true)
	if results_ui.state == "panel":
		var rr: Array = session.results()
		results_ui.season_info = season_flow.results_info(rr)
		results_ui.refresh(rr, style == 1)


## Called when the menu closes and the race carries on.
func menu_closed() -> void:
	chase_ready = false
	_pose_kart(0.0)
	_update_camera(0.0, true)


## Per-tree colour variation (multiplies the baked leaf colour): darker or lighter, a few going yellow or brown so a
## tree line stops looking like copies of four models.
func _tree_tint(rng: RandomNumberGenerator) -> Color:
	var v := rng.randf_range(0.78, 1.14)
	var r := rng.randf()
	if r < 0.14:
		return Color(v * 1.18, v * 1.04, v * 0.70)     # yellowing
	if r < 0.20:
		return Color(v * 1.30, v * 0.92, v * 0.62)     # autumn brown
	return Color(v * rng.randf_range(0.92, 1.06) * 0.90, v * 0.88, v * rng.randf_range(0.88, 1.05) * 0.84)   # a little duller and darker than the cartoon green: the real circuits are open airfields with sparse, drab trees


## A plain shed with some life on it: roof edge, vertical cladding ribs, a window band or roller doors on the face that
## looks at the track (-z), a plinth and roof units. kind 1 = workshop (roller doors), 2 = hall (window band).
## base is the ground-level centre of the footprint.
func _dress_building(base: Vector3, size: Vector3, col: Color, kind: int) -> void:
	var h := size.y
	var fz := base.z - size.z * 0.5            # the front face
	_box(size, base + Vector3(0.0, h * 0.5, 0.0), col, track_root)
	_box(Vector3(size.x + 0.8, 0.5, size.z + 0.8), base + Vector3(0.0, h + 0.25, 0.0), col.darkened(0.45), track_root)   # roof edge
	_box(Vector3(size.x + 0.2, 0.9, size.z + 0.2), base + Vector3(0.0, 0.45, 0.0), col.darkened(0.35), track_root)       # plinth
	var rib_col := col.darkened(0.14)
	var n := int(size.x / 2.5)
	for i in n:
		var x := base.x - size.x * 0.5 + (float(i) + 0.5) * size.x / float(n)
		_box(Vector3(0.12, h - 1.4, 0.1), Vector3(x, h * 0.5 + 0.2, fz - 0.04), rib_col, track_root)
	if kind == 2:
		var glass := Color(0.10, 0.17, 0.24)
		_box(Vector3(size.x * 0.86, h * 0.16, 0.12), Vector3(base.x, h * 0.66, fz - 0.07), glass, track_root)
		_box(Vector3(size.x * 0.86, h * 0.16, 0.12), Vector3(base.x, h * 0.40, fz - 0.07), glass, track_root)
		_box(Vector3(size.x * 0.30, 3.2, 0.2), Vector3(base.x - size.x * 0.3, 2.2, fz - 0.1), Color(0.62, 0.02, 0.04), track_root)   # red entrance
	else:
		var door := Color(0.26, 0.30, 0.34)
		var nd := 3
		for i in nd:
			var x := base.x - size.x * 0.5 + (float(i) + 0.5) * size.x / float(nd)
			_box(Vector3(size.x / float(nd) * 0.62, h * 0.62, 0.14), Vector3(x, h * 0.34 + 0.6, fz - 0.08), door, track_root)
			_box(Vector3(size.x / float(nd) * 0.66, 0.18, 0.18), Vector3(x, h * 0.65 + 0.7, fz - 0.1), col.darkened(0.5), track_root)
	# roof units: a couple of extract boxes and a flue
	var rc := col.lightened(0.05)
	_box(Vector3(3.2, 1.3, 2.2), base + Vector3(-size.x * 0.22, h + 0.65, -size.z * 0.1), rc, track_root)
	_box(Vector3(2.4, 1.0, 2.0), base + Vector3(size.x * 0.18, h + 0.5, size.z * 0.12), rc, track_root)
	_box(Vector3(0.35, 2.2, 0.35), base + Vector3(size.x * 0.05, h + 1.1, -size.z * 0.2), Color(0.38, 0.38, 0.40), track_root)


## F12: saves the current picture (at the window's resolution, so a 1920x1080 window gives a 1080p still) to
## Pictures/KartGame if that folder exists, else the game's user folder.
func _save_screenshot() -> void:
	var img := get_viewport().get_texture().get_image()
	var dir := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	dir = dir.path_join("KartGame") if dir != "" else "user://screenshots"
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := dir.path_join("kartgame_%s_%dx%d.png" % [stamp, img.get_width(), img.get_height()])
	if img.save_png(path) == OK:
		print("Screenshot saved: ", path)

class_name IndoorVenue
extends RefCounted
## Indoor circuits (TeamSport and similar): a warehouse shell around the track in place of terrain, sky, trees and
## scenery. Track JSON: "environment": "indoor" and a small "wall_offset" (barrier distance beyond the tarmac edge, m).
## build() returns the Node3D holding the building; apply_env() switches the lighting between indoor and outdoor.

const WALL_HEIGHT := 7.5
const MARGIN := 7.0   # building wall beyond the barriers, m


static func is_indoor(track: TrackData) -> bool:
	return track != null and track.environment == "indoor"


static func _mat(col: Color, rough := 0.9, emit := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if emit > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emit
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material, shadow := true) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


static func build(track: TrackData) -> Node3D:
	var root := Node3D.new()
	root.name = "IndoorVenue"
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p in track.points:
		lo = Vector2(minf(lo.x, p.x), minf(lo.y, p.y))
		hi = Vector2(maxf(hi.x, p.x), maxf(hi.y, p.y))
	var pad := track.width * 0.5 + track.wall_offset + MARGIN
	lo -= Vector2(pad, pad)
	hi += Vector2(pad, pad)
	var size := hi - lo
	var c := (lo + hi) * 0.5
	var floor_mat := _mat(Color(0.20, 0.20, 0.21), 0.55)     # sealed concrete
	var wall_mat := _mat(Color(0.42, 0.43, 0.45), 0.95)      # painted cladding
	var roof_mat := _mat(Color(0.30, 0.31, 0.33), 0.95)
	var beam_mat := _mat(Color(0.12, 0.12, 0.13), 0.7)
	_box(root, Vector3(size.x + 2.0, 0.4, size.y + 2.0), Vector3(c.x, -0.23, c.y), floor_mat, false)
	_box(root, Vector3(size.x, WALL_HEIGHT, 0.4), Vector3(c.x, WALL_HEIGHT * 0.5, lo.y), wall_mat)
	_box(root, Vector3(size.x, WALL_HEIGHT, 0.4), Vector3(c.x, WALL_HEIGHT * 0.5, hi.y), wall_mat)
	_box(root, Vector3(0.4, WALL_HEIGHT, size.y), Vector3(lo.x, WALL_HEIGHT * 0.5, c.y), wall_mat)
	_box(root, Vector3(0.4, WALL_HEIGHT, size.y), Vector3(hi.x, WALL_HEIGHT * 0.5, c.y), wall_mat)
	_box(root, Vector3(size.x + 1.0, 0.3, size.y + 1.0), Vector3(c.x, WALL_HEIGHT + 0.15, c.y), roof_mat, false)   # no shadow: the roof must not block the "roof lights"
	# steel roof trusses and strip lights, every 6 m across the short side
	var x := lo.x + 3.0
	while x < hi.x:
		_box(root, Vector3(0.35, 0.5, size.y), Vector3(x, WALL_HEIGHT - 0.35, c.y), beam_mat, false)
		_box(root, Vector3(0.5, 0.08, size.y * 0.8), Vector3(x + 1.6, WALL_HEIGHT - 0.7, c.y), _mat(Color(1.0, 0.97, 0.9), 0.5, 1.2), false)
		x += 6.0
	return root


## Indoor: no sky, flat fill from the roof lights, no fog, the "sun" becomes the roof lights straight above.
## Outdoor: restores the sky, sky ambient and fog (the style code then sets its own values on top).
static func apply_env(env: Environment, sun: DirectionalLight3D, on: bool) -> void:
	if env == null:
		return
	if on:
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.08, 0.08, 0.09)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.72, 0.73, 0.78)
		env.ambient_light_energy = 0.8
		env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		env.fog_enabled = false
		if sun:
			sun.rotation_degrees = Vector3(-88.0, 20.0, 0.0)
			sun.light_color = Color(1.0, 0.97, 0.9)
			sun.light_energy = 1.3
			sun.shadow_blur = 3.0
	else:
		env.background_mode = Environment.BG_SKY
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		env.fog_enabled = true

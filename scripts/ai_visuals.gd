# Loaded with preload() (no class_name).
extends Node3D
## Draws the AI karts (session.field) in the 3D world: one model per kart in the livery colour, three levels of detail
## (the full kart, then the two lighter models) chosen by distance from the camera, wheels turning and steering, and the
## kart's engine voice. Also keeps the HUD track map's markers up to date.
## main3d owns one of these; call sync() after the field changes and update(delta) every rendered frame.

const Glb := preload("res://scripts/glb_loader.gd")
const GameSettingsRef := preload("res://scripts/game_settings.gd")
const KartVoice := preload("res://scripts/kart_voice.gd")
const DriverRig := preload("res://scripts/driver_rig.gd")
const MODELS := ["res://assets/kart.glb", "res://assets/kart_lod1.glb", "res://assets/kart_lod2.glb"]
const LOD_DIST := [28.0, 75.0]       # full model closer than 28 m, the middle one to 75 m, the light one beyond
const MAX_VOICES := 3              # engine voices run for the nearest karts only (each is synthesised in script)
const VOICE_RANGE := 90.0            # m
const WHEEL_R := [0.1275, 0.1275, 0.14, 0.14]

var game                              # main3d
var rigs: Array = []                  # one per AI kart: {kart, node, lods[3], spinners, fronts, voice, ...}
var _protos := [null, null, null]
var _paint := {}                      # colour index -> recoloured paint texture
var _mats := {}                       # "colour|lod|name" -> material


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE


func clear() -> void:
	for r in rigs:
		(r["node"] as Node).queue_free()
	rigs.clear()
	if game != null and game.track_map != null:
		for k in 12:
			game.track_map.remove_marker("ai%d" % k)


## Builds a model for each kart in the field (and removes the old ones).
func sync() -> void:
	clear()
	var f = game.session.field
	if f == null:
		return
	for i in 3:
		if _protos[i] == null:
			_protos[i] = Glb.scene(MODELS[i])
	for a in f.karts:
		rigs.append(_make_rig(a))


func _make_rig(a) -> Dictionary:
	var node := Node3D.new()
	add_child(node)
	var rig := {"ai": a, "node": node, "lods": [], "spin": [], "front": [], "lod": -1, "pitch": 0.0, "roll": 0.0, "vf": 0.0}
	var kart: KartPhysics = a.kart
	var fx := kart.wheelbase * kart.rear_weight_share
	var rx := -kart.wheelbase * (1.0 - kart.rear_weight_share)
	for li in 3:
		var proto: Node3D = _protos[li]
		if proto == null:
			continue
		var m := proto.duplicate() as Node3D
		m.position.x = (fx + rx) * 0.5
		_tint(m, a, li)
		node.add_child(m)
		m.visible = false
		rig["lods"].append(m)
		if li == 0:
			for wn in ["Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR"]:
				var w := m.find_child(wn, true, false) as Node3D
				if w == null:
					continue
				var pivot := Node3D.new()
				pivot.transform = w.transform
				w.get_parent().add_child(pivot)
				var spin := Node3D.new()
				pivot.add_child(spin)
				w.get_parent().remove_child(w)
				spin.add_child(w)
				w.transform = Transform3D.IDENTITY
				rig["spin"].append(spin)
				if wn.begins_with("Wheel_F"):
					rig["front"].append(pivot)
			# The driver of a close-up kart leans, looks into the corner and works the wheel and pedals too.
			var sw := m.find_child("SteeringWheel", true, false) as Node3D
			var dr := DriverRig.new()
			if sw != null and dr.setup(m, sw):
				rig["driver"] = dr
				rig["wheel"] = sw
				rig["wheel_rest"] = sw.transform.basis
	var v := KartVoice.new()
	add_child(v)
	rig["voice"] = v
	return rig


## Recolours the bodywork texture and the suit and helmet of one model.
func _tint(m: Node3D, a, li: int) -> void:
	for mi in Glb._all_meshes(m):
		for si in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(si) as BaseMaterial3D
			if base == null:
				continue
			var nm := base.resource_name
			if nm.begins_with("Paint") and base.albedo_texture != null:
				var key := "%d|%d|paint" % [a.colour_idx, li]
				if not _mats.has(key):
					var mat := base.duplicate() as BaseMaterial3D
					mat.albedo_texture = _paint_texture(base.albedo_texture, a.colour, a.colour_idx)
					mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
					_mats[key] = mat
				mi.set_surface_override_material(si, _mats[key])
			elif nm.begins_with("Livery_Suit") or nm.begins_with("Livery_Helmet"):
				var is_helmet := nm.begins_with("Livery_Helmet")
				var c: Color = a.colour
				if is_helmet:
					c = Color.from_hsv(fposmod(c.h + 0.5, 1.0), 0.75, 0.95)   # helmet in a contrasting colour
				else:
					c = c.darkened(0.25)
				var tex := base.albedo_texture
				var key2 := "%d|%d|%s" % [a.colour_idx, li, nm]
				if not _mats.has(key2):
					var mat2 := base.duplicate() as BaseMaterial3D
					mat2.vertex_color_use_as_albedo = false
					if tex != null:
						mat2.albedo_texture = _paint_texture(tex, c, a.colour_idx)   # red panels take the AI's colour
						mat2.albedo_color = Color.WHITE
					else:
						mat2.albedo_color = c
					_mats[key2] = mat2
				mi.set_surface_override_material(si, _mats[key2])


## The red livery image with its red turned into `col` (white stripes and black stay). 512 px is plenty for a kart that is
## usually a few metres away or more.
func _paint_texture(src: Texture2D, col: Color, idx: int) -> Texture2D:
	var ckey := "%d|%d" % [idx, src.get_instance_id()]
	if _paint.has(ckey):
		return _paint[ckey]
	var img := src.get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	img.resize(512, 512, Image.INTERPOLATE_BILINEAR)
	var d := img.get_data()
	var mx := maxf(col.r, maxf(col.g, col.b))
	var tr := col.r / mx
	var tg := col.g / mx
	var tb := col.b / mx
	var n := d.size()
	var i := 0
	while i < n:
		var r := d[i]
		var g := d[i + 1]
		var b := d[i + 2]
		var w := mini(r, mini(g, b))
		var c := r - w
		if c > 2:
			d[i] = clampi(int(w + c * tr * 1.15), 0, 255)
			d[i + 1] = clampi(int(w + c * tg * 1.15), 0, 255)
			d[i + 2] = clampi(int(w + c * tb * 1.15), 0, 255)
		i += 4
	var out := Image.create_from_data(512, 512, false, Image.FORMAT_RGBA8, d)
	out.generate_mipmaps()
	var tex := ImageTexture.create_from_image(out)
	_paint[ckey] = tex
	return tex


func update(delta: float) -> void:
	if rigs.is_empty():
		return
	var cam: Camera3D = game.cam
	var cam_pos := cam.global_position
	var cam_vel: Vector3 = game.cam_vel
	var f = game.session.field
	var order: Dictionary = {}
	if f != null:
		var st: Array = f.standings()
		for e in st:
			order[e["id"]] = e["pos"]
	var arcade_hud: bool = game.style == 1
	# Each engine voice is synthesised in script (about 0.7 ms a frame per kart), so only the nearest few karts get one.
	# Farther karts are inaudible under the player's own engine anyway.
	var ranked: Array = []
	for i in rigs.size():
		var kp: Vector2 = (rigs[i]["ai"].kart as KartPhysics).position
		ranked.append([Vector3(kp.x, 0.0, kp.y).distance_squared_to(Vector3(cam_pos.x, 0.0, cam_pos.z)), i])
	ranked.sort_custom(func(x, y): return x[0] < y[0])
	var voiced := {}
	for j in mini(MAX_VOICES, ranked.size()):
		if ranked[j][0] < VOICE_RANGE * VOICE_RANGE:
			voiced[ranked[j][1]] = true
	if game.ambient_sound != null:
		var nd := 999.0
		var cl := 0.0
		var pk: KartPhysics = game.session.kart
		for rr in rigs:
			var ok: KartPhysics = rr["ai"].kart
			var rel := ok.position - pk.position
			var dd := rel.length()
			if dd < nd:
				nd = dd
				cl = -(ok.velocity - pk.velocity).dot(rel / maxf(dd, 0.01))
		game.ambient_sound.near_dist = nd
		game.ambient_sound.near_closing = cl
	var ri := -1
	for r in rigs:
		ri += 1
		var a = r["ai"]
		var kart: KartPhysics = a.kart
		var node: Node3D = r["node"]
		var fwd := Vector2.from_angle(kart.heading)
		var vf := kart.velocity.dot(fwd)
		var k := 1.0 - exp(-10.0 * delta) if delta > 0.0 else 1.0
		var a_lat := kart.yaw_rate * kart.speed
		r["pitch"] = lerpf(r["pitch"], clampf(kart.ax_body * 0.0015, -0.025, 0.025) + atan(kart.ground_grad.dot(fwd)), k)
		r["roll"] = lerpf(r["roll"], clampf(-a_lat * 0.0012, -0.02, 0.02), k)
		node.position = Vector3(kart.position.x, a.ground_y, kart.position.y)
		node.rotation = Vector3(r["roll"], -kart.heading, r["pitch"])
		var d := node.position.distance_to(cam_pos)
		var lod := 0 if d < LOD_DIST[0] else (1 if d < LOD_DIST[1] else 2)
		lod = mini(lod, r["lods"].size() - 1)
		if lod != r["lod"]:
			for i in r["lods"].size():
				(r["lods"][i] as Node3D).visible = i == lod
			r["lod"] = lod
		if lod == 0:
			for pv in r["front"]:
				(pv as Node3D).rotation.y = -kart.steer
			for i in r["spin"].size():
				(r["spin"][i] as Node3D).rotation.z -= vf / WHEEL_R[i] * delta
			if r.has("driver"):
				var sw: Node3D = r["wheel"]
				sw.transform.basis = (r["wheel_rest"] as Basis) * Basis(Vector3.UP, -kart.steer * game.STEER_RATIO)
				r["driver"].update(delta, kart, sw)
		var v = r["voice"]
		if v != null:
			v.muted = not voiced.has(ri) or (game.engine_sound != null and game.engine_sound.muted)
			v.volume = 0.5 * float(GameSettingsRef.values["vol_engine"]) / 10.0
			var vel3 := Vector3(kart.velocity.x, 0.0, kart.velocity.y)
			v.update(kart, node.position, vel3, cam_pos, cam_vel)
		if game.track_map != null:
			game.track_map.set_marker(a.id, kart.position, kart.heading, a.colour, str(order.get(a.id, "")))

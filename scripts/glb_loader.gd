# Loaded with preload() by main3d.gd (no class_name: new global classes need an editor import to register).
extends RefCounted
## Loads .glb files made in Blender (tools/blender/*.py) at runtime with GLTFDocument.
## No editor import step is needed, so headless test runs and fresh checkouts work the same.
## Every function returns null when the file is missing, so callers can fall back to box models.

static var _mesh_cache := {}


## Whole scene (nodes keep their names from Blender). Caller owns the returned node.
static func scene(path: String) -> Node3D:
	if not FileAccess.file_exists(path):
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(path, state)
	if err != OK:
		push_warning("GlbLoader: cannot read %s (error %d)" % [path, err])
		return null
	return doc.generate_scene(state) as Node3D


## One mesh from the file (the node called `node_name`, or the first mesh). Cached per file and name.
static func mesh(path: String, node_name := "", vertex_colors := false) -> Mesh:
	var key := path + "|" + node_name
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var root := scene(path)
	if root == null:
		_mesh_cache[key] = null
		return null
	var found: Mesh = null
	for n in _all_meshes(root):
		if node_name == "" or n.name == node_name:
			found = n.mesh
			break
	root.free()
	if found and vertex_colors:
		for i in found.get_surface_count():
			var m := found.surface_get_material(i) as BaseMaterial3D
			if m:
				m.vertex_color_use_as_albedo = true
	_mesh_cache[key] = found
	return found


static func _all_meshes(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_all_meshes(c))
	return out

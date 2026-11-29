extends SceneTree
## Counts what the 3D scene draws, for photoreal and arcade: nodes, MultiMesh instances, merged meshes, materials and
## triangles. Headless. Run via run_perf.bat -> perf_results.txt. No timings (headless has no GPU): it counts submitted work.
var node: Node
var frames := 0

func _initialize() -> void:
	node = load("res://scripts/main3d.gd").new()
	root.add_child(node)

func _count(n: Node) -> Dictionary:
	var d := {"nodes": 0, "mesh_inst": 0, "mm_inst": 0, "mm_instances": 0, "mm_tris": 0, "mesh_tris": 0, "mats": {}, "labels": 0, "max_mm": 0}
	var stack: Array[Node] = [n.track_root]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		for k in c.get_children():
			stack.append(k)
		d["nodes"] += 1
		if c is MultiMeshInstance3D:
			var mm: MultiMesh = (c as MultiMeshInstance3D).multimesh
			d["mm_inst"] += 1
			d["mm_instances"] += mm.instance_count
			d["max_mm"] = maxi(d["max_mm"], mm.instance_count)
			if mm.mesh:
				d["mm_tris"] += mm.instance_count * _tris(mm.mesh)
			if (c as GeometryInstance3D).material_override:
				d["mats"][(c as GeometryInstance3D).material_override] = true
		elif c is MeshInstance3D:
			var mi := c as MeshInstance3D
			d["mesh_inst"] += 1
			if mi.mesh:
				d["mesh_tris"] += _tris(mi.mesh)
			if mi.material_override:
				d["mats"][mi.material_override] = true
		elif c is Label3D:
			d["labels"] += 1
	return d

func _tris(m: Mesh) -> int:
	var t := 0
	for i in m.get_surface_count():
		var arr := m.surface_get_arrays(i)
		if arr.size() > Mesh.ARRAY_INDEX and arr[Mesh.ARRAY_INDEX] != null and (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() > 0:
			t += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		elif arr[Mesh.ARRAY_VERTEX] != null:
			t += (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return t

func _report(tag: String) -> void:
	var d := _count(node)
	print("%s: nodes %d | MeshInstance3D %d (%d tris) | MultiMeshInstance3D %d (%d instances, largest %d, %d tris if all drawn) | override materials %d | Label3D %d" % [
		tag, d["nodes"], d["mesh_inst"], d["mesh_tris"], d["mm_inst"], d["mm_instances"], d["max_mm"], d["mm_tris"], (d["mats"] as Dictionary).size(), d["labels"]])

func _process(_d: float) -> bool:
	frames += 1
	if frames == 6:
		_report("photoreal")
		node._set_style(1)
		_report("arcade   ")
		print("(before this change, from the source: about 131 MeshInstance3D, 135 materials, 1 tyre MultiMesh of ~15000 instances and 4 tree MultiMeshes of ~1100 uncullable instances)")
		quit(0)
	return false

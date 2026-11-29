extends SceneTree
## Polygon-Reduktion für Modelle MIT Skelett (Skin bleibt erhalten).
## Aufruf: godot --headless -s res://tools/decimate_skinned.gd -- quelle.glb ziel.glb ziel_dreiecke

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var target := int(args[2])
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(args[0], state) != OK:
		quit(1)
		return
	var scene: Node = doc.generate_scene(state)
	for mi in _find(scene):
		var mesh: Mesh = mi.mesh
		var arrays := mesh.surface_get_arrays(0)
		var mat := mesh.surface_get_material(0)
		var before := (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		for _pass in 6:
			var cur := (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			if cur <= target * 1.2:
				break
			var im := ImporterMesh.new()
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, mat)
			im.generate_lods(25.0, 60.0, [])
			var best: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var err := absf(log(float(cur) / target))
			for l in im.get_surface_lod_count(0):
				var li := im.get_surface_lod_indices(0, l)
				var e := absf(log(float(li.size() / 3) / target))
				if e < err:
					err = e
					best = li
			if best.size() == (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size():
				break
			arrays = _compact(im.get_surface_arrays(0), best)
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		am.surface_set_material(0, mat)
		mi.mesh = am
		print("%s: %d -> %d Dreiecke" % [mi.name, before, (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3])
	var out := GLTFDocument.new()
	var st2 := GLTFState.new()
	out.append_from_scene(scene, st2)
	quit(0 if out.write_to_filesystem(st2, args[1]) == OK else 1)


func _find(n: Node) -> Array:
	var r := []
	if n is MeshInstance3D:
		r.append(n)
	for c in n.get_children():
		r.append_array(_find(c))
	return r


func _compact(arrays: Array, idx: PackedInt32Array) -> Array:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var remap := PackedInt32Array()
	remap.resize(verts.size())
	remap.fill(-1)
	var order := PackedInt32Array()
	var new_idx := PackedInt32Array()
	new_idx.resize(idx.size())
	for i in idx.size():
		var v := idx[i]
		if remap[v] < 0:
			remap[v] = order.size()
			order.append(v)
		new_idx[i] = remap[v]
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR]:
		var src = arrays[a]
		if src == null or src.size() == 0:
			continue
		var dst = src.duplicate()
		dst.resize(order.size())
		for i in order.size():
			dst[i] = src[order[i]]
		out[a] = dst
	for spec in [[Mesh.ARRAY_TANGENT, 4], [Mesh.ARRAY_BONES, 4], [Mesh.ARRAY_WEIGHTS, 4]]:
		var src2 = arrays[spec[0]]
		if src2 == null or src2.size() == 0:
			continue
		var per: int = src2.size() / verts.size()
		var dst2 = src2.duplicate()
		dst2.resize(order.size() * per)
		for i in order.size():
			for k in per:
				dst2[i * per + k] = src2[order[i] * per + k]
		out[spec[0]] = dst2
	out[Mesh.ARRAY_INDEX] = new_idx
	return out

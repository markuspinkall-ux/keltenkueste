extends SceneTree
## Reduziert die Polygonzahl der GLB-Modelle (meshoptimizer über ImporterMesh-LODs).
## Aufruf: godot --headless -s res://tools/decimate.gd -- <quelle.glb> <ziel.glb> <ziel_dreiecke>

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var src := args[0]
	var dst := args[1]
	var target := int(args[2])
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(src, state)
	if err != OK:
		push_error("Laden fehlgeschlagen: " + src)
		quit(1)
		return
	var root := Node3D.new()
	root.name = dst.get_file().get_basename()
	var total_before := 0
	var total_after := 0
	for gm in state.get_meshes():
		var im: ImporterMesh = gm.mesh
		im.generate_lods(25.0, 60.0, [])
		var am := ArrayMesh.new()
		for s in im.get_surface_count():
			var arrays := im.get_surface_arrays(s)
			var mat := im.get_surface_material(s)
			total_before += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			var passes := 0
			while (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 > target * 1.25 and passes < 8:
				passes += 1
				var tmp := ImporterMesh.new()
				tmp.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, mat)
				tmp.generate_lods(25.0, 60.0, [])
				var cur := (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
				var best: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				var best_err := absf(log(float(cur) / target))
				for l in tmp.get_surface_lod_count(0):
					var li := tmp.get_surface_lod_indices(0, l)
					var e := absf(log(float(li.size() / 3) / target))
					if e < best_err:
						best_err = e
						best = li
				if best.size() == (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size():
					break
				arrays = _compact(tmp.get_surface_arrays(0), best)
			total_after += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			am.surface_set_material(am.get_surface_count() - 1, mat)
		var mi := MeshInstance3D.new()
		mi.name = "geometry"
		mi.mesh = am
		root.add_child(mi)
		mi.owner = root
	var out_doc := GLTFDocument.new()
	out_doc.image_format = "JPEG"
	out_doc.lossy_quality = 0.9
	var out_state := GLTFState.new()
	out_doc.append_from_scene(root, out_state)
	err = out_doc.write_to_filesystem(out_state, dst)
	print("%s: %d -> %d Dreiecke (%s)" % [src.get_file(), total_before, total_after, "ok" if err == OK else "FEHLER %d" % err])
	quit(0 if err == OK else 1)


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
	var tan = arrays[Mesh.ARRAY_TANGENT]
	if tan != null and tan.size() > 0:
		var t2 := PackedFloat32Array()
		t2.resize(order.size() * 4)
		for i in order.size():
			for k in 4:
				t2[i * 4 + k] = tan[order[i] * 4 + k]
		out[Mesh.ARRAY_TANGENT] = t2
	out[Mesh.ARRAY_INDEX] = new_idx
	return out

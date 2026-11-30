class_name Terrain
extends Node3D
## Prozedurale keltische Inselwelt: eine große Startinsel mit dem Dorf und
## mehrere kleinere Inseln, getrennt durch Meer.

const SIZE := 1000.0
const N := 560
const CELL := SIZE / N
const HALF := SIZE * 0.5
const SEA := 0.0
const PAINT_RES := 512

var heights := PackedFloat32Array()
var mesh_inst: MeshInstance3D
var material: ShaderMaterial
var paint_img: Image
var paint_tex: ImageTexture
var height_tex: ImageTexture

var n_hills := FastNoiseLite.new()
var n_detail := FastNoiseLite.new()
var n_coast := FastNoiseLite.new()
var n_ridge := FastNoiseLite.new()
var n_forest := FastNoiseLite.new()

var start_pos := Vector3.ZERO
var start_h := 3.2
var mine_spots: Array[Vector2] = []
var circle_spot := Vector2.ZERO
var _mine_h: Array = []

# Inseln: [Mitte x, Mitte z, Radius, Hügelhöhe]. Index 0 = Startinsel mit dem Dorf.
const ISLANDS := [
	[0.0, -40.0, 262.0, 17.0],
	[-362.0, -360.0, 86.0, 20.0],
	[366.0, -354.0, 82.0, 13.0],
	[-358.0, 364.0, 88.0, 18.0],
	[368.0, 368.0, 78.0, 11.0],
]

# Bestiarium: Talkessel im Norden der Startinsel, ringsum ein Gebirge mit nur einem
# Zugang, den ein riesiges Tor versperrt. Hier erhält der Spieler später seine Bestie.
const VALLEY := Vector2(0.0, -178.0)
const VALLEY_R := 56.0          # Talboden
const RIDGE_R := 80.0           # Kammlinie
const RIDGE_W := 13.0
const RIDGE_H := 46.0
const VALLEY_H := 7.0
const GATE_HALF := 9.0          # halbe Breite der Schlucht zum Tor
var gate_pos := Vector3.ZERO    # Mitte des Tores (Durchgang zeigt nach Süden zum Dorf)


func generate(seed_val: int) -> void:
	n_hills.seed = seed_val
	n_hills.frequency = 0.0075
	n_hills.fractal_octaves = 4
	n_detail.seed = seed_val + 1
	n_detail.frequency = 0.06
	n_detail.fractal_octaves = 3
	n_coast.seed = seed_val + 2
	n_coast.frequency = 0.02
	n_coast.fractal_octaves = 3
	n_ridge.seed = seed_val + 3
	n_ridge.frequency = 0.011
	n_ridge.fractal_octaves = 2
	n_forest.seed = seed_val + 4
	n_forest.frequency = 0.018
	n_forest.fractal_octaves = 3

	start_pos = Vector3(0.0, start_h, 12.0)
	gate_pos = Vector3(VALLEY.x, VALLEY_H, VALLEY.y + RIDGE_R)
	# Goldmine auf der Startinsel + eine auf Insel 2; Steinkreis auf Insel 4
	mine_spots = [Vector2(-130.0, -20.0), Vector2(366.0, -360.0)]
	circle_spot = Vector2(-358.0, 364.0)
	_mine_h = []
	for m in mine_spots:
		# Plateau etwas über dem höchsten Punkt der Umgebung
		var top := -INF
		for k in 12:
			var a := TAU * k / 12.0
			top = maxf(top, _base_height(m.x + cos(a) * 12.0, m.y + sin(a) * 12.0))
		_mine_h.append(maxf(top, _base_height(m.x, m.y)) + 5.0)

	heights.resize((N + 1) * (N + 1))
	for j in N + 1:
		var z := -HALF + j * CELL
		for i in N + 1:
			var x := -HALF + i * CELL
			heights[j * (N + 1) + i] = _height_fn(x, z)

	paint_img = Image.create(PAINT_RES, PAINT_RES, false, Image.FORMAT_L8)
	paint_img.fill(Color(0, 0, 0))
	paint_tex = ImageTexture.create_from_image(paint_img)
	_build_material()
	_build_mesh()


func island_of(x: float, z: float) -> int:
	for i in ISLANDS.size():
		var isl: Array = ISLANDS[i]
		if Vector2(x, z).distance_to(Vector2(float(isl[0]), float(isl[1]))) < float(isl[2]) * 1.15:
			return i
	return -1


func _height_fn(x: float, z: float) -> float:
	var h := _base_height(x, z)
	# Goldminen: ebenes Plateau auf einem Hügel, damit die Mine gerade steht
	for i in mine_spots.size():
		var dm := Vector2(x, z).distance_to(mine_spots[i])
		h = lerpf(h, _mine_h[i], 1.0 - smoothstep(13.0, 32.0, dm))
	# Hügel mit Steinkreis (flache Kuppe)
	var dc := Vector2(x, z).distance_to(circle_spot)
	var circle_h := maxf(h, 9.0)
	h = lerpf(h, circle_h, 1.0 - smoothstep(14.0, 34.0, dc))
	# Siedlungsplatz einebnen
	var ds := Vector2(x, z).distance_to(Vector2(start_pos.x, start_pos.z))
	h = lerpf(h, start_h + n_detail.get_noise_2d(x, z) * 0.15, 1.0 - smoothstep(44.0, 62.0, ds))
	return _mountains(x, z, h)


## Ringgebirge um den Talkessel; im Süden eine schmale Schlucht zum Tor.
func _mountains(x: float, z: float, h: float) -> float:
	var q := Vector2(x, z) - VALLEY
	var dv := q.length()
	if dv > RIDGE_R + RIDGE_W * 2.6:
		return h
	var rn := n_ridge.get_noise_2d(x * 2.0, z * 2.0)
	var dn := n_detail.get_noise_2d(x, z)
	# Kamm: steiler Grat, zerklüftet
	var t := (dv - RIDGE_R) / RIDGE_W
	var bump := exp(-t * t * 1.5)
	# einzelne Gipfel entlang des Kamms
	var ang := atan2(q.y, q.x)
	var peaks := 0.5 + 0.5 * sin(ang * 9.0 + rn * 2.5) * sin(ang * 4.0 + 1.3)
	var peak := RIDGE_H * (0.62 + 0.3 * peaks + 0.2 * (1.0 - absf(rn))) + dn * 5.0
	var m := bump * peak
	# Schlucht im Süden (Richtung Dorf): dort fällt der Kamm bis auf Talhöhe ab
	if q.y > 0.0:
		var gap := smoothstep(GATE_HALF, GATE_HALF + 10.0, absf(q.x))
		m = lerpf(VALLEY_H - h, m, gap)
	h = maxf(h, h + m)
	# Talboden eben
	var floor_w := 1.0 - smoothstep(VALLEY_R - 6.0, VALLEY_R + 6.0, dv)
	h = lerpf(h, VALLEY_H + dn * 0.4, floor_w)
	# Schluchtboden eben bis zum Tor hinaus
	if q.y > 0.0 and absf(q.x) < GATE_HALF + 4.0 and dv < RIDGE_R + RIDGE_W * 2.2:
		var gw := 1.0 - smoothstep(GATE_HALF - 1.0, GATE_HALF + 4.0, absf(q.x))
		h = lerpf(h, VALLEY_H + dn * 0.3, gw)
	return h


func _base_height(x: float, z: float) -> float:
	var hills := n_hills.get_noise_2d(x, z) * 0.5 + 0.5
	var detail := n_detail.get_noise_2d(x, z)
	var ridge := 1.0 - absf(n_ridge.get_noise_2d(x, z))
	var sea_floor := -13.0 + detail * 0.6
	var h := sea_floor
	for isl in ISLANDS:
		var dn := Vector2(x, z).distance_to(Vector2(isl[0], isl[1])) / float(isl[2]) + n_coast.get_noise_2d(x, z) * 0.22
		var mask := 1.0 - smoothstep(0.5, 1.0, dn)
		var inner := smoothstep(0.85, 0.3, dn)
		var land := 1.4 + detail * 0.3 + (pow(hills, 1.5) * float(isl[3]) + pow(ridge, 7.0) * 8.0) * inner
		h = maxf(h, lerpf(sea_floor, land, mask))
	# Kartenrand ist immer Meer (sonst zieht der Randstreifen Land bis zum Horizont)
	var edge := smoothstep(HALF - 70.0, HALF - 15.0, maxf(absf(x), absf(z)))
	return lerpf(h, sea_floor, edge)


func forest_value(x: float, z: float) -> float:
	return n_forest.get_noise_2d(x, z)


# ------------------------------------------------------------------ Abfragen
func height_at(x: float, z: float) -> float:
	var fx := clampf((x + HALF) / CELL, 0.0, N - 0.0001)
	var fz := clampf((z + HALF) / CELL, 0.0, N - 0.0001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var w := N + 1
	var h00 := heights[j * w + i]
	var h10 := heights[j * w + i + 1]
	var h01 := heights[(j + 1) * w + i]
	var h11 := heights[(j + 1) * w + i + 1]
	if tx + tz <= 1.0:
		return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)


func normal_at(x: float, z: float) -> Vector3:
	var e := 0.75
	var hl := height_at(x - e, z)
	var hr := height_at(x + e, z)
	var hd := height_at(x, z - e)
	var hu := height_at(x, z + e)
	return Vector3(hl - hr, 2.0 * e, hd - hu).normalized()


func slope_at(x: float, z: float) -> float:
	return 1.0 - normal_at(x, z).y


func in_bounds(x: float, z: float, margin := 20.0) -> bool:
	return absf(x) < HALF - margin and absf(z) < HALF - margin


## Strahl gegen das Höhenfeld (Ray-Marching + Bisektion).
func raycast(from: Vector3, dir: Vector3, max_dist := 1500.0) -> Variant:
	var step := 1.0
	var t := 0.0
	var prev_t := 0.0
	while t < max_dist:
		var p := from + dir * t
		if p.y < height_at(p.x, p.z):
			var lo := prev_t
			var hi := t
			for _k in 12:
				var mid := (lo + hi) * 0.5
				var q := from + dir * mid
				if q.y < height_at(q.x, q.z):
					hi = mid
				else:
					lo = mid
			var hit := from + dir * hi
			hit.y = height_at(hit.x, hit.z)
			return hit
		prev_t = t
		step = clampf((p.y - height_at(p.x, p.z)) * 0.5, 0.5, 8.0)
		t += step
	return null


# ------------------------------------------------------------------ Veränderung
func flatten(center: Vector3, radius: float, target_h: float, rebuild := true) -> void:
	var outer := radius + 6.0
	var i0 := int(floor((center.x - outer + HALF) / CELL))
	var i1 := int(ceil((center.x + outer + HALF) / CELL))
	var j0 := int(floor((center.z - outer + HALF) / CELL))
	var j1 := int(ceil((center.z + outer + HALF) / CELL))
	for j in range(maxi(j0, 0), mini(j1, N) + 1):
		for i in range(maxi(i0, 0), mini(i1, N) + 1):
			var x := -HALF + i * CELL
			var z := -HALF + j * CELL
			var d := Vector2(x, z).distance_to(Vector2(center.x, center.z))
			var w := 1.0 - smoothstep(radius, outer, d)
			if w > 0.0:
				var idx := j * (N + 1) + i
				heights[idx] = lerpf(heights[idx], target_h, w)
	if rebuild:
		_build_mesh()


func rebuild() -> void:
	_build_mesh()


## Malt Erdboden (Trampelpfad / Baugrund) in die Terrain-Textur.
func paint_dirt(center: Vector3, radius: float, strength := 1.0) -> void:
	var px := (center.x + HALF) / SIZE * PAINT_RES
	var pz := (center.z + HALF) / SIZE * PAINT_RES
	var pr := radius / SIZE * PAINT_RES
	for y in range(int(pz - pr - 2), int(pz + pr + 3)):
		for x in range(int(px - pr - 2), int(px + pr + 3)):
			if x < 0 or y < 0 or x >= PAINT_RES or y >= PAINT_RES:
				continue
			var d := Vector2(x, y).distance_to(Vector2(px, pz))
			var v := (1.0 - smoothstep(pr * 0.55, pr, d)) * strength
			var old := paint_img.get_pixel(x, y).r
			if v > old:
				paint_img.set_pixel(x, y, Color(v, v, v))
	paint_tex.update(paint_img)


# ------------------------------------------------------------------ Mesh
func _build_mesh() -> void:
	var w := N + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(w * w)
	normals.resize(w * w)
	for j in w:
		var z := -HALF + j * CELL
		for i in w:
			var idx := j * w + i
			var vx := -HALF + i * CELL
			var vz := z
			# Randvertices weit nach außen ziehen: kein sichtbarer Kartenrand
			if i == 0: vx -= 700.0
			elif i == N: vx += 700.0
			if j == 0: vz -= 700.0
			elif j == N: vz += 700.0
			verts[idx] = Vector3(vx, heights[idx], vz)
			var hl := heights[idx - 1] if i > 0 else heights[idx]
			var hr := heights[idx + 1] if i < N else heights[idx]
			var hd := heights[idx - w] if j > 0 else heights[idx]
			var hu := heights[idx + w] if j < N else heights[idx]
			normals[idx] = Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = _indices()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	if mesh_inst == null:
		mesh_inst = MeshInstance3D.new()
		mesh_inst.name = "TerrainMesh"
		add_child(mesh_inst)
	mesh_inst.mesh = mesh

	var img := Image.create_from_data(w, w, false, Image.FORMAT_RF, heights.to_byte_array())
	if height_tex == null:
		height_tex = ImageTexture.create_from_image(img)
	else:
		height_tex.update(img)


var _idx_cache := PackedInt32Array()


func _indices() -> PackedInt32Array:
	if _idx_cache.size() > 0:
		return _idx_cache
	var w := N + 1
	_idx_cache.resize(N * N * 6)
	var k := 0
	for j in N:
		for i in N:
			var a := j * w + i
			var b := a + 1
			var c := a + w
			var d := c + 1
			_idx_cache[k] = a
			_idx_cache[k + 1] = b
			_idx_cache[k + 2] = c
			_idx_cache[k + 3] = b
			_idx_cache[k + 4] = d
			_idx_cache[k + 5] = c
			k += 6
	return _idx_cache


func _build_material() -> void:
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/terrain.gdshader")
	material.set_shader_parameter("grass_tex", load("res://assets/textures/terrain/grass_albedo.jpg"))
	material.set_shader_parameter("dirt_tex", load("res://assets/textures/terrain/dirt_albedo.jpg"))
	material.set_shader_parameter("sand_tex", load("res://assets/textures/terrain/sand_albedo.jpg"))
	material.set_shader_parameter("rock_tex", load("res://assets/textures/terrain/rock_albedo.jpg"))
	material.set_shader_parameter("paint_tex", paint_tex)
	material.set_shader_parameter("terrain_half", HALF)
	var nt := NoiseTexture2D.new()
	nt.width = 512
	nt.height = 512
	nt.seamless = true
	var fn := FastNoiseLite.new()
	fn.frequency = 0.012
	fn.fractal_octaves = 4
	nt.noise = fn
	material.set_shader_parameter("noise_tex", nt)


## Farbiges Kartenbild für die Minimap.
func make_minimap_image(res := 256) -> Image:
	var img := Image.create(res, res, false, Image.FORMAT_RGB8)
	for y in res:
		for x in res:
			var wx := -HALF + (x + 0.5) / res * SIZE
			var wz := -HALF + (y + 0.5) / res * SIZE
			var h := height_at(wx, wz)
			var s := slope_at(wx, wz)
			var c: Color
			if h < SEA - 4.0:
				c = Color(0.08, 0.2, 0.33)
			elif h < SEA:
				c = Color(0.12, 0.35, 0.45)
			elif h < 2.0:
				c = Color(0.8, 0.74, 0.55)
			else:
				c = Color(0.3, 0.48, 0.2).lerp(Color(0.45, 0.55, 0.3), clampf(h / 25.0, 0.0, 1.0))
				if s > 0.32 or h > 22.0:
					c = Color(0.5, 0.5, 0.5)
			# Bestiarium unter der Wolkendecke: auf der Karte nur Wolken
			var dv := Vector2(wx, wz).distance_to(VALLEY)
			if dv < RIDGE_R - 4.0:
				c = Color(0.82, 0.84, 0.88).lerp(Color(0.68, 0.7, 0.75), clampf(n_detail.get_noise_2d(wx * 3.0, wz * 3.0) + 0.5, 0.0, 1.0))
			img.set_pixel(x, y, c)
	return img

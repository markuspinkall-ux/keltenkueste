extends Node3D
## Spielwelt: erzeugt Landschaft, Natur, Startkolonie und verarbeitet die
## Spielersteuerung (Auswahl, Befehle, Bauen).

const MAP_SEED := 7311

var terrain: Terrain
var rig: CameraRig
var hud: Node
var sun: DirectionalLight3D
var rng := RandomNumberGenerator.new()

var units: Array = []
var buildings: Array = []
var resources: Array = []
var animals: Array = []
var blockers: Array = []       # Deko-Hindernisse (Felsen, Bäche, Menhire)
var decorations: Array = []    # alles, was nach dem Einebnen neu aufs Terrain gesetzt wird
var selected: Array = []
var resource_list: Array = []   # alle Rohstoffquellen in fester Reihenfolge (für Spielstände)
var _obstacles: Array = []
var _obstacles_dirty := true

var _ring_shader: Shader
var _ghost_shader: Shader
var _rock_meshes: Array = []
var _rock_mat: StandardMaterial3D

# Steuerung
var dragging := false
var drag_start := Vector2.ZERO
var build_type := ""
var ghost: Node3D
var ghost_mat: ShaderMaterial
var ghost_yaw := 0.0
var ghost_ok := false
var ghost_reason := ""
var move_marker: MeshInstance3D
var _marker_t := 0.0
var deer_timer := 0.0
var paused := false


func _ready() -> void:
	Game.reset()
	rng.seed = MAP_SEED
	_ring_shader = load("res://shaders/ring.gdshader")
	_ghost_shader = load("res://shaders/ghost.gdshader")

	terrain = Terrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.generate(MAP_SEED)

	_setup_environment()
	_setup_water()
	_spawn_nature()
	_spawn_colony()
	_spawn_animals()

	rig = CameraRig.new()
	rig.name = "CameraRig"
	rig.terrain = terrain
	add_child(rig)
	rig.center_on(terrain.start_pos + Vector3(4, 0, 9))

	move_marker = make_ring(1.0, Color(0.5, 1.0, 0.5, 1.0), 0.18)
	move_marker.visible = false
	add_child(move_marker)

	hud = load("res://scripts/hud.gd").new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(self)

	Game.start_music()
	Game.start_coast_sounds()
	Game.notify("Willkommen an der Küste! Gründe deine Kolonie.")

	var cam_arg := Game.user_arg("--cam=")
	if cam_arg != "":
		var c := cam_arg.split(";")
		rig.center_on(Vector3(float(c[0]), 0, float(c[1])))
		rig.dist = float(c[2])
		rig.target_dist = float(c[2])
		rig.yaw = deg_to_rad(float(c[3]))
		rig.focus.y = terrain.height_at(float(c[0]), float(c[1]))
	var loaded := false
	if Game.pending_load:
		Game.pending_load = false
		load_game()
		loaded = true
	if OS.get_cmdline_user_args().has("--nohud"):
		hud.visible = false
	if not loaded and OS.get_cmdline_user_args().has("--demo"):
		_run_demo.call_deferred()
	if not loaded and OS.get_cmdline_user_args().has("--savetest"):
		get_tree().create_timer(1.5).timeout.connect(func():
			print("TEST vorher: Gebaeude=", buildings.size(), " Einheiten=", units.size(), " Holz=", Game.res.holz)
			save_game()
			reload_with_save())
	if loaded:
		print("TEST nachher: Gebaeude=", buildings.size(), " Einheiten=", units.size(), " Holz=", Game.res.holz,
			" gefaellt=", resource_list.filter(func(r): return r.depleted).size())


## Testablauf: Arbeiter losschicken, Gebäude bauen, Krieger jagen lassen.
func _run_demo() -> void:
	Game.res = {"holz": 2000, "gold": 1000, "nahrung": 1000}
	var lj: Array = units.filter(func(u): return u.type == "holzfaeller")
	var gg: Array = units.filter(func(u): return u.type == "goldgraeber")
	var kr: Array = units.filter(func(u): return u.type == "jaeger")
	var tree := nearest_resource(terrain.start_pos, "holz", 400.0)
	lj[0].cmd_gather(tree)
	gg[0].cmd_gather(nearest_resource(terrain.start_pos, "gold", 400.0))
	var deer: Animal = null
	for a in animals:
		if a.type == "reh":
			deer = a
			break
	if deer:
		for k in kr:
			k.cmd_attack(deer)
	# zwei Baustellen
	set_selection([lj[1], gg[1]])
	for spec in [["fachwerkhaus", Vector3(-14, 0, 16)], ["bauernhof", Vector3(-16, 0, -18)], ["holzlager", Vector3(8, 0, 24)]]:
		var p: Vector3 = terrain.start_pos + spec[1]
		p.y = terrain.height_at(p.x, p.z)
		build_type = spec[0]
		ghost = Game.make_model(Game.BUILDINGS[spec[0]].model, "xz", 1.0)
		add_child(ghost)
		ghost.global_position = p
		ghost_mat = ShaderMaterial.new()
		ghost_reason = _placement_problem(spec[0], p)
		ghost_ok = ghost_reason == ""
		print("DEMO place ", spec[0], " -> ", ghost_reason)
		_try_place(false)
		cancel_build()
	var bs: Array = buildings.filter(func(b): return not b.complete)
	if bs.size() > 0:
		bs[0].add_progress(Game.BUILDINGS[bs[0].type].time * 0.45)
	if bs.size() > 2:
		bs[2].add_progress(Game.BUILDINGS[bs[2].type].time * 2.0)
	buildings[0].queue_unit("holzfaeller")
	set_selection([lj[0]])
	print("DEMO start=", terrain.start_pos, " baum=", tree.global_position, " mine=", terrain.mine_spots[0])


# ====================================================================== Welt
func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.47, 0.68)
	sm.sky_horizon_color = Color(0.74, 0.79, 0.84)
	sm.ground_horizon_color = Color(0.74, 0.79, 0.84)
	sm.ground_bottom_color = Color(0.2, 0.25, 0.3)
	sm.sun_angle_max = 20.0
	sm.sky_cover = null
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.fog_enabled = false
	env.ssao_enabled = false
	env.glow_enabled = false
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.92
	env.adjustment_contrast = 1.04
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.name = "Sonne"
	sun.rotation_degrees = Vector3(-42.0, -128.0, 0.0)
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 220.0
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 0.6
	add_child(sun)


func _setup_water() -> void:
	var water := MeshInstance3D.new()
	water.name = "Meer"
	var pm := PlaneMesh.new()
	pm.size = Vector2(2400, 2400)
	pm.subdivide_width = 220
	pm.subdivide_depth = 220
	water.mesh = pm
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/water.gdshader")
	mat.set_shader_parameter("height_tex", terrain.height_tex)
	mat.set_shader_parameter("terrain_half", Terrain.HALF)
	for p in ["wave_normal", "wave_normal2"]:
		var nt := NoiseTexture2D.new()
		nt.width = 512
		nt.height = 512
		nt.seamless = true
		nt.as_normal_map = true
		nt.bump_strength = 6.0 if p == "wave_normal" else 3.0
		var fn := FastNoiseLite.new()
		fn.frequency = 0.02 if p == "wave_normal" else 0.035
		fn.fractal_octaves = 3
		fn.seed = 11 if p == "wave_normal" else 23
		nt.noise = fn
		mat.set_shader_parameter(p, nt)
	water.material_override = mat
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.position = Vector3(300, Game.SEA_LEVEL, 0)
	add_child(water)


func _land_ok(x: float, z: float, hmin: float, hmax: float, smax: float) -> bool:
	if not terrain.in_bounds(x, z, 22.0):
		return false
	var h := terrain.height_at(x, z)
	return h >= hmin and h <= hmax and terrain.slope_at(x, z) <= smax


func _far_from(p: Vector2, list: Array, d: float) -> bool:
	for q in list:
		if p.distance_squared_to(q) < d * d:
			return false
	return true


func _spawn_nature() -> void:
	var start2 := Vector2(terrain.start_pos.x, terrain.start_pos.z)
	var circle2 := terrain.circle_spot
	var reserved: Array = [start2]
	var tree_pts: Array = []

	# --- Goldminen auf den Hügeln
	for m in terrain.mine_spots:
		var mdl := Game.make_model("res://assets/models/nature/goldmine.glb", "xz", 16.0, rng.randf() * 360.0)
		mdl.position.y = -0.8
		var r := ResourceNode.new()
		r.name = "Goldmine"
		r.position = Vector3(m.x, terrain.height_at(m.x, m.y), m.y)
		add_child(r)
		r.setup(self, "gold", mdl, 1500, 6.5, "Goldmine")
		resources.append(r)
		resource_list.append(r)
		decorations.append(r)
		terrain.paint_dirt(r.position, 11.0, 0.8)

	# --- Bäume (Holz)
	var tries := 0
	while tree_pts.size() < 240 and tries < 12000:
		tries += 1
		var x := rng.randf_range(-205.0, 150.0)
		var z := rng.randf_range(-205.0, 205.0)
		var p2 := Vector2(x, z)
		if not _land_ok(x, z, 2.6, 23.0, 0.3):
			continue
		var f := terrain.forest_value(x, z)
		if f < 0.0 and rng.randf() > 0.04:
			continue
		if p2.distance_to(start2) < 33.0 or p2.distance_to(circle2) < 26.0:
			continue
		if not _far_from(p2, terrain.mine_spots, 20.0) or not _far_from(p2, tree_pts, 5.5):
			continue
		tree_pts.append(p2)
		var cluster := rng.randf() < 0.55
		var tr := ResourceNode.new()
		tr.position = Vector3(x, terrain.height_at(x, z) - 0.15, z)
		tr.rotation.y = rng.randf() * TAU
		add_child(tr)
		var sc := rng.randf_range(0.85, 1.15)
		if cluster:
			tr.name = "Fichtengruppe"
			var mdl := Game.make_model("res://assets/models/nature/baeume.glb", "xz", 12.0 * sc, 0.0, 260.0)
			tr.setup(self, "holz", mdl, 250, 3.6 * sc, "Fichtengruppe")
		else:
			tr.name = "Bluetenbaum"
			var mdl2 := Game.make_model("res://assets/models/nature/baum_weiss.glb", "y", 12.0 * sc, 0.0, 260.0)
			tr.setup(self, "holz", mdl2, 120, 1.3 * sc, "Weißer Blütenbaum")
		resources.append(tr)
		resource_list.append(tr)
		decorations.append(tr)

	# --- Felsbrocken
	_build_rock_assets()
	var rock_pts: Array = []
	tries = 0
	while rock_pts.size() < 55 and tries < 4000:
		tries += 1
		var x := rng.randf_range(-210.0, 150.0)
		var z := rng.randf_range(-210.0, 210.0)
		var p2 := Vector2(x, z)
		var h := terrain.height_at(x, z)
		if not terrain.in_bounds(x, z, 22.0) or h < 0.6:
			continue
		var s := terrain.slope_at(x, z)
		var want := s > 0.18 or (h < 2.4 and rng.randf() < 0.5) or rng.randf() < 0.12
		if not want or p2.distance_to(start2) < 45.0 or not _far_from(p2, tree_pts, 4.0) or not _far_from(p2, terrain.mine_spots, 16.0):
			continue
		rock_pts.append(p2)
		var size := rng.randf_range(0.7, 2.6)
		var rock := _make_rock(Vector3(size * rng.randf_range(0.9, 1.5), size * rng.randf_range(0.6, 1.0), size), rng.randf() * TAU)
		rock.position = Vector3(x, h - size * 0.25, z)
		add_child(rock)
		decorations.append(rock)
		if size > 1.4:
			rock.set_meta("radius", size)
			blockers.append(rock)

	# --- Steinkreis (Menhire) auf der Hügelkuppe
	var ch := terrain.height_at(circle2.x, circle2.y)
	for i in 11:
		var a := TAU * i / 11.0
		var p := Vector3(circle2.x + cos(a) * 9.0, 0.0, circle2.y + sin(a) * 9.0)
		var hgt := rng.randf_range(2.6, 3.8)
		var menhir := _make_rock(Vector3(0.75, hgt * 0.5, 0.45), a + PI * 0.5, true)
		p.y = terrain.height_at(p.x, p.z) - 0.4
		menhir.position = p
		menhir.rotation.z = rng.randf_range(-0.06, 0.06)
		add_child(menhir)
		decorations.append(menhir)
	var altar := _make_rock(Vector3(1.6, 0.45, 1.0), 0.3, true)
	altar.position = Vector3(circle2.x, ch - 0.1, circle2.y)
	add_child(altar)
	decorations.append(altar)
	terrain.paint_dirt(Vector3(circle2.x, 0, circle2.y), 12.0, 0.35)

	# --- Bachläufe mit Fröschen
	var stream_pts: Array = []
	tries = 0
	while stream_pts.size() < 4 and tries < 3000:
		tries += 1
		var x := rng.randf_range(-150.0, 100.0)
		var z := rng.randf_range(-170.0, 170.0)
		var p2 := Vector2(x, z)
		if not _land_ok(x, z, 2.4, 9.0, 0.12) or p2.distance_to(start2) < 48.0:
			continue
		if not _far_from(p2, tree_pts, 7.0) or not _far_from(p2, stream_pts, 45.0) or not _far_from(p2, rock_pts, 6.0):
			continue
		stream_pts.append(p2)
		var path := "res://assets/models/nature/bach%d.glb" % (1 + stream_pts.size() % 2)
		var bach := Game.make_model(path, "xz", 11.0, rng.randf() * 360.0, 220.0)
		var holder := Node3D.new()
		holder.position = Vector3(x, terrain.height_at(x, z) - 0.9, z)
		holder.set_meta("radius", 4.0)
		holder.set_meta("sink", 0.9)
		holder.add_child(bach)
		add_child(holder)
		blockers.append(holder)
		decorations.append(holder)
		reserved.append(p2)

	# --- Farne, Beerensträucher, Stümpfe (Deko)
	_scatter_deco("res://assets/models/nature/farn1.glb", "y", 1.0, 1.5, 160, 0.0, tree_pts, 9.0, 90.0, false)
	_scatter_deco("res://assets/models/nature/farn2.glb", "y", 0.8, 1.2, 90, 0.0, tree_pts, 9.0, 90.0, false)
	_scatter_deco("res://assets/models/nature/beerenstrauch.glb", "y", 1.4, 2.1, 55, -0.1, tree_pts, 12.0, 140.0, true)
	_scatter_deco("res://assets/models/nature/baumstuempfe.glb", "xz", 4.5, 6.0, 10, -0.1, tree_pts, 14.0, 180.0, true)
	_scatter_deco("res://assets/models/nature/baumstamm.glb", "xz", 1.2, 1.8, 18, -0.05, tree_pts, 10.0, 120.0, true)

	# Frösche
	for sp in stream_pts:
		for _k in 2:
			var a := Animal.new()
			a.name = "Frosch"
			add_child(a)
			var fp := Vector3(sp.x + rng.randf_range(-3.5, 3.5), 0.0, sp.y + rng.randf_range(-3.5, 3.5))
			fp.y = terrain.height_at(fp.x, fp.z)
			a.setup(self, "frosch", fp)
			animals.append(a)

	_spawn_grass(tree_pts)


func _scatter_deco(path: String, fit: String, smin: float, smax: float, count: int, sink: float, near: Array, near_d: float, vis: float, shadow: bool) -> void:
	var start2 := Vector2(terrain.start_pos.x, terrain.start_pos.z)
	var placed := 0
	var tries := 0
	while placed < count and tries < count * 40:
		tries += 1
		var base: Vector2 = near[rng.randi() % near.size()]
		var a := rng.randf() * TAU
		var d := rng.randf_range(2.5, near_d)
		var x := base.x + cos(a) * d
		var z := base.y + sin(a) * d
		if not _land_ok(x, z, 2.4, 24.0, 0.35) or Vector2(x, z).distance_to(start2) < 38.0:
			continue
		var m := Game.make_model(path, fit, rng.randf_range(smin, smax), rng.randf() * 360.0, vis)
		m.position = Vector3(x, terrain.height_at(x, z) + sink, z)
		m.set_meta("sink", -sink)
		Game.set_shadow(m, shadow)
		add_child(m)
		decorations.append(m)
		placed += 1


func _spawn_grass(tree_pts: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var g := RandomNumberGenerator.new()
	g.seed = 5
	for _b in 9:
		var ang := g.randf() * TAU
		var off := Vector3(g.randf_range(-0.25, 0.25), 0, g.randf_range(-0.25, 0.25))
		var hgt := g.randf_range(0.35, 0.75)
		var wid := g.randf_range(0.05, 0.09)
		var side := Vector3(cos(ang), 0, sin(ang)) * wid
		var lean := Vector3(-sin(ang), 0, cos(ang)) * g.randf_range(-0.15, 0.15)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0, 0))
		st.add_vertex(off - side)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(1, 0))
		st.add_vertex(off + side)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(0.5, 1))
		st.add_vertex(off + lean + Vector3.UP * hgt)
	var mesh := st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/grass.gdshader")
	mesh.surface_set_material(0, mat)

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	var xforms: Array = []
	var tries := 0
	while xforms.size() < 18000 and tries < 120000:
		tries += 1
		var x := rng.randf_range(-200.0, 140.0)
		var z := rng.randf_range(-200.0, 200.0)
		var h := terrain.height_at(x, z)
		if h < 2.3 or h > 20.0 or terrain.slope_at(x, z) > 0.22 or not terrain.in_bounds(x, z, 22.0):
			continue
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.7, 1.4))
		xforms.append(Transform3D(b, Vector3(x, h - 0.05, z)))
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		var v := rng.randf_range(0.8, 1.15)
		mm.set_instance_color(i, Color(v, v * rng.randf_range(0.95, 1.05), v * 0.9))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Gras"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_rock_assets() -> void:
	_rock_mat = StandardMaterial3D.new()
	_rock_mat.albedo_texture = load("res://assets/textures/terrain/rock_albedo.jpg")
	_rock_mat.albedo_color = Color(0.82, 0.86, 0.8)
	_rock_mat.uv1_triplanar = true
	_rock_mat.uv1_world_triplanar = true
	_rock_mat.uv1_scale = Vector3(0.18, 0.18, 0.18)
	_rock_mat.roughness = 0.95
	for s in 5:
		var sm := SphereMesh.new()
		sm.radial_segments = 16
		sm.rings = 9
		var arrays := sm.get_mesh_arrays()
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nz := FastNoiseLite.new()
		nz.seed = 100 + s
		nz.frequency = 0.9
		for i in verts.size():
			var v := verts[i]
			var d := 1.0 + nz.get_noise_3dv(v * 1.4) * 0.38
			v *= d
			if v.y < -0.25:
				v.y = -0.25 + (v.y + 0.25) * 0.4
			verts[i] = v
		arrays[Mesh.ARRAY_VERTEX] = verts
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var st := SurfaceTool.new()
		st.create_from(am, 0)
		st.deindex()
		st.generate_normals()
		var mesh := st.commit()
		mesh.surface_set_material(0, _rock_mat)
		_rock_meshes.append(mesh)


func _make_rock(size: Vector3, yaw: float, tall := false) -> Node3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _rock_meshes[rng.randi() % _rock_meshes.size()]
	mi.scale = size
	mi.position.y = size.y * (0.7 if tall else 0.3)
	var n := Node3D.new()
	n.rotation.y = yaw
	n.add_child(mi)
	return n


func _spawn_colony() -> void:
	var p := terrain.start_pos
	p.y = terrain.height_at(p.x, p.z)
	var rh := spawn_building("rathaus", p, 0.0, true)
	terrain.paint_dirt(p, 13.0, 1.0)
	# Trampelpfad Richtung Strand
	for i in 9:
		var q := p + Vector3(6.0 + i * 4.0, 0, 9.0 + sin(i * 0.8) * 1.5)
		terrain.paint_dirt(q, 2.6, 0.7)
	var front := p + Vector3(-2.5, 0, rh.radius + 4.0)
	var types := ["holzfaeller", "holzfaeller", "goldgraeber", "goldgraeber", "krieger", "jaeger"]
	for i in types.size():
		var q := front + Vector3((i / 2) * 2.4, 0, (i % 2) * 2.4)
		q.y = terrain.height_at(q.x, q.z)
		var u := spawn_unit(types[i], q)
		u.rotation.y = 0.0


func _spawn_animals() -> void:
	var herds := 0
	var tries := 0
	while herds < 4 and tries < 2000:
		tries += 1
		var x := rng.randf_range(-170.0, 90.0)
		var z := rng.randf_range(-170.0, 170.0)
		if not _land_ok(x, z, 3.0, 18.0, 0.25):
			continue
		if Vector2(x, z).distance_to(Vector2(terrain.start_pos.x, terrain.start_pos.z)) < 70.0:
			continue
		herds += 1
		for _k in rng.randi_range(2, 3):
			_spawn_deer(Vector3(x + rng.randf_range(-6, 6), 0, z + rng.randf_range(-6, 6)))


func _spawn_deer(p: Vector3) -> void:
	p.y = terrain.height_at(p.x, p.z)
	var a := Animal.new()
	a.name = "Reh"
	add_child(a)
	a.setup(self, "reh", p)
	animals.append(a)


# ====================================================================== Entitäten
func spawn_unit(type: String, pos: Vector3) -> Unit:
	var u := Unit.new()
	u.name = Game.UNITS[type].name
	add_child(u)
	u.setup(self, type, pos)
	units.append(u)
	if hud:
		hud.refresh_top()
	return u


func spawn_building(type: String, pos: Vector3, yaw: float, built: bool) -> Building:
	var b := Building.new()
	b.name = Game.BUILDINGS[type].name
	add_child(b)
	b.setup(self, type, pos, yaw, built)
	buildings.append(b)
	_obstacles_dirty = true
	return b


func spawn_trained_unit(type: String, b: Building) -> void:
	var dir := Vector3(sin(b.rotation.y), 0, cos(b.rotation.y))
	var p := b.global_position + dir * (b.radius + 2.0) + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
	p.y = terrain.height_at(p.x, p.z)
	var u := spawn_unit(type, p)
	u.rotation.y = b.rotation.y
	if b.has_rally:
		u.cmd_move(b.rally)
	Game.notify("%s ist bereit." % u.display_name)


func remove_building(b: Building) -> void:
	buildings.erase(b)
	selected.erase(b)
	_obstacles_dirty = true
	b.queue_free()
	hud.on_selection_changed()


func on_building_complete(_b: Building) -> void:
	hud.on_selection_changed()
	hud.refresh_top()


func on_resource_depleted(r: ResourceNode) -> void:
	resources.erase(r)
	selected.erase(r)
	_obstacles_dirty = true
	if r.res_type == "gold":
		Game.notify("Eine Goldmine ist erschöpft.")


func on_animal_died(a: Animal) -> void:
	animals.erase(a)
	selected.erase(a)


func obstacles() -> Array:
	if _obstacles_dirty:
		_obstacles = []
		_obstacles.append_array(buildings)
		for r in resources:
			if r.res_type == "gold" or r.radius > 2.0:
				_obstacles.append(r)
		for bl in blockers:
			_obstacles.append(_Blocker.new(bl))
		_obstacles_dirty = false
	return _obstacles


## Leichtgewichtiger Hindernis-Wrapper für Deko-Objekte.
class _Blocker:
	var node: Node3D
	var radius := 1.0
	var global_position: Vector3
	func _init(n: Node3D) -> void:
		node = n
		radius = n.get_meta("radius", 1.0)
		global_position = n.global_position


func nearest_deposit(p: Vector3, rtype: String) -> Building:
	var best: Building = null
	var bd := INF
	for b in buildings:
		if b.complete and rtype in b.def.get("deposit", []):
			var d: float = b.global_position.distance_squared_to(p)
			if d < bd:
				bd = d
				best = b
	return best


func nearest_resource(p: Vector3, rtype: String, max_d: float) -> ResourceNode:
	var best: ResourceNode = null
	var bd := max_d * max_d
	for r in resources:
		if r.res_type == rtype and not r.depleted:
			var d: float = r.global_position.distance_squared_to(p)
			if d < bd:
				bd = d
				best = r
	return best


func shoot_arrow(from: Vector3, target: Node3D, on_hit: Callable) -> void:
	var a: Node3D = load("res://scripts/arrow.gd").new()
	add_child(a)
	a.setup(from, target, on_hit)


func nearest_prey(p: Vector3, max_d: float) -> Node3D:
	var best: Node3D = null
	var bd := max_d * max_d
	for a in animals:
		if a.type == "reh" and not a.dead:
			var d: float = a.global_position.distance_squared_to(p)
			if d < bd:
				bd = d
				best = a
	return best


## Knopf „Gold abbauen“ / „Holz fällen“ / „Jagen“: nächstes Ziel automatisch.
func auto_work(kind: String) -> void:
	var count := 0
	for u in selected_units():
		if kind == "jagen" and u.def.get("hunts", false):
			var prey := nearest_prey(u.global_position, 200.0)
			if prey:
				u.cmd_attack(prey)
				count += 1
		elif u.def.gathers == kind:
			var r := nearest_resource(u.global_position, kind, 250.0)
			if r:
				u.cmd_gather(r)
				_flash_target(r)
				count += 1
	if count == 0:
		Game.notify("Kein passendes Ziel in der Nähe.")
	else:
		Game.notify(_order_text(kind, count))


func _order_text(kind: String, n: int) -> String:
	var what: String = {"gold": "graben Gold", "holz": "fällen Holz", "jagen": "gehen jagen"}.get(kind, "arbeiten")
	return "%d %s – alle %d s geht's zum Lager, dann weiter." % [n, what, int(Unit.WORK_TIME)] if kind != "jagen" else "%d %s – Beute kommt zum Rathaus, dann weiter." % [n, what]


func _flash_target(t: Node3D) -> void:
	if not is_instance_valid(t) or not t.has_method("set_selected"):
		return
	t.ring.visible = true
	var tw := t.create_tween()
	tw.tween_property(t.ring, "scale", Vector3(1.25, 1, 1.25), 0.15)
	tw.tween_property(t.ring, "scale", Vector3.ONE, 0.15)
	tw.tween_property(t.ring, "scale", Vector3(1.25, 1, 1.25), 0.15)
	tw.tween_property(t.ring, "scale", Vector3.ONE, 0.15)
	tw.tween_callback(func(): if is_instance_valid(t): t.ring.visible = t.selected)


## Kann die aktuelle Auswahl mit diesem Ziel etwas anfangen?
func action_for(target: Node3D) -> String:
	if target == null:
		return ""
	var su := selected_units()
	if su.is_empty():
		return ""
	match target.kind:
		"resource":
			for u in su:
				if u.def.gathers == target.res_type:
					return "Gold abbauen" if target.res_type == "gold" else "Holz fällen"
		"animal":
			if target.type == "reh" and not target.dead:
				for u in su:
					if u.def.get("hunts", false):
						return "Jagen"
		"building":
			if not target.complete:
				for u in su:
					if u.def.can_build:
						return "Weiterbauen"
	return ""


func population() -> int:
	return units.size()


func queued_population() -> int:
	var n := 0
	for b in buildings:
		n += b.queue.size()
	return n


func make_ring(radius: float, color: Color, thickness := 0.1) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(radius * 2.0, radius * 2.0)
	mi.mesh = pm
	var m := ShaderMaterial.new()
	m.shader = _ring_shader
	m.set_shader_parameter("col", color)
	m.set_shader_parameter("thickness", thickness)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func float_text(pos: Vector3, text: String, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.font_size = 56
	l.pixel_size = 0.02
	l.outline_size = 12
	l.modulate = color.lightened(0.25)
	l.position = pos
	add_child(l)
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", pos.y + 3.0, 1.8)
	tw.tween_property(l, "modulate:a", 0.0, 1.8).set_delay(0.6)
	tw.chain().tween_callback(l.queue_free)


var _follow := ""


func _process(delta: float) -> void:
	if _follow == "":
		_follow = Game.user_arg("--follow=")
		if _follow == "":
			_follow = "-"
	if _follow != "-":
		for u in units:
			if u.type == _follow:
				rig.focus = rig.focus.lerp(u.global_position, 0.2)
				rig.target_dist = 26.0
				break
	# Rahmen beenden, falls die Maustaste über dem HUD losgelassen wurde
	if dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		dragging = false
		hud.set_drag_rect(Rect2())
		var mp := get_viewport().get_mouse_position()
		if (mp - drag_start).length() >= 6.0:
			_box_select(Rect2(drag_start, mp - drag_start).abs(), Input.is_key_pressed(KEY_SHIFT))
	if move_marker.visible:
		_marker_t -= delta
		var s := 0.4 + _marker_t
		move_marker.scale = Vector3(s, 1, s)
		if _marker_t <= 0.0:
			move_marker.visible = false
	# Wild nachwachsen lassen
	deer_timer += delta
	if deer_timer > 45.0:
		deer_timer = 0.0
		var deer := 0
		for a in animals:
			if a.type == "reh":
				deer += 1
		if deer < 7:
			for _i in 20:
				var x := rng.randf_range(-170.0, 60.0)
				var z := rng.randf_range(-170.0, 170.0)
				if _land_ok(x, z, 3.0, 18.0, 0.25) and Vector2(x, z).distance_to(Vector2(terrain.start_pos.x, terrain.start_pos.z)) > 80.0:
					_spawn_deer(Vector3(x, 0, z))
					break


# ====================================================================== Steuerung
func ground_at_mouse(mp: Vector2) -> Variant:
	var cam := rig.cam
	return terrain.raycast(cam.project_ray_origin(mp), cam.project_ray_normal(mp))


func pickables() -> Array:
	var out: Array = []
	for u in units:
		if u.visible:
			out.append(u)
	out.append_array(animals.filter(func(a): return not a.dead))
	out.append_array(buildings)
	out.append_array(resources)
	return out


func pick_entity(mp: Vector2) -> Node3D:
	var cam := rig.cam
	var best: Node3D = null
	var best_score := INF
	var right := cam.global_basis.x
	for e in pickables():
		var pos: Vector3 = e.global_position
		if cam.is_position_behind(pos):
			continue
		var b := cam.unproject_position(pos)
		var t := cam.unproject_position(pos + Vector3.UP * e.pick_height)
		var r := maxf((cam.unproject_position(pos + right * e.radius) - b).length(), 9.0)
		var minx := minf(b.x, t.x) - r
		var maxx := maxf(b.x, t.x) + r
		var miny := minf(b.y, t.y) - r * 0.3
		var maxy := maxf(b.y, t.y) + r * 0.4
		if mp.x < minx or mp.x > maxx or mp.y < miny or mp.y > maxy:
			continue
		var prio := 0.0
		match e.kind:
			"unit": prio = 0.0
			"animal": prio = 5.0
			"building": prio = 20.0
			"resource": prio = 30.0
		var score: float = cam.global_position.distance_to(pos) + prio
		if score < best_score:
			best_score = score
			best = e
	return best


func set_selection(list: Array) -> void:
	for e in selected:
		if is_instance_valid(e):
			e.set_selected(false)
	selected = []
	for e in list:
		if is_instance_valid(e) and not selected.has(e):
			selected.append(e)
			e.set_selected(true)
	hud.on_selection_changed()


func selected_units() -> Array:
	return selected.filter(func(e): return is_instance_valid(e) and e.kind == "unit")


func _unhandled_input(event: InputEvent) -> void:
	if paused:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if build_type != "":
					_try_place(mb.shift_pressed)
				else:
					dragging = true
					drag_start = mb.position
					if mb.double_click:
						_select_same_type(mb.position)
						dragging = false
			elif dragging:
				dragging = false
				hud.set_drag_rect(Rect2())
				if (mb.position - drag_start).length() < 6.0:
					_click_select(mb.position, mb.shift_pressed)
				else:
					_box_select(Rect2(drag_start, mb.position - drag_start).abs(), mb.shift_pressed)
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if build_type != "":
				cancel_build()
			else:
				command_at(mb.position)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if dragging:
			hud.set_drag_rect(Rect2(drag_start, mm.position - drag_start).abs())
		if build_type != "":
			_update_ghost(mm.position)
		else:
			var he := pick_entity(mm.position)
			hud.set_hover(he, action_for(he))
			Input.set_default_cursor_shape(Input.CURSOR_POINTING_HAND if action_for(he) != "" else Input.CURSOR_ARROW)
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		match k.physical_keycode:
			KEY_ESCAPE:
				if build_type != "":
					cancel_build()
				elif selected.size() > 0:
					set_selection([])
				else:
					hud.toggle_pause()
			KEY_R:
				if build_type != "":
					ghost_yaw += PI * 0.25
					_update_ghost(get_viewport().get_mouse_position())
			KEY_H:
				for b in buildings:
					if b.type == "rathaus":
						rig.center_on(b.global_position)
						break
			KEY_F1:
				hud.toggle_help()
			KEY_F5:
				save_game()
			KEY_F9:
				reload_with_save()
			KEY_F11:
				var w := get_window()
				w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN or w.mode == Window.MODE_EXCLUSIVE_FULLSCREEN else Window.MODE_FULLSCREEN


func _click_select(mp: Vector2, add: bool) -> void:
	var e := pick_entity(mp)
	if e != null and action_for(e) != "":
		command_target(e, ground_at_mouse(mp))
		return
	if e == null:
		if not add:
			set_selection([])
		return
	if add and e.kind == "unit":
		var list := selected_units()
		if list.has(e):
			list.erase(e)
		else:
			list.append(e)
		set_selection(list)
	else:
		set_selection([e])


func _select_same_type(mp: Vector2) -> void:
	var e := pick_entity(mp)
	if e == null or e.kind != "unit":
		return
	var vs := get_viewport().get_visible_rect()
	var list: Array = []
	for u in units:
		if u.visible and u.type == e.type and not rig.cam.is_position_behind(u.global_position) and vs.has_point(rig.cam.unproject_position(u.global_position)):
			list.append(u)
	set_selection(list)


func _box_select(r: Rect2, add: bool) -> void:
	var list: Array = selected_units() if add else []
	for u in units:
		if not u.visible or rig.cam.is_position_behind(u.global_position):
			continue
		if r.has_point(rig.cam.unproject_position(u.global_position + Vector3.UP * 0.9)) and not list.has(u):
			list.append(u)
	set_selection(list)


func command_at(mp: Vector2) -> void:
	var target := pick_entity(mp)
	var gp = ground_at_mouse(mp)
	command_target(target, gp)


func command_target(target: Node3D, gp) -> void:
	var su := selected_units()
	if su.is_empty():
		# Sammelpunkt für ausgewähltes Gebäude
		if selected.size() == 1 and selected[0].kind == "building" and gp != null:
			selected[0].rally = gp
			selected[0].has_rally = true
			_show_marker(gp)
			Game.notify("Sammelpunkt gesetzt.")
		return
	var movers: Array = []
	if target != null and target.kind == "resource":
		for u in su:
			if not u.cmd_gather(target):
				movers.append(u)
		if movers.size() == su.size():
			Game.notify("Diese Einheit kann hier nicht arbeiten.")
		else:
			_flash_target(target)
			Game.notify(_order_text(target.res_type, su.size() - movers.size()))
	elif target != null and target.kind == "building":
		for u in su:
			if not target.complete:
				if not u.cmd_build(target):
					movers.append(u)
			elif u.carry > 0 and u.carry_type in target.def.get("deposit", []):
				u.cmd_return()
			else:
				movers.append(u)
	elif target != null and target.kind == "animal" and target.type == "reh":
		var n := 0
		for u in su:
			if u.cmd_attack(target):
				n += 1
			else:
				movers.append(u)
		if n > 0:
			_flash_target(target)
			Game.notify(_order_text("jagen", n))
	else:
		movers = su
	if movers.is_empty() or gp == null:
		if gp != null:
			_show_marker(gp)
		return
	var n := movers.size()
	var cols := int(ceil(sqrt(n)))
	var sp := 2.2
	for i in n:
		var cx: float = float(i % cols) - (cols - 1) * 0.5
		var cz: float = float(i / cols) - (ceilf(float(n) / cols) - 1.0) * 0.5
		var p: Vector3 = gp + Vector3(cx * sp, 0, cz * sp)
		p.y = terrain.height_at(p.x, p.z)
		movers[i].cmd_move(p)
	_show_marker(gp)


func _show_marker(p: Vector3) -> void:
	move_marker.global_position = p + Vector3.UP * 0.15
	move_marker.visible = true
	_marker_t = 0.6


func stop_selected() -> void:
	for u in selected_units():
		u.cmd_stop()


# ---------------------------------------------------------------------- Bauen
func start_build(type: String) -> void:
	cancel_build()
	var d: Dictionary = Game.BUILDINGS[type]
	if not Game.can_afford(d.cost):
		Game.pay(d.cost)  # zeigt die fehlenden Rohstoffe an
		return
	build_type = type
	ghost = Game.make_model(d.model, "xz", d.fit, d.yaw)
	ghost_mat = ShaderMaterial.new()
	ghost_mat.shader = _ghost_shader
	for mi in Game.model_meshes(ghost):
		mi.material_override = ghost_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var r := make_ring(d.radius + 1.2, Color(1, 1, 1, 0.8), 0.05)
	r.position.y = 0.3
	ghost.add_child(r)
	add_child(ghost)
	_update_ghost(get_viewport().get_mouse_position())
	Game.notify("%s platzieren – Linksklick bauen, R drehen, Rechtsklick abbrechen" % d.name)


func cancel_build() -> void:
	if ghost:
		ghost.queue_free()
		ghost = null
	build_type = ""


func _update_ghost(mp: Vector2) -> void:
	if ghost == null:
		return
	var gp = ground_at_mouse(mp)
	if gp == null:
		ghost.visible = false
		ghost_ok = false
		return
	ghost.visible = true
	ghost.global_position = gp
	ghost.rotation.y = ghost_yaw
	ghost_reason = _placement_problem(build_type, gp)
	ghost_ok = ghost_reason == ""
	ghost_mat.set_shader_parameter("col", Color(0.35, 1.0, 0.45, 0.45) if ghost_ok else Color(1.0, 0.3, 0.25, 0.45))
	hud.set_hint(ghost_reason if not ghost_ok else "Linksklick: bauen  (Shift: mehrere)   R: drehen   Rechtsklick: abbrechen")


func _placement_problem(type: String, p: Vector3) -> String:
	var r: float = Game.BUILDINGS[type].radius
	if not terrain.in_bounds(p.x, p.z, 30.0):
		return "Zu nah am Kartenrand"
	var hmin := INF
	var hmax := -INF
	for i in 12:
		var a := TAU * i / 12.0
		for rr in [r * 0.5, r]:
			var h := terrain.height_at(p.x + cos(a) * rr, p.z + sin(a) * rr)
			hmin = minf(hmin, h)
			hmax = maxf(hmax, h)
	if hmin < 0.9:
		return "Zu nah am Wasser"
	if hmax - hmin > 3.2:
		return "Gelände zu steil"
	for b in buildings:
		if Vector2(b.global_position.x - p.x, b.global_position.z - p.z).length() < b.radius + r + Game.BUILDING_GAP:
			return "Zu nah an einem Gebäude – %d m Abstand lassen, damit Einheiten durchkommen" % int(Game.BUILDING_GAP)
	for res in resources:
		if Vector2(res.global_position.x - p.x, res.global_position.z - p.z).length() < res.radius + r * 0.85:
			return "Bäume oder Mine im Weg"
	for bl in blockers:
		if Vector2(bl.global_position.x - p.x, bl.global_position.z - p.z).length() < float(bl.get_meta("radius", 1.0)) + r:
			return "Hindernis im Weg"
	return ""


func _try_place(keep: bool) -> void:
	if ghost == null or not ghost.visible:
		return
	if not ghost_ok:
		Game.notify(ghost_reason)
		return
	var d: Dictionary = Game.BUILDINGS[build_type]
	if not Game.pay(d.cost):
		cancel_build()
		return
	var p := ghost.global_position
	# Baugrund einebnen
	var avg := 0.0
	for i in 8:
		var a := TAU * i / 8.0
		avg += terrain.height_at(p.x + cos(a) * d.radius * 0.6, p.z + sin(a) * d.radius * 0.6)
	avg = (avg / 8.0 + terrain.height_at(p.x, p.z)) * 0.5
	terrain.flatten(p, d.radius + 1.0, avg)
	terrain.paint_dirt(p, d.radius + 3.5, 1.0)
	_resnap(p, d.radius + 10.0)
	p.y = avg
	var b := spawn_building(build_type, p, ghost_yaw, false)
	b.ground_h = avg
	var builders := selected_units().filter(func(u): return u.def.can_build)
	for u in builders:
		u.cmd_build(b)
	if builders.is_empty():
		Game.notify("Baustelle angelegt – schicke Arbeiter hin (Rechtsklick).")
	if not (keep and Game.can_afford(d.cost)):
		cancel_build()
		hud.set_hint("")
	hud.on_selection_changed()


func _resnap(p: Vector3, r: float) -> void:
	for n in decorations + units + animals:
		if not is_instance_valid(n):
			continue
		var np: Vector3 = n.global_position
		if Vector2(np.x - p.x, np.z - p.z).length() < r:
			var sink: float = n.get_meta("sink", 0.0) if n.has_meta("sink") else 0.0
			np.y = terrain.height_at(np.x, np.z) - sink
			n.global_position = np


# ====================================================================== Spielstand
func _v3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _a3(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func save_game() -> void:
	var d := {"version": 1, "res": Game.res.duplicate(),
		"camera": {"focus": _v3(rig.focus), "yaw": rig.yaw, "dist": rig.target_dist}}
	var bl := []
	for b in buildings:
		bl.append({"type": b.type, "pos": _v3(b.global_position), "yaw": b.rotation.y, "complete": b.complete,
			"progress": b.progress, "queue": b.queue.duplicate(), "train": b.train_progress,
			"rally": _v3(b.rally), "has_rally": b.has_rally, "ground_h": b.ground_h})
	d["buildings"] = bl
	var ul := []
	for u in units:
		var job := ""
		var target = null
		if u.hunting:
			job = "hunt"
		elif u.state in [Unit.S.TO_RESOURCE, Unit.S.GATHER, Unit.S.IN_MINE, Unit.S.TO_DEPOSIT] and u.last_resource != null and is_instance_valid(u.last_resource):
			job = "gather"
			target = resource_list.find(u.last_resource)
		elif u.state in [Unit.S.TO_BUILD, Unit.S.BUILD] and is_instance_valid(u.target_node):
			job = "build"
			target = buildings.find(u.target_node)
		elif u.state == Unit.S.MOVE:
			job = "move"
			target = _v3(u.target_pos)
		var pos: Vector3 = u.global_position
		if u.state == Unit.S.IN_MINE and is_instance_valid(u.target_node):
			pos = u.target_node.global_position + (pos - u.target_node.global_position).normalized() * (u.target_node.radius + 1.0)
		ul.append({"type": u.type, "pos": _v3(pos), "rot": u.rotation.y, "hp": u.hp,
			"carry": u.carry, "carry_type": u.carry_type, "job": job, "target": target})
	d["units"] = ul
	var amounts := []
	for r in resource_list:
		amounts.append(r.amount)
	d["resources"] = amounts
	var deer := []
	for a in animals:
		if a.type == "reh" and not a.dead:
			deer.append([a.global_position.x, a.global_position.z])
	d["deer"] = deer
	var f := FileAccess.open(Game.SAVE_PATH, FileAccess.WRITE)
	if f == null:
		Game.notify("Speichern fehlgeschlagen!")
		return
	f.store_string(JSON.stringify(d))
	Game.notify("Spiel gespeichert.")


func reload_with_save() -> void:
	if not Game.has_save():
		Game.notify("Kein Spielstand vorhanden.")
		return
	Game.pending_load = true
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/world.tscn")


func load_game() -> void:
	var f := FileAccess.open(Game.SAVE_PATH, FileAccess.READ)
	if f == null:
		return
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		Game.notify("Spielstand ist beschädigt.")
		return
	# Startkolonie entfernen
	for u in units:
		u.queue_free()
	units = []
	for b in buildings:
		b.queue_free()
	buildings = []
	Game.pop_cap = 0
	for k in d.res:
		Game.res[k] = int(d.res[k])
	# Gelände wie beim Bauen einebnen (einmal neu aufbauen)
	for bd in d.buildings:
		if bd.ground_h != null:
			var r: float = Game.BUILDINGS[bd.type].radius
			terrain.flatten(_a3(bd.pos), r + 1.0, float(bd.ground_h), false)
			terrain.paint_dirt(_a3(bd.pos), r + 3.5, 1.0)
	terrain.rebuild()
	_resnap(terrain.start_pos, 1000.0)
	for bd in d.buildings:
		var b := spawn_building(bd.type, _a3(bd.pos), float(bd.yaw), bool(bd.complete))
		b.ground_h = bd.ground_h
		if not b.complete:
			b.progress = float(bd.progress)
			b._update_construction()
		for q in bd.queue:
			b.queue.append(str(q))
		b.train_progress = float(bd.train)
		b.rally = _a3(bd.rally)
		b.has_rally = bool(bd.has_rally)
	var amounts: Array = d.resources
	for i in mini(amounts.size(), resource_list.size()):
		resource_list[i].set_amount(int(amounts[i]))
	for a in animals.duplicate():
		if a.type == "reh":
			animals.erase(a)
			a.queue_free()
	for p in d.deer:
		_spawn_deer(Vector3(p[0], 0, p[1]))
	for ud in d.units:
		var pos := _a3(ud.pos)
		pos.y = terrain.height_at(pos.x, pos.z)
		var u := spawn_unit(ud.type, pos)
		u.rotation.y = float(ud.rot)
		u.hp = int(ud.hp)
		u.carry = int(ud.carry)
		u.carry_type = str(ud.carry_type)
		u._update_carry()
		match str(ud.job):
			"hunt":
				u.hunting = true
				if u.carry > 0:
					u.state = Unit.S.TO_DEPOSIT
				else:
					u._find_new_prey()
			"gather":
				var idx := int(ud.target)
				if idx >= 0 and idx < resource_list.size():
					var keep := u.carry
					u.cmd_gather(resource_list[idx])
					u.carry = keep
					u._update_carry()
					if u.carry > 0:
						u.state = Unit.S.TO_DEPOSIT
			"build":
				var bi := int(ud.target)
				if bi >= 0 and bi < buildings.size():
					u.cmd_build(buildings[bi])
			"move":
				u.cmd_move(_a3(ud.target))
	rig.center_on(_a3(d.camera.focus))
	rig.yaw = float(d.camera.yaw)
	rig.target_dist = float(d.camera.dist)
	rig.dist = rig.target_dist
	_obstacles_dirty = true
	Game.resources_changed.emit()
	Game.notify("Spielstand geladen.")

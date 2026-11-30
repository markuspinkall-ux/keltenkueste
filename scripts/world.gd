extends Node3D
## Celtic Gods – Spielwelt der Göttersimulation:
## Inselwelt, fertiges Dorf mit eigenem Tagesablauf, Tag und Nacht, Glaube,
## Gotteshand zum Aufheben und Werfen von Dorfbewohnern und Steinen.

const MAP_SEED := 7311
const DAY_SECONDS := 480.0          # Echtzeit-Sekunden pro Spieltag
const FAITH_DECAY_PER_HOUR := 0.25  # Glaube sinkt langsam, wenn der Gott sich nicht zeigt

const NAMES := ["Brigid", "Cormac", "Aine", "Fergus", "Niamh", "Ronan", "Siobhan", "Declan", "Eithne",
	"Oisin", "Maeve", "Tadhg", "Grainne", "Bran", "Orla", "Colm", "Deirdre", "Lugh", "Saoirse", "Conall"]

# Dorfanlage relativ zum Dorfplatz: [Typ, x, z]
const VILLAGE := [
	["rathaus", 0, -6],
	["fachwerkhaus", -19, -14], ["fachwerkhaus", 19, -14], ["fachwerkhaus", -24, 8], ["fachwerkhaus", 24, 8],
	["fachwerkhof", -12, 30], ["fachwerkhof", 12, 30],
	["schmiede", 0, -29], ["holzlager", -33, -26], ["saegewerk", -36, 26], ["bauernhof", 36, 27],
]
const ROLES := ["holzfaeller", "holzfaeller", "holzfaeller", "goldgraeber", "goldgraeber", "jaeger", "jaeger",
	"bauer", "bauer", "bauer", "krieger", "krieger", "kind", "kind"]

var terrain: Terrain
var rig: CameraRig
var hud: Node
var hand: GodHand
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var env_res: Environment
var sky_mat: ProceduralSkyMaterial
var fire_light: OmniLight3D
var fire_particles: CPUParticles3D
var fire_lit := true
var _last_hour := 7.0
var rng := RandomNumberGenerator.new()

var units: Array = []          # Dorfbewohner
var buildings: Array = []
var resources: Array = []
var resource_list: Array = []
var animals: Array = []
var stones: Array = []
var fish_schools: Array = []
var blockers: Array = []
var decorations: Array = []
var selected: Array = []
var _obstacles: Array = []
var _obstacles_dirty := true

var _ring_shader: Shader
var _rock_meshes: Array = []
var _rock_mat: StandardMaterial3D
var campfire_pos := Vector3.ZERO
var deer_timer := 0.0
var paused := false
var cutscene := false
var quest: Quest              # aktuell aktiver Auftrag (immer nur einer)
var quest_index := 0
var carcasses: Array = []     # von der Gotteshand erlegte Rehe
## Auftragskette: [Skript, Rolle des Auftraggebers]. Der nächste erscheint erst nach dem vorigen.
const QUEST_CHAIN := [["res://scripts/quest_brother.gd", "bauer"], ["res://scripts/quest_hunter.gd", "jaeger"],
	["res://scripts/quest_boat.gd", "bauer"]]
var fishing_boat: FishingBoat
var past_givers: Array = []     # jeder Bewohner bittet nur einmal um Hilfe
var fisher_name := ""
const QUEST_PAUSE := 20.0      # Sekunden bis zum nächsten Auftrag


func _ready() -> void:
	Game.reset()
	rng.seed = MAP_SEED
	_ring_shader = load("res://shaders/ring.gdshader")

	terrain = Terrain.new()
	terrain.name = "Terrain"
	add_child(terrain)
	terrain.generate(MAP_SEED)

	_setup_environment()
	_setup_water()
	_build_rock_assets()
	_spawn_village()
	_spawn_nature()
	_spawn_stones()
	_spawn_fish()
	_spawn_animals()

	rig = CameraRig.new()
	rig.name = "CameraRig"
	rig.terrain = terrain
	rig.bounds = Terrain.HALF - 20.0
	rig.hidden_zones = [[Terrain.VALLEY, Terrain.RIDGE_R - 8.0, CLOUD_H + 10.0]]
	rig.edge_scroll = false
	add_child(rig)
	rig.center_on(terrain.start_pos + Vector3(0, 0, 8))

	hud = load("res://scripts/hud.gd").new()
	hud.name = "HUD"
	add_child(hud)
	hud.setup(self)

	hand = GodHand.new()
	hand.name = "Gotteshand"
	add_child(hand)
	hand.setup(self)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN

	_spawn_villagers()
	_setup_quest()

	Game.start_music()
	Game.start_coast_sounds()
	Game.notify("Dein Volk erwartet dich. Zeige ihm deine Macht!")

	if Game.pending_load:
		Game.pending_load = false
		load_game()
	var cam_arg := Game.user_arg("--cam=")
	if cam_arg != "":
		var c := cam_arg.split(";")
		rig.center_on(Vector3(float(c[0]), 0, float(c[1])))
		rig.dist = float(c[2])
		rig.target_dist = float(c[2])
		rig.yaw = deg_to_rad(float(c[3]))
		if c.size() > 4:
			rig.pitch_deg = float(c[4])
		rig.focus.y = terrain.height_at(float(c[0]), float(c[1]))
	var f_arg := Game.user_arg("--follow=")
	if f_arg != "":
		_follow_test(f_arg)
	var m_arg := Game.user_arg("--mouse=")
	if m_arg != "":
		var mm := m_arg.split(";")
		get_viewport().warp_mouse(Vector2(float(mm[0]), float(mm[1])))
	var h_arg := Game.user_arg("--hour=")
	if h_arg != "":
		Game.hour = float(h_arg)
	var qt := Game.user_arg("--questtest=")
	if qt != "":
		_quest_test.call_deferred(qt)
	if OS.get_cmdline_user_args().has("--handtest"):
		_hand_test.call_deferred()
	if OS.get_cmdline_user_args().has("--nohud"):
		hud.visible = false
		hand.set_process(false)
		hand.visible = false
	_update_daylight()


func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# ====================================================================== Dorf
func village_center() -> Vector3:
	return terrain.start_pos


func _spawn_village() -> void:
	var c := terrain.start_pos
	c.y = terrain.height_at(c.x, c.z)
	terrain.paint_dirt(c, 20.0, 0.9)
	for v in VILLAGE:
		var p := c + Vector3(float(v[1]), 0, float(v[2]))
		var r: float = Game.BUILDINGS[v[0]].radius
		var gh := terrain.height_at(p.x, p.z)
		terrain.flatten(p, r + 1.0, gh, false)
		terrain.paint_dirt(p, r + 3.0, 1.0)
		for k in 6:
			terrain.paint_dirt(p.lerp(c, k / 6.0), 2.2, 0.6)
	terrain.rebuild()
	for v in VILLAGE:
		var p := c + Vector3(float(v[1]), 0, float(v[2]))
		p.y = terrain.height_at(p.x, p.z)
		# Eingang zeigt zum Dorfplatz
		var yaw := atan2(c.x - p.x, c.z - p.z)
		var b := spawn_building(v[0], p, yaw, true)
		b.ground_h = p.y
	_spawn_campfire(c + Vector3(0, 0, 14))
	_spawn_plaza(c)
	_spawn_gate()
	_spawn_valley_clouds()


const CLOUD_H := 34.0


## Wolkendecke über dem Talkessel: Das Bestiarium bleibt verborgen, nur das Tor ist zu sehen.
func _spawn_valley_clouds() -> void:
	var v: Vector2 = Terrain.VALLEY
	var r: float = Terrain.RIDGE_R + 4.0
	var sh: Shader = load("res://shaders/wolkendecke.gdshader")
	var na := NoiseTexture2D.new()
	var fa := FastNoiseLite.new()
	fa.frequency = 0.012
	fa.fractal_octaves = 5
	na.noise = fa
	na.seamless = true
	var nb := NoiseTexture2D.new()
	var fb := FastNoiseLite.new()
	fb.seed = 7
	fb.frequency = 0.03
	nb.noise = fb
	nb.seamless = true
	var layers := [[CLOUD_H, 1.0, 1.0], [CLOUD_H + 5.0, 0.25, 0.94], [CLOUD_H + 10.0, 0.0, 0.86]]
	for l in layers:
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(r * 2.0 * float(l[2]), r * 2.0 * float(l[2]))
		pm.subdivide_width = 8
		pm.subdivide_depth = 8
		mi.mesh = pm
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("noise_a", na)
		m.set_shader_parameter("noise_b", nb)
		m.set_shader_parameter("density", l[1])
		m.set_shader_parameter("speed", 0.003 + float(l[1]) * 0.002)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(v.x, l[0], v.y)
		mi.name = "Wolkendecke"
		add_child(mi)


## Liegt der Punkt im verborgenen Talkessel (Bestiarium)?
func in_hidden_valley(x: float, z: float) -> bool:
	return Vector2(x, z).distance_to(Terrain.VALLEY) < Terrain.RIDGE_R - 6.0


## Das große Tor in der Schlucht zum Talkessel (Bestiarium). Vorerst verschlossen.
func _spawn_gate() -> void:
	var gp: Vector3 = terrain.gate_pos
	gp.y = terrain.height_at(gp.x, gp.z)
	var root := Node3D.new()
	root.name = "GrossesTor"
	root.position = gp
	add_child(root)
	var stone := StandardMaterial3D.new()
	var sn := NoiseTexture2D.new()
	var fn := FastNoiseLite.new()
	fn.frequency = 0.08
	sn.noise = fn
	sn.seamless = true
	stone.albedo_texture = sn
	stone.albedo_color = Color(0.62, 0.6, 0.56)
	stone.uv1_triplanar = true
	stone.uv1_scale = Vector3(0.35, 0.35, 0.35)
	stone.roughness = 0.95
	var wood := StandardMaterial3D.new()
	var wn := NoiseTexture2D.new()
	var wfn := FastNoiseLite.new()
	wfn.frequency = 0.02
	wn.noise = wfn
	wn.seamless = true
	wood.albedo_texture = wn
	wood.albedo_color = Color(0.42, 0.27, 0.15)
	wood.uv1_triplanar = true
	wood.uv1_scale = Vector3(0.05, 0.6, 0.05)
	wood.roughness = 0.85
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(0.16, 0.16, 0.17)
	iron.metallic = 0.8
	iron.roughness = 0.45
	var half: float = Terrain.GATE_HALF
	var H := 22.0
	var box := func(size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = mat
		mi.position = pos
		root.add_child(mi)
		return mi
	# Türme links und rechts, mit Zinnen
	for sgn in [-1.0, 1.0]:
		var tx: float = sgn * (half + 3.0)
		box.call(Vector3(7.5, H + 6.0, 8.0), Vector3(tx, (H + 6.0) * 0.5 - 2.0, 0), stone)
		for k in 3:
			box.call(Vector3(1.8, 2.2, 8.4), Vector3(tx - 2.6 + k * 2.6, H + 5.1, 0), stone)
	# Torbogen (Sturz) und Wehrgang darüber
	box.call(Vector3(half * 2.0 + 2.0, 5.0, 7.0), Vector3(0, H + 1.5, 0), stone)
	for k in 6:
		box.call(Vector3(1.6, 2.0, 7.4), Vector3(-half + 1.0 + k * (half * 2.0 - 2.0) / 5.0, H + 5.0, 0), stone)
	# Zwei riesige Torflügel aus Holz mit Eisenbändern und Ringen
	for sgn in [-1.0, 1.0]:
		var wx: float = sgn * half * 0.5
		box.call(Vector3(half - 0.15, H - 1.0, 1.2), Vector3(wx, (H - 1.0) * 0.5, 0.6), wood)
		for b in 4:
			box.call(Vector3(half - 0.3, 0.7, 1.45), Vector3(wx, 2.5 + b * 5.0, 0.6), iron)
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.75
		tm.outer_radius = 1.1
		ring.mesh = tm
		ring.material_override = iron
		ring.rotation.x = PI * 0.5
		ring.position = Vector3(sgn * 1.6, 8.5, 1.45)
		root.add_child(ring)
	# Mittelleiste über dem Spalt
	box.call(Vector3(0.6, H - 1.0, 1.6), Vector3(0, (H - 1.0) * 0.5, 0.7), iron)
	# Feuerschalen vor dem Tor
	for sgn in [-1.0, 1.0]:
		box.call(Vector3(1.6, 3.0, 1.6), Vector3(sgn * (half + 3.0), 1.5, 6.5), stone)
	var blk := Node3D.new()
	blk.position = gp + Vector3(0, 0, 0.5)
	blk.set_meta("radius", half + 2.0)
	add_child(blk)
	blockers.append(blk)
	decorations.append(root)


## Dorfmitte: Statue der Göttin auf einem Steinsockel und der Dorfbrunnen.
func _spawn_plaza(c: Vector3) -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.5, 0.49, 0.46)
	stone.roughness = 0.95
	# Statue
	var sp := c + Vector3(0, 0, 4.5)
	sp.y = terrain.height_at(sp.x, sp.z)
	terrain.paint_dirt(sp, 3.5, 1.0)
	var statue := Node3D.new()
	statue.name = "Statue"
	statue.position = sp
	add_child(statue)
	for k in 2:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(2.2 - k * 0.5, 0.45, 2.2 - k * 0.5)
		mi.mesh = bm
		mi.material_override = stone
		mi.position.y = 0.05 + k * 0.45
		statue.add_child(mi)
	var fig := Game.make_model("res://assets/models/village/statue.glb", "y", 4.2, 0.0)
	fig.position.y = 1.1
	statue.add_child(fig)
	statue.rotation.y = atan2(0.0, 1.0)   # blickt zum Lagerfeuer
	statue.set_meta("radius", 1.6)
	blockers.append(statue)
	decorations.append(statue)
	# Brunnen
	var wp := c + Vector3(-9, 0, 8)
	wp.y = terrain.height_at(wp.x, wp.z)
	terrain.paint_dirt(wp, 3.5, 1.0)
	var well := Node3D.new()
	well.name = "Brunnen"
	well.position = wp
	add_child(well)
	var wm := Game.make_model("res://assets/models/village/brunnen.glb", "xz", 3.0, 0.0)
	wm.position.y = -0.1
	well.add_child(wm)
	well.set_meta("radius", 1.8)
	blockers.append(well)
	decorations.append(well)


func _spawn_campfire(p: Vector3) -> void:
	p.y = terrain.height_at(p.x, p.z)
	campfire_pos = p
	terrain.paint_dirt(p, 5.0, 1.0)
	var root := Node3D.new()
	root.name = "Lagerfeuer"
	root.position = p
	add_child(root)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.32, 0.2, 0.12)
	for i in 6:
		var log_mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.16
		cm.bottom_radius = 0.18
		cm.height = 1.6
		log_mi.mesh = cm
		log_mi.material_override = wood
		var a := TAU * i / 6.0
		log_mi.position = Vector3(cos(a) * 0.35, 0.35, sin(a) * 0.35)
		log_mi.rotation = Vector3(0, -a, deg_to_rad(65))
		root.add_child(log_mi)
	for i in 10:
		var st := _make_rock(Vector3.ONE * 0.35, rng.randf() * TAU)
		var a2 := TAU * i / 10.0
		st.position = Vector3(cos(a2) * 1.4, -0.15, sin(a2) * 1.4)
		root.add_child(st)
	var fire := CPUParticles3D.new()
	fire.amount = 40
	fire.lifetime = 0.9
	fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	fire.emission_sphere_radius = 0.35
	fire.direction = Vector3.UP
	fire.spread = 15.0
	fire.initial_velocity_min = 1.2
	fire.initial_velocity_max = 2.4
	fire.gravity = Vector3(0, 1.0, 0)
	fire.scale_amount_min = 0.6
	fire.scale_amount_max = 1.2
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.85, 0.3, 1.0))
	grad.set_color(1, Color(0.9, 0.2, 0.05, 0.0))
	fire.color_ramp = grad
	var qm := QuadMesh.new()
	qm.size = Vector2(0.5, 0.5)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.vertex_color_use_as_albedo = true
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.material = fm
	fire.mesh = qm
	fire.position.y = 0.5
	root.add_child(fire)
	fire_particles = fire
	fire_light = OmniLight3D.new()
	fire_light.light_color = Color(1.0, 0.6, 0.25)
	fire_light.omni_range = 14.0
	fire_light.light_energy = 1.5
	fire_light.position.y = 1.5
	root.add_child(fire_light)
	var b := Node3D.new()
	b.position = p
	b.set_meta("radius", 2.0)
	add_child(b)
	blockers.append(b)


func _spawn_villagers() -> void:
	# Schlafplätze: Wohnhaus 3, Langhaus 5
	var beds: Array = []
	for b in buildings:
		var n := 3 if b.type == "fachwerkhaus" else (5 if b.type == "fachwerkhof" else 0)
		for _k in n:
			beds.append(b)
	for i in ROLES.size():
		var home: Node3D = beds[i % beds.size()]
		var dir := Vector3(sin(home.rotation.y), 0, cos(home.rotation.y))
		var p: Vector3 = home.global_position + dir * (home.radius + 2.0) + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
		p.y = terrain.height_at(p.x, p.z)
		var nm: String = NAMES[i % NAMES.size()]
		if ROLES[i] == "kind":
			nm = "Fionn" if i == ROLES.find("kind") else "Bran"
		spawn_villager(ROLES[i], p, home, nm)


## Eigene Figuren: jeder Bewohner mit eigenem Modell existiert nur einmal.
## Name -> [Modell, Größe, weiblich]
const VILLAGER_LOOKS := {
	"Eithne": ["res://assets/models/units/frau.glb", 2.4, true],
	"Aine": ["res://assets/models/units/frau2.glb", 2.4, true],
	"Niamh": ["res://assets/models/units/frau3.glb", 2.4, true],
	"Cormac": ["res://assets/models/units/mann1.glb", 2.5, false],
	"Aodh": ["res://assets/models/units/bruder.glb", 2.5, false],   # ertrinkender Bruder (Auftrag 1)
	"Fionn": ["res://assets/models/units/kind.glb", 1.45, false],
	"Bran": ["res://assets/models/units/kind2.glb", 1.5, false, 1.2, 0.25],
}


func spawn_villager(role: String, pos: Vector3, home: Node3D, nm: String) -> Villager:
	var v := Villager.new()
	v.name = nm
	if VILLAGER_LOOKS.has(nm):
		v.look_model = VILLAGER_LOOKS[nm][0]
		v.look_height = VILLAGER_LOOKS[nm][1]
		v.female = VILLAGER_LOOKS[nm][2]
		if VILLAGER_LOOKS[nm].size() > 4:
			v.arm_lower = VILLAGER_LOOKS[nm][3]
			v.fore_bend = VILLAGER_LOOKS[nm][4]
	add_child(v)
	v.setup_villager(self, role, pos, home, nm)
	units.append(v)
	return v


func population() -> int:
	return units.size()


func gathering_spot() -> Vector3:
	var a := rng.randf() * TAU
	var r := rng.randf_range(3.5, 8.0)
	var p := campfire_pos + Vector3(cos(a) * r, 0, sin(a) * r)
	p.y = terrain.height_at(p.x, p.z)
	return p


func patrol_point() -> Vector3:
	var a := rng.randf() * TAU
	var r := rng.randf_range(30.0, 80.0)
	var p := village_center() + Vector3(cos(a) * r, 0, sin(a) * r)
	p.y = terrain.height_at(p.x, p.z)
	return p


func nearest_building(p: Vector3, type: String) -> Building:
	var best: Building = null
	var bd := INF
	for b in buildings:
		if b.type == type and b.complete:
			var d: float = b.global_position.distance_squared_to(p)
			if d < bd:
				bd = d
				best = b
	return best


## Zerstörtes Gebäude, an dem noch Platz für einen Handwerker ist.
func repair_site_for(v: Node3D) -> Building:
	for b in buildings:
		if b.complete:
			continue
		var n := 0
		for u in units:
			if u != v and u.target_node == b and u.state in [Unit.S.TO_BUILD, Unit.S.BUILD]:
				n += 1
		if n < 3:
			return b
	return null


func on_building_complete(b: Node3D) -> void:
	Game.notify("%s wurde wieder aufgebaut." % b.display_name)


func on_resource_depleted(r: ResourceNode) -> void:
	resources.erase(r)
	_obstacles_dirty = true


func on_resource_regrown(r: ResourceNode) -> void:
	if not resources.has(r):
		resources.append(r)
	_obstacles_dirty = true


func _spawn_fish() -> void:
	# Schwärme im Meer rund um die Startinsel und bei den anderen Inseln
	var start2 := Vector2(terrain.start_pos.x, terrain.start_pos.z)
	var pts: Array = []
	var tries := 0
	while pts.size() < 26 and tries < 12000:
		tries += 1
		var x := rng.randf_range(-Terrain.HALF, Terrain.HALF)
		var z := rng.randf_range(-Terrain.HALF, Terrain.HALF)
		if pts.size() < 9:
			var a := rng.randf() * TAU
			var r := rng.randf_range(190.0, 300.0)
			x = start2.x + cos(a) * r
			z = start2.y + sin(a) * r
		var h := terrain.height_at(x, z)
		if h > -2.5 or h < -12.5 or not terrain.in_bounds(x, z, 12.0) or not _far_from(Vector2(x, z), pts, 35.0):
			continue
		pts.append(Vector2(x, z))
		var f := FishSchool.new()
		f.name = "Fischschwarm"
		f.position = Vector3(x, Game.SEA_LEVEL, z)
		add_child(f)
		f.setup(self)
		fish_schools.append(f)


func fish_under(p: Vector3, r: float) -> Node3D:
	var best: Node3D = null
	var bd := INF
	for f in fish_schools:
		if f.depleted:
			continue
		var d := Vector2(f.global_position.x - p.x, f.global_position.z - p.z).length()
		if d < f.radius + r and d < bd:
			bd = d
			best = f
	return best


func on_animal_died(a: Animal) -> void:
	animals.erase(a)


func _spawn_animals() -> void:
	# Zwei Herden auf der Startinsel, weitere auf den anderen Inseln
	var start2 := Vector2(terrain.start_pos.x, terrain.start_pos.z)
	var herds := 0
	var tries := 0
	while herds < 16 and tries < 9000:
		tries += 1
		var x := rng.randf_range(-Terrain.HALF + 5.0, Terrain.HALF - 5.0)
		var z := rng.randf_range(-Terrain.HALF + 5.0, Terrain.HALF - 5.0)
		if not _land_ok(x, z, 3.0, 18.0, 0.25):
			continue
		var d := Vector2(x, z).distance_to(start2)
		if herds < 4:
			if d < 58.0 or terrain.island_of(x, z) != 0:
				continue
		elif d < 70.0:
			continue
		herds += 1
		for _k in rng.randi_range(2, 3):
			_spawn_deer(Vector3(x + rng.randf_range(-6, 6), 0, z + rng.randf_range(-6, 6)))


# ====================================================================== Aufträge / Filmszenen
func _setup_quest() -> void:
	_start_quest(0)


## Startet Auftrag Nr. idx der Kette (vorheriger Auftrag wird entfernt).
func _start_quest(idx: int) -> void:
	if quest and is_instance_valid(quest):
		if quest.state == "fertig":
			quest.queue_free()
		else:
			quest.abort()
	quest = null
	quest_index = idx
	if idx >= QUEST_CHAIN.size():
		return
	var role: String = QUEST_CHAIN[idx][1]
	var giver: Villager = null
	var best := INF
	for u in units:
		if u.role == role and u.quest_role == "" and u.vmode != Villager.V.DEAD and not past_givers.has(u.villager_name):
			var d: float = u.global_position.distance_to(village_center())
			if d < best:
				best = d
				giver = u
	if giver == null:
		return
	past_givers.append(giver.villager_name)
	quest = load(QUEST_CHAIN[idx][0]).new()
	quest.name = "Auftrag_%d" % (idx + 1)
	add_child(quest)
	quest.setup(self, giver)


func on_quest_finished(q: Quest) -> void:
	if q != quest:
		return
	quest_index += 1
	if quest_index >= QUEST_CHAIN.size():
		return
	var idx := quest_index
	await get_tree().create_timer(QUEST_PAUSE).timeout
	if quest_index == idx and (quest == null or quest.state == "fertig"):
		_start_quest(idx)
		Game.notify("Jemand im Dorf hat ein Anliegen an dich – achte auf das goldene „!“.")


# ---------------------------------------------------------------- Erlegte Rehe (Gotteshand)
func on_carcass_landed(a: Node3D) -> void:
	# Läuft ein Auftrag, der Rehe sammelt, übernimmt er die Übergabe
	if quest and quest.has_method("wants_carcasses") and quest.wants_carcasses():
		return
	if Vector2(a.global_position.x - village_center().x, a.global_position.z - village_center().z).length() > 60.0:
		return
	Game.add_res("nahrung", 40)
	Game.add_alignment(2.0)
	Game.add_faith(0.5)
	float_text(a.global_position + Vector3.UP * 3.0, "+40 Nahrung (Reh)", Game.RES_COLORS["nahrung"])
	world_text_faith(a.global_position + Vector3.UP * 1.5, 0.5, 2.0)
	a._remove_carcass(false)


var _cam_before: Array = []


func begin_cutscene() -> void:
	_cam_before = [rig.focus, rig.target_dist]
	cutscene = true
	rig.locked = true
	if hand:
		hand.visible = false
		hand.set_process(false)
		if hand.hover and is_instance_valid(hand.hover):
			hand.hover.set_selected(false)
		hand.hover = null
	hud.set_cinematic(true)


func end_cutscene() -> void:
	cutscene = false
	rig.locked = false
	if hand:
		hand.set_process(true)
		hand.visible = true
	hud.set_cinematic(false)


## Kamera fährt zurück an die Stelle, an der sie vor der Filmszene stand
## (das Ziel wurde gezeigt – suchen muss der Spieler selbst).
func cine_back(dur := 2.0) -> void:
	if _cam_before.is_empty():
		return
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(rig, "focus", _cam_before[0], dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(rig, "target_dist", _cam_before[1], dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(rig, "dist", _cam_before[1], dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished


## Kamerafahrt zu einem Punkt; wartet, bis die Fahrt beendet ist.
func cine_to(p: Vector3, dist: float, dur: float) -> void:
	var target := Vector3(p.x, maxf(terrain.height_at(p.x, p.z), Game.SEA_LEVEL), p.z)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(rig, "focus", target, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(rig, "target_dist", dist, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(rig, "dist", dist, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished


## Testablauf (nur mit --questtest=lebend|tot): spielt den Auftrag durch und fotografiert jede Szene.
func _quest_test(mode: String) -> void:
	if mode == "jaeger":
		await _quest_test_hunter()
		return
	if mode == "boot":
		await _quest_test_boat()
		return
	if mode == "greifen":
		await _pick_test()
		return
	var dir := "/tmp/quest_" + mode
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().create_timer(1.0).timeout
	var g: Villager = quest.giver
	g.cmd_stop()
	rig.center_on(g.global_position + Vector3(0, 0, 4))
	rig.target_dist = 24.0
	rig.dist = 24.0
	await get_tree().create_timer(1.2).timeout
	var sp := rig.cam.unproject_position(g.global_position + Vector3.UP * 1.4)
	get_viewport().warp_mouse(sp)
	await get_tree().create_timer(0.8).timeout
	await Game.snap(dir + "/01_ausrufezeichen.png")
	quest.snap_prefix = dir + "/szene"
	quest.auto_advance = 0.3
	quest._snap_i = 1
	await quest.start()
	await get_tree().create_timer(0.8).timeout
	await Game.snap(dir + "/07_kamera_zurueck.png")
	# Nach der Filmszene: goldene Markierung + Zeitlimit
	rig.center_on(quest.brother.global_position)
	rig.target_dist = 30.0
	await get_tree().create_timer(2.0).timeout
	await Game.snap(dir + "/10_ziel_golden.png")
	var b: Villager = quest.brother
	if mode == "tot":
		quest.drown_t = 1.0
		await get_tree().create_timer(2.5).timeout
		await Game.snap(dir + "/11_ertrunken.png")
	hand.global_position = b.global_position + Vector3.UP * 4.0
	hand._grab(b)
	await get_tree().create_timer(0.3).timeout
	rig.center_on(g.global_position)
	rig.target_dist = 26.0
	var steps := 12
	var start := hand.global_position
	for i in steps:
		hand.global_position = start.lerp(g.global_position + Vector3(4, 6, 0), float(i + 1) / steps)
		await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	await Game.snap(dir + "/12_getragen.png")
	quest._snap_i = 12
	hand.ground = g.global_position + Vector3(3.5, 0, 0)
	hand.ground.y = terrain.height_at(hand.ground.x, hand.ground.z)
	hand._place()
	await get_tree().create_timer(8.0).timeout
	await Game.snap(dir + "/20_danach.png")
	print("QUESTTEST fertig: glaube=", Game.faith, " gesinnung=", Game.alignment)
	get_tree().quit()


## Test: Kamera folgt einem Bewohner (--follow=Name)
func _follow_test(nm: String) -> void:
	await get_tree().process_frame
	for i in 4000:
		for u in units:
			if u.villager_name == nm:
				rig.center_on(u.global_position)
				rig.target_dist = 14.0
				rig.dist = 14.0
		await get_tree().process_frame


## Testablauf Auftrag 3 (--questtest=boot): Aufträge 1 und 2 gelten als erledigt.
func _quest_test_boat() -> void:
	var dir := "/tmp/quest_boot"
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().create_timer(0.5).timeout
	past_givers.append(quest.giver.villager_name)
	quest.abort()
	quest = null
	_start_quest(2)
	var q: QuestBoat = quest
	var g: Villager = q.giver
	print("QUESTTEST Auftraggeber=", g.villager_name, " Bauplatz=", q.site)
	rig.center_on(g.global_position + Vector3(0, 0, 4))
	rig.target_dist = 22.0
	rig.dist = 22.0
	await get_tree().create_timer(1.5).timeout
	get_viewport().warp_mouse(rig.cam.unproject_position(g.global_position + Vector3.UP * 1.4))
	await get_tree().create_timer(0.8).timeout
	hud.set_focus(g)
	await Game.snap(dir + "/01_ausrufezeichen.png")
	q.snap_prefix = dir + "/szene"
	q.auto_advance = 0.3
	q._snap_i = 1
	await q.start()
	await get_tree().create_timer(0.8).timeout
	await Game.snap(dir + "/07_kamera_zurueck_keine_markierung.png")
	# Bootsbauer geht zum Strand
	for i in 60:
		await get_tree().create_timer(0.5).timeout
		if g._flat_dist(q.wait_spot()) < 2.0:
			break
	rig.center_on(q.site)
	rig.target_dist = 20.0
	await get_tree().create_timer(3.0).timeout
	for n in QuestBoat.HANDS:
		hand.cargo_type = "holz"
		hand.cargo = 100
		hand._update_bundle()
		get_viewport().warp_mouse(rig.cam.unproject_position(q.site + Vector3(0, 0.5, 0)))
		await get_tree().create_timer(1.2).timeout
		if n == 0:
			await Game.snap(dir + "/08_holz_in_der_hand.png")
		if n == QuestBoat.HANDS - 1:
			q._snap_i = 9
		print("QUESTTEST Abgabe bei ", hand.ground, " Abstand ", Vector2(hand.ground.x - q.site.x, hand.ground.z - q.site.z).length(), " state ", q.state)
		hand._drop_cargo()
		await get_tree().create_timer(1.0).timeout
		if n == 0:
			await Game.snap(dir + "/09a_erste_hand_abgegeben.png")
		if n == 2:
			await Game.snap(dir + "/09b_drei_haende.png")
		print("QUESTTEST Holz ", q.delivered)
	while q.state != "fertig":
		await get_tree().create_timer(0.5).timeout
	await get_tree().create_timer(3.0).timeout
	await Game.snap(dir + "/20_boot_faehrt_fischen.png")
	print("QUESTTEST fertig: glaube=", Game.faith, " gesinnung=", Game.alignment, " index=", quest_index)
	get_tree().quit()


## Test: Ertrinkenden aus der Ferne, leicht daneben und mit Fischen in der Hand greifen.
func _pick_test() -> void:
	var q: QuestBrother = quest
	q.auto_advance = 0.1
	await q.start()
	rig.center_on(q.sea_pos)
	rig.target_dist = 70.0
	rig.dist = 70.0
	await get_tree().create_timer(1.5).timeout
	hand.cargo_type = "fisch"
	hand.cargo = 30
	hand._update_bundle()
	var sp := rig.cam.unproject_position(q.brother.global_position) + Vector2(38, 30)
	get_viewport().warp_mouse(sp)
	await get_tree().create_timer(1.0).timeout
	print("PICKTEST hover=", hand.hover.name if hand.hover else "nichts", " hand-boden=", hand.ground, " bruder=", q.brother.global_position)
	await Game.snap("/tmp/picktest_hover.png")
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = sp
	hand._unhandled_input(ev)
	await get_tree().create_timer(0.8).timeout
	print("PICKTEST gehalten=", hand.held.name if hand.held else "nichts", " fracht=", hand.cargo)
	await Game.snap("/tmp/picktest_held.png")
	get_tree().quit()


## Testablauf Auftrag 2 (--questtest=jaeger): Auftrag 1 gilt als erledigt, die Kette startet den Jäger-Auftrag.
func _quest_test_hunter() -> void:
	var dir := "/tmp/quest_jaeger"
	DirAccess.make_dir_recursive_absolute(dir)
	await get_tree().create_timer(0.5).timeout
	await Game.snap(dir + "/00_auftrag1_aktiv.png")
	var q1 := quest
	q1.state = "fertig"
	q1._remove_marker()
	q1._finish()
	print("QUESTTEST Kette: nach Auftrag 1 aktiv=", quest.state, " index=", quest_index)
	# Wartezeit der Kette abkürzen
	_start_quest(1)
	var q: QuestHunter = quest
	var g: Villager = q.giver
	# Jäger humpelt zu seiner Hütte
	for i in 40:
		await get_tree().create_timer(0.5).timeout
		if g._flat_dist(q.wait_spot()) < 1.6:
			break
	rig.center_on(g.global_position + Vector3(0, 0, 4))
	rig.target_dist = 22.0
	rig.dist = 22.0
	await get_tree().create_timer(1.2).timeout
	var sp := rig.cam.unproject_position(g.global_position + Vector3.UP * 1.4)
	get_viewport().warp_mouse(sp)
	await get_tree().create_timer(0.8).timeout
	hud.set_focus(g)
	await Game.snap(dir + "/01_ausrufezeichen.png")
	q.snap_prefix = dir + "/szene"
	q.auto_advance = 0.3
	q._snap_i = 1
	await q.start()
	# Nach der Filmszene: goldene Rehe
	rig.center_on(q.herd_pos)
	rig.target_dist = 34.0
	await get_tree().create_timer(2.0).timeout
	await Game.snap(dir + "/09_rehe_golden.png")
	for n in QuestHunter.NEEDED:
		var deer: Animal = null
		for t in q.gold_targets:
			if is_instance_valid(t) and t is Animal and not t.dead:
				deer = t
				break
		if deer == null:
			print("QUESTTEST: kein Reh gefunden")
			break
		if n == 0:
			rig.center_on(deer.global_position)
			rig.target_dist = 30.0
			rig.dist = 30.0
			await get_tree().create_timer(1.2).timeout
			get_viewport().warp_mouse(rig.cam.unproject_position(deer.global_position + Vector3.UP * 0.8))
			await get_tree().create_timer(1.0).timeout
			await Game.snap(dir + "/10_hand_ueber_reh.png")
		hand.global_position = deer.global_position + Vector3.UP * 3.0
		hand._grab(deer)
		await get_tree().create_timer(0.6).timeout
		if n == 0:
			await Game.snap(dir + "/11_reh_in_der_hand.png")
		var dest: Vector3 = g.global_position + Vector3(2.5 + n * 0.8, 0, 2.0 - n * 1.0)
		if n == 0:
			rig.center_on(g.global_position)
			rig.target_dist = 17.0
			await get_tree().create_timer(1.0).timeout
			get_viewport().warp_mouse(rig.cam.unproject_position(dest + Vector3(-2.0, 0, 0)))
			await get_tree().create_timer(1.2).timeout
			await Game.snap(dir + "/12_reh_getragen.png")
		hand.global_position = dest + Vector3(0, 5, 0)
		hand.ground = Vector3(dest.x, terrain.height_at(dest.x, dest.z), dest.z)
		if n == QuestHunter.NEEDED - 1:
			q._snap_i = 14
		hand._place()
		await get_tree().create_timer(1.0).timeout
		if n == 0:
			await Game.snap(dir + "/13_erstes_reh_abgegeben.png")
		if n == 2:
			await get_tree().create_timer(0.5).timeout
			await Game.snap(dir + "/14_drei_von_fuenf.png")
		print("QUESTTEST Reh ", n + 1, " abgegeben: ", q.delivered)
	while q.state != "fertig":
		await get_tree().create_timer(0.5).timeout
	rig.center_on(g.global_position)
	rig.target_dist = 22.0
	hand.global_position = g.global_position + Vector3(8, 6, 6)
	await get_tree().create_timer(3.0).timeout
	await Game.snap(dir + "/20_danach.png")
	print("QUESTTEST fertig: glaube=", Game.faith, " gesinnung=", Game.alignment, " nahrung=", Game.res["nahrung"], " index=", quest_index)
	get_tree().quit()


# ====================================================================== Tageszeit
func schedule_phase(offset := 0.0) -> String:
	var h := fposmod(Game.hour + offset, 24.0)
	if h >= 6.0 and h < 12.0:
		return "arbeit"
	if h >= 12.0 and h < 13.0:
		return "mittag"
	if h >= 13.0 and h < 18.0:
		return "arbeit"
	if h >= 18.0 and h < 21.5:
		return "abend"
	return "schlaf"


func time_text() -> String:
	var h := int(Game.hour)
	var m := int((Game.hour - h) * 60.0)
	var names := {"arbeit": "Arbeitszeit", "mittag": "Mittag", "abend": "Abend", "schlaf": "Nacht"}
	return "Tag %d · %02d:%02d · %s" % [Game.day, h, m, names[schedule_phase()]]


func _update_daylight() -> void:
	var t := (Game.hour - 6.0) / 12.0          # 0 = Sonnenaufgang, 1 = Sonnenuntergang
	var elev := sin(t * PI) if t > 0.0 and t < 1.0 else -0.3
	var day_f := smoothstep(-0.05, 0.25, elev)
	sun.rotation_degrees = Vector3(-maxf(elev, 0.08) * 72.0, lerpf(-80.0, -260.0, clampf(t, 0.0, 1.0)), 0.0)
	sun.light_energy = 1.25 * day_f
	sun.light_color = Color(1.0, 0.6, 0.35).lerp(Color(1.0, 0.95, 0.86), smoothstep(0.0, 0.45, elev))
	sun.visible = day_f > 0.01
	moon.light_energy = 0.28 * (1.0 - day_f)
	env_res.ambient_light_energy = lerpf(0.22, 0.85, day_f)
	sky_mat.sky_top_color = Color(0.02, 0.03, 0.08).lerp(Color(0.32, 0.47, 0.68), day_f)
	var hz := Color(0.06, 0.07, 0.14).lerp(Color(0.74, 0.79, 0.84), day_f)
	if elev > -0.1 and elev < 0.25:
		hz = hz.lerp(Color(0.95, 0.6, 0.4), 0.5 * clampf(1.0 - absf(elev - 0.07) / 0.18, 0.0, 1.0))
	# Die Welt spiegelt die Gesinnung: Furcht = düster-rötlich, Liebe = warm und golden
	var fear := Game.fear()
	var love := Game.love()
	sky_mat.sky_top_color = sky_mat.sky_top_color.lerp(Color(0.25, 0.08, 0.1) * maxf(day_f, 0.2), fear * 0.55)
	hz = hz.lerp(Color(0.55, 0.3, 0.28) * maxf(day_f, 0.2), fear * 0.45)
	hz = hz.lerp(Color(0.95, 0.85, 0.6) * maxf(day_f, 0.2), love * 0.35)
	sun.light_color = sun.light_color.lerp(Color(1.0, 0.55, 0.45), fear * 0.4).lerp(Color(1.0, 0.9, 0.65), love * 0.3)
	env_res.adjustment_saturation = 0.92 - fear * 0.3 + love * 0.15
	env_res.adjustment_brightness = 1.0 - fear * 0.08
	sky_mat.sky_horizon_color = hz
	sky_mat.ground_horizon_color = hz
	if fire_light:
		fire_light.light_energy = lerpf(3.0, 0.8, day_f) + sin(Time.get_ticks_msec() * 0.013) * 0.25


func _process(delta: float) -> void:
	var dh := delta * 24.0 / DAY_SECONDS
	var prev := Game.hour
	Game.hour += dh
	if Game.hour >= 24.0:
		Game.hour -= 24.0
		Game.day += 1
		Game.notify("Ein neuer Tag bricht an – Tag %d" % Game.day)
	_daily_events(prev, Game.hour)
	# Glaube sinkt langsam; abends am Lagerfeuer beten die Dorfbewohner
	# Auf Furcht gebauter Glaube verblasst schneller, auf Liebe gebauter hält länger
	var faith_change := -FAITH_DECAY_PER_HOUR * (1.0 + Game.fear() - Game.love() * 0.6) * dh
	if schedule_phase() == "abend" and fire_lit:
		var praying := 0
		for u in units:
			if u.visible and u.global_position.distance_to(campfire_pos) < 12.0:
				praying += 1
		faith_change += 0.05 * praying * (1.0 + Game.love()) * dh
	Game.add_faith(faith_change)
	_update_daylight()
	# Wild nachwachsen lassen
	deer_timer += delta
	if deer_timer > 45.0:
		deer_timer = 0.0
		var deer := 0
		for a in animals:
			if a.type == "reh":
				deer += 1
		if deer < 16:
			for _i in 20:
				var x := rng.randf_range(-Terrain.HALF + 5.0, Terrain.HALF - 5.0)
				var z := rng.randf_range(-Terrain.HALF + 5.0, Terrain.HALF - 5.0)
				if _land_ok(x, z, 3.0, 18.0, 0.25) and Vector2(x, z).distance_to(Vector2(terrain.start_pos.x, terrain.start_pos.z)) > 60.0:
					_spawn_deer(Vector3(x, 0, z))
					break


# ====================================================================== Gotteshand
func pick_grabbable(mp: Vector2) -> Node3D:
	var cam := rig.cam
	var best: Node3D = null
	var best_score := INF
	var right := cam.global_basis.x
	var cands: Array = []
	for u in units:
		if u.can_be_grabbed():
			cands.append(u)
	for s in stones:
		if s.can_be_grabbed():
			cands.append(s)
	for a in animals:
		if a.can_be_grabbed():
			cands.append(a)
	for a in carcasses:
		if is_instance_valid(a) and a.can_be_grabbed():
			cands.append(a)
	# Fangradius: Die Hand greift auch, wenn sie nicht genau auf dem Ziel steht –
	# auf dem Bildschirm (mind. 34 px) und in der Welt (wächst mit dem Kamera-Abstand).
	var g = ground_at_mouse(mp)
	var world_tol := 2.5 + rig.dist * 0.06
	var gold: Array = quest.gold_targets if quest and is_instance_valid(quest) else []
	for e in cands:
		var pos: Vector3 = e.global_position
		if cam.is_position_behind(pos):
			continue
		var b := cam.unproject_position(pos)
		var t := cam.unproject_position(pos + Vector3.UP * e.pick_height)
		var r := maxf((cam.unproject_position(pos + right * e.radius) - b).length(), 34.0)
		var near_world := false
		var wd := INF
		if g != null:
			wd = Vector2(pos.x - g.x, pos.z - g.z).length()
			near_world = wd < e.radius + world_tol
		var on_screen := not (mp.x < minf(b.x, t.x) - r or mp.x > maxf(b.x, t.x) + r or mp.y < minf(b.y, t.y) - r * 0.6 or mp.y > maxf(b.y, t.y) + r * 0.6)
		if not on_screen and not near_world:
			continue
		# nächstes Ziel zum Mauszeiger gewinnt; Auftragsziele (golden) haben Vorrang
		var sd: float = Geometry2D.get_closest_point_to_segment(mp, b, t).distance_to(mp)
		var score: float = sd + (0.0 if e.kind == "unit" else (6.0 if e.kind == "animal" else 12.0))
		if gold.has(e):
			score -= 60.0
		if score < best_score:
			best_score = score
			best = e
	return best


func on_grab(e: Node3D) -> void:
	if e.kind == "unit":
		Game.add_faith(0.5)
		Game.add_alignment(-0.5)
		world_text_faith(e.global_position, 0.5)


func on_throw(e: Node3D, _v: Vector3) -> void:
	var gain := 2.0 if e.kind == "unit" else 1.0
	Game.add_faith(gain)
	Game.add_alignment(-6.0 if e.kind == "unit" else -1.0)
	world_text_faith(e.global_position, gain, -6.0 if e.kind == "unit" else -1.0)
	if e.kind == "unit":
		Game.notify("%s fliegt durch die Luft! Das Volk erzittert vor deiner Macht." % e.villager_name)


func world_text_faith(p: Vector3, amount: float, align := 0.0) -> void:
	var t := "+%s %% Glaube" % str(snappedf(amount, 0.1))
	var col := Color(1.0, 0.9, 0.5)
	if align < 0.0:
		t += "  · Furcht"
		col = Color(1.0, 0.55, 0.45)
	elif align > 0.0:
		t += "  · Liebe"
		col = Color(0.6, 1.0, 0.65)
	float_text(p + Vector3.UP * 3.5, t, col)


func stone_hit_building(s: Node3D, b: Node3D, speed: float) -> void:
	if not b.complete:
		return
	var dmg: float = speed * s.mass * 6.0
	var destroyed: bool = b.damage(dmg)
	if s.thrown_by_god and not s.scored:
		s.scored = true
		Game.add_faith(2.0)
		Game.add_alignment(-3.0)
		world_text_faith(b.global_position + Vector3.UP * 4.0, 2.0, -3.0)
	if destroyed:
		Game.add_faith(5.0)
		Game.add_alignment(-10.0)
		world_text_faith(b.global_position + Vector3.UP * 7.0, 5.0, -10.0)
		Game.notify("%s wurde zerstört! Dein Volk fürchtet und verehrt dich." % b.display_name)


func on_building_destroyed(b: Node3D) -> void:
	_obstacles_dirty = true
	for u in units:
		if u.home == b and u.vmode == Villager.V.SLEEPING:
			u.wake_up(true)


func stone_impact(s: Node3D, _speed: float) -> void:
	dust(s.global_position)
	# Dorfbewohner in der Nähe werden umgeworfen
	for u in units:
		if u.vmode == Villager.V.NORMAL and u.visible and u.global_position.distance_to(s.global_position) < s.radius + 1.6:
			u.vmode = Villager.V.STUNNED
			u.stun_t = 2.5
			u.pivot.rotation = Vector3(0, 0, PI * 0.5)


func dust(p: Vector3) -> void:
	_burst(p, Color(0.6, 0.52, 0.4, 0.45), 18, 0.25, Vector2(1.5, 3.5), Vector3(0, -1.5, 0), 70.0, 1.2)


func splash(p: Vector3) -> void:
	_burst(p, Color(0.85, 0.95, 1.0, 0.8), 26, 0.12, Vector2(4.0, 7.0), Vector3(0, -14, 0), 25.0, 1.0)


func _burst(p: Vector3, col: Color, amount: int, size: float, vel: Vector2, grav: Vector3, spread: float, life: float) -> void:
	var d := CPUParticles3D.new()
	d.one_shot = true
	d.amount = amount
	d.lifetime = life
	d.explosiveness = 0.92
	d.direction = Vector3.UP
	d.spread = spread
	d.initial_velocity_min = vel.x
	d.initial_velocity_max = vel.y
	d.gravity = grav
	d.scale_amount_min = 1.0
	d.scale_amount_max = 2.5
	var sm := SphereMesh.new()
	sm.radius = size
	sm.height = size * 2.0
	sm.radial_segments = 6
	sm.rings = 3
	d.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	d.material_override = m
	d.position = p
	add_child(d)
	d.emitting = true
	get_tree().create_timer(life + 1.0).timeout.connect(d.queue_free)


func _spawn_stones() -> void:
	var start2 := Vector2(terrain.start_pos.x, terrain.start_pos.z)
	var placed := 0
	var tries := 0
	while placed < 110 and tries < 14000:
		tries += 1
		var x := rng.randf_range(-Terrain.HALF + 2.0, Terrain.HALF - 2.0)
		var z := rng.randf_range(-Terrain.HALF + 2.0, Terrain.HALF - 2.0)
		if placed < 16:
			# einige Steine rund ums Dorf, damit der Gott gleich etwas zum Werfen hat
			var a := rng.randf() * TAU
			var r := rng.randf_range(50.0, 75.0)
			x = start2.x + cos(a) * r
			z = start2.y + sin(a) * r
		if not _land_ok(x, z, 1.0, 24.0, 0.3):
			continue
		var s := Stone.new()
		s.name = "Stein"
		add_child(s)
		s.setup(self, rng.randf_range(0.55, 1.35), _rock_meshes[rng.randi() % _rock_meshes.size()])
		s.global_position = Vector3(x, terrain.height_at(x, z), z)
		s.rotation.y = rng.randf() * TAU
		stones.append(s)
		placed += 1


func tree_under(p: Vector3, r: float) -> Node3D:
	var best: Node3D = null
	var bd := INF
	for t in resources:
		if t.res_type != "holz" or t.depleted:
			continue
		var d := Vector2(t.global_position.x - p.x, t.global_position.z - p.z).length()
		if d < t.radius + r and d < bd:
			bd = d
			best = t
	return best


## Ladung aus der Gotteshand im Dorf ablegen -> Vorrat, Glaube und Liebe steigen.
## Holz kommt in den Holzvorrat, Fisch wird zu Nahrung.
## Darf die Hand hier ihre Ladung abgeben? (im Dorf oder bei einem Auftrag, der sie annimmt)
func cargo_drop_ok(p: Vector3) -> bool:
	if near_village(p):
		return true
	if quest and is_instance_valid(quest) and quest.has_method("take_cargo") and quest.state == "laeuft":
		return Vector2(p.x - quest.site.x, p.z - quest.site.z).length() < quest.deliver_radius
	return false


## Strandplatz für den Bootsbau: nächstgelegene Küste vom Dorf aus (nicht am Gebirge).
func find_boat_site() -> Array:
	var c: Vector3 = village_center()
	var best := [c + Vector3(0, 0, 150), Vector3(0, 0, 1)]
	var best_d := INF
	for k in 72:
		var a := TAU * k / 72.0
		var dir := Vector3(cos(a), 0, sin(a))
		var prev_land := Vector3.ZERO
		for r in range(40, 360, 2):
			var p := c + dir * float(r)
			if Vector2(p.x, p.z).distance_to(Terrain.VALLEY) < Terrain.RIDGE_R + Terrain.RIDGE_W * 2.5:
				break
			var h := terrain.height_at(p.x, p.z)
			if h > 0.4 and h < 3.0:
				prev_land = p
			if h < -0.4:
				if prev_land != Vector3.ZERO and float(r) < best_d and terrain.slope_at(prev_land.x, prev_land.z) < 0.25:
					best_d = float(r)
					best = [prev_land, dir]
				break
	return best


## Angelplatz: geradeaus aufs Meer, bis das Wasser tief genug ist.
func find_fishing_spot(from: Vector3, dir: Vector3) -> Vector3:
	for r in range(6, 200, 2):
		var p := from + dir * float(r)
		if terrain.height_at(p.x, p.z) < -6.0:
			return p + dir * 14.0
	return from + dir * 60.0


func spawn_fishing_boat(fisher: Villager) -> void:
	var s: Array = find_boat_site()
	var dir: Vector3 = s[1]
	var dest := find_fishing_spot(s[0], dir)
	fishing_boat = FishingBoat.new()
	fishing_boat.name = "Fischerboot"
	add_child(fishing_boat)
	fishing_boat.setup(self, Vector3(dest.x, Game.SEA_LEVEL, dest.z), atan2(dir.x, dir.z))
	fishing_boat.board(fisher)
	fishing_boat.fishing = true
	fisher.quest_role = "fischer"
	fisher_name = fisher.villager_name


func near_village(p: Vector3) -> bool:
	return Vector2(p.x - village_center().x, p.z - village_center().z).length() <= 60.0


func deliver_cargo(p: Vector3, type: String, amount: int) -> bool:
	if amount <= 0:
		return false
	if quest and is_instance_valid(quest) and quest.has_method("take_cargo") and quest.take_cargo(p, type, amount):
		return true
	if Vector2(p.x - village_center().x, p.z - village_center().z).length() > 60.0:
		Game.notify("Lege die Gabe im Dorf ab – dort brauchen sie deine Leute.")
		return false
	var res := "holz" if type == "holz" else "nahrung"
	Game.add_res(res, amount)
	var love := amount * (0.08 if type == "holz" else 0.12)
	Game.add_alignment(love)
	Game.add_faith(amount * 0.02)
	var what := "Holz" if type == "holz" else "Nahrung (Fisch)"
	float_text(p + Vector3.UP * 3.0, "+%d %s" % [amount, what], Game.RES_COLORS[res])
	world_text_faith(p + Vector3.UP * 1.5, amount * 0.02, love)
	for u in units:
		if u.vmode == Villager.V.NORMAL and u.visible and u.global_position.distance_to(p) < 25.0 and randf() < 0.5:
			float_text(u.global_position + Vector3.UP * 3.0, ["Danke!", "Gesegnet seist du!", "Ein Wunder!"][randi() % 3], Color(0.7, 1.0, 0.7))
	Game.notify("Das Volk dankt dir für %d %s." % [amount, what])
	return true


func on_villager_died(v: Node3D) -> void:
	if v.quest_role != "":
		v.corpse_carryable = true
		Game.add_alignment(-15.0)
		return
	units.erase(v)
	Game.add_alignment(-15.0)
	Game.notify("%s ist gestorben. Das Volk trauert – und fürchtet dich." % v.villager_name)
	float_text(v.global_position + Vector3.UP * 3.0, "† %s" % v.villager_name, Color(0.8, 0.8, 0.85))
	hud.refresh_top()
	var pos: Vector3 = v.global_position
	get_tree().create_timer(8.0).timeout.connect(func():
		if is_instance_valid(v):
			v.queue_free()
		# Grabstein
		var g := _make_rock(Vector3(0.35, 0.7, 0.15), rng.randf() * TAU, true)
		g.position = Vector3(pos.x, terrain.height_at(pos.x, pos.z) - 0.3, pos.z)
		add_child(g)
		decorations.append(g))


## Tagesereignisse: Essen, Feuerholz, Geburten.
func _daily_events(prev: float, now: float) -> void:
	var crossed := func(h: float) -> bool:
		return (prev < h and now >= h) or (prev > now and (prev < h or now >= h))
	if crossed.call(12.0) or crossed.call(19.0):
		var need := population() * 2
		if Game.res.nahrung >= need:
			Game.add_res("nahrung", -need)
		else:
			Game.res["nahrung"] = 0
			Game.resources_changed.emit()
			Game.add_faith(-3.0)
			Game.add_alignment(-2.0)
			Game.notify("Das Volk hungert! Glaube und Zuneigung schwinden.")
	if crossed.call(18.0):
		if Game.res.holz >= 8:
			Game.add_res("holz", -8)
			_set_fire(true)
		else:
			_set_fire(false)
			Game.notify("Kein Feuerholz – das Lagerfeuer bleibt heute kalt.")
	if crossed.call(6.0):
		_set_fire(true)
		_try_birth()


func _set_fire(on: bool) -> void:
	fire_lit = on
	if fire_particles:
		fire_particles.emitting = on
	if fire_light:
		fire_light.visible = on


func _try_birth() -> void:
	var beds := 0
	for b in buildings:
		if b.complete:
			beds += 3 if b.type == "fachwerkhaus" else (5 if b.type == "fachwerkhof" else 0)
	if Game.love() > 0.2 and Game.res.nahrung >= 60 and population() < beds:
		Game.add_res("nahrung", -40)
		var homes := buildings.filter(func(b): return b.complete and b.type in ["fachwerkhaus", "fachwerkhof"])
		var home: Node3D = homes[rng.randi() % homes.size()]
		var p: Vector3 = home.global_position + Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4))
		p.y = terrain.height_at(p.x, p.z)
		var role: String = ["holzfaeller", "bauer", "jaeger", "goldgraeber"][rng.randi() % 4]
		var nm: String = NAMES[rng.randi() % NAMES.size()]
		spawn_villager(role, p, home, nm)
		hud.refresh_top()
		Game.notify("Ein Kind wurde geboren: %s! Dein Volk wächst, weil es dich liebt." % nm)


# ====================================================================== Eingabe
func ground_at_mouse(mp: Vector2) -> Variant:
	var cam := rig.cam
	var o := cam.project_ray_origin(mp)
	var d := cam.project_ray_normal(mp)
	var hit = terrain.raycast(o, d)
	# Über dem Bestiarium greift die Hand ins Leere (Wolkendecke)
	if hit != null and in_hidden_valley((hit as Vector3).x, (hit as Vector3).z):
		return null
	# Über dem Meer zählt die Wasseroberfläche – nicht der Meeresgrund darunter
	if d.y < -0.001 and (hit == null or (hit as Vector3).y < Game.SEA_LEVEL):
		var t := (Game.SEA_LEVEL - o.y) / d.y
		if t > 0.0:
			return o + d * t
	return hit


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		match k.physical_keycode:
			KEY_ESCAPE:
				if not paused:
					hud.toggle_pause()
			KEY_H:
				rig.center_on(village_center())
			KEY_F1:
				hud.toggle_help()
			KEY_F5:
				save_game()
			KEY_F9:
				reload_with_save()
			KEY_F11:
				var w := get_window()
				w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_FULLSCREEN or w.mode == Window.MODE_EXCLUSIVE_FULLSCREEN else Window.MODE_FULLSCREEN


func set_paused(p: bool) -> void:
	paused = p
	get_tree().paused = p
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if p else Input.MOUSE_MODE_HIDDEN
	if hand:
		hand.visible = not p


# ====================================================================== Spielstand
func save_game() -> void:
	var d := {"version": 2, "res": Game.res.duplicate(), "faith": Game.faith, "alignment": Game.alignment, "hour": Game.hour, "day": Game.day,
		"camera": {"focus": _v3(rig.focus), "yaw": rig.yaw, "dist": rig.target_dist}}
	var bl := []
	for b in buildings:
		bl.append({"complete": b.complete, "progress": b.progress, "hp": b.hp})
	d["buildings"] = bl
	var vl := []
	for u in units:
		var pos: Vector3 = u.global_position
		if u.vmode == Villager.V.HELD or u.vmode == Villager.V.FLYING:
			pos.y = terrain.height_at(pos.x, pos.z)
		vl.append({"role": u.role, "name": u.villager_name, "pos": _v3(pos), "home": buildings.find(u.home),
			"carry": u.carry, "carry_type": u.carry_type, "sleeping": u.vmode == Villager.V.SLEEPING})
	d["villagers"] = vl
	var amounts := []
	for r in resource_list:
		amounts.append(r.amount)
	d["resources"] = amounts
	var deer := []
	for a in animals:
		if a.type == "reh" and not a.dead:
			deer.append([a.global_position.x, a.global_position.z])
	d["deer"] = deer
	var sl := []
	for s in stones:
		if not s.sunk:
			sl.append([s.global_position.x, s.global_position.z, s.size])
	d["stones"] = sl
	var fl := []
	for f in fish_schools:
		fl.append(f.amount)
	d["fish"] = fl
	# Auftragskette: erledigte Aufträge bleiben erledigt; ein laufender beginnt neu
	d["quest"] = quest_index + (1 if quest and quest.state == "fertig" else 0)
	d["fischer"] = fisher_name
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
	if typeof(d) != TYPE_DICTIONARY or int(d.get("version", 0)) != 2:
		Game.notify("Spielstand passt nicht zu dieser Version.")
		return
	for k in d.res:
		Game.res[k] = int(d.res[k])
	Game.faith = float(d.faith)
	Game.alignment = float(d.get("alignment", 0.0))
	Game.hour = float(d.hour)
	Game.day = int(d.day)
	Game.faith_changed.emit()
	var bl: Array = d.buildings
	for i in mini(bl.size(), buildings.size()):
		var b: Building = buildings[i]
		b.hp = float(bl[i].hp)
		if not bool(bl[i].complete):
			b.collapse(true)
			b.progress = float(bl[i].progress)
			b._update_construction()
	for u in units:
		u.queue_free()
	units = []
	for vd in d.villagers:
		var hi := int(vd.home)
		var home: Node3D = buildings[hi] if hi >= 0 and hi < buildings.size() else null
		var pos := _a3(vd.pos)
		pos.y = terrain.height_at(pos.x, pos.z)
		var v := spawn_villager(str(vd.role), pos, home, str(vd.name))
		v.carry = int(vd.carry)
		v.carry_type = str(vd.carry_type)
		v._update_carry()
		if bool(vd.sleeping):
			v.go_to_sleep()
	var amounts: Array = d.resources
	for i in mini(amounts.size(), resource_list.size()):
		resource_list[i].set_amount(int(amounts[i]))
	for a in animals.duplicate():
		if a.type == "reh":
			animals.erase(a)
			a.queue_free()
	for p in d.deer:
		_spawn_deer(Vector3(p[0], 0, p[1]))
	for s in stones:
		s.queue_free()
	stones = []
	for sd in d.stones:
		var s := Stone.new()
		add_child(s)
		s.setup(self, float(sd[2]), _rock_meshes[rng.randi() % _rock_meshes.size()])
		s.global_position = Vector3(sd[0], terrain.height_at(sd[0], sd[1]), sd[1])
		stones.append(s)
	var fa: Array = d.get("fish", [])
	for i in mini(fa.size(), fish_schools.size()):
		fish_schools[i].amount = float(fa[i])
		fish_schools[i].depleted = fish_schools[i].amount < 1.0
	rig.center_on(_a3(d.camera.focus))
	rig.yaw = float(d.camera.yaw)
	rig.target_dist = float(d.camera.dist)
	rig.dist = rig.target_dist
	_obstacles_dirty = true
	for a in carcasses.duplicate():
		if is_instance_valid(a):
			a.queue_free()
	carcasses = []
	if quest and is_instance_valid(quest):
		quest.abort()
	quest = null
	if fishing_boat and is_instance_valid(fishing_boat):
		fishing_boat.queue_free()
	fishing_boat = null
	fisher_name = ""
	var fn: String = d.get("fischer", "")
	if fn != "":
		for u in units:
			if u.villager_name == fn:
				spawn_fishing_boat(u)
				break
	_start_quest(int(d.get("quest", 0)))
	Game.resources_changed.emit()
	Game.notify("Spielstand geladen.")

func _setup_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env_res = env
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.32, 0.47, 0.68)
	sm.sky_horizon_color = Color(0.74, 0.79, 0.84)
	sm.ground_horizon_color = Color(0.74, 0.79, 0.84)
	sm.ground_bottom_color = Color(0.2, 0.25, 0.3)
	sm.sun_angle_max = 20.0
	sm.sky_cover = null
	sky.sky_material = sm
	sky_mat = sm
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
	sun.directional_shadow_max_distance = 295.0
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 0.6
	add_child(sun)

	moon = DirectionalLight3D.new()
	moon.name = "Mond"
	moon.rotation_degrees = Vector3(-55.0, 40.0, 0.0)
	moon.light_color = Color(0.55, 0.65, 1.0)
	moon.light_energy = 0.0
	moon.shadow_enabled = false
	add_child(moon)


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
	# Weg durch die Schlucht zum Tor freihalten
	var g: Vector3 = terrain.gate_pos
	if absf(x - g.x) < Terrain.GATE_HALF + 7.0 and z > g.z - 6.0 and z < g.z + 60.0:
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
	while tree_pts.size() < 950 and tries < 60000:
		tries += 1
		var x := rng.randf_range(-Terrain.HALF + 2.0, Terrain.HALF - 2.0)
		var z := rng.randf_range(-Terrain.HALF + 2.0, Terrain.HALF - 2.0)
		var p2 := Vector2(x, z)
		if not _land_ok(x, z, 2.6, 23.0, 0.3):
			continue
		var f := terrain.forest_value(x, z)
		if f < -0.12 and rng.randf() > 0.05:
			continue
		if p2.distance_to(start2) < 50.0 or p2.distance_to(circle2) < 26.0:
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
			tr.regrow_info = {"path": "res://assets/models/nature/baeume.glb", "fit": "xz", "size": 12.0 * sc}
		else:
			tr.name = "Bluetenbaum"
			var mdl2 := Game.make_model("res://assets/models/nature/baum_weiss.glb", "y", 12.0 * sc, 0.0, 260.0)
			tr.setup(self, "holz", mdl2, 120, 1.3 * sc, "Weißer Blütenbaum")
			tr.regrow_info = {"path": "res://assets/models/nature/baum_weiss.glb", "fit": "y", "size": 12.0 * sc}
		resources.append(tr)
		resource_list.append(tr)
		decorations.append(tr)

	# --- Felsbrocken
	var rock_pts: Array = []
	tries = 0
	while rock_pts.size() < 170 and tries < 14000:
		tries += 1
		var x := rng.randf_range(-Terrain.HALF + 2.0, Terrain.HALF - 2.0)
		var z := rng.randf_range(-Terrain.HALF + 2.0, Terrain.HALF - 2.0)
		var p2 := Vector2(x, z)
		var h := terrain.height_at(x, z)
		if not terrain.in_bounds(x, z, 22.0) or h < 0.6:
			continue
		var s := terrain.slope_at(x, z)
		var want := s > 0.18 or (h < 2.4 and rng.randf() < 0.5) or rng.randf() < 0.12
		if not want or p2.distance_to(start2) < 56.0 or not _far_from(p2, tree_pts, 4.0) or not _far_from(p2, terrain.mine_spots, 16.0):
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
	while stream_pts.size() < 6 and tries < 4000:
		tries += 1
		var x := rng.randf_range(-Terrain.HALF + 5.0, Terrain.HALF - 5.0)
		var z := rng.randf_range(-Terrain.HALF + 5.0, Terrain.HALF - 5.0)
		var p2 := Vector2(x, z)
		if not _land_ok(x, z, 2.4, 9.0, 0.12) or p2.distance_to(start2) < 60.0:
			continue
		if not _far_from(p2, tree_pts, 7.0) or not _far_from(p2, stream_pts, 45.0) or not _far_from(p2, rock_pts, 6.0):
			continue
		stream_pts.append(p2)
		var path := "res://assets/models/nature/bach%d.glb" % (1 + stream_pts.size() % 2)
		var bach := Game.make_model(path, "xz", 11.0, rng.randf() * 360.0, 295.0)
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
		if not _land_ok(x, z, 2.4, 24.0, 0.35) or Vector2(x, z).distance_to(start2) < 50.0:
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
	while xforms.size() < 26000 and tries < 120000:
		tries += 1
		var x := rng.randf_range(-Terrain.HALF + 2.0, Terrain.HALF - 2.0)
		var z := rng.randf_range(-Terrain.HALF + 2.0, Terrain.HALF - 2.0)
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



func _spawn_deer(p: Vector3) -> void:
	p.y = terrain.height_at(p.x, p.z)
	var a := Animal.new()
	a.name = "Reh"
	add_child(a)
	a.setup(self, "reh", p)
	animals.append(a)


# ====================================================================== Entitäten

func spawn_building(type: String, pos: Vector3, yaw: float, built: bool) -> Building:
	var b := Building.new()
	b.name = Game.BUILDINGS[type].name
	add_child(b)
	b.setup(self, type, pos, yaw, built)
	buildings.append(b)
	_obstacles_dirty = true
	return b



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

func shoot_arrow(from: Vector3, target: Node3D, on_hit: Callable) -> void:
	var a: Node3D = load("res://scripts/arrow.gd").new()
	add_child(a)
	a.setup(from, target, on_hit)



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


# Platzhalter für Gebäudefunktionen aus dem Aufbau-Modus (in der Göttersimulation ungenutzt)
func queued_population() -> int:
	return 0


func remove_building(_b: Node3D) -> void:
	pass


func spawn_trained_unit(_type: String, _b: Node3D) -> void:
	pass



## Testablauf (nur mit --handtest): Dorfbewohner greifen und werfen, Stein auf ein Gebäude.
func _hand_test() -> void:
	await get_tree().create_timer(0.5).timeout
	var v: Villager = units[0]
	var sp := rig.cam.unproject_position(v.global_position + Vector3.UP * 1.2)
	get_viewport().warp_mouse(sp)
	await get_tree().process_frame
	await get_tree().process_frame
	hand._grab(v)
	print("TEST gegriffen: ", v.villager_name, " glaube=", Game.faith)
	await get_tree().create_timer(2.0).timeout
	var e: Node3D = hand.held
	hand.held = null
	e.release(Vector3(14, 9, -6))
	on_throw(e, Vector3.ZERO)
	print("TEST geworfen, glaube=", Game.faith)
	await get_tree().create_timer(0.5).timeout
	# Stein auf die Schmiede
	var target: Building = buildings[7]
	var s: Stone = stones[0]
	s.global_position = target.global_position + Vector3(-14, 6, 0)
	s.size = 1.3
	s.mass = 2.2
	s.release(Vector3(26, 2, 0))
	await get_tree().create_timer(3.0).timeout
	print("TEST Gebaeude ", target.display_name, " hp=", target.hp, " intakt=", target.complete, " glaube=", Game.faith, " gesinnung=", Game.alignment, " v.mode=", v.vmode)
	# Holz ernten (direkt) und im Dorf abgeben
	var tree := tree_under(resource_list[5].global_position, 3.0)
	var got := 0
	for _i in 20:
		got += tree.take(3)
	var ok := deliver_cargo(village_center() + Vector3(5, 0, 5), "holz", got)
	print("TEST Holz geerntet=", got, " abgegeben=", ok, " holz=", Game.res.holz, " gesinnung=", Game.alignment, " baum vorrat=", tree.amount, "/", tree.max_amount)
	var fs: FishSchool = fish_schools[0]
	var fgot := 0
	for _i in 30:
		fgot += fs.take(3)
	var fok := deliver_cargo(village_center() + Vector3(5, 0, 5), "fisch", mini(fgot, 60))
	print("TEST Fische geschöpft=", fgot, " schwarm=", fs.amount, " abgegeben=", fok, " nahrung=", Game.res.nahrung)
	rig.center_on(fish_schools[1].global_position)
	rig.target_dist = 26.0
	# harter Wurf -> Verletzung/Tod
	var v2: Villager = units[3]
	v2.pick_up()
	v2.global_position += Vector3(0, 25, 0)
	v2.release(Vector3(0, -30, 0))
	await get_tree().create_timer(1.5).timeout
	print("TEST harter Wurf: modus=", v2.vmode, " hp=", v2.hp, " gesinnung=", Game.alignment, " einwohner=", population())
	await get_tree().create_timer(5.0).timeout
	print("TEST Schwarm nach Erholung: ", fs.amount, " Baum: ", tree.amount)

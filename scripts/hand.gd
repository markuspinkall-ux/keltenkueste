class_name GodHand
extends Node3D
## Die Hand des Gottes – ersetzt den Mauszeiger.
##   Klick auf Dorfbewohner/Stein   -> aufheben
##   Linke Taste halten, Maus ziehen, loslassen -> werfen (langsam = absetzen)
##   Rechtsklick                    -> vorsichtig absetzen
##   Rechte Taste halten und über Wald / Fischschwarm streichen -> Holz bzw. Fische
##   aufnehmen (höchstens 100 Holz bzw. 60 Fische pro Hand)
##   Klick mit Ladung in der Hand im Dorf -> dem Volk schenken (Liebe)
##   Linke Taste auf freiem Land halten und ziehen -> Land greifen, Ansicht verschieben

const SKIN := Color(0.93, 0.6, 0.36)
# Maße des Hand-Modells in Pixeln der Textur (1752×2336)
const HAND_PX := 2.0 / 1305.0
const HAND_ORIGIN := Vector2(880, 1300)
## Finger: [Knöchel, Spitze, halbe Breite in px, max. Beugewinkel]
const FINGERS := [
	[Vector2(440, 1040), Vector2(337, 540), 115.0, 3.1],   # kleiner Finger
	[Vector2(650, 950), Vector2(612, 265), 120.0, 3.1],    # Ringfinger
	[Vector2(860, 950), Vector2(866, 140), 125.0, 3.1],    # Mittelfinger
	[Vector2(1105, 950), Vector2(1172, 280), 130.0, 3.1],  # Zeigefinger
	[Vector2(1300, 1400), Vector2(1530, 930), 135.0, 1.7], # Daumen
]
const CAPACITY := {"holz": 100, "fisch": 60}

var world: Node
var visual: Node3D
var fingers: Array = []      # je Finger: Array der Gelenk-Knoten (alte Kugelhand, ungenutzt)
var hand_mats: Array = []
var curl := 0.0
var curl_target := 0.0
var held: Node3D = null
var hover: Node3D = null
var lmb := false
var picked_this_press := false
var dragging_land := false
var drag_anchor := Vector3.ZERO
var ground := Vector3.ZERO
var has_ground := false
var hist: Array = []          # [Zeit, Position] der letzten Bewegungen
var scale_f := 1.0
var _wobble := 0.0
var cargo_type := ""
var cargo := 0
var rmb := false
var harvesting := false
var harvest_t := 0.0
var _full_warned := false
var bundle: Node3D
var _logs: Array = []
var _fish: Array = []


func setup(w: Node) -> void:
	world = w
	_build()


func _build() -> void:
	visual = Node3D.new()
	add_child(visual)
	# Hand-Modell: aus der Tattoo-Textur extrudiert (tools/hand_from_texture.py),
	# Finger beugen sich im Shader um ihre Knöchel.
	var mesh: Mesh = load("res://assets/models/hand/gotteshand.obj")
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var sh: Shader = load("res://shaders/gotteshand.gdshader")
	var tex: Texture2D = load("res://assets/models/hand/gotteshand.jpg")
	var fb: Array = []
	var fd: Array = []
	for f in FINGERS:
		var b := _img_to_local(f[0])
		var t := _img_to_local(f[1])
		var dir := (t - b).normalized()
		fb.append(Vector4(b.x, b.y, dir.x, dir.y))
		fd.append(Vector4(f[2] * HAND_PX, (t - b).length(), f[3], 0.0))
	for s in mesh.get_surface_count():
		var m := ShaderMaterial.new()
		m.shader = sh
		m.set_shader_parameter("tex", tex)
		m.set_shader_parameter("palm_side", s == 1)
		m.set_shader_parameter("fbase", fb)
		m.set_shader_parameter("fdata", fd)
		mi.set_surface_override_material(s, m)
		hand_mats.append(m)
	mi.scale = Vector3.ONE * 0.85
	visual.add_child(mi)
	visual.rotation.x = deg_to_rad(-8)

	# Ladung, die unter der Hand hängt: Holzbündel oder Fische
	bundle = Node3D.new()
	bundle.position = Vector3(0, -0.75, -0.2)
	add_child(bundle)
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.45, 0.3, 0.17)
	wm.roughness = 0.9
	for i in 6:
		var lg := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.13
		cm.bottom_radius = 0.15
		cm.height = 1.3
		lg.mesh = cm
		lg.material_override = wm
		lg.rotation = Vector3(0, deg_to_rad(randf_range(-20, 20)), PI * 0.5)
		lg.position = Vector3(0, (i / 3) * 0.26, (i % 3) * 0.27 - 0.27)
		lg.visible = false
		bundle.add_child(lg)
		_logs.append(lg)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.72, 0.8, 0.86)
	fm.metallic = 0.7
	fm.roughness = 0.25
	for i in 8:
		var fi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.16
		sm.height = 0.32
		fi.mesh = sm
		fi.material_override = fm
		fi.scale = Vector3(0.6, 0.55, 1.7)
		fi.position = Vector3(randf_range(-0.35, 0.35), (i / 4) * 0.2, randf_range(-0.35, 0.35))
		fi.rotation.y = randf() * TAU
		fi.visible = false
		bundle.add_child(fi)
		_fish.append(fi)


func _img_to_local(p: Vector2) -> Vector2:
	return (p - HAND_ORIGIN) * HAND_PX


func _finger(mat: Material, base: Vector3, lens: Array, rad: float, yaw: float) -> Array:
	var joints := []
	var root := Node3D.new()
	root.position = base
	root.rotation.y = yaw
	visual.add_child(root)
	var parent: Node3D = root
	for l in lens:
		var j := Node3D.new()
		parent.add_child(j)
		var seg := MeshInstance3D.new()
		var cm := CapsuleMesh.new()
		cm.radius = rad
		cm.height = l + rad * 2.0
		seg.mesh = cm
		seg.material_override = mat
		seg.rotation.x = -PI * 0.5
		seg.position = Vector3(0, 0, -l * 0.5)
		j.add_child(seg)
		var nxt := Node3D.new()
		nxt.position = Vector3(0, 0, -l)
		j.add_child(nxt)
		joints.append(j)
		parent = nxt
	return joints


# ------------------------------------------------------------------ Ablauf
func _over_sea() -> bool:
	return world.terrain.height_at(ground.x, ground.z) < Game.SEA_LEVEL - 0.5


func _source_under() -> Node3D:
	if not has_ground:
		return null
	if _over_sea():
		return world.fish_under(ground, 2.0 * scale_f)
	return world.tree_under(ground, 2.5 * scale_f)


func _process(delta: float) -> void:
	if world.paused:
		return
	var mp := get_viewport().get_mouse_position()
	var g = world.ground_at_mouse(mp)
	has_ground = g != null
	if has_ground:
		ground = g
		ground.y = maxf(ground.y, Game.SEA_LEVEL)
	scale_f = clampf(world.rig.dist / 38.0, 0.55, 2.6) * 2.1
	scale = Vector3.ONE * scale_f
	rotation.y = world.rig.yaw

	# Land greifen: Ansicht so verschieben, dass der gegriffene Punkt unter der Hand bleibt
	if dragging_land and has_ground:
		var d := drag_anchor - ground
		d.y = 0.0
		world.rig.focus += d * 0.9
	var hover_h := (2.6 if held == null else 3.6) * scale_f
	var target := ground + Vector3.UP * hover_h
	_wobble += delta
	target.y += sin(_wobble * 2.0) * 0.08 * scale_f
	if visible and global_position.distance_to(target) < 60.0:
		global_position = global_position.lerp(target, clampf(25.0 * delta, 0.0, 1.0))
	else:
		global_position = target
	visible = has_ground

	# Bewegungsverlauf für den Wurf
	var now := Time.get_ticks_msec() / 1000.0
	hist.append([now, global_position])
	while hist.size() > 2 and now - hist[0][0] > 0.2:
		hist.pop_front()

	# Was liegt unter der Hand?
	var src := _source_under()
	if held == null and not dragging_land:
		var e: Node3D = world.pick_grabbable(mp)
		if e != hover:
			if hover and is_instance_valid(hover):
				hover.set_selected(false)
			hover = e
			if hover:
				hover.set_selected(true)
		world.hud.set_focus(hover if hover else src)
	else:
		world.hud.set_focus(held)

	# Ernten: rechte Taste halten und über Wald oder Fischschwarm streichen.
	# Je länger, desto mehr wird abgetragen – bis der Wald licht bzw. der Schwarm leer ist.
	harvesting = false
	if rmb and held == null and src:
		var t: String = src.res_type
		if cargo > 0 and cargo_type != t:
			if not _full_warned:
				Game.notify("Deine Hand trägt schon etwas anderes – bring es erst ins Dorf.")
				_full_warned = true
		elif cargo < CAPACITY[t]:
			harvesting = true
			harvest_t -= delta
			if harvest_t <= 0.0:
				harvest_t = 0.12
				var got: int = src.take(mini(3, CAPACITY[t] - cargo))
				if got > 0:
					cargo_type = t
					cargo += got
					src.shake()
					_update_bundle()
					if cargo >= CAPACITY[t]:
						Game.notify("Deine Hand ist voll (%d). Klicke im Dorf, um es zu verschenken." % cargo)
	if not rmb:
		_full_warned = false
	# Gefangene Fische zappeln
	if cargo_type == "fisch":
		for i in _fish.size():
			_fish[i].rotation.z = sin(_wobble * 14.0 + i) * 0.4

	# Finger
	if harvesting:
		curl_target = 0.7 + sin(_wobble * 18.0) * 0.15
	elif held:
		curl_target = 0.95
	elif cargo > 0:
		curl_target = 0.6
	elif dragging_land:
		curl_target = 0.75
	elif hover:
		curl_target = 0.35
	else:
		curl_target = 0.08 + sin(_wobble * 1.3) * 0.04
	curl = lerpf(curl, curl_target, clampf(12.0 * delta, 0.0, 1.0))
	for m in hand_mats:
		(m as ShaderMaterial).set_shader_parameter("curl", curl)
	for f in fingers.size():
		var joints: Array = fingers[f]
		for k in joints.size():
			(joints[k] as Node3D).rotation.x = -curl * (1.0 if k > 0 else 0.8) * (0.8 if f == 4 else 1.15)

	# Gehaltenes Objekt unter der Handfläche
	if held and is_instance_valid(held):
		var hold_pos: Vector3 = global_position + Vector3.DOWN * (float(held.pick_height) * 0.55 + 0.9 * scale_f)
		held.global_position = held.global_position.lerp(hold_pos, clampf(20.0 * delta, 0.0, 1.0))
	elif held:
		held = null


func _update_bundle() -> void:
	var cap: int = CAPACITY.get(cargo_type, 100)
	var nl := int(ceil(cargo / float(cap) * _logs.size())) if cargo_type == "holz" else 0
	var nf := int(ceil(cargo / float(cap) * _fish.size())) if cargo_type == "fisch" else 0
	for i in _logs.size():
		_logs[i].visible = i < nl
	for i in _fish.size():
		_fish[i].visible = i < nf


func _drop_cargo() -> void:
	if world.deliver_cargo(ground, cargo_type, cargo):
		cargo = 0
		cargo_type = ""
		_update_bundle()


func _velocity() -> Vector3:
	if hist.size() < 2:
		return Vector3.ZERO
	var a: Array = hist[0]
	var b: Array = hist[hist.size() - 1]
	var dt: float = b[0] - a[0]
	if dt < 0.01:
		return Vector3.ZERO
	return (b[1] - a[1]) / dt


func _unhandled_input(event: InputEvent) -> void:
	if world.paused or world.cutscene:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				lmb = true
				picked_this_press = false
				if held == null and cargo > 0 and (hover == null or world.cargo_drop_ok(ground)):
					_drop_cargo()
					picked_this_press = true
				elif held == null and cargo > 0:
					# Ladung loslassen, um etwas anderes zu greifen (z. B. einen Ertrinkenden)
					Game.notify("Du lässt %s fallen, um zuzugreifen." % ("das Holz" if cargo_type == "holz" else "die Fische"))
					cargo = 0
					cargo_type = ""
					_update_bundle()
					_grab(hover)
					picked_this_press = true
				elif held == null and hover and world.quest and world.quest.is_giver(hover):
					# Dorfbewohner mit Ausrufezeichen: Anliegen anhören
					world.quest.start()
					picked_this_press = true
				elif held == null:
					if hover and is_instance_valid(hover) and hover.can_be_grabbed():
						_grab(hover)
						picked_this_press = true
					elif has_ground:
						dragging_land = true
						drag_anchor = ground
			else:
				lmb = false
				if dragging_land:
					dragging_land = false
				elif held and not picked_this_press:
					_throw_or_place()
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed and held:
				_place()
			elif mb.pressed and held == null and cargo == 0 and hover and world.quest and is_instance_valid(world.quest) and world.quest.gold_targets.has(hover):
				# Auftragsziele lassen sich auch mit der rechten Taste greifen
				_grab(hover)
			else:
				rmb = mb.pressed and held == null
			get_viewport().set_input_as_handled()


func _grab(e: Node3D) -> void:
	held = e
	hover = null
	e.pick_up()
	world.on_grab(e)


func _throw_or_place() -> void:
	var v := _velocity()
	var horiz := Vector3(v.x, 0.0, v.z)
	var speed := horiz.length()
	if speed < 6.0 * scale_f:
		_place()
		return
	# Wurf: Handgeschwindigkeit verstärkt, mit Aufwärtsschwung
	var throw_v := horiz.normalized() * clampf(speed * 1.25, 8.0, 55.0)
	throw_v.y = clampf(4.0 + speed * 0.3 + v.y * 0.5, 3.0, 22.0)
	var e := held
	held = null
	e.release(throw_v)
	world.on_throw(e, throw_v)


func _place() -> void:
	var e := held
	held = null
	if e:
		# sanft auf den Boden unter der Hand setzen
		e.global_position = ground + Vector3.UP * 0.4
		e.release(Vector3(0, -1.0, 0))

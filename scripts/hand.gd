class_name GodHand
extends Node3D
## Die Hand des Gottes – ersetzt den Mauszeiger.
##   Klick auf Dorfbewohner/Stein   -> aufheben
##   Linke Taste halten, Maus ziehen, loslassen -> werfen (langsam = absetzen)
##   Rechtsklick                    -> vorsichtig absetzen
##   Rechte Taste halten und über Wald streichen -> Holz ernten (bis 100)
##   Klick mit Holz in der Hand im Dorf -> Holz dem Volk schenken (Liebe)
##   Linke Taste auf freiem Land halten und ziehen -> Land greifen, Ansicht verschieben

const SKIN := Color(0.93, 0.6, 0.36)

var world: Node
var visual: Node3D
var fingers: Array = []      # je Finger: Array der Gelenk-Knoten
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
const WOOD_MAX := 100
var wood := 0
var rmb := false
var harvesting := false
var harvest_t := 0.0
var bundle: Node3D
var _logs: Array = []


func setup(w: Node) -> void:
	world = w
	_build()


func _build() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = SKIN
	mat.roughness = 0.55
	mat.rim_enabled = true
	mat.rim = 0.5
	mat.rim_tint = 0.3
	visual = Node3D.new()
	add_child(visual)
	# Handfläche
	var palm := MeshInstance3D.new()
	var pm := SphereMesh.new()
	pm.radius = 0.55
	pm.height = 1.1
	palm.mesh = pm
	palm.scale = Vector3(1.2, 0.46, 1.1)
	palm.material_override = mat
	visual.add_child(palm)
	# Handgelenk / Unterarm Richtung Kamera
	var arm := MeshInstance3D.new()
	var am := CylinderMesh.new()
	am.top_radius = 0.28
	am.bottom_radius = 0.33
	am.height = 0.5
	arm.mesh = am
	arm.material_override = mat
	arm.rotation.x = deg_to_rad(80)
	arm.scale = Vector3(1.0, 1.0, 0.7)
	arm.position = Vector3(0, 0.08, 0.72)
	visual.add_child(arm)
	# Finger (zeigen nach -Z)
	var xs := [-0.48, -0.17, 0.15, 0.45]
	var lens := [[0.4, 0.3, 0.24], [0.52, 0.36, 0.28], [0.54, 0.38, 0.28], [0.46, 0.32, 0.25]]
	for f in 4:
		fingers.append(_finger(mat, Vector3(xs[f], 0.04, -0.52 + absf(xs[f]) * 0.18), lens[f], 0.15 - absf(xs[f]) * 0.03, deg_to_rad(-xs[f] * 28.0)))
	# Daumen seitlich
	var th := _finger(mat, Vector3(0.62, -0.02, 0.0), [0.4, 0.32], 0.16, deg_to_rad(-62))
	fingers.append(th)
	visual.rotation.x = deg_to_rad(-8)
	# Holzbündel, das unter der Hand hängt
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
	# alle Teile werfen Schatten (Standard)


func _finger(mat: Material, base: Vector3, lens: Array, rad: float, yaw: float) -> Array:
	var joints := []
	var parent: Node3D = visual
	var root := Node3D.new()
	root.position = base
	root.rotation.y = yaw
	visual.add_child(root)
	parent = root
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
	if held == null and not dragging_land:
		var e: Node3D = world.pick_grabbable(mp)
		if e != hover:
			if hover and is_instance_valid(hover):
				hover.set_selected(false)
			hover = e
			if hover:
				hover.set_selected(true)
		world.hud.set_focus(hover)
	else:
		world.hud.set_focus(held)

	# Holz ernten: rechte Taste halten und über Bäume streichen
	harvesting = false
	if rmb and held == null and has_ground and wood < WOOD_MAX:
		var tree: Node3D = world.tree_under(ground, 2.5 * scale_f)
		if tree:
			harvesting = true
			harvest_t -= delta
			if harvest_t <= 0.0:
				harvest_t = 0.12
				var got: int = tree.take(mini(3, WOOD_MAX - wood))
				if got > 0:
					wood += got
					tree.shake()
					_update_bundle()
	# Finger
	if harvesting:
		curl_target = 0.7 + sin(_wobble * 18.0) * 0.15
	elif held:
		curl_target = 0.95
	elif dragging_land:
		curl_target = 0.75
	elif hover:
		curl_target = 0.35
	else:
		curl_target = 0.08 + sin(_wobble * 1.3) * 0.04
	curl = lerpf(curl, curl_target, clampf(12.0 * delta, 0.0, 1.0))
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
	var n := int(ceil(wood / float(WOOD_MAX) * _logs.size()))
	for i in _logs.size():
		_logs[i].visible = i < n


func _drop_wood() -> void:
	if world.deliver_wood(ground, wood):
		wood = 0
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
	if world.paused:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				lmb = true
				picked_this_press = false
				if held == null and wood > 0:
					_drop_wood()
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

class_name Building
extends Node3D
## Gebäude: wächst während der Bauphase aus dem Boden, bildet Einheiten aus,
## produziert Rohstoffe oder dient als Lager.

var kind := "building"
var type := ""
var def: Dictionary
var display_name := ""
var world: Node
var radius := 5.0
var pick_height := 8.0
var complete := false
var progress := 0.0
var selected := false
var model_root: Node3D
var model: Node3D
var model_h := 8.0
var label: Label3D
var ring: MeshInstance3D
var dust: CPUParticles3D
var queue: Array = []
var train_progress := 0.0
var prod_timer := 0.0
var rally := Vector3.ZERO
var has_rally := false
var tribe := "spieler"
var ground_h = null   # Höhe des eingeebneten Baugrunds (für Spielstände)


func setup(w: Node, t: String, pos: Vector3, yaw: float, built: bool) -> void:
	world = w
	type = t
	def = Game.BUILDINGS[t]
	display_name = def.name
	radius = def.radius
	position = pos
	rotation.y = yaw

	model_root = Node3D.new()
	add_child(model_root)
	model = Game.make_model(def.model, "xz", def.fit, def.yaw)
	Game.apply_building_shader(model, tribe)
	model_root.add_child(model)
	model.position.y = -0.35   # leicht einsinken lassen gegen Schweben
	model_h = (model.get_meta("size") as Vector3).y
	pick_height = model_h * 0.8

	ring = world.make_ring(radius + 1.2, Color(0.45, 1.0, 0.45, 0.9), 0.04)
	ring.visible = false
	ring.position.y = 0.25
	add_child(ring)

	label = Label3D.new()
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 48
	label.pixel_size = 0.016
	label.outline_size = 14
	label.modulate = Color(1, 0.95, 0.8)
	label.position = Vector3(0, model_h + 1.5, 0)
	label.no_depth_test = true
	add_child(label)

	dust = CPUParticles3D.new()
	dust.amount = 24
	dust.lifetime = 1.6
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	dust.emission_ring_axis = Vector3.UP
	dust.emission_ring_radius = radius * 0.9
	dust.emission_ring_inner_radius = radius * 0.5
	dust.emission_ring_height = 0.2
	dust.direction = Vector3.UP
	dust.spread = 30.0
	dust.initial_velocity_min = 0.6
	dust.initial_velocity_max = 1.4
	dust.gravity = Vector3(0, 0.2, 0)
	dust.scale_amount_min = 1.5
	dust.scale_amount_max = 3.0
	var dm := SphereMesh.new()
	dm.radius = 0.25
	dm.height = 0.5
	dm.radial_segments = 6
	dm.rings = 3
	dust.mesh = dm
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.6, 0.5, 0.38, 0.35)
	dmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust.material_override = dmat
	dust.emitting = false
	add_child(dust)

	if built:
		progress = 1.0
		_finish(false)
	else:
		_update_construction()


func set_selected(v: bool) -> void:
	selected = v
	ring.visible = v


func add_progress(delta: float) -> void:
	if complete:
		return
	progress += delta / def.time
	if progress >= 1.0:
		progress = 1.0
		_finish(true)
	else:
		_update_construction()


func _update_construction() -> void:
	model_root.position.y = lerpf(-model_h * 0.92, 0.0, ease(progress, 0.6))
	label.text = "Baustelle %d %%" % int(progress * 100.0)
	label.visible = true
	dust.emitting = progress > 0.0


func _finish(announce: bool) -> void:
	complete = true
	model_root.position.y = 0.0
	dust.emitting = false
	label.visible = false
	Game.pop_cap += def.get("pop", 0)
	Game.resources_changed.emit()
	if announce:
		Game.notify("%s fertiggestellt!" % display_name)
		world.on_building_complete(self)


func cancel_construction() -> void:
	if complete:
		return
	Game.refund(def.cost, 0.75)
	world.remove_building(self)


func status_text() -> String:
	if not complete:
		return "Im Bau – %d %%" % int(progress * 100.0)
	var parts := []
	if def.has("deposit"):
		var names := []
		for r in def.deposit:
			names.append(Game.RES_NAMES[r])
		parts.append("Lager für: " + ", ".join(names))
	if def.has("pop"):
		parts.append("+%d Bevölkerung" % def.pop)
	if def.has("produces"):
		for r in def.produces:
			parts.append("Erzeugt %d %s alle %d s" % [def.produces[r], Game.RES_NAMES[r], int(def.interval)])
	if queue.size() > 0:
		parts.append("Ausbildung: %s (%d %%)%s" % [Game.UNITS[queue[0]].name, int(train_progress * 100.0),
			("  +%d in Warteschlange" % (queue.size() - 1)) if queue.size() > 1 else ""])
	return "\n".join(parts)


func queue_unit(utype: String) -> void:
	if not complete:
		return
	if queue.size() >= 5:
		Game.notify("Warteschlange ist voll.")
		return
	if world.population() + world.queued_population() >= Game.pop_cap:
		Game.notify("Nicht genug Wohnraum – baue Wohnhäuser!")
		return
	if Game.pay(Game.UNITS[utype].cost):
		queue.append(utype)


func cancel_last_in_queue() -> void:
	if queue.size() > 0:
		var u: String = queue.pop_back()
		Game.refund(Game.UNITS[u].cost)
		if queue.is_empty():
			train_progress = 0.0


func _process(delta: float) -> void:
	if not complete:
		return
	if queue.size() > 0:
		train_progress += delta / Game.UNITS[queue[0]].time
		if train_progress >= 1.0:
			train_progress = 0.0
			var u: String = queue.pop_front()
			world.spawn_trained_unit(u, self)
	if def.has("produces"):
		prod_timer += delta
		if prod_timer >= def.interval:
			prod_timer = 0.0
			for r in def.produces:
				Game.add_res(r, def.produces[r])
				world.float_text(global_position + Vector3.UP * (model_h + 0.5), "+%d %s" % [def.produces[r], Game.RES_NAMES[r]], Game.RES_COLORS[r])

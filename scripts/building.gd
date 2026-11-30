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
var hp := 100.0
var max_hp := 100.0
var destroyed_once := false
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
	var path: String = def.model
	var fit: float = def.fit
	if def.has("variants"):
		# feste Variante je Bauplatz – bleibt beim Laden gleich
		var vs: Array = def.variants
		var v: Array = vs[absi(int(round(pos.x * 7.0 + pos.z * 13.0))) % vs.size()]
		path = v[0]
		fit = v[1]
	model = Game.make_model(path, "xz", fit, def.yaw)
	model_root.add_child(model)
	model.position.y = -0.35   # leicht einsinken lassen gegen Schweben
	model_h = (model.get_meta("size") as Vector3).y
	pick_height = model_h * 0.8
	max_hp = 120.0 + radius * 45.0
	hp = max_hp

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


var waiting_for_wood := false
var _wood_debt := 0.0


func add_progress(delta: float) -> void:
	if complete:
		return
	if destroyed_once:
		# Wiederaufbau verbraucht Holz aus dem Dorfvorrat (60 % der Baukosten)
		var total: float = def.cost.get("holz", 60) * 0.6
		_wood_debt += total * delta / def.time
		if _wood_debt >= 1.0:
			var need := int(_wood_debt)
			if Game.res.get("holz", 0) < need:
				waiting_for_wood = true
				label.text = "Ruine – es fehlt Holz!"
				return
			Game.add_res("holz", -need)
			_wood_debt -= need
		waiting_for_wood = false
	progress += delta / def.time
	if progress >= 1.0:
		progress = 1.0
		_finish(true)
	else:
		_update_construction()


func _update_construction() -> void:
	model_root.position.y = lerpf(-model_h * 0.92, 0.0, ease(progress, 0.6))
	label.text = ("Ruine – Wiederaufbau %d %%" if destroyed_once else "Baustelle %d %%") % int(progress * 100.0)
	label.visible = true
	dust.emitting = progress > 0.0


func _finish(announce: bool) -> void:
	complete = true
	model_root.position.y = 0.0
	dust.emitting = false
	label.visible = false
	Game.pop_cap += def.get("pop", 0)
	Game.resources_changed.emit()
	hp = max_hp
	if announce:
		world.on_building_complete(self)


## Treffer (z. B. durch einen geworfenen Stein). Gibt true zurück, wenn das Gebäude einstürzt.
func damage(amount: float) -> bool:
	if not complete:
		return false
	hp -= amount
	dust.restart()
	dust.emitting = true
	get_tree().create_timer(1.2).timeout.connect(func(): if complete: dust.emitting = false)
	var tw := create_tween()
	tw.tween_property(model_root, "rotation:z", 0.04, 0.06)
	tw.tween_property(model_root, "rotation:z", -0.03, 0.08)
	tw.tween_property(model_root, "rotation:z", 0.0, 0.1)
	if hp <= 0.0:
		collapse()
		return true
	world.float_text(global_position + Vector3.UP * (model_h * 0.6), "-%d" % int(amount), Color(1.0, 0.55, 0.4))
	return false


## Einsturz: Gebäude sackt zur Ruine zusammen und wird zur Baustelle.
func collapse(instant := false) -> void:
	complete = false
	progress = 0.0
	destroyed_once = true
	world.on_building_destroyed(self)
	if instant:
		_update_construction()
		return
	dust.emitting = true
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(model_root, "position:y", -model_h * 0.92, 1.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(model_root, "rotation:z", 0.12, 1.6)
	tw.chain().tween_callback(func():
		model_root.rotation.z = 0.0
		_update_construction())


func cancel_construction() -> void:
	if complete:
		return
	Game.refund(def.cost, 0.75)
	world.remove_building(self)


func status_text() -> String:
	if not complete:
		if waiting_for_wood:
			return "Ruine – Wiederaufbau stockt, es fehlt Holz.\nBring Holz ins Dorf!"
		return "Wiederaufbau – %d %%" % int(progress * 100.0)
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

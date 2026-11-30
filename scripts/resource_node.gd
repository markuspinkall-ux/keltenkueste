class_name ResourceNode
extends Node3D
## Rohstoffquelle: Baum (Holz) oder Goldmine (Gold).
## Bäume werden beim Abbau sichtbar kleiner ("Wald dünnt aus"), erholen sich
## langsam und wachsen aus dem Stumpf nach.

var kind := "resource"
var res_type := "holz"
var amount := 100
var max_amount := 100
var depleted := false
var radius := 1.4
var pick_height := 8.0
var display_name := "Baum"
var world: Node
var model: Node3D
var selected := false
var ring: MeshInstance3D
var _shake := 0.0
var _label: Label3D
const REGEN_PER_SEC := 0.25        # Holz pro Sekunde für angeschlagene Bäume
const REGROW_DELAY := 180.0        # Sekunden, bis aus dem Stumpf ein neuer Baum treibt
const GROW_TIME := 90.0            # Sekunden vom Setzling zum ausgewachsenen Baum
var regrow_info := {}              # {"path", "fit", "size"} – vom Welt-Skript gesetzt
var _regen_acc := 0.0
var _regrow_t := 0.0
var _growing := 0.0                # 0 = nicht im Wachstum, sonst Fortschritt 0..1
var _stump: Node3D


func setup(w: Node, rtype: String, model_node: Node3D, amt: int, r: float, name_text: String) -> void:
	world = w
	res_type = rtype
	amount = amt
	max_amount = amt
	radius = r
	display_name = name_text
	model = model_node
	add_child(model)
	pick_height = (model.get_meta("size") as Vector3).y * 0.85
	ring = world.make_ring(radius + 0.8, Color(1.0, 0.85, 0.35, 0.9), 0.06)
	ring.visible = false
	ring.position.y = 0.3
	add_child(ring)


func set_selected(v: bool) -> void:
	selected = v
	ring.visible = v


func status_text() -> String:
	if depleted:
		return "Erschöpft"
	return "%s: %d / %d" % [Game.RES_NAMES[res_type], amount, max_amount]


func take(n: int) -> int:
	if depleted:
		return 0
	var got := mini(n, amount)
	amount -= got
	if amount <= 0:
		_deplete()
	return got


## Für das Laden eines Spielstands: Vorrat setzen, ggf. sofort als Stumpf.
func set_amount(a: int) -> void:
	amount = a
	if amount <= 0 and not depleted:
		depleted = true
		world.on_resource_depleted(self)
		if res_type == "holz":
			model.queue_free()
			_stump = Game.make_model("res://assets/models/nature/baumstamm.glb", "xz", 1.6, randf() * 360.0, 120.0)
			add_child(_stump)


func shake() -> void:
	_shake = 1.0


func _process(delta: float) -> void:
	if res_type != "holz":
		return
	if depleted:
		# Stumpf: nach einer Weile treibt ein neuer Baum aus
		if not regrow_info.is_empty():
			_regrow_t += delta
			if _regrow_t >= REGROW_DELAY:
				_regrow()
		return
	if _shake > 0.0:
		_shake = maxf(_shake - delta * 3.0, 0.0)
		model.rotation.z = sin(_shake * 30.0) * 0.025 * _shake
	else:
		model.rotation.z = 0.0
	# Erholung angeschlagener Bäume
	if amount < max_amount and _growing == 0.0:
		_regen_acc += REGEN_PER_SEC * delta
		if _regen_acc >= 1.0:
			amount = mini(max_amount, amount + int(_regen_acc))
			_regen_acc = fmod(_regen_acc, 1.0)
	# Wachstum vom Setzling
	if _growing > 0.0:
		_growing = minf(_growing + delta / GROW_TIME, 1.0)
		amount = maxi(amount, int(max_amount * _growing))
		if _growing >= 1.0:
			_growing = 0.0
	# Sichtbar ausdünnen: Baum schrumpft mit dem Holzvorrat
	var target := lerpf(0.45, 1.0, float(amount) / max_amount)
	var cur := model.scale.x
	model.scale = Vector3.ONE * lerpf(cur, target, clampf(delta * 3.0, 0.0, 1.0))


func _regrow() -> void:
	_regrow_t = 0.0
	if _stump and is_instance_valid(_stump):
		_stump.queue_free()
	model = Game.make_model(regrow_info.path, regrow_info.fit, regrow_info.size, randf() * 360.0, 260.0)
	model.scale = Vector3.ONE * 0.2
	add_child(model)
	depleted = false
	amount = int(max_amount * 0.15)
	_growing = 0.15
	world.on_resource_regrown(self)


func _deplete() -> void:
	depleted = true
	set_selected(false)
	world.on_resource_depleted(self)
	if res_type == "holz":
		# Baum fällt um, versinkt und hinterlässt einen Stumpf
		var dir := 1.0 if randf() < 0.5 else -1.0
		var tw := create_tween()
		tw.tween_property(model, "rotation:z", dir * PI * 0.48, 1.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_interval(1.5)
		tw.tween_property(model, "position:y", -6.0, 2.5)
		var old_model := model
		tw.tween_callback(func():
			old_model.queue_free()
			_stump = Game.make_model("res://assets/models/nature/baumstamm.glb", "xz", 1.6, randf() * 360.0, 120.0)
			add_child(_stump)
		)
	else:
		_label = Label3D.new()
		_label.text = "Erschöpft"
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.font_size = 64
		_label.pixel_size = 0.02
		_label.outline_size = 12
		_label.position = Vector3(0, pick_height + 2.0, 0)
		add_child(_label)

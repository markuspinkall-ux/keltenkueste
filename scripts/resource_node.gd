class_name ResourceNode
extends Node3D
## Rohstoffquelle: Baum (Holz) oder Goldmine (Gold).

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
			add_child(Game.make_model("res://assets/models/nature/baumstamm.glb", "xz", 1.6, randf() * 360.0, 120.0))


func shake() -> void:
	_shake = 1.0


func _process(delta: float) -> void:
	if _shake > 0.0 and res_type == "holz" and not depleted:
		_shake = maxf(_shake - delta * 3.0, 0.0)
		model.rotation.z = sin(_shake * 30.0) * 0.025 * _shake
	elif not depleted:
		model.rotation.z = 0.0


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
		tw.tween_callback(func():
			model.queue_free()
			var stump: Node3D = Game.make_model("res://assets/models/nature/baumstamm.glb", "xz", 1.6, randf() * 360.0, 120.0)
			add_child(stump)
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

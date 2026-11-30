class_name FishSchool
extends Node3D
## Fischschwarm im Meer. Die Gotteshand schöpft mit gedrückter rechter Taste Fische ab.
## Der Schwarm wird kleiner, bis er verschwunden ist, und erholt sich mit der Zeit.

const MAX_FISH := 80
const VISUAL_FISH := 26
const RECOVER_PER_SEC := 0.35       # Fische pro Sekunde, die nachwachsen

var kind := "fish"
var res_type := "fisch"
var display_name := "Fischschwarm"
var world: Node
var amount := float(MAX_FISH)
var radius := 5.0
var pick_height := 1.0
var depleted := false
var selected := false
var mm: MultiMesh
var ripples: Array = []
var _phases := PackedFloat32Array()
var _radii := PackedFloat32Array()
var _depths := PackedFloat32Array()
var _speeds := PackedFloat32Array()
var _jump_t := 0.0
var _jumper := -1
var _jump_p := 0.0
var _shake := 0.0


func setup(w: Node) -> void:
	world = w
	var fish := SphereMesh.new()
	fish.radius = 0.3
	fish.height = 0.6
	fish.radial_segments = 8
	fish.rings = 4
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.72, 0.8, 0.86)
	m.metallic = 0.7
	m.roughness = 0.25
	fish.material = m
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = fish
	mm.instance_count = VISUAL_FISH
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	for i in VISUAL_FISH:
		_phases.append(randf() * TAU)
		_radii.append(randf_range(0.8, radius))
		_depths.append(randf_range(-0.35, -0.05))
		_speeds.append(randf_range(0.5, 1.1) * (1.0 if randf() < 0.85 else -1.0))
	# Wellenkreise auf dem Wasser, damit man den Schwarm von oben findet
	for i in 3:
		var rp: MeshInstance3D = world.make_ring(radius * 0.8, Color(0.85, 0.97, 1.0, 0.5), 0.06)
		rp.position.y = 0.1
		add_child(rp)
		ripples.append(rp)
	_jump_t = randf_range(0.5, 2.0)


func set_selected(v: bool) -> void:
	selected = v


func status_text() -> String:
	if depleted:
		return "Leergefischt – der Schwarm erholt sich"
	return "Fische: %d / %d\nRechte Taste halten: Fische schöpfen" % [int(amount), MAX_FISH]


func take(n: int) -> int:
	var got := mini(n, int(amount))
	amount -= got
	_shake = 1.0
	if amount < 1.0:
		amount = 0.0
		depleted = true
	return got


func shake() -> void:
	_shake = 1.0


func _process(delta: float) -> void:
	# Erholung
	if amount < MAX_FISH:
		amount = minf(amount + RECOVER_PER_SEC * delta, MAX_FISH)
		if depleted and amount >= 8.0:
			depleted = false
	var visible_n := int(ceil(amount / MAX_FISH * VISUAL_FISH))
	var t := Time.get_ticks_msec() / 1000.0
	var fullness := amount / MAX_FISH
	for i in ripples.size():
		var rp: MeshInstance3D = ripples[i]
		var ph := fposmod(t * 0.35 + i / 3.0, 1.0)
		var sc := lerpf(0.25, 1.15, ph) * lerpf(0.5, 1.0, fullness)
		rp.scale = Vector3(sc, 1.0, sc)
		rp.visible = visible_n > 0
		(rp.material_override as ShaderMaterial).set_shader_parameter("col", Color(0.85, 0.97, 1.0, (1.0 - ph) * 0.55 * clampf(fullness * 2.0, 0.0, 1.0)))
	var flee := _shake
	_shake = maxf(_shake - delta * 2.0, 0.0)
	# Sprung eines Fisches
	_jump_t -= delta
	if _jump_t <= 0.0 and visible_n > 0:
		_jump_t = randf_range(0.8, 3.0) / maxf(fullness, 0.3)
		_jumper = randi() % visible_n
		_jump_p = 0.0
	if _jumper >= 0:
		_jump_p += delta / 0.9
		if _jump_p >= 1.0:
			_jumper = -1
	for i in VISUAL_FISH:
		if i >= visible_n:
			mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))
			continue
		var a := _phases[i] + t * _speeds[i] * (1.0 + flee * 2.5)
		var r := _radii[i] * (1.0 + flee * 0.6)
		var p := Vector3(cos(a) * r, _depths[i] + sin(t * 2.0 + i) * 0.06, sin(a) * r)
		var dir := Vector3(-sin(a), 0, cos(a)) * signf(_speeds[i])
		var pitch := 0.0
		if i == _jumper:
			p.y = sin(_jump_p * PI) * 1.6 - 0.2
			pitch = cos(_jump_p * PI) * 0.9
		# lokale Streckung: lang in Schwimmrichtung, flach
		var b := Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.RIGHT, pitch) * Basis.from_scale(Vector3(0.5, 0.42, 1.7))
		mm.set_instance_transform(i, Transform3D(b, p))

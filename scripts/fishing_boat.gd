class_name FishingBoat
extends Node3D
## Fischerboot: schaukelt auf dem Wasser, der Fischer sitzt darin und angelt.
## Bringt dem Dorf regelmäßig Fisch.

const YIELD := 8
const YIELD_EVERY := 40.0

var world: Node
var fisher: Villager
var model: Node3D
var rod: Node3D
var fishing := false
var _t := 0.0
var _yield_t := 0.0
var shore := Vector3.ZERO
var sea_spot := Vector3.ZERO


func setup(w: Node, pos: Vector3, heading: float) -> void:
	world = w
	position = pos
	rotation.y = heading
	model = Game.make_model("res://assets/models/props/fischerboot.glb", "xz", 6.5, 0.0)
	model.position.y = -0.55
	add_child(model)
	# Angelrute mit Schnur
	rod = Node3D.new()
	rod.position = Vector3(0.35, 1.0, -0.6)
	add_child(rod)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.36, 0.25, 0.14)
	var stick := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.025
	cm.bottom_radius = 0.05
	cm.height = 3.6
	stick.mesh = cm
	stick.material_override = wood
	stick.rotation = Vector3(0, 0, deg_to_rad(-55))
	stick.position = Vector3(1.45, 1.0, 0)
	rod.add_child(stick)
	var line := MeshInstance3D.new()
	var lm := CylinderMesh.new()
	lm.top_radius = 0.008
	lm.bottom_radius = 0.008
	lm.height = 3.2
	line.mesh = lm
	var lmat := StandardMaterial3D.new()
	lmat.albedo_color = Color(0.85, 0.85, 0.8)
	line.material_override = lmat
	line.position = Vector3(2.95, 0.5, 0)
	rod.add_child(line)
	rod.visible = false


## Fischer steigt ein (sitzt auf der Ruderbank)
func board(v: Villager) -> void:
	fisher = v
	v.in_boat = self


func seat_transform() -> Transform3D:
	return global_transform * Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0, -0.35, -0.4))


func _process(delta: float) -> void:
	_t += delta
	var on_water: bool = world.terrain.height_at(global_position.x, global_position.z) < Game.SEA_LEVEL - 0.6
	if on_water:
		global_position.y = Game.SEA_LEVEL + sin(_t * 1.3) * 0.12
		model.rotation.z = sin(_t * 1.1) * 0.06
		model.rotation.x = sin(_t * 0.8 + 1.0) * 0.04
	if fishing:
		rod.visible = true
		rod.rotation.z = sin(_t * 0.9) * 0.05
		_yield_t += delta
		if _yield_t >= YIELD_EVERY:
			_yield_t = 0.0
			Game.add_res("nahrung", YIELD)
			world.float_text(global_position + Vector3.UP * 3.0, "+%d Nahrung (Fischer)" % YIELD, Game.RES_COLORS["nahrung"])
			world.splash(global_position + global_basis.x * 3.0)

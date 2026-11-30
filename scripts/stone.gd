class_name Stone
extends Node3D
## Felsbrocken, den die Gotteshand aufheben und werfen kann.
## Einfache Wurfphysik: Schwerkraft, Abprallen, Treffer an Gebäuden.

const GRAVITY := 22.0

var kind := "stone"
var display_name := "Felsbrocken"
var world: Node
var size := 1.0
var radius := 1.0
var pick_height := 1.5
var mass := 1.0
var vel := Vector3.ZERO
var flying := false
var held := false
var sunk := false
var selected := false
var thrown_by_god := false
var scored := false
var spin := Vector3.ZERO
var ring: MeshInstance3D


func setup(w: Node, s: float, mesh: Mesh) -> void:
	world = w
	size = s
	radius = s * 0.9
	pick_height = s * 1.4
	mass = s * s * s
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.scale = Vector3(s, s * 0.8, s * 0.95)
	mi.position.y = s * 0.45
	add_child(mi)
	ring = world.make_ring(radius + 0.6, Color(1.0, 0.85, 0.35, 0.9), 0.08)
	ring.visible = false
	ring.position.y = 0.2
	add_child(ring)


func set_selected(v: bool) -> void:
	selected = v
	ring.visible = v and not held and not flying


func status_text() -> String:
	return "Aufheben und auf ein Gebäude werfen!"


func can_be_grabbed() -> bool:
	return not sunk and not flying


func pick_up() -> void:
	held = true
	flying = false
	set_selected(false)


func release(v: Vector3) -> void:
	held = false
	flying = true
	vel = v
	thrown_by_god = v.length() > 6.0
	scored = false
	spin = Vector3(randf_range(-4, 4), randf_range(-2, 2), randf_range(-4, 4)) * clampf(v.length() / 15.0, 0.2, 1.5)


func _process(delta: float) -> void:
	if held or not flying:
		return
	vel.y -= GRAVITY * delta
	global_position += vel * delta
	rotation += spin * delta
	# Gebäude getroffen?
	for b in world.buildings:
		var off: Vector3 = global_position - b.global_position
		var fd := Vector2(off.x, off.z).length()
		if fd < b.radius + radius * 0.6 and global_position.y < b.global_position.y + b.model_h * 0.9:
			var speed := vel.length()
			world.stone_hit_building(self, b, speed)
			var n := Vector3(off.x, 0, off.z).normalized()
			vel = n * speed * 0.2 + Vector3.UP * 2.0
			global_position += n * 0.8
			break
	var h: float = world.terrain.height_at(global_position.x, global_position.z)
	if h < Game.SEA_LEVEL - 0.5 and global_position.y < Game.SEA_LEVEL:
		# im Meer versunken
		world.splash(Vector3(global_position.x, Game.SEA_LEVEL, global_position.z))
		flying = false
		sunk = true
		var tw := create_tween()
		tw.tween_property(self, "global_position:y", h, 2.0)
		return
	if global_position.y <= h:
		global_position.y = h
		var speed := vel.length()
		if speed > 5.0:
			world.stone_impact(self, speed)
			vel = Vector3(vel.x * 0.45, absf(vel.y) * 0.3, vel.z * 0.45)
			spin *= 0.5
		else:
			flying = false
			vel = Vector3.ZERO

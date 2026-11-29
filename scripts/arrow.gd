extends Node3D
## Fliegender Pfeil: Bogenflug zum Ziel, ruft beim Einschlag on_hit auf.

var from := Vector3.ZERO
var target: Node3D
var target_pos := Vector3.ZERO
var t := 0.0
var dur := 0.5
var arc := 1.0
var on_hit: Callable


func setup(f: Vector3, tgt: Node3D, cb: Callable) -> void:
	from = f
	target = tgt
	target_pos = tgt.global_position + Vector3.UP * 1.0
	var dist := from.distance_to(target_pos)
	dur = clampf(dist / 38.0, 0.2, 0.8)
	arc = dist * 0.07
	on_hit = cb
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.02
	cm.bottom_radius = 0.02
	cm.height = 0.95
	cm.radial_segments = 5
	cm.rings = 1
	mi.mesh = cm
	mi.rotation.x = PI * 0.5
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.35, 0.25, 0.15)
	mi.material_override = m
	add_child(mi)
	var tip := MeshInstance3D.new()
	var tm := BoxMesh.new()
	tm.size = Vector3(0.12, 0.02, 0.18)
	tip.mesh = tm
	tip.position = Vector3(0, 0, 0.45)
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.9, 0.9, 0.85)
	tip.material_override = fm
	add_child(tip)
	global_position = from


func _process(delta: float) -> void:
	if target != null and is_instance_valid(target):
		target_pos = target.global_position + Vector3.UP * 1.0
	t = minf(t + delta / dur, 1.0)
	var p := from.lerp(target_pos, t)
	p.y += sin(t * PI) * arc
	if p.distance_to(global_position) > 0.001:
		look_at(p, Vector3.UP)
	global_position = p
	if t >= 1.0:
		if on_hit.is_valid():
			on_hit.call()
		queue_free()

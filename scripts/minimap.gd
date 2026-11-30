extends Control
## Minimap: Inseln, Dorfbewohner, Gebäude, Kamerasicht. Linksklick springt dorthin.

var world: Node
var tex: ImageTexture
var _drag := false


func setup(w: Node) -> void:
	world = w
	tex = ImageTexture.create_from_image(world.terrain.make_minimap_image(256))
	custom_minimum_size = Vector2(136, 136)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _to_map(p: Vector3) -> Vector2:
	return Vector2((p.x + Terrain.HALF) / Terrain.SIZE * size.x, (p.z + Terrain.HALF) / Terrain.SIZE * size.y)


func _to_world(m: Vector2) -> Vector3:
	var x := m.x / size.x * Terrain.SIZE - Terrain.HALF
	var z := m.y / size.y * Terrain.SIZE - Terrain.HALF
	return Vector3(x, world.terrain.height_at(x, z), z)


func _process(_d: float) -> void:
	queue_redraw()


func _draw() -> void:
	if world == null:
		return
	draw_texture_rect(tex, Rect2(Vector2.ZERO, size), false)
	for r in world.resources:
		if r.res_type == "gold":
			draw_rect(Rect2(_to_map(r.global_position) - Vector2(3, 3), Vector2(6, 6)), Color(1, 0.85, 0.2))
		else:
			draw_rect(Rect2(_to_map(r.global_position) - Vector2(1, 1), Vector2(2, 2)), Color(0.1, 0.3, 0.1))
	for b in world.buildings:
		var c := Color(0.3, 0.6, 1.0) if b.complete else Color(0.6, 0.7, 0.9)
		draw_rect(Rect2(_to_map(b.global_position) - Vector2(4, 4), Vector2(8, 8)), c)
		if b.selected:
			draw_rect(Rect2(_to_map(b.global_position) - Vector2(5, 5), Vector2(10, 10)), Color.WHITE, false, 1.0)
	for a in world.animals:
		if a.type == "reh":
			draw_circle(_to_map(a.global_position), 1.5, Color(0.85, 0.55, 0.3))
	for u in world.units:
		if u.visible:
			draw_circle(_to_map(u.global_position), 2.2, Color.WHITE if u.selected else Color(0.35, 0.75, 1.0))
	# Auftrag: goldene Markierung
	var golds := 0
	if world.quest and is_instance_valid(world.quest):
		var pr := 4.0 + sin(Time.get_ticks_msec() * 0.008) * 1.5
		for tgt in world.quest.gold_targets:
			if tgt != null and is_instance_valid(tgt):
				var gp := _to_map(tgt.global_position)
				draw_circle(gp, pr + 2.0, Color(1.0, 0.82, 0.2, 0.5))
				draw_circle(gp, pr, Color(1.0, 0.85, 0.25))
				golds += 1
	if golds > 0 and is_instance_valid(world.quest.giver):
		draw_arc(_to_map(world.quest.giver.global_position), 4.5, 0.0, TAU, 20, Color(1.0, 0.85, 0.25), 1.5)
	elif world.quest and world.quest.state == "wartet" and world.quest.show_markers and is_instance_valid(world.quest.giver):
		draw_circle(_to_map(world.quest.giver.global_position), 3.5, Color(1.0, 0.85, 0.25))
	# Kamera-Sichtbereich
	var cam: Camera3D = world.rig.cam
	var vs := get_viewport().get_visible_rect().size
	var plane := Plane(Vector3.UP, world.rig.focus.y)
	var pts := PackedVector2Array()
	for c in [Vector2(0, 0), Vector2(vs.x, 0), Vector2(vs.x, vs.y), Vector2(0, vs.y)]:
		var hit = plane.intersects_ray(cam.project_ray_origin(c), cam.project_ray_normal(c))
		if hit == null:
			var dir := cam.project_ray_normal(c)
			dir.y = 0
			hit = cam.global_position + dir.normalized() * 300.0
		pts.append(_to_map(hit))
	pts.append(pts[0])
	draw_polyline(pts, Color(1, 1, 1, 0.8), 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.75, 0.6, 0.3), false, 2.0)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_drag = mb.pressed
			if mb.pressed:
				world.rig.center_on(_to_world(mb.position))
		accept_event()
	elif event is InputEventMouseMotion and _drag:
		world.rig.center_on(_to_world((event as InputEventMouseMotion).position))
		accept_event()

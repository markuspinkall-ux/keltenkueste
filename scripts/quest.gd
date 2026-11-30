class_name Quest
extends Node
## Grundlage aller Aufträge: goldenes „!“ über dem Auftraggeber, Filmszenen-Dialoge,
## goldene Zielmarkierungen (beliebig viele) und Übergabe-Ring am Auftraggeber.
## Es ist immer nur ein Auftrag aktiv – die Reihenfolge legt world.gd (QUEST_CHAIN) fest.

var world: Node
var giver: Villager
var state := "wartet"        # wartet, laeuft, fertig
var deliver_radius := 10.0
var show_markers := true     # ab Auftrag 3: keine Hilfsmarkierungen mehr (selbst suchen)
var marker: Label3D
var gold_targets: Array = []
var _gold_rings: Array = []
var _gold_beams: Array = []
var _gold_giver_ring: MeshInstance3D
var _t := 0.0
var auto_advance := 0.0      # > 0: Dialoge im Testmodus automatisch weiterschalten
var snap_prefix := ""        # Testmodus: Screenshots je Szene
var _snap_i := 0


## Titel für Hinweise und Auftragsanzeige
func title() -> String:
	return "Auftrag"


func setup(w: Node, giver_villager: Villager) -> void:
	world = w
	giver = giver_villager
	giver.quest_role = "auftraggeber"
	marker = Label3D.new()
	marker.text = "!"
	marker.font_size = 160
	marker.pixel_size = 0.02
	marker.outline_size = 28
	marker.modulate = Color(1.0, 0.82, 0.2)
	marker.outline_modulate = Color(0.35, 0.18, 0.0)
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.no_depth_test = true
	marker.position = Vector3(0, giver.def.height + 1.9, 0)
	giver.add_child(marker)
	_on_setup()


func _on_setup() -> void:
	pass


func is_giver(e: Node3D) -> bool:
	return state == "wartet" and e == giver


# ---- Verhalten des Auftraggebers (von villager.gd abgefragt)
## true: Auftraggeber folgt nicht dem Tagesablauf, sondern wartet an wait_spot()
func holds_giver() -> bool:
	return state == "laeuft"


func wait_spot() -> Vector3:
	return world.campfire_pos + Vector3(3.5, 0, 3.0)


func look_pos() -> Vector3:
	return world.village_center()


func giver_status() -> String:
	return "Wartet auf deine Hilfe"


func start() -> void:
	pass


func _process(delta: float) -> void:
	_t += delta
	if marker and is_instance_valid(marker):
		marker.position.y = giver.def.height + 1.9 + sin(_t * 3.0) * 0.25
	_update_gold()
	_tick(delta)


func _tick(_delta: float) -> void:
	pass


func _remove_marker() -> void:
	if marker and is_instance_valid(marker):
		marker.queue_free()
	marker = null


## Auftrag abschließen: Markierungen weg, Auftraggeber frei, Kette weiterschalten.
func _finish() -> void:
	state = "fertig"
	set_gold([])
	world.hud.set_quest("", "", false)
	if is_instance_valid(giver):
		giver.quest_role = ""
		giver.day_phase = ""
	world.on_quest_finished(self)


## Auftrag ohne Ergebnis entfernen (z. B. beim Laden eines Spielstands).
func abort() -> void:
	_remove_marker()
	set_gold([])
	if is_instance_valid(giver):
		giver.quest_role = ""
	for n in _gold_rings + _gold_beams + [_gold_giver_ring]:
		if n and is_instance_valid(n):
			n.queue_free()
	queue_free()


# ------------------------------------------------------------------ Filmszenen-Helfer
func _face_camera(v: Node3D) -> void:
	var cam: Vector3 = world.rig.cam.global_position
	v.rotation.y = atan2(cam.x - v.global_position.x, cam.z - v.global_position.z)


func _say(who: String, text: String) -> void:
	if snap_prefix != "":
		world.hud.show_dialog(who, text)
		await world.get_tree().create_timer(0.6).timeout
		await Game.snap("%s_%02d.png" % [snap_prefix, _next_snap()])
	await world.hud.dialog(who, text, auto_advance)


func _next_snap() -> int:
	_snap_i += 1
	return _snap_i


# ------------------------------------------------------------------ Goldene Markierung
func set_gold(targets: Array) -> void:
	gold_targets = targets.duplicate()
	if _gold_giver_ring == null:
		_gold_giver_ring = world.make_ring(2.2, Color(1.0, 0.8, 0.2, 0.8), 0.1)
		world.add_child(_gold_giver_ring)
	while _gold_rings.size() < gold_targets.size():
		var r: MeshInstance3D = world.make_ring(2.2, Color(1.0, 0.8, 0.2, 1.0), 0.16)
		world.add_child(r)
		_gold_rings.append(r)
		var beam := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.6
		cm.bottom_radius = 1.4
		cm.height = 40.0
		beam.mesh = cm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1.0, 0.82, 0.3, 0.22)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		# nahe an der Kamera ausblenden, damit eine Lichtsäule nie das Bild überstrahlt
		m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
		m.distance_fade_min_distance = 10.0
		m.distance_fade_max_distance = 35.0
		beam.material_override = m
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(beam)
		_gold_beams.append(beam)
	for i in _gold_rings.size():
		var on := i < gold_targets.size()
		_gold_rings[i].visible = on
		_gold_beams[i].visible = on
	_gold_giver_ring.visible = not gold_targets.is_empty()


func _update_gold() -> void:
	for i in mini(gold_targets.size(), _gold_rings.size()):
		var tgt = gold_targets[i]
		if tgt == null or not is_instance_valid(tgt):
			_gold_rings[i].visible = false
			_gold_beams[i].visible = false
			continue
		var p: Vector3 = tgt.global_position
		var y := maxf(p.y, Game.SEA_LEVEL) + 0.15
		var pulse := 1.0 + sin(_t * 4.0 + i * 0.7) * 0.12
		_gold_rings[i].global_position = Vector3(p.x, y, p.z)
		_gold_rings[i].scale = Vector3(pulse, 1, pulse)
		_gold_beams[i].global_position = Vector3(p.x, y + 20.0, p.z)
	if _gold_giver_ring and _gold_giver_ring.visible and is_instance_valid(giver):
		_gold_giver_ring.global_position = giver.global_position + Vector3.UP * 0.15
		var gpulse := 1.0 + sin(_t * 4.0 + 1.5) * 0.1
		_gold_giver_ring.scale = Vector3(gpulse, 1, gpulse) * (deliver_radius / 2.2 * 0.5)
		_gold_giver_ring.scale.y = 1.0

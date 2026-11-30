class_name QuestBoat
extends Quest
## Auftrag 3 „Ein Boot für die Fischer“.
##   Ein Dorfbewohner will ein Fischerboot bauen und braucht dafür Holz:
##   fünf volle Hände (500 Holz), abgelegt bei ihm am Strand.
##   Danach baut er das Boot, sticht in See und angelt – das Dorf bekommt regelmäßig Fisch.
##   Ab diesem Auftrag gibt es keine goldenen Markierungen mehr: Du musst selbst suchen.

const HANDS := 5
const HAND_SIZE := 100
const NEEDED := HANDS * HAND_SIZE

var delivered := 0
var site := Vector3.ZERO        # Bauplatz am Strand
var sea_dir := Vector3.FORWARD   # Richtung aufs offene Meer
var pile: Node3D
var _logs: Array = []
var boat: FishingBoat


func title() -> String:
	return "Ein Boot für die Fischer"


func _on_setup() -> void:
	show_markers = false
	deliver_radius = 14.0
	var s: Array = world.find_boat_site()
	site = s[0]
	sea_dir = s[1]


func holds_giver() -> bool:
	if state != "laeuft":
		return false
	return world.schedule_phase(giver.personal_offset) != "schlaf"


func wait_spot() -> Vector3:
	return site - sea_dir * 3.0


func look_pos() -> Vector3:
	return site + sea_dir * 20.0


func giver_status() -> String:
	return "Wartet am Strand auf Holz für das Boot (%d/%d Hände)" % [delivered / HAND_SIZE, HANDS]


## Wird von world.deliver_cargo gefragt: Holz am Bauplatz annehmen?
func take_cargo(p: Vector3, type: String, amount: int) -> bool:
	if state != "laeuft" or type != "holz" or world.cutscene:
		return false
	if Vector2(p.x - site.x, p.z - site.z).length() > deliver_radius and Vector2(p.x - giver.global_position.x, p.z - giver.global_position.z).length() > deliver_radius:
		return false
	var before := delivered / HAND_SIZE
	delivered = mini(delivered + amount, NEEDED)
	var hands := delivered / HAND_SIZE
	world.float_text(site + Vector3.UP * 3.0, "+%d Holz" % amount, Game.RES_COLORS["holz"])
	var lines := ["Prächtiges Holz!", "Das gibt einen guten Kiel.", "Noch ein wenig mehr …", "Bald ist es genug!", "Genug für ein ganzes Boot!"]
	world.float_text(giver.global_position + Vector3.UP * 4.6, lines[clampi(hands - 1, 0, lines.size() - 1)], Color(0.7, 1.0, 0.7))
	Game.add_alignment(1.0)
	_update_pile()
	if hands > before:
		Game.notify("Holz für das Boot: %d von %d Händen." % [hands, HANDS])
	if delivered >= NEEDED:
		_resolve()
	return true


func _tick(_delta: float) -> void:
	if state != "laeuft" or world.cutscene:
		return
	world.hud.set_quest("Auftrag: " + title(), "Holz für das Boot: %d / %d volle Hände" % [delivered / HAND_SIZE, HANDS], false)


# ------------------------------------------------------------------ Start
func start() -> void:
	if state != "wartet":
		return
	state = "laeuft"
	_remove_marker()
	giver.cmd_stop()
	giver.day_phase = ""
	world.begin_cutscene()
	await world.cine_to(giver.global_position, 13.0, 1.8)
	_face_camera(giver)
	await _say(giver.villager_name, "Ehrwürdiger! Draußen auf dem Meer ziehen die großen Fischschwärme – doch vom Ufer aus erreichen wir sie nicht.")
	await _say(giver.villager_name, "Mit einem Boot könnte ich hinausfahren und das ganze Dorf mit Fisch versorgen.")
	await _say(giver.villager_name, "Dafür brauche ich Holz, viel Holz: fünf volle Hände deiner göttlichen Hand.")
	await world.cine_to(site, 22.0, 2.4)
	await _say(giver.villager_name, "Dort unten am Strand werde ich es bauen. Bring mir das Holz dorthin – ich warte auf dich.")
	await world.cine_back()
	world.end_cutscene()
	_make_pile()
	Game.notify("Bring dem Bootsbauer fünf volle Hände Holz an den Strand.")


func _make_pile() -> void:
	# Bauplatz freiräumen: Bäume am Strand stehen sonst im Weg (und in der Sicht)
	for r in world.resources.duplicate():
		if is_instance_valid(r) and r.res_type == "holz" and Vector2(r.global_position.x - site.x, r.global_position.z - site.z).length() < 11.0:
			world.resources.erase(r)
			world.resource_list.erase(r)
			world.decorations.erase(r)
			r.queue_free()
	world._obstacles_dirty = true
	pile = Node3D.new()
	pile.name = "Bootsbauplatz"
	pile.position = Vector3(site.x, world.terrain.height_at(site.x, site.z), site.z)
	pile.rotation.y = atan2(sea_dir.x, sea_dir.z)
	world.add_child(pile)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.5, 0.34, 0.2)
	wood.roughness = 0.9
	for i in 15:
		var lg := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.16
		cm.bottom_radius = 0.18
		cm.height = 3.2
		lg.mesh = cm
		lg.material_override = wood
		lg.rotation = Vector3(PI * 0.5, randf_range(-0.12, 0.12), 0)
		lg.position = Vector3((i % 5) * 0.38 - 0.76 - 2.6, 0.2 + (i / 5) * 0.33, randf_range(-0.2, 0.2))
		lg.visible = false
		pile.add_child(lg)
		_logs.append(lg)
	world.terrain.paint_dirt(pile.position, 5.0, 0.6)


func _update_pile() -> void:
	var n := int(float(delivered) / NEEDED * _logs.size())
	for i in _logs.size():
		_logs[i].visible = i < n


# ------------------------------------------------------------------ Bau und Ausfahrt
func _resolve() -> void:
	state = "abschluss"
	world.hud.set_quest("", "", false)
	world.begin_cutscene()
	await world.cine_to(site, 15.0, 1.8)
	_face_camera(giver)
	await _say(giver.villager_name, "Fünf volle Hände bestes Holz! Jetzt geht es ans Werk.")
	# Bauen: Hammerschläge, das Boot wächst aus dem Holzstapel
	boat = FishingBoat.new()
	boat.name = "Fischerboot"
	world.add_child(boat)
	var bp := site + sea_dir * 1.5
	bp.y = world.terrain.height_at(bp.x, bp.z) + 0.35
	boat.setup(world, bp, atan2(sea_dir.x, sea_dir.z))
	boat.shore = bp
	boat.scale = Vector3(0.05, 0.05, 0.05)
	var hammer := AudioStreamPlayer3D.new()
	hammer.stream = load("res://assets/audio/axthieb.ogg")
	hammer.max_distance = 80.0
	boat.add_child(hammer)
	for k in 8:
		hammer.pitch_scale = randf_range(0.9, 1.15)
		hammer.play()
		world.dust(bp + Vector3(randf_range(-2, 2), 0.3, randf_range(-2, 2)))
		var s := float(k + 1) / 8.0
		var tw := boat.create_tween()
		tw.tween_property(boat, "scale", Vector3.ONE * s, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		for i in _logs.size():
			_logs[i].visible = i < int((1.0 - s) * _logs.size())
		await world.get_tree().create_timer(0.55).timeout
	if pile and is_instance_valid(pile):
		pile.queue_free()
	await _say(giver.villager_name, "Sie ist fertig! Möge sie mich sicher über die Wellen tragen.")
	# Einsteigen und hinausfahren
	boat.board(giver)
	var dest: Vector3 = world.find_fishing_spot(bp, sea_dir)
	boat.sea_spot = dest
	var dur := 9.0
	var tw2 := world.create_tween()
	tw2.set_parallel(true)
	tw2.tween_property(boat, "global_position", Vector3(dest.x, Game.SEA_LEVEL, dest.z), dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw2.tween_property(world.rig, "focus", Vector3(dest.x, Game.SEA_LEVEL, dest.z), dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw2.tween_property(world.rig, "target_dist", 24.0, dur)
	if snap_prefix != "":
		await world.get_tree().create_timer(dur * 0.45).timeout
		await Game.snap("%s_%02d.png" % [snap_prefix, _next_snap()])
	await tw2.finished
	boat.fishing = true
	await world.get_tree().create_timer(1.2).timeout
	await _say(giver.villager_name, "Die Angel ist ausgeworfen! Ab heute gibt es Fisch für das ganze Dorf.")
	Game.add_faith(6.0)
	Game.add_alignment(10.0)
	world.world_text_faith(giver.global_position, 6.0, 10.0)
	Game.notify("Auftrag erfüllt: Das Dorf hat ein Fischerboot!  +6 %% Glaube, regelmäßig Fisch.")
	world.fishing_boat = boat
	world.fisher_name = giver.villager_name
	world.end_cutscene()
	world.hud.refresh_top()
	_finish()
	giver.quest_role = "fischer"

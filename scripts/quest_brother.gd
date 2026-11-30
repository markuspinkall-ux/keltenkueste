class_name QuestBrother
extends Node
## Probe-Auftrag „Der verschollene Bruder“.
##   1. Über einem Dorfbewohner schwebt ein goldenes „!“. Klick darauf startet den Auftrag.
##   2. Filmszene: Die Kamera fährt auf den Bewohner, er bittet um Hilfe.
##   3. Die Kamera schwenkt aufs Meer: Sein Bruder kämpft im Wasser um sein Leben.
##   4. Der Bruder ist golden markiert. Nach 30 Sekunden ertrinkt er.
##   5. Bringt die Hand ihn zum Bruder: lebend = Glaube + Liebe, tot = Glaube + Furcht.

const DROWN_TIME := 30.0
const DELIVER_RADIUS := 10.0
const BROTHER_NAME := "Aodh"

var world: Node
var giver: Villager
var brother: Villager
var state := "wartet"        # wartet, laeuft, fertig
var drown_t := DROWN_TIME
var sea_pos := Vector3.ZERO
var marker: Label3D
var _gold_target: Node3D
var _gold_ring: MeshInstance3D
var _gold_beam: MeshInstance3D
var _gold_giver_ring: MeshInstance3D
var _t := 0.0
var auto_advance := 0.0      # > 0: Dialoge im Testmodus automatisch weiterschalten
var snap_prefix := ""        # Testmodus: Screenshots je Szene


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


func is_giver(e: Node3D) -> bool:
	return state == "wartet" and e == giver


func _process(delta: float) -> void:
	_t += delta
	if marker and is_instance_valid(marker):
		marker.position.y = giver.def.height + 1.9 + sin(_t * 3.0) * 0.25
	_update_gold(delta)
	if state != "laeuft" or world.cutscene:
		return
	if not is_instance_valid(brother):
		return
	# Ertrinken: läuft nur, solange er im Wasser treibt
	if brother.vmode == Villager.V.DROWNING:
		drown_t -= delta
		if drown_t <= 0.0:
			drown_t = 0.0
			brother.drown_die()
			Game.notify("%s ist ertrunken." % BROTHER_NAME)
	var alive := brother.vmode != Villager.V.DEAD
	if brother.vmode == Villager.V.HELD:
		alive = not brother.was_dead
	if alive and brother.vmode == Villager.V.DROWNING:
		world.hud.set_quest("Auftrag: Der verschollene Bruder", "Rette %s aus dem Meer!  Noch %d s" % [BROTHER_NAME, int(ceil(drown_t))], drown_t < 10.0)
	elif alive:
		world.hud.set_quest("Auftrag: Der verschollene Bruder", "Bring %s zu seinem Bruder %s." % [BROTHER_NAME, giver.villager_name], false)
	else:
		world.hud.set_quest("Auftrag: Der verschollene Bruder", "%s ist tot. Bring ihn zu %s." % [BROTHER_NAME, giver.villager_name], true)
	# Übergabe: abgelegt in der Nähe des Bruders
	if brother.vmode in [Villager.V.NORMAL, Villager.V.STUNNED, Villager.V.DEAD] and brother.vmode != Villager.V.HELD:
		var d := Vector2(brother.global_position.x - giver.global_position.x, brother.global_position.z - giver.global_position.z).length()
		var on_land: bool = world.terrain.height_at(brother.global_position.x, brother.global_position.z) > Game.SEA_LEVEL
		if d < DELIVER_RADIUS and on_land:
			_resolve(brother.vmode != Villager.V.DEAD)


# ------------------------------------------------------------------ Start
func start() -> void:
	if state != "wartet":
		return
	state = "laeuft"
	marker.queue_free()
	marker = null
	giver.cmd_stop()
	giver.day_phase = ""
	world.begin_cutscene()
	await world.cine_to(giver.global_position, 14.0, 1.8)
	_face_camera(giver)
	await _say(giver.villager_name, "Ehrwürdiger, verzeih, dass ich dich störe … Mein Bruder %s ist gestern Abend nicht nach Hause gekommen." % BROTHER_NAME)
	await _say(giver.villager_name, "Ich mache mir solche Sorgen. Zuletzt hat ihn jemand unten an der Küste gesehen.")
	await _say(giver.villager_name, "Er kann nicht schwimmen! Bitte – kannst du nach ihm schauen?")
	_spawn_brother()
	await world.cine_to(sea_pos, 20.0, 2.6)
	await _say(BROTHER_NAME, "Hilfe! Hilfe! Ich … kann nicht … schwimmen!")
	await _say(giver.villager_name, "Da draußen ist er! Bitte, hol ihn aus dem Wasser und bring ihn zu mir!")
	world.end_cutscene()
	_set_gold(brother)
	Game.notify("Rette %s! Er hält sich nur noch %d Sekunden über Wasser." % [BROTHER_NAME, int(DROWN_TIME)])


func _spawn_brother() -> void:
	sea_pos = _find_sea_spot()
	var home: Node3D = giver.home
	brother = world.spawn_villager("holzfaeller", sea_pos, home, BROTHER_NAME)
	brother.quest_role = "bruder"
	brother.cant_swim = true
	brother.start_drowning()
	drown_t = DROWN_TIME


## Stelle im offenen Meer vor der Küste der Startinsel (tief genug, aber nah genug).
func _find_sea_spot() -> Vector3:
	var c: Vector3 = world.village_center()
	var best := c + Vector3(180, 0, 0)
	for k in 72:
		var a := TAU * k / 72.0 + 0.3
		for r in range(140, 230, 4):
			var x := c.x + cos(a) * r
			var z := c.z + sin(a) * r
			var h: float = world.terrain.height_at(x, z)
			if h < -4.0 and h > -11.0:
				# nächster Punkt aufs Meer hinaus in dieser Richtung
				return Vector3(x + cos(a) * 14.0, Game.SEA_LEVEL, z + sin(a) * 14.0)
	return best


func _face_camera(v: Node3D) -> void:
	var cam: Vector3 = world.rig.cam.global_position
	v.rotation.y = atan2(cam.x - v.global_position.x, cam.z - v.global_position.z)


func _say(who: String, text: String) -> void:
	if snap_prefix != "":
		world.hud.show_dialog(who, text)
		await world.get_tree().create_timer(0.6).timeout
		await Game.snap("%s_%02d.png" % [snap_prefix, _next_snap()])
	await world.hud.dialog(who, text, auto_advance)


var _snap_i := 0


func _next_snap() -> int:
	_snap_i += 1
	return _snap_i


# ------------------------------------------------------------------ Ende
func _resolve(alive: bool) -> void:
	state = "fertig"
	_set_gold(null)
	world.hud.set_quest("", "", false)
	world.begin_cutscene()
	var mid: Vector3 = giver.global_position.lerp(brother.global_position, 0.5)
	await world.cine_to(mid, 14.0, 1.6)
	_face_camera(giver)
	if alive:
		brother.vmode = Villager.V.NORMAL
		brother.pivot.rotation = Vector3.ZERO
		brother.cant_swim = false
		brother.state = Unit.S.IDLE
		_face_camera(brother)
		await _say(giver.villager_name, "%s! Du lebst! Den Göttern sei Dank!" % BROTHER_NAME)
		await _say(BROTHER_NAME, "Eine riesige Hand hat mich aus den Wellen gehoben … Ich danke dir, Ehrwürdiger!")
		await _say(giver.villager_name, "Wir werden dir ewig dankbar sein. Das ganze Dorf soll von deiner Güte hören!")
		Game.add_faith(8.0)
		Game.add_alignment(14.0)
		world.world_text_faith(giver.global_position, 8.0, 14.0)
		Game.notify("Auftrag erfüllt: %s ist gerettet!  +8 %% Glaube, das Volk liebt dich." % BROTHER_NAME)
	else:
		await _say(giver.villager_name, "Nein … %s … Er ist tot. Du hast ihn ertrinken lassen …" % BROTHER_NAME)
		await _say(giver.villager_name, "Du hättest ihn retten können. Du hast zugesehen, wie er unterging!")
		await _say(giver.villager_name, "Ich … ich werde tun, was du verlangst. Aber ich fürchte dich. Wir alle fürchten dich.")
		Game.add_faith(4.0)
		Game.add_alignment(-14.0)
		world.world_text_faith(giver.global_position, 4.0, -14.0)
		Game.notify("Auftrag beendet: %s ist tot. Das Volk fürchtet dich.  +4 %% Glaube" % BROTHER_NAME)
		var pos := brother.global_position
		world.units.erase(brother)
		brother.queue_free()
		var g: Node3D = world._make_rock(Vector3(0.35, 0.7, 0.15), randf() * TAU, true)
		g.position = Vector3(pos.x, world.terrain.height_at(pos.x, pos.z) - 0.3, pos.z)
		world.add_child(g)
	giver.quest_role = ""
	giver.day_phase = ""
	if is_instance_valid(brother):
		brother.quest_role = ""
		brother.day_phase = ""
	world.end_cutscene()
	world.hud.refresh_top()


# ------------------------------------------------------------------ Goldene Markierung
func _set_gold(target: Node3D) -> void:
	_gold_target = target
	if _gold_ring == null:
		_gold_ring = world.make_ring(2.2, Color(1.0, 0.8, 0.2, 1.0), 0.16)
		world.add_child(_gold_ring)
		_gold_giver_ring = world.make_ring(2.2, Color(1.0, 0.8, 0.2, 0.8), 0.1)
		world.add_child(_gold_giver_ring)
		_gold_beam = MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.6
		cm.bottom_radius = 1.4
		cm.height = 40.0
		_gold_beam.mesh = cm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(1.0, 0.82, 0.3, 0.22)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_gold_beam.material_override = m
		_gold_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(_gold_beam)
	var on := target != null
	_gold_ring.visible = on
	_gold_beam.visible = on
	_gold_giver_ring.visible = on


func _update_gold(_delta: float) -> void:
	if _gold_target == null or not is_instance_valid(_gold_target) or _gold_ring == null:
		return
	var p: Vector3 = _gold_target.global_position
	var y := maxf(p.y, Game.SEA_LEVEL) + 0.15
	var pulse := 1.0 + sin(_t * 4.0) * 0.12
	_gold_ring.global_position = Vector3(p.x, y, p.z)
	_gold_ring.scale = Vector3(pulse, 1, pulse)
	_gold_beam.global_position = Vector3(p.x, y + 20.0, p.z)
	var gp: Vector3 = giver.global_position
	_gold_giver_ring.global_position = gp + Vector3.UP * 0.15
	var gpulse := 1.0 + sin(_t * 4.0 + 1.5) * 0.1
	_gold_giver_ring.scale = Vector3(gpulse, 1, gpulse) * (DELIVER_RADIUS / 2.2 * 0.5)
	_gold_giver_ring.scale.y = 1.0

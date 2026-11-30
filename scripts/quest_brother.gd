class_name QuestBrother
extends Quest
## Auftrag 1 „Der verschollene Bruder“.
##   1. Über einem Dorfbewohner schwebt ein goldenes „!“. Klick darauf startet den Auftrag.
##   2. Filmszene: Die Kamera fährt auf den Bewohner, er bittet um Hilfe.
##   3. Die Kamera schwenkt aufs Meer: Sein Bruder kämpft im Wasser um sein Leben.
##   4. Der Bruder ist golden markiert. Nach 30 Sekunden ertrinkt er.
##   5. Bringt die Hand ihn zum Bruder: lebend = Glaube + Liebe, tot = Glaube + Furcht.

const DROWN_TIME := 30.0
const BROTHER_NAME := "Aodh"

var brother: Villager
var drown_t := DROWN_TIME
var sea_pos := Vector3.ZERO


func title() -> String:
	return "Der verschollene Bruder"


func look_pos() -> Vector3:
	return sea_pos


func giver_status() -> String:
	return "Wartet voller Sorge auf seinen Bruder"


func _tick(delta: float) -> void:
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
	var t := "Auftrag: " + title()
	if alive and brother.vmode == Villager.V.DROWNING:
		world.hud.set_quest(t, "Rette %s aus dem Meer!  Noch %d s" % [BROTHER_NAME, int(ceil(drown_t))], drown_t < 10.0)
	elif alive:
		world.hud.set_quest(t, "Bring %s zu seinem Bruder %s." % [BROTHER_NAME, giver.villager_name], false)
	else:
		world.hud.set_quest(t, "%s ist tot. Bring ihn zu %s." % [BROTHER_NAME, giver.villager_name], true)
	# Übergabe: abgelegt in der Nähe des Bruders
	if brother.vmode in [Villager.V.NORMAL, Villager.V.STUNNED, Villager.V.DEAD]:
		var d := Vector2(brother.global_position.x - giver.global_position.x, brother.global_position.z - giver.global_position.z).length()
		var on_land: bool = world.terrain.height_at(brother.global_position.x, brother.global_position.z) > Game.SEA_LEVEL
		if d < deliver_radius and on_land:
			_resolve(brother.vmode != Villager.V.DEAD)


# ------------------------------------------------------------------ Start
func start() -> void:
	if state != "wartet":
		return
	state = "laeuft"
	_remove_marker()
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
	await world.cine_back()
	world.end_cutscene()
	set_gold([brother])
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
		for r in range(150, 340, 4):
			var x := c.x + cos(a) * r
			var z := c.z + sin(a) * r
			var h: float = world.terrain.height_at(x, z)
			if h < -4.0 and h > -11.0:
				return Vector3(x + cos(a) * 14.0, Game.SEA_LEVEL, z + sin(a) * 14.0)
	return best


# ------------------------------------------------------------------ Ende
func _resolve(alive: bool) -> void:
	state = "abschluss"
	set_gold([])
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
	if is_instance_valid(brother):
		brother.quest_role = ""
		brother.day_phase = ""
	world.end_cutscene()
	world.hud.refresh_top()
	_finish()

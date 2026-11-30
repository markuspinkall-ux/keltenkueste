class_name QuestHunter
extends Quest
## Auftrag 2 „Hunger in der Jägerhütte“.
##   1. Ein Jäger hat sich das Bein verstaucht. Er humpelt vor seiner Hütte, über ihm das „!“.
##   2. Filmszene: Kamera fährt auf ihn zu, er und seine Frau bitten um Hilfe – die Familie hungert.
##   3. Die Kamera schwenkt zu einer Rehherde auf einer Lichtung. Die Rehe sind golden markiert.
##   4. Ein Griff der Gotteshand tötet ein Reh sofort. Fünf erlegte Rehe vor seine Hütte legen.
##   5. Abschluss-Filmszene: Dank der Familie, Glaube + Liebe + Nahrung.

const NEEDED := 5
const HUNTER_NAME := "Lorcan"
const SON_FALLBACK := "Declan"

var delivered := 0
var herd_pos := Vector3.ZERO
var son: Villager
var son_name := SON_FALLBACK
var _retarget_t := 0.0


func title() -> String:
	return "Hunger in der Jägerhütte"


func _on_setup() -> void:
	# Der Jäger heißt Lorcan (Vater einer Familie mit mehreren Kindern)
	giver.villager_name = HUNTER_NAME
	giver.display_name = "%s (Jäger)" % HUNTER_NAME
	giver.limp = true
	giver.cmd_stop()
	giver.hunting = false
	deliver_radius = 9.0


## Der Jäger kann nicht jagen: er bleibt (außer nachts) humpelnd vor seiner Hütte.
func holds_giver() -> bool:
	if state != "wartet" and state != "laeuft":
		return false
	return world.schedule_phase(giver.personal_offset) != "schlaf"


func wait_spot() -> Vector3:
	var h: Node3D = giver.home
	if h == null or not is_instance_valid(h):
		return world.campfire_pos + Vector3(-3.5, 0, 3.0)
	var dir := Vector3(sin(h.rotation.y), 0, cos(h.rotation.y))
	var p: Vector3 = h.global_position + dir * (h.radius + 3.0)
	p.y = world.terrain.height_at(p.x, p.z)
	return p


func look_pos() -> Vector3:
	if state == "laeuft":
		return herd_pos
	return world.campfire_pos


func giver_status() -> String:
	if state == "laeuft":
		return "Hofft auf Rehe für seine hungernde Familie (%d/%d)" % [delivered, NEEDED]
	return "Humpelt – hat sich das Bein verstaucht"


func wants_carcasses() -> bool:
	return state == "laeuft"


# ------------------------------------------------------------------ Ablauf
func _tick(delta: float) -> void:
	if state != "laeuft" or world.cutscene:
		return
	# Abgabe: erlegte Rehe, die vor der Hütte liegen
	for a in world.carcasses.duplicate():
		if not is_instance_valid(a) or a.held or a.flying:
			continue
		var d := Vector2(a.global_position.x - giver.global_position.x, a.global_position.z - giver.global_position.z).length()
		if d < deliver_radius:
			_take(a)
			if delivered >= NEEDED:
				_resolve()
				return
	_retarget_t -= delta
	if _retarget_t <= 0.0:
		_retarget_t = 0.5
		_update_targets()
	var held_txt := ""
	if world.hand.held and world.hand.held is Animal:
		held_txt = "  · Ein Reh in deiner Hand"
	world.hud.set_quest("Auftrag: " + title(), "Bring %d Rehe vor %ss Hütte.  Abgegeben: %d/%d%s" % [NEEDED, giver.villager_name, delivered, NEEDED, held_txt], false)


## Goldene Markierung: noch benötigte Rehe (zuerst schon erlegte, dann die nächsten lebenden).
func _update_targets() -> void:
	var need := NEEDED - delivered
	var list: Array = []
	for a in world.carcasses:
		if is_instance_valid(a) and not a.held and list.size() < need:
			list.append(a)
	var alive: Array = []
	for a in world.animals:
		if a.type == "reh" and not a.dead:
			alive.append(a)
	var ref: Vector3 = herd_pos
	alive.sort_custom(func(x, y): return x.global_position.distance_squared_to(ref) < y.global_position.distance_squared_to(ref))
	var held_n := 1 if (world.hand.held and world.hand.held is Animal) else 0
	for a in alive:
		if list.size() >= need - held_n:
			break
		list.append(a)
	set_gold(list)
	# Übergabering am Jäger auch sichtbar, solange ein Reh getragen wird
	if _gold_giver_ring:
		_gold_giver_ring.visible = true


func _take(a: Node3D) -> void:
	delivered += 1
	Game.add_res("nahrung", 20)
	world.float_text(a.global_position + Vector3.UP * 3.0, "+1 Reh (%d/%d)" % [delivered, NEEDED], Color(1.0, 0.85, 0.35))
	var lines := ["Den Göttern sei Dank!", "Noch eins! Die Kinder werden satt.", "Was für ein prächtiges Tier!", "Du bist gut zu uns, Ehrwürdiger."]
	world.float_text(giver.global_position + Vector3.UP * 4.8, lines[(delivered - 1) % lines.size()], Color(0.7, 1.0, 0.7))
	Game.add_alignment(1.5)
	# bleibt eine Weile als Beute vor der Hütte liegen, dann wird es verarbeitet
	a._remove_carcass(true, 25.0)
	Game.notify("Reh abgegeben: %d von %d." % [delivered, NEEDED])
	_retarget_t = 0.0


func start() -> void:
	if state != "wartet":
		return
	state = "laeuft"
	_remove_marker()
	giver.cmd_stop()
	world.begin_cutscene()
	await world.cine_to(giver.global_position, 13.0, 1.8)
	_face_camera(giver)
	_bring_son()
	await _say(giver.villager_name, "Ehrwürdiger … sieh mich an. Bei der letzten Jagd bin ich im Bachlauf gestürzt und habe mir das Bein verstaucht.")
	await _say(giver.villager_name, "Ich kann kaum stehen, geschweige denn einem Reh nachstellen. Mein Bogen liegt seit Tagen unbenutzt in der Ecke.")
	await _say(_son_label(), "Seit drei Tagen haben meine kleinen Geschwister nichts Richtiges mehr gegessen. Die Vorratskammer ist leer …")
	await _say(giver.villager_name, "Fünf Rehe würden uns über den Winter bringen. Du bist mächtig – kannst du sie uns beschaffen?")
	_ensure_herd()
	_update_targets()
	await world.cine_to(herd_pos, 24.0, 2.6)
	await _say(giver.villager_name, "Dort drüben auf der Lichtung grasen sie. Ein einziger Griff deiner Hand genügt …")
	await _say(giver.villager_name, "Bring sie hierher, vor meine Hütte. Meine Familie wird es dir nie vergessen.")
	await world.cine_to(giver.global_position, 22.0, 1.6)
	_release_son()
	world.end_cutscene()
	_retarget_t = 0.0
	Game.notify("Fange 5 Rehe mit der Hand und lege sie vor %ss Hütte ab." % giver.villager_name)


## Sein ältester Sohn tritt in der Filmszene dazu (Mitbewohner derselben Hütte, falls vorhanden).
func _bring_son() -> void:
	son = null
	for u in world.units:
		if u != giver and u.home == giver.home and u.vmode == Villager.V.NORMAL and u.quest_role == "" and u.role != "jaeger":
			son = u
			break
	if son == null:
		return
	son_name = son.villager_name
	son.quest_role = "familie"
	son.cmd_stop()
	var right: Vector3 = world.rig.cam.global_basis.x
	var p: Vector3 = giver.global_position + right * 2.0
	p.y = world.terrain.height_at(p.x, p.z)
	son.global_position = p
	_face_camera(son)


func _son_label() -> String:
	return "%s, sein Sohn" % son_name


func _release_son() -> void:
	if son and is_instance_valid(son):
		son.quest_role = ""
		son.day_phase = ""


## Sorgt für eine Herde von mindestens fünf Rehen auf der Startinsel und merkt sich ihre Lage.
func _ensure_herd() -> void:
	var c: Vector3 = world.village_center()
	var near: Array = []
	for a in world.animals:
		if a.type == "reh" and not a.dead and a.global_position.distance_to(c) < 130.0:
			near.append(a)
	if near.size() < NEEDED + 1:
		var spot := _find_meadow(c)
		for k in NEEDED + 1 - near.size():
			var p := spot + Vector3(randf_range(-7, 7), 0, randf_range(-7, 7))
			world._spawn_deer(p)
			near.append(world.animals[world.animals.size() - 1])
	# Herdenmitte = dichteste Gruppe nahe dem Dorf
	near.sort_custom(func(x, y): return x.global_position.distance_squared_to(c) < y.global_position.distance_squared_to(c))
	var sum := Vector3.ZERO
	var n := mini(near.size(), 4)
	for i in n:
		sum += near[i].global_position
	herd_pos = sum / maxf(n, 1)


func _find_meadow(c: Vector3) -> Vector3:
	for k in 48:
		var a := TAU * k / 48.0 + 0.4
		for r in [70.0, 85.0, 100.0]:
			var p := c + Vector3(cos(a) * r, 0, sin(a) * r)
			var h: float = world.terrain.height_at(p.x, p.z)
			if h > 2.5 and world.terrain.slope_at(p.x, p.z) < 0.3 and _far_from_buildings(p, 25.0):
				return p
	return c + Vector3(60, 0, 0)


func _far_from_buildings(p: Vector3, d: float) -> bool:
	for b in world.buildings:
		if b.global_position.distance_to(p) < d:
			return false
	return true


# ------------------------------------------------------------------ Ende
func _resolve() -> void:
	state = "abschluss"
	set_gold([])
	world.hud.set_quest("", "", false)
	world.begin_cutscene()
	await world.cine_to(giver.global_position, 13.0, 1.6)
	_face_camera(giver)
	_bring_son()
	await _say(giver.villager_name, "Fünf Rehe! Heute Abend brodelt wieder ein Kessel über unserem Feuer.")
	await _say(_son_label(), "Die Kleinen werden endlich wieder satt … Ehrwürdiger, wir danken dir von ganzem Herzen.")
	await _say(giver.villager_name, "Sobald mein Bein verheilt ist, jage ich wieder – und das erste Reh gehört dir.")
	Game.add_faith(6.0)
	Game.add_alignment(10.0)
	Game.add_res("nahrung", 60)
	world.world_text_faith(giver.global_position, 6.0, 10.0)
	Game.notify("Auftrag erfüllt: Die Jägerfamilie ist satt!  +6 %% Glaube, +60 Nahrung, das Volk liebt dich.")
	_release_son()
	world.end_cutscene()
	world.hud.refresh_top()
	giver.limp = false
	_finish()

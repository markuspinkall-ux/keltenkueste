class_name Unit
extends Node3D
## Spielfigur (Holzfäller, Goldgräber, Krieger).
## Die GLB-Modelle haben noch kein Skelett – daher prozedurale Animation
## (Wippen beim Laufen, Ausholen beim Arbeiten, Atmen im Stand).
## Sobald ein GLB eine AnimationPlayer-Spur mit "idle"/"walk"/"work"/"attack"
## mitbringt, wird diese automatisch verwendet.

enum S { IDLE, MOVE, TO_RESOURCE, GATHER, IN_MINE, TO_DEPOSIT, TO_BUILD, BUILD, TO_ATTACK, ATTACK, SHOOT, TO_CARCASS, PICKUP, FARM }

const CAPACITY := 20         # Menge pro Arbeitsgang
const WORK_TIME := 20.0      # Sekunden Arbeit, dann zurück zum Lager
const STATE_NAMES := {
	S.IDLE: "Wartet", S.MOVE: "Unterwegs", S.TO_RESOURCE: "Geht zur Arbeit", S.GATHER: "Arbeitet",
	S.IN_MINE: "In der Mine", S.TO_DEPOSIT: "Bringt Rohstoffe", S.TO_BUILD: "Geht zur Baustelle",
	S.BUILD: "Baut", S.TO_ATTACK: "Pirscht sich an", S.ATTACK: "Kämpft",
	S.SHOOT: "Schießt", S.TO_CARCASS: "Holt die Beute", S.PICKUP: "Hebt die Beute auf",
	S.FARM: "Bestellt das Feld",
}

var kind := "unit"
var type := ""
var def: Dictionary
var display_name := ""
var world: Node
var state := S.IDLE
var target_pos := Vector3.ZERO
var target_node: Node3D = null
var last_resource: Node3D = null
var last_resource_pos := Vector3.ZERO
var carry_type := ""
var carry := 0
var speed := 4.5
var hp := 60
var max_hp := 60
var radius := 0.7
var pick_height := 2.0
var selected := false

var pivot: Node3D
var model: Node3D
var anim_player: AnimationPlayer
var ring: MeshInstance3D
var carry_wood: MeshInstance3D
var carry_gold: MeshInstance3D
var chips: CPUParticles3D

var phase := 0.0
var idle_t := 0.0
var moving := false
var working := false
var work_timer := 0.0
var stuck_t := 0.0
var _last_swing := 0.0
var _face_dir := Vector3.ZERO
var anim_mats: Array = []
var walk_amt := 0.0
var work_amt := 0.0
var hunting := false
var status_label: Label3D
var carry_meat: MeshInstance3D
var _status_t := 0.0
var _last_t := 0.0
var chop_sound: AudioStreamPlayer3D
var bow_sound: AudioStreamPlayer3D
var skel: Skeleton3D
var look_model := ""     # eigenes Modell für diesen Bewohner (jede Figur gibt es nur einmal)
var look_height := 0.0
var arm_lower := 0.85         # Standard-Rig: Oberarme so weit an den Körper senken
var fore_bend := 1.0          # Standard-Rig: Unterarme so weit nach unten beugen
var rig_style := ""       # "jaeger" (Ruhepose Bogen gespannt) oder "standard" (Arme seitlich)
var bones := {}
var aim_amt := 0.0
var bend_amt := 0.0
var recoil := 0.0
var nock := 0.0
var _progress_pos := Vector3.ZERO
var _progress_t := 0.0
var can_swim := false
var swimming := false


func setup(w: Node, t: String, pos: Vector3) -> void:
	world = w
	type = t
	def = Game.UNITS[t]
	display_name = def.name
	speed = def.speed
	hp = def.hp
	max_hp = def.hp
	pick_height = def.height + 0.2
	position = pos
	idle_t = randf() * 10.0

	pivot = Node3D.new()
	pivot.name = "Pivot"
	add_child(pivot)
	var mpath: String = look_model if look_model != "" else def.model
	var mh: float = look_height if look_height > 0.0 else def.height
	model = Game.make_model(mpath, "y", mh, def.yaw)
	pivot.add_child(model)
	rig_style = "jaeger" if mpath.contains("jaeger") else "standard"
	if skel and rig_style == "standard":
		# Ruhepose mit hängenden Armen: Arme bleiben ruhig (Ärmel und Kleid sind dort verwachsen)
		var a := skel.find_bone("mixamorig_LeftArm")
		var h := skel.find_bone("mixamorig_LeftHand")
		if a >= 0 and h >= 0:
			var dv := skel.get_bone_global_rest(h).origin - skel.get_bone_global_rest(a).origin
			if absf(dv.y) > 2.0 * absf(dv.x):
				rig_style = "haengend"
	anim_player = _find_anim(model)
	skel = _find_skel(model)
	if skel:
		for b in skel.get_bone_count():
			bones[skel.get_bone_name(b).replace("mixamorig_", "")] = b
	elif anim_player == null:
		anim_mats = Game.apply_anim_shader(model, 0, {"tool_mode": 1 if t == "holzfaeller" else 0})

	status_label = Label3D.new()
	status_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	status_label.no_depth_test = true
	status_label.font_size = 36
	status_label.pixel_size = 0.012
	status_label.outline_size = 10
	status_label.position = Vector3(0, def.height + 0.55, 0)
	status_label.visible = false
	add_child(status_label)

	ring = world.make_ring(1.15, Color(0.45, 1.0, 0.45, 0.95))
	ring.visible = false
	add_child(ring)

	carry_wood = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.7, 0.22, 0.22)
	carry_wood.mesh = bm
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.45, 0.3, 0.16)
	wm.roughness = 0.9
	carry_wood.material_override = wm
	carry_wood.position = Vector3(0.0, def.height * 0.78, -0.22)
	carry_wood.visible = false
	pivot.add_child(carry_wood)

	carry_gold = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.2
	sm.height = 0.34
	carry_gold.mesh = sm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(1.0, 0.78, 0.2)
	gm.metallic = 0.9
	gm.roughness = 0.3
	carry_gold.material_override = gm
	carry_gold.position = Vector3(0.0, def.height * 0.72, -0.25)
	carry_gold.visible = false
	pivot.add_child(carry_gold)

	carry_meat = MeshInstance3D.new()
	var mm := BoxMesh.new()
	mm.size = Vector3(0.45, 0.3, 0.3)
	carry_meat.mesh = mm
	var mmat := StandardMaterial3D.new()
	mmat.albedo_color = Color(0.55, 0.22, 0.18)
	carry_meat.material_override = mmat
	carry_meat.position = Vector3(0.0, def.height * 0.75, -0.25)
	carry_meat.visible = false
	pivot.add_child(carry_meat)

	if def.get("hunts", false):
		bow_sound = AudioStreamPlayer3D.new()
		bow_sound.stream = load("res://assets/audio/bogenschuss.ogg")
		bow_sound.volume_db = -6.0
		bow_sound.unit_size = 12.0
		bow_sound.max_distance = 90.0
		add_child(bow_sound)
	if t == "holzfaeller":
		chop_sound = AudioStreamPlayer3D.new()
		chop_sound.stream = load("res://assets/audio/axthieb.ogg")
		chop_sound.volume_db = -4.0
		chop_sound.unit_size = 12.0
		chop_sound.max_distance = 90.0
		add_child(chop_sound)

	chips = CPUParticles3D.new()
	chips.emitting = false
	chips.one_shot = true
	chips.amount = 10
	chips.lifetime = 0.7
	chips.explosiveness = 0.95
	chips.direction = Vector3(0, 1, 1)
	chips.spread = 50.0
	chips.initial_velocity_min = 2.0
	chips.initial_velocity_max = 4.0
	chips.gravity = Vector3(0, -12, 0)
	chips.scale_amount_min = 0.5
	chips.scale_amount_max = 1.0
	var cm := BoxMesh.new()
	cm.size = Vector3(0.07, 0.04, 0.05)
	chips.mesh = cm
	var chm := StandardMaterial3D.new()
	chm.albedo_color = Color(0.85, 0.7, 0.45) if def.gathers == "holz" else Color(0.55, 0.52, 0.48)
	chips.material_override = chm
	chips.position = Vector3(0, 1.1, 1.1)
	add_child(chips)


func _find_skel(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var r := _find_skel(c)
		if r:
			return r
	return null


func _find_anim(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var a := _find_anim(c)
		if a:
			return a
	return null


func set_selected(v: bool) -> void:
	selected = v
	ring.visible = v
	status_label.visible = v


func short_status() -> String:
	match state:
		S.GATHER: return "Fällt Holz %d/%d" % [carry, CAPACITY]
		S.IN_MINE: return "Gräbt Gold … %d s" % int(ceil(work_timer))
		S.TO_DEPOSIT: return "Bringt %d %s" % [carry, Game.RES_NAMES.get(carry_type, "")]
		S.TO_RESOURCE: return "Geht zur Arbeit"
		S.TO_ATTACK: return "Pirscht sich an"
		S.SHOOT: return "Schießt"
		S.TO_CARCASS: return "Holt die Beute"
		S.PICKUP: return "Hebt Beute auf"
		S.FARM: return "Feldarbeit %d s" % int(WORK_TIME - work_timer)
		S.ATTACK: return "Kämpft"
		S.BUILD: return "Baut"
		S.TO_BUILD: return "Zur Baustelle"
		S.MOVE: return "Läuft"
	return "Wartet"


func state_text() -> String:
	var s: String = STATE_NAMES.get(state, "")
	if carry > 0:
		s += " – trägt %d %s" % [carry, Game.RES_NAMES[carry_type]]
	return s


# ------------------------------------------------------------------ Befehle
func cmd_move(p: Vector3) -> void:
	target_pos = p
	target_node = null
	hunting = false
	state = S.MOVE
	stuck_t = 0.0
	_show_visible()


func cmd_stop() -> void:
	hunting = false
	state = S.IDLE
	target_node = null
	_show_visible()


func cmd_gather(r: Node3D) -> bool:
	if def.gathers == "" or r.res_type != def.gathers:
		return false
	target_node = r
	hunting = false
	last_resource = r
	last_resource_pos = r.global_position
	if carry > 0 and carry_type != r.res_type:
		carry = 0
		_update_carry()
	state = S.TO_RESOURCE
	_show_visible()
	return true


func cmd_build(b: Node3D) -> bool:
	if not def.can_build:
		return false
	target_node = b
	state = S.TO_BUILD
	_show_visible()
	return true


func cmd_attack(a: Node3D) -> bool:
	if a.kind == "animal" and not def.get("hunts", false):
		return false
	if a.kind != "animal" and type != "krieger":
		return false
	target_node = a
	hunting = true
	if carry > 0 and carry_type != "nahrung":
		carry = 0
		_update_carry()
	state = S.TO_ATTACK
	_show_visible()
	return true


func cmd_return() -> bool:
	if carry <= 0:
		return false
	state = S.TO_DEPOSIT
	return true


func _show_visible() -> void:
	if not visible:
		visible = true


# ------------------------------------------------------------------ Ablauf
func _process(delta: float) -> void:
	moving = false
	working = false
	match state:
		S.IDLE:
			pass
		S.MOVE:
			if _move_to(target_pos, 0.5, delta, null):
				state = S.IDLE
		S.TO_RESOURCE:
			if not _valid(target_node) or target_node.depleted:
				if not _find_new_resource():
					state = S.IDLE if carry == 0 else S.TO_DEPOSIT
			elif _move_to(target_node.global_position, target_node.radius + 0.7, delta, target_node):
				if target_node.res_type == "gold":
					state = S.IN_MINE
					work_timer = WORK_TIME
					visible = false
				else:
					state = S.GATHER
					work_timer = 0.0
		S.GATHER:
			if not _valid(target_node) or target_node.depleted:
				if carry > 0:
					state = S.TO_DEPOSIT
				elif not _find_new_resource():
					state = S.IDLE
			else:
				working = true
				_face(target_node.global_position, delta)
				work_timer += delta
				if work_timer >= 1.0:
					work_timer -= 1.0
					var got: int = target_node.take(1)
					if got > 0:
						carry += got
						carry_type = target_node.res_type
						_update_carry()
					if carry >= CAPACITY or target_node.depleted:
						state = S.TO_DEPOSIT
		S.IN_MINE:
			work_timer -= delta
			if work_timer <= 0.0:
				visible = true
				if _valid(target_node):
					var got: int = target_node.take(CAPACITY)
					carry = got
					carry_type = "gold"
					_update_carry()
				state = S.TO_DEPOSIT if carry > 0 else S.IDLE
		S.TO_DEPOSIT:
			var dep: Node3D = world.nearest_deposit(global_position, carry_type)
			if dep == null:
				Game.notify("Kein Lager für %s vorhanden!" % Game.RES_NAMES[carry_type])
				state = S.IDLE
			elif _move_to(dep.global_position, dep.radius + 0.9, delta, dep):
				var amount := carry
				var bonus: Dictionary = dep.def.get("bonus", {})
				amount = int(round(amount * (1.0 + bonus.get(carry_type, 0.0))))
				Game.add_res(carry_type, amount)
				world.float_text(dep.global_position + Vector3.UP * 6.0, "+%d %s" % [amount, Game.RES_NAMES[carry_type]], Game.RES_COLORS[carry_type])
				carry = 0
				_update_carry()
				if hunting:
					if not _find_new_prey():
						state = S.IDLE
				elif _valid(last_resource) and not last_resource.depleted:
					target_node = last_resource
					state = S.TO_RESOURCE
				elif not _find_new_resource():
					state = S.IDLE
		S.TO_BUILD:
			if not _valid(target_node) or target_node.complete:
				state = S.IDLE
			elif _move_to(target_node.global_position, target_node.radius + 0.7, delta, target_node):
				state = S.BUILD
		S.BUILD:
			if not _valid(target_node) or target_node.complete:
				state = S.IDLE
			else:
				working = true
				_face(target_node.global_position, delta)
				target_node.add_progress(delta)
		S.TO_ATTACK:
			if not _valid(target_node) or target_node.dead:
				_after_hunt()
			elif def.get("hunts", false):
				if _move_to(target_node.global_position, def.range * 0.85, delta, target_node):
					state = S.SHOOT
					work_timer = 0.0
					nock = 1.0
			elif _move_to(target_node.global_position, target_node.radius + 1.0, delta, target_node, 1.15):
				state = S.ATTACK
				work_timer = 0.5
		S.SHOOT:
			if not _valid(target_node) or target_node.get("god_carcass") == true:
				_after_hunt()
			elif target_node.dead:
				state = S.TO_CARCASS
			elif _flat_dist(target_node.global_position) > def.range:
				state = S.TO_ATTACK
			else:
				# seitlich zum Ziel stellen: Bogenarm (lokal -X) zeigt auf das Reh
				var d := target_node.global_position - global_position
				rotation.y = lerp_angle(rotation.y, atan2(d.z, -d.x), clampf(8.0 * delta, 0.0, 1.0))
				work_timer += delta
				nock = maxf(nock - delta * 1.6, 0.0)
				if work_timer >= 1.4:
					work_timer = 0.0
					nock = 1.0
					recoil = 1.0
					if bow_sound:
						bow_sound.pitch_scale = randf_range(0.92, 1.08)
						bow_sound.play()
					var prey := target_node
					var me := self
					world.shoot_arrow(global_position + Vector3.UP * def.height * 0.75, prey, func():
						if is_instance_valid(prey) and not prey.dead:
							prey.damage(def.damage, me))
		S.TO_CARCASS:
			if not _valid(target_node) or target_node.get("god_carcass") == true:
				_after_hunt()
			elif _move_to(target_node.global_position, target_node.radius + 0.6, delta, target_node):
				state = S.PICKUP
				work_timer = 0.0
		S.PICKUP:
			work_timer += delta
			if work_timer >= 1.6:
				if _valid(target_node):
					target_node.queue_free()
				on_kill(40)
				world.float_text(global_position + Vector3.UP * 3.0, "Beute: 40 Nahrung", Game.RES_COLORS["nahrung"])
		S.FARM:
			# Feldarbeit an einer Stelle: 20 s arbeiten, dann Ernte
			working = true
			_face(target_pos, delta)
			work_timer += delta
			if work_timer >= WORK_TIME:
				work_timer = 0.0
				Game.add_res("nahrung", 10)
				world.float_text(global_position + Vector3.UP * 3.0, "+10 Nahrung", Game.RES_COLORS["nahrung"])
		S.ATTACK:
			if not _valid(target_node) or target_node.dead:
				_after_hunt()
			else:
				var d := _flat_dist(target_node.global_position)
				if d > target_node.radius + 1.8:
					state = S.TO_ATTACK
				else:
					working = true
					_face(target_node.global_position, delta)
					work_timer += delta
					if work_timer >= 1.1:
						work_timer = 0.0
						target_node.damage(def.damage, self)
	_animate(delta)
	if selected:
		_align_ring()
		_status_t -= delta
		if _status_t <= 0.0:
			_status_t = 0.25
			status_label.text = short_status()


## Beute erlegt: Fleisch tragen und zum Rathaus bringen.
func on_kill(amount: int) -> void:
	carry = amount
	carry_type = "nahrung"
	_update_carry()
	state = S.TO_DEPOSIT


func _after_hunt() -> void:
	if carry > 0:
		state = S.TO_DEPOSIT
	elif hunting and _find_new_prey():
		pass
	else:
		state = S.IDLE


func _find_new_prey() -> bool:
	var prey: Node3D = world.nearest_prey(global_position, 160.0)
	if prey == null:
		Game.notify("Keine Rehe mehr in der Nähe.")
		hunting = false
		return false
	target_node = prey
	state = S.TO_ATTACK
	return true


func _valid(n) -> bool:
	return n != null and is_instance_valid(n) and n.is_inside_tree()


func _find_new_resource() -> bool:
	var near: Node3D = world.nearest_resource(last_resource_pos if last_resource_pos != Vector3.ZERO else global_position, def.gathers, 45.0)
	if near == null:
		target_node = null
		return false
	target_node = near
	last_resource = near
	last_resource_pos = near.global_position
	state = S.TO_RESOURCE
	return true


func _update_carry() -> void:
	carry_wood.visible = carry > 0 and carry_type == "holz"
	carry_gold.visible = carry > 0 and carry_type == "gold"
	carry_meat.visible = carry > 0 and carry_type == "nahrung"


func _flat_dist(p: Vector3) -> float:
	return Vector2(p.x - global_position.x, p.z - global_position.z).length()


## Bewegt die Figur Richtung Ziel mit einfacher Hindernis-Umgehung.
## Gibt true zurück, wenn das Ziel erreicht ist.
func _move_to(dest: Vector3, stop_dist: float, delta: float, ignore: Node3D, speed_mul := 1.0) -> bool:
	var to := dest - global_position
	to.y = 0.0
	var dist := to.length()
	if dist <= stop_dist:
		return true
	var dir := to / dist
	var steer := dir
	# Gebäude und große Objekte umgehen
	for b in world.obstacles():
		if b == ignore or not is_instance_valid(b):
			continue
		var off: Vector3 = global_position - b.global_position
		off.y = 0.0
		var d := off.length()
		var r: float = b.radius + radius + 0.4
		if d < 0.001:
			continue
		if d < r:
			steer += off / d * 2.5
		elif d < r + 3.0:
			var to_b := -off / d
			if dir.dot(to_b) > 0.2:
				var tang := Vector3(-to_b.z, 0.0, to_b.x)
				if tang.dot(dir) < 0.0:
					tang = -tang
				steer += tang * (1.0 - (d - r) / 3.0) * 1.6
	# Abstand zu anderen Figuren
	for u in world.units:
		if u == self or not u.visible:
			continue
		var off2: Vector3 = global_position - u.global_position
		off2.y = 0.0
		var d2 := off2.length()
		if d2 < 1.5 and d2 > 0.001:
			steer += off2 / d2 * (1.5 - d2) * 1.4
	steer.y = 0.0
	if steer.length() < 0.01:
		steer = dir
	steer = steer.normalized()
	var step := steer * speed * speed_mul * delta
	var np := global_position + step
	var h: float = world.terrain.height_at(np.x, np.z)
	swimming = false
	if h < Game.SEA_LEVEL + 0.25:
		if can_swim:
			# schwimmen: langsamer, Kopf über Wasser
			swimming = true
			np = global_position + steer * speed * 0.45 * delta
			h = maxf(world.terrain.height_at(np.x, np.z), Game.SEA_LEVEL - 1.5)
		else:
			# Nicht ins Wasser laufen
			stuck_t += delta
			if stuck_t > 0.6:
				return true
			return false
	stuck_t = maxf(stuck_t - delta, 0.0)
	global_position = Vector3(np.x, h, np.z)
	# Festhängen erkennen: kaum Fortschritt -> seitlich ausweichen
	_progress_t += delta
	if _progress_t > 1.2:
		if global_position.distance_to(_progress_pos) < speed * 0.25:
			var side := Vector3(-dir.z, 0.0, dir.x) * (1.0 if randf() < 0.5 else -1.0)
			var jp := global_position + side * 1.5
			if world.terrain.height_at(jp.x, jp.z) > Game.SEA_LEVEL + 0.3:
				global_position = Vector3(jp.x, world.terrain.height_at(jp.x, jp.z), jp.z)
		_progress_pos = global_position
		_progress_t = 0.0
	_face_dir = steer
	rotation.y = lerp_angle(rotation.y, atan2(steer.x, steer.z), clampf(10.0 * delta, 0.0, 1.0))
	moving = true
	return false


func _face(p: Vector3, delta: float) -> void:
	var d := p - global_position
	if Vector2(d.x, d.z).length() > 0.1:
		rotation.y = lerp_angle(rotation.y, atan2(d.x, d.z), clampf(8.0 * delta, 0.0, 1.0))


func _align_ring() -> void:
	ring.global_position = global_position + Vector3.UP * 0.12


# ------------------------------------------------------------------ Animation
func _animate(delta: float) -> void:
	if skel:
		_animate_skeleton(delta)
		return
	if anim_player:
		var want := "idle"
		if moving:
			want = "walk"
		elif working:
			want = "attack" if state == S.ATTACK else "work"
		for a in anim_player.get_animation_list():
			if a.to_lower().contains(want):
				if anim_player.current_animation != a:
					anim_player.play(a, 0.2)
				break
		return

	var k := clampf(12.0 * delta, 0.0, 1.0)
	walk_amt = lerpf(walk_amt, 1.0 if moving else 0.0, clampf(8.0 * delta, 0.0, 1.0))
	work_amt = lerpf(work_amt, 1.0 if working else 0.0, clampf(8.0 * delta, 0.0, 1.0))
	var swing_v := 0.0
	if working:
		# schnell zuschlagen, langsam ausholen
		var t := fposmod(phase, TAU) / TAU
		swing_v = smoothstep(0.55, 0.75, t) * (1.0 - smoothstep(0.85, 1.0, t))
	for m in anim_mats:
		m.set_shader_parameter("walk_phase", phase)
		m.set_shader_parameter("walk_amount", walk_amt)
		m.set_shader_parameter("work_amount", work_amt)
		m.set_shader_parameter("work_swing", swing_v)
	if moving:
		phase += delta * speed * 1.9
		var bob := absf(sin(phase))
		pivot.position.y = absf(cos(phase)) * 0.06
		pivot.rotation.z = sin(phase) * 0.03
		pivot.rotation.x = lerpf(pivot.rotation.x, 0.05, k)
		pivot.scale = pivot.scale.lerp(Vector3(1.0, 0.97 + bob * 0.04, 1.0), k)
	elif working:
		var rate := TAU * 0.95 if type == "holzfaeller" else (4.2 if state != S.ATTACK else 6.0)
		phase += delta * rate
		var s := sin(phase)
		var swing := maxf(0.0, s)
		var lean := 0.0 if type == "holzfaeller" else 0.03 + pow(swing, 2.0) * 0.12
		pivot.rotation.x = lean
		pivot.rotation.z = lerpf(pivot.rotation.z, 0.0, k)
		pivot.position.y = 0.0
		pivot.position.z = (swing * 0.18) if state == S.ATTACK else 0.0
		pivot.scale = Vector3(1.0 + swing * 0.03, 1.0 - swing * 0.04, 1.0)
		# Treffer im Moment des Zuschlagens
		var tt := fposmod(phase, TAU) / TAU
		if _last_t < 0.72 and tt >= 0.72 and state in [S.GATHER, S.BUILD]:
			chips.restart()
			if chop_sound and state == S.GATHER:
				chop_sound.pitch_scale = randf_range(0.9, 1.1)
				chop_sound.play()
			if state == S.GATHER and _valid(target_node) and target_node.has_method("shake"):
				target_node.shake()
		_last_t = tt
	else:
		idle_t += delta
		pivot.rotation.x = lerpf(pivot.rotation.x, 0.0, k)
		pivot.rotation.z = lerpf(pivot.rotation.z, sin(idle_t * 0.7) * 0.015, k)
		pivot.position = pivot.position.lerp(Vector3.ZERO, k)
		pivot.scale = Vector3(1.0, 1.0 + sin(idle_t * 2.1) * 0.012, 1.0)


# ------------------------------------------------------------------ Skelett-Animation (Jäger)
func _rot(bone: String, q: Quaternion) -> void:
	if bones.has(bone):
		skel.set_bone_pose_rotation(bones[bone], q)


func _animate_skeleton(delta: float) -> void:
	var f := clampf(8.0 * delta, 0.0, 1.0)
	walk_amt = lerpf(walk_amt, 1.0 if moving else 0.0, f)
	aim_amt = lerpf(aim_amt, 1.0 if state == S.SHOOT else 0.0, clampf(5.0 * delta, 0.0, 1.0))
	bend_amt = lerpf(bend_amt, 1.0 if state == S.PICKUP else 0.0, clampf(5.0 * delta, 0.0, 1.0))
	recoil = maxf(recoil - delta * 3.0, 0.0)
	if moving:
		phase += delta * speed * 1.7
	idle_t += delta
	var p := phase
	var w := walk_amt
	# Beine
	var swing := sin(p) * 0.55 * w
	_rot("LeftUpLeg", Quaternion(Vector3.RIGHT, -swing - bend_amt * 0.6))
	_rot("RightUpLeg", Quaternion(Vector3.RIGHT, swing - bend_amt * 0.6))
	_rot("LeftLeg", Quaternion(Vector3.RIGHT, (0.1 + 0.6 * maxf(0.0, sin(p + 1.3))) * w + bend_amt * 1.0))
	_rot("RightLeg", Quaternion(Vector3.RIGHT, (0.1 + 0.6 * maxf(0.0, sin(p + 1.3 + PI))) * w + bend_amt * 1.0))
	_rot("LeftFoot", Quaternion(Vector3.RIGHT, -bend_amt * 0.4))
	_rot("RightFoot", Quaternion(Vector3.RIGHT, -bend_amt * 0.4))
	# Oberkörper: atmen, beim Aufheben bücken
	var breath := sin(idle_t * 2.0) * 0.02
	_rot("Spine", Quaternion(Vector3.RIGHT, breath + bend_amt * 0.55 + 0.04 * w))
	_rot("Spine1", Quaternion(Vector3.RIGHT, bend_amt * 0.35))
	_rot("Head", Quaternion(Vector3.RIGHT, bend_amt * 0.3))
	# Arme: Ruhepose des Modells = Bogen gespannt. Entspannt: Bogenarm bleibt (Bogen
	# hängt senkrecht neben dem Körper), die Pfeilhand wird gesenkt.
	if rig_style == "haengend":
		# Arme hängen schon: nur gegengleich zu den Beinen pendeln
		var hs := sin(p) * 0.3 * w
		_rot("LeftArm", Quaternion(Vector3.RIGHT, hs - bend_amt * 0.5))
		_rot("RightArm", Quaternion(Vector3.RIGHT, -hs - bend_amt * 0.5))
		_rot("LeftForeArm", Quaternion(Vector3.RIGHT, (0.12 + maxf(0.0, -sin(p)) * 0.25) * w))
		_rot("RightForeArm", Quaternion(Vector3.RIGHT, (0.12 + maxf(0.0, sin(p)) * 0.25) * w))
		_rot("Spine", Quaternion(Vector3.UP, sin(p) * 0.06 * w))
		pivot.position.y = absf(cos(p)) * 0.05 * w - bend_amt * 0.25
		return
	if rig_style != "jaeger":
		# Standard-Ruhepose: Arme seitlich/vorn -> entspannt senken, beim Gehen pendeln
		# Unterarme zeigen in der Ruhepose nach vorn -> nach unten hängen lassen,
		# Oberarme an den Körper und gegengleich zu den Beinen pendeln
		var sw := sin(p) * 0.4 * w
		_rot("LeftArm", Quaternion(Vector3.RIGHT, sw - bend_amt * 0.5) * Quaternion(Vector3.BACK, -arm_lower))
		_rot("RightArm", Quaternion(Vector3.RIGHT, -sw - bend_amt * 0.5) * Quaternion(Vector3.BACK, arm_lower))
		_rot("LeftForeArm", Quaternion(Vector3.RIGHT, fore_bend + maxf(0.0, -sin(p)) * 0.3 * w))
		_rot("RightForeArm", Quaternion(Vector3.RIGHT, fore_bend + maxf(0.0, sin(p)) * 0.3 * w))
		pivot.position.y = absf(cos(p)) * 0.05 * w - bend_amt * 0.25
		return
	var relax := 1.0 - aim_amt
	var arm_swing := sin(p) * 0.18 * w * relax
	_rot("RightArm", Quaternion(Vector3.RIGHT, arm_swing - bend_amt * 0.5))
	_rot("LeftArm", Quaternion(Vector3.RIGHT, 1.25 * relax - arm_swing + nock * 0.35 * aim_amt - bend_amt * 0.3) * Quaternion(Vector3.UP, recoil * 0.35))
	# Hüfte federt beim Gehen
	pivot.position.y = absf(cos(p)) * 0.05 * w - bend_amt * 0.25

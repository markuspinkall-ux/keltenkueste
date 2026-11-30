class_name Villager
extends Unit
## Dorfbewohner mit eigenem Tagesablauf:
##   06–12 Uhr Arbeit · 12–13 Mittag am Lagerfeuer · 13–18 Arbeit
##   18–21:30 Abend am Lagerfeuer · danach Schlaf im eigenen Haus.
## Die Gotteshand kann sie hochheben, absetzen und werfen.

enum V { NORMAL, HELD, FLYING, STUNNED, SLEEPING, DEAD, DROWNING }

const ROLE_NAMES_F := {
	"holzfaeller": "Holzfällerin", "goldgraeber": "Goldgräberin", "jaeger": "Jägerin",
	"krieger": "Wächterin", "bauer": "Bäuerin",
}
const ROLE_NAMES := {
	"holzfaeller": "Holzfäller", "goldgraeber": "Goldgräber", "jaeger": "Jäger",
	"krieger": "Wächter", "bauer": "Bauer", "kind": "Kind",
}
const GRAVITY := 22.0

var vmode := V.NORMAL
var role := "holzfaeller"
var villager_name := ""
var home: Node3D
var day_phase := ""
var personal_offset := 0.0
var vel := Vector3.ZERO
var stun_t := 0.0
var think_t := 0.0
var idle_t2 := 0.0
var _tumble := Vector3.ZERO
var farm_spot = null
var mood_t := 0.0          # Flucht / Winken vor der Gotteshand
var mood := ""
var base_speed := 4.5
var cant_swim := false        # Nichtschwimmer: geht im Wasser unter statt zu schwimmen
var quest_role := ""          # z. B. "bruder" – Auftragsfigur
var corpse_carryable := false # Leichnam darf von der Hand getragen werden
var _cry_t := 0.0
var was_dead := false
var limp := false
var female := false
var in_boat: Node3D = null      # sitzt im Fischerboot (folgt dem Boot)             # verstauchtes Bein: humpelt langsam


func setup_villager(w: Node, r: String, pos: Vector3, home_building: Node3D, nm: String) -> void:
	setup(w, r, pos)
	role = r
	villager_name = nm
	home = home_building
	var rn: String = ROLE_NAMES.get(r, r)
	if female:
		rn = ROLE_NAMES_F.get(r, rn)
	display_name = "%s (%s)" % [nm, rn]
	can_swim = true
	personal_offset = randf_range(-0.4, 0.4)
	base_speed = speed
	think_t = randf() * 1.0


func short_status() -> String:
	if mood_t > 0.0 and vmode == V.NORMAL:
		return mood
	match vmode:
		V.HELD: return "Zappelt in deiner Hand!"
		V.FLYING: return "Fliegt!"
		V.STUNNED: return "Benommen"
		V.SLEEPING: return "Schläft"
		V.DEAD: return "Tot"
		V.DROWNING: return "Ertrinkt! Kann nicht schwimmen!"
	if in_boat:
		return "Fischt draußen auf dem Meer"
	if swimming:
		return "Schwimmt"
	if state == S.IDLE or state == S.MOVE:
		if quest_role == "auftraggeber" and world.quest and world.quest.holds_giver():
			return world.quest.giver_status()
		match day_phase:
			"mittag": return "Mittagspause"
			"abend": return "Am Lagerfeuer"
			"schlaf": return "Geht schlafen"
	return super.short_status()


func activity_text() -> String:
	return short_status()


# ------------------------------------------------------------------ Hand
func can_be_grabbed() -> bool:
	if in_boat:
		return false
	if vmode == V.DEAD:
		return corpse_carryable
	if vmode == V.DROWNING:
		return true
	return vmode in [V.NORMAL, V.STUNNED] and visible


func pick_up() -> void:
	was_dead = vmode == V.DEAD
	vmode = V.HELD
	state = S.IDLE
	hunting = false
	target_node = null
	visible = true
	pivot.rotation = Vector3.ZERO
	day_phase = ""


func release(v: Vector3) -> void:
	vmode = V.FLYING
	vel = v
	_tumble = Vector3(randf_range(-6, 6), randf_range(-3, 3), randf_range(-6, 6)) * clampf(v.length() / 20.0, 0.1, 1.0)


# ------------------------------------------------------------------ Ablauf
func _process(delta: float) -> void:
	if in_boat and is_instance_valid(in_boat) and vmode == V.NORMAL:
		var st: Transform3D = in_boat.seat_transform()
		global_position = st.origin
		rotation.y = st.basis.get_euler().y
		moving = false
		working = false
		_animate(delta)
		_update_status_label(delta)
		return
	match vmode:
		V.HELD:
			if was_dead:
				pivot.rotation = Vector3(0, 0, PI * 0.5)
			else:
				_dangle(delta)
			return
		V.DROWNING:
			_drown_anim(delta)
			return
		V.FLYING:
			_fly(delta)
			return
		V.STUNNED:
			stun_t -= delta
			if stun_t <= 0.0:
				vmode = V.NORMAL
				var tw := create_tween()
				tw.tween_property(pivot, "rotation", Vector3.ZERO, 0.5)
				day_phase = ""
			_update_status_label(delta)
			return
		V.SLEEPING:
			if world.schedule_phase(personal_offset) != "schlaf":
				wake_up()
			return
		V.DEAD:
			return
	# Auftraggeber steht während Filmszenen still und schaut zur Kamera
	if quest_role != "" and world.cutscene:
		moving = false
		working = false
		state = S.IDLE
		_animate(delta)
		return
	# langsam heilen
	hp = mini(max_hp, hp + (1 if randf() < delta * 0.5 else 0))
	# Furcht treibt zur Arbeit an
	speed = base_speed * (1.0 + Game.fear() * 0.25)
	if limp:
		speed = base_speed * 0.32
	_react_to_hand(delta)
	if mood_t > 0.0:
		mood_t -= delta
		if mood == "Winkt dir zu":
			moving = false
			_face(world.hand.global_position, delta)
			pivot.position.y = absf(sin(Time.get_ticks_msec() * 0.012)) * 0.25
			_update_status_label(delta)
			return
	think_t -= delta
	if think_t <= 0.0:
		think_t = 1.0
		_think()
	super._process(delta)
	if limp:
		# Humpeln: bei jedem zweiten Schritt zur Seite kippen und einknicken
		if moving:
			pivot.rotation.z = maxf(sin(phase * 0.5), 0.0) * 0.16
			pivot.position.y -= maxf(sin(phase * 0.5), 0.0) * 0.12
		else:
			pivot.rotation.z = lerpf(pivot.rotation.z, 0.07, 0.1)


## Reaktion auf die Gotteshand: Bei Furcht fliehen, bei Liebe winken.
func _react_to_hand(_delta: float) -> void:
	if mood_t > 0.0 or not visible or swimming:
		return
	var h: Node3D = world.hand
	if h == null or not h.visible or h.held == self:
		return
	var g: Vector3 = h.ground
	var d := Vector2(g.x - global_position.x, g.z - global_position.z).length()
	if d > 7.0 + h.scale_f * 2.0:
		return
	if Game.fear() > 0.3 and randf() < 0.6:
		var away := global_position - g
		away.y = 0.0
		away = away.normalized() if away.length() > 0.1 else Vector3(1, 0, 0)
		cmd_move(global_position + away * 12.0)
		mood = "Flieht vor dir!"
		mood_t = 3.0
		day_phase = ""
	elif Game.love() > 0.3 and state in [S.IDLE, S.MOVE] and randf() < 0.5:
		mood = "Winkt dir zu"
		mood_t = 2.5
		state = S.IDLE


func _update_status_label(delta: float) -> void:
	if selected:
		_status_t -= delta
		if _status_t <= 0.0:
			_status_t = 0.25
			status_label.text = short_status()


func _dangle(delta: float) -> void:
	# Beine strampeln, Körper pendelt
	moving = true
	working = false
	var old := speed
	speed = 9.0
	_animate(delta)
	speed = old
	pivot.rotation.z = sin(Time.get_ticks_msec() * 0.006) * 0.25
	pivot.rotation.x = sin(Time.get_ticks_msec() * 0.004) * 0.15
	_update_status_label(delta)


func _fly(delta: float) -> void:
	vel.y -= GRAVITY * delta
	global_position += vel * delta
	pivot.rotation += _tumble * delta
	# Gebäude im Flug getroffen
	for b in world.buildings:
		var off: Vector3 = global_position - b.global_position
		var fd := Vector2(off.x, off.z).length()
		if fd < b.radius + 0.5 and global_position.y < b.global_position.y + b.model_h * 0.85 and b.complete:
			var n := Vector3(off.x, 0, off.z).normalized()
			vel = n * vel.length() * 0.25 + Vector3.UP * 2.0
			global_position += n * 0.6
			break
	var h: float = world.terrain.height_at(global_position.x, global_position.z)
	if h < Game.SEA_LEVEL - 0.3 and global_position.y <= Game.SEA_LEVEL:
		world.splash(Vector3(global_position.x, Game.SEA_LEVEL, global_position.z))
		if was_dead:
			global_position.y = Game.SEA_LEVEL - 0.3
			vmode = V.DEAD
			pivot.rotation = Vector3(0, 0, PI * 0.5)
			return
		if cant_swim:
			start_drowning()
			return
		# ins Meer geplatscht -> schwimmt zurück
		global_position.y = maxf(h, Game.SEA_LEVEL - 1.5)
		pivot.rotation = Vector3.ZERO
		vmode = V.NORMAL
		day_phase = ""
		return
	if global_position.y <= h:
		var impact := vel.length()
		global_position.y = h
		if was_dead:
			vmode = V.DEAD
			pivot.rotation = Vector3(0, 0, PI * 0.5)
			return
		if impact > 18.0:
			var dmg := int((impact - 18.0) * 4.0)
			hp -= dmg
			if hp <= 0:
				_die()
				return
			world.float_text(global_position + Vector3.UP * 3.0, "-%d Leben" % dmg, Color(1, 0.4, 0.35))
		if impact > 9.0:
			vmode = V.STUNNED
			stun_t = clampf(impact * 0.12, 1.5, 5.0)
			pivot.rotation = Vector3(0, 0, PI * 0.5)
			world.float_text(global_position + Vector3.UP * 2.2, "Autsch!", Color(1, 0.8, 0.5))
			world.dust(global_position)
		else:
			pivot.rotation = Vector3.ZERO
			vmode = V.NORMAL
			day_phase = ""


func start_drowning() -> void:
	vmode = V.DROWNING
	visible = true
	state = S.IDLE
	global_position.y = Game.SEA_LEVEL - 1.4


func _drown_anim(delta: float) -> void:
	# Arme rudern, Kopf geht unter und taucht wieder auf
	var t := Time.get_ticks_msec() / 1000.0
	global_position.y = Game.SEA_LEVEL - 1.5 + sin(t * 3.1) * 0.45
	moving = true
	working = true
	var old := speed
	speed = 14.0
	_animate(delta)
	speed = old
	if skel and rig_style != "jaeger":
		# Arme über dem Kopf, verzweifelt rudern und winken
		var base := 2.2 if rig_style == "haengend" else 0.95
		var wl := sin(t * 6.3) * 0.45
		var wr := sin(t * 5.1 + 1.7) * 0.45
		_rot("LeftArm", Quaternion(Vector3.RIGHT, sin(t * 7.0) * 0.45) * Quaternion(Vector3.BACK, base + wl))
		_rot("RightArm", Quaternion(Vector3.RIGHT, -sin(t * 6.1) * 0.45) * Quaternion(Vector3.BACK, -base - wr))
		_rot("LeftForeArm", Quaternion(Vector3.BACK, 0.4 + wl * 0.8))
		_rot("RightForeArm", Quaternion(Vector3.BACK, -0.4 - wr * 0.8))
	pivot.rotation.z = sin(t * 5.0) * 0.35
	pivot.rotation.x = sin(t * 3.7) * 0.25
	_cry_t -= delta
	if _cry_t <= 0.0:
		_cry_t = randf_range(1.6, 2.6)
		world.splash(Vector3(global_position.x, Game.SEA_LEVEL, global_position.z))
		world.float_text(global_position + Vector3.UP * 3.2, ["Hilfe!", "Ich kann nicht schwimmen!", "Hilfe! Bitte!"][randi() % 3], Color(0.7, 0.9, 1.0))
	_update_status_label(delta)


## Ertrunken: treibt leblos an der Oberfläche, kann aber noch getragen werden.
func drown_die() -> void:
	vmode = V.DEAD
	hp = 0
	corpse_carryable = true
	global_position.y = Game.SEA_LEVEL - 0.3
	pivot.rotation = Vector3(0, 0, PI * 0.5)
	pivot.position.y = 0.0


func _die() -> void:
	vmode = V.DEAD
	hp = 0
	set_selected(false)
	pivot.rotation = Vector3(0, 0, PI * 0.5)
	world.on_villager_died(self)


func go_to_sleep() -> void:
	vmode = V.SLEEPING
	visible = false
	state = S.IDLE
	set_selected(false)


func wake_up(stunned := false) -> void:
	visible = true
	var door := global_position
	if is_instance_valid(home):
		var dir := Vector3(sin(home.rotation.y), 0, cos(home.rotation.y))
		door = home.global_position + dir * (home.radius + 1.5) + Vector3(randf_range(-1.5, 1.5), 0, randf_range(-1.5, 1.5))
	door.y = world.terrain.height_at(door.x, door.z)
	global_position = door
	day_phase = ""
	if stunned:
		vmode = V.STUNNED
		stun_t = 3.0
		pivot.rotation = Vector3(0, 0, PI * 0.5)
	else:
		vmode = V.NORMAL


# ------------------------------------------------------------------ Tagesablauf
func _think() -> void:
	# Auftraggeber wartet während des Auftrags an seinem Platz (Lagerfeuer, Haustür …)
	if quest_role == "auftraggeber" and world.quest and world.quest.holds_giver():
		var spot: Vector3 = world.quest.wait_spot()
		if _flat_dist(spot) > 1.5:
			if state != S.MOVE:
				cmd_move(spot)
		else:
			if state != S.IDLE:
				cmd_stop()
			var lp: Vector3 = world.quest.look_pos()
			rotation.y = lerp_angle(rotation.y, atan2(lp.x - global_position.x, lp.z - global_position.z), 0.5)
		return
	var ph: String = world.schedule_phase(personal_offset)
	if ph != day_phase:
		day_phase = ph
		_start_phase()
		return
	match ph:
		"arbeit":
			if state == S.IDLE:
				_start_job()
		"mittag", "abend":
			if state == S.IDLE:
				idle_t2 -= 1.0
				if idle_t2 <= 0.0:
					idle_t2 = randf_range(6.0, 14.0)
					cmd_move(world.gathering_spot())
				else:
					var f: Vector3 = world.campfire_pos
					rotation.y = lerp_angle(rotation.y, atan2(f.x - global_position.x, f.z - global_position.z), 0.5)
		"schlaf":
			if state == S.IDLE:
				if is_instance_valid(home) and _flat_dist(home.global_position) < home.radius + 3.5:
					go_to_sleep()
				else:
					_go_home()


func _start_phase() -> void:
	hunting = false
	match day_phase:
		"arbeit":
			_start_job()
		"mittag", "abend":
			idle_t2 = randf_range(5.0, 12.0)
			cmd_move(world.gathering_spot())
		"schlaf":
			_go_home()


func _go_home() -> void:
	if is_instance_valid(home):
		var dir := Vector3(sin(home.rotation.y), 0, cos(home.rotation.y))
		cmd_move(home.global_position + dir * (home.radius + 1.0))
	else:
		cmd_move(world.gathering_spot())


func _start_job() -> void:
	# Zerstörte Gebäude haben Vorrang: Handwerker bauen sie wieder auf
	if def.can_build and role in ["holzfaeller", "bauer"]:
		var site: Node3D = world.repair_site_for(self)
		if site:
			cmd_build(site)
			return
	match role:
		"holzfaeller":
			var t: Node3D = world.nearest_resource(world.village_center(), "holz", 120.0)
			if t:
				cmd_gather(t)
				return
		"goldgraeber":
			var m: Node3D = world.nearest_resource(world.village_center(), "gold", 160.0)
			if m:
				cmd_gather(m)
				return
		"jaeger":
			var prey: Node3D = world.nearest_prey(world.village_center(), 160.0)
			if prey:
				cmd_attack(prey)
				return
		"bauer":
			var farm: Node3D = world.nearest_building(global_position, "bauernhof")
			if farm:
				if farm_spot == null or (farm_spot as Vector3).distance_to(farm.global_position) > farm.radius + 6.0:
					var a := randf() * TAU
					farm_spot = farm.global_position + Vector3(cos(a), 0, sin(a)) * (farm.radius + 2.5)
				var spot: Vector3 = farm_spot
				spot.y = world.terrain.height_at(spot.x, spot.z)
				if _flat_dist(spot) < 4.0:
					target_pos = farm.global_position
					state = S.FARM
					work_timer = 0.0
				else:
					cmd_move(spot)
				return
		"krieger":
			cmd_move(world.patrol_point())
			return
		"kind":
			# Kinder toben zwischen Lagerfeuer, Brunnen und Statue herum
			var c: Vector3 = world.village_center()
			var a := randf() * TAU
			var p := c + Vector3(cos(a), 0, sin(a)) * randf_range(4.0, 14.0)
			p.y = world.terrain.height_at(p.x, p.z)
			cmd_move(p)
			return
	cmd_move(world.gathering_spot())

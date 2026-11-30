class_name Animal
extends Node3D
## Wildtiere: Rehe ziehen frei umher, grasen und flüchten vor Menschen.
## Frösche hüpfen an den Bachläufen.

enum S { IDLE, WANDER, GRAZE, FLEE, HOP, DEAD }

var kind := "animal"
var type := "reh"
var display_name := "Reh"
var world: Node
var home := Vector3.ZERO
var roam := 35.0
var state := S.IDLE
var target := Vector3.ZERO
var timer := 0.0
var speed := 1.8
var hp := 60
var dead := false
var radius := 0.8
var pick_height := 1.6
var selected := false
var pivot: Node3D
var model: Node3D
var ring: MeshInstance3D
var phase := 0.0
var hop_from := Vector3.ZERO
var hop_to := Vector3.ZERO
var hop_t := 0.0
var flee_cooldown := 0.0
var flee_speed := 7.5
var anim_mats: Array = []
var _killer: Node3D = null
var walk_amt := 0.0
var graze_amt := 0.0
# Gotteshand: Rehe sterben beim Zugriff sofort und bleiben als Beute greifbar
var god_carcass := false
var held := false
var flying := false
var vel := Vector3.ZERO
var rot_t := 0.0            # Kadaver verrottet nach einiger Zeit
const GRAVITY := 22.0
const ROT_TIME := 300.0


func setup(w: Node, t: String, pos: Vector3) -> void:
	world = w
	type = t
	home = pos
	position = pos
	rotation.y = randf() * TAU
	pivot = Node3D.new()
	add_child(pivot)
	if t == "reh":
		display_name = "Reh"
		model = Game.make_model("res://assets/models/animals/reh.glb", "y", 2.1, 0.0, 160.0)
		radius = 0.8
		pick_height = 1.6
		hp = 60
		roam = 40.0
		anim_mats = Game.apply_anim_shader(model, 1, {"hip": 0.42})
	else:
		display_name = "Frosch"
		model = Game.make_model("res://assets/models/animals/frosch.glb", "xz", 0.4, 0.0, 60.0)
		radius = 0.3
		pick_height = 0.4
		hp = 5
		roam = 5.0
		Game.set_shadow(model, false)
	pivot.add_child(model)
	ring = world.make_ring(radius + 0.5, Color(1.0, 0.4, 0.3, 0.9))
	ring.visible = false
	add_child(ring)
	timer = randf_range(0.5, 4.0)
	phase = randf() * 10.0


func set_selected(v: bool) -> void:
	selected = v
	ring.visible = v


func status_text() -> String:
	if god_carcass:
		return "Erlegtes Reh. Bring es den Dorfbewohnern als Nahrung."
	if type == "reh":
		return "Wildtier. Krieger können es jagen (bringt Nahrung)."
	return "Ein Frosch am Bach. Quak."


func damage(n: int, attacker: Node3D) -> void:
	if dead:
		return
	hp -= n
	_killer = attacker
	if type == "reh":
		world.float_text(global_position + Vector3.UP * 2.2, "Treffer!", Color(1, 0.85, 0.6))
	if hp <= 0:
		_die()
	elif type == "reh":
		_start_flee(attacker.global_position)


func _die() -> void:
	dead = true
	state = S.DEAD
	set_selected(false)
	world.on_animal_died(self)
	var by_hunter: bool = type == "reh" and _killer != null and is_instance_valid(_killer) and _killer.get("hunting") == true
	if type == "reh":
		world.float_text(global_position + Vector3.UP * 2.5, "Erlegt!", Game.RES_COLORS["nahrung"])
		if not by_hunter:
			Game.add_res("nahrung", 40)
	for m in anim_mats:
		m.set_shader_parameter("walk_amount", 0.0)
	var tw := create_tween()
	tw.tween_property(pivot, "rotation:z", PI * 0.5, 0.6).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	pivot.position.y = 0.0
	if by_hunter:
		# Kadaver bleibt liegen, bis der Jäger ihn holt (spätestens nach 90 s weg)
		tw.tween_interval(90.0)
	else:
		tw.tween_interval(4.0)
	tw.tween_property(pivot, "position:y", -2.0, 3.0)
	tw.tween_callback(queue_free)


func _start_flee(from: Vector3) -> void:
	var away := global_position - from
	away.y = 0.0
	if away.length() < 0.1:
		away = Vector3(randf() - 0.5, 0, randf() - 0.5)
	away = away.normalized().rotated(Vector3.UP, randf_range(-0.5, 0.5))
	target = global_position + away * randf_range(22.0, 32.0)
	state = S.FLEE
	timer = 4.0
	flee_cooldown = 15.0
	# verletzte Tiere werden müde und langsamer
	if hp < 60:
		flee_speed = maxf(flee_speed - 1.4, 3.6)
		timer = 2.0


# ------------------------------------------------------------------ Gotteshand
func can_be_grabbed() -> bool:
	if type != "reh" or held or flying:
		return false
	if dead:
		return god_carcass
	return true


func pick_up() -> void:
	held = true
	flying = false
	set_selected(false)
	if not dead:
		# Ein Griff der göttlichen Hand – das Reh stirbt sofort
		dead = true
		god_carcass = true
		state = S.DEAD
		world.on_animal_died(self)
		world.carcasses.append(self)
		world.float_text(global_position + Vector3.UP * 2.5, "Das Reh ist tot", Color(1.0, 0.85, 0.6))
		for m in anim_mats:
			m.set_shader_parameter("walk_amount", 0.0)
		pivot.position = Vector3.ZERO
		pivot.rotation = Vector3(0, 0, PI * 0.5)
	rot_t = 0.0


func release(v: Vector3) -> void:
	held = false
	flying = true
	vel = v


func _carcass(delta: float) -> void:
	if held:
		return
	if flying:
		vel.y -= GRAVITY * delta
		global_position += vel * delta
		var h: float = world.terrain.height_at(global_position.x, global_position.z)
		if h < Game.SEA_LEVEL - 0.5 and global_position.y < Game.SEA_LEVEL:
			world.splash(Vector3(global_position.x, Game.SEA_LEVEL, global_position.z))
			_remove_carcass(true)
			return
		if global_position.y <= h:
			global_position.y = h
			if vel.length() > 8.0:
				world.dust(global_position)
				vel = Vector3(vel.x * 0.35, absf(vel.y) * 0.25, vel.z * 0.35)
			else:
				flying = false
				vel = Vector3.ZERO
				world.on_carcass_landed(self)
		return
	rot_t += delta
	if rot_t > ROT_TIME:
		_remove_carcass(true)


## Kadaver entfernen (abgegeben oder verrottet / versunken)
func _remove_carcass(sink: bool, delay := 0.0) -> void:
	world.carcasses.erase(self)
	god_carcass = false
	if sink:
		var tw := create_tween()
		if delay > 0.0:
			tw.tween_interval(delay)
		tw.tween_property(pivot, "position:y", -2.0, 2.5)
		tw.tween_callback(queue_free)
	else:
		queue_free()


func _process(delta: float) -> void:
	if god_carcass:
		_carcass(delta)
		return
	if dead:
		return
	if type == "frosch":
		_frog(delta)
		return

	# Gefahr prüfen
	flee_cooldown = maxf(flee_cooldown - delta, 0.0)
	if state != S.FLEE and flee_cooldown <= 0.0:
		for u in world.units:
			if u.visible and u.global_position.distance_squared_to(global_position) < 9.0 * 9.0:
				_start_flee(u.global_position)
				break

	var k := clampf(10.0 * delta, 0.0, 1.0)
	match state:
		S.IDLE:
			timer -= delta
			_relax(k)
			if timer <= 0.0:
				_pick_wander()
		S.WANDER:
			if _walk_to(target, speed, delta):
				state = S.GRAZE if randf() < 0.7 else S.IDLE
				timer = randf_range(3.0, 9.0)
			phase += delta * 4.5
			pivot.position.y = absf(sin(phase)) * 0.03
			pivot.rotation.x = lerpf(pivot.rotation.x, 0.0, k)
		S.GRAZE:
			timer -= delta
			# Kopf senken = nach vorn neigen
			# Grasen: ganzes Tier leicht nach vorn neigen (keine Verformung)
			pivot.rotation.x = lerpf(pivot.rotation.x, 0.07, k * 0.5)
			pivot.position.y = lerpf(pivot.position.y, 0.0, k)
			if timer <= 0.0:
				_pick_wander()
		S.FLEE:
			timer -= delta
			phase += delta * 11.0
			# Galopp: Sprungbogen + Nicken
			pivot.position.y = absf(sin(phase)) * 0.25
			pivot.rotation.x = sin(phase * 2.0) * 0.06
			if _walk_to(target, flee_speed, delta) or timer <= 0.0:
				state = S.IDLE
				timer = randf_range(1.0, 3.0)
				home = global_position.lerp(home, 0.5)
	var kk := clampf(6.0 * delta, 0.0, 1.0)
	var spd_now := 0.0
	if state == S.WANDER:
		spd_now = 1.0
	elif state == S.FLEE:
		spd_now = 1.3
	walk_amt = lerpf(walk_amt, spd_now, kk)
	graze_amt = lerpf(graze_amt, 1.0 if state == S.GRAZE else 0.0, kk * 0.5)
	for m in anim_mats:
		m.set_shader_parameter("walk_phase", phase)
		m.set_shader_parameter("walk_amount", walk_amt)
	if selected:
		ring.global_position = global_position + Vector3.UP * 0.12


func _relax(k: float) -> void:
	pivot.rotation.x = lerpf(pivot.rotation.x, 0.0, k)
	pivot.position.y = lerpf(pivot.position.y, 0.0, k)


func _pick_wander() -> void:
	for _i in 10:
		var p := home + Vector3(randf_range(-roam, roam), 0, randf_range(-roam, roam))
		var h: float = world.terrain.height_at(p.x, p.z)
		if h > 1.8 and world.terrain.slope_at(p.x, p.z) < 0.35 and world.terrain.in_bounds(p.x, p.z, 30.0):
			target = p
			state = S.WANDER
			return
	timer = 2.0
	state = S.IDLE


func _walk_to(p: Vector3, spd: float, delta: float) -> bool:
	var to := p - global_position
	to.y = 0.0
	var d := to.length()
	if d < 0.6:
		return true
	var dir := to / d
	for b in world.obstacles():
		if not is_instance_valid(b):
			continue
		var off: Vector3 = global_position - b.global_position
		off.y = 0.0
		var od := off.length()
		if od > 0.01 and od < b.radius + 2.0:
			dir += off / od * 1.5
	dir.y = 0.0
	dir = dir.normalized()
	var np := global_position + dir * spd * delta
	var h: float = world.terrain.height_at(np.x, np.z)
	if h < 1.2 or not world.terrain.in_bounds(np.x, np.z, 25.0):
		return true
	global_position = Vector3(np.x, h, np.z)
	rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), clampf(6.0 * delta, 0.0, 1.0))
	return false


func _frog(delta: float) -> void:
	if state == S.HOP:
		hop_t += delta / 0.45
		var t := minf(hop_t, 1.0)
		var p := hop_from.lerp(hop_to, t)
		p.y = world.terrain.height_at(p.x, p.z) + sin(t * PI) * 0.45
		global_position = p
		pivot.scale = Vector3(1.0, 1.0 + sin(t * PI) * 0.25, 1.0)
		if t >= 1.0:
			state = S.IDLE
			timer = randf_range(1.5, 5.0)
			pivot.scale = Vector3.ONE
	else:
		timer -= delta
		pivot.scale = Vector3(1.0, 1.0 + sin(Time.get_ticks_msec() * 0.006 + phase) * 0.03, 1.0)
		if timer <= 0.0:
			var a := randf() * TAU
			var dist := randf_range(0.6, 1.6)
			var p := global_position + Vector3(cos(a), 0, sin(a)) * dist
			if p.distance_to(home) > roam:
				p = global_position.lerp(home, 0.5)
			hop_from = global_position
			hop_to = p
			hop_t = 0.0
			rotation.y = atan2(p.x - global_position.x, p.z - global_position.z)
			state = S.HOP

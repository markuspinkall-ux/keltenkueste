class_name CameraRig
extends Node3D
## Kamera: WASD/Pfeiltasten/Bildschirmrand verschieben, Mausrad zoomen,
## Q/E drehen, R/F (Bild auf/ab) kippen, mittlere Maustaste ziehen = frei drehen und kippen.

var cam: Camera3D
var terrain: Terrain
var focus := Vector3.ZERO
var yaw := 0.0
var dist := 42.0
var target_dist := 42.0
var bounds := 160.0
var edge_scroll := true
var _rotating := false
var _mouse_seen := false
var locked := false          # während Filmszenen keine Spielersteuerung
var _lift := 0.0
var pitch_deg := -1.0         # < 0: automatisch nach Zoomstufe; sonst vom Spieler gewählt
var hidden_zones: Array = []  # [Mitte (Vector2), Radius, Höhe]: Kamera bleibt draußen bzw. darüber

const MIN_DIST := 10.0
const MAX_DIST := 240.0
const MIN_PITCH := 6.0
const MAX_PITCH := 89.0


func _ready() -> void:
	cam = Camera3D.new()
	cam.fov = 45.0
	cam.near = 0.3
	cam.far = 1800.0
	add_child(cam)
	cam.current = true


func center_on(p: Vector3) -> void:
	focus = p


func _process(delta: float) -> void:
	var move := Vector2(Input.get_axis("cam_left", "cam_right"), Input.get_axis("cam_up", "cam_down"))
	if locked:
		move = Vector2.ZERO
	if edge_scroll and _mouse_seen and DisplayServer.window_is_focused() and not _rotating:
		var vp := get_viewport()
		var mp := vp.get_mouse_position()
		var vs := vp.get_visible_rect().size
		var m := 6.0
		if mp.x >= 0 and mp.y >= 0 and mp.x <= vs.x and mp.y <= vs.y:
			if mp.x < m: move.x -= 1.0
			elif mp.x > vs.x - m: move.x += 1.0
			if mp.y < m: move.y -= 1.0
			elif mp.y > vs.y - m: move.y += 1.0
	move = move.limit_length(1.0)
	var spd := dist * 1.15
	var forward := -Vector3(sin(yaw), 0.0, cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	focus += (right * move.x - forward * move.y) * spd * delta

	var rot := 0.0 if locked else Input.get_axis("cam_rot_left", "cam_rot_right")
	yaw += rot * 1.6 * delta
	var tilt := 0.0 if locked else Input.get_axis("cam_tilt_down", "cam_tilt_up")
	if tilt != 0.0:
		pitch_deg = clampf(_current_pitch() + tilt * 55.0 * delta, MIN_PITCH, MAX_PITCH)

	focus.x = clampf(focus.x, -bounds, bounds)
	focus.z = clampf(focus.z, -bounds, bounds)
	# Verborgene Gebiete (Bestiarium): Blickpunkt bleibt außerhalb
	for zn in hidden_zones:
		var c2: Vector2 = zn[0]
		var d2 := Vector2(focus.x, focus.z) - c2
		if d2.length() < zn[1]:
			var nd := c2 + d2.normalized() * float(zn[1]) if d2.length() > 0.01 else c2 + Vector2(0, float(zn[1]))
			focus.x = nd.x
			focus.z = nd.y
	if terrain:
		var gh := maxf(terrain.height_at(focus.x, focus.z), 0.0)
		focus.y = lerpf(focus.y, gh, clampf(4.0 * delta, 0.0, 1.0))

	dist = lerpf(dist, target_dist, clampf(8.0 * delta, 0.0, 1.0))
	var pitch := deg_to_rad(_current_pitch())
	var offset := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	var cp := focus + offset
	if terrain:
		cp.y = maxf(cp.y, terrain.height_at(cp.x, cp.z) + 3.0)
		# Sichtlinie freihalten: Hügel zwischen Kamera und Blickpunkt umgehen
		var lift := 0.0
		for k in [0.15, 0.3, 0.45, 0.6, 0.75]:
			var p := cp.lerp(focus, k)
			var need := terrain.height_at(p.x, p.z) + 2.0 - p.y
			if need > 0.0:
				lift = maxf(lift, need / (1.0 - k))
		_lift = lerpf(_lift, lift, clampf(6.0 * delta, 0.0, 1.0))
		cp.y += _lift
	# Über verborgenen Gebieten nie unter die Wolkendecke
	for zn in hidden_zones:
		var c2: Vector2 = zn[0]
		if Vector2(cp.x, cp.z).distance_to(c2) < float(zn[1]) + 10.0:
			cp.y = maxf(cp.y, float(zn[2]) + 8.0)
	cam.global_position = cp
	cam.look_at(focus + Vector3.UP * 1.0, Vector3.UP)


func _current_pitch() -> float:
	if pitch_deg >= 0.0:
		return pitch_deg
	var t := clampf(inverse_lerp(14.0, 120.0, dist), 0.0, 1.0)
	return lerpf(38.0, 62.0, t)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_seen = true


func _unhandled_input(event: InputEvent) -> void:
	if locked:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			target_dist = maxf(target_dist * 0.88, MIN_DIST)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			target_dist = minf(target_dist * 1.12, MAX_DIST)
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_rotating = mb.pressed
	elif event is InputEventMouseMotion and _rotating:
		var rel := (event as InputEventMouseMotion).relative
		yaw -= rel.x * 0.006
		pitch_deg = clampf(_current_pitch() + rel.y * 0.25, MIN_PITCH, MAX_PITCH)
	elif event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).physical_keycode == KEY_HOME:
		pitch_deg = -1.0   # Standardwinkel

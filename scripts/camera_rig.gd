class_name CameraRig
extends Node3D
## RTS-Kamera: WASD/Pfeiltasten/Bildschirmrand verschieben, Mausrad zoomen,
## Q/E oder mittlere Maustaste drehen.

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

const MIN_DIST := 14.0
const MAX_DIST := 120.0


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

	focus.x = clampf(focus.x, -bounds, bounds)
	focus.z = clampf(focus.z, -bounds, bounds)
	if terrain:
		var gh := maxf(terrain.height_at(focus.x, focus.z), 0.0)
		focus.y = lerpf(focus.y, gh, clampf(4.0 * delta, 0.0, 1.0))

	dist = lerpf(dist, target_dist, clampf(8.0 * delta, 0.0, 1.0))
	var t := inverse_lerp(MIN_DIST, MAX_DIST, dist)
	var pitch := deg_to_rad(lerpf(38.0, 62.0, t))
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
	cam.global_position = cp
	cam.look_at(focus + Vector3.UP * 1.0, Vector3.UP)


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
		yaw -= (event as InputEventMouseMotion).relative.x * 0.006

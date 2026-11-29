extends SceneTree
# Posen-Test Jäger: Laufen A, Laufen B, Zielen, Aufheben (gleiche Formeln wie unit.gd)
var frames := 0
var items := []
func _initialize():
	var root := Node3D.new(); get_root().add_child(root)
	var poses := [[PI*0.5, 1.0, 0.0, 0.0], [-PI*0.5, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [0.0, 0.0, 0.0, 1.0]]
	for i in 4:
		var inst: Node3D = load("res://assets/models/units/jaeger.glb").instantiate()
		inst.position = Vector3(i * 0.9 - 1.35, 0, 0)
		inst.rotation.y = deg_to_rad(50)
		root.add_child(inst)
		items.append([_find_skel(inst), poses[i]])
	var cam := Camera3D.new(); cam.fov = 45; cam.transform = Transform3D(Basis(), Vector3(0, 0.15, 3.6)); root.add_child(cam); cam.current = true
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-35, 25, 0); root.add_child(sun)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.4,0.45,0.5); e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.6,0.6,0.6); env.environment = e; root.add_child(env)
func _find_skel(n):
	if n is Skeleton3D: return n
	for c in n.get_children():
		var r = _find_skel(c)
		if r: return r
	return null
func _r(sk: Skeleton3D, b: String, q: Quaternion):
	sk.set_bone_pose_rotation(sk.find_bone("mixamorig_" + b), q)
func _process(_d):
	frames += 1
	for it in items:
		var sk: Skeleton3D = it[0]
		var p: float = it[1][0]; var w: float = it[1][1]; var aim: float = it[1][2]; var bend: float = it[1][3]
		var swing := sin(p) * 0.55 * w
		_r(sk, "LeftUpLeg", Quaternion(Vector3.RIGHT, -swing - bend * 0.6))
		_r(sk, "RightUpLeg", Quaternion(Vector3.RIGHT, swing - bend * 0.6))
		_r(sk, "LeftLeg", Quaternion(Vector3.RIGHT, (0.1 + 0.6 * maxf(0.0, sin(p + 1.3))) * w + bend))
		_r(sk, "RightLeg", Quaternion(Vector3.RIGHT, (0.1 + 0.6 * maxf(0.0, sin(p + 1.3 + PI))) * w + bend))
		_r(sk, "Spine", Quaternion(Vector3.RIGHT, bend * 0.55 + 0.04 * w))
		_r(sk, "Spine1", Quaternion(Vector3.RIGHT, bend * 0.35))
		_r(sk, "Head", Quaternion(Vector3.RIGHT, bend * 0.3))
		var relax := 1.0 - aim
		var arm_swing := sin(p) * 0.35 * w * relax
		_r(sk, "RightArm", Quaternion(Vector3.RIGHT, arm_swing * 0.5 - bend * 0.5))
		_r(sk, "LeftArm", Quaternion(Vector3.RIGHT, 1.25 * relax - arm_swing * 0.5 - bend * 0.3))
	if frames == 6:
		get_root().get_texture().get_image().save_png("/tmp/hunter.png"); quit()
	return false

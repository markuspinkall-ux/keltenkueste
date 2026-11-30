extends SceneTree
## Testet die Gehpose (Arme gesenkt, Unterarme hängend) für Modelle mit Standard-Ruhepose.
## Aufruf: godot -s res://tools/pose_test.gd -- res://modell.glb /tmp/aus.png senk unterarm schwung
var frames := 0
var sks: Array = []
func _initialize():
	var a := OS.get_cmdline_user_args()
	var root := Node3D.new(); get_root().add_child(root)
	for i in 4:
		var inst: Node3D = load(a[0]).instantiate()
		inst.position = Vector3(i * 0.9 - 1.35, 0, 0)
		if i >= 2: inst.rotation.y = 1.4
		root.add_child(inst)
		sks.append(inst.find_children("*", "Skeleton3D", true, false)[0])
	var cam := Camera3D.new(); cam.position = Vector3(0, 0, 2.6); cam.fov = 40; root.add_child(cam); cam.current = true
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-30, 25, 0); root.add_child(sun)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.35,0.42,0.5); e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.7,0.7,0.7); env.environment = e; root.add_child(env)
func _process(_d):
	frames += 1
	var a := OS.get_cmdline_user_args()
	var lower := float(a[2]); var fore := float(a[3]); var swing := float(a[4])
	for i in 4:
		var sk: Skeleton3D = sks[i]
		var sw := 0.0 if i % 2 == 0 else swing
		_r(sk, "LeftArm", Quaternion(Vector3.RIGHT, -sw) * Quaternion(Vector3.BACK, -lower))
		_r(sk, "RightArm", Quaternion(Vector3.RIGHT, sw) * Quaternion(Vector3.BACK, lower))
		_r(sk, "LeftForeArm", Quaternion(Vector3.RIGHT, fore))
		_r(sk, "RightForeArm", Quaternion(Vector3.RIGHT, fore))
	if frames == 8:
		get_root().get_texture().get_image().save_png(a[1]); quit()
func _r(sk: Skeleton3D, b: String, q: Quaternion) -> void:
	var i := sk.find_bone("mixamorig_" + b)
	if i >= 0: sk.set_bone_pose_rotation(i, q)

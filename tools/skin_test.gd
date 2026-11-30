extends SceneTree
## Zeigt ein Skelett-Modell in Ruhepose und mit angehobenen Armen (Test für Gewichtung).
## Aufruf: godot -s res://tools/skin_test.gd -- res://pfad.glb /tmp/ausgabe.png
var frames := 0
var sks: Array = []
func _initialize():
	var args := OS.get_cmdline_user_args()
	var root := Node3D.new(); get_root().add_child(root)
	for i in 3:
		var inst: Node3D = load(args[0]).instantiate()
		inst.position = Vector3(i * 1.1 - 1.1, 0, 0)
		root.add_child(inst)
		var sk: Skeleton3D = inst.find_children("*", "Skeleton3D", true, false)[0]
		sks.append(sk)
	var sk0: Skeleton3D = sks[0]
	for b in sk0.get_bone_count():
		print(sk0.get_bone_name(b), " ", sk0.get_bone_global_rest(b).origin)
	var cam := Camera3D.new(); cam.position = Vector3(0, 0.15, 2.0); cam.fov = 40; root.add_child(cam); cam.current = true
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-30, 25, 0); root.add_child(sun)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.35,0.42,0.5); e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.7,0.7,0.7); env.environment = e; root.add_child(env)
func _process(_d):
	frames += 1
	# Modell 2: Arme nach vorn schwingen (wie beim Gehen), Modell 3: Arme hoch
	for k in [1, 2]:
		var sk: Skeleton3D = sks[k]
		for side in ["Left", "Right"]:
			var b := sk.find_bone("mixamorig_%sArm" % side)
			var sg := 1.0 if side == "Left" else -1.0
			# k=1: Arme hängen lassen, k=2: Arme hängen + nach vorn schwingen
			var q := Basis(Vector3.BACK, 1.1 * sg)
			if k == 2:
				q = Basis(Vector3.RIGHT, -1.0)
			var gb := sk.get_bone_global_rest(b).basis.orthonormalized()
			var local_rot := Basis(gb.inverse() * q * gb)
			sk.set_bone_pose_rotation(b, (sk.get_bone_rest(b).basis.orthonormalized() * local_rot).get_rotation_quaternion())
		if k == 2:
			sk.get_parent().rotation.y = 0.9
	if frames == 8:
		get_root().get_texture().get_image().save_png(OS.get_cmdline_user_args()[1]); quit()

extends SceneTree
# Testbild der Shader-Animation: je Figur drei Phasen (Laufen A, Laufen B, Arbeiten).
var frames := 0
func _initialize():
	var root := Node3D.new(); get_root().add_child(root)
	var game = get_root().get_node_or_null("Game")
	if game == null:
		game = load("res://scripts/game.gd").new()
	var models := ["res://assets/models/units/holzfaeller.glb", "res://assets/models/units/goldgraeber.glb", "res://assets/models/units/krieger.glb", "res://assets/models/animals/reh.glb"]
	var poses := [[PI*0.5, 1.0, 0.0, 0.0], [-PI*0.5, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [0.0, 0.0, 1.0, 1.0]]
	for i in models.size():
		for j in poses.size():
			var inst: Node3D = load(models[i]).instantiate()
			inst.position = Vector3(j * 1.2 - 1.8, 1.5 - i * 1.15, 0)
			inst.rotation.y = deg_to_rad(70)
			root.add_child(inst)
			var body := 1 if i == 3 else 0
			for m in game.apply_anim_shader(inst, body, {"hip": 0.42 if body == 1 else 0.47}):
				m.set_shader_parameter("walk_phase", poses[j][0])
				m.set_shader_parameter("walk_amount", poses[j][1])
				m.set_shader_parameter("work_amount", poses[j][2])
				m.set_shader_parameter("work_swing", poses[j][3])
	var cam := Camera3D.new(); cam.position = Vector3(0, -0.2, 6.2); cam.fov = 50; root.add_child(cam); cam.current = true
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-35, 25, 0); root.add_child(sun)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.4,0.45,0.5); e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.6,0.6,0.6); env.environment = e; root.add_child(env)
func _process(_d):
	frames += 1
	if frames == 6:
		get_root().get_texture().get_image().save_png("/tmp/anim.png"); quit()
	return false

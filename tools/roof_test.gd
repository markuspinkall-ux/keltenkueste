extends SceneTree
# Testbild: alle Gebäude mit Stammesfarbe (oben) und Original (unten).
var frames := 0
func _initialize():
	var root := Node3D.new(); get_root().add_child(root)
	var game = get_root().get_node_or_null("Game")
	if game == null:
		game = load("res://scripts/game.gd").new()
	var names := ["rathaus", "fachwerkhaus", "fachwerkhof", "bauernhof", "saegewerk", "holzlager", "schmiede"]
	for i in names.size():
		for row in 2:
			var inst: Node3D = load("res://assets/models/buildings/%s.glb" % names[i]).instantiate()
			inst.position = Vector3(i * 1.25 - 3.75, 0.0, -row * 1.4)
			inst.rotation.y = deg_to_rad(25)
			root.add_child(inst)
			if row == 0:
				game.apply_building_shader(inst, "spieler")
	var cam := Camera3D.new(); cam.fov = 55; cam.transform = Transform3D(Basis(), Vector3(0, 3.2, 3.4)).looking_at(Vector3(0, 0, -0.9)); root.add_child(cam); cam.current = true
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, 30, 0); root.add_child(sun)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.3,0.45,0.25); e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.6,0.6,0.6); env.environment = e; root.add_child(env)
func _process(_d):
	frames += 1
	if frames == 6:
		get_root().get_texture().get_image().save_png("/tmp/roof.png"); quit()
	return false

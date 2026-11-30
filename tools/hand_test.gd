extends SceneTree
var frames := 0
var hands := []
func _initialize():
	var root := Node3D.new(); get_root().add_child(root)
	var game = load("res://scripts/game.gd").new()
	get_root().add_child(game)
	game.name = "GameTest"
	for i in 3:
		var h: Node3D = load("res://scripts/hand.gd").new()
		root.add_child(h)
		h.set("world", null)
		h.call("_build")
		h.position = Vector3(i * 3.2 - 3.2, 0, 0)
		hands.append(h)
	var cam := Camera3D.new(); cam.fov = 45
	cam.transform = Transform3D(Basis(), Vector3(0, 7.5, 6.0)).looking_at(Vector3(0, 0, 0))
	root.add_child(cam); cam.current = true
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, -30, 0); root.add_child(sun)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.25,0.4,0.2); e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.6,0.6,0.6); env.environment = e; root.add_child(env)
func _process(_d):
	frames += 1
	var curls := [0.08, 0.4, 0.95]
	for i in 3:
		var h = hands[i]
		for f in h.fingers.size():
			var joints: Array = h.fingers[f]
			for k in joints.size():
				joints[k].rotation.x = -curls[i] * (1.0 if k > 0 else 0.8) * (0.8 if f == 4 else 1.15)
	if frames == 6:
		get_root().get_texture().get_image().save_png("/tmp/hand.png"); quit()
	return false

extends SceneTree
## Vorschau der Gotteshand: offen, halb und Faust, von oben und von der Seite.
var frames := 0
func _initialize():
	var root := Node3D.new(); get_root().add_child(root)
	var Hand = load("res://scripts/hand.gd")
	var curls := [0.05, 0.5, 0.95]
	for i in 3:
		for j in 2:
			var h = Hand.new()
			h._build()
			h.set_process(false); h.set_process_unhandled_input(false)
			root.add_child(h)
			for m in h.hand_mats: m.set_shader_parameter("curl", curls[i])
			h.position = Vector3(i * 3.6 - 3.6, 1.6 - j * 3.4, 0)
			if j == 1:
				h.rotation = Vector3(0, PI * 0.5, 0)
			else:
				h.rotation = Vector3(deg_to_rad(70), 0, 0)
	var cam := Camera3D.new(); cam.position = Vector3(0, 0, 11); cam.fov = 50; root.add_child(cam); cam.current = true
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-40, 25, 0); root.add_child(sun)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.35,0.42,0.5); e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.6,0.6,0.6); env.environment = e; root.add_child(env)
func _process(_d):
	frames += 1
	if frames == 8:
		get_root().get_texture().get_image().save_png("/tmp/hand_preview.png"); quit()

extends SceneTree
# Rendert alle Modelle von vorne (Kamera auf +Z) zur Bestimmung der Blickrichtung.
var frames := 0
func _initialize():
	var root := Node3D.new()
	get_root().add_child(root)
	var paths := DirAccess.get_files_at("res://assets/models/units")
	var all := []
	for d in ["units","buildings","nature","animals"]:
		for f in DirAccess.get_files_at("res://assets/models/" + d):
			if f.ends_with(".glb"): all.append("res://assets/models/%s/%s" % [d, f])
	var i := 0
	for p in all:
		var inst: Node3D = load(p).instantiate()
		var x := (i % 6) * 1.6 - 4.0
		var y := -(i / 6) * 1.5 + 2.2
		inst.position = Vector3(x, y, 0)
		root.add_child(inst)
		var l := Label3D.new(); l.text = p.get_file().get_basename(); l.position = Vector3(x, y - 0.65, 0.5); l.pixel_size = 0.004; l.font_size = 48; l.outline_size = 8
		root.add_child(l)
		i += 1
	var cam := Camera3D.new(); cam.position = Vector3(0, 0, 9); cam.fov = 50
	root.add_child(cam); cam.current = true
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-30, 20, 0); root.add_child(sun)
	var env := WorldEnvironment.new(); var e := Environment.new(); e.background_mode = Environment.BG_COLOR; e.background_color = Color(0.4,0.45,0.5); e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(0.7,0.7,0.7); env.environment = e; root.add_child(env)
	if OS.get_cmdline_user_args().has("side"):
		cam.position = Vector3(9, 0, 0); cam.rotation_degrees = Vector3(0, 90, 0)
func _process(_d):
	frames += 1
	if frames == 8:
		var img := get_root().get_texture().get_image()
		img.save_png("/tmp/preview_%s.png" % ("side" if OS.get_cmdline_user_args().has("side") else "front"))
		quit()
	return false

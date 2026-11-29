extends Control
## Hauptmenü mit Ladebildschirm (Modelle werden im Hintergrund geladen).

const BORDER := Color(0.66, 0.5, 0.25)
var loading := false
var bar: ProgressBar
var status: Label
var menu_box: VBoxContainer
var help: Label


func _ready() -> void:
	Game.start_music()
	var bg := TextureRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if ResourceLoader.exists("res://assets/ui/menu_bg.jpg"):
		bg.texture = load("res://assets/ui/menu_bg.jpg")
	add_child(bg)
	var shade := ColorRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.05, 0.04, 0.02, 0.45)
	add_child(shade)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	center.add_child(vb)

	var title := Label.new()
	title.text = "Keltenküste"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 84)
	title.add_theme_color_override("font_color", Color(0.98, 0.88, 0.6))
	title.add_theme_color_override("font_outline_color", Color(0.15, 0.08, 0.02))
	title.add_theme_constant_override("outline_size", 16)
	vb.add_child(title)
	var sub := Label.new()
	sub.text = "Gründe eine Kolonie an der keltischen Küste  •  Prototyp 0.1"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 20)
	sub.add_theme_color_override("font_color", Color(0.95, 0.92, 0.85))
	sub.add_theme_color_override("font_outline_color", Color.BLACK)
	sub.add_theme_constant_override("outline_size", 6)
	vb.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size.y = 30
	vb.add_child(gap)

	menu_box = VBoxContainer.new()
	menu_box.add_theme_constant_override("separation", 12)
	vb.add_child(menu_box)
	var entries := [["Neue Kolonie gründen", _start]]
	if Game.has_save():
		entries.append(["Spiel laden", func(): Game.pending_load = true; _start()])
	entries.append_array([["Steuerung", _toggle_help], ["Beenden", func(): get_tree().quit()]])
	for entry in entries:
		var b := Button.new()
		b.text = entry[0]
		b.custom_minimum_size = Vector2(340, 54)
		b.add_theme_font_size_override("font_size", 20)
		b.add_theme_stylebox_override("normal", _box(Color(0.22, 0.16, 0.09, 0.92)))
		b.add_theme_stylebox_override("hover", _box(Color(0.36, 0.26, 0.13, 0.95)))
		b.add_theme_stylebox_override("pressed", _box(Color(0.15, 0.11, 0.06, 0.95)))
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.add_theme_color_override("font_color", Color(0.96, 0.9, 0.75))
		b.pressed.connect(entry[1])
		menu_box.add_child(b)

	help = Label.new()
	help.text = load("res://scripts/hud.gd").HELP_TEXT.replace("F1 – Hilfe schließen", "")
	help.add_theme_font_size_override("font_size", 15)
	help.add_theme_color_override("font_outline_color", Color.BLACK)
	help.add_theme_constant_override("outline_size", 5)
	help.visible = false
	vb.add_child(help)

	bar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(500, 26)
	bar.visible = false
	vb.add_child(bar)
	status = Label.new()
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_color_override("font_outline_color", Color.BLACK)
	status.add_theme_constant_override("outline_size", 5)
	vb.add_child(status)

	var foot := Label.new()
	foot.text = "Prototyp 0.1   •   Engine: Godot 4.5"
	foot.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	foot.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	foot.grow_vertical = Control.GROW_DIRECTION_BEGIN
	foot.offset_right = -16
	foot.offset_bottom = -10
	foot.add_theme_font_size_override("font_size", 13)
	foot.modulate = Color(1, 1, 1, 0.7)
	add_child(foot)

	if OS.get_cmdline_user_args().has("--autostart"):
		_start.call_deferred()


func _box(c: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.border_color = BORDER
	s.set_border_width_all(2)
	s.set_corner_radius_all(5)
	return s


func _toggle_help() -> void:
	help.visible = not help.visible


func _start() -> void:
	if loading:
		return
	loading = true
	menu_box.visible = false
	help.visible = false
	bar.visible = true
	status.text = "Lade Modelle …"
	for p in Game.MODEL_PATHS:
		if not Game.cache.has(p):
			ResourceLoader.load_threaded_request(p)


func _process(_d: float) -> void:
	if not loading:
		return
	var done := 0
	for p in Game.MODEL_PATHS:
		if Game.cache.has(p):
			done += 1
			continue
		var st := ResourceLoader.load_threaded_get_status(p)
		if st == ResourceLoader.THREAD_LOAD_LOADED:
			Game.cache[p] = ResourceLoader.load_threaded_get(p)
			done += 1
		elif st == ResourceLoader.THREAD_LOAD_FAILED or st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			Game.cache[p] = load(p)
			done += 1
	bar.value = 100.0 * done / Game.MODEL_PATHS.size()
	if done == Game.MODEL_PATHS.size():
		loading = false
		status.text = "Erschaffe die Küste …"
		await get_tree().process_frame
		await get_tree().process_frame
		get_tree().change_scene_to_file("res://scenes/world.tscn")

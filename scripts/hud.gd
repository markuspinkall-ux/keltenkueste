extends CanvasLayer
## Oberfläche von Celtic Gods: Glaube, Tageszeit, Vorräte des Dorfes, Minimap,
## Info zu dem, was unter der Gotteshand liegt, Meldungen, Pause- und Hilfemenü.

const PANEL_BG := Color(0.13, 0.1, 0.07, 0.97)
const BORDER := Color(0.66, 0.5, 0.25)
const TEXT := Color(0.95, 0.9, 0.78)

var world: Node
var res_labels := {}
var faith_bar: ProgressBar
var faith_label: Label
var time_label: Label
var align_bar: Control
var align_label: Label
var pop_label: Label
var info_panel: PanelContainer
var info_title: Label
var info_text: Label
var msg_label: Label
var hint_label: Label
var pause_panel: Control
var help_panel: Control
var minimap: Control
var _msg_t := 0.0
var _refresh_t := 0.0
var _focus: Node3D = null
signal dialog_next
var bar_top: ColorRect
var bar_bottom: ColorRect
var dialog_panel: PanelContainer
var dialog_name: Label
var dialog_text: Label
var quest_panel: PanelContainer
var quest_title: Label
var quest_text: Label
var _top_bar: Control
var _auto_t := 0.0


func setup(w: Node) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = _make_theme()
	add_child(root)

	# --- Obere Leiste
	var top := PanelContainer.new()
	_top_bar = top
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.custom_minimum_size.y = 32
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_stylebox_override("panel", _box(PANEL_BG, 0, 0, 2, 0))
	root.add_child(top)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	top.add_child(hb)
	var title := Label.new()
	title.text = "  Celtic Gods"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", BORDER.lightened(0.3))
	hb.add_child(title)
	var fl := Label.new()
	fl.text = "Glaube"
	fl.add_theme_font_size_override("font_size", 14)
	hb.add_child(fl)
	faith_bar = ProgressBar.new()
	faith_bar.min_value = 0
	faith_bar.max_value = Game.FAITH_MAX
	faith_bar.show_percentage = false
	faith_bar.custom_minimum_size = Vector2(120, 16)
	faith_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.06, 0.04)
	bg.border_color = BORDER
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(3)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.95, 0.75, 0.25)
	fill.set_corner_radius_all(3)
	faith_bar.add_theme_stylebox_override("background", bg)
	faith_bar.add_theme_stylebox_override("fill", fill)
	hb.add_child(faith_bar)
	faith_label = Label.new()
	faith_label.add_theme_font_size_override("font_size", 14)
	faith_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.5))
	hb.add_child(faith_label)
	var fear_l := Label.new()
	fear_l.text = "Furcht"
	fear_l.add_theme_font_size_override("font_size", 13)
	fear_l.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	hb.add_child(fear_l)
	align_bar = AlignBar.new()
	align_bar.custom_minimum_size = Vector2(120, 16)
	align_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(align_bar)
	var love_l := Label.new()
	love_l.text = "Liebe"
	love_l.add_theme_font_size_override("font_size", 13)
	love_l.add_theme_color_override("font_color", Color(0.6, 1.0, 0.65))
	hb.add_child(love_l)
	time_label = Label.new()
	time_label.add_theme_font_size_override("font_size", 14)
	hb.add_child(time_label)
	pop_label = Label.new()
	pop_label.add_theme_font_size_override("font_size", 14)
	hb.add_child(pop_label)
	for r in ["holz", "gold", "nahrung"]:
		var box := HBoxContainer.new()
		var sw := ColorRect.new()
		sw.color = Game.RES_COLORS[r]
		sw.custom_minimum_size = Vector2(10, 10)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(sw)
		var l := Label.new()
		l.add_theme_font_size_override("font_size", 13)
		box.add_child(l)
		hb.add_child(box)
		res_labels[r] = l
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(spacer)
	var help_btn := Button.new()
	help_btn.text = "F1"
	help_btn.pressed.connect(toggle_help)
	hb.add_child(help_btn)
	var menu_btn := Button.new()
	menu_btn.text = "Menü"
	menu_btn.pressed.connect(toggle_pause)
	hb.add_child(menu_btn)

	# --- Minimap (frei)
	minimap = load("res://scripts/minimap.gd").new()
	root.add_child(minimap)
	minimap.setup(world)
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	minimap.offset_left = 10
	minimap.offset_right = 146
	minimap.offset_top = -146
	minimap.offset_bottom = -10

	# --- Info zu dem, was unter der Hand liegt
	info_panel = PanelContainer.new()
	info_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	info_panel.grow_horizontal = Control.GROW_DIRECTION_END
	info_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	info_panel.offset_left = 158
	info_panel.offset_bottom = -10
	info_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ps := _box(PANEL_BG, 2, 2, 2, 2)
	ps.set_corner_radius_all(6)
	info_panel.add_theme_stylebox_override("panel", ps)
	info_panel.visible = false
	root.add_child(info_panel)
	var iv := VBoxContainer.new()
	iv.custom_minimum_size.x = 260
	info_panel.add_child(iv)
	info_title = Label.new()
	info_title.add_theme_font_size_override("font_size", 16)
	info_title.add_theme_color_override("font_color", BORDER.lightened(0.35))
	iv.add_child(info_title)
	info_text = Label.new()
	info_text.add_theme_font_size_override("font_size", 12)
	info_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_text.custom_minimum_size.x = 260
	iv.add_child(info_text)

	# --- Meldungen und Hinweis
	msg_label = Label.new()
	msg_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	msg_label.position.y = 42
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	msg_label.add_theme_font_size_override("font_size", 16)
	msg_label.add_theme_color_override("font_outline_color", Color.BLACK)
	msg_label.add_theme_constant_override("outline_size", 6)
	msg_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(msg_label)

	hint_label = Label.new()
	hint_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	hint_label.offset_right = -12
	hint_label.offset_bottom = -10
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hint_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	hint_label.add_theme_font_size_override("font_size", 13)
	hint_label.add_theme_color_override("font_outline_color", Color.BLACK)
	hint_label.add_theme_constant_override("outline_size", 5)
	hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_label.text = "Klick: aufheben   •   Taste halten + Maus schwingen + loslassen: werfen   •   Rechtsklick: absetzen\nRechte Taste über Wald/Fischen halten: ernten, im Dorf klicken: verschenken   •   Land ziehen: Ansicht   •   F1: Hilfe"
	root.add_child(hint_label)

	_build_quest_ui(root)
	_build_pause(root)
	_build_help(root)

	Game.resources_changed.connect(refresh_top)
	Game.faith_changed.connect(refresh_top)
	Game.message.connect(show_message)
	refresh_top()


func _box(bg: Color, l: int, t: int, b: int, r: int, border := BORDER) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.border_width_left = l
	s.border_width_top = t
	s.border_width_bottom = b
	s.border_width_right = r
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	return s


func _make_theme() -> Theme:
	var th := Theme.new()
	th.set_color("font_color", "Label", TEXT)
	th.set_font_size("font_size", "Label", 13)
	var normal := _box(Color(0.25, 0.18, 0.1), 2, 2, 2, 2)
	normal.set_corner_radius_all(4)
	var hover := _box(Color(0.36, 0.26, 0.13), 2, 2, 2, 2, BORDER.lightened(0.3))
	hover.set_corner_radius_all(4)
	var pressed := _box(Color(0.18, 0.13, 0.07), 2, 2, 2, 2)
	pressed.set_corner_radius_all(4)
	var disabled := _box(Color(0.17, 0.14, 0.11), 2, 2, 2, 2, Color(0.35, 0.3, 0.22))
	disabled.set_corner_radius_all(4)
	th.set_stylebox("normal", "Button", normal)
	th.set_stylebox("hover", "Button", hover)
	th.set_stylebox("pressed", "Button", pressed)
	th.set_stylebox("disabled", "Button", disabled)
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	th.set_color("font_color", "Button", TEXT)
	th.set_color("font_hover_color", "Button", Color(1, 0.95, 0.7))
	th.set_color("font_disabled_color", "Button", Color(0.55, 0.5, 0.42))
	th.set_font_size("font_size", "Button", 12)
	var tip := _box(Color(0.1, 0.08, 0.05, 0.96), 1, 1, 1, 1)
	th.set_stylebox("panel", "TooltipPanel", tip)
	th.set_color("font_color", "TooltipLabel", TEXT)
	return th


# ------------------------------------------------------------------ Aktualisierung
func refresh_top() -> void:
	if faith_bar == null:
		return
	faith_bar.value = Game.faith
	faith_label.text = "%d %%" % int(round(Game.faith))
	align_bar.queue_redraw()
	align_bar.tooltip_text = Game.alignment_text()
	pop_label.text = "Volk: %d" % world.population()
	for r in res_labels:
		res_labels[r].text = "%s: %d" % [Game.RES_NAMES[r], Game.res[r]]


func _process(delta: float) -> void:
	if _msg_t > 0.0:
		_msg_t -= delta
		msg_label.modulate.a = clampf(_msg_t, 0.0, 1.0)
	if dialog_panel.visible and _auto_t > 0.0:
		_auto_t -= delta
		if _auto_t <= 0.0:
			dialog_next.emit()
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = 0.2
		time_label.text = world.time_text()
		_refresh_info()


func show_message(text: String) -> void:
	msg_label.text = text
	msg_label.modulate.a = 1.0
	_msg_t = 4.0


func set_hint(text: String) -> void:
	hint_label.text = text


func set_focus(e: Node3D) -> void:
	_focus = e


func _build_quest_ui(root: Control) -> void:
	# Auftragsanzeige oben links
	quest_panel = PanelContainer.new()
	quest_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	quest_panel.position = Vector2(10, 42)
	quest_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var qs := _box(Color(0.13, 0.1, 0.07, 0.9), 2, 2, 2, 2, Color(1.0, 0.8, 0.25))
	qs.set_corner_radius_all(6)
	quest_panel.add_theme_stylebox_override("panel", qs)
	quest_panel.visible = false
	root.add_child(quest_panel)
	var qv := VBoxContainer.new()
	quest_panel.add_child(qv)
	quest_title = Label.new()
	quest_title.add_theme_font_size_override("font_size", 14)
	quest_title.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
	qv.add_child(quest_title)
	quest_text = Label.new()
	quest_text.add_theme_font_size_override("font_size", 13)
	qv.add_child(quest_text)
	# Kinobalken
	bar_top = ColorRect.new()
	bar_top.color = Color.BLACK
	bar_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar_top.custom_minimum_size.y = 0
	bar_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bar_top)
	bar_bottom = ColorRect.new()
	bar_bottom.color = Color.BLACK
	bar_bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar_bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bar_bottom)
	bar_top.visible = false
	bar_bottom.visible = false
	# Dialogfenster
	dialog_panel = PanelContainer.new()
	dialog_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	dialog_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	dialog_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	dialog_panel.offset_bottom = -24
	dialog_panel.custom_minimum_size = Vector2(760, 0)
	var ds := _box(Color(0.1, 0.08, 0.05, 0.95), 2, 2, 2, 2, Color(1.0, 0.8, 0.25))
	ds.set_corner_radius_all(8)
	ds.content_margin_left = 18
	ds.content_margin_right = 18
	ds.content_margin_top = 12
	ds.content_margin_bottom = 12
	dialog_panel.add_theme_stylebox_override("panel", ds)
	dialog_panel.visible = false
	root.add_child(dialog_panel)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 6)
	dialog_panel.add_child(dv)
	dialog_name = Label.new()
	dialog_name.add_theme_font_size_override("font_size", 18)
	dialog_name.add_theme_color_override("font_color", Color(1.0, 0.82, 0.3))
	dv.add_child(dialog_name)
	dialog_text = Label.new()
	dialog_text.add_theme_font_size_override("font_size", 17)
	dialog_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dialog_text.custom_minimum_size.x = 720
	dv.add_child(dialog_text)
	var more := Label.new()
	more.text = "Klick oder Leertaste: weiter"
	more.add_theme_font_size_override("font_size", 11)
	more.modulate = Color(1, 1, 1, 0.55)
	more.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	dv.add_child(more)


func set_cinematic(on: bool) -> void:
	var vh := get_viewport().get_visible_rect().size.y
	var h := vh * 0.1
	bar_top.visible = on
	bar_bottom.visible = on
	bar_top.offset_bottom = h
	bar_bottom.offset_top = -h
	_top_bar.visible = not on
	minimap.visible = not on
	hint_label.visible = not on
	info_panel.visible = false
	quest_panel.visible = quest_panel.visible and not on
	if not on:
		dialog_panel.visible = false


func show_dialog(who: String, text: String) -> void:
	dialog_name.text = who
	dialog_text.text = text
	dialog_panel.visible = true


## Zeigt eine Dialogzeile und wartet auf Klick / Leertaste (oder automatisch im Testmodus).
func dialog(who: String, text: String, auto := 0.0) -> void:
	show_dialog(who, text)
	_auto_t = auto
	await dialog_next
	dialog_panel.visible = false


func set_quest(title: String, text: String, urgent: bool) -> void:
	quest_panel.visible = title != "" and not world.cutscene
	quest_title.text = title
	quest_text.text = text
	quest_text.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35) if urgent else TEXT)


func _refresh_info() -> void:
	if world.cutscene:
		info_panel.visible = false
		return
	var e := _focus
	if e == null or not is_instance_valid(e):
		info_panel.visible = false
		return
	info_panel.visible = true
	if e.kind == "unit" and world.quest and world.quest.is_giver(e):
		info_title.text = e.display_name
		info_text.text = "Hat ein Anliegen an dich!\nKlicke ihn an, um zuzuhören."
		return
	if e.kind == "unit":
		info_title.text = e.display_name
		var home_txt := ""
		if e.home and is_instance_valid(e.home):
			home_txt = "\nWohnt im %s" % e.home.display_name
		info_text.text = "%s%s\nLeben: %d / %d" % [e.activity_text(), home_txt, e.hp, e.max_hp]
	else:
		info_title.text = e.display_name
		info_text.text = e.status_text()


func _build_pause(root: Control) -> void:
	pause_panel = ColorRect.new()
	(pause_panel as ColorRect).color = Color(0, 0, 0, 0.55)
	pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_panel.visible = false
	root.add_child(pause_panel)
	var pc := PanelContainer.new()
	pc.set_anchors_preset(Control.PRESET_CENTER)
	pc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	pc.grow_vertical = Control.GROW_DIRECTION_BOTH
	pc.add_theme_stylebox_override("panel", _box(PANEL_BG, 2, 2, 2, 2))
	pause_panel.add_child(pc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	pc.add_child(vb)
	var t := Label.new()
	t.text = "Pause"
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 22)
	vb.add_child(t)
	var scale_row := HBoxContainer.new()
	scale_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var minus := Button.new()
	minus.text = " – "
	minus.pressed.connect(func(): Game.set_ui_scale(Game.ui_scale - 0.1))
	var lbl := Label.new()
	lbl.text = "  UI-Größe  "
	var plus := Button.new()
	plus.text = " + "
	plus.pressed.connect(func(): Game.set_ui_scale(Game.ui_scale + 0.1))
	scale_row.add_child(minus)
	scale_row.add_child(lbl)
	scale_row.add_child(plus)
	vb.add_child(scale_row)
	for entry in [["Weiter", toggle_pause], ["Speichern (F5)", func(): world.save_game(); toggle_pause()], ["Laden (F9)", world.reload_with_save], ["Hauptmenü", _to_menu], ["Spiel beenden", func(): get_tree().quit()]]:
		var b := Button.new()
		b.text = entry[0]
		b.custom_minimum_size = Vector2(220, 36)
		b.pressed.connect(entry[1])
		vb.add_child(b)


func _build_help(root: Control) -> void:
	help_panel = PanelContainer.new()
	help_panel.set_anchors_preset(Control.PRESET_CENTER)
	help_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	help_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	help_panel.add_theme_stylebox_override("panel", _box(PANEL_BG, 2, 2, 2, 2))
	help_panel.visible = false
	root.add_child(help_panel)
	var l := Label.new()
	l.text = HELP_TEXT
	l.add_theme_font_size_override("font_size", 13)
	help_panel.add_child(l)


const HELP_TEXT := """Celtic Gods – du bist der Gott dieses Volkes

Deine Hand:  Klick auf Dorfbewohner oder Stein – aufheben
             Linke Taste halten, Maus kräftig schwingen, loslassen – werfen
             Linke Taste kurz klicken oder Rechtsklick – vorsichtig absetzen
             Freies Land greifen und ziehen – Ansicht verschieben

Kamera:      W A S D / Pfeiltasten – bewegen     Mausrad – zoomen
             Q / E – drehen     R / F – kippen     Pos1 – Standardwinkel
             Mittlere Maustaste halten und ziehen – frei drehen und kippen
             H – zum Dorf

Gaben:       Rechte Taste halten und über Wald oder Fischschwarm streichen –
             Holz bzw. Fische aufnehmen (höchstens 100 Holz oder 60 Fische)
             Mit der Gabe ins Dorf zeigen und klicken – dem Volk schenken
             Je länger du erntest, desto lichter wird der Wald bzw. kleiner der
             Schwarm. Bäume wachsen nach, Schwärme erholen sich mit der Zeit.

Glaube:      Jede Machtdemonstration lässt den Glauben steigen (höchstens 100 %).
Gesinnung:   Furcht oder Liebe. Werfen, Steine schleudern, Zerstören und Tote
             machen dem Volk Angst. Geschenke wie Holz machen es glücklich.
             Furcht: Das Volk flieht vor deiner Hand, arbeitet schneller,
             der Glaube verblasst aber schneller. Liebe: Das Volk winkt dir,
             betet inniger, und es werden Kinder geboren.
             Harte Würfe verletzen oder töten Dorfbewohner.

Das Volk:    Arbeitet tagsüber (Holz, Gold, Jagd, Felder, Wache), isst mittags
             am Lagerfeuer, sitzt abends dort zusammen und schläft nachts.
             Es isst mittags und abends (Nahrung) und braucht Feuerholz.
             Zerstörte Gebäude bauen die Handwerker auf – das kostet Holz.
             Ins Meer Geworfene schwimmen zurück.

F5 – Speichern   F9 – Laden   F11 – Vollbild   F1 – Hilfe schließen"""


func _unhandled_input(event: InputEvent) -> void:
	if dialog_panel.visible and not pause_panel.visible:
		var adv := false
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			adv = true
		elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			adv = true
		if adv:
			dialog_next.emit()
			get_viewport().set_input_as_handled()
			return
	if pause_panel.visible and event is InputEventKey and event.pressed and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		toggle_pause()
		get_viewport().set_input_as_handled()


func toggle_help() -> void:
	help_panel.visible = not help_panel.visible


func toggle_pause() -> void:
	pause_panel.visible = not pause_panel.visible
	world.set_paused(pause_panel.visible)


func _to_menu() -> void:
	world.set_paused(false)
	Game.stop_coast_sounds()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")



## Gesinnungsregler: Verlauf Furcht (rot) – neutral (grau) – Liebe (grün) mit Markierung.
class AlignBar extends Control:
	func _draw() -> void:
		var w := size.x
		var h := size.y
		var steps := 30
		for i in steps:
			var t := float(i) / (steps - 1)
			var c := Color(0.85, 0.25, 0.2).lerp(Color(0.45, 0.42, 0.38), clampf(t * 2.0, 0.0, 1.0))
			if t > 0.5:
				c = Color(0.45, 0.42, 0.38).lerp(Color(0.3, 0.8, 0.35), (t - 0.5) * 2.0)
			draw_rect(Rect2(w * i / steps, 0, w / steps + 1.0, h), c)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.66, 0.5, 0.25), false, 1.0)
		var x := (Game.alignment + 100.0) / 200.0 * w
		draw_rect(Rect2(x - 2.0, -3.0, 4.0, h + 6.0), Color(1, 0.95, 0.8))
		draw_rect(Rect2(x - 3.0, -3.0, 6.0, h + 6.0), Color(0, 0, 0, 0.6), false, 1.0)

extends CanvasLayer
## Benutzeroberfläche: Rohstoffleiste, Auswahlfeld mit Aktionen, Minimap,
## Meldungen, Auswahlrahmen, Pause- und Hilfemenü.

const PANEL_BG := Color(0.13, 0.1, 0.07, 0.97)
const BORDER := Color(0.66, 0.5, 0.25)
const TEXT := Color(0.95, 0.9, 0.78)

var world: Node
var res_labels := {}
var pop_label: Label
var sel_title: Label
var sel_info: Label
var actions: GridContainer
var msg_label: Label
var hint_label: Label
var hover_label: Label
var drag_box: Panel
var pause_panel: Control
var help_panel: Control
var minimap: Control
var bottom: PanelContainer
var _msg_t := 0.0
var _refresh_t := 0.0
var _action_sig := ""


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
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.custom_minimum_size.y = 32
	top.add_theme_stylebox_override("panel", _box(PANEL_BG, 0, 0, 2, 0))
	root.add_child(top)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 28)
	top.add_child(hb)
	var title := Label.new()
	title.text = "  Keltenküste"
	title.add_theme_font_size_override("font_size", 15)
	title.add_theme_color_override("font_color", BORDER.lightened(0.3))
	hb.add_child(title)
	for r in ["holz", "gold", "nahrung"]:
		var box := HBoxContainer.new()
		var sw := ColorRect.new()
		sw.color = Game.RES_COLORS[r]
		sw.custom_minimum_size = Vector2(10, 10)
		sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(sw)
		var l := Label.new()
		l.add_theme_font_size_override("font_size", 14)
		box.add_child(l)
		hb.add_child(box)
		res_labels[r] = l
	pop_label = Label.new()
	pop_label.add_theme_font_size_override("font_size", 14)
	hb.add_child(pop_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(spacer)
	var help_btn := Button.new()
	help_btn.text = "Hilfe (F1)"
	help_btn.pressed.connect(toggle_help)
	hb.add_child(help_btn)
	var menu_btn := Button.new()
	menu_btn.text = "Menü (Esc)"
	menu_btn.pressed.connect(toggle_pause)
	hb.add_child(menu_btn)

	# --- Minimap (frei, ohne Hintergrund)
	minimap = load("res://scripts/minimap.gd").new()
	root.add_child(minimap)
	minimap.setup(world)
	minimap.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	minimap.offset_left = 10
	minimap.offset_right = 146
	minimap.offset_top = -146
	minimap.offset_bottom = -10

	# --- Auswahlfeld (nur sichtbar, wenn etwas ausgewählt ist)
	bottom = PanelContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bottom.grow_horizontal = Control.GROW_DIRECTION_END
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.offset_left = 158
	bottom.offset_bottom = -10
	var bs := _box(PANEL_BG, 2, 2, 2, 2)
	bs.set_corner_radius_all(6)
	bottom.add_theme_stylebox_override("panel", bs)
	root.add_child(bottom)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 14)
	bottom.add_child(bh)

	var info := VBoxContainer.new()
	info.custom_minimum_size.x = 300
	bh.add_child(info)
	sel_title = Label.new()
	sel_title.add_theme_font_size_override("font_size", 16)
	sel_title.add_theme_color_override("font_color", BORDER.lightened(0.35))
	info.add_child(sel_title)
	sel_info = Label.new()
	sel_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sel_info.custom_minimum_size.x = 300
	sel_info.add_theme_font_size_override("font_size", 12)
	info.add_child(sel_info)

	var sep := VSeparator.new()
	bh.add_child(sep)
	var act_box := VBoxContainer.new()
	bh.add_child(act_box)
	actions = GridContainer.new()
	actions.columns = 5
	actions.add_theme_constant_override("h_separation", 5)
	actions.add_theme_constant_override("v_separation", 5)
	act_box.add_child(actions)

	# --- Meldungen und Hinweise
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
	hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint_label.offset_top = -152
	hint_label.offset_bottom = -134
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint_label.add_theme_font_size_override("font_size", 13)
	hint_label.add_theme_color_override("font_outline_color", Color.BLACK)
	hint_label.add_theme_constant_override("outline_size", 5)
	hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hint_label)

	hover_label = Label.new()
	hover_label.add_theme_font_size_override("font_size", 12)
	hover_label.add_theme_color_override("font_outline_color", Color.BLACK)
	hover_label.add_theme_constant_override("outline_size", 5)
	hover_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hover_label)

	drag_box = Panel.new()
	drag_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	drag_box.add_theme_stylebox_override("panel", _box(Color(0.5, 1.0, 0.5, 0.12), 1, 1, 1, 1, Color(0.6, 1.0, 0.6, 0.9)))
	drag_box.visible = false
	root.add_child(drag_box)

	_build_pause(root)
	_build_help(root)

	Game.resources_changed.connect(refresh_top)
	Game.message.connect(show_message)
	refresh_top()
	on_selection_changed()


# ------------------------------------------------------------------ Stil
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
	if pop_label == null:
		return
	for r in res_labels:
		res_labels[r].text = "%s: %d" % [Game.RES_NAMES[r], Game.res[r]]
	pop_label.text = "Bevölkerung: %d / %d" % [world.population(), Game.pop_cap]
	pop_label.add_theme_color_override("font_color", Color(1, 0.5, 0.4) if world.population() >= Game.pop_cap else TEXT)


func _process(delta: float) -> void:
	if _msg_t > 0.0:
		_msg_t -= delta
		msg_label.modulate.a = clampf(_msg_t, 0.0, 1.0)
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = 0.25
		_refresh_selection_text()
		_refresh_action_states()
	hover_label.position = get_viewport().get_mouse_position() + Vector2(18, 14)


func show_message(text: String) -> void:
	msg_label.text = text
	msg_label.modulate.a = 1.0
	_msg_t = 4.0


func set_hint(text: String) -> void:
	hint_label.text = text


func set_hover(e: Node3D, action := "") -> void:
	if e == null:
		hover_label.text = ""
		return
	var t: String = e.display_name
	if e.kind == "resource":
		t += " – " + e.status_text()
	if action != "":
		t += "\nKlick: " + action
		hover_label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.45))
	else:
		hover_label.remove_theme_color_override("font_color")
	hover_label.text = t


func set_drag_rect(r: Rect2) -> void:
	drag_box.visible = r.size.length() > 4.0
	drag_box.position = r.position
	drag_box.size = r.size


func on_selection_changed() -> void:
	_action_sig = ""
	_rebuild_actions()
	_refresh_selection_text()
	if world.build_type == "":
		set_hint(_context_hint())


func _context_hint() -> String:
	var su: Array = world.selected_units()
	if su.is_empty():
		if world.selected.size() == 1 and world.selected[0].kind == "building":
			return "Rechtsklick: Sammelpunkt für neue Einheiten setzen"
		return "Einheiten anklicken oder Rahmen ziehen   •   H: Rathaus   •   F1: Hilfe"
	return "Ziel anklicken: Goldmine = Gold graben, Baum = Holz fällen, Reh = jagen   •   Rechtsklick Boden: hinlaufen"


func _refresh_selection_text() -> void:
	var sel: Array = world.selected.filter(func(e): return is_instance_valid(e))
	bottom.visible = not sel.is_empty()
	if sel.is_empty():
		return
	if sel.size() == 1:
		var e: Node3D = sel[0]
		sel_title.text = e.display_name
		match e.kind:
			"unit":
				sel_info.text = "%s\nLeben: %d / %d\n%s" % [e.state_text(), e.hp, e.max_hp, e.def.desc]
			"building":
				sel_info.text = e.status_text() + "\n" + e.def.desc
			_:
				sel_info.text = e.status_text()
		return
	var counts := {}
	for e in sel:
		counts[e.display_name] = counts.get(e.display_name, 0) + 1
	sel_title.text = "%d Einheiten" % sel.size()
	var parts := []
	for k in counts:
		parts.append("%d× %s" % [counts[k], k])
	sel_info.text = ", ".join(parts)


func _add_action(text: String, tip: String, cb: Callable, cost := {}) -> void:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.custom_minimum_size = Vector2(118, 38)
	b.pressed.connect(cb)
	b.set_meta("cost", cost)
	actions.add_child(b)


func _rebuild_actions() -> void:
	for c in actions.get_children():
		c.queue_free()
	var sel: Array = world.selected.filter(func(e): return is_instance_valid(e))
	if sel.is_empty():
		return
	var su: Array = world.selected_units()
	if su.size() > 0:
		var types := {}
		for u in su:
			types[u.type] = true
		if types.has("goldgraeber"):
			_add_action("Gold abbauen", "Zur nächsten Goldmine: 20 s graben, Gold zum Rathaus bringen, wiederholen.\n(Oder Goldmine anklicken)", world.auto_work.bind("gold"))
		if types.has("holzfaeller"):
			_add_action("Holz fällen", "Zum nächsten Baum: 20 s fällen, Holz zum Lager bringen, wiederholen.\n(Oder Baum anklicken)", world.auto_work.bind("holz"))
		if types.has("jaeger"):
			_add_action("Jagen", "Nächstes Reh jagen, Beute zum Rathaus bringen, weiterjagen.\n(Oder Reh anklicken)", world.auto_work.bind("jagen"))
		_add_action("Halt", "Einheiten anhalten", world.stop_selected)
		var builders := su.filter(func(u): return u.def.can_build)
		if builders.size() > 0:
			for t in Game.BUILD_ORDER:
				var d: Dictionary = Game.BUILDINGS[t]
				_add_action("%s\n%s" % [d.name, Game.cost_text(d.cost)], "%s\n%s\nBauzeit: %d s" % [d.name, d.desc, int(d.time)],
					world.start_build.bind(t), d.cost)
		return
	if sel.size() == 1 and sel[0].kind == "building":
		var b: Building = sel[0]
		if not b.complete:
			_add_action("Bau abbrechen", "Baustelle entfernen (75 % Rückerstattung)", b.cancel_construction)
			return
		for ut in b.def.get("trains", []):
			var ud: Dictionary = Game.UNITS[ut]
			_add_action("%s\n%s" % [ud.name, Game.cost_text(ud.cost)], "%s ausbilden\n%s\nDauer: %d s" % [ud.name, ud.desc, int(ud.time)],
				b.queue_unit.bind(ut), ud.cost)
		if b.def.has("trains"):
			_add_action("Letzte abbrechen", "Letzte Ausbildung abbrechen", b.cancel_last_in_queue)


func _refresh_action_states() -> void:
	for c in actions.get_children():
		if c is Button and c.has_meta("cost"):
			var cost: Dictionary = c.get_meta("cost")
			c.modulate = Color(1, 1, 1) if Game.can_afford(cost) else Color(1, 0.6, 0.55)


# ------------------------------------------------------------------ Menüs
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


const HELP_TEXT := """Steuerung

Kamera:   W A S D / Pfeiltasten / Bildschirmrand – bewegen
          Mausrad – zoomen     Q / E oder mittlere Maustaste – drehen
          H – zum Rathaus springen     Minimap anklicken – springen

Auswahl:  Linksklick – auswählen     Rahmen ziehen – mehrere Einheiten
          Shift + Klick – hinzufügen   Doppelklick – alle gleichen Typs

Befehle (Einheit wählen, dann Ziel anklicken – links oder rechts):
          Goldmine – Goldgräber graben 20 s, bringen Gold zum Rathaus, wiederholen
          Baum – Holzfäller fällen 20 s, bringen Holz zum Lager, wiederholen
          Reh – Jäger schießen mit dem Bogen, holen die Beute, bringen sie zum Rathaus
          Baustelle – Arbeiter bauen weiter     Rechtsklick Boden – hinlaufen
          Knöpfe „Gold abbauen“ / „Holz fällen“ / „Jagen“ – nächstes Ziel automatisch
          Gebäude ausgewählt + Rechtsklick – Sammelpunkt setzen

Bauen:    Arbeiter auswählen → Gebäude-Knopf → Linksklick platzieren
          R – drehen   Shift – mehrere bauen   Rechtsklick / Esc – abbrechen

Rathaus bildet Holzfäller, Goldgräber und Jäger aus, die Waffenschmiede Krieger.
Zwischen Gebäuden müssen 5 m frei bleiben.
Wohnhäuser erhöhen die Bevölkerungsgrenze. Kosten sind Platzhalter.

F5 – Speichern   F9 – Laden   F11 – Vollbild an/aus   F1 – Hilfe schließen"""


func _unhandled_input(event: InputEvent) -> void:
	if pause_panel.visible and event is InputEventKey and event.pressed and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		toggle_pause()
		get_viewport().set_input_as_handled()


func toggle_help() -> void:
	help_panel.visible = not help_panel.visible


func toggle_pause() -> void:
	pause_panel.visible = not pause_panel.visible
	world.paused = pause_panel.visible
	get_tree().paused = pause_panel.visible


func _to_menu() -> void:
	get_tree().paused = false
	Game.stop_coast_sounds()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

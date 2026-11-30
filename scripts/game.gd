extends Node
## Globaler Spielzustand (Autoload "Game"): Glaube, Tageszeit, Vorräte des Dorfes,
## Definitionen, Audio, Modell-Helfer.

signal resources_changed
signal message(text: String)
signal faith_changed

# Glaube: Startwert 70 %, höchste Stufe 100 %
const FAITH_START := 70.0
const FAITH_MAX := 100.0
var faith := FAITH_START
# Gesinnung des Volkes: -100 = reine Furcht, 0 = neutral, +100 = reine Liebe
var alignment := 0.0
var hour := 7.0      # Tageszeit 0–24
var day := 1

const SEA_LEVEL := 0.0

# ---------------------------------------------------------------------------
# Einheiten. Kosten, Zeiten und Werte sind PLATZHALTER – werden später festgelegt.
# "yaw" = Drehung in Grad, damit das Modell entlang +Z (Laufrichtung) schaut.
# ---------------------------------------------------------------------------
const UNITS := {
	"holzfaeller": {
		"name": "Holzfäller", "model": "res://assets/models/units/holzfaeller.glb",
		"height": 2.5, "yaw": 0.0, "speed": 5.2, "hp": 60, "damage": 4,
		"cost": {"nahrung": 50}, "time": 10.0, "can_build": true, "gathers": "holz",
		"desc": "Fällt Bäume und bringt Holz zum Rathaus, Holzlager oder Sägewerk. Kann Gebäude errichten.",
	},
	"goldgraeber": {
		"name": "Goldgräber", "model": "res://assets/models/units/goldgraeber.glb",
		"height": 2.45, "yaw": 0.0, "speed": 5.0, "hp": 60, "damage": 4,
		"cost": {"nahrung": 50}, "time": 10.0, "can_build": true, "gathers": "gold",
		"desc": "Fördert Gold in der Mine und bringt es zum Rathaus. Kann Gebäude errichten.",
	},
	"krieger": {
		"name": "Krieger", "model": "res://assets/models/units/krieger.glb",
		"height": 2.65, "yaw": 0.0, "speed": 4.8, "hp": 140, "damage": 20,
		"cost": {"nahrung": 60, "gold": 20}, "time": 14.0, "can_build": false, "gathers": "",
		"desc": "Verteidigt die Kolonie und greift gegnerische Einheiten an (Gegner folgen in einer späteren Version).",
	},
	"bauer": {
		"name": "Bauer", "model": "res://assets/models/units/goldgraeber.glb",
		"height": 2.45, "yaw": 0.0, "speed": 4.6, "hp": 60, "damage": 4,
		"cost": {}, "time": 1.0, "can_build": true, "gathers": "",
		"desc": "Bestellt die Felder am Gehöft und erntet Nahrung.",
	},
	"kind": {
		"name": "Kind", "model": "res://assets/models/units/kind.glb",
		"height": 1.45, "yaw": 0.0, "speed": 4.2, "hp": 30, "damage": 1,
		"cost": {}, "time": 1.0, "can_build": false, "gathers": "",
		"desc": "Spielt im Dorf und tobt um das Lagerfeuer.",
	},
	"jaeger": {
		"name": "Jäger", "model": "res://assets/models/units/jaeger.glb",
		"height": 2.45, "yaw": 0.0, "speed": 5.0, "hp": 70, "damage": 30, "range": 20.0,
		"cost": {"nahrung": 40, "holz": 20}, "time": 12.0, "can_build": false, "gathers": "", "hunts": true,
		"desc": "Jagt Rehe mit Pfeil und Bogen, holt die Beute und bringt sie zum Rathaus. Jagt danach selbstständig weiter.",
	},
}

# ---------------------------------------------------------------------------
# Gebäude. "fit": Grundfläche (größte Seite) in Metern. Werte = PLATZHALTER.
# ---------------------------------------------------------------------------
const BUILDINGS := {
	"rathaus": {
		"name": "Rathaus", "model": "res://assets/models/village/hof3.glb",
		"fit": 12.5, "radius": 5.8, "yaw": 0.0, "cost": {"holz": 400, "gold": 200}, "time": 60.0,
		"pop": 10, "deposit": ["holz", "gold", "nahrung"], "trains": ["holzfaeller", "goldgraeber", "jaeger"],
		"desc": "Herz der Kolonie. Lager für alle Rohstoffe, bildet Arbeiter aus. +10 Bevölkerung.",
	},
	"fachwerkhaus": {
		"name": "Wohnhaus", "model": "res://assets/models/village/haus.glb",
		"variants": [["res://assets/models/village/haus.glb", 8.0], ["res://assets/models/village/hof4.glb", 9.0]],
		"fit": 7.5, "radius": 3.6, "yaw": 0.0, "cost": {"holz": 60}, "time": 15.0,
		"pop": 5, "desc": "Fachwerk-Wohnhaus. +5 Bevölkerung.",
	},
	"fachwerkhof": {
		"name": "Langhaus", "model": "res://assets/models/village/hof1.glb",
		"fit": 9.5, "radius": 4.4, "yaw": 0.0, "cost": {"holz": 110, "gold": 20}, "time": 22.0,
		"pop": 9, "desc": "Großes Fachwerk-Langhaus. +9 Bevölkerung.",
	},
	"bauernhof": {
		"name": "Bauernhof", "model": "res://assets/models/village/hof2.glb",
		"fit": 14.0, "radius": 6.0, "yaw": 0.0, "cost": {"holz": 90}, "time": 25.0,
		"desc": "Keltisches Gehöft. Die Bauern bestellen hier die Felder.",
	},
	"saegewerk": {
		"name": "Sägewerk", "model": "res://assets/models/buildings/saegewerk.glb",
		"fit": 12.0, "radius": 5.2, "yaw": 0.0, "cost": {"holz": 120, "gold": 30}, "time": 28.0,
		"deposit": ["holz"], "bonus": {"holz": 0.2},
		"desc": "Holzabgabe mit +20 % Ertrag.",
	},
	"holzlager": {
		"name": "Holzlager", "model": "res://assets/models/buildings/holzlager.glb",
		"fit": 10.0, "radius": 4.4, "yaw": 0.0, "cost": {"holz": 50}, "time": 14.0,
		"deposit": ["holz"], "desc": "Abgabestelle für Holz – nah am Wald bauen!",
	},
	"schmiede": {
		"name": "Waffenschmiede", "model": "res://assets/models/buildings/schmiede.glb",
		"fit": 11.0, "radius": 5.0, "yaw": 0.0, "cost": {"holz": 140, "gold": 60}, "time": 32.0,
		"trains": ["krieger"], "desc": "Bildet Krieger aus.",
	},
}
const BUILDING_GAP := 5.0   # Mindestabstand zwischen Gebäuden (Meter)
const BUILD_ORDER := ["fachwerkhaus", "fachwerkhof", "bauernhof", "holzlager", "saegewerk", "schmiede", "rathaus"]

const RES_NAMES := {"holz": "Holz", "gold": "Gold", "nahrung": "Nahrung"}
const RES_COLORS := {"holz": Color(0.72, 0.5, 0.28), "gold": Color(1.0, 0.82, 0.25), "nahrung": Color(0.75, 0.25, 0.22)}
const START_RES := {"holz": 250, "gold": 120, "nahrung": 200}

const MODEL_PATHS := [
	"res://assets/models/units/holzfaeller.glb", "res://assets/models/units/goldgraeber.glb",
	"res://assets/models/units/krieger.glb", "res://assets/models/units/jaeger.glb", "res://assets/models/village/hof3.glb",
	"res://assets/models/village/haus.glb", "res://assets/models/village/hof4.glb", "res://assets/models/village/hof1.glb",
	"res://assets/models/village/hof2.glb", "res://assets/models/village/brunnen.glb", "res://assets/models/village/statue.glb",
	"res://assets/models/units/frau.glb", "res://assets/models/units/frau2.glb", "res://assets/models/units/frau3.glb", "res://assets/models/units/kind.glb", "res://assets/models/units/mann1.glb", "res://assets/models/units/bruder.glb", "res://assets/models/units/kind2.glb",
	"res://assets/models/buildings/saegewerk.glb",
	"res://assets/models/buildings/holzlager.glb", "res://assets/models/buildings/schmiede.glb",
	"res://assets/models/nature/goldmine.glb", "res://assets/models/nature/baeume.glb",
	"res://assets/models/nature/baum_weiss.glb", "res://assets/models/nature/baumstuempfe.glb",
	"res://assets/models/nature/baumstamm.glb", "res://assets/models/nature/beerenstrauch.glb",
	"res://assets/models/nature/farn1.glb", "res://assets/models/nature/farn2.glb",
	"res://assets/models/nature/bach1.glb", "res://assets/models/nature/bach2.glb",
	"res://assets/models/animals/reh.glb", "res://assets/models/animals/frosch.glb",
]

var res := {}
var pop_cap := 0
var cache := {}          # path -> PackedScene (hält geladene Modelle im Speicher)
var _aabb_cache := {}

var music: AudioStreamPlayer
var gulls: AudioStreamPlayer
var gull_timer: Timer


var ui_scale := 1.0
const SAVE_PATH := "user://spielstand.json"
var pending_load := false
const SETTINGS := "user://einstellungen.cfg"
var _shots: Array = []   # Test-Screenshots: --shots=pfad@sekunden,...
var _t := 0.0


func _ready() -> void:
	_setup_input()
	reset()
	_setup_audio()
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		set_ui_scale(cfg.get_value("ui", "scale", 1.0), false)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			for part in a.substr(8).split(","):
				var kv := part.split("@")
				_shots.append([kv[0], float(kv[1])])


func _process(delta: float) -> void:
	if _shots.is_empty():
		return
	_t += delta
	if _t >= _shots[0][1]:
		var shot: Array = _shots.pop_front()
		get_viewport().get_texture().get_image().save_png(shot[0])
		print("SHOT ", shot[0], " fps=", Engine.get_frames_per_second(),
			" prims=", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			" draws=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			" objs=", Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			" vram=", Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0)
		if _shots.is_empty():
			get_tree().quit()


## Skaliert die gesamte Oberfläche (im Pausenmenü einstellbar, wird gespeichert).
func set_ui_scale(v: float, save := true) -> void:
	ui_scale = clampf(snappedf(v, 0.05), 0.6, 1.6)
	get_window().content_scale_factor = ui_scale
	if save:
		var cfg := ConfigFile.new()
		cfg.load(SETTINGS)
		cfg.set_value("ui", "scale", ui_scale)
		cfg.save(SETTINGS)
		notify("UI-Größe: %d %%" % int(ui_scale * 100))


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


## Speichert sofort ein Bildschirmfoto (für Tests / Szenen-Screenshots).
func snap(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("SNAP ", path)


func user_arg(prefix: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return ""


func reset() -> void:
	res = START_RES.duplicate()
	pop_cap = 0
	faith = FAITH_START
	alignment = 0.0
	hour = 7.0
	day = 1
	resources_changed.emit()
	faith_changed.emit()


func add_faith(amount: float) -> void:
	faith = clampf(faith + amount, 0.0, FAITH_MAX)
	faith_changed.emit()


## Verschiebt die Gesinnung: negativ = Richtung Furcht, positiv = Richtung Liebe.
func add_alignment(amount: float) -> void:
	alignment = clampf(alignment + amount, -100.0, 100.0)
	faith_changed.emit()


func alignment_text() -> String:
	if alignment <= -60.0:
		return "Das Volk zittert vor dir"
	if alignment <= -20.0:
		return "Das Volk fürchtet dich"
	if alignment < 20.0:
		return "Das Volk ist unentschlossen"
	if alignment < 60.0:
		return "Das Volk liebt dich"
	return "Das Volk verehrt dich innig"


func fear() -> float:
	return clampf(-alignment / 100.0, 0.0, 1.0)


func love() -> float:
	return clampf(alignment / 100.0, 0.0, 1.0)


# ------------------------------------------------------------------ Ressourcen
func can_afford(cost: Dictionary) -> bool:
	for k in cost:
		if res.get(k, 0) < cost[k]:
			return false
	return true


func pay(cost: Dictionary) -> bool:
	if not can_afford(cost):
		var missing := []
		for k in cost:
			if res.get(k, 0) < cost[k]:
				missing.append("%d %s" % [cost[k] - res.get(k, 0), RES_NAMES[k]])
		notify("Nicht genug Rohstoffe – es fehlen " + ", ".join(missing))
		return false
	for k in cost:
		res[k] -= cost[k]
	resources_changed.emit()
	return true


func refund(cost: Dictionary, factor := 1.0) -> void:
	for k in cost:
		res[k] += int(cost[k] * factor)
	resources_changed.emit()


func add_res(type: String, amount: int) -> void:
	res[type] = res.get(type, 0) + amount
	resources_changed.emit()


func cost_text(cost: Dictionary) -> String:
	var parts := []
	for k in cost:
		parts.append("%d %s" % [cost[k], RES_NAMES[k]])
	return ", ".join(parts)


func notify(text: String) -> void:
	message.emit(text)


# ------------------------------------------------------------------ Modelle
func get_scene(path: String) -> PackedScene:
	if not cache.has(path):
		cache[path] = load(path)
	return cache[path]


## Instanziert ein GLB, normiert es auf eine Zielgröße und stellt es mit der
## Unterseite auf y=0, mittig. fit = "y" (Höhe) oder "xz" (größte Grundseite).
func make_model(path: String, fit: String, size: float, yaw_deg := 0.0, vis_range := 0.0) -> Node3D:
	var inst: Node3D = get_scene(path).instantiate()
	var aabb := _get_aabb(path, inst)
	var dim := aabb.size.y if fit == "y" else maxf(aabb.size.x, aabb.size.z)
	var s := size / maxf(dim, 0.0001)
	var c := aabb.get_center()
	inst.scale = Vector3.ONE * s
	inst.position = Vector3(-c.x * s, -aabb.position.y * s, -c.z * s)
	var yaw_node := Node3D.new()
	yaw_node.name = "Yaw"
	yaw_node.rotation.y = deg_to_rad(yaw_deg)
	yaw_node.add_child(inst)
	var root := Node3D.new()
	root.name = "Model"
	root.add_child(yaw_node)
	root.set_meta("size", aabb.size * s)
	if vis_range > 0.0:
		for mi in _meshes(inst):
			mi.visibility_range_end = vis_range
			mi.visibility_range_end_margin = vis_range * 0.1
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	return root


func model_meshes(n: Node) -> Array:
	return _meshes(n)


func _meshes(n: Node) -> Array:
	var out := []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes(c))
	return out


func _get_aabb(path: String, inst: Node3D) -> AABB:
	if _aabb_cache.has(path):
		return _aabb_cache[path]
	var result := AABB()
	var first := true
	for mi in _meshes(inst):
		if mi.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != null and n != inst:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var box: AABB = xf * mi.mesh.get_aabb()
		if first:
			result = box
			first = false
		else:
			result = result.merge(box)
	_aabb_cache[path] = result
	return result


## Ersetzt die Materialien eines Modells durch den Animations-Shader.
## Gibt die ShaderMaterials zurück (pro Figur eigene Instanzen).
func apply_anim_shader(model: Node, body: int, params := {}) -> Array:
	var mats := []
	var shader: Shader = get_meta("anim_shader") if has_meta("anim_shader") else null
	if shader == null:
		shader = load("res://shaders/character.gdshader")
		set_meta("anim_shader", shader)
	for mi in _meshes(model):
		if mi.mesh == null:
			continue
		var src := mi.mesh.surface_get_material(0) as BaseMaterial3D
		var m := ShaderMaterial.new()
		m.shader = shader
		if src:
			m.set_shader_parameter("albedo_tex", src.albedo_texture)
			if src.roughness_texture:
				m.set_shader_parameter("rough_tex", src.roughness_texture)
		var ab: AABB = mi.mesh.get_aabb()
		m.set_shader_parameter("aabb_min", ab.position)
		m.set_shader_parameter("aabb_size", ab.size)
		m.set_shader_parameter("body", body)
		for k in params:
			m.set_shader_parameter(k, params[k])
		mi.material_override = m
		# Animation verformt das Mesh -> großzügigere Sichtbarkeits-Box
		mi.extra_cull_margin = 0.5
		mats.append(m)
	return mats


## Stammesfarben (Dächer). Spieler = Kirschrot, Gegner bekommen später eigene.
const TRIBE_COLORS := {
	"spieler": Color(0.58, 0.09, 0.11),   # Kirschrot
	"gegner_blau": Color(0.14, 0.26, 0.58),
	"gegner_gruen": Color(0.16, 0.42, 0.2),
}


func apply_building_shader(model: Node, tribe := "spieler", params := {}) -> void:
	var shader: Shader = get_meta("bld_shader") if has_meta("bld_shader") else null
	if shader == null:
		shader = load("res://shaders/building.gdshader")
		set_meta("bld_shader", shader)
	for mi in _meshes(model):
		if mi.mesh == null:
			continue
		var src := mi.mesh.surface_get_material(0) as BaseMaterial3D
		var m := ShaderMaterial.new()
		m.shader = shader
		if src:
			m.set_shader_parameter("albedo_tex", src.albedo_texture)
			if src.roughness_texture:
				m.set_shader_parameter("rough_tex", src.roughness_texture)
		var ab: AABB = mi.mesh.get_aabb()
		m.set_shader_parameter("aabb_min", ab.position)
		m.set_shader_parameter("aabb_size", ab.size)
		m.set_shader_parameter("team_color", TRIBE_COLORS.get(tribe, TRIBE_COLORS["spieler"]))
		for k in params:
			m.set_shader_parameter(k, params[k])
		mi.material_override = m


func set_shadow(n: Node, on: bool) -> void:
	for mi in _meshes(n):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ------------------------------------------------------------------ Audio
func _setup_audio() -> void:
	music = AudioStreamPlayer.new()
	var s: AudioStream = load("res://assets/audio/ambiente_dorf.ogg")
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	music.stream = s
	music.volume_db = -14.0           # leiser Hintergrund-Teppich
	music.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(music)

	gulls = AudioStreamPlayer.new()
	var g: AudioStream = load("res://assets/audio/moewen.ogg")
	if g is AudioStreamOggVorbis:
		(g as AudioStreamOggVorbis).loop = false
	gulls.stream = g
	gulls.volume_db = -6.0
	add_child(gulls)

	gull_timer = Timer.new()
	gull_timer.wait_time = 30.0       # Möwen alle 30 Sekunden
	gull_timer.timeout.connect(func(): gulls.pitch_scale = randf_range(0.94, 1.06); gulls.play())
	add_child(gull_timer)


func start_music() -> void:
	if not music.playing:
		music.play()


func start_coast_sounds() -> void:
	gull_timer.start()
	gulls.play()


func stop_coast_sounds() -> void:
	gull_timer.stop()
	gulls.stop()


# ------------------------------------------------------------------ Eingabe
func _setup_input() -> void:
	var map := {
		"cam_left": [KEY_A, KEY_LEFT],
		"cam_right": [KEY_D, KEY_RIGHT],
		"cam_up": [KEY_W, KEY_UP],
		"cam_down": [KEY_S, KEY_DOWN],
		"cam_rot_left": [KEY_Q],
		"cam_rot_right": [KEY_E],
		"cam_tilt_up": [KEY_R, KEY_PAGEUP],
		"cam_tilt_down": [KEY_F, KEY_PAGEDOWN],
	}
	for action in map:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key in map[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)

extends Control
# game/story/CharacterCreate.gd (plan 6, S4): the character creation screen of a
# new game. A name box, two buttons (Trai / Gái) and a live preview of the child in
# their clothes from home; "Bắt đầu" sends profile_set {name, gender} through the
# service and emits `done(name, gender)` when it was accepted.
#
#   var cc = preload("res://game/story/CharacterCreate.gd").new().setup(game)
#   parent.add_child(cc)
#   var r = await cc.done          # [name, gender]
#
# The preview is a SubViewport with its own little world: one child body built by
# the game's RealismCharacters (child build, hair chosen by the gender: the same
# swap the player model gets), swaying slowly in a soft light. Without
# game.realism (unit tests) there is no preview and everything else works.
# All words are data (assets/data/opening.json, "create"); the rules of a name are
# ProfileActions'.

const ProfileActions = preload("res://game/core/actions/ProfileActions.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const UiKit = preload("res://game/life/UiKit.gd")

signal done(player_name: String, gender: String)

const FONT_NAMES := ["Segoe UI", "Inter", "Roboto", "Noto Sans", "Arial"]
const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.6)
const WARM := Color(0.93, 0.89, 0.8)
const ACCENT := Color(0.3, 0.74, 0.72)
const GLASS := Color(0.05, 0.06, 0.07, 0.86)
const PREVIEW_SIZE := Vector2i(420, 560)
# clothes from home, not the school uniform: a light blue tee and brown shorts
const HOME_OUTFIT := {"shirt": Color(0.62, 0.78, 0.86), "sleeve": 0.3, "pants": Color(0.5, 0.4, 0.28), "pants_len": 0.55, "shoe": Color(0.24, 0.2, 0.17), "scarf": false, "npc": ""}

var game = null

var _name := ""
var _gender := "boy"
var _busy := false
var _texts: Dictionary = {}
var _error := ""

var _edit: LineEdit
var _boy_btn: Button
var _girl_btn: Button
var _start_btn: Button
var _msg: Label
var _count: Label
var _viewport: SubViewport
var _stage: Node3D
var _body: Node3D
var _info: Dictionary = {}
var _t := 0.0
var _fonts := {} # "italic|weight" -> SystemFont: one of each, however often the buttons are restyled
var _cam: Camera3D
var _built := false


func setup(g) -> Node:
	game = g
	name = "CharacterCreate"
	_texts = DataStore.table("opening").get("create", {})
	return self


func _ready() -> void:
	if _texts.is_empty():
		_texts = DataStore.table("opening").get("create", {})
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	_build()
	_refresh()
	_edit.grab_focus.call_deferred()


# ------------------------------------------------------------ public

func gender() -> String:
	return _gender


func name_text() -> String:
	return _name


func set_name_text(t: String) -> void:
	_name = t
	if _edit != null and _edit.text != t:
		_edit.text = t
	_error = ""
	_refresh()


func select_gender(g: String) -> void:
	if not ProfileActions.gender_ok(g):
		return
	_gender = g
	_apply_preview_gender()
	_refresh()


func can_start() -> bool:
	return not _busy and ProfileActions.name_ok(_name) and ProfileActions.gender_ok(_gender)


# Why the name in the box is not usable ("" when it is, or when the box is empty).
func problem() -> String:
	if _name == "":
		return _error
	if ProfileActions.name_ok(_name):
		return _error
	return str(_texts.get("errors", {}).get("bad_name", ""))


# "Bắt đầu": asks the service; true (and `done`) when the profile was accepted.
func confirm() -> bool:
	if not can_start() or game == null:
		return false
	var svc = game.get("service")
	if svc == null:
		return false
	_busy = true
	_refresh()
	var n := ProfileActions.clean_name(_name)
	var r: Dictionary = await svc.request("profile_set", {"name": n, "gender": _gender})
	_busy = false
	if not bool(r.get("ok", false)):
		_error = str(_texts.get("errors", {}).get(str(r.get("error", "")), str(r.get("error", ""))))
		_refresh()
		return false
	_error = ""
	_refresh()
	done.emit(n, _gender)
	return true


func preview_ready() -> bool:
	return not _info.is_empty()


func preview_camera() -> Camera3D:
	return _cam


# ------------------------------------------------------------ build

func _sys_font(italic: bool, weight := 400) -> SystemFont:
	var key := "%s|%d" % [italic, weight]
	if _fonts.has(key):
		return _fonts[key]
	var f := SystemFont.new()
	_fonts[key] = f
	f.font_names = PackedStringArray(FONT_NAMES)
	f.font_weight = weight
	f.font_italic = italic
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return f


func _label(text: String, size: int, colour: Color, italic := false, weight := 400) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_font_override("font", _sys_font(italic, weight))
	l.add_theme_color_override("font_color", colour)
	return l


func _flat(colour: Color, border := Color(0, 0, 0, 0), radius := 10, px := 18, py := 10) -> StyleBoxFlat:
	var s := UiKit.glass(null, radius, colour, px, py)
	if border.a > 0.0:
		s.border_color = border
		s.set_border_width_all(2)
	return s


func _style_button(b: Button, selected: bool) -> void:
	var fill := Color(0.3, 0.74, 0.72, 0.85) if selected else Color(1, 1, 1, 0.08)
	var edge := Color(0.6, 0.95, 0.9, 0.95) if selected else Color(1, 1, 1, 0.22)
	for st in ["normal", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, _flat(fill, edge))
	b.add_theme_stylebox_override("hover", _flat(fill.lightened(0.12), edge))
	b.add_theme_stylebox_override("disabled", _flat(Color(1, 1, 1, 0.05), Color(1, 1, 1, 0.1)))
	b.add_theme_color_override("font_color", INK)
	b.add_theme_color_override("font_hover_color", INK)
	b.add_theme_color_override("font_pressed_color", INK)
	b.add_theme_color_override("font_focus_color", INK)
	b.add_theme_color_override("font_disabled_color", MUTED)
	b.add_theme_font_override("font", _sys_font(false, 600))
	b.add_theme_font_size_override("font_size", 22)


func _build() -> void:
	if _built:
		return
	_built = true
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(centre)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 36)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.add_child(row)

	# left: the preview
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", _flat(Color(0.1, 0.13, 0.16, 0.9), Color(1, 1, 1, 0.14), 18, 6, 6))
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(frame)
	var svc := SubViewportContainer.new()
	svc.custom_minimum_size = Vector2(PREVIEW_SIZE)
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(svc)
	_viewport = SubViewport.new()
	_viewport.size = PREVIEW_SIZE
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(_viewport)
	_build_stage()

	# right: the form
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440, 0)
	panel.add_theme_stylebox_override("panel", _flat(GLASS, Color(1, 1, 1, 0.12), 18, 30, 26))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(col)
	col.add_child(_label(str(_texts.get("title", "")), 30, WARM, true))
	var about := _label(str(_texts.get("about", "")), 15, MUTED)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.custom_minimum_size = Vector2(380, 0)
	col.add_child(about)
	col.add_child(_spacer(6))

	col.add_child(_label(str(_texts.get("name_label", "")), 16, MUTED, false, 600))
	_edit = LineEdit.new()
	_edit.placeholder_text = str(_texts.get("name_hint", ""))
	_edit.max_length = 24
	_edit.custom_minimum_size = Vector2(0, 46)
	_edit.add_theme_font_override("font", _sys_font(false, 500))
	_edit.add_theme_font_size_override("font_size", 24)
	_edit.add_theme_color_override("font_color", INK)
	_edit.add_theme_color_override("font_placeholder_color", Color(1, 1, 1, 0.32))
	_edit.add_theme_color_override("caret_color", ACCENT)
	_edit.add_theme_stylebox_override("normal", _flat(Color(1, 1, 1, 0.07), Color(1, 1, 1, 0.22), 10, 14, 8))
	_edit.add_theme_stylebox_override("focus", _flat(Color(1, 1, 1, 0.1), Color(0.6, 0.95, 0.9, 0.9), 10, 14, 8))
	_edit.text_changed.connect(_on_text_changed)
	_edit.text_submitted.connect(func(_t: String) -> void: confirm())
	col.add_child(_edit)
	var meta := HBoxContainer.new()
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(meta)
	var rule := _label(str(_texts.get("name_rule", "")), 13, MUTED)
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.add_child(rule)
	_count = _label("", 13, MUTED)
	meta.add_child(_count)
	col.add_child(_spacer(4))

	col.add_child(_label(str(_texts.get("gender_label", "")), 16, MUTED, false, 600))
	var genders := HBoxContainer.new()
	genders.add_theme_constant_override("separation", 12)
	genders.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(genders)
	_boy_btn = _gender_button(str(_texts.get("boy", "")), "boy")
	_girl_btn = _gender_button(str(_texts.get("girl", "")), "girl")
	genders.add_child(_boy_btn)
	genders.add_child(_girl_btn)
	col.add_child(_spacer(10))

	_msg = _label("", 15, Color(0.98, 0.62, 0.5))
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.custom_minimum_size = Vector2(380, 40)
	col.add_child(_msg)
	_start_btn = Button.new()
	_start_btn.text = str(_texts.get("start", ""))
	_start_btn.custom_minimum_size = Vector2(0, 54)
	_start_btn.pressed.connect(func() -> void: confirm())
	col.add_child(_start_btn)


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


func _gender_button(text: String, g: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, 50)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void: select_gender(g))
	return b


func _on_text_changed(t: String) -> void:
	_name = t
	_error = ""
	_refresh()


func _refresh() -> void:
	if _edit == null:
		return
	_style_button(_boy_btn, _gender == "boy")
	_style_button(_girl_btn, _gender == "girl")
	_style_button(_start_btn, true)
	_start_btn.disabled = not can_start()
	var shown := _name.strip_edges().length()
	_count.text = "%d/%d" % [shown, ProfileActions.NAME_MAX]
	_count.add_theme_color_override("font_color", Color(0.98, 0.62, 0.5) if shown > ProfileActions.NAME_MAX else MUTED)
	_msg.text = problem()


# ------------------------------------------------------------ the preview world

func _build_stage() -> void:
	var realism = game.get("realism") if game != null else null
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.86)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-32.0, -28.0, 0.0)
	sun.light_energy = 1.7
	sun.light_color = Color(1.0, 0.94, 0.84)
	_viewport.add_child(sun)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-15.0, 150.0, 0.0)
	rim.light_energy = 0.7
	rim.light_color = Color(0.7, 0.85, 1.0)
	rim.shadow_enabled = false
	_viewport.add_child(rim)
	var cam := Camera3D.new()
	_cam = cam
	cam.fov = 27.0
	cam.position = Vector3(0.0, 0.82, 3.5)
	_viewport.add_child(cam)
	cam.look_at_from_position(cam.position, Vector3(0.0, 0.66, 0.0))
	cam.current = true
	_stage = Node3D.new()
	_viewport.add_child(_stage)
	# a soft disc under the feet
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.62
	cyl.bottom_radius = 0.62
	cyl.height = 0.02
	disc.mesh = cyl
	disc.position.y = -0.01
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(0.86, 0.8, 0.68, 0.32)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	disc.material_override = dm
	_stage.add_child(disc)
	if realism == null or realism.get("characters") == null:
		return
	# a bare rig for RealismCharacters.build(): a left leg, and a left arm under a torso
	_body = Node3D.new()
	_body.name = "PreviewChild"
	var leg := Node3D.new()
	leg.name = "PreviewLeg_L"
	leg.position.y = 0.4
	_body.add_child(leg)
	var torso := Node3D.new()
	torso.name = "PreviewTorso"
	_body.add_child(torso)
	var arm := Node3D.new()
	arm.name = "PreviewArm_L"
	torso.add_child(arm)
	_stage.add_child(_body)
	_info = realism.characters.build(_body, true, 0, HOME_OUTFIT.duplicate())
	if _info.is_empty():
		_body.queue_free()
		_body = null
		return
	_apply_preview_gender()


func _apply_preview_gender() -> void:
	if _info.is_empty():
		return
	var realism = game.get("realism") if game != null else null
	if realism == null or realism.get("characters") == null:
		return
	realism.characters.set_child_gender(_info, _gender == "girl")


func _process(delta: float) -> void:
	_t += delta
	if _body != null:
		_body.rotation.y = sin(_t * 0.7) * 0.5

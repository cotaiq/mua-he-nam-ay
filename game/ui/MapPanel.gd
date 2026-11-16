extends Control
# game/ui/MapPanel.gd — the full-screen 2D map (the pin button of the HUD).
# Images and labels are baked by tools/gen_map.py into assets/map/ from the
# game's own data (world.jpg: the 4096 m square at 1 m/px; core.jpg: the village
# valley as rendered from above; map.json: their transforms and the labels), so
# everything sits where it is in 3D: pixel = (world - (x0, z0)) / mpp, north up.
#
# Drag (mouse or one finger) pans, wheel / pinch / the +/- buttons zoom, the
# target button recentres on the child. Labels follow the zoom: region names
# when zoomed out, landmarks in the middle, every named door close in. The
# child's arrow points the way the camera looks; active quests show gold pins.
# A tap (click or one finger, no drag) pins a destination: QuestHud's compass
# then points there, coral, until the child arrives or the pin is tapped away.
# Pauses the game while open; Esc, the pin button or the close button shut it.

signal closed

const HudIcons = preload("res://game/HudIcons.gd")
const Glass = preload("res://game/ui/Glass.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")
const TreasureActions = preload("res://game/core/actions/TreasureActions.gd")
const DATA := "res://assets/map/map.json"
const INK := Color(0.16, 0.13, 0.1)
const PAPER := Color(0.98, 0.96, 0.9)
const GOLD := Color(0.93, 0.76, 0.36)
const WAX := Color("7d2620") # R2-G4's treasure pin: son trên giấy (UI-UX-R2 §5)
const MAX_SCALE := 9.0
const KIND_COLOUR := { # muted map palette
	"region": Color("3a3c40"), "rail": Color("4d5a70"), "bus": Color("2f6cba"),
	"giver": Color("c27a2c"), "shop": Color("3b8f62"), "school": Color("b4882c"),
	"home": Color("cc4f3d"), "cave": Color("74584a"), "waterfall": Color("2d82b4"),
	"landmark": Color("6a58a4"), "place": Color("86683f"), "summit": Color("5c6a50"),
	"sport": Color("3a874b"), "resort": Color("2a878b"), "market": Color("c27a2c"),
	"hamlet": Color("766350"), "quest": Color("c4912a"), "waypoint": Color("ff7f6b"),
}
const GLYPH := {"home": "poi_home", "giver": "poi_giver", "shop": "poi_shop", "market": "poi_shop",
	"bus": "poi_bus", "rail": "poi_rail", "cave": "poi_cave", "summit": "poi_summit", "quest": "poi_quest",
	"school": "poi_school", "waterfall": "poi_water", "waypoint": "locate"}
const RAIL_BTN := 88.0 # glass buttons of the right rail: 88 logical px = 44 dp at the 0.5 touch scale (W1.8)
const RAIL_MARGIN := 22.0
const LEGEND := [["home", "Nhà em"], ["giver", "Nơi nhận việc"], ["shop", "Cửa hàng"], ["bus", "Bến xe buýt"],
	["rail", "Ga tàu"], ["cave", "Hang động"], ["summit", "Đỉnh núi"], ["quest", "Nhiệm vụ"], ["waypoint", "Điểm đến"]]
const TAP_MOVE := 14.0 # px: under this a press-release is a tap (place), over it a drag (pan)
const TAP_MS := 600 # ms: a tap can't be a long press either
const TAP_TOUCH_MOVE := 26.0 # px: the finger wobbles more than the mouse
const SNAP_PX := 30.0 # px: a tap this near a named place pins that place

var game
var hud
var world_tex: Texture2D
var core_tex: Texture2D
var world_tf := {}
var core_tf := {}
var labels: Array = []
var scale_px := 1.0 # screen px per world metre
var centre := Vector2.ZERO # world (x, z) at the middle of the view
var view: Control
var core_rect: TextureRect
var marks: Control # labels, quest pins, the child's arrow, the scale bar (over the images)
var zoom_label: Label
var legend_box: PanelContainer
var scale_box: Panel
var font: Font
var title_font: Font
var _drag := -99 # -1 mouse, >= 0 touch index
var _touches := {} # index -> position (pinch)
var _pinch_d := 0.0
var _was_paused := false
var _press_moved := 0.0 # px the pointer travelled since the press (tap vs drag)
var _press_ms := 0 # Time.get_ticks_msec() at the press
var _press_idx := -1 # touch index the press began on (-1 = mouse)
var _press_multi := false # a second finger joined: never a tap
var treasure := false # R2-G4: opened from the Sổ căn cứ — draws the unopened treasure pins


func open(g, h) -> void:
	game = g
	hud = h
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_load()
	_build()
	_was_paused = get_tree().paused
	get_tree().paused = true
	await get_tree().process_frame
	locate()


func close() -> void:
	get_tree().paused = _was_paused
	closed.emit()
	queue_free()


func _load() -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string(DATA))
	if data is Dictionary:
		world_tf = data.get("world", {})
		core_tf = data.get("core", {})
		labels = data.get("labels", [])
	world_tex = load("res://assets/map/world.jpg")
	core_tex = load("res://assets/map/core.jpg")
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Segoe UI", "Inter", "Roboto", "Noto Sans", "Arial"])
	sf.font_weight = 600
	font = sf
	title_font = load("res://ui/fonts/Baloo2.ttf")


# --- layout -----------------------------------------------------------------

func _build() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.38, 0.63, 0.77) # the open sea round the map square
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	view = Control.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.clip_contents = true
	view.draw.connect(_draw_world)
	add_child(view)
	# the village valley in full detail, its square edge faded into the world image
	core_rect = TextureRect.new()
	core_rect.texture = core_tex
	core_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	core_rect.stretch_mode = TextureRect.STRETCH_SCALE
	core_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	core_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;
uniform float feather = 0.06;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float e = min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y));
	COLOR = vec4(c.rgb, c.a * smoothstep(0.0, feather, e) * COLOR.a);
}
"
	var mat := ShaderMaterial.new()
	mat.shader = sh
	core_rect.material = mat
	view.add_child(core_rect)
	marks = Control.new()
	marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marks.draw.connect(_draw_marks)
	marks.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	view.add_child(marks)
	# title (top-left)
	var title := Label.new()
	title.text = "BẢN ĐỒ"
	title.add_theme_font_override("font", title_font)
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color.WHITE)
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("outline_size", 8)
	title.position = Vector2(22, 12)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)
	# right rail (glass, clear of the screen edge): close; then a +/- pill, locate, legend
	var rail := VBoxContainer.new()
	rail.anchor_left = 1.0
	rail.anchor_right = 1.0
	rail.offset_left = -(RAIL_MARGIN + RAIL_BTN)
	rail.offset_right = -RAIL_MARGIN
	rail.offset_top = RAIL_MARGIN
	rail.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	rail.add_theme_constant_override("separation", 10)
	add_child(rail)
	var r := RAIL_BTN * 0.5
	var full := [r, r, r, r]
	_rail_button(rail, "close", "Đóng bản đồ", full, close)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	rail.add_child(gap)
	var pill := VBoxContainer.new()
	pill.add_theme_constant_override("separation", 0)
	rail.add_child(pill)
	_rail_button(pill, "plus", "Phóng to", [r, r, 0, 0], func(): _zoom_at(1.5, size * 0.5))
	_rail_button(pill, "minus", "Thu nhỏ", [0, 0, r, r], func(): _zoom_at(1.0 / 1.5, size * 0.5))
	_rail_button(rail, "locate", "Về vị trí của em", full, locate)
	_rail_button(rail, "layers", "Chú giải", full, func(): legend_box.visible = not legend_box.visible)
	zoom_label = Label.new()
	zoom_label.add_theme_font_size_override("font_size", 11)
	zoom_label.add_theme_color_override("font_color", Color(1, 1, 1, 0.85))
	zoom_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.45))
	zoom_label.add_theme_constant_override("outline_size", 4)
	zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rail.add_child(zoom_label)
	_build_legend()
	_build_scale_bar()
	var hint := Label.new()
	hint.text = "Chạm bản đồ để đặt điểm đến · chạm lại ghim để xoá"
	hint.add_theme_font_override("font", font)
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.75))
	hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
	hint.add_theme_constant_override("outline_size", 5)
	hint.anchor_left = 0.5
	hint.anchor_right = 0.5
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.offset_top = -RAIL_MARGIN - 26.0
	hint.offset_bottom = -RAIL_MARGIN
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)
	resized.connect(func():
		_clamp()
		view.queue_redraw())


func _rail_button(parent: Control, icon: String, hint: String, radius: Array, action: Callable) -> Button:
	var b := Glass.button(HudIcons.tex(icon, 20), RAIL_BTN, radius, hint)
	b.add_theme_constant_override("icon_max_width", 18)
	b.pressed.connect(func():
		if game != null and game.get("audio") != null:
			game.audio.play_sfx("ui_click")
		action.call())
	parent.add_child(b)
	return b


func _build_legend() -> void:
	legend_box = PanelContainer.new()
	legend_box.anchor_top = 1.0
	legend_box.anchor_bottom = 1.0
	legend_box.offset_left = RAIL_MARGIN
	legend_box.offset_bottom = -RAIL_MARGIN
	legend_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var sb := Glass.style([12, 12, 12, 12])
	sb.content_margin_left = 12
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	legend_box.add_theme_stylebox_override("panel", sb)
	legend_box.material = Glass.material()
	add_child(legend_box)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	legend_box.add_child(col)
	var head := Label.new()
	head.text = "CHÚ GIẢI"
	head.add_theme_font_override("font", font)
	head.add_theme_font_size_override("font_size", 10)
	head.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	col.add_child(head)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 5)
	col.add_child(grid)
	for item in LEGEND:
		var kind: String = item[0]
		grid.add_child(_legend_row(item[1], func(ci: Control): _marker(ci, Vector2(9, 9), kind, 1.0, 0.85)))
	grid.add_child(_legend_row("Đường lớn · đường ray", func(ci: Control):
		ci.draw_line(Vector2(1, 9), Vector2(17, 9), Color(0.5, 0.46, 0.4), 5.0)
		ci.draw_line(Vector2(1, 9), Vector2(17, 9), Color.WHITE, 2.6)))


func _legend_row(text: String, paint: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var sw := Control.new()
	sw.custom_minimum_size = Vector2(18, 18)
	sw.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sw.draw.connect(func(): paint.call(sw))
	row.add_child(sw)
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color(1, 1, 1, 0.92))
	row.add_child(l)
	return row


# The scale bar sits on its own small glass plate in the bottom-right corner.
func _build_scale_bar() -> void:
	scale_box = Panel.new()
	scale_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scale_box.add_theme_stylebox_override("panel", Glass.style([9, 9, 9, 9]))
	scale_box.material = Glass.material()
	add_child(scale_box)
	var bar := Control.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bar.draw.connect(func(): _draw_scale_bar(bar))
	scale_box.add_child(bar)


# --- transform ----------------------------------------------------------------

func world_to_screen(p: Vector2) -> Vector2:
	return size * 0.5 + (p - centre) * scale_px


func screen_to_world(s: Vector2) -> Vector2:
	return centre + (s - size * 0.5) / scale_px


func _player_xz() -> Vector2:
	if game != null and game.get("player") != null and is_instance_valid(game.player):
		var p: Vector3 = game.player.global_position
		return Vector2(p.x, p.z)
	return Vector2.ZERO


func locate() -> void:
	centre = _player_xz()
	if scale_px < 1.8:
		scale_px = 1.8
	_clamp()
	view.queue_redraw()


func _zoom_at(f: float, at: Vector2) -> void:
	var before := screen_to_world(at)
	scale_px = clampf(scale_px * f, _min_scale(), MAX_SCALE)
	centre = before - (at - size * 0.5) / scale_px
	_clamp()
	view.queue_redraw()


# Fully zoomed out the world square covers the whole screen (no empty sea round
# it); the map only zooms in from there.
func _min_scale() -> float:
	if world_tf.is_empty() or size.x <= 0.0:
		return 0.1
	return maxf(size.x, size.y) / (float(world_tf.mpp) * float(world_tf.size))


# Keep the view inside the world square: its edge never comes onto the screen.
func _clamp() -> void:
	if world_tf.is_empty():
		return
	scale_px = maxf(scale_px, _min_scale())
	var x0 := float(world_tf.x0)
	var z0 := float(world_tf.z0)
	var span := float(world_tf.mpp) * float(world_tf.size)
	var half := size * 0.5 / scale_px
	centre.x = clampf(centre.x, x0 + half.x, x0 + span - half.x) if half.x * 2.0 < span else x0 + span * 0.5
	centre.y = clampf(centre.y, z0 + half.y, z0 + span - half.y) if half.y * 2.0 < span else z0 + span * 0.5


# --- input --------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom_at(1.18, mb.position)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom_at(1.0 / 1.18, mb.position)
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.device != InputEvent.DEVICE_ID_EMULATION:
			if mb.pressed:
				_drag = -1
				_press_idx = -1
				_press_moved = 0.0
				_press_ms = Time.get_ticks_msec()
			else:
				_drag = -99
				if _press_moved < TAP_MOVE and Time.get_ticks_msec() - _press_ms < TAP_MS:
					_tap(mb.position)
		accept_event()
	elif event is InputEventMouseMotion and _drag == -1 and event.device != InputEvent.DEVICE_ID_EMULATION:
		var mm := event as InputEventMouseMotion
		_press_moved += mm.relative.length()
		centre -= mm.relative / scale_px
		_clamp()
		view.queue_redraw()
		accept_event()
	elif event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_touches[t.index] = t.position
			if _touches.size() == 1:
				_press_idx = t.index
				_press_moved = 0.0
				_press_ms = Time.get_ticks_msec()
				_press_multi = false
			else:
				_press_multi = true
		else:
			_touches.erase(t.index)
			if t.index == _press_idx and not _press_multi \
					and _press_moved < TAP_TOUCH_MOVE and Time.get_ticks_msec() - _press_ms < TAP_MS:
				_tap(t.position)
		_pinch_d = _pinch_distance()
		accept_event()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if _touches.size() >= 2:
			_touches[d.index] = d.position
			var nd := _pinch_distance()
			if _pinch_d > 1.0 and nd > 1.0:
				var ks: Array = _touches.keys()
				_zoom_at(nd / _pinch_d, ((_touches[ks[0]] as Vector2) + (_touches[ks[1]] as Vector2)) * 0.5)
			_pinch_d = nd
		else:
			_touches[d.index] = d.position
			_press_moved += d.relative.length()
			centre -= d.relative / scale_px
			_clamp()
			view.queue_redraw()
		accept_event()
	elif event is InputEventMagnifyGesture:
		_zoom_at((event as InputEventMagnifyGesture).factor, (event as InputEventMagnifyGesture).position)
		accept_event()


func _pinch_distance() -> float:
	if _touches.size() < 2:
		return 0.0
	var ks: Array = _touches.keys()
	return (_touches[ks[0]] as Vector2).distance_to(_touches[ks[1]])


# A tap (click or one-finger, no drag) on the map sets the compass destination.
# Tapping the pin clears it; a tap near a named place pins that place and its
# name; anywhere else is just "Điểm đến". The compass (QuestHud.waypoint)
# points there, coral, until the child arrives.
func _tap(sp: Vector2) -> void:
	# R2-G4: a treasure pin answers with its area's name and nothing else —
	# no waypoint, no reward hint (UI-UX-R2 §5: "Kho báu · <vùng>").
	if treasure:
		for s in _treasure_pins():
			if _treasure_spot_screen(s).distance_to(sp) <= 44.0: # the 88 px touch ring round a 14 px pin
				_note("Kho báu · " + str(s.get("area", "")))
				return
	var qh = hud.get("quest_hud") if hud != null else null
	if qh == null or not qh.has_method("set_waypoint"):
		return
	var wp: Dictionary = qh.get("waypoint") if qh.get("waypoint") is Dictionary else {}
	if not wp.is_empty():
		var mp := world_to_screen(Vector2(wp.pos.x, wp.pos.z))
		if mp.distance_to(sp) <= SNAP_PX:
			qh.clear_waypoint()
			_note("Đã xoá điểm đến")
			return
	var w := screen_to_world(sp)
	var best := ""
	var best_d := SNAP_PX
	for l: Dictionary in labels:
		var lp := world_to_screen(Vector2(float(l.x), float(l.z)))
		var d := lp.distance_to(sp)
		if d < best_d:
			best_d = d
			best = str(l.get("name", ""))
			w = Vector2(float(l.x), float(l.z))
	qh.set_waypoint(Vector3(w.x, 0.0, w.y), best if best != "" else "Điểm đến")
	_note("Đặt điểm đến: " + (best if best != "" else "nơi đã chọn"))


func _note(text: String) -> void:
	if game != null:
		if game.get("audio") != null:
			game.audio.play_sfx("ui_click")
		if game.has_method("_toast"):
			game._toast(text)
	view.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	zoom_label.text = ""
	view.queue_redraw() # the child's arrow and the quest pins move


# --- drawing ------------------------------------------------------------------

func _draw_image(tex: Texture2D, tf: Dictionary, alpha: float) -> void:
	if tex == null or tf.is_empty() or alpha <= 0.0:
		return
	var span := float(tf.mpp) * float(tf.size)
	var a := world_to_screen(Vector2(float(tf.x0), float(tf.z0)))
	var b := world_to_screen(Vector2(float(tf.x0) + span, float(tf.z0) + span))
	view.draw_texture_rect(tex, Rect2(a, b - a), false, Color(1, 1, 1, alpha))


func _draw_world() -> void:
	view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_draw_image(world_tex, world_tf, 1.0)
	# the village valley in full detail once zoomed past the world image's 1 m/px
	if not core_tf.is_empty():
		var span := float(core_tf.mpp) * float(core_tf.size)
		var a := world_to_screen(Vector2(float(core_tf.x0), float(core_tf.z0)))
		var b := world_to_screen(Vector2(float(core_tf.x0) + span, float(core_tf.z0) + span))
		core_rect.position = a
		core_rect.size = b - a
		core_rect.modulate.a = clampf((scale_px - 0.8) / 0.5, 0.0, 1.0)
		core_rect.visible = core_rect.modulate.a > 0.0
	marks.queue_redraw()


func _draw_marks() -> void:
	_draw_labels()
	_draw_quests()
	_draw_treasure()
	_draw_waypoint()
	_draw_player()
	_place_scale_box()


# A round-number scale bar (10 m .. 1 km) on its glass plate, bottom-right.
func _scale_metres() -> float:
	var metres := 10.0
	for m in [10.0, 20.0, 50.0, 100.0, 200.0, 500.0, 1000.0]:
		if m * scale_px <= 120.0:
			metres = m
	return metres


func _place_scale_box() -> void:
	if scale_box == null:
		return
	var box := Vector2(_scale_metres() * scale_px + 28.0, 34.0)
	scale_box.position = size - Vector2(RAIL_MARGIN, RAIL_MARGIN) - box
	scale_box.size = box
	scale_box.get_child(0).queue_redraw()


func _draw_scale_bar(ci: Control) -> void:
	var metres := _scale_metres()
	var w := metres * scale_px
	var at := Vector2(14.0, 25.0)
	var text := ("%d m" % int(metres)) if metres < 1000.0 else "1 km"
	ci.draw_polyline(PackedVector2Array([at + Vector2(0, -5), at, at + Vector2(w, 0), at + Vector2(w, -5)]), Color(1, 1, 1, 0.92), 1.6, true)
	var fs := 11
	var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	ci.draw_string(font, at + Vector2(w * 0.5 - tw * 0.5, -8), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.92))


func _tier_alpha(tier: int) -> float:
	match tier:
		0:
			return 1.0 - clampf((scale_px - 1.2) / 1.0, 0.0, 1.0)
		1:
			return clampf((scale_px - 0.35) / 0.25, 0.0, 1.0)
		_:
			return clampf((scale_px - 1.25) / 0.45, 0.0, 1.0)


func _draw_labels() -> void:
	var placed: Array[Rect2] = []
	# regions first (big, spaced caps), then landmarks, then the rest; a label never
	# overlaps one already drawn
	for tier in [0, 1, 2]:
		var a := _tier_alpha(tier)
		if a <= 0.02:
			continue
		for l: Dictionary in labels:
			if int(l.get("tier", 2)) != tier:
				continue
			var p := world_to_screen(Vector2(float(l.x), float(l.z)))
			if p.x < -100 or p.y < -40 or p.x > size.x + 100 or p.y > size.y + 40:
				continue
			var kind := String(l.get("kind", ""))
			var text := String(l.get("name", ""))
			if tier == 0:
				var fs := 26
				var w := title_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				var r := Rect2(p - Vector2(w * 0.5, fs * 0.8), Vector2(w, fs))
				if _hits(r, placed):
					continue
				placed.append(r)
				marks.draw_string_outline(title_font, Vector2(p.x - w * 0.5, p.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 8, Color(1, 1, 1, 0.75 * a))
				marks.draw_string(title_font, Vector2(p.x - w * 0.5, p.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.2, 0.18, 0.15, a))
				continue
			var fs2 := 15 if tier == 1 else 13
			var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2).x
			var rect := Rect2(p + Vector2(12, -fs2 * 0.75), Vector2(tw + 6, fs2 + 2))
			if _hits(rect, placed):
				_marker(marks, p, kind, a * 0.9) # the pin still shows
				continue
			placed.append(rect)
			_marker(marks, p, kind, a)
			marks.draw_string_outline(font, p + Vector2(14, fs2 * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, 6, Color(1, 1, 1, 0.9 * a))
			marks.draw_string(font, p + Vector2(14, fs2 * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs2, Color(INK, a))


func _hits(r: Rect2, placed: Array[Rect2]) -> bool:
	for q in placed:
		if q.intersects(r):
			return true
	return false


# A place badge (map style): a rounded square in the kind's colour with a
# lighter hairline, a soft shadow and a white line glyph.
func _marker(ci: CanvasItem, p: Vector2, kind: String, a: float, k := 1.0) -> void:
	var c: Color = KIND_COLOUR.get(kind, Color(0.42, 0.42, 0.44))
	var half := (9.0 if kind != "home" else 10.5) * k
	var rect := Rect2(p - Vector2(half, half), Vector2(half, half) * 2.0)
	var sb := StyleBoxFlat.new()
	sb.anti_aliasing = true
	sb.set_corner_radius_all(int(round(half * 0.55)))
	sb.bg_color = Color(0, 0, 0, 0.22 * a)
	sb.draw(ci.get_canvas_item(), Rect2(rect.position + Vector2(0, 1.5), rect.size).grow(0.5))
	sb.bg_color = Color(c, a)
	sb.border_color = Color(c.lightened(0.45), 0.9 * a)
	sb.set_border_width_all(1)
	sb.draw(ci.get_canvas_item(), rect)
	var g := half * 1.25
	ci.draw_texture_rect(HudIcons.tex(GLYPH.get(kind, "poi_dot"), int(ceil(g))), Rect2(p - Vector2(g, g) * 0.5, Vector2(g, g)), false, Color(1, 1, 1, a))


func _draw_quests() -> void:
	var qt = game.get("quest_tracker") if game != null else null
	if qt == null:
		return
	for st: Dictionary in qt.active_steps():
		var pos: Vector3 = st.get("pos", Vector3.INF)
		if not pos.is_finite():
			continue
		var p := world_to_screen(Vector2(pos.x, pos.z))
		var bob := sin(Time.get_ticks_msec() * 0.005) * 2.0
		marks.draw_circle(p, 14.0 + bob, Color(GOLD, 0.25), true, -1.0, true)
		_marker(marks, p, "quest", 1.0)
		var t := String(st.get("title", ""))
		if t != "" and scale_px >= 0.8:
			marks.draw_string_outline(font, p + Vector2(12, -10), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 6, Color(0.1, 0.07, 0.02, 0.85))
			marks.draw_string(font, p + Vector2(12, -10), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, GOLD)


# --- R2-G4: the treasure pins (US-14) ---------------------------------------
# The pins ARE base.json's treasure_spots (no second map, no pin factory in
# the UI); only the chests the state has NOT opened stay on the paper
# (AC-14.2), re-read every frame so a chest opened behind the map drops its
# pin at once. An opened pin disappears entirely — never muted.

func _treasure_pins() -> Array:
	var svc = game.get("service") if game != null else null
	if svc == null:
		return []
	var opened: Array = TreasureActions.opened_from_state(svc)
	return BaseRules.unopened_spots(BaseRules.treasure_spots(), opened)


func _treasure_spot_screen(s: Dictionary) -> Vector2:
	return world_to_screen(Vector2(float(s.get("x", 0.0)), float(s.get("z", 0.0))))


func _draw_treasure() -> void:
	if not treasure:
		return
	for s in _treasure_pins():
		var p := _treasure_spot_screen(s)
		var bob := sin(Time.get_ticks_msec() * 0.004) * 1.5
		marks.draw_circle(p, 10.0, Color(WAX, 0.28), true, -1.0, true) # vòng mực 20 px
		marks.draw_circle(p + Vector2(0.0, bob), 7.0, WAX, true, -1.0, true) # chấm son 14 px


# The chosen destination: a coral badge, a soft pulse and its name, so it reads
# through the labels. The dashed line back to the child only shows while both
# ends are on screen (it is a hint, not a path).
func _draw_waypoint() -> void:
	var qh = hud.get("quest_hud") if hud != null else null
	if qh == null:
		return
	var wp: Dictionary = qh.get("waypoint") if qh.get("waypoint") is Dictionary else {}
	if wp.is_empty():
		return
	var c := Color(1.0, 0.5, 0.42) # QuestHud.WAYPOINT_ACCENT
	var p := world_to_screen(Vector2(wp.pos.x, wp.pos.z))
	var me := world_to_screen(_player_xz())
	if Rect2(Vector2.ZERO, size).grow(60.0).has_point(me) and me.distance_to(p) > 60.0:
		marks.draw_polyline(PackedVector2Array([me, p]), Color(c, 0.35), 2.0, true)
		for t in [0.33, 0.66]:
			marks.draw_circle(me.lerp(p, t), 3.0, Color(c, 0.55), true, -1.0, true)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.005)
	marks.draw_circle(p, 16.0 + pulse * 6.0, Color(c, 0.26), true, -1.0, true)
	_marker(marks, p, "waypoint", 1.0)
	var t2 := String(wp.get("name", ""))
	if t2 != "":
		marks.draw_string_outline(font, p + Vector2(14, 5), t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 6, Color(1, 1, 1, 0.92))
		marks.draw_string(font, p + Vector2(14, 5), t2, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.35, 0.09, 0.05))


func _draw_player() -> void:
	var p := world_to_screen(_player_xz())
	var fwd := Vector2(0, -1)
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var f := -cam.global_transform.basis.z
		var v := Vector2(f.x, f.z)
		if v.length() > 0.01:
			fwd = v.normalized()
	var side := Vector2(-fwd.y, fwd.x)
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.004)
	marks.draw_circle(p, 18.0 + pulse * 6.0, Color(0.25, 0.6, 1.0, 0.18), true, -1.0, true)
	var tip := p + fwd * 13.0
	var pts := PackedVector2Array([tip, p - fwd * 8.0 + side * 9.0, p - fwd * 4.0, p - fwd * 8.0 - side * 9.0])
	var shadow := PackedVector2Array()
	for q in pts:
		shadow.append(q + Vector2(0, 2))
	marks.draw_colored_polygon(shadow, Color(0, 0, 0, 0.35))
	marks.draw_colored_polygon(pts, Color(0.2, 0.55, 1.0))
	pts.append(tip)
	marks.draw_polyline(pts, Color.WHITE, 2.0, true)

extends CanvasLayer
# RPG HUD in a 1280 x 720 logical canvas: player vitals top-left,
# utility icons and live quest cards top-right, movement stick bottom-left,
# system feed bottom-centre, radial skills and movement actions bottom-right.
# Corner anchors preserve the layout with the project's canvas_items stretch.

const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.62)
const GLASS := Color(0.035, 0.045, 0.045, 0.46)
const GLASS_HOVER := Color(0.08, 0.1, 0.1, 0.62)
const EDGE := Color(1, 1, 1, 0.14)
const ACCENT := Color(0.93, 0.8, 0.55)
const PANEL_BG := Color(0.025, 0.03, 0.03, 0.58)
const PANEL_EDGE := Color(1, 1, 1, 0.11)
const MenuTheme = preload("res://game/menu/RpgMenuTheme.gd")
const MenuFrame = preload("res://game/menu/RpgMenuFrame.gd")
const Tools = preload("res://game/life/Tools.gd")
const RadialLayout = preload("res://game/HudRadialLayout.gd")
const HudIcons = preload("res://game/HudIcons.gd")
const HudArt = preload("res://game/ui/HudArt.gd")
# colours measured on the reference picture (artifacts/ui/hud_ref.png)
const BAR_COLOUR := Color(0.055, 0.19, 0.23, 0.72) # the bottom bar
const PILL_COLOUR := Color(0.02, 0.18, 0.27, 0.55) # the coin + heart pill
const JOY_SIZE := 125.55 # the stick's box: 164 reference px at HudArt.K (W1.8c)
const TOUCH_EDGE := 96.0 # W1.8c (AC-03B.4): 48 dp at the 0.5 canvas scale
const PAD := 14 # top clusters' distance from the screen corner
const GAP := 96 # bottom clusters' distance from the edges: AC-03B.4's 48 dp at the 0.5 canvas scale — the same air the joystick keeps (W1.8d2)
# UI-HUD-CORNER §2 (R1, 15/11): the Jump / E pair left the corner mouth and
# became a column beside the disc cluster's left edge — absolute canvas px.
# 88 px each (44 dp), ACTION_STEP apart, both ≥ 96 px off the right and bottom
# edges; the cluster is anchored bottom-right so the offsets are the canvas
# coordinates negated.
const PAIR_X := 740.0 # the pair's column: 740..828
const PAIR_Y := 432.0 # the Jump button's top (E starts at PAIR_Y + ACTION_STEP)
const ACTION_STEP := 104.0
const PANEL_H := 48 # location panel height = status panel height
const STICK := 128
const SETTINGS := "user://settings.cfg"

var game: Node3D
var toast_label: Label
var prompt_label: Label
var clock_label: Label
var quest_hud # game/quest/QuestHud.gd: the pinned-quest line and its compass
var journal # game/quest/JournalPanel.gd while the Sổ tay is open, else null
var bag_page
var coin_count: Label
var fruit_count: Label # the heart counter: fruit picked (game.fruit_taken)
var overlay: ColorRect
var tabs: TabContainer
var menu_title: Label
var menu_profile: Label
var menu_values: Array[Array] = []
var resume_button: Button
var night_toggle: CheckButton
var zoom: HSlider
var volume_sliders := {} # "master"/"music"/"sfx"/"ambience" -> HSlider
var clock_mode: OptionButton
var root: Control
var tick := 0.0
var menu_buttons: Array[Button] = []
var quit_dialog: ConfirmationDialog
var toast_panel: PanelContainer
var time_icon: Button
var combat_hud
var skill_panel
var location_panel: PanelContainer
var status_panel: Control
var top_buttons: Control
var counters: Control
var book_dot: Control
var joystick
var action_cluster: Control
var run_button
var dodge_button
var jump_button
var interact_button # the E button: the interaction key's only touch path
var map_button: Button
var map_panel # game/ui/MapPanel.gd while the map is open, else null
var album # game/ui/AlbumPanel.gd while the Sổ lưu niệm is open, else null
var album_button: Button
var base # game/ui/BasePanel.gd while the Sổ căn cứ is open, else null (R2-G3)
var _night_icon := -1
var hud_text := false # _label(): the reference HUD's text style (set while the HUD is built)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_bind_ctrl_dodge()
	root = Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Segoe UI", "Inter", "Roboto", "Noto Sans", "Helvetica Neue", "Arial"])
	font.font_weight = 400
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	theme.default_font = font
	theme.default_font_size = 16
	theme.set_color("font_color", "Label", INK)
	for type in ["CheckButton", "OptionButton"]:
		for state in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
			theme.set_color(state, type, INK)
	theme.set_stylebox("normal", "OptionButton", _glass(8, GLASS))
	theme.set_stylebox("hover", "OptionButton", _glass(8, GLASS_HOVER))
	theme.set_stylebox("pressed", "OptionButton", _glass(8, GLASS_HOVER))
	theme.set_stylebox("focus", "OptionButton", StyleBoxEmpty.new())
	theme.set_stylebox("panel", "PopupMenu", _glass(8, Color(0.05, 0.06, 0.06, 0.94)))
	theme.set_color("font_color", "PopupMenu", INK)
	theme.set_stylebox("panel", "TooltipPanel", _panel_style(6, Color(0.03, 0.035, 0.035, 0.92), 8, 4))
	theme.set_color("font_color", "TooltipLabel", INK)
	theme.set_font_size("font_size", "TooltipLabel", 13)
	root.theme = theme

	hud_text = true
	_build_top_left()
	_build_top_right()
	_build_centre_feed()
	_build_stick_and_actions()
	hud_text = false
	_build_menu()


# Ctrl is the brief's Dodge key: alias it onto act_dive (the roll / "Lướt",
# also C) at runtime without touching C or project.godot.
func _bind_ctrl_dodge() -> void:
	if not InputMap.has_action("act_dive"):
		return
	for e in InputMap.action_get_events("act_dive"):
		if e is InputEventKey and (e.physical_keycode == KEY_CTRL or e.keycode == KEY_CTRL):
			return
	var ctrl := InputEventKey.new()
	ctrl.physical_keycode = KEY_CTRL
	InputMap.action_add_event("act_dive", ctrl)


# --- top-left: location/time | status, the quest line below ---

func _build_top_left() -> void:
	# the status block's box (CombatHUD fills it: swords, level badge, title, bars)
	status_panel = Control.new()
	status_panel.name = "Status"
	status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudArt.place_rect(status_panel, Rect2(Vector2(10, 10), HudArt.ref(Vector2(452, 120)) - Vector2(10, 10)), "tl")
	root.add_child(status_panel)
	# Day/night toggle above the joystick: the sun of the picture (the moon at night).
	time_icon = HudArt.button("sun", "Ngày / đêm")
	time_icon.pressed.connect(func(): game._set_time(not game.night))
	root.add_child(time_icon)
	quest_hud = preload("res://game/quest/QuestHud.gd").new().setup(game, self)
	root.add_child(quest_hud)
	quest_hud.updated.connect(func(): if book_dot != null: book_dot.visible = true)
	# the left rail of the picture: trophy, people, map pin
	_art_button(root, "trophy", "Thành tích · Sổ tay", open_journal)
	_art_button(root, "people", "Thông tin nhân vật", func(): open_menu(0))
	map_button = _art_button(root, "pin", "Bản đồ", _toggle_map)
	# W1.12: the Sổ lưu niệm (Album), under the map pin in the left rail
	album_button = _icon_button(root, "book-open", "Sổ lưu niệm · Album", open_album)
	HudArt.place_rect(album_button, Rect2(Vector2(17.0, 338.0), Vector2(46.0, 46.0)), "tl")



# --- top-right: the five cream buttons, the coin + heart pill ---

func _build_top_right() -> void:
	# the box hangs from the top-right corner (top 0, right edge = the screen's)
	# so the pieces inside keep their HudArt places
	var column := Control.new()
	column.name = "TopRight"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var x0: float = HudArt.ref(1276.0)
	HudArt.place_rect(column, Rect2(x0, 0, HudArt.W - x0, HudArt.ref(140.0)), "tr")
	root.add_child(column)
	top_buttons = Control.new()
	top_buttons.name = "Buttons"
	top_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_buttons.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_child(top_buttons)
	_art_button(top_buttons, "gift", "Phần thưởng · Sổ tay", open_journal)
	_art_button(top_buttons, "shop", "Vật phẩm · Túi đồ", func(): open_menu(1))
	_art_button(top_buttons, "bag", "Túi đồ", func(): open_menu(1))
	var bell := _art_button(top_buttons, "bell", "Thông báo nhiệm vụ", open_journal)
	_art_button(top_buttons, "menu", "Menu", func(): open_menu(2))
	counters = Control.new()
	counters.name = "Resources"
	counters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	counters.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_child(counters)
	# the pill (reference px 1433..1672 x 95..134), fading out over its right end
	var pill := Control.new()
	pill.name = "Pill"
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudArt.place_rect(pill, Rect2(HudArt.ref(Vector2(1433.0, 95.0)), HudArt.ref(Vector2(1672.0 - 1433.0, 39.0))), "tr")
	pill.draw.connect(func(): _draw_fade_pill(pill, PILL_COLOUR, HudArt.ref(30.0)))
	counters.add_child(pill)
	var div := Control.new()
	div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudArt.place_rect(div, Rect2(HudArt.ref(Vector2(1546.0, 104.0)), HudArt.ref(Vector2(2.0, 22.0))), "tr")
	div.draw.connect(func():
		var h := div.size.y
		div.draw_line(Vector2(0.4, 0), Vector2(0.4, h), Color(1, 1, 1, 0.2), 0.8)
		div.draw_line(Vector2(1.2, 0), Vector2(1.2, h), Color(1, 1, 1, 0.5), 0.8))
	counters.add_child(div)
	var coin := HudArt.image("coin")
	coin.mouse_filter = Control.MOUSE_FILTER_PASS
	coin.tooltip_text = "Số xu hiện có"
	counters.add_child(coin)
	var heart := HudArt.image("heart")
	heart.mouse_filter = Control.MOUSE_FILTER_PASS
	heart.tooltip_text = "Tổng số trái đã hái"
	counters.add_child(heart)
	coin_count = _counter_label(1489.0, 1540.0)
	coin_count.tooltip_text = "Số xu hiện có"
	counters.add_child(coin_count)
	fruit_count = _counter_label(1611.0, 1660.0)
	fruit_count.tooltip_text = "Tổng số trái đã hái"
	counters.add_child(fruit_count)
	book_dot = Control.new()
	book_dot.name = "NewDot"
	book_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	book_dot.position = Vector2(bell.size.x - 9.0, 0.0)
	book_dot.size = Vector2(9, 9)
	book_dot.visible = false
	book_dot.draw.connect(func():
		book_dot.draw_circle(Vector2(4.5, 4.5), 4.5, Color(0.08, 0.03, 0.02, 0.6), true, -1.0, true)
		book_dot.draw_circle(Vector2(4.5, 4.5), 3.5, Color(0.93, 0.24, 0.2), true, -1.0, true))
	bell.add_child(book_dot)


# A counter's number in the pill: from reference x `x0` to `x1`, the pill's height.
func _counter_label(x0: float, x1: float) -> Label:
	var l := _label("0", 16, Color.WHITE, 600)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	HudArt.place_rect(l, Rect2(HudArt.ref(Vector2(x0 - 1.0, 95.0)), HudArt.ref(Vector2(x1 - x0, 39.0))), "tr")
	return l


# A rounded pill filling `c` with `colour`, its last `fade` px fading to nothing
# (the counter pill's right end and the quest card's left end in the picture);
# the other end is round.
static func _draw_fade_pill(c: Control, colour: Color, fade: float, fade_left := false) -> void:
	var w := c.size.x
	var h := c.size.y
	var r := h * 0.5
	var xs: Array[float] = []
	for k in 17: # dense over the round end
		var t := float(k) / 16.0
		xs.append((1.0 - cos(t * PI * 0.5)) * r if not fade_left else w - r + sin(t * PI * 0.5) * r)
	for k in range(1, 13):
		xs.append(lerpf(r, w, float(k) / 12.0) if not fade_left else lerpf(w - r, 0.0, float(k) / 12.0))
	xs.sort()
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var edge := func(x: float) -> float: # how far the round end pulls the outline in
		var d := (r - x) if not fade_left else (x - (w - r))
		return r - sqrt(maxf(0.0, r * r - d * d)) if d > 0.0 else 0.0
	var alpha := func(x: float) -> float:
		return colour.a * clampf((x / fade) if fade_left else ((w - x) / fade), 0.0, 1.0)
	for x in xs:
		pts.append(Vector2(x, edge.call(x)))
		cols.append(Color(colour, alpha.call(x)))
	for i in range(xs.size() - 1, -1, -1):
		pts.append(Vector2(xs[i], h - edge.call(xs[i])))
		cols.append(Color(colour, alpha.call(xs[i])))
	c.draw_polygon(pts, cols)


# A band filling `c` with `colour`, fading in over its left `fade` px (the quest
# card of the picture: square on the right, at the screen's edge).
static func _draw_fade_rect(c: Control, colour: Color, fade: float) -> void:
	var w := c.size.x
	var h := c.size.y
	var f := minf(fade, w)
	c.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(f, 0), Vector2(f, h), Vector2(0, h)]),
		PackedColorArray([Color(colour, 0.0), colour, colour, Color(colour, 0.0)]))
	c.draw_rect(Rect2(f, 0, w - f, h), colour)


# A button showing the picture's image `name` at its place, under `parent`
# (whose box starts at the corner the image hangs from).
func _art_button(parent: Node, name: String, hint: String, action: Callable) -> Button:
	var b := HudArt.button(name, hint)
	b.pressed.connect(func():
		if game != null and game.audio != null:
			game.audio.play_sfx("ui_click")
		action.call())
	parent.add_child(b)
	return b


# The map button opens the 2D map (game/ui/MapPanel.gd); Tab still flies the
# overview camera.
func _toggle_map() -> void:
	if map_open():
		map_panel.close()
		return
	if overlay.visible:
		close_menu()
	if game != null and game.audio != null:
		game.audio.play_sfx("ui_open")
	if game != null and game.has_method("_release_mouse"):
		game._release_mouse()
	map_panel = preload("res://game/ui/MapPanel.gd").new()
	map_panel.name = "MapPanel"
	root.add_child(map_panel)
	map_panel.open(game, self) # MapPanel.open() builds it and pauses the game
	map_panel.closed.connect(func():
		map_panel = null
		if game != null and game.has_method("_capture_mouse"):
			game._capture_mouse()
	)


func map_open() -> bool:
	return map_panel != null and is_instance_valid(map_panel)


# --- bottom centre: toast + interaction prompt, just above the hotbar ---

func _build_centre_feed() -> void:
	var feed := VBoxContainer.new()
	feed.name = "Feed"
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.alignment = BoxContainer.ALIGNMENT_END
	feed.add_theme_constant_override("separation", 6)
	feed.anchor_left = 0.5
	feed.anchor_right = 0.5
	feed.anchor_top = 1.0
	feed.anchor_bottom = 1.0
	feed.offset_left = -250
	feed.offset_right = 88 # UI-HUD-CORNER §2: the prompt stops at x 728, 12 px clear of the Jump / E column
	feed.offset_top = -180
	feed.offset_bottom = -104
	root.add_child(feed)
	# the bottom bar of the picture (reference px 535..1057 x 848..905): book,
	# bag and pause buttons, two engraved dividers, the system line
	var chat := Panel.new()
	chat.name = "SystemChat"
	chat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar := StyleBoxFlat.new()
	bar.bg_color = BAR_COLOUR
	bar.border_color = Color(0.02, 0.1, 0.13, 0.5)
	bar.set_border_width_all(1)
	bar.set_corner_radius_all(int(round(HudArt.ref(13.0))))
	bar.anti_aliasing = true
	chat.add_theme_stylebox_override("panel", bar)
	HudArt.place_rect(chat, Rect2(HudArt.ref(Vector2(535.0, 848.0)), HudArt.ref(Vector2(522.0, 57.0))), "bc")
	root.add_child(chat)
	var tools := Control.new()
	tools.name = "Tools"
	tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tools.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(tools)
	_art_button(tools, "book", "Sổ tay", func(): open_menu(0))
	_art_button(tools, "bag_small", "Túi đồ", func(): open_menu(1))
	_art_button(tools, "pause", "Cài đặt", func(): open_menu(2))
	for x: float in [672.0, 739.0]:
		var div := Control.new()
		div.mouse_filter = Control.MOUSE_FILTER_IGNORE
		HudArt.place_rect(div, Rect2(HudArt.ref(Vector2(x, 862.0)), HudArt.ref(Vector2(2.0, 30.0))), "bc")
		div.draw.connect(func():
			div.draw_line(Vector2(0.4, 0), Vector2(0.4, div.size.y), Color(0, 0.05, 0.08, 0.55), 0.8)
			div.draw_line(Vector2(1.2, 0), Vector2(1.2, div.size.y), Color(1, 1, 1, 0.3), 0.8))
		tools.add_child(div)
	var line := _label("Chào mừng trở lại Mùa Hè Năm Ấy", 14, Color.WHITE)
	line.name = "SystemLine"
	line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	HudArt.place_rect(line, Rect2(HudArt.ref(Vector2(758.0, 848.0)), HudArt.ref(Vector2(290.0, 57.0))), "bc")
	tools.add_child(line)
	hud_text = false # the toast and the E prompt are not in the picture: they keep the readable outline
	var toast_row := CenterContainer.new()
	toast_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.add_child(toast_row)
	toast_panel = PanelContainer.new()
	toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_panel.add_theme_stylebox_override("panel", _panel_style(8, Color(0.025, 0.03, 0.03, 0.66), 14, 6))
	toast_row.add_child(toast_panel)
	toast_label = _label("", 15, INK, 500)
	toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_label.modulate.a = 0
	toast_panel.add_child(toast_label)
	toast_panel.modulate.a = 0.0
	prompt_label = _label("", 14, Color(INK, 0.86), 500)
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt_label.custom_minimum_size.y = 22
	feed.add_child(prompt_label)


# --- bottom-left stick, bottom-right Run / Dodge / Jump ---

func _build_stick_and_actions() -> void:
	hud_text = true
	joystick = preload("res://game/TouchJoystick.gd").new()
	joystick.name = "Joystick"
	joystick.anchor_top = 1.0
	joystick.anchor_bottom = 1.0
	# AC-03B.4 (W1.8c): 48 dp off the left and bottom edges, clear of the
	# Android gesture bar.
	HudArt.place_rect(joystick, Rect2(Vector2(TOUCH_EDGE, HudArt.H - TOUCH_EDGE - JOY_SIZE), Vector2(JOY_SIZE, JOY_SIZE)), "bl")
	joystick.visible = preload("res://game/AutoQuality.gd").is_touch_needed()
	root.add_child(joystick)
	# Movement buttons share the same circle as CombatHUD skills.
	action_cluster = Control.new()
	action_cluster.name = "Actions"
	action_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# W1.8d2 (AC-03B.4) → UI-HUD-CORNER §2 (R1, 15/11): the pair is a column
	# beside the disc cluster, at absolute canvas px (PAIR_X / PAIR_Y), still
	# 96 px off the right and bottom edges and clear of every disc. The offsets
	# are against the true 1280x720 canvas (project.godot's viewport), not
	# HudArt.H's 719.6 reference height, so the pair lands on the exact px.
	var d: float = RadialLayout.BUTTON
	var h: float = ACTION_STEP + d
	action_cluster.anchor_left = 1.0
	action_cluster.anchor_right = 1.0
	action_cluster.anchor_top = 1.0
	action_cluster.anchor_bottom = 1.0
	action_cluster.offset_left = PAIR_X - HudArt.W
	action_cluster.offset_right = PAIR_X + d - HudArt.W
	action_cluster.offset_top = PAIR_Y - 720.0
	action_cluster.offset_bottom = PAIR_Y + h - 720.0
	root.add_child(action_cluster)
	jump_button = _action_button("move_jump", "jump", "Nhảy", "Space", RadialLayout.BUTTON, 26, Vector2.ZERO)
	# Run and Dodge keep their ring places but stay off the screen: the stick
	# sprints when pushed to its rim and dodge is the Lướt wedge.
	run_button = _action_button("move_run", "run", "Chạy", "Shift", RadialLayout.BUTTON, 26, RadialLayout.ring_position(5))
	dodge_button = _action_button("act_dive", "dodge", "Né", "Ctrl", RadialLayout.BUTTON, 26, RadialLayout.ring_position(3))
	run_button.visible = false
	dodge_button.visible = false
	# W1.8 (AC-03B.2): E had no touch path at all, yet it opens chests, starts
	# conversations and boards vehicles. It shows only while PromptLine has
	# something to do (_process), so it never takes space when idle.
	interact_button = _action_button("act_interact", "next", "Tương tác", "E", RadialLayout.BUTTON, 26, Vector2(0.0, ACTION_STEP))
	interact_button.visible = false
	action_cluster.visible = preload("res://game/AutoQuality.gd").is_touch_needed()


func _action_button(action: String, glyph: String, caption: String, key: String, d: float, icon_px: int, at: Vector2):
	var b = preload("res://game/TouchButton.gd").new()
	b.name = caption
	b.setup(action, glyph, caption, key, d, icon_px)
	b.position = at
	action_cluster.add_child(b)
	return b


# --- shared styling ---

# Compact HUD panel: dark translucent fill, near-invisible 1 px border,
# slight rounding and a soft shadow.
func _panel_style(radius: int, colour: Color, pad_x: int = 10, pad_y: int = 6, pad_left: int = -1, border := PANEL_EDGE) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.anti_aliasing = true
	style.content_margin_left = pad_x if pad_left < 0 else pad_left
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	style.shadow_color = Color(0, 0, 0, 0.16)
	style.shadow_size = 4
	style.shadow_offset = Vector2(0, 1)
	return style


func _icon_rect(icon: String, px: int) -> TextureRect:
	var r := TextureRect.new()
	r.texture = HudIcons.tex(icon, px)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	r.custom_minimum_size = Vector2(px, px)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _glass(radius: int, colour: Color, pad_x: int = 12, pad_y: int = 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.border_color = EDGE
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.anti_aliasing = true
	style.content_margin_left = pad_x
	style.content_margin_right = pad_x
	style.content_margin_top = pad_y
	style.content_margin_bottom = pad_y
	style.shadow_color = Color(0, 0, 0, 0.18)
	style.shadow_size = 6
	return style


func _label(value: String, font_size: int, colour: Color = INK, weight: int = 400) -> Label:
	var label := Label.new()
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	label.add_theme_constant_override("shadow_offset_x", 0)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.add_theme_constant_override("shadow_outline_size", 4)
	if hud_text:
		# the reference picture's HUD words: crisp, with only a faint drop shadow
		label.add_theme_color_override("font_shadow_color", Color(0, 0.08, 0.1, 0.35))
		label.add_theme_constant_override("shadow_outline_size", 1)
	if weight != 400:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Segoe UI", "Inter", "Roboto", "Noto Sans", "Arial"])
		f.font_weight = weight
		label.add_theme_font_override("font", f)
	return label


func _caps(value: String, font_size: int, colour: Color, spacing: int = 2) -> Label:
	var label := _label(value, font_size, colour, 600)
	var f: SystemFont = label.get_theme_font("font")
	var spaced := FontVariation.new()
	spaced.base_font = f
	spaced.spacing_glyph = spacing
	label.add_theme_font_override("font", spaced)
	return label


func _skin_button(button: Button, radius: int) -> void:
	button.add_theme_stylebox_override("normal", _glass(radius, GLASS))
	button.add_theme_stylebox_override("hover", _glass(radius, GLASS_HOVER))
	var pressed := _glass(radius, Color(0.12, 0.14, 0.14, 0.72))
	pressed.border_color = Color(1, 1, 1, 0.35)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(state, INK)
	button.add_theme_color_override("icon_normal_color", Color(1, 1, 1, 0.9))
	button.add_theme_color_override("icon_hover_color", Color.WHITE)
	button.add_theme_color_override("icon_pressed_color", ACCENT)


func _icon_button(parent: Node, icon_name: String, hint: String, action: Callable) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.icon = load("res://ui/icons/" + icon_name + ".svg")
	button.tooltip_text = hint
	button.custom_minimum_size = Vector2(44, 44)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.expand_icon = true
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.add_theme_constant_override("icon_max_width", 20)
	_skin_button(button, 22)
	button.pressed.connect(func():
		if game != null and game.audio != null:
			game.audio.play_sfx("ui_click")
		action.call())
	parent.add_child(button)
	return button


func _build_menu() -> void:
	overlay = ColorRect.new()
	overlay.color = Color(0.02, 0.025, 0.02, 0.82)
	overlay.theme = MenuTheme.make()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var panel := MenuFrame.new()
	panel.custom_minimum_size = Vector2(1080, 624)
	center.add_child(panel)
	var menu := VBoxContainer.new()
	menu.add_theme_constant_override("separation", 20)
	panel.add_child(menu)
	var head := HBoxContainer.new()
	head.custom_minimum_size.y = 38
	menu.add_child(head)
	var title := MenuTheme.heading("Mùa Hè Năm Ấy", 29)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(MenuTheme.heading("Làng quê Việt Nam · 2026", 17, MenuTheme.GOLD))
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 20)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	menu.add_child(body)
	var navigation := VBoxContainer.new()
	navigation.custom_minimum_size.x = 190
	navigation.add_theme_constant_override("separation", 10)
	body.add_child(navigation)
	var profile := PanelContainer.new()
	profile.add_theme_stylebox_override("panel", MenuTheme.box(Color("382b20"), MenuTheme.GOLD, 16))
	navigation.add_child(profile)
	var profile_col := VBoxContainer.new()
	profile_col.add_theme_constant_override("separation", 8)
	profile.add_child(profile_col)
	var emblem := TextureRect.new()
	emblem.texture = MenuTheme.icon("res://ui/icons/swords.svg")
	emblem.custom_minimum_size = Vector2(64, 64)
	emblem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	emblem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	emblem.modulate = MenuTheme.GOLD
	profile_col.add_child(emblem)
	menu_profile = MenuTheme.heading("Người lữ hành", 19)
	menu_profile.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	profile_col.add_child(menu_profile)
	var profile_note := Label.new()
	profile_note.text = "Mùa hè năm ấy"
	profile_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	profile_note.add_theme_font_size_override("font_size", 13)
	profile_note.add_theme_color_override("font_color", MenuTheme.MUTED)
	profile_col.add_child(profile_note)
	var names := ["Sổ tay", "Túi đồ", "Cài đặt", "Kỹ năng"]
	var icons := ["book-open", "backpack", "settings", "star"]
	for i in names.size():
		var button := Button.new()
		button.text = names[i]
		button.icon = load("res://ui/icons/%s.svg" % icons[i])
		button.toggle_mode = true
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.expand_icon = true
		button.add_theme_constant_override("icon_max_width", 26)
		button.custom_minimum_size = Vector2(190, 45)
		button.focus_mode = Control.FOCUS_NONE
		if i == 0:
			button.tooltip_text = "Sổ tay · Shift+J (J khi chưa mở Bước Nhảy Sao)"
		MenuTheme.skin(button)
		button.pressed.connect(func():
			if game != null and game.audio != null:
				game.audio.play_sfx("ui_click")
			_select_page(i))
		navigation.add_child(button)
		menu_buttons.append(button)
	var content := PanelContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_stylebox_override("panel", MenuTheme.steel(18))
	body.add_child(content)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	content.add_child(box)
	menu_title = MenuTheme.heading("Cài đặt", 26, MenuTheme.GOLD)
	box.add_child(menu_title)
	var line := HSeparator.new()
	line.add_theme_stylebox_override("separator", MenuTheme.box(Color("655b44"), Color("655b44"), 0))
	box.add_child(line)
	tabs = TabContainer.new()
	tabs.focus_mode = Control.FOCUS_NONE
	tabs.tabs_visible = false
	tabs.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(tabs)
	for page_name in ["Journal", "Inventory", "Settings", "Skills"]:
		var scroll := ScrollContainer.new()
		scroll.name = page_name
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		tabs.add_child(scroll)
		var page := VBoxContainer.new()
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page.add_theme_constant_override("separation", 10)
		scroll.add_child(page)
	bag_page = preload("res://game/life/shops/BagPage.gd").new()
	bag_page.setup(game, self)
	tabs.get_child(1).get_child(0).add_child(bag_page)
	_build_settings(tabs.get_child(2).get_child(0))
	var actions := HBoxContainer.new()
	actions.custom_minimum_size.y = 42
	actions.add_theme_constant_override("separation", 12)
	menu.add_child(actions)
	var hint := Label.new()
	hint.text = "Esc · Quay lại trò chơi"
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", MenuTheme.MUTED)
	actions.add_child(hint)
	resume_button = Button.new()
	resume_button.text = "Chơi tiếp"
	resume_button.icon = preload("res://ui/icons/play.svg")
	resume_button.custom_minimum_size = Vector2(168, 42)
	resume_button.add_theme_constant_override("icon_max_width", 18)
	MenuTheme.skin(resume_button)
	resume_button.pressed.connect(close_menu)
	actions.add_child(resume_button)
	var exit_button := Button.new()
	exit_button.text = "Rời làng"
	exit_button.custom_minimum_size = Vector2(120, 42)
	MenuTheme.skin(exit_button)
	exit_button.pressed.connect(func(): quit_dialog.popup_centered(Vector2i(400, 180)))
	actions.add_child(exit_button)
	quit_dialog = ConfirmationDialog.new()
	quit_dialog.theme = overlay.theme
	quit_dialog.title = "Rời làng?"
	quit_dialog.dialog_text = "Tiến trình đã được lưu tự động."
	quit_dialog.ok_button_text = "Thoát game"
	quit_dialog.cancel_button_text = "Ở lại"
	quit_dialog.confirmed.connect(func():
		if game != null and game.has_method("save_now"):
			game.save_now()
		get_tree().quit())
	root.add_child(quit_dialog)
	overlay.hide()


func _menu_group(parent: Control, title: String) -> VBoxContainer:
	var frame := PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.add_theme_stylebox_override("panel", MenuTheme.box(Color("242622"), Color("665b43"), 14))
	parent.add_child(frame)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	frame.add_child(col)
	col.add_child(MenuTheme.heading(title, 20, MenuTheme.GOLD))
	return col


func _menu_option(parent: Control, text: String) -> OptionButton:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 14)
	row.add_child(label)
	var option := OptionButton.new()
	option.custom_minimum_size = Vector2(140, 36)
	option.focus_mode = Control.FOCUS_NONE
	row.add_child(option)
	return option


func _menu_slider(parent: Control, text: String, minimum: float, maximum: float, step_size: float, suffix: String = "%") -> HSlider:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", 14)
	row.add_child(label)
	var value_label := Label.new()
	value_label.add_theme_color_override("font_color", MenuTheme.GOLD)
	value_label.add_theme_font_size_override("font_size", 14)
	row.add_child(value_label)
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step_size
	slider.custom_minimum_size.y = 26
	slider.focus_mode = Control.FOCUS_NONE
	parent.add_child(slider)
	var update := func(value: float): value_label.text = ("%d%%" % roundi(value * 100)) if suffix == "%" else ("%.1f m" % value)
	slider.value_changed.connect(update)
	menu_values.append([slider, update])
	update.call(slider.value)
	return slider


func _build_settings(settings: VBoxContainer) -> void:
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	settings.add_child(columns)
	var display := _menu_group(columns, "Hình ảnh & thế giới")
	night_toggle = CheckButton.new()
	night_toggle.text = "Đêm trăng"
	night_toggle.custom_minimum_size.y = 36
	night_toggle.focus_mode = Control.FOCUS_NONE
	night_toggle.toggled.connect(func(value: bool): game._set_time(value))
	display.add_child(night_toggle)
	var fullscreen := CheckButton.new()
	fullscreen.name = "FullscreenToggle"
	fullscreen.text = "Toàn màn hình (F11)"
	fullscreen.custom_minimum_size.y = 36
	fullscreen.focus_mode = Control.FOCUS_NONE
	fullscreen.button_pressed = preload("res://game/WindowFit.gd").is_fullscreen()
	fullscreen.toggled.connect(func(value: bool): preload("res://game/WindowFit.gd").set_fullscreen(value))
	display.add_child(fullscreen)
	# no graphics level and no anti-aliasing switch: game/AutoQuality.gd fits them to the device
	clock_mode = _menu_option(display, "Giờ trong game")
	clock_mode.add_item("Theo giờ máy")
	clock_mode.add_item("Tự do")
	clock_mode.item_selected.connect(func(index: int):
		game.clock.set_mode("free" if index == 1 else "system")
		var cfg := ConfigFile.new()
		cfg.load("user://settings.cfg")
		cfg.set_value("clock", "mode", game.clock.mode)
		cfg.save("user://settings.cfg"))
	zoom = _menu_slider(display, "Khoảng cách camera", 2.5, 17, 0.5, "m")
	zoom.value_changed.connect(func(value: float): game.cam_distance = value)
	var audio_col := _menu_group(columns, "Âm thanh")
	for vol_def in [["master", "Âm lượng tổng"], ["music", "Nhạc"], ["sfx", "Hiệu ứng"], ["ambience", "Âm thanh nền"]]:
		var bus_key: String = vol_def[0]
		var slider := _menu_slider(audio_col, vol_def[1], 0, 1, 0.01)
		slider.value = game.audio.get_volume(bus_key) if game != null and game.audio != null else 1.0
		slider.value_changed.connect(func(value: float):
			if game != null and game.audio != null:
				game.audio.set_volume(bus_key, value))
		volume_sliders[bus_key] = slider

func _select_page(index: int) -> void:
	if index == 0: # the Nhật ký page is the Sổ tay now
		close_menu()
		open_journal()
		return
	tabs.current_tab = index
	menu_title.text = ["Sổ tay", "Túi đồ", "Cài đặt", "Kỹ năng"][index]
	for i in menu_buttons.size():
		menu_buttons[i].set_pressed_no_signal(index == i)
	if index == 3 and skill_panel != null:
		skill_panel.refresh()


func open_menu(tab_index: int) -> void:
	if tab_index == 0: # Nhật ký = the Sổ tay
		open_journal()
		return
	if game != null and game.audio != null:
		game.audio.play_sfx("ui_open")
	Engine.time_scale = 1.0 # don't let a mid hit-stop pause leave the game at 8% speed
	game.dragging = false
	if game != null and game.has_method("_release_mouse"):
		game._release_mouse()
	if bag_page != null:
		bag_page.refresh()
	night_toggle.set_pressed_no_signal(game.night)
	zoom.set_value_no_signal(game.cam_distance)
	if game.audio != null:
		for bus_key in volume_sliders.keys():
			volume_sliders[bus_key].set_value_no_signal(game.audio.get_volume(bus_key))
	if game.clock != null:
		clock_mode.select(1 if game.clock.mode == "free" else 0)
	for item in menu_values:
		item[1].call(item[0].value)
	if game.get("stats") != null:
		menu_profile.text = "Cấp %d" % game.stats.level
	_select_page(tab_index)
	overlay.show()
	get_tree().paused = true


func close_menu() -> void:
	overlay.hide()
	get_tree().paused = false
	if game != null and game.has_method("_capture_mouse"):
		game._capture_mouse()


# The Sổ tay (J): quests, finished quests, the collection. Pauses like the shop;
# J or Esc closes it. Clears the red dot on the Nhật ký button.
func open_journal() -> void:
	if journal != null and is_instance_valid(journal):
		return
	if overlay.visible:
		close_menu()
	if game != null and game.audio != null:
		game.audio.play_sfx("ui_open")
	if game != null and game.has_method("_release_mouse"):
		game._release_mouse()
	journal = preload("res://game/quest/JournalPanel.gd").new()
	root.add_child(journal)
	journal.closed.connect(func():
		journal = null
		if game != null and game.has_method("_capture_mouse"):
			game._capture_mouse()
	)
	journal.open(game, self)
	if book_dot != null:
		book_dot.visible = false


func journal_open() -> bool:
	return journal != null and is_instance_valid(journal)


# W1.12: the Sổ lưu niệm (game/ui/AlbumPanel.gd), opened from the book button
# under the map pin. J toggles it like the Sổ tay. It refuses to open while a
# dialogue / cutscene / puzzle / shop / map / paintball aim holds the screen
# (AC-06.6) — silently, no toast, like the journal's gate.
func open_album() -> void:
	if album != null and is_instance_valid(album):
		return
	if overlay.visible:
		close_menu()
	if not _album_free():
		return
	if game != null and game.audio != null:
		game.audio.play_sfx("ui_open")
	if game != null and game.has_method("_release_mouse"):
		game._release_mouse()
	album = preload("res://game/ui/AlbumPanel.gd").new()
	root.add_child(album)
	album.closed.connect(func():
		album = null
		if game != null and game.has_method("_capture_mouse"):
			game._capture_mouse()
	)
	album.open(game, self)


func album_open() -> bool:
	return album != null and is_instance_valid(album)


# True when the screen is free for the album: no pause, no menu, no dialogue
# (movement_locked is the flag Dialogue and the cutscenes hold), no puzzle,
# no shop, no map, no paintball aiming.
func _album_free() -> bool:
	if game == null:
		return false
	if get_tree() == null or get_tree().paused or overlay.visible:
		return false
	if journal_open() or _shop_open() or _puzzle_open() or map_open():
		return false
	if bool(game.get("movement_locked")):
		return false
	var gun = game.get("paintball_gun")
	return not (gun != null and is_instance_valid(gun) and gun.has_method("active") and gun.active())


# R2-G3: the Sổ căn cứ (game/ui/BasePanel.gd), opened with E at the tree
# house's ladder (TreeHouse.interact). Same gate as the album's: no panel
# stacks on another, and the movement lock (dialogue / cutscene) refuses it
# silently.
func open_base() -> void:
	if base != null and is_instance_valid(base):
		return
	if overlay.visible:
		close_menu()
	if not _base_free():
		return
	if game != null and game.audio != null:
		game.audio.play_sfx("ui_open")
	if game != null and game.has_method("_release_mouse"):
		game._release_mouse()
	base = preload("res://game/ui/BasePanel.gd").new()
	root.add_child(base)
	base.closed.connect(func():
		base = null
		if game != null and game.has_method("_capture_mouse"):
			game._capture_mouse()
	)
	base.open(game, self)


func base_open() -> bool:
	return base != null and is_instance_valid(base)


# True when the screen is free for the Sổ căn cứ: the album's own gate plus
# the album itself (the two panels never stack).
func _base_free() -> bool:
	if game == null:
		return false
	if get_tree() == null or get_tree().paused or overlay.visible:
		return false
	if journal_open() or album_open() or _shop_open() or _puzzle_open() or map_open():
		return false
	if bool(game.get("movement_locked")):
		return false
	var gun = game.get("paintball_gun")
	return not (gun != null and is_instance_valid(gun) and gun.has_method("active") and gun.active())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and (event as InputEventKey).physical_keycode == KEY_F11:
		var fit := preload("res://game/WindowFit.gd")
		fit.set_fullscreen(not fit.is_fullscreen())
		var sw := find_child("FullscreenToggle", true, false) as CheckButton
		if sw != null:
			sw.set_pressed_no_signal(fit.is_fullscreen())
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo 			and (event as InputEventKey).physical_keycode == KEY_J:
		# J belongs to Bước Nhảy Sao once learned; Shift+J still opens the journal.
		if not journal_open() and not album_open() and not event.shift_pressed and game != null and game.get("skills") != null and game.skills.rank("star_leap") > 0:
			return
		if journal_open():
			journal.close()
		elif album_open():
			album.close()
		elif not get_tree().paused and not overlay.visible and not _shop_open():
			open_journal()
		else:
			return
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		if _shop_open() or journal_open() or album_open() or base_open() or _puzzle_open() or map_open():
			return # ShopPanel / the Sổ tay / the Album / the Sổ căn cứ / a chest's mini-game handle their own Esc while open
		if overlay.visible:
			close_menu()
		else:
			open_menu(2)
		get_viewport().set_input_as_handled()


func _puzzle_open() -> bool:
	return game != null and "puzzle_host" in game and game.puzzle_host != null and is_instance_valid(game.puzzle_host) and game.puzzle_host.is_open()


func _shop_open() -> bool:
	return game != null and "shop_panel" in game and game.shop_panel != null and is_instance_valid(game.shop_panel)


func attach_combat(scene) -> void:
	combat_hud = preload("res://game/CombatHUD.gd").new()
	combat_hud.hud = self
	combat_hud.status_parent = status_panel
	root.add_child(combat_hud)
	root.move_child(combat_hud, 0)
	combat_hud.setup(scene)
	if combat_hud.hotbar != null:
		# W1.8: the discs are the touch skill ring, so they stay on touch.
		combat_hud.hotbar.visible = preload("res://game/AutoQuality.gd").is_touch_needed()
	skill_panel = preload("res://game/SkillTreePanel.gd").new()
	tabs.get_child(3).get_child(0).add_child(skill_panel)
	skill_panel.setup(scene)
	if bag_page != null:
		bag_page.refresh()


func set_touch_controls_visible(show: bool) -> void:
	if joystick != null:
		joystick.visible = show
		joystick.mouse_filter = Control.MOUSE_FILTER_PASS if show else Control.MOUSE_FILTER_IGNORE
	if action_cluster != null:
		action_cluster.visible = show # W1.8c: Jump / E follow the touch controls
	if combat_hud != null and combat_hud.hotbar != null:
		combat_hud.hotbar.visible = show # W1.8: the discs are the touch skill ring


# W1.8c: the E button only shows when the prompt's own key is E ("E · Lên xe"),
# never for "F • Hái quả" or "X · Cất dò" where pressing it would do nothing.
static var _e_key := RegEx.create_from_string("(^|[^A-Za-z])E([^A-Za-z]|$)")


static func prompt_wants_e(text: String) -> bool:
	return _e_key.search(text) != null


func _process(delta: float) -> void:
	# W1.8: the E button shows exactly while the prompt line asks for E.
	if interact_button != null and prompt_label != null and action_cluster != null:
		interact_button.visible = action_cluster.visible and prompt_wants_e(prompt_label.text)
	toast_panel.modulate.a = toast_label.modulate.a
	tick -= delta
	if tick > 0 or game == null or game.player == null:
		return
	tick = 0.2
	if game.inventory != null:
		coin_count.text = str(game.inventory.coins)
	fruit_count.text = str(game.fruit_taken)
	var night_now := 1 if game.night else 0
	if night_now != _night_icon:
		_night_icon = night_now
		var face: TextureRect = time_icon.get_child(0)
		face.texture = HudIcons.tex("moon", 64) if game.night else HudArt.tex("sun")
	map_button.modulate = Color.WHITE

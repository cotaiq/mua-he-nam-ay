extends RefCounted
# game/puzzle/PuzzleUi.gd: the look shared by PuzzlePanel and the four play
# scenes (plan 4b M4). Colours are GameHUD's; the font is the HUD's Segoe UI
# stack. Plain statics, no state, so a scene works with or without a HUD.

const HUD = preload("res://GameHUD.gd")

const INK: Color = HUD.INK
const MUTED: Color = HUD.MUTED
const ACCENT: Color = HUD.ACCENT
const GLASS: Color = HUD.GLASS
const GLASS_HOVER: Color = HUD.GLASS_HOVER
const EDGE: Color = HUD.EDGE

const WATER := Color(0.30, 0.78, 0.74)          # teal water (colour mood: teal, fresh)
const WATER_DEEP := Color(0.10, 0.36, 0.40)
const GOOD := Color(0.55, 0.85, 0.55)
const BAD := Color(0.95, 0.5, 0.42)
const PIPE := Color(0.66, 0.68, 0.66)
const TILE := Color(0.075, 0.09, 0.09, 0.95)
const TILE_EDGE := Color(1, 1, 1, 0.10)

const TIER_NAMES := {"thuong": "Thường", "tot": "Tốt", "hiem": "Hiếm", "quy": "Quý", "huyen_thoai": "Huyền thoại"}
const TIER_COLOURS := {
	"thuong": Color(0.78, 0.8, 0.76),
	"tot": Color(0.45, 0.82, 0.78),
	"hiem": Color(0.72, 0.6, 0.95),
	"quy": Color(0.93, 0.8, 0.55),
	"huyen_thoai": Color(0.96, 0.55, 0.4),
}

static var _fonts: Dictionary = {}


static func tier_name(tier: String) -> String:
	return TIER_NAMES.get(tier, tier)


static func tier_colour(tier: String) -> Color:
	return TIER_COLOURS.get(tier, INK)


static func font(weight: int = 400) -> SystemFont:
	if not _fonts.has(weight):
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Segoe UI", "Inter", "Roboto", "Noto Sans", "Helvetica Neue", "Arial"])
		f.font_weight = weight
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
		_fonts[weight] = f
	return _fonts[weight]


static func label(text: String, size: int, colour: Color = INK, weight: int = 400) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font(weight))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.add_theme_constant_override("shadow_outline_size", 4)
	return l


static func glass(radius: int, colour: Color, px: int = 12, py: int = 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.border_color = EDGE
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.anti_aliasing = true
	style.content_margin_left = px
	style.content_margin_right = px
	style.content_margin_top = py
	style.content_margin_bottom = py
	style.shadow_color = Color(0, 0, 0, 0.18)
	style.shadow_size = 6
	return style


# A glass button in the HUD's style.
static func button(text: String, size: Vector2 = Vector2(96, 38), font_size: int = 16) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = size
	b.add_theme_font_override("font", font(500))
	b.add_theme_font_size_override("font_size", font_size)
	skin(b, 10)
	return b


static func skin(b: Button, radius: int) -> void:
	b.add_theme_stylebox_override("normal", glass(radius, GLASS))
	b.add_theme_stylebox_override("hover", glass(radius, GLASS_HOVER))
	var pressed := glass(radius, Color(0.12, 0.14, 0.14, 0.72))
	pressed.border_color = Color(1, 1, 1, 0.35)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("disabled", glass(radius, Color(0.03, 0.04, 0.04, 0.4)))
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(state, INK)
	b.add_theme_color_override("font_disabled_color", MUTED)


static func key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	return e


static func is_key(event: InputEvent, code: int) -> bool:
	if not (event is InputEventKey):
		return false
	var k := event as InputEventKey
	return k.pressed and not k.echo and (k.keycode == code or k.physical_keycode == code)


# A play scene is a plain Control around one container; this makes the scene as
# big as the container asks, so the panel's CenterContainer can place it.
static func fit(host: Control, box: Control) -> void:
	var update := func() -> void:
		host.custom_minimum_size = box.get_combined_minimum_size()
	box.minimum_size_changed.connect(update)
	update.call()

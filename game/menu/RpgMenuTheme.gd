extends RefCounted
## Theme scoped to pause screens. The live HUD keeps its own theme.

const CREAM := Color("f4e6c7")
const GOLD := Color("d7ae5f")
const MUTED := Color("b6aa94")
const WOOD := Color("39271d")
static var _steel_texture: Texture2D

static func icon(path: String, scale_factor: float = 3.0) -> Texture2D:
	var image := Image.new()
	if image.load_svg_from_string(FileAccess.get_file_as_string(path), scale_factor) != OK:
		return null
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

static func box(colour: Color, edge: Color = GOLD, margin: int = 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = colour
	s.border_color = edge
	s.set_border_width_all(2)
	s.set_corner_radius_all(3)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin
	s.content_margin_bottom = margin
	s.shadow_color = Color(0, 0, 0, 0.3)
	s.shadow_size = 3
	s.shadow_offset = Vector2(0, 2)
	return s

static func metal(margin: int = 14) -> StyleBoxFlat:
	var s := box(Color("2c2d2c"), Color("777366"), margin)
	s.border_width_top = 4
	s.border_width_bottom = 4
	s.border_blend = true
	return s

static func steel(margin: int = 18) -> StyleBoxTexture:
	if _steel_texture == null:
		var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
		var bevel := [Color("111411"), Color("0a0c0a"), Color("62655e"), Color("a0a097"), Color("747870"), Color("4c5049"), Color("161a16"), Color("6b6f66"), Color("3b403a")]
		for y in 64:
			for x in 64:
				var edge: int = mini(mini(x, 63 - x), mini(y, 63 - y))
				var colour := Color("323530").lerp(Color("282c27"), float(y) / 63.0)
				if edge < bevel.size():
					colour = bevel[edge]
					if y > 32 and edge == 63 - y:
						colour = colour.darkened(0.3)
				image.set_pixel(x, y, colour)
		_steel_texture = ImageTexture.create_from_image(image)
	var style := StyleBoxTexture.new()
	style.texture = _steel_texture
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_texture_margin(side, 10)
		style.set_content_margin(side, margin)
	return style

static func heading(text: String, size: int = 28, colour: Color = CREAM) -> Label:
	var label := Label.new()
	label.text = text
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Cambria", "Noto Serif", "Segoe UI"])
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", colour)
	return label

static func skin(button: Button) -> void:
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var colour := WOOD
		var edge := Color("8d6c3e")
		if state == "hover":
			colour = Color("59402a")
			edge = GOLD
		elif state in ["pressed", "hover_pressed"]:
			colour = Color("78552c")
			edge = Color("f5d88e")
		elif state == "disabled":
			colour = Color("302d28")
			edge = Color("50493e")
		var style := box(colour, edge, 10)
		style.content_margin_top = 6
		style.content_margin_bottom = 6
		style.border_width_bottom = 4
		button.add_theme_stylebox_override(state, style)
	button.add_theme_stylebox_override("focus", box(Color(0, 0, 0, 0), CREAM, 0))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
		button.add_theme_color_override(state, CREAM)
	button.add_theme_color_override("font_disabled_color", Color("807769"))
	button.add_theme_color_override("icon_disabled_color", Color("807769"))
	button.add_theme_constant_override("h_separation", 12)
	button.add_theme_font_size_override("font_size", 16)

static func make() -> Theme:
	var theme := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Segoe UI", "Noto Sans", "Arial"])
	theme.default_font = font
	theme.default_font_size = 16
	theme.set_color("font_color", "Label", CREAM)
	for type in ["Button", "OptionButton", "CheckButton"]:
		for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			theme.set_color(state, type, CREAM)
		theme.set_color("font_disabled_color", type, MUTED.darkened(0.3))
		theme.set_stylebox("normal", type, box(WOOD, Color("8d6c3e"), 10))
		theme.set_stylebox("hover", type, box(Color("59402a"), GOLD, 10))
		theme.set_stylebox("pressed", type, box(Color("78552c"), GOLD, 10))
		theme.set_stylebox("focus", type, box(Color(0, 0, 0, 0), CREAM, 0))
	for state in ["normal", "hover", "pressed"]:
		var option_style := theme.get_stylebox(state, "OptionButton").duplicate() as StyleBoxFlat
		option_style.content_margin_top = 6
		option_style.content_margin_bottom = 6
		theme.set_stylebox(state, "OptionButton", option_style)
	for state in ["normal", "pressed"]:
		theme.set_stylebox(state, "CheckButton", StyleBoxEmpty.new())
	theme.set_stylebox("hover", "CheckButton", box(Color("35332d"), Color("5c5545"), 0))
	theme.set_icon("checked", "CheckButton", load("res://ui/menu/toggle_on.svg"))
	theme.set_icon("unchecked", "CheckButton", load("res://ui/menu/toggle_off.svg"))
	theme.set_constant("h_separation", "CheckButton", 12)
	theme.set_stylebox("panel", "PopupMenu", box(WOOD, GOLD, 8))
	theme.set_stylebox("hover", "PopupMenu", box(Color("78552c"), GOLD, 6))
	theme.set_color("font_color", "PopupMenu", CREAM)
	theme.set_color("font_hover_color", "PopupMenu", CREAM)
	theme.set_constant("v_separation", "PopupMenu", 10)
	var track := box(Color("171916"), Color("74603d"), 0)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	theme.set_stylebox("slider", "HSlider", track)
	theme.set_stylebox("grabber_area", "HSlider", box(Color("b99246"), GOLD, 0))
	theme.set_stylebox("grabber_area_highlight", "HSlider", box(Color("dfb866"), GOLD, 0))
	theme.set_icon("grabber", "HSlider", load("res://ui/menu/slider_knob.svg"))
	theme.set_icon("grabber_highlight", "HSlider", load("res://ui/menu/slider_knob.svg"))
	var scrollbar := box(Color("1e211e"), Color("4c4738"), 0)
	scrollbar.content_margin_left = 4
	scrollbar.content_margin_right = 4
	theme.set_stylebox("scroll", "VScrollBar", scrollbar)
	theme.set_stylebox("grabber", "VScrollBar", box(Color("786144"), GOLD, 0))
	theme.set_stylebox("grabber_highlight", "VScrollBar", box(Color("a3844b"), GOLD, 0))
	theme.set_stylebox("panel", "TooltipPanel", box(WOOD, GOLD, 10))
	theme.set_color("font_color", "TooltipLabel", CREAM)
	return theme

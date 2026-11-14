extends RefCounted
# game/life/UiKit.gd — tiny shared helpers for game/life Controls (ShopPanel,
# BagPage) that render with GameHUD's smoked-glass styling when a `hud`
# (GameHUD) is available, and fall back to plain, unstyled Controls when it
# isn't — e.g. when a headless unit test builds one without a scene tree.

const INK := Color(0.96, 0.97, 0.95)


static func glass(hud, radius: int, colour: Color, px: int = 12, py: int = 8) -> StyleBoxFlat:
	if hud != null:
		return hud._glass(radius, colour, px, py)
	var style := StyleBoxFlat.new()
	style.bg_color = colour
	style.set_corner_radius_all(radius)
	style.content_margin_left = px
	style.content_margin_right = px
	style.content_margin_top = py
	style.content_margin_bottom = py
	return style


static func label(hud, text: String, size: int, colour: Color = INK, weight: int = 400) -> Label:
	if hud != null:
		return hud._label(text, size, colour, weight)
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	return l


static func skin(hud, button: Button, radius: int = 8) -> void:
	if hud != null:
		hud._skin_button(button, radius)

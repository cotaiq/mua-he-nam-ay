extends RefCounted
# game/ui/Glass.gd — frosted-glass panels for the UI (shaders/ui_glass.gdshader):
# a Panel that blurs and tints whatever is drawn under it, with a hairline edge.
# `panel()` gives a stand-alone panel; `button()` a round glass button whose
# glass sits behind its icon and brightens on hover / press.

const SHADER := preload("res://shaders/ui_glass.gdshader")


static func style(radius: Array, border := 1) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 1) # code: glass body
	sb.border_color = Color(1, 0, 0, 1) # code: hairline edge
	sb.set_border_width_all(border)
	sb.corner_radius_top_left = radius[0]
	sb.corner_radius_top_right = radius[1]
	sb.corner_radius_bottom_right = radius[2]
	sb.corner_radius_bottom_left = radius[3]
	sb.corner_detail = 12
	sb.anti_aliasing = true
	return sb


static func material(tint := Color(0.06, 0.07, 0.09, 0.58)) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("tint", tint)
	return m


## A glass Panel filling its parent (or sized by the caller).
static func panel(radius := 12, tint := Color(0.06, 0.07, 0.09, 0.58)) -> Panel:
	var p := Panel.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", style([radius, radius, radius, radius]))
	p.material = material(tint)
	return p


## A glass button `side` px square showing `icon`; `radius` per corner
## [tl, tr, br, bl] lets buttons join into a pill.
static func button(icon: Texture2D, side: float, radius: Array, hint := "") -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = hint
	b.custom_minimum_size = Vector2(side, side)
	b.icon = icon
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.expand_icon = false
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed", "disabled"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	var g := Panel.new()
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.show_behind_parent = true
	g.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	g.add_theme_stylebox_override("panel", style(radius))
	var m := material()
	g.material = m
	b.add_child(g)
	var set_lift := func():
		m.set_shader_parameter("lift", 0.12 if b.button_pressed or b.is_hovered() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) else (0.06 if b.is_hovered() else 0.0))
	b.mouse_entered.connect(set_lift)
	b.mouse_exited.connect(func(): m.set_shader_parameter("lift", 0.0))
	b.button_down.connect(func(): m.set_shader_parameter("lift", 0.12))
	b.button_up.connect(set_lift)
	return b

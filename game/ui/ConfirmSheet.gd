extends Control
# game/ui/ConfirmSheet.gd — the paper confirmation modal (UI-UX-R2 §3.2 C15),
# built ONCE for every ask (UI-UX-R2 §9.1): the Sổ căn cứ's upgrade/craft/
# sleep sheets and the base bed's "Ngủ đến sáng mai?". One dim, one paper
# sheet, a question and two buttons — "Để sau" left, the real action right
# (focused when there is a focus to grab). Either button frees the sheet;
# the ok side fires `answered(true)` first, so the caller's action runs
# exactly once, after the confirm (AC-11.1's rule, the same for G4's sleep).

signal answered(ok: bool)

const MenuTheme = preload("res://game/menu/RpgMenuTheme.gd")

const INK := Color("2b2016")
const INK_SOFT := Color("422e1d")
const PAPER := Color("b79860")


# Asks inside `parent` (the panel or the HUD root). Call on a fresh instance:
# sheet.ask(parent, text, ok_label) — the caller listens to `answered`.
func ask(parent: Node, text: String, ok_label: String) -> void:
	name = "ConfirmSheet"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(self)
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.07, 0.06, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var sheet := PanelContainer.new()
	sheet.custom_minimum_size = Vector2(480, 200)
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(2)
	sb.border_color = Color("caa254")
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	sheet.add_theme_stylebox_override("panel", sb)
	center.add_child(sheet)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	sheet.add_child(col)
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", 17)
	l.add_theme_color_override("font_color", INK)
	col.add_child(l)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(buttons)
	var later := Button.new()
	later.text = "Để sau"
	MenuTheme.skin(later)
	later.pressed.connect(func(): _answer(false))
	buttons.add_child(later)
	var ok := Button.new()
	ok.text = ok_label
	MenuTheme.skin(ok)
	ok.pressed.connect(func(): _answer(true))
	buttons.add_child(ok)
	if is_inside_tree():
		ok.grab_focus()


func _answer(ok: bool) -> void:
	answered.emit(ok)
	queue_free()

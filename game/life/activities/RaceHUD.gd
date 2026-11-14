extends Control
# game/life/RaceHUD.gd — the race panel (wave 4 Task 2): a compact, dark
# translucent panel at the top centre in the HUD's style (thin border, small
# warm-gold accents), self-contained so the HUD redesign can't break it.
#
#   ĐỔ ĐÈO                      CỔNG 3/12
#   01:05.4                        HẠNG 2/3
#   Kỷ lục 00:58.2 · Vàng ≤ 01:02.0
#
# Plus a big countdown ("3", "2", "1", "Xuất phát!") under it, a red flash
# on the gate counter for "Bỏ lỡ cổng!", and the result lines at the finish.
# Races.gd drives it; nothing here reads the game.

const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.62)
const ACCENT := Color(0.93, 0.8, 0.55)
const DANGER := Color(0.95, 0.42, 0.32)
const GOOD := Color(0.55, 0.85, 0.55)
const BG := Color(0.025, 0.03, 0.03, 0.62)
const EDGE := Color(1, 1, 1, 0.12)
const WIDTH := 300.0

var panel: PanelContainer
var title_label: Label
var gate_label: Label
var time_label: Label
var place_label: Label
var best_label: Label
var result_box: VBoxContainer
var countdown_label: Label
var _flash := 0.0
var _count_fade := 0.0
var _hide_in := -1.0


func _ready() -> void:
	name = "RaceHUD"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style())
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.offset_left = -WIDTH * 0.5
	panel.offset_right = WIDTH * 0.5
	panel.offset_top = 12
	add_child(panel)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 0)
	panel.add_child(box)
	# title row: course name | gate counter
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 12)
	box.add_child(head)
	title_label = _label("", 11, ACCENT, 600, 2)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_label)
	gate_label = _label("", 11, INK, 600, 1)
	head.add_child(gate_label)
	var rule := ColorRect.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.color = Color(ACCENT, 0.35)
	rule.custom_minimum_size = Vector2(0.0, 1.0)
	box.add_child(rule)
	# timer row: time | position
	var mid := HBoxContainer.new()
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(mid)
	time_label = _label("00:00.0", 26, INK, 600)
	time_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(time_label)
	place_label = _label("", 13, ACCENT, 700, 1)
	place_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mid.add_child(place_label)
	best_label = _label("", 12, MUTED, 500)
	box.add_child(best_label)
	result_box = VBoxContainer.new()
	result_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result_box.add_theme_constant_override("separation", 1)
	result_box.visible = false
	box.add_child(result_box)
	# the countdown, big, under the panel
	countdown_label = _label("", 64, INK, 700)
	countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	countdown_label.anchor_left = 0.5
	countdown_label.anchor_right = 0.5
	countdown_label.offset_left = -300
	countdown_label.offset_right = 300
	countdown_label.offset_top = 132
	countdown_label.offset_bottom = 220
	countdown_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	countdown_label.add_theme_constant_override("outline_size", 8)
	countdown_label.modulate.a = 0.0
	add_child(countdown_label)
	visible = false


func _style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = BG
	s.border_color = EDGE
	s.set_border_width_all(1)
	s.set_corner_radius_all(7)
	s.anti_aliasing = true
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 6
	s.content_margin_bottom = 7
	s.shadow_color = Color(0, 0, 0, 0.16)
	s.shadow_size = 4
	s.shadow_offset = Vector2(0, 1)
	return s


func _label(text: String, size: int, colour: Color, weight := 400, spacing := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Segoe UI", "Inter", "Roboto", "Noto Sans", "Arial"])
	f.font_weight = weight
	if spacing > 0:
		var v := FontVariation.new()
		v.base_font = f
		v.spacing_glyph = spacing
		l.add_theme_font_override("font", v)
	else:
		l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	return l


# --- driven by Races.gd -------------------------------------------------------------

func begin(course_name: String, best_text: String) -> void:
	visible = true
	_hide_in = -1.0
	title_label.text = course_name.to_upper()
	best_label.text = best_text
	place_label.text = ""
	time_label.text = "00:00.0"
	time_label.add_theme_color_override("font_color", INK)
	result_box.visible = false
	for c in result_box.get_children():
		c.queue_free()


func set_status(time_text: String, gate_text: String, place_text: String) -> void:
	time_label.text = time_text
	if _flash <= 0.0:
		gate_label.text = gate_text
	place_label.text = place_text


func countdown(text: String) -> void:
	countdown_label.text = text
	countdown_label.modulate.a = 1.0
	countdown_label.add_theme_color_override("font_color", ACCENT if text.length() > 1 else INK)
	_count_fade = 1.1 if text.length() <= 1 else 1.6


func flash_miss(text: String) -> void:
	gate_label.text = text
	gate_label.add_theme_color_override("font_color", DANGER)
	_flash = 1.6


# The finish (or a cancel): the time stays, the lines below list the result.
func show_result(time_text: String, lines: Array, colour := GOOD, hold := 7.0) -> void:
	visible = true
	time_label.text = time_text
	time_label.add_theme_color_override("font_color", colour)
	for c in result_box.get_children():
		c.queue_free()
	for i in lines.size():
		var l := _label(str(lines[i]), 12 if i > 0 else 13, ACCENT if i == 0 else INK, 600 if i == 0 else 500)
		result_box.add_child(l)
	result_box.visible = not lines.is_empty()
	_hide_in = hold


func hide_now() -> void:
	visible = false
	_hide_in = -1.0
	countdown_label.modulate.a = 0.0


func _process(delta: float) -> void:
	if _flash > 0.0:
		_flash -= delta
		if _flash <= 0.0:
			gate_label.add_theme_color_override("font_color", INK)
	if _count_fade > 0.0:
		_count_fade -= delta
		countdown_label.modulate.a = clampf(_count_fade / 0.35, 0.0, 1.0)
	if _hide_in > 0.0:
		_hide_in -= delta
		if _hide_in <= 0.0:
			hide_now()

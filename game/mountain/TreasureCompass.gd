extends Control
# Wave 4, Task 4: the treasure compass (shown while a map fragment is in the
# bag). A small self-contained HUD pill in the wave 4 HUD style (dark
# translucent panel, thin light border, warm-gold accent) near the top
# centre: a gold needle turned toward the next chest, relative to where the
# camera looks, and a rough distance. The needle points at a spot within
# about 12 m of the chest, so "roughly toward" it; inside that ±15 m circle
# it says the chest is somewhere around here.

const INK := Color(0.96, 0.97, 0.95)
const ACCENT := Color(0.93, 0.8, 0.55)
const PANEL_BG := Color(0.025, 0.03, 0.03, 0.58)
const PANEL_EDGE := Color(1, 1, 1, 0.11)
const SIZE := Vector2(214, 38)

var bearing := 0.0 # radians, 0 = straight ahead, + = to the right
var distance := 0.0
var near := false
var title := "Rương báu" # the words before the distance ("" for none: the quest HUD names the quest itself)
var corner = null # a Vector2 (in the parent, from its top-left) to sit there instead of top-centre
var coarse := false # true: "Gần rồi" / "Còn xa" instead of a distance (quest markers of the coarse kind)
var accent := ACCENT # the needle and dial (the map destination uses coral)
var _label: Label
var _style: StyleBoxFlat


func _ready() -> void:
	name = "TreasureCompass" if corner == null else "QuestCompass"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	size = SIZE
	position = Vector2(-SIZE.x * 0.5, 14.0)
	offset_left = -SIZE.x * 0.5
	offset_right = SIZE.x * 0.5
	offset_top = 14.0
	offset_bottom = 14.0 + SIZE.y
	if corner is Vector2:
		place_top_left(corner)
	_style = StyleBoxFlat.new()
	_style.bg_color = PANEL_BG
	_style.border_color = PANEL_EDGE
	_style.set_border_width_all(1)
	_style.set_corner_radius_all(int(SIZE.y * 0.5))
	_style.shadow_color = Color(0, 0, 0, 0.16)
	_style.shadow_size = 6
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_font_size_override("font_size", 14)
	_label.add_theme_color_override("font_color", INK)
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	_label.add_theme_constant_override("shadow_offset_y", 1)
	_label.position = Vector2(46, 0)
	_label.size = Vector2(SIZE.x - 56, SIZE.y)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.clip_text = true
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_label)
	visible = false


func set_bearing(angle: float, dist: float, is_near: bool) -> void:
	bearing = angle
	distance = dist
	near = is_near
	if _label != null:
		_label.text = text_for(title, coarse, dist, near)
	queue_redraw()


# What the pill says. The treasure keeps its old words; a quest passes title ""
# and (for a coarse marker) coarse = true.
static func text_for(title_text: String, is_coarse: bool, dist: float, is_near: bool) -> String:
	var sep := title_text + " · " if title_text != "" else ""
	if is_coarse:
		return sep + ("Gần rồi" if is_near else "Còn xa")
	if is_near:
		return (title_text + " ở quanh đây") if title_text != "" else "Ở quanh đây"
	return sep + "khoảng %d m" % int(maxf(10.0, round(dist / 10.0) * 10.0))


# Moves the pill from its top-centre home to a top-left corner spot (the quest
# HUD keeps it under its line, clear of the treasure pill and the boss bar).
func place_top_left(pos: Vector2) -> void:
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	offset_left = pos.x
	offset_top = pos.y
	offset_right = pos.x + SIZE.x
	offset_bottom = pos.y + SIZE.y


func _draw() -> void:
	draw_style_box(_style, Rect2(Vector2.ZERO, SIZE))
	var c := Vector2(24, SIZE.y * 0.5)
	# the dial
	draw_arc(c, 13.0, 0.0, TAU, 32, Color(accent, 0.45), 1.2, true)
	if near:
		# inside the circle: a pulsing gold ring instead of a needle
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
		draw_circle(c, 4.0 + pulse * 3.0, Color(accent, 0.35 + 0.4 * pulse))
		draw_arc(c, 9.0, 0.0, TAU, 28, Color(accent, 0.9), 1.6, true)
		return
	var dir := Vector2(sin(bearing), -cos(bearing))
	var side := Vector2(-dir.y, dir.x)
	var tip := c + dir * 11.0
	var tail := c - dir * 7.0
	draw_colored_polygon(PackedVector2Array([tip, c + side * 4.2, tail, c - side * 4.2]), Color(0.18, 0.16, 0.12, 0.9))
	draw_colored_polygon(PackedVector2Array([tip, c + side * 3.4, c, c - side * 3.4]), accent)
	draw_circle(c, 1.8, Color(INK, 0.9))


func _process(_delta: float) -> void:
	if visible and near:
		queue_redraw()

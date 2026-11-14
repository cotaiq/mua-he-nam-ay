extends Control
# game/TouchButton.gd — one round on-screen action button (wave 4 HUD):
# the bottom-right Jump / Run / Dodge cluster and the hotbar's tap targets.
# Held by mouse or touch it holds `action` via Input.action_press, released
# on lift, so a click is a tap (Jump → jump, Dodge → roll) and a hold is a
# hold (Run → sprint). Smoked-glass disc, thin bright rim, white glyph, a
# small caption and a key pill on the lower-right edge.

const HudIcons = preload("res://game/HudIcons.gd")
const GOLD := Color(0.93, 0.8, 0.55)

var action := ""
var glyph := ""
var caption := ""
var key_text := ""
var glyph_px := 26
var _pointer := -99
var _hover := false
var _glow := 0.0


func setup(action_name: String, glyph_name: String, caption_text: String, key: String, diameter: float, icon_px: int) -> void:
	action = action_name
	glyph = glyph_name
	caption = caption_text
	key_text = key
	glyph_px = icon_px
	custom_minimum_size = Vector2(diameter, diameter)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_PASS
	tooltip_text = "%s (%s)" % [caption, key]
	mouse_entered.connect(func(): _hover = true)
	mouse_exited.connect(func(): _hover = false)


func pressed() -> bool:
	return _pointer != -99


func _has_point(point: Vector2) -> bool:
	return point.distance_to(size * 0.5) <= size.x * 0.5 + 2.0


func _gui_input(event: InputEvent) -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventScreenTouch:
		if event.pressed and _pointer == -99:
			_down(event.index)
		elif not event.pressed and event.index == _pointer:
			_up()
		else:
			return
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.pressed and _pointer == -99:
			_down(-1)
		elif not event.pressed and _pointer == -1:
			_up()
		else:
			return
		accept_event()


func _down(pointer: int) -> void:
	_pointer = pointer
	if action != "":
		Input.action_press(action)
	queue_redraw()


func _up() -> void:
	_pointer = -99
	if action != "":
		Input.action_release(action)
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		if _pointer != -99:
			_up()


func _process(delta: float) -> void:
	if _pointer != -99 and (get_tree().paused or (_pointer == -1 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))):
		_up()
	# Keyboard presses light the button too, so the cluster doubles as a
	# key legend when played with the keyboard.
	var held := _pointer != -99 or (action != "" and Input.is_action_pressed(action))
	var target := 1.0 if held else (0.45 if _hover else 0.0)
	var g := move_toward(_glow, target, delta * 8.0)
	if not is_equal_approx(g, _glow):
		_glow = g
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := size.x * 0.5 - 1.0
	draw_circle(c + Vector2(0, 1.5), r, Color(0, 0, 0, 0.16), true, -1.0, true)
	draw_circle(c, r, Color(0.03, 0.04, 0.04, 0.56 + 0.1 * _glow).lerp(Color(0.2, 0.16, 0.08, 0.66), _glow * 0.5), true, -1.0, true)
	draw_arc(c, r - 0.5, 0.0, TAU, 72, Color(1, 1, 1, 0.72).lerp(GOLD, _glow), 1.4 + 0.5 * _glow, true)
	var font := get_theme_font("font", "Label")
	var has_caption := caption != "" and size.x >= 54.0
	var icon_y := c.y - (size.x * 0.1 if has_caption else 0.0)
	var t := HudIcons.tex(glyph, glyph_px)
	if t != null:
		var s := Vector2(glyph_px, glyph_px)
		draw_texture_rect(t, Rect2(Vector2(c.x, icon_y) - s * 0.5, s), false, Color(1, 1, 1, 0.95))
	if has_caption and font != null:
		var fs := 11
		var w := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string(font, Vector2(c.x - w * 0.5, icon_y + glyph_px * 0.5 + 11.0), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.86))
	if false and key_text != "" and font != null: # key pills are hidden (the keys are in the tooltip)
		var kfs := 10
		var kw := font.get_string_size(key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, kfs).x
		# the key pill hangs on the rim, lower right, half outside the disc
		var pill := Rect2(Vector2(size.x - kw - 6.0, size.y - 11.0), Vector2(kw + 10.0, 15.0))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.03, 0.04, 0.04, 0.82)
		sb.border_color = Color(1, 1, 1, 0.4)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(7)
		sb.anti_aliasing = true
		draw_style_box(sb, pill)
		draw_string(font, Vector2(pill.position.x + 5.0, pill.position.y + 11.0), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, kfs, Color(1, 1, 1, 0.92))

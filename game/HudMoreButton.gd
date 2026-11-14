extends Control
# game/HudMoreButton.gd — the "..." disc beside the skill fan (W1.8d): a
# smoked-glass 88 px face with three dots, the same recipe as TouchButton so it
# reads as part of the cluster. Tapping it opens the page of the techniques the
# fan does not show; the page closes on a tap outside or on a cast.
# Mouse or touch, no input action: this is a UI button, not a skill.

const GOLD := Color(0.93, 0.8, 0.55)
signal tapped
var _pointer := -99
var _hover := false
var _glow := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	tooltip_text = "Các chiêu khác"
	mouse_entered.connect(func(): _hover = true; queue_redraw())
	mouse_exited.connect(func(): _hover = false; queue_redraw())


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
	tapped.emit()
	queue_redraw()


func _up() -> void:
	_pointer = -99
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		if _pointer != -99:
			_up()


func _process(delta: float) -> void:
	if _pointer != -99 and (get_tree().paused or (_pointer == -1 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))):
		_up()
	var target := 1.0 if _pointer != -99 else (0.45 if _hover else 0.0)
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
	# three dots, the usual "more" mark
	var ink := Color(1, 1, 1, 0.95)
	for dx in [-14.0, 0.0, 14.0]:
		draw_circle(c + Vector2(dx, 0), 3.4, ink, true, -1.0, true)

extends Control
# game/TouchJoystick.gd — bottom-left virtual movement stick (wave 4 HUD).
# Mouse/touch feeds independent touch_move_* actions with analog strength.
# MovementInput merges them with WASD for walking, flying, climbing and vehicles;
# releasing a finger cannot cancel a physical key that is still held. The press is
# accepted, so a drag that starts on the stick never also orbits the camera;
# hovering motion is not accepted and still reaches _unhandled_input.

const DIRS := {"move_right": Vector2.RIGHT, "move_left": Vector2.LEFT, "move_forward": Vector2.UP, "move_back": Vector2.DOWN}
const DEADZONE := 0.14
const SPRINT_AT := 0.97 # thumb this far out (of the travel) holds move_run
# the reference HUD picture's stick (outer radius 82, knob 38 reference px)
const KNOB := 38.0 / 164.0 # knob radius over the control's width
const FILL := Color(0.04, 0.16, 0.2, 0.45)
const KNOB_FILL := Color(0.78, 0.86, 0.88, 0.3)

var vector := Vector2.ZERO # thumb offset, length <= 1 (screen space: up = forward)
var _pointer := -99 # -99 idle, -1 mouse, >= 0 touch index
var _hover := false
var _glow := 0.0
var _held := {}
var _sprinting := false


func _ready() -> void:
	preload("res://game/MovementInput.gd").ensure_touch_actions()
	var needed: bool = preload("res://game/AutoQuality.gd").is_touch_needed()
	visible = needed
	mouse_filter = Control.MOUSE_FILTER_PASS if needed else Control.MOUSE_FILTER_IGNORE
	mouse_entered.connect(func(): _hover = true)
	mouse_exited.connect(func(): _hover = false)


func active() -> bool:
	return _pointer != -99


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		if event.pressed and _pointer == -99 and _inside(event.position):
			_pointer = event.index
			_steer(event.position)
			accept_event()
		elif not event.pressed and event.index == _pointer:
			release()
			accept_event()
	elif event is InputEventScreenDrag:
		if event.index == _pointer:
			_steer(event.position)
			accept_event()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and event.button_index == MOUSE_BUTTON_LEFT:
		if not DisplayServer.is_touchscreen_available() and not preload("res://game/AutoQuality.gd").is_mobile_device():
			return
		if event.pressed and _pointer == -99 and _inside(event.position):
			_pointer = -1
			_steer(event.position)
			accept_event()
		elif not event.pressed and _pointer == -1:
			release()
			accept_event()
	elif event is InputEventMouseMotion and _pointer == -1 and event.device != InputEvent.DEVICE_ID_EMULATION:
		if not DisplayServer.is_touchscreen_available() and not preload("res://game/AutoQuality.gd").is_mobile_device():
			return
		_steer(event.position)
		accept_event()


func _inside(p: Vector2) -> bool:
	return p.distance_to(size * 0.5) <= size.x * 0.5 + 4.0


func _travel() -> float:
	return size.x * 0.5 - size.x * KNOB


# Moves the thumb to `local` (control coordinates) and presses the actions.
func _steer(local: Vector2) -> void:
	preload("res://game/MovementInput.gd").ensure_touch_actions()
	var v := (local - size * 0.5) / maxf(_travel(), 1.0)
	if v.length() > 1.0:
		v = v.normalized()
	vector = v
	var mag := v.length()
	var s := 0.0 if mag < DEADZONE else clampf((mag - DEADZONE) / (0.85 - DEADZONE), 0.0, 1.0)
	var dir := v.normalized() * s if mag > 0.0 else Vector2.ZERO
	for action in DIRS:
		var strength := maxf(0.0, dir.dot(DIRS[action]))
		if strength > 0.01:
			Input.action_press("touch_" + action, strength)
			_held[action] = true
		elif _held.has(action):
			Input.action_release("touch_" + action)
			_held.erase(action)
	# pushed to the rim = sprint (there is no Run button on screen)
	var rim := mag >= SPRINT_AT
	if rim != _sprinting and InputMap.has_action("move_run"):
		_sprinting = rim
		if rim:
			Input.action_press("move_run")
		else:
			Input.action_release("move_run")
	queue_redraw()


func release() -> void:
	for action in _held:
		Input.action_release("touch_" + action)
	_held.clear()
	if _sprinting:
		_sprinting = false
		Input.action_release("move_run")
	_pointer = -99
	vector = Vector2.ZERO
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		if _pointer != -99:
			release()


func _process(delta: float) -> void:
	# the pause menu opened mid-drag, or the mouse button came up where we
	# never saw it: never leave a move key stuck
	if _pointer != -99 and (get_tree().paused or (_pointer == -1 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))):
		release()
	if _pointer == -99:
		var k_x := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
		var k_y := Input.get_action_strength("move_back") - Input.get_action_strength("move_forward")
		var kv := Vector2(k_x, k_y)
		if kv.length() > 1.0:
			kv = kv.normalized()
		vector = vector.lerp(kv, minf(1.0, delta * 12.0))
		queue_redraw()
	var target := 1.0 if _pointer != -99 else (0.55 if _hover else 0.0)
	var g := move_toward(_glow, target, delta * 6.0)
	if not is_equal_approx(g, _glow):
		_glow = g
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	var r := size.x * 0.5 - 0.75
	var a := lerpf(1.0, 1.25, _glow) # brighter while dragged
	draw_circle(c, r, Color(FILL, FILL.a * a), true, -1.0, true)
	draw_arc(c, r, 0.0, TAU, 72, Color(1, 1, 1, 0.55 * a), 1.5, true)
	var thumb_r := size.x * KNOB
	var p := c + vector * _travel()
	draw_circle(p, thumb_r, Color(KNOB_FILL, KNOB_FILL.a * a), true, -1.0, true)
	draw_arc(p, thumb_r, 0.0, TAU, 48, Color(1, 1, 1, 0.5 * a), 1.5, true)

extends "res://tests/TestCase.gd"

func test_joystick_release_preserves_held_d() -> void:
	var stick := preload("res://game/TouchJoystick.gd").new()
	stick.size = Vector2(128, 128)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_D
	key.pressed = true
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	check(Input.get_axis("move_left", "move_right") > 0.9, "D initially moves right")
	stick._steer(Vector2(120, 64))
	stick.release()
	check(Input.get_axis("move_left", "move_right") > 0.9, "releasing joystick must not cancel held D")
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	stick.free()

func test_controller_accepts_touch_movement_and_held_d_after_release() -> void:
	var scene := preload("res://SceneRebuilder.gd").new()
	var controller := preload("res://game/PlayerController.gd").new(scene)
	var stick := preload("res://game/TouchJoystick.gd").new()
	stick.size = Vector2(128, 128)
	stick._steer(Vector2(120, 64))
	check(controller._intent(0.016).moving, "actual controller reads separate touch action")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_D
	key.pressed = true
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	stick.release()
	check(controller._intent(0.016).moving, "controller continues moving with D after joystick release")
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	check(not controller._intent(0.016).moving, "releasing D stops movement; no sticky synthetic key")
	stick.free()
	scene.free()

func test_joystick_left_does_not_cancel_keyboard_right() -> void:
	var stick := preload("res://game/TouchJoystick.gd").new()
	stick.size = Vector2(128, 128)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_D
	key.pressed = true
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	stick._steer(Vector2(120, 64))
	stick._steer(Vector2(8, 64))
	stick.release()
	check(Input.get_axis("move_left", "move_right") > 0.9, "changing stick direction preserves D after release")
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	Input.flush_buffered_events()
	stick.free()

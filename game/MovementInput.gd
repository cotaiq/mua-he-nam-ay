extends RefCounted
## Keyboard and joystick keep independent state; releasing one cannot erase the other.
static func ensure_touch_actions() -> void:
	for action in ["move_left", "move_right", "move_forward", "move_back"]:
		if not InputMap.has_action("touch_" + action):
			InputMap.add_action("touch_" + action, 0.0)

static func strength(action: String) -> float:
	var touch := "touch_" + action
	return maxf(Input.get_action_strength(action), Input.get_action_strength(touch) if InputMap.has_action(touch) else 0.0)

static func axis(negative: String, positive: String) -> float:
	return strength(positive) - strength(negative)

static func pressed(action: String) -> bool:
	return strength(action) > 0.0

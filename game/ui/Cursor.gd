extends RefCounted
# game/ui/Cursor.gd — the game's mouse pointer: the cream arrow with the dark
# outline and gold bevel (assets/ui/cursor_48.png, cut from the artwork the
# user sent; cursor_32 / cursor_64 are the same at other sizes). The tip is
# the hotspot. Used for the plain arrow and for everything a Control would
# show a hand or a drag cursor over, so the pointer never switches back to
# the system one; text fields keep the I-beam. project.godot sets the same
# image for the plain arrow so it shows from the very first frame.

const IMAGE := "res://assets/ui/cursor_48.png"
const HOTSPOT := Vector2(1, 1)
const SHAPES := [Input.CURSOR_ARROW, Input.CURSOR_POINTING_HAND, Input.CURSOR_DRAG,
	Input.CURSOR_CAN_DROP, Input.CURSOR_MOVE, Input.CURSOR_BUSY, Input.CURSOR_WAIT]


static func apply() -> void:
	if DisplayServer.get_name() == "headless" or not ResourceLoader.exists(IMAGE):
		return
	var tex: Texture2D = load(IMAGE)
	for shape: int in SHAPES:
		Input.set_custom_mouse_cursor(tex, shape, HOTSPOT)

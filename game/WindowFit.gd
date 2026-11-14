extends RefCounted
# game/WindowFit.gd — keeps the game window on the screen.
#
# project.godot asks for a 1920x1080 window (the viewport is 1280x720, scaled by
# canvas_items). On a 1920x1080 monitor that window plus its title bar and the
# taskbar does not fit, so the bottom of the HUD (the hotbar) fell off the screen.
# At startup `apply_startup` maximises the window whenever it (with its
# decorations) is larger than the usable screen area; a window that fits is left
# alone. A fullscreen choice (the "Toàn màn hình" switch in the settings, or F11)
# is remembered in user://settings.cfg ([display] fullscreen).
#
# Runs that pin the window themselves (the capture tools and VerifyGame pass
# --position / --resolution, headless runs have no window) are never touched.

const SETTINGS := "user://settings.cfg"
const PINNING_ARGS := ["--position", "--resolution", "--fullscreen", "-f", "--maximized", "-m", "--windowed", "-w", "--headless", "--always-on-top"]


# Pure: does a window of this outer size (decorations included) overflow the usable screen area?
static func overflows(outer: Vector2i, usable: Rect2i) -> bool:
	return outer.x > usable.size.x or outer.y > usable.size.y


# Pure: true when the command line already decides the window (an off-screen capture, a fixed size...).
static func pinned_by(args: PackedStringArray) -> bool:
	for a in args:
		var key: String = str(a).split("=")[0]
		if key in PINNING_ARGS:
			return true
	return false


static func saved_fullscreen() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS) == OK:
		return bool(cfg.get_value("display", "fullscreen", false))
	return false


static func is_fullscreen() -> bool:
	var m := DisplayServer.window_get_mode()
	return m == DisplayServer.WINDOW_MODE_FULLSCREEN or m == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


# Startup: the saved fullscreen choice, else maximise a window that does not fit.
static func apply_startup() -> void:
	if DisplayServer.get_name() == "headless" or pinned_by(OS.get_cmdline_args()):
		return
	if saved_fullscreen():
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	fit_to_screen()


# Maximises the window when it does not fit the usable area of its screen.
static func fit_to_screen() -> bool:
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		return false
	var screen := DisplayServer.window_get_current_screen()
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var outer := DisplayServer.window_get_size_with_decorations()
	if overflows(outer, usable):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
		return true
	return false


# The settings switch and F11. Leaving fullscreen goes back to a window that fits.
static func set_fullscreen(on: bool) -> void:
	if on:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		fit_to_screen()
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	cfg.set_value("display", "fullscreen", on)
	cfg.save(SETTINGS)

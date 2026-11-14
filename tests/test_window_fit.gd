extends "res://tests/TestCase.gd"
# A 1920x1080 window with a title bar does not fit a 1920x1080 monitor's usable
# area (the taskbar takes 40 px): the game maximises it. Pinned runs are left alone.

const WindowFit = preload("res://game/WindowFit.gd")


func test_overflow_rule() -> void:
	var usable := Rect2i(0, 0, 1920, 1040) # 1080p minus the taskbar
	check(WindowFit.overflows(Vector2i(1920, 1111), usable), "1920x1080 + title bar overflows a 1080p screen")
	check(not WindowFit.overflows(Vector2i(1280, 751), usable), "1280x720 + title bar fits it")
	check(not WindowFit.overflows(Vector2i(1920, 1040), usable), "an exact fit stays")
	var laptop := Rect2i(0, 0, 1366, 728) # 1366x768 minus the taskbar
	check(WindowFit.overflows(Vector2i(1280, 751), laptop), "1280x720 + title bar overflows a 1366x768 laptop")
	check(WindowFit.overflows(Vector2i(1920, 1111), laptop), "so does the default 1920x1080")
	check(not WindowFit.overflows(Vector2i(1280, 720), Rect2i(0, 0, 2560, 1400)), "a 1440p screen fits the default")


func test_runs_that_pin_the_window_are_left_alone() -> void:
	check(WindowFit.pinned_by(PackedStringArray(["--path", "D:/game", "--position", "-4000,-4000"])), "--position (captures, VerifyGame)")
	check(WindowFit.pinned_by(PackedStringArray(["--resolution", "960x540"])), "--resolution")
	check(WindowFit.pinned_by(PackedStringArray(["--resolution=960x540"])), "--resolution=")
	check(WindowFit.pinned_by(PackedStringArray(["--headless"])), "--headless")
	check(WindowFit.pinned_by(PackedStringArray(["--fullscreen"])), "--fullscreen")
	check(not WindowFit.pinned_by(PackedStringArray(["--path", "D:/game", "--", "--fresh"])), "a normal run is fitted")
	check(not WindowFit.pinned_by(PackedStringArray([])), "no arguments: fitted")


func test_headless_never_touches_the_window() -> void:
	var before := DisplayServer.window_get_mode()
	WindowFit.apply_startup()
	check(DisplayServer.window_get_mode() == before, "the headless test run keeps its window mode")

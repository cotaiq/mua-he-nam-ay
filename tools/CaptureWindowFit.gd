extends "res://tools/CaptureWorld.gd"
# Window fit: shows the HUD at the window sizes a player really has (1280x720,
# 1920x1080 maximised minus the title bar and taskbar, 1366x768 maximised) and
# prints whether the hotbar and the top clusters stay inside the visible area.
# Also prints what WindowFit sees (usable screen rect, outer window size).
# The window stays off-screen (--position -4000,-4000): WindowFit itself is not
# applied here (pinned run); only its decision is printed.
# PNGs to artifacts/vfx_wave/window_fit/
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureWindowFit.gd -- --fresh

const SIZES := [["1280x720", Vector2i(1280, 720)], ["1920x1009", Vector2i(1920, 1009)], ["1366x728", Vector2i(1366, 728)], ["1920x1080", Vector2i(1920, 1080)]]


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _run() -> void:
	var WF = preload("res://game/WindowFit.gd")
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	scene.combat.invulnerable_until = 1e9
	await _wait_s(4.0)
	var usable := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
	print("WINFIT usable=", usable, " window=", DisplayServer.window_get_size(), " with decorations=", DisplayServer.window_get_size_with_decorations(), " overflows=", WF.overflows(DisplayServer.window_get_size_with_decorations(), usable), " pinned=", WF.pinned_by(OS.get_cmdline_args()))
	print("WINFIT mode=", DisplayServer.window_get_mode(), " pos=", DisplayServer.window_get_position(), " screen=", DisplayServer.window_get_current_screen(), " screen size=", DisplayServer.screen_get_size(), " scale=", DisplayServer.screen_get_scale(), " dpi=", DisplayServer.screen_get_dpi(), " content_scale_size=", root.content_scale_size, " mode=", root.content_scale_mode, " aspect=", root.content_scale_aspect, " min=", DisplayServer.window_get_min_size(), " max=", DisplayServer.window_get_max_size(), " cmd=", OS.get_cmdline_args())
	var dir := DirAccess.open("res://artifacts")
	if not dir.dir_exists("vfx_wave"):
		dir.make_dir("vfx_wave")
	dir = DirAccess.open("res://artifacts/vfx_wave")
	if not dir.dir_exists("window_fit"):
		dir.make_dir("window_fit")
	for def in SIZES:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(def[1])
		await _frames(6)
		await _wait_s(0.8)
		var vis: Rect2 = root.get_visible_rect()
		var hud = scene.get_node_or_null("HUD")
		var hb = hud.combat_hud.hotbar if hud != null and hud.combat_hud != null else null
		var hb_rect := Rect2()
		if hb != null:
			hb_rect = hb.get_global_rect()
		print("WINFIT ", def[0], " window=", DisplayServer.window_get_size(), " visible=", vis, " canvas_transform=", root.get_final_transform(), " hotbar=", hb_rect, " bottom_inside=", hb_rect.end.y <= vis.end.y)
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		print("WINFIT ", def[0], " image=", image.get_size(), " saved=", image.save_png(ProjectSettings.globalize_path("res://artifacts/vfx_wave/window_fit/%s.png" % def[0])) == OK)
	quit(0)

extends "res://tools/CaptureWorld.gd"
# Plan 6 S2, checked on screen: the dialogue box over the village. A spoken
# line (Tí, then Mẹ with {player}), a long line, a cast speaker and a narrator
# line on the dimmed screen. PNGs to artifacts/dialogue/.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureDialogue.gd -- --fresh


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _snap(name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var dir := DirAccess.open("res://artifacts")
	if dir != null and not dir.dir_exists("dialogue"):
		dir.make_dir("dialogue")
	var path := ProjectSettings.globalize_path("res://artifacts/dialogue/%s.png" % name)
	print("CAPTURED ", path, " ", image.get_size(), " ok=", image.save_png(path) == OK)


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	await _wait_s(4.0)
	var D = load("res://game/story/Dialogue.gd")
	var d = D.new()
	root.add_child(d)
	d.setup(scene)
	scene.core.set_at("profile/name", "Nam")
	var cast := {"co_lan": {"name": "Cô Lan", "color": "#c0524a"}}
	d.call("play", [
		{"who": "ti", "text": "Này {player}, ra sân bóng đi! Hôm nay bọn mình đá trận quyết định."},
		{"who": "me", "text": "Con ơi, nhớ mang nón nhé. Trời nắng lắm, đừng chạy ra ngoài đường cái, nghe chưa? Về sớm ăn cơm với Mẹ và Bà."},
		{"who": "co_lan", "text": "Cả lớp trật tự nào."},
		{"who": "narrator", "text": "Ngày ấy, cả làng chỉ có một cái giếng, và ai đi ngang cũng dừng lại uống một ngụm nước mát."},
	], cast)
	print("LOCKED while playing: ", scene.movement_locked)
	await _wait_s(0.3)
	await _snap("line_typing")
	d.press()
	await _wait_s(0.2)
	await _snap("line_ti")
	d.press()
	d.press()
	d.tick(5.0)
	await _wait_s(0.3)
	await _snap("line_me_long")
	d.press()
	d.press()
	await _wait_s(0.3)
	await _snap("line_cast")
	d.press()
	d.press()
	d.tick(5.0)
	await _wait_s(1.0)
	await _snap("line_narrator")
	d.press()
	d.press()
	await _wait_s(0.2)
	print("PLAYING after last: ", d.is_playing(), " LOCKED: ", scene.movement_locked)
	quit(0)

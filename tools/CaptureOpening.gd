extends "res://tools/CaptureWorld.gd"
# Plan 6 S4, checked on screen: the new-game opening. The narrator's first line on
# black, the character creation with a boy and with a girl (plus a close-up of the
# preview), Mẹ's wake-up line, and the player model in the village as a girl and
# as a boy. PNGs to artifacts/opening/.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureOpening.gd -- --fresh --opening
#   (--fresh keeps the real save untouched; --opening makes the opening run anyway)


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _snap(name: String, crop := Rect2i()) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if crop.size.x > 0:
		image = image.get_region(crop)
	var dir := DirAccess.open("res://artifacts")
	if dir != null and not dir.dir_exists("opening"):
		dir.make_dir("opening")
	var path := ProjectSettings.globalize_path("res://artifacts/opening/%s.png" % name)
	print("CAPTURED ", path, " ", image.get_size(), " ok=", image.save_png(path) == OK)


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 30, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	await _wait_s(2.0)
	var op = scene.opening
	print("OPENING node: ", op, " phase: ", op.phase() if op != null else "-", " LOCKED: ", scene.movement_locked)
	if op == null:
		print("no opening was started (is --opening on the command line?)")
		quit(1)
		return
	# the narration: the first line at full strength, then a later one
	op.tick(1.6)
	await _wait_s(0.3)
	await _snap("01_line_1")
	op.press()
	op.tick(1.5)
	op.press()
	op.tick(1.6)
	await _wait_s(0.3)
	await _snap("02_line_3")
	op.skip_intro()
	op.tick(0.1)
	await _wait_s(2.0)
	print("phase after Esc: ", op.phase())
	var cc = op.creation()
	print("preview built: ", cc.preview_ready())
	await _wait_s(1.0)
	await _snap("03_create_empty")
	cc.set_name_text("Minh Khôi")
	await _wait_s(1.0)
	await _snap("04_create_boy")
	cc.select_gender("girl")
	cc.set_name_text("Ngọc Lan")
	await _wait_s(1.0)
	await _snap("05_create_girl")
	# a close-up of the preview frame (the left panel), for the girl and the boy
	var pr: Rect2 = cc._viewport.get_parent().get_global_rect().grow(8.0) # the preview frame, whatever the window size
	var crop := Rect2i(int(pr.position.x), int(pr.position.y), int(pr.size.x), int(pr.size.y))
	await _snap("06_preview_girl", crop)
	cc.select_gender("boy")
	await _wait_s(0.6)
	await _snap("07_preview_boy", crop)
	# the head close up, three hair styles for the girl
	var cam: Camera3D = cc.preview_camera()
	var full_pos := cam.position
	cam.fov = 12.0
	cam.look_at_from_position(Vector3(0.0, 1.15, 3.5), Vector3(0.0, 1.05, 0.0))
	var rc = scene.realism.characters
	for style in ["Hair_Buns", "Hair_Long", "Hair_SimpleParted"]:
		rc.set_child_gender(cc._info, style != "Hair_SimpleParted", style)
		await _wait_s(0.5)
		await _snap("06b_head_%s" % style, crop)
	cam.fov = 27.0
	cam.look_at_from_position(full_pos, Vector3(0.0, 0.66, 0.0))
	cc.select_gender("girl")
	cc.select_gender("boy")
	# a bad name is refused with a message
	cc.set_name_text("Nam!")
	await _wait_s(0.4)
	await _snap("08_create_bad_name")
	# the real thing: a girl called Ngọc Lan
	cc.set_name_text("Ngọc Lan")
	cc.select_gender("girl")
	await _wait_s(0.3)
	var ok: bool = await cc.confirm()
	print("confirm: ", ok, " name=", scene.core.get_at("profile/name"), " gender=", scene.core.get_at("profile/gender"))
	# the black lifts: step the reveal quickly, then Mẹ speaks
	var guard := 0
	while op.phase() != "wake" and guard < 200:
		op.tick(0.1)
		await process_frame
		guard += 1
	print("phase: ", op.phase(), " LOCKED: ", scene.movement_locked)
	var d = op.dialogue()
	await _wait_s(2.0)
	if d != null:
		d.tick(3.0)
	await _wait_s(0.4)
	await _snap("09_mother_wakes")
	if d != null:
		d.skip()
	await _wait_s(1.0)
	print("done phase: ", op.phase() if is_instance_valid(op) else "freed", " LOCKED: ", scene.movement_locked)
	# the model in the village, from the front
	scene.free_cam = {}
	var p: Vector3 = scene.player.position
	var fwd: Vector3 = scene.player_visual.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	for g in ["girl", "boy"]:
		scene.apply_player_gender(g)
		await _wait_s(0.5)
		scene.free_cam = _safe_cam(scene, p + fwd * 2.4 + Vector3(0, 1.15, 0), p + Vector3(0, 0.85, 0))
		await _wait_s(0.6)
		await _snap("10_player_%s_front" % g)
		scene.free_cam = _safe_cam(scene, p - fwd * 2.4 + Vector3(0, 1.15, 0), p + Vector3(0, 0.85, 0))
		await _wait_s(0.5)
		await _snap("11_player_%s_back" % g)
	quit(0)

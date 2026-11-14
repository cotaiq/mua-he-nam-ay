extends "res://tools/CaptureWorld.gd"
# Plan 3 Q3, checked on screen: every quest-giver spot (notice board, elder's
# door, police post, vet, forestry, post office, community hall) from the
# street and from close by, and the offer panel. PNGs to artifacts/givers/.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureGivers.gd -- --fresh [--only=id,id]
# (extra offsets: --dx=, --dz= shift the wide camera for tuning)


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _snap(scene, name: String, cam_pos: Vector3, look: Vector3) -> void:
	scene.free_cam = _safe_cam(scene, cam_pos, look)
	await _frames(4)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var dir := DirAccess.open("res://artifacts")
	if dir != null and not dir.dir_exists("givers"):
		dir.make_dir("givers")
	var path := ProjectSettings.globalize_path("res://artifacts/givers/%s.png" % name)
	print("CAPTURED ", path, " ok=", image.save_png(path) == OK)


# Four views (N, E, S, W of `p`) on one 1920x1080 sheet, with a red pole at
# the giver's pos and a blue one where its sign hangs: for finding the door.
func _orbit(scene, name: String, p: Vector3, sign_at, dist: float) -> void:
	var marks: Array = []
	for pair in [[p, Color(1, 0, 0)], [sign_at, Color(0.1, 0.3, 1)]]:
		if pair[0] == null:
			continue
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.04
		cm.bottom_radius = 0.04
		cm.height = 4.0
		mi.mesh = cm
		var m := StandardMaterial3D.new()
		m.albedo_color = pair[1]
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mi.material_override = m
		scene.scene_root.add_child(mi)
		mi.global_position = Vector3(pair[0].x, p.y + 2.0, pair[0].z)
		marks.append(mi)
	var sheet := Image.create(1920, 1080, false, Image.FORMAT_RGB8)
	var dirs := [Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(-1, 0, 0)]
	for i in 4:
		scene.free_cam = _safe_cam(scene, p + dirs[i] * dist + Vector3(0, 3.2, 0), p + Vector3(0, 1.4, 0))
		await _frames(4)
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		img.convert(Image.FORMAT_RGB8)
		img.resize(960, 540)
		sheet.blit_rect(img, Rect2i(0, 0, 960, 540), Vector2i((i % 2) * 960, (i / 2) * 540))
	print("ORBIT ", name, " sheet ok=", sheet.save_png(ProjectSettings.globalize_path("res://artifacts/givers/%s.png" % name)) == OK)
	for mi in marks:
		mi.queue_free()


func _run() -> void:
	var only := []
	var orbit := false
	var dist := 8.0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7).split(",")
		if a == "--orbit":
			orbit = true
		if a.begins_with("--dist="):
			dist = float(a.substr(7))
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	await _wait_s(4.0)
	var gv = scene.givers
	print("GIVERS built=", gv._built, " npcs=", gv._npcs.keys(), " sheets=", gv._sheets.size())
	var hud_layers: Array = scene.find_children("", "CanvasLayer", true, false)
	for n in hud_layers:
		n.visible = false
	for e in gv.entries:
		var id := str(e.id)
		if id == "me" or (not only.is_empty() and not (id in only)):
			continue
		var p: Vector3 = gv.pos_of(id)
		if orbit:
			scene.player.position = p + Vector3(0, 1.0, 5.0)
			scene.notify_teleport()
			await _wait_s(1.0)
			await _orbit(scene, id + "_orbit", p, gv.sign_ats.get(id), dist)
			continue
		var out := Vector3(sin(float(e.yaw)), 0.0, cos(float(e.yaw)))
		var side := Vector3(out.z, 0.0, -out.x)
		scene.player.position = p + out * 6.0 + Vector3(0, 1.0, 0)
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		await _wait_s(1.5)
		var target := p + Vector3(0, 1.7, 0)
		await _snap(scene, id + "_wide", p + out * 7.5 + side * 2.0 + Vector3(0, 2.4, 0), p + Vector3(0, 1.6, 0))
		await _snap(scene, id + "_close", p + out * 3.6 + side * 0.8 + Vector3(0, 1.8, 0), target)
		if gv.sign_ats.has(id):
			var so := out
			if e.has("sign_yaw"):
				so = Vector3(sin(float(e.sign_yaw)), 0.0, cos(float(e.sign_yaw)))
			var sa: Vector3 = gv.sign_ats[id]
			await _snap(scene, id + "_sign", sa + so * 4.5 + Vector3(0, -0.6, 0), sa)
		await _snap(scene, id + "_side", p + side * 5.0 + out * 2.0 + Vector3(0, 1.7, 0), p + Vector3(0, 1.4, 0))
	if orbit:
		quit(0)
		return
	# the offer panel: the elder's list with the test quests, the police post
	# with nothing on offer (greeting)
	if only.is_empty() or "panel" in only:
		for n in hud_layers:
			n.visible = true
		scene.service.set_meta("include_test", true)
		scene.quest_tracker.refresh_defs()
		# ông trưởng thôn took over this spot (plan 3, Q5): the same offers, his panel
		var el = scene.elder
		var p: Vector3 = el.spot()
		scene.player.position = p + Vector3(1.5, 1.0, 0.0)
		scene.notify_teleport()
		await _wait_s(1.5)
		print("PANEL elder prompt='", el.prompt(), "' givers prompt='", gv.prompt(), "' interact=", el.interact())
		await _wait_s(0.5)
		await _snap(scene, "panel_offers", p + Vector3(4.5, 2.2, 3.0), p + Vector3(0, 1.6, 0))
		el.close_panel()
		var q: Vector3 = gv.pos_of("bang_tin")
		scene.player.position = q + Vector3(-1.0, 1.0, 0.0)
		scene.notify_teleport()
		await _wait_s(1.0)
		print("PANEL board prompt='", gv.prompt(), "' interact=", gv.interact(), " sheets visible=", gv._sheets.filter(func(s): return s.visible).size())
		await _wait_s(0.5)
		await _snap(scene, "panel_board", q + Vector3(-4.5, 2.0, 2.0), q + Vector3(0, 1.5, 0))
		gv.close_panel()
		var c: Vector3 = gv.pos_of("cong_an")
		scene.player.position = c + Vector3(0.0, 1.0, 1.2)
		scene.notify_teleport()
		await _wait_s(1.0)
		print("PANEL cong_an prompt='", gv.prompt(), "' interact=", gv.interact())
		await _wait_s(0.5)
		await _snap(scene, "panel_greet", c + Vector3(2.5, 1.9, 4.5), c + Vector3(0, 1.5, 0))
		gv.close_panel()
	# ông trưởng thôn (Q5): by day on his stool, the hint panel with the thinking
	# line and the answer, the night knock
	if only.is_empty() or "elder" in only:
		var el = scene.elder
		var ep: Vector3 = el.spot()
		print("ELDER built=", el._built, " seated=", el.seated, " spot=", ep, " door=", el.door())
		var eyaw: float = el._yaw()
		var eout := Vector3(sin(eyaw), 0.0, cos(eyaw))
		var eside := Vector3(eout.z, 0.0, -eout.x)
		for n in hud_layers:
			n.visible = false
		scene.player.position = ep + eout * 6.0 + Vector3(0, 1.0, 0)
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		await _wait_s(1.5)
		await _snap(scene, "elder_wide", ep + eout * 7.0 + eside * 2.0 + Vector3(0, 2.3, 0), ep + Vector3(0, 1.0, 0))
		await _snap(scene, "elder_mid", ep + eout * 3.2 + eside * 0.6 + Vector3(0, 1.5, 0), ep + Vector3(0, 0.9, 0))
		await _snap(scene, "elder_close", ep + eout * 1.5 + eside * 0.2 + Vector3(0, 1.35, 0), ep + Vector3(0, 1.0, 0))
		await _snap(scene, "elder_side", ep + eside * 2.4 + eout * 0.6 + Vector3(0, 1.1, 0), ep + Vector3(0, 0.85, 0))
		for n in hud_layers:
			n.visible = true
		scene.player.position = ep + eout * 1.6 + Vector3(0, 1.0, 0)
		scene.notify_teleport()
		await _wait_s(1.0)
		print("ELDER prompt='", el.prompt(), "' interact=", el.interact())
		el.think_delay = 5.0
		el.ask_topic("hang_bi_mat")
		await _wait_s(0.6)
		await _snap(scene, "elder_panel_thinking", ep + eout * 5.0 + eside * 1.5 + Vector3(0, 1.8, 0), ep + Vector3(0, 1.1, 0))
		el.think_delay = 0.0
		await el.ask_topic("hang_bi_mat")
		await _wait_s(0.4)
		await _snap(scene, "elder_panel_answer", ep + eout * 5.0 + eside * 1.5 + Vector3(0, 1.8, 0), ep + Vector3(0, 1.1, 0))
		await el.ask_topic("hang_bi_mat")
		await el.ask_topic("hang_bi_mat")
		await _wait_s(0.4)
		print("ELDER third ask: ", el._speech_text)
		await _snap(scene, "elder_panel_third", ep + eout * 5.0 + eside * 1.5 + Vector3(0, 1.8, 0), ep + Vector3(0, 1.1, 0))
		el.close_panel()
		scene.clock.preview_night(true)
		await _wait_s(1.5)
		scene.player.position = el.door() + eout * 1.0 + Vector3(0, 1.0, 0)
		scene.notify_teleport()
		await _wait_s(1.0)
		print("ELDER night prompt='", el.prompt(), "' interact=", el.interact())
		await _wait_s(0.5)
		await _snap(scene, "elder_night", el.door() + eout * 4.0 + eside * 1.0 + Vector3(0, 1.8, 0), ep + Vector3(0, 0.9, 0))
	quit(0)

extends "res://tools/CaptureWorld.gd"
# Market (chợ) captures to artifacts/world/market_*.png, plus the follow
# camera's default distance.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureMarket.gd


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	var town = scene.world_town
	await _frames(400)
	var sp: Vector3 = scene.player.position
	await _shot(scene, "village_grade", sp + Vector3(-9.0, 4.5, 12.0), sp + Vector3(6.0, 1.0, -20.0))
	scene.free_cam = {}
	var t0 := Time.get_ticks_msec()
	while not town.plan_ready and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	scene._quick_travel(3)
	await _frames(2)
	var p: Vector3 = scene.player.position
	await _settle_at(scene, p.x, p.z, 40000)
	var t1 := Time.get_ticks_msec()
	while (town.busy() or town.market_info.is_empty()) and Time.get_ticks_msec() - t1 < 40000:
		await process_frame
	await _frames(240)
	print("MARKET info vendors=%d aisles=%d  fps=%.0f" % [town.market_info.get("vendors", []).size(), town.market_info.get("aisles", []).size(), Engine.get_frames_per_second()])
	# the follow camera as the player sees it
	scene.free_cam = {}
	await _frames(30)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/world/market_follow.png"))
	var lot: Dictionary = {}
	for l: Dictionary in scene.world_terrain.meta.get("lots", []):
		if String(l.get("kind", "")) == "market":
			lot = l
	var b := Basis(Vector3.UP, float(lot.yaw))
	var c: Vector3 = town.market_info.centre
	await _shot(scene, "market_gate", c + b * Vector3(-6.0, 2.2, -32.0), c + b * Vector3(0.0, 4.0, -10.0))
	await _shot(scene, "market_aisle", c + b * Vector3(-18.0, 1.65, -8.8), c + b * Vector3(10.0, 1.2, -8.8))
	await _shot(scene, "market_cross", c + b * Vector3(0.0, 1.7, -12.5), c + b * Vector3(0.0, 1.5, 10.0))
	await _shot(scene, "market_stall", c + b * Vector3(-7.5, 1.5, -2.6), c + b * Vector3(-5.0, 0.8, -1.5))
	await _shot(scene, "market_stall2", c + b * Vector3(8.0, 1.5, 8.5), c + b * Vector3(10.0, 0.8, 10.5))
	await _shot(scene, "market_aerial", c + b * Vector3(-45.0, 30.0, -45.0), c)
	await _shot(scene, "market_side", c + b * Vector3(-33.0, 1.7, -14.0), c + b * Vector3(-27.0, 1.2, 8.0))
	scene._quick_travel(5)
	await _frames(2)
	var bp: Vector3 = scene.player.position
	await _settle_at(scene, bp.x, bp.z, 40000)
	await _frames(300)
	scene.free_cam = {}
	await _frames(30)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/world/beach_follow.png"))
	if "grade" in OS.get_cmdline_user_args():
		var env: Environment = scene.realism.env
		var variants := [
			["A_now", Environment.TONE_MAPPER_FILMIC, 8.0, 0.98, 1.14, 1.45, 0.6],
			["B_aces", Environment.TONE_MAPPER_ACES, 6.0, 0.92, 1.08, 1.3, 0.6],
			["C_aces_clear", Environment.TONE_MAPPER_ACES, 6.0, 0.92, 1.1, 1.35, 0.25],
			["D_filmic_vivid", Environment.TONE_MAPPER_FILMIC, 4.0, 0.95, 1.2, 1.7, 0.25],
		]
		for v: Array in variants:
			env.tonemap_mode = v[1]
			env.tonemap_white = v[2]
			scene.realism.set("grade_exposure", v[3])
			env.tonemap_exposure = v[3]
			env.adjustment_contrast = v[4]
			env.adjustment_saturation = v[5]
			env.fog_aerial_perspective = v[6]
			await _shot(scene, "grade_%s_gate" % v[0], c + b * Vector3(-6.0, 2.2, -32.0), c + b * Vector3(0.0, 4.0, -10.0))
			await _shot(scene, "grade_%s_aerial" % v[0], c + b * Vector3(-45.0, 30.0, -45.0), c)
	quit()

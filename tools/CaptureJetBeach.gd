extends "res://tools/CaptureWorld.gd"
# Cầu nước on the beach (the outer world, where the jet used to fly up into the
# air): casts it at the first resort and shoots it from the side.
#   godot --path D:/game --position -4000,-4000 --script res://tools/CaptureJetBeach.gd -- --fresh --no-opening
# PNGs: artifacts/skills/jet_beach_<i>.png

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/skills"))
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	scene.skills.ranks["water_bridge"] = 3
	var r: Dictionary = scene.world_terrain.meta.get("resorts", [])[0]
	var c := Vector2(float(r.x), float(r.z))
	# out on the sand: 30 m toward the sea (the shore gradient, as CaptureBeach)
	var sea := Vector2.ZERO
	for a in 16:
		var d := Vector2(cos(TAU * a / 16.0), sin(TAU * a / 16.0))
		if scene.world_terrain.height(c.x + d.x * 150.0, c.y + d.y * 150.0) < -0.5:
			sea += d
	sea = sea.normalized() if sea.length() > 0.01 else Vector2(1, 0)
	c += sea * 30.0
	await _settle_at(scene, c.x, c.y, 40000)
	await _frames(60)
	var y: float = scene._ground_height(c.x, c.y)
	var p := Vector3(c.x, y + 0.1, c.y)
	scene.player.position = p
	scene.notify_teleport()
	await _frames(30)
	p = scene.player.global_position
	scene.heading_angle = atan2(sea.x, sea.y) # out to sea: nothing in the way
	scene.cam_yaw = scene.heading_angle
	await _frames(5)
	scene.stats.chi = 999.0
	scene.player_skills._water_bridge()
	var jet = scene.get_meta("water_jet") if scene.has_meta("water_jet") else null
	if jet != null:
		print("JET plan drop=%.2f end=%s reach=%.1f stopped=%s player=%s" % [jet.last_plan.drop, str(jet.last_plan.end), jet.last_plan.reach, jet.last_plan.stopped, str(p)])
	var i := 0
	for t in [0.15, 0.4]:
		var t0 := Time.get_ticks_msec()
		Engine.time_scale = 1.0
		while Time.get_ticks_msec() - t0 < int(t * 1000.0) - (150 if i > 0 else 0):
			await process_frame
		Engine.time_scale = 0.001
		var f := Vector3(sin(scene.heading_angle), 0.0, cos(scene.heading_angle))
		var side := Vector3(f.z, 0.0, -f.x)
		scene.free_cam = {"pos": p - f * 4.0 + side * 3.0 + Vector3(0.0, 2.2, 0.0), "look": p + f * 4.0 + Vector3(0.0, 0.8, 0.0)}
		await _frames(3)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/skills/jet_beach_%d.png" % i))
		print("JET shot ", i)
		i += 1
	Engine.time_scale = 1.0
	quit()

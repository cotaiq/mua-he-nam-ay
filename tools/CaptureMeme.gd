extends "res://tools/CaptureWorld.gd"
# tools/CaptureMeme.gd — Bồn cầu nhảy and Chú Camera on screen: a toilet on
# the north lawn (front close-up), Chú Camera called in (running, then
# filming from a safe distance, then a close-up of him), and the flush.
# PNGs in artifacts/meme/.
#   godot --position -4000,-4000 --path D:/game --script res://tools/CaptureMeme.gd -- --fresh --no-opening


func _snap(scene, name: String, pos: Vector3, look: Vector3) -> void:
	scene.free_cam = {"pos": pos, "look": look}
	await _frames(3)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("res://artifacts/meme/%s.png" % name)
	print("SHOT ", name)


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 120000:
		await process_frame
		var gc = scene.get("ground_cover")
		if gc == null or bool(gc.get("done")):
			break
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	var spot := Vector3(-6.0, 0.0, 74.0)
	scene.player.position = Vector3(spot.x, scene._ground_height(spot.x, spot.z - 8.0) + 0.5, spot.z - 8.0)
	scene.notify_teleport()
	await _frames(90)
	var e = scene.enemies.spawn("toilet", Vector3(spot.x, scene._ground_height(spot.x, spot.z), spot.z))
	e.set_physics_process(false) # hold it still for the portrait
	e.rotation.y = PI # facing the child (south)
	await _frames(20)
	var g: Vector3 = e.global_position
	await _snap(scene, "toilet_front", g + Vector3(0.6, 1.0, -2.6), g + Vector3(0, 0.6, 0))
	await _snap(scene, "toilet_side", g + Vector3(2.6, 1.0, 0.4), g + Vector3(0, 0.6, 0))
	e.set_physics_process(true)
	e._set_state(e.State.CHASE)
	scene.camera_crew.call_in(e)
	var man: Node3D = scene.camera_crew.agent.node
	await _frames(70)
	var m: Vector3 = man.global_position
	await _snap(scene, "camera_running", m + Vector3(3.5, 2.0, 3.5), (m + e.global_position) * 0.5 + Vector3(0, 0.8, 0))
	var t := 0
	while scene.camera_crew.agent.get("state", "") != "film" and t < 400:
		await process_frame
		t += 1
	await _frames(40)
	m = man.global_position
	var fwd := Vector3(sin(man.rotation.y), 0.0, cos(man.rotation.y))
	var side := fwd.cross(Vector3.UP)
	await _snap(scene, "camera_film", m + side * 3.2 + Vector3(0, 1.4, 0) + fwd * 0.8, m + fwd * 0.8 + Vector3(0, 1.0, 0))
	await _snap(scene, "camera_face", m + fwd * 2.4 + Vector3(0, 1.6, 0), m + Vector3(0, 1.5, 0))
	if e.is_alive():
		e.take_hit(10000.0, Vector3.ZERO, {})
	await _frames(25)
	g = e.global_position
	await _snap(scene, "toilet_flush", g + Vector3(1.5, 1.6, -3.0), g + Vector3(0, 0.3, 0))
	print("MEME texts ok, crew state ", scene.camera_crew.agent.get("state", "gone"))
	quit(0)

extends "res://tools/CaptureWorld.gd"
# A train ticket bought and ridden end to end: to the first station's ticket
# window, the options and the fare, board when the train stops, ride, hurry,
# get off at the destination. Shots: train_trip_*.png.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureTrainTrip.gd -- --fresh


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(20)
	scene.combat.invulnerable_until = 1e9
	var rw = scene.railway
	var st0: Dictionary = rw.stations[0]
	var ticket: Vector3 = st0.ticket
	await _settle_at(scene, ticket.x, ticket.z)
	scene.player.global_position = ticket + Vector3(0, 0.5, 0)
	scene.notify_teleport()
	await _frames(20)
	print("TRIP prompt at the window: ", scene._prompt())
	var opts: Array = rw.options(0)
	print("TRIP options: ", opts.map(func(o): return [rw.stations[int(o[0])].name, o[1], int(o[2])]))
	var coins0: int = scene.inventory.coins
	rw.trip_from = 0
	rw._buy(opts[0])
	print("TRIP bought: %d -> %d xu, trip=%s, to %s" % [coins0, scene.inventory.coins, rw.trip, rw.stations[rw.trip_to].name])
	var t0 := Time.get_ticks_msec()
	while rw.trip == "wait" and Time.get_ticks_msec() - t0 < 180000:
		await process_frame
	print("TRIP boarded after %d s, trip=%s" % [(Time.get_ticks_msec() - t0) / 1000, rw.trip])
	await _frames(90)
	var tr: Dictionary = rw.trip_train
	if not tr.is_empty():
		var loco: Node3D = tr.cars[0].node
		scene.free_cam = {}
		await _shot(scene, "train_trip_riding", loco.global_position + loco.global_transform.basis * Vector3(-9.0, 5.0, 20.0), loco.global_position + Vector3(0, 2, -15))
	await _frames(300)
	print("TRIP riding: speed %.1f, prompt %s" % [float(tr.get("speed", 0.0)), scene._prompt()])
	rw._hurry()
	var t1 := Time.get_ticks_msec()
	while rw.trip == "ride" and Time.get_ticks_msec() - t1 < 90000:
		await process_frame
	print("TRIP arrived: trip='%s' after %d s, player at %s" % [rw.trip, (Time.get_ticks_msec() - t1) / 1000, scene.player.global_position])
	await _frames(60)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/world/train_trip_arrived.png"))
	quit()

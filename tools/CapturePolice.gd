extends "res://tools/CaptureWorld.gd"
# Plan 5 P3, checked on screen: a pickpocket dazed with stars, tied with E,
# the police officer arriving (Plan 5b V2: on a Minsk motorbike when a road
# is near, handcuffing the crook and riding off with it on the pillion; with no
# road the old walk in and lead away), and the bounty paid (coins before and
# after must differ by 25 + what it stole).
# PNGs to artifacts/world/police_*.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CapturePolice.gd -- --fresh


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	scene.combat.invulnerable_until = 1e9
	for n in scene.find_children("", "CanvasLayer", true, false):
		n.visible = false
	await _wait_s(4.0)
	var p: Vector3 = scene.player.global_position
	var e = scene.enemies.spawn("thief", p + Vector3(1.2, 0.0, 0.0))
	await _frames(6)
	var lost := 15
	scene.inventory.add_coins(50)
	scene.inventory.spend_coins(lost)
	e.stolen = lost
	var crook: Vector3 = e.global_position
	e.take_hit(999.0, Vector3.ZERO, {"stick": true})
	await _frames(4)
	print("POLICE state after Lì gone: ", e.state, " (STUNNED=", e.State.STUNNED, ") prompt='", scene.police.prompt(), "'")
	var cam := crook + Vector3(0.6, 1.5, 4.5)
	scene.free_cam = _safe_cam(scene, cam, crook + Vector3(0.0, 0.9, 0.0))
	await _frames(6)
	await _shot(scene, "police_stunned", cam, crook + Vector3(0.0, 0.9, 0.0))
	var before: int = scene.inventory.coins
	print("POLICE interact -> ", scene.police.interact(), " state=", e.state, " (TIED=", e.State.TIED, ") coins before=", before)
	await _wait_s(1.0)
	await _shot(scene, "police_tied", cam, crook + Vector3(0.0, 0.9, 0.0))
	# the officer rides in on the Minsk when a road is near (else walks in: stage names below tell)
	print("POLICE first stage: ", scene.police.stage_name(scene.police._jobs[0]))
	var shots := {}
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 90000 and (e.state != e.State.DEAD):
		await process_frame
		if scene.police._jobs.is_empty():
			continue
		var job: Dictionary = scene.police._jobs[0]
		var st: String = scene.police.stage_name(job)
		var bike = job.get("bike")
		if bike == null: # the old walk: the lead shot
			if st == "lead" and not shots.has("lead") and job.t > 1.0:
				shots["lead"] = true
				scene.free_cam = _safe_cam(scene, cam, crook + Vector3(0.0, 0.9, -3.0))
				await _grab("police_lead")
			continue
		var bp: Vector3 = bike.global_position
		var bb: Basis = bike.global_transform.basis
		var fwd: Vector3 = bb.z
		var left: Vector3 = bb.x # the rider's left
		var park: Vector3 = job.park
		if st == "ride_in":
			var dist := Vector2(bp.x - park.x, bp.z - park.z).length()
			# a camera that trails the bike from above (the village lanes are lined with walls)
			var arrive_cam: Vector3 = bp - fwd * 9.0 + left * 3.0 + Vector3(0.0, 3.4, 0.0)
			scene.free_cam = _safe_cam(scene, arrive_cam, bp + Vector3(0.0, 0.8, 0.0))
			if dist < 24.0 and not shots.has("arrive"):
				shots["arrive"] = true
				await _grab("police_bike_arriving")
			if dist < 7.0 and not shots.has("arrive2"):
				shots["arrive2"] = true
				scene.free_cam = _safe_cam(scene, bp - fwd * 4.0 + left * 2.5 + Vector3(0.0, 6.5, 0.0), bp + Vector3(0.0, 0.6, 0.0))
				await _grab("police_bike_arriving_close")
		elif st == "walk_in":
			var mid: Vector3 = (bp + e.global_position) * 0.5
			scene.free_cam = _safe_cam(scene, mid + left * 9.0 + Vector3(0.0, 3.0, 0.0), mid + Vector3(0.0, 0.8, 0.0))
			if job.t > 1.0 and not shots.has("walk"):
				shots["walk"] = true
				await _grab("police_bike_parked_walk")
				scene.free_cam = _safe_cam(scene, bp + fwd * 3.6 - left * 1.6 + Vector3(0.0, 1.3, 0.0), bp + Vector3(0.0, 0.5, 0.0))
				await _grab("police_bike_parked_close")
				scene.free_cam = _safe_cam(scene, bp - fwd * 3.6 + left * 3.0 + Vector3(0.0, 1.4, 0.0), bp + Vector3(0.0, 0.5, 0.0))
				await _grab("police_bike_parked_rear")
		elif st == "talk" or st == "return":
			var ep: Vector3 = e.global_position
			var cpos: Vector3 = job.cop.global_position
			var toward: Vector3 = Vector3(cpos.x - ep.x, 0.0, cpos.z - ep.z).normalized()
			var perp := Vector3(-toward.z, 0.0, toward.x)
			var wrist := 0.55 if st == "talk" else 0.95
			scene.free_cam = _safe_cam(scene, ep + perp * 1.6 + Vector3(0.0, wrist + 0.9, 0.0), ep + Vector3(0.0, wrist, 0.0))
			if not job.cuffs.is_empty() and job.t > (0.9 if st == "talk" else 0.4) and not shots.has("cuff_" + st):
				shots["cuff_" + st] = true
				await _grab("police_cuffed_" + st)
				if st == "talk":
					scene.free_cam = _safe_cam(scene, ep - perp * 1.6 + Vector3(0.0, wrist + 0.9, 0.0), ep + Vector3(0.0, wrist, 0.0))
					await _grab("police_cuffed_talk_b")
			if st == "return" and job.t > 3.0 and not shots.has("return_far"):
				shots["return_far"] = true
				var mid2: Vector3 = (bp + ep) * 0.5
				var span := Vector2(bp.x - ep.x, bp.z - ep.z).length()
				var axis := Vector3(bp.x - ep.x, 0.0, bp.z - ep.z).normalized()
				var across := Vector3(-axis.z, 0.0, axis.x)
				scene.free_cam = _safe_cam(scene, mid2 + across * (span * 0.5 + 6.0) + Vector3(0.0, 2.6, 0.0), mid2 + Vector3(0.0, 0.8, 0.0))
				await _grab("police_walk_back")
				scene.free_cam = _safe_cam(scene, mid2 - across * (span * 0.5 + 6.0) + Vector3(0.0, 2.6, 0.0), mid2 + Vector3(0.0, 0.8, 0.0))
				await _grab("police_walk_back_b")
		elif st == "ride_out" or st == "fade":
			var ride_cam: Vector3 = bp - left * 3.3 + fwd * 0.8 + Vector3(0.0, 1.25, 0.0)
			if st == "fade":
				ride_cam = bp - fwd * 6.0 + left * 0.8 + Vector3(0.0, 1.7, 0.0) # from behind, low: no tree crowns in the way
			var ride_look: Vector3 = bp + Vector3(0.0, 1.0, -0.2)
			var ride_alts: Array = [ride_cam, bp + left * 3.3 + fwd * 0.8 + Vector3(0.0, 1.25, 0.0), bp - fwd * 5.0 + left * 2.0 + Vector3(0.0, 3.0, 0.0),
					bp + fwd * 5.0 - left * 2.0 + Vector3(0.0, 3.0, 0.0), bp - fwd * 3.0 - left * 3.0 + Vector3(0.0, 4.5, 0.0)]
			scene.free_cam = _safe_cam(scene, _clear_cam(scene, ride_look, ride_alts), ride_look)
			if st == "ride_out" and job.t > 0.6 and not shots.has("out_a"):
				shots["out_a"] = true
				await _grab("police_ride_away_a")
			if st == "ride_out" and job.t > 3.0 and not shots.has("out_b"):
				shots["out_b"] = true
				scene.free_cam = _safe_cam(scene, bp + left * 4.5 - fwd * 5.0 + Vector3(0.0, 1.8, 0.0), bp + Vector3(0.0, 0.9, 0.0))
				await _grab("police_ride_away_b")
			if st == "ride_out" and job.t > 5.0 and not shots.has("out_c"):
				shots["out_c"] = true
				scene.free_cam = _safe_cam(scene, bp - fwd * 12.0 + Vector3(0.0, 2.5, 0.0) + left * 1.5, bp + Vector3(0.0, 0.9, 0.0))
				await _grab("police_ride_away_c")
			if st == "fade" and not shots.has("fade"):
				shots["fade"] = true
				await _grab("police_ride_fade")
	await _wait_s(1.5)
	var after: int = scene.inventory.coins
	print("POLICE shots: ", shots.keys())
	print("POLICE done: state=", e.state, " coins after=", after, " gain=", after - before, " expected=", 25 + lost)
	quit(0)


# The frame as it is now (the camera is already set), to artifacts/world/.
func _grab(name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://artifacts/world/%s.png" % name)
	print("CAPTURED ", path, " ok=", image.save_png(path) == OK)


# The first candidate camera position with nothing solid between it and `look`
# (a physics ray), else the first candidate.
func _clear_cam(scene, look: Vector3, candidates: Array) -> Vector3:
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	for c in candidates:
		var q := PhysicsRayQueryParameters3D.create(look, c)
		q.collide_with_areas = false
		if space.intersect_ray(q).is_empty():
			return c
	return candidates[0]

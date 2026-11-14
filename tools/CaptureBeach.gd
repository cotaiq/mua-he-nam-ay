extends "res://tools/CaptureWorld.gd"
# Beach / resort captures to artifacts/world/beach_*.png.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureBeach.gd


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	var meta: Dictionary = scene.world_terrain.meta
	for r: Dictionary in meta.get("resorts", []):
		var name: String = r.get("name", "r")
		var c := Vector2(float(r.x), float(r.z))
		await _settle_at(scene, c.x, c.y, 40000)
		var t1 := Time.get_ticks_msec()
		while (scene.world_flora.busy() or scene.world_coast.busy()) and Time.get_ticks_msec() - t1 < 30000:
			await process_frame
		await _frames(60)
		# toward the sea: the shore gradient from the terrain
		var sea := Vector2.ZERO
		for a in 16:
			var d := Vector2(cos(TAU * a / 16.0), sin(TAU * a / 16.0))
			if scene.world_terrain.height(c.x + d.x * 150.0, c.y + d.y * 150.0) < -0.5:
				sea += d
		sea = sea.normalized() if sea.length() > 0.01 else Vector2(1, 0)
		var side := Vector2(-sea.y, sea.x)
		var y: float = scene._ground_height(c.x, c.y)
		var o := Vector3(c.x, y, c.y)
		await _shot(scene, "beach_%s_resort" % name, o - Vector3(sea.x, 0, sea.y) * 25.0 + Vector3(side.x, 0, side.y) * 15.0 + Vector3(0, 9.0, 0), o + Vector3(sea.x, 0, sea.y) * 30.0)
		await _shot(scene, "beach_%s_shore" % name, o + Vector3(sea.x, 0, sea.y) * 40.0 + Vector3(side.x, 0, side.y) * 30.0 + Vector3(0, 1.8, 0), o + Vector3(sea.x, 0, sea.y) * 55.0 - Vector3(side.x, 0, side.y) * 30.0)
		await _shot(scene, "beach_%s_bungalow" % name, o + Vector3(sea.x, 0, sea.y) * 12.0 + Vector3(side.x, 0, side.y) * 6.0 + Vector3(0, 3.0, 0), o - Vector3(sea.x, 0, sea.y) * 10.0 + Vector3(0, 2.0, 0))
		var pier: Array = r.get("pier", [])
		if pier.size() >= 2:
			var q0 := Vector2(float(pier[0][0]), float(pier[0][1]))
			var q1 := Vector2(float(pier[1][0]), float(pier[1][1]))
			var dq := (q1 - q0).normalized()
			var sq := Vector2(-dq.y, dq.x)
			await _shot(scene, "beach_%s_pier" % name, Vector3(q0.x, 2.6, q0.y) - Vector3(dq.x, 0, dq.y) * 10.0 + Vector3(sq.x, 0, sq.y) * 18.0, Vector3(q0.x, 1.0, q0.y) + Vector3(dq.x, 0, dq.y) * 40.0)
			await _shot(scene, "beach_%s_bar" % name, Vector3(q0.x, 2.0, q0.y) - Vector3(dq.x, 0, dq.y) * 2.0 + Vector3(sq.x, 0, sq.y) * 12.0, Vector3(q0.x, 1.5, q0.y) - Vector3(dq.x, 0, dq.y) * 14.0 + Vector3(sq.x, 0, sq.y) * 16.0)
		if pier.size() >= 2:
			var s0 := Vector2(float(pier[0][0]), float(pier[0][1]))
			var s1 := Vector2(float(pier[1][0]), float(pier[1][1]))
			var sd := (s1 - s0).normalized()
			var ss := Vector2(-sd.y, sd.x)
			var wl := 0.0
			while wl < 140.0 and scene.world_terrain.height(s0.x + sd.x * wl, s0.y + sd.y * wl) > 0.1:
				wl += 1.0
			var cp := s0 + sd * (wl - 4.0) + ss * 40.0
			var oc = scene.world_ocean
			print("SPRAY emitting=", oc._spray.emitting, " at ", oc._spray.global_position)
			for k in 3:
				await _frames(20)
				await _shot(scene, "beach_%s_surf_%d" % [name, k], Vector3(cp.x, 4.5, cp.y) - Vector3(sd.x, 0, sd.y) * 6.0, Vector3(cp.x, 0.3, cp.y) + Vector3(sd.x, 0, sd.y) * 25.0 + Vector3(ss.x, 0, ss.y) * 20.0)
		await _shot(scene, "beach_%s_aerial" % name, o - Vector3(sea.x, 0, sea.y) * 60.0 + Vector3(0, 45.0, 0), o + Vector3(sea.x, 0, sea.y) * 40.0)
	quit()

extends "res://tools/CaptureWorld.gd"
# The traffic + railway pass on screen and in numbers (2026-09-29): the
# village station after traffic has run (no pile-up), footprint overlaps
# between any two vehicles (Traffic.gd), the rounded junctions, a bus stop,
# a turnaround circle, a railway station, a train, a level crossing with its
# barriers down. PNGs to artifacts/world/traffic_*.png.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureTraffic.gd -- --fresh


const VehicleRules = preload("res://game/life/vehicles/VehicleRules.gd")


func _hour(scene, h: int) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": h, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1


func _overlaps(scene) -> Array:
	var e: Dictionary = scene.traffic.entries
	var ids := e.keys()
	var bad: Array = []
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: Dictionary = e[ids[i]]
			var b: Dictionary = e[ids[j]]
			if a.sys == "rail" and b.sys == "rail":
				continue
			if (a.pos2 as Vector2).distance_to(b.pos2) > 16.0:
				continue
			if VehicleRules.footprints_overlap(a.pos2, a.yaw, a.half_w * 0.9, a.half_len * 0.9, b.pos2, b.yaw, b.half_w * 0.9, b.half_len * 0.9):
				bad.append([ids[i], ids[j], a.sys, b.sys, a.pos2])
	return bad


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	_hour(scene, 10)
	scene.combat.invulnerable_until = 1e9
	for n in scene.find_children("", "CanvasLayer", true, false):
		n.visible = false
	var tr = scene.transit
	var rw = scene.railway
	print("TRAFFIC transit ok=%s routes=%d stops=%d junctions=%d agents=%d; railway ok=%s stations=%d crossings=%d trains=%d" % [tr.ok, tr.routes.size(), tr.stops.size(), tr.junctions.size(), tr.agents.size(), rw.ok, rw.stations.size(), rw.crossings.size(), rw.trains.size()])
	for st: Dictionary in tr.stops:
		print("TRAFFIC stop %s at %s yaw %.2f routes %s" % [st.name, st.pos, st.yaw, st.routes])
	# ---- the village station after 90 s of traffic
	var sp := Vector3(-50.2, 0.0, 12.0)
	await _settle_at(scene, sp.x + 10.0, sp.z + 10.0)
	var worst := 0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 90000:
		await _frames(30)
		var bad := _overlaps(scene)
		if bad.size() > worst:
			worst = bad.size()
			print("TRAFFIC overlaps now %d: %s" % [bad.size(), bad.slice(0, 4)])
	var near := 0
	for a: Dictionary in tr.agents:
		if a.get("node") != null and (a.node as Node3D).visible and (a.node as Node3D).global_position.distance_to(sp) < 30.0:
			near += 1
	print("TRAFFIC after 90 s: %d route vehicles within 30 m of the station, worst overlap count %d" % [near, worst])
	await _shot(scene, "traffic_station", sp + Vector3(0.0, 40.0, 22.0), sp)
	for i in tr.stops.size():
		var st: Dictionary = tr.stops[i]
		if String(st.name) == "Bến xe Làng":
			var p: Vector3 = st.pos
			var b := Basis(Vector3.UP, float(st.yaw))
			await _shot(scene, "traffic_shelter_%d" % i, p + b * Vector3(1.5, 2.2, -9.0), p + Vector3(0, 1.2, 0))
	# ---- junctions
	for k in tr.junctions.size():
		var at: Vector2 = tr.junctions[k].at
		await _settle_at(scene, at.x + 6.0, at.y + 6.0)
		var y: float = scene._ground_height(at.x, at.y)
		await _shot(scene, "traffic_junction_%d_top" % k, Vector3(at.x, y + 38.0, at.y + 8.0), Vector3(at.x, y, at.y))
		await _shot(scene, "traffic_junction_%d_low" % k, Vector3(at.x + 14.0, y + 3.5, at.y + 14.0), Vector3(at.x, y, at.y))
	# ---- a turnaround circle
	var turns: Array = scene.world_terrain.meta.get("turnarounds", [])
	if not turns.is_empty():
		var c: Array = turns[0].centre
		await _settle_at(scene, float(c[0]), float(c[1]))
		var yc: float = scene._ground_height(float(c[0]), float(c[1]))
		await _frames(120)
		await _shot(scene, "traffic_turnaround", Vector3(float(c[0]), yc + 45.0, float(c[1]) + 20.0), Vector3(float(c[0]), yc, float(c[1])))
	# ---- the railway: a station, a train, a crossing with the barriers down
	if rw.ok and not rw.stations.is_empty():
		var st0: Dictionary = rw.stations[0]
		var spos: Vector3 = st0.pos
		await _settle_at(scene, spos.x, spos.z)
		await _frames(60)
		var am: Array = rw.at(float(st0.s))
		var t: Vector3 = am[1]
		var r: Vector3 = rw._right(t) * float(st0.side)
		await _shot(scene, "traffic_rail_station", spos + r * 26.0 + t * 30.0 + Vector3(0, 14.0, 0), spos)
		await _shot(scene, "traffic_rail_platform", spos + t * 30.0 + r * 1.0 + Vector3(0, 1.7, 0), spos - t * 20.0 + Vector3(0, 1.2, 0))
		# bring a train into this station and look at it
		var trn: Dictionary = rw.trains[0]
		trn.s = fposmod(rw._stop_s(0, float(trn.total)) - 150.0, rw.length)
		trn.state = "run"
		trn.next = 0
		trn.speed = 10.0
		var t1 := Time.get_ticks_msec()
		while String(trn.state) != "dwell" and Time.get_ticks_msec() - t1 < 40000:
			await process_frame
		print("TRAFFIC train %s at station after %d ms (s %.0f)" % [trn.state, Time.get_ticks_msec() - t1, trn.s])
		await _frames(30)
		var loco: Node3D = trn.cars[0].node
		await _shot(scene, "traffic_train_loco", loco.global_position + loco.global_transform.basis * Vector3(6.0, 2.5, 12.0), loco.global_position + Vector3(0, 2.0, 0))
		var coach: Node3D = trn.cars[2].node
		await _shot(scene, "traffic_train_coach", coach.global_position + r * 7.0 + Vector3(0, 2.0, 0), coach.global_position + Vector3(0, 2.0, 0))
		await _shot(scene, "traffic_train_bogie", coach.global_position + coach.global_transform.basis * Vector3(3.0, 0.8, 6.0), coach.global_position + coach.global_transform.basis * Vector3(0, 0.5, 6.6))
	if rw.ok and not rw.crossings.is_empty():
		var c0: Dictionary = rw.crossings[0]
		var cp: Vector3 = c0.pos
		await _settle_at(scene, cp.x + 8.0, cp.z + 8.0)
		var trn2: Dictionary = rw.trains[1]
		trn2.s = fposmod(float(c0.s) - 200.0, rw.length)
		trn2.state = "run"
		trn2.speed = 14.0
		var t2 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t2 < 9000:
			await process_frame
		print("TRAFFIC crossing closed %.2f, train head %.0f m from it" % [c0.closed, fposmod(float(c0.s) - float(trn2.s), rw.length)])
		await _shot(scene, "traffic_crossing", cp + Vector3(18.0, 6.0, 14.0), cp)
	print("TRAFFIC fps=%.0f" % Engine.get_frames_per_second())
	quit()

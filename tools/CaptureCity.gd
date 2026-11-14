extends "res://tools/CaptureWorld.gd"
# City captures (CityPlan / CityMeshes / CityLife) to artifacts/world/city_*.png.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureCity.gd


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 30, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	var town = scene.world_town
	await _perf(scene, "village")
	var t0 := Time.get_ticks_msec()
	while not town.plan_ready and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	print("CITY plan ready after %d ms" % (Time.get_ticks_msec() - t0))
	var plan = town.plan
	# a point on street_3 (a main E-W street) east of the avenue
	var si := -1
	for i in plan.streets.size():
		if String(plan.streets[i].name) == "street_3":
			si = i
	var pts: PackedVector2Array = plan.streets[si].pts
	var p: Vector2 = pts[pts.size() * 6 / 10]
	var q: Vector2 = pts[pts.size() * 6 / 10 + 6]
	var t := (q - p).normalized()
	await _settle_at(scene, p.x, p.y, 40000)
	var t1 := Time.get_ticks_msec()
	while (town.busy() or scene.world_flora.busy()) and Time.get_ticks_msec() - t1 < 40000:
		await process_frame
	# let the traffic spread out
	var t2 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t2 < 6000:
		await process_frame
	print("CITY town jobs=%d max job %.1f ms, max attach %.2f ms (worst step %s %.1f ms); life active=%s fps=%.0f" % [town.stats.jobs, float(town.stats.job_usec_max) / 1000.0, float(town.stats.attach_usec_max) / 1000.0, str(town.stats.get("step_max_kind", "")), float(town.stats.get("step_max_usec", 0)) / 1000.0, scene.city_life.active, Engine.get_frames_per_second()])
	await _perf(scene, "city")
	scene.city_life.process_mode = Node.PROCESS_MODE_DISABLED
	for c in scene.city_life.get_children():
		c.visible = false
	await _perf(scene, "city without life")
	scene.city_life.process_mode = Node.PROCESS_MODE_INHERIT
	for a in scene.city_life.agents:
		if a.node != null:
			a.node.visible = a.kind != "walk"
			a.node.process_mode = Node.PROCESS_MODE_DISABLED if a.kind == "walk" else Node.PROCESS_MODE_INHERIT
	await _perf(scene, "city vehicles only")
	for a in scene.city_life.agents:
		if a.node != null:
			a.node.visible = a.kind == "walk"
			a.node.process_mode = Node.PROCESS_MODE_DISABLED if a.kind != "walk" else Node.PROCESS_MODE_INHERIT
	await _perf(scene, "city walkers only")
	for a in scene.city_life.agents:
		if a.node != null:
			a.node.process_mode = Node.PROCESS_MODE_INHERIT
	for c in scene.city_life.get_children():
		c.visible = true
	scene.city_life.process_mode = Node.PROCESS_MODE_INHERIT
	# a rider up close (hands on the grips?)
	var shotr := 0
	for a in scene.city_life.agents:
		if a.kind == "moto" and a.node != null and a.node.visible and a.get("posed") != null and shotr < 2:
			scene.city_life.process_mode = Node.PROCESS_MODE_DISABLED # freeze the traffic for the shot
			var an: Node3D = a.node
			var fwd: Vector3 = an.global_transform.basis.z
			var rt: Vector3 = an.global_transform.basis.x
			await _shot(scene, "city_rider_%d" % shotr, an.global_position + rt * 1.8 + fwd * 1.2 + Vector3(0.0, 1.5, 0.0), an.global_position + Vector3(0.0, 1.0, 0.0))
			scene.city_life.process_mode = Node.PROCESS_MODE_INHERIT
			shotr += 1
	print("RIDERS posed shots ", shotr)
	var y: float = scene._ground_height(p.x, p.y)
	var n := Vector2(-t.y, t.x)
	var c := Vector3(p.x, y, p.y)
	await _shot(scene, "city_street", c + Vector3(-t.x * 6.0 + n.x * 2.0, 1.8, -t.y * 6.0 + n.y * 2.0), c + Vector3(t.x * 40.0, 2.5, t.y * 40.0))
	await _shot(scene, "city_street_back", c + Vector3(t.x * 6.0 - n.x * 2.5, 1.7, t.y * 6.0 - n.y * 2.5), c + Vector3(-t.x * 40.0, 3.0, -t.y * 40.0))
	await _shot(scene, "city_aerial", c + Vector3(-t.x * 30.0 + n.x * 25.0, 28.0, -t.y * 30.0 + n.y * 25.0), c + Vector3(t.x * 30.0, 0.0, t.y * 30.0))
	await _shot(scene, "city_high", c + Vector3(n.x * 90.0, 90.0, n.y * 90.0), c)
	# look into a walk-in shop near this point, then stand inside it
	var TM = load("res://game/world/TownMeshes.gd")
	var ck: Vector2i = scene.world_terrain.cell_of(p.x, p.y)
	var shots := 0
	for bi in plan.by_cell.get(ck, []):
		var b: Dictionary = plan.buildings[bi]
		if int(b.style) != 0 or TM.shop_kind(int(b.seed)) < 0 or float(b.d) * 0.6 < 4.0 or String(b.kind) == "alley":
			continue
		var bb := Basis(Vector3.UP, float(b.yaw))
		var by: float = scene._ground_height(float(b.x), float(b.z))
		var o := Vector3(float(b.x), by, float(b.z))
		var out: Vector3 = bb * Vector3(0.0, 0.0, -float(b.d) * 0.5)
		await _shot(scene, "city_shop_%d" % shots, o + out + bb * Vector3(0.6, 1.6, -4.5), o + out + bb * Vector3(0.0, 1.2, 3.0))
		await _shot(scene, "city_shop_inside_%d" % shots, o + out + bb * Vector3(0.3, 1.55, 3.5), o + out + bb * Vector3(0.0, 1.3, -8.0))
		print("SHOP kind ", TM.shop_kind(int(b.seed)), " name ", TM.shop_name(int(b.seed)))
		shots += 1
		if shots >= 3:
			break
	# an alley near this point
	var best := -1
	var bd := INF
	for i in plan.streets.size():
		if String(plan.streets[i].kind) != "alley":
			continue
		var ap: PackedVector2Array = plan.streets[i].pts
		var m: Vector2 = ap[ap.size() / 2]
		if m.distance_to(p) < bd:
			bd = m.distance_to(p)
			best = i
	if best >= 0:
		var ap2: PackedVector2Array = plan.streets[best].pts
		var a0: Vector2 = ap2[ap2.size() / 2]
		var a1: Vector2 = ap2[mini(ap2.size() / 2 + 3, ap2.size() - 1)]
		var at := (a1 - a0).normalized()
		var ay: float = scene._ground_height(a0.x, a0.y)
		await _shot(scene, "city_alley", Vector3(a0.x - at.x * 4.0, ay + 1.7, a0.y - at.y * 4.0), Vector3(a0.x + at.x * 30.0, ay + 2.5, a0.y + at.y * 30.0))
	quit()


func _perf(scene, label: String) -> void:
	for i in 90:
		await process_frame
	var t0 := Time.get_ticks_usec()
	for i in 60:
		await process_frame
	var ms := float(Time.get_ticks_usec() - t0) / 60000.0
	print("PERF %s: %.1f ms/frame (%.0f fps), prims %d, draws %d, objects %d" % [label, ms, 1000.0 / ms,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)])

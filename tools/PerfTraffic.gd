extends "res://tools/CaptureWorld.gd"
# Frame cost by system at the village station and in the city (traffic +
# railway pass): prints per-second fps, physics/process time and the
# Transit / Railway / Vehicles / CityLife tick costs.
# Usage: godot --position -4000,-4000 --path . --script res://tools/PerfTraffic.gd -- --fresh


func _sample(scene, label: String) -> void:
	var worst_t := 0
	var worst_r := 0
	var sum_t := 0
	var sum_r := 0
	var n := 0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 8000:
		await physics_frame
		worst_t = maxi(worst_t, scene.transit.update_usec)
		worst_r = maxi(worst_r, scene.railway.update_usec)
		sum_t += scene.transit.update_usec
		sum_r += scene.railway.update_usec
		n += 1
	print("PERFTRAFFIC %s: fps %.0f, physics %.1f ms, process %.1f ms, transit avg %.2f / max %.2f ms, railway avg %.2f / max %.2f ms, vehicles %.2f ms, traffic entries %d, draw calls %d, prims %.1fk" % [label,
		Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		float(sum_t) / maxf(n, 1) / 1000.0, worst_t / 1000.0, float(sum_r) / maxf(n, 1) / 1000.0, worst_r / 1000.0,
		scene.vehicles.update_usec / 1000.0, scene.traffic.entries.size(),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0])


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(30)
	await _settle_at(scene, -40.0, 20.0)
	while scene.ground_cover != null and not scene.ground_cover.done:
		await _frames(10) # the ground cover bake runs over the first seconds: not part of the frame cost
	await _frames(120)
	await _sample(scene, "village")
	scene.railway.set_process(false)
	await _sample(scene, "village, no railway")
	scene.railway.set_process(true)
	scene.transit.set_process(false)
	await _sample(scene, "village, no transit")
	scene.transit.set_process(true)
	for c in scene.railway.get_children():
		if c is Node3D:
			c.visible = false
	await _sample(scene, "village, railway hidden")
	for c in scene.railway.get_children():
		if c is Node3D:
			c.visible = true
	for c in scene.transit.get_children():
		if c is Node3D:
			c.visible = false
	await _sample(scene, "village, transit meshes hidden")
	for c in scene.transit.get_children():
		if c is Node3D:
			c.visible = true
	scene.railway.queue_free()
	scene.transit.set_process(false)
	for c in scene.transit.get_children():
		if c is Node3D:
			c.visible = false
	await _frames(5)
	await _sample_basic(scene, "village, railway freed + transit off")
	var sp: Array = scene.world_terrain.meta.spawn_points.city
	await _settle_at(scene, float(sp[0]), float(sp[1]))
	await _sample_basic(scene, "city (railway freed, transit off)")
	quit()


func _sample_basic(scene, label: String) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 8000:
		await physics_frame
	print("PERFTRAFFIC %s: fps %.0f, physics %.1f ms, process %.1f ms, draw calls %d, prims %.1fk" % [label, Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0])

extends "res://tools/CaptureWorld.gd"
# Worst frame over the first seconds after arriving in the city, by day and
# at night (VerifyGame's outer-world attach check, in isolation).
# Usage: godot --position -4000,-4000 --path . --script res://tools/PerfCity.gd -- --fresh


func _visit(scene, label: String, x: float, z: float) -> void:
	scene.player.position = Vector3(x, scene.world_terrain.height(x, z) + 2.0, z)
	scene.notify_teleport()
	var worst := 0.0
	var t := Engine.get_physics_frames()
	while Engine.get_physics_frames() - t < 240:
		var f0 := Time.get_ticks_usec()
		await physics_frame
		worst = maxf(worst, float(Time.get_ticks_usec() - f0) / 1000.0)
		await process_frame
	print("PERFCITY %s: worst frame %.0f ms, enemies %d, mem %.0f MB" % [label, worst, scene.enemies.enemies.size(), Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6])


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(30)
	var sp: Dictionary = scene.world_terrain.meta.spawn_points
	await _visit(scene, "paddies", float(sp.paddies[0]), float(sp.paddies[1]))
	await _visit(scene, "city", float(sp.city[0]), float(sp.city[1]))
	await _visit(scene, "beach", float(sp.beach_east[0]), float(sp.beach_east[1]))
	scene._set_time(true)
	await _visit(scene, "city night", float(sp.city[0]), float(sp.city[1]))
	quit()

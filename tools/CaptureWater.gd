extends "res://tools/CaptureWorld.gd"
# tools/CaptureWater.gd — the water on screen: the plunge pool, the fastest
# stretch of the stream (from the flow field), the canal by the rock line,
# the stream at Bờ suối, ripples round a wading child, the city river, and
# the canal at dusk. Prints the GPU time looking at the pool and the river.
# PNGs in artifacts/water/<tag>_*.png.
#   godot --position -4000,-4000 --resolution 1920x1080 --path D:/game --script res://tools/CaptureWater.gd -- --fresh --no-opening [--tag=after]


var tag := "after"


func _pin(scene, hour: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	var h := int(hour)
	var m := int((hour - h) * 60.0)
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": h, "minute": m, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.clock.free_minute = hour * 60.0 # the free clock, when the settings run it


func _snap(scene, name: String, pos: Vector3, look: Vector3, settle := 40) -> void:
	scene.free_cam = {"pos": pos, "look": look}
	await _frames(settle)
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("res://artifacts/water/%s_%s.png" % [tag, name])
	print("SHOT ", name)


func _gpu(label: String) -> void:
	var g := 0.0
	for i in 60:
		await process_frame
		g += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
	print("GPU %s %.1f ms" % [label, g / 60.0])


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="):
			tag = a.substr(6)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/water"))
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 120000:
		await process_frame
		var gc = scene.get("ground_cover")
		if gc == null or bool(gc.get("done")):
			break
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	_pin(scene, 10.0)
	scene.combat.invulnerable_until = 1e9
	scene.realism.apply_quality(2)
	var hud = scene.get_node_or_null("HUD")
	if hud != null:
		hud.visible = false
	await _frames(60)
	var vd = scene.valley_dressing
	# the plunge pool
	scene.player.global_position = Vector3(43, 1.0, -196)
	scene.notify_teleport()
	await _frames(60)
	await _snap(scene, "plunge", Vector3(43, 6, -195), Vector3(43, 1, -212))
	await _gpu("plunge (level 2)")
	# the fastest stretch of the stream, from the flow field
	var w = scene.get("water")
	var best := Vector2i.ZERO
	var best_v := -1.0
	if w != null and not w.flow_info.is_empty():
		var img: Image = w.flow_info.image
		var o: Vector2 = w.flow_info.origin
		for k in vd._water:
			var px := img.get_pixel(k.x - int(o.x), k.y - int(o.y))
			var v := Vector2(px.r, px.g).length()
			if v > best_v:
				best_v = v
				best = k
		print("fastest water %.2f m/s at %s" % [best_v, best])
		var c := Vector3(best.x + 0.5, float(vd._water[best]), best.y + 0.5)
		var px2 := img.get_pixel(best.x - int(o.x), best.y - int(o.y))
		var down := Vector3(px2.r, 0.0, px2.g).normalized()
		scene.player.global_position = c + Vector3(4, 1, 4)
		scene.notify_teleport()
		await _frames(60)
		await _snap(scene, "rapids", c - down * 7.0 + Vector3(2.0, 3.0, 0.0), c + down * 3.0)
	# the canal by the rock line (where the child used to stand on the water)
	scene.player.global_position = Vector3(5.6, 1.0, -66.3)
	scene.notify_teleport()
	await _frames(90)
	print("child at the canal rock line: y %.2f, water %.2f" % [scene.player.global_position.y, vd.water_y(5.6, -66.3)])
	await _snap(scene, "canal", Vector3(11, 2.6, -60), Vector3(5.5, 0.3, -68))
	# the bank from low down: the bed under the water, the tufts at the edge
	await _snap(scene, "bank_low", Vector3(9.5, 1.3, -61.0), Vector3(5.0, 0.0, -71.0))
	# ripples round the wading child
	for i in 5:
		w.add_ripple(scene.player.global_position + Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.6, 0.6)), 0.8)
		await _frames(8)
	await _snap(scene, "ripples", scene.player.global_position + Vector3(2.4, 2.0, 2.4), scene.player.global_position, 4)
	# the stream at Bờ suối, south of Cây gạo
	scene.player.global_position = Vector3(12, 1.0, -9)
	scene.notify_teleport()
	await _frames(60)
	await _snap(scene, "stream", Vector3(8, 3.0, -13), Vector3(13, 0.2, -4))
	# dusk on the canal
	_pin(scene, 17.6)
	scene.player.global_position = Vector3(5.6, 1.0, -66.3)
	scene.notify_teleport()
	await _frames(120)
	await _snap(scene, "canal_dusk", Vector3(11, 2.6, -60), Vector3(5.5, 0.3, -68))
	_pin(scene, 10.0)
	# the city river
	var riv: Array = scene.world_terrain.meta.get("river", [])
	if riv.size() > 10:
		var mid: Array = riv[riv.size() / 2]
		var c2 := Vector3(float(mid[0]), 0.0, float(mid[1]))
		scene.player.global_position = c2 + Vector3(30, 5, 30)
		scene.notify_teleport()
		await _settle_at(scene, c2.x + 30, c2.z + 30, 30000)
		await _snap(scene, "city_river", c2 + Vector3(25, 14, 25), c2, 90)
		await _gpu("city river (level 2)")
		await _snap(scene, "city_river_low", c2 + Vector3(-8, 2.5, 22), c2 + Vector3(10, 0, -5), 20)
	# the east beach: the open sea from 9 m up, then the shallows looking back
	# at the beach (the sand through the clear water), FFT waves at level 2
	var sp: Array = scene.world_terrain.meta.get("spawn_points", {}).get("beach_east", [])
	if sp.size() >= 2:
		var b := Vector2(float(sp[0]), float(sp[sp.size() - 1]))
		scene.player.global_position = Vector3(b.x, 5.0, b.y)
		scene.notify_teleport()
		await _settle_at(scene, b.x, b.y, 30000)
		var sea := b
		for r in range(10, 400, 10):
			var found := false
			for a in 24:
				var q := b + Vector2.from_angle(a * TAU / 24.0) * float(r)
				if float(scene.world_terrain.height(q.x, q.y)) < -4.0 and scene.world_ocean.is_sea(q.x, q.y):
					sea = q
					found = true
					break
			if found:
				break
		var dir := (sea - b).normalized()
		var mid := sea + dir * 40.0
		await _snap(scene, "sea", Vector3(sea.x - dir.x * 25.0, 9.0, sea.y - dir.y * 25.0), Vector3(mid.x, 0.0, mid.y), 120)
		await _gpu("sea (level 2)")
		var sh := sea - dir * 60.0
		await _snap(scene, "sea_shallows", Vector3(sh.x, 2.0, sh.y), Vector3(sh.x - dir.x * 40.0, 0.0, sh.y - dir.y * 40.0), 40)
	quit(0)

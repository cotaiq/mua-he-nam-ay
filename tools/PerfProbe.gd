extends "res://tools/CaptureWorld.gd"
# Frame-time probe: CPU vs GPU render time and per-system cost at the village,
# the city street, the market and a beach, with the normal follow camera.
# Usage: godot --position -4000,-4000 --path . --script res://tools/PerfProbe.gd [-- quick]


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	print("PERF window ", DisplayServer.window_get_size(), " 3d scale ", root.scaling_3d_scale, " mode ", root.scaling_3d_mode, " quality ", scene.realism.quality)
	await _measure(scene, "village")
	if "village" in OS.get_cmdline_user_args():
		await _frames(900)
		await _measure(scene, "village settled")
		var nodes: Array = []
		_collect_scripted(scene, nodes, 0)
		for n in nodes:
			var was: int = n.process_mode
			n.process_mode = Node.PROCESS_MODE_DISABLED
			await _measure(scene, "off " + String(n.name).left(20))
			n.process_mode = was
		scene.set_process(false)
		await _measure(scene, "off SceneRebuilder _process")
		scene.set_process(true)
		scene.set_physics_process(false)
		await _measure(scene, "off SceneRebuilder _physics")
		scene.set_physics_process(true)
		quit()
		return
	var town = scene.world_town
	var t0 := Time.get_ticks_msec()
	while not town.plan_ready and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	for spot in ["city", "market", "beach_east"]:
		scene._quick_travel(["Làng", "Ruộng lúa", "city", "market", "meadow", "beach_east"].find(spot))
		await _frames(2)
		var p: Vector3 = scene.player.position
		await _settle_at(scene, p.x, p.z, 40000)
		var t1 := Time.get_ticks_msec()
		while (town.busy() or scene.world_flora.busy()) and Time.get_ticks_msec() - t1 < 40000:
			await process_frame
		await _frames(120)
		await _measure(scene, spot)
		if spot == "city" and "nodes" in OS.get_cmdline_user_args():
			await _frames(600)
			await _measure(scene, "city settled")
			var nodes: Array = []
			_collect_scripted(scene, nodes, 0)
			for n in nodes:
				var was: int = n.process_mode
				n.process_mode = Node.PROCESS_MODE_DISABLED
				await _measure(scene, "off " + String(n.name).left(20))
				n.process_mode = was
			await _measure(scene, "city again")
			quit()
			return
		if spot == "city" and "deep" in OS.get_cmdline_user_args():
			await _deep(scene)
		elif spot == "city" and not "quick" in OS.get_cmdline_user_args():
			await _breakdown(scene)
	quit()


func _measure(scene, label: String) -> void:
	await _frames(40)
	var cpu := 0.0
	var gpu := 0.0
	var proc := 0.0
	var phys := 0.0
	if "_prof" in scene:
		scene._prof.clear()
	var t0 := Time.get_ticks_usec()
	var frames: Array[float] = []
	var last := t0
	for i in 120:
		await process_frame
		var now := Time.get_ticks_usec()
		frames.append(float(now - last) / 1000.0)
		last = now
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu()
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var ms := float(Time.get_ticks_usec() - t0) / 120000.0
	if "_prof" in scene:
		var keys: Array = scene._prof.keys()
		keys.sort_custom(func(a, b): return scene._prof[a] > scene._prof[b])
		var parts: Array = []
		for k in keys.slice(0, 8):
			parts.append("%s %.2f" % [k, float(scene._prof[k]) / 120000.0])
		print("PROF ", label, ": ", ", ".join(parts))
	frames.sort()
	print("FRAMES %-22s median %.1f  p90 %.1f  max %.1f" % [label, frames[60], frames[108], frames[119]])
	print("PERF %-22s %.1f ms (%.0f fps) | gpu %.1f | render-cpu %.1f | process %.1f | physics %.1f | prims %d draws %d objs %d" % [label, ms, 1000.0 / ms,
		gpu / 120.0, cpu / 120.0, proc / 120.0, phys / 120.0,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)])


# Switch one thing off at a time and see what each costs.
func _breakdown(scene) -> void:
	var env: Environment = scene.realism.env
	var sun: DirectionalLight3D = scene.realism.sun
	for fx in ["sdfgi_enabled", "ssil_enabled", "ssr_enabled", "ssao_enabled", "volumetric_fog_enabled", "glow_enabled"]:
		var was: bool = env.get(fx)
		env.set(fx, false)
		await _measure(scene, "no " + fx)
		env.set(fx, was)
	sun.shadow_enabled = false
	await _measure(scene, "no sun shadow")
	sun.shadow_enabled = true
	var vp := root
	var mode := vp.scaling_3d_mode
	var sc := vp.scaling_3d_scale
	vp.use_taa = false
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	vp.scaling_3d_scale = 0.67
	await _measure(scene, "fsr2 0.67")
	vp.scaling_3d_scale = 0.77
	await _measure(scene, "fsr2 0.77")
	vp.scaling_3d_mode = mode
	vp.scaling_3d_scale = sc
	vp.use_taa = true
	for nm in ["city_life", "world_flora", "world_town", "world_coast"]:
		var n = scene.get(nm)
		if n == null:
			continue
		for c in n.get_children():
			if c is Node3D:
				c.visible = false
		n.process_mode = Node.PROCESS_MODE_DISABLED
		await _measure(scene, "no " + nm + " (children)")
		for c in n.get_children():
			if c is Node3D:
				c.visible = true
		n.process_mode = Node.PROCESS_MODE_INHERIT
	var streamer = scene.world_streamer
	if streamer != null:
		var hidden: Array = []
		for c in streamer.get_children():
			if c is Node3D and c.visible:
				c.visible = false
				hidden.append(c)
		await _measure(scene, "no streamed cells")
		for c in hidden:
			c.visible = true


# Triangles by mesh name (drawn vs shadow-casting) and the process time each
# scripted node costs (switched off one at a time).
func _deep(scene) -> void:
	await _measure(scene, "village again? no: city base")
	var tris := {}
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	for mi in scene.find_children("", "GeometryInstance3D", true, false):
		if not mi.is_visible_in_tree():
			continue
		var n := 0
		var count := 1
		var mesh: Mesh = null
		if mi is MeshInstance3D:
			mesh = mi.mesh
		elif mi is MultiMeshInstance3D and mi.multimesh != null:
			mesh = mi.multimesh.mesh
			count = mi.multimesh.visible_instance_count if mi.multimesh.visible_instance_count >= 0 else mi.multimesh.instance_count
		if mesh == null:
			continue
		for si in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(si)
			var idx = arr[Mesh.ARRAY_INDEX]
			n += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		var d: float = mi.global_position.distance_to(cam.global_position) if mi is Node3D else 0.0
		var key := String(mi.name).rstrip("0123456789_")
		if not tris.has(key):
			tris[key] = [0, 0, 0]
		var shadow: bool = mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var inrange: bool = mi.visibility_range_end <= 0.0 or d < mi.visibility_range_end + 200.0
		if inrange:
			tris[key][0] += n * count
			if shadow:
				tris[key][1] += n * count
		tris[key][2] += 1
	var rows: Array = []
	for mi in scene.find_children("", "GeometryInstance3D", true, false):
		if not mi.is_visible_in_tree():
			continue
		var mesh2: Mesh = mi.mesh if mi is MeshInstance3D else (mi.multimesh.mesh if mi is MultiMeshInstance3D and mi.multimesh != null else null)
		if mesh2 == null:
			continue
		var cnt: int = 1 if mi is MeshInstance3D else int(mi.multimesh.instance_count)
		var nt := 0
		for si in mesh2.get_surface_count():
			var arr2 := mesh2.surface_get_arrays(si)
			var ix = arr2[Mesh.ARRAY_INDEX]
			nt += (ix.size() if ix != null else (arr2[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		var ab: AABB = mi.global_transform * mi.get_aabb()
		var dist: float = maxf(0.0, ab.get_center().distance_to(cam.global_position) - ab.size.length() * 0.5)
		if mi.visibility_range_end > 0.0 and dist > mi.visibility_range_end:
			continue
		rows.append([nt * cnt, str(scene.get_path_to(mi)).right(90), dist, mi.cast_shadow, mi.visibility_range_end, cnt, ab.size.length()])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	for r in rows.slice(0, 45):
		print("MESH %8d tris x%-5d d=%5.0f size=%5.0f shadow=%d vr=%4.0f  %s" % [r[0], r[5], r[2], r[6], r[3], r[4], r[1]])
	var keys := tris.keys()
	keys.sort_custom(func(a, b): return tris[a][0] > tris[b][0])
	for k in keys.slice(0, 30):
		print("TRIS %-34s %9d drawn  %9d shadow  %4d nodes" % [k, tris[k][0], tris[k][1], tris[k][2]])
	if not "nodes" in OS.get_cmdline_user_args():
		return
	var nodes: Array = []
	_collect_scripted(scene, nodes, 0)
	for n in nodes:
		var was: int = n.process_mode
		n.process_mode = Node.PROCESS_MODE_DISABLED
		await _measure(scene, "off " + String(n.name).left(20))
		n.process_mode = was
	scene.set_process(false)
	scene.set_physics_process(false)
	await _measure(scene, "off SceneRebuilder self")
	scene.set_process(true)
	scene.set_physics_process(true)


func _collect_scripted(n: Node, out: Array, depth: int) -> void:
	for c in n.get_children():
		if c.get_script() != null and (c.is_processing() or c.is_physics_processing() or c.get_child_count() > 0):
			out.append(c)
		elif depth < 1:
			_collect_scripted(c, out, depth + 1)

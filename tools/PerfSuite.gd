extends "res://tools/CaptureWorld.gd"
# tools/PerfSuite.gd — whole-game performance pass. Loads Main.tscn, times the
# start-up, then for every area (village, school, field, manor, valley,
# caves, rice, meadow, city, market, beaches) and every Realism level 0..3
# measures four camera headings with the normal follow camera: frame time
# (mean, p50, p95, p99, max), GPU time, render-thread CPU, process, physics,
# draw calls, primitives, objects; then the night village, a paintball match,
# an effects burst, a bike-speed run through the village (hitches) and the
# process cost of each scripted system. Writes artifacts/perf/<tag>.json.
# Windowed, off-screen (AutoQuality is off under --script, so the levels are ours):
#   godot --position -4000,-4000 --resolution 1920x1080 --path D:/game --script res://tools/PerfSuite.gd -- --fresh --no-opening [--tag=x] [--levels=0,1,2,3] [--only=village,city] [--quick] [--features]

const HEADINGS := [0.0, PI * 0.5, PI, PI * 1.5]

var out := {"spots": [], "scenarios": [], "systems": [], "startup": {}, "device": {}}
var _t_script := 0
var _quick := false


func _arg(k: String, d: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + k + "="):
			return a.substr(k.length() + 3)
	return d


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("PerfSuite: needs a real window")
		quit(1)
		return
	_quick = "--quick" in OS.get_cmdline_user_args()
	_t_script = Time.get_ticks_msec()
	var scene = load("res://Main.tscn").instantiate()
	var t_inst := Time.get_ticks_msec()
	root.add_child(scene)
	current_scene = scene
	var t_ready := Time.get_ticks_msec()
	await process_frame
	var t_first := Time.get_ticks_msec()
	# the ground cover bakes over the first frames; the game is playable once it is done
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 120000:
		await process_frame
		var gc = scene.get("ground_cover")
		if gc == null or bool(gc.get("done")):
			break
	var t_cover := Time.get_ticks_msec()
	out.startup = {"load_instantiate_ms": t_inst - _t_script, "add_ready_ms": t_ready - t_inst, "first_frame_ms": t_first - t_ready,
		"ground_cover_ms": t_cover - t_first, "total_ms": t_cover - _t_script,
		"static_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"vram_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))}
	print("STARTUP ", JSON.stringify(out.startup))
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	_pin_hour(scene, 10.0)
	scene.combat.invulnerable_until = 1e9
	out.device = {"adapter": RenderingServer.get_video_adapter_name(), "api": RenderingServer.get_video_adapter_api_version(),
		"cpu": OS.get_processor_name(), "threads": OS.get_processor_count(), "window": str(DisplayServer.window_get_size()),
		"method": RenderingServer.get_current_rendering_method()}
	print("DEVICE ", JSON.stringify(out.device))

	var levels: Array = []
	for s in _arg("levels", "0,1,2,3").split(","):
		levels.append(int(s))
	var only := _arg("only", "")
	for spot in _spots(scene):
		if only != "" and not (spot.id in only.split(",")):
			continue
		await _go(scene, spot)
		for lv in levels:
			scene.realism.apply_quality(lv)
			await _frames(30)
			var r := await _measure_headings(scene)
			r.merge({"spot": spot.id, "level": lv, "scale": root.scaling_3d_scale, "msaa": root.msaa_3d})
			out.spots.append(r)
			_print_row(r)
	if only == "":
		await _scenarios(scene)
		if not _quick:
			await _systems(scene)
	elif "--systems" in OS.get_cmdline_user_args():
		await _systems(scene) # where the last spot left the player (e.g. --only=city --systems)
	if "--engine" in OS.get_cmdline_user_args():
		await _engine_costs(scene)
	if "--features" in OS.get_cmdline_user_args():
		await _features(scene) # where the last spot and level left it (e.g. --only=village --levels=2 --features)
	_write()
	quit(0)


# What each piece of the picture costs the GPU here: the mean GPU time over
# one heading with that piece switched off, against the same heading with
# everything on (measured again between pieces, so a drift shows).
func _features(scene) -> void:
	var r = scene.realism
	var vp := root
	var nodes := {"grass": r.grass, "world_flora": scene.world_flora, "valley_forest": scene.valley_forest, "world_town": scene.world_town,
		"power_lines": scene.power_lines, "city_life": scene.city_life, "ocean": scene.world_ocean, "backdrop": scene.backdrop,
		"clouds": scene.valley_clouds, "village_export": scene.get("scene_root"), "vehicles": scene.vehicles, "terrain": scene.world_terrain}
	var toggles: Array = [
		["sun_shadows", func(on): r.sun.shadow_enabled = on],
		["sdfgi", func(on): r.env.sdfgi_enabled = on],
		["ssil", func(on): r.env.ssil_enabled = on],
		["ssao", func(on): r.env.ssao_enabled = on],
		["volumetric_fog", func(on): r.env.volumetric_fog_enabled = on],
		["glow", func(on): r.env.glow_enabled = on],
	]
	var msaa: int = vp.msaa_3d
	toggles.append(["msaa", func(on): vp.msaa_3d = msaa if on else Viewport.MSAA_DISABLED])
	for k: String in nodes:
		var n = nodes[k]
		if n is Node3D:
			toggles.append([k, func(on): (n as Node3D).visible = on])
	var state := {}
	for t: Array in toggles:
		if t[0] in ["sdfgi", "ssil", "ssao", "volumetric_fog", "glow"]:
			state[t[0]] = r.env.get(String(t[0]) + "_enabled")
		elif t[0] == "sun_shadows":
			state[t[0]] = r.sun.shadow_enabled
		else:
			state[t[0]] = true
	out.features = []
	for t: Array in toggles:
		if not bool(state[t[0]]):
			print("FEATURE %-15s already off" % t[0])
			continue
		var base := await _gpu_here()
		(t[1] as Callable).call(false)
		var off := await _gpu_here()
		(t[1] as Callable).call(true)
		out.features.append({"name": t[0], "gpu_on": base[0], "gpu_off": off[0], "prims_on": base[1], "prims_off": off[1]})
		print("FEATURE %-15s gpu %6.1f -> %6.1f ms (saves %5.1f) | prims %8d -> %8d" % [t[0], base[0], off[0], base[0] - off[0], base[1], off[1]])


# Where the engine's own process time goes: the process step with all
# animation players / trees stopped, with every skeleton modifier off, with
# the 3D physics bodies' transform sync, against everything on.
func _engine_costs(scene) -> void:
	var mixers: Array = scene.find_children("*", "AnimationMixer", true, false)
	var mods: Array = scene.find_children("*", "SkeletonModifier3D", true, false)
	var skels: Array = scene.find_children("*", "Skeleton3D", true, false)
	print("ENGINE %d animation mixers (%d active), %d skeleton modifiers (%d active), %d skeletons, %d nodes" % [
		mixers.size(), mixers.filter(func(m): return m.active).size(), mods.size(), mods.filter(func(m): return m.active).size(), skels.size(),
		int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
	var base := await _proc_ms(90)
	var was := mixers.map(func(m): return m.active)
	for m in mixers:
		m.active = false
	var no_anim := await _proc_ms(90)
	for i in mixers.size():
		mixers[i].active = was[i]
	var was_mod := mods.map(func(m): return m.active)
	for m in mods:
		m.active = false
	var no_mod := await _proc_ms(90)
	for i in mods.size():
		mods[i].active = was_mod[i]
	for sk in skels:
		sk.set_process_internal(false)
	var no_skel := await _proc_ms(90)
	for sk in skels:
		sk.set_process_internal(true)
	var parts: Array = scene.find_children("*", "CPUParticles3D", true, false)
	for pt in parts:
		pt.set_process_internal(false)
	var no_cpu_particles := await _proc_ms(90)
	for pt in parts:
		pt.set_process_internal(true)
	print("ENGINE skeleton updates off %.2f | CPU particles off %.2f" % [no_skel, no_cpu_particles])
	var again := await _proc_ms(90)
	print("ENGINE process %.2f ms | animations off %.2f (saves %.2f) | skeleton modifiers off %.2f (saves %.2f) | again %.2f" % [base, no_anim, base - no_anim, no_mod, base - no_mod, again])
	out.engine = {"base": base, "no_anim": no_anim, "no_mod": no_mod, "again": again, "mixers": mixers.size(), "mods": mods.size(), "skeletons": skels.size()}


func _proc_ms(n: int) -> float:
	await _frames(10)
	var t := 0.0
	for i in n:
		await process_frame
		t += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	return t / n


func _gpu_here() -> Array:
	await _frames(15)
	var g := 0.0
	var p := 0
	for i in 30:
		await process_frame
		g += RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		p += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	return [g / 30.0, p / 30]


func _pin_hour(scene, hour: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	var h := int(hour)
	var m := int((hour - h) * 60.0)
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": h, "minute": m, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1


# id, how to get there: quick travel index or a valley point (x, z)
func _spots(scene) -> Array:
	var s: Array = [
		{"id": "village", "travel": 0},
		{"id": "school", "at": Vector2(-10.0, -45.0)},
		{"id": "football", "at": Vector2(-0.5, -120.0)},
		{"id": "manor_field", "at": Vector2(89.0, -87.0)},
		{"id": "archery", "at": Vector2(47.0, -111.0)},
		{"id": "waterfall", "travel": 7},
		{"id": "mountain_camp", "at": Vector2(29.0, -219.3)},
	]
	if scene.get("secret_cave") != null:
		s.append({"id": "secret_cave_in", "cave": true})
	s.append_array([
		{"id": "cave_doi", "travel": 8},
		{"id": "paddies", "travel": 1},
		{"id": "meadow", "travel": 4},
		{"id": "city", "travel": 2},
		{"id": "market", "travel": 3},
		{"id": "beach_east", "travel": 5},
	])
	return s


func _go(scene, spot: Dictionary) -> void:
	print("PROFSEG loading")
	scene.realism.apply_quality(2)
	if spot.has("travel"):
		scene._quick_travel(int(spot.travel))
		await _frames(2)
		var p: Vector3 = scene.player.position
		await _settle_at(scene, p.x, p.z, 40000)
		scene.player.position = p
	elif spot.has("cave"):
		var c: Vector3 = scene.secret_cave.camp_point()
		scene.player.position = c + Vector3(0, 0.5, 0)
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		await _frames(120)
	else:
		var at: Vector2 = spot.at
		scene.player.position = Vector3(at.x, scene._ground_height(at.x, at.y) + 1.0, at.y)
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		var ws = scene.world_streamer
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 20000:
			await process_frame
			if ws == null or (ws.is_ready_at(at.x, at.y) and not ws.busy()):
				break
		await _frames(90)
	var town = scene.get("world_town")
	var flora = scene.get("world_flora")
	var t1 := Time.get_ticks_msec()
	while ((town != null and town.busy()) or (flora != null and flora.busy())) and Time.get_ticks_msec() - t1 < 30000:
		await process_frame
	await _frames(60)
	print("AT %s (%.0f, %.0f)" % [spot.id, scene.player.position.x, scene.player.position.z])


# Four headings of the follow camera, `n` frames each after a short warm-up.
func _measure_headings(scene, n := 60) -> Dictionary:
	var frames: Array[float] = []
	var gpu := 0.0
	var rcpu := 0.0
	var proc := 0.0
	var phys := 0.0
	var draws := 0
	var prims := 0
	var objs := 0
	var count := 0
	var worst_gpu := 0.0
	for yaw in HEADINGS:
		scene.cam_yaw = yaw
		await _frames(20)
		var last := Time.get_ticks_usec()
		for i in n:
			await process_frame
			var now := Time.get_ticks_usec()
			frames.append(float(now - last) / 1000.0)
			last = now
			var g := RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
			gpu += g
			worst_gpu = maxf(worst_gpu, g)
			rcpu += RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid()) + RenderingServer.get_frame_setup_time_cpu()
			proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
			draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			prims += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
			objs += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
			count += 1
	return _stats(frames).merged({"gpu": gpu / count, "gpu_max": worst_gpu, "render_cpu": rcpu / count, "process": proc / count, "physics": phys / count,
		"draws": draws / count, "prims": prims / count, "objects": objs / count,
		"vram_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		"static_mb": Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))})


func _stats(frames: Array[float]) -> Dictionary:
	var s := frames.duplicate()
	s.sort()
	var sum := 0.0
	for f in s:
		sum += f
	var n := s.size()
	var over33 := 0
	for f in s:
		if f > 33.4:
			over33 += 1
	return {"mean": sum / n, "fps": 1000.0 / (sum / n), "p50": s[n / 2], "p95": s[int(n * 0.95)], "p99": s[mini(n - 1, int(n * 0.99))], "max": s[n - 1], "hitches_33": over33, "frames": n}


func _print_row(r: Dictionary) -> void:
	print("PERF %-15s L%d  %5.1f ms %4.0f fps  p95 %5.1f p99 %5.1f max %6.1f | gpu %5.1f (max %5.1f) rcpu %5.1f proc %5.1f phys %4.1f | draws %5d prims %8d objs %5d | vram %4.0f MB" % [
		r.spot, r.level, r.mean, r.fps, r.p95, r.p99, r.max, r.gpu, r.gpu_max, r.render_cpu, r.process, r.physics, r.draws, r.prims, r.objects, r.vram_mb])


func _scenario(name: String, frames: Array[float], extra := {}) -> void:
	var r := _stats(frames)
	r.merge(extra)
	r["name"] = name
	out.scenarios.append(r)
	print("SCEN %-22s %5.1f ms %4.0f fps  p95 %5.1f p99 %5.1f max %6.1f  >33ms %d/%d %s" % [name, r.mean, r.fps, r.p95, r.p99, r.max, r.hitches_33, r.frames, JSON.stringify(extra)])


func _timed(n: int, each: Callable = Callable()) -> Array[float]:
	var frames: Array[float] = []
	var last := Time.get_ticks_usec()
	for i in n:
		if each.is_valid():
			each.call(i)
		await process_frame
		var now := Time.get_ticks_usec()
		frames.append(float(now - last) / 1000.0)
		last = now
	return frames


func _scenarios(scene) -> void:
	scene.realism.apply_quality(2)
	# night village (lamps, fireflies, moon)
	await _go(scene, {"id": "village", "travel": 0})
	_pin_hour(scene, 21.0)
	await _frames(120)
	var night := await _measure_headings(scene)
	night.merge({"spot": "village_night", "level": 2, "scale": root.scaling_3d_scale, "msaa": root.msaa_3d})
	out.spots.append(night)
	_print_row(night)
	_pin_hour(scene, 10.0)
	await _frames(60)
	# bike-speed run (12 m/s) through the village to the school and the field: streaming / hitches
	var path := [Vector2(0, 16), Vector2(-10, -20), Vector2(-10, -50), Vector2(15, -70), Vector2(20, -130), Vector2(50, -110), Vector2(80, -80), Vector2(40, -20), Vector2(0, 16)]
	var pts: Array[Vector3] = []
	for i in path.size() - 1:
		var a: Vector2 = path[i]
		var b: Vector2 = path[i + 1]
		var steps := int(a.distance_to(b) / 0.2) # 12 m/s at 60 fps
		for k in steps:
			var q := a.lerp(b, float(k) / steps)
			pts.append(Vector3(q.x, scene._ground_height(q.x, q.y) + 0.2, q.y))
	var walk := func(i: int) -> void:
		var p: Vector3 = pts[mini(i, pts.size() - 1)]
		var nxt: Vector3 = pts[mini(i + 1, pts.size() - 1)]
		scene.player.position = p
		scene.player.velocity = Vector3.ZERO
		if nxt.distance_to(p) > 0.01:
			scene.cam_yaw = atan2(p.x - nxt.x, p.z - nxt.z)
	print("PROFSEG bike")
	_scenario("bike run village", await _timed(pts.size(), walk), {"metres": pts.size() * 0.2})
	# quick-travel hitch: the frames right after a jump to the city and back
	print("PROFSEG travel_city")
	scene._quick_travel(2)
	_scenario("travel to city (5 s)", await _timed(300))
	await _go(scene, {"id": "city", "travel": 2})
	print("PROFSEG city_settled")
	_scenario("city settled (5 s)", await _timed(300))
	print("PROFSEG travel_village")
	scene._quick_travel(0)
	_scenario("travel to village (5 s)", await _timed(300))
	# paintball: a bot-only match in the manor field, watched from the referee's side
	var arena = scene.get("paintball_arena")
	if arena != null:
		await _go(scene, {"id": "manor_field", "at": Vector2(89.0, -80.0)})
		arena.include_player = false
		if arena.start("loai", "vua"):
			await _frames(200) # countdown + navmesh bake
			print("PROFSEG paintball")
			_scenario("paintball match", await _timed(600), {"bots": arena.bots.size(), "phase": str(arena.phase)})
			arena.cancel()
		else:
			print("SCEN paintball: could not start")
		await _frames(30)
	# effects burst: confetti, dust and splashes every few frames in front of the child
	await _go(scene, {"id": "village", "travel": 0})
	if scene.fx != null:
		var burst := func(i: int) -> void:
			if i % 4 == 0:
				var p: Vector3 = scene.player.global_position + Vector3(randf_range(-3, 3), 0.5, randf_range(-6, -2))
				scene.fx.confetti(p, 1.0)
				scene.fx.splash(p + Vector3(0, -0.4, 0), 1.0)
		print("PROFSEG fx_burst")
		_scenario("fx burst", await _timed(300, burst))
	await _frames(60)


# Process cost of each scripted system at the village: switch it off for a
# second and see how much process + physics time goes away.
func _systems(scene) -> void:
	scene.realism.apply_quality(2)
	await _frames(60)
	var base := await _cpu_cost(90)
	var nodes: Array = []
	_collect_scripted(scene, nodes, 0)
	var rows: Array = []
	for n in nodes:
		if not is_instance_valid(n):
			continue
		var was: int = n.process_mode
		n.process_mode = Node.PROCESS_MODE_DISABLED
		await _frames(3)
		var c := await _cpu_cost(60)
		n.process_mode = was
		await _frames(3)
		rows.append({"node": String(n.name), "saves_ms": base - c})
	rows.sort_custom(func(a, b): return a.saves_ms > b.saves_ms)
	out.systems = rows.slice(0, 30)
	out["systems_base_ms"] = base
	print("SYSTEMS base process+physics %.2f ms" % base)
	for r in out.systems:
		print("SYS %-28s %6.2f ms" % [r.node, r.saves_ms])


func _cpu_cost(n: int) -> float:
	var t := 0.0
	for i in n:
		await process_frame
		# --proc: the process step alone (physics jumps by whole ticks and hides it)
		var phys := 0.0 if "--proc" in OS.get_cmdline_user_args() else Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		t += (Performance.get_monitor(Performance.TIME_PROCESS) + phys) * 1000.0
	return t / n


func _collect_scripted(n: Node, list: Array, depth: int) -> void:
	for c in n.get_children():
		if c.get_script() != null and (c.is_processing() or c.is_physics_processing() or c.get_child_count() > 0):
			list.append(c)
		elif depth < 1:
			_collect_scripted(c, list, depth + 1)


func _write() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/perf"))
	var path := "res://artifacts/perf/%s.json" % _arg("tag", "suite")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "  "))
	f.close()
	print("PERFSUITE written ", ProjectSettings.globalize_path(path))

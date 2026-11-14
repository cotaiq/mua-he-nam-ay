extends SceneTree
# Task 7: daytime (10:00) captures of the streamed Outer World, to
# artifacts/world/. Must run WITHOUT --headless (captures need a real
# swapchain) but keep --position -4000,-4000 so the window stays off-screen.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureWorld.gd
#
# Loads the real Main.tscn (same as VerifyGame.gd), pins the clock to 10:00,
# then for each shot: teleports near the spot, lets the streamer settle
# (near-ring cells attached, is_ready_at true), pins the camera (SceneRebuilder
# free_cam) and saves a PNG.

func _initialize() -> void:
	call_deferred("_run")


func _frames(count: int) -> void:
	for i in count:
		await physics_frame
		await process_frame


# Keeps a capture camera out of the ground and its sight line clear, same
# rule as CaptureViews.gd's _clear_of_ground.
func _clear_of_ground(scene, pos: Vector3, look: Vector3) -> Vector3:
	var margin := 0.6
	pos.y = maxf(pos.y, scene._ground_height(pos.x, pos.z) + margin)
	for lift in 20:
		var blocked := false
		var n := int(ceil(pos.distance_to(look) / 0.5))
		for i in range(1, n):
			var q := pos.lerp(look, float(i) / float(n))
			if q.y < scene._ground_height(q.x, q.z) + 0.05:
				blocked = true
				break
		if not blocked:
			break
		pos.y += 0.5
	return pos


func _safe_cam(scene, pos: Vector3, look: Vector3) -> Dictionary:
	return {"pos": _clear_of_ground(scene, pos, look), "look": look}


# Teleports the player to (x, z) and waits, real wall-clock time (not frame
# count -- this scene renders far under 60 fps on first load while shader
# variants and the near ring compile/stream in, so a fixed frame budget was
# leaving cells, buildings and flora half-built in the shot), until the
# streamer's near ring is attached AND the streamer has nothing left queued
# or in flight, or a generous timeout.
func _settle_at(scene, x: float, z: float, timeout_ms := 20000) -> void:
	var wt = scene.world_terrain
	var h: float = wt.height(x, z) if wt != null and wt.ok else scene._ground_height(x, z)
	scene.player.position = Vector3(x, h + 1.0, z)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	var ws = scene.world_streamer
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		await process_frame
		if ws != null and ws.is_ready_at(x, z) and not ws.busy():
			break
	# a further settle for flora/props (WorldFlora/WorldTown builders run as
	# streamer attach stages too, but grass/rice GPU multimeshes and impostor
	# fade-ins want a couple more real seconds) and shadows/GI to catch up
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 2000:
		await process_frame
	print("CaptureWorld settle at (%.0f,%.0f): %d ms, ready=%s busy=%s fps=%.0f" % [x, z, Time.get_ticks_msec() - t0, ws.is_ready_at(x, z) if ws != null else true, ws.busy() if ws != null else false, Engine.get_frames_per_second()])


func _shot(scene, name: String, cam_pos: Vector3, look: Vector3) -> void:
	scene.free_cam = _safe_cam(scene, cam_pos, look)
	await _frames(4)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://artifacts/world/%s.png" % name)
	var dir := DirAccess.open("res://artifacts")
	if dir != null and not dir.dir_exists("world"):
		dir.make_dir("world")
	var result := image.save_png(path)
	print("CAPTURED ", path, " ok=", result == OK, " cam=", scene.free_cam.pos)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("CaptureWorld: needs a real window (do not pass --headless); exiting.")
		quit(1)
		return
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9

	var wt = scene.world_terrain
	if wt == null or not wt.ok:
		print("CaptureWorld: no world data loaded (world_terrain.ok == false); nothing to capture.")
		quit(1)
		return
	var meta: Dictionary = wt.meta
	var spawns: Dictionary = meta.get("spawn_points", {})

	# --- paddies and bamboo
	if spawns.has("paddies"):
		var p: Array = spawns.paddies
		await _settle_at(scene, float(p[0]), float(p[1]))
		var c: Vector3 = scene.player.position
		await _shot(scene, "paddy_wide", c + Vector3(-6.0, 2.4, 8.0), c + Vector3(4.0, 0.5, -2.0))
		await _shot(scene, "paddy_close", c + Vector3(1.5, 1.2, 1.5), c + Vector3(4.0, 0.3, -1.0))

	# --- the city street
	if spawns.has("city"):
		var p: Array = spawns.city
		# the city spawn sits in the middle of the market lot's flat paved
		# square; a near-ground grazing shot there is dominated by that one
		# plain surface, so look down across the street from higher up instead
		await _settle_at(scene, float(p[0]) - 25.0, float(p[1]) + 25.0)
		var c: Vector3 = scene.player.position
		await _shot(scene, "city_street", c + Vector3(6.0, 6.0, 6.0), c + Vector3(-20.0, 0.5, -20.0))
		var p2: Array = spawns.city
		await _settle_at(scene, float(p2[0]), float(p2[1]))
		var c2: Vector3 = scene.player.position
		await _shot(scene, "city_market", c2 + Vector3(-8.0, 5.0, 4.0), c2 + Vector3(6.0, 0.5, -4.0))

	# --- the meadow rolling to the sea
	if spawns.has("meadow"):
		var p: Array = spawns.meadow
		await _settle_at(scene, float(p[0]), float(p[1]))
		var c: Vector3 = scene.player.position
		await _shot(scene, "meadow_sea", c + Vector3(-10.0, 3.0, -10.0), c + Vector3(30.0, 0.0, 30.0))

	# --- surf close-up + the resort pier (east resort)
	if spawns.has("beach_east"):
		var p: Array = spawns.beach_east
		await _settle_at(scene, float(p[0]), float(p[1]))
		var c: Vector3 = scene.player.position
		var shore: float = wt.shore_at(c.x, c.z)
		await _shot(scene, "surf_close", c + Vector3(0.0, 0.4, 3.0), c + Vector3(0.0, -0.1, -6.0))
		print("CaptureWorld beach_east shore_m=%.1f" % shore)
	var resorts: Array = meta.get("resorts", [])
	for r: Dictionary in resorts:
		var pier: Array = r.get("pier", [])
		if pier.size() < 2:
			continue
		var a: Array = pier[0]
		var bpt: Array = pier[pier.size() - 1]
		var mid := Vector2((float(a[0]) + float(bpt[0])) * 0.5, (float(a[1]) + float(bpt[1])) * 0.5)
		await _settle_at(scene, mid.x, mid.y)
		var dir := Vector2(float(bpt[0]) - float(a[0]), float(bpt[1]) - float(a[1])).normalized()
		var side := Vector2(-dir.y, dir.x)
		var c2 := Vector3(mid.x, wt.height(mid.x, mid.y) + 2.0, mid.y)
		await _shot(scene, "resort_pier_%s" % String(r.get("name", "east")), c2 + Vector3(side.x * 8.0, 1.5, side.y * 8.0), c2)

	# --- each pass
	for pass_entry: Dictionary in meta.get("passes", []):
		var pts: Array = pass_entry.get("pts", [])
		if pts.size() < 2:
			continue
		var mid_pt: Array = pts[pts.size() / 2]
		var mx: float = float(mid_pt[0])
		var mz: float = float(mid_pt[1])
		await _settle_at(scene, mx, mz)
		var c3: Vector3 = scene.player.position
		var next_pt: Array = pts[mini(pts.size() / 2 + 5, pts.size() - 1)]
		var look_dir := Vector3(float(next_pt[0]) - mx, 0.0, float(next_pt[1]) - mz).normalized()
		await _shot(scene, "pass_%s" % String(pass_entry.get("name", "?")), c3 + Vector3(0.0, 3.0, 0.0) - look_dir * 6.0, c3 + look_dir * 15.0 + Vector3(0.0, 1.0, 0.0))

	print("CaptureWorld: done")
	quit(0)

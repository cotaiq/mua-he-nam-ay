extends RefCounted

# Terrain, mountains, summits and camera checks (split out of VerifyGame.gd).
# Every entry takes the verifier tree as `v` for the shared helpers
# (v._check, v._frames, v._walk, v._capture, v._tap, v.physics_frame...).


# Rugged mountains (RealismMountains): every mountain tree stands on the
# drawn ground (physics raycasts onto the mountain's own collision layer
# under each trunk's footprint), the player walks - real input, no flying -
# from the village edge up the footpath to the main summit, and a cliff face
# stops a player walking straight at it.
static func run_mountains(v, scene) -> void:
	var m = scene.mountains
	v._check(m != null and m.ok, "Rugged mountain heightfield loaded")
	if m == null or not m.ok:
		return
	var yaw0: float = scene.cam_yaw
	var heading0: float = scene.heading_angle
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var mask: int = m.TERRAIN_LAYER
	var trees := 0
	var floating := 0
	var worst := -INF
	var worst_at := Vector3.ZERO
	var no_ground := 0
	for mmi in scene.scene_root.find_children("*", "MultiMeshInstance3D", true, false):
		var n := str(mmi.name)
		var trunk := n.begins_with("mesh_120") or n.begins_with("mesh_194") or n.begins_with("mesh_235")
		var planted := n.begins_with("Mountain pine") or n.begins_with("Mountain canopy") or n.begins_with("Mountain bamboo")
		if not (trunk or planted):
			continue
		var mm: MultiMesh = mmi.multimesh
		var box: AABB = mm.mesh.get_aabb()
		for i in mm.instance_count:
			var t: Transform3D = mmi.global_transform * mm.get_instance_transform(i)
			var o := t.origin
			if not m.in_zone(o.x, o.z):
				continue
			if t.basis.get_scale().x < 0.001:
				continue # taken out of a cleared area (AreaClear: archery range, paintball field)
			# the lowest point of the scene's unit trunks, or the planted
			# trees' ground line where the trunk flares out
			var base: float = (t * Vector3(0.0, box.position.y, 0.0)).y if trunk else o.y
			var radius: float = maxf(0.15, (box.size.x * 0.5 * t.basis.get_scale().x) if trunk else 0.3 * t.basis.get_scale().x)
			var ground := INF
			for k in 5:
				var a := float(k) * TAU / 4.0
				var px := o.x + (cos(a) * radius if k > 0 else 0.0)
				var pz := o.z + (sin(a) * radius if k > 0 else 0.0)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(px, base + 60.0, pz), Vector3(px, base - 60.0, pz), mask))
				if not hit.is_empty():
					ground = minf(ground, hit.position.y)
			# the valley's own ground plane (y -0.05) covers the flat foot,
			# where the mountain heightmap dips under it
			ground = maxf(ground, -0.05) if ground != INF else -0.05
			trees += 1
			var gap := base - ground
			if gap > worst:
				worst = gap
				worst_at = o
			if gap > 0.15:
				floating += 1
	if floating > 0 or no_ground > 0:
		print("DIAG mountain trees: %d of %d float, worst %.2f m at %s, %d without ground" % [floating, trees, worst, worst_at, no_ground])
	v._check(trees > 3000 and floating == 0 and no_ground == 0, "No mountain tree base floats: %d trunks raycast, worst %.2f m above the ground (limit 0.15)" % [trees, worst])
	var wild_worst := 0.0
	for w in scene.wildlife:
		var wp: Vector3 = w.global_position
		if m.in_zone(wp.x, wp.z) and m.height(wp.x, wp.z) > 0.2:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(wp + Vector3(0.0, 40.0, 0.0), wp - Vector3(0.0, 40.0, 0.0), mask))
			if not hit.is_empty():
				wild_worst = maxf(wild_worst, absf(wp.y - hit.position.y))
	v._check(wild_worst < 0.1, "Mountain animals stand on the ground (worst %.2f m)" % wild_worst)

	# walk the footpath: hold W, steer the camera at the path ahead
	var tr: Array = m.trail
	var top: Vector3 = m.goals[m.goals.size() - 1]
	top.y = m.height(top.x, top.z)
	scene.combat.invulnerable_until = 1e12
	scene.flying = false
	var s0: Vector3 = tr[0]
	scene.player.position = Vector3(s0.x, scene._ground_height(s0.x, s0.z) + 0.2, s0.z)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(10)
	var idx := 0
	var ticks := 0
	var flew := false
	var best_d := INF
	var stall := 0
	var reached := false
	var t_start: float = scene.elapsed
	Input.action_press("move_forward")
	while ticks < 12000:
		await v.physics_frame
		ticks += 1
		var p: Vector3 = scene.player.position
		# follow the path like a walker would: find where we are along it
		# (nearest point on the next few segments) and head 1.6 m beyond
		var best_seg := idx
		var best_dist := INF
		var best_t := 0.0
		for k in range(idx, mini(idx + 6, tr.size() - 1)):
			var a2 := Vector2(tr[k].x, tr[k].z)
			var b2 := Vector2(tr[k + 1].x, tr[k + 1].z)
			var ab := b2 - a2
			var t := clampf((Vector2(p.x, p.z) - a2).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
			var dd := (a2 + ab * t).distance_to(Vector2(p.x, p.z))
			if dd < best_dist:
				best_dist = dd
				best_seg = k
				best_t = t
		idx = best_seg
		var ahead := 1.6
		var k2 := idx
		var t2 := best_t
		var aim2 := Vector2(tr[k2].x, tr[k2].z).lerp(Vector2(tr[mini(k2 + 1, tr.size() - 1)].x, tr[mini(k2 + 1, tr.size() - 1)].z), t2)
		while ahead > 0.0 and k2 < tr.size() - 1:
			var nxt := Vector2(tr[k2 + 1].x, tr[k2 + 1].z)
			var step := aim2.distance_to(nxt)
			if step >= ahead:
				aim2 = aim2.lerp(nxt, ahead / maxf(step, 1e-6))
				ahead = 0.0
			else:
				ahead -= step
				aim2 = nxt
				k2 += 1
		var aim := Vector3(aim2.x, 0.0, aim2.y)
		var d := Vector2(aim.x - p.x, aim.z - p.z)
		scene.cam_yaw = atan2(d.x, d.y)
		flew = flew or scene.flying
		if idx >= tr.size() - 3 and Vector2(top.x - p.x, top.z - p.z).length() < 1.2:
			reached = true
			break
		var left := float(tr.size() - idx) * 2.0 - best_t * 2.0
		if left < best_d - 0.2:
			best_d = left
			stall = 0
		else:
			stall += 1
			if stall > 360:
				print("DIAG mountain walk: stuck at %s (path %d/%d, aim %s)" % [p, idx, tr.size(), aim])
				break
	Input.action_release("move_forward")
	await v._frames(3)
	var end: Vector3 = scene.player.position
	print("DIAG mountain walk: %d ticks, %.0f s, end %s, summit %s" % [ticks, scene.elapsed - t_start, end, top])
	v._check(reached and not flew and end.y > top.y - 1.5 and scene.player.is_on_floor(), "Walking (not flying) from the village edge up the footpath reaches the main summit (y %.1f of %.1f m)" % [end.y, top.y])

	# a cliff face: a rise of >= 4.5 m within 3 m, flat ground before it
	var cliff := _find_cliff(m, s0, scene.transit)
	v._check(not cliff.is_empty(), "Found a cliff face to test")
	if not cliff.is_empty():
		var foot: Vector3 = cliff.foot
		var dir: Vector3 = cliff.dir
		var st: Vector3 = foot - dir * 3.0
		scene.player.position = Vector3(st.x, scene._ground_height(st.x, st.z) + 0.2, st.z)
		scene.player.velocity = Vector3.ZERO
		scene.cam_yaw = atan2(dir.x, dir.z)
		scene.notify_teleport()
		await v._frames(10)
		var y0: float = scene.player.position.y
		Input.action_press("move_forward")
		for i in 300:
			await v.physics_frame
			scene.cam_yaw = atan2(dir.x, dir.z)
		Input.action_release("move_forward")
		await v._frames(3)
		var q: Vector3 = scene.player.position
		var past := (q - foot).dot(dir)
		print("DIAG cliff: foot %s top %.1f, player %s (past the foot %.2f m, rose %.2f m)" % [foot, cliff.top, q, past, q.y - y0])
		# blocked = never got up it; a diagonal face lets the player slide
		# along its foot, so how far they moved along `dir` isn't the test
		var below_top: bool = q.y < scene._ground_height(q.x - dir.x * 2.0, q.z - dir.z * 2.0) + 1.0 or past < 2.4
		v._check(q.y < y0 + (cliff.top - y0) * 0.5 and below_top, "A steep cliff face blocks walking (rose %.2f m of %.1f, slid %.1f m along its foot)" % [q.y - y0, cliff.top - y0, past])
	scene.combat.invulnerable_until = 0.0
	# later checks aim from the player's facing: leave it as it was
	scene.cam_yaw = yaw0
	scene.heading_angle = heading0
	if scene.player_visual != null:
		scene.player_visual.rotation = Vector3(0.0, heading0, 0.0)


# Follow camera vs the mountain (wave 4 camera fix): walk the player with
# real input up the footpath and then along a steep slope while the camera
# orbits a full 360 deg at each of several pitches. Every physics tick the
# camera must stay >= 0.3 m over _ground_height and have no mountain ground
# (TERRAIN_LAYER) between it and the player's head, and its boom length must
# not flip in and out from one tick to the next.
static func run_camera_terrain(v, scene) -> void:
	var m = scene.mountains
	if m == null or not m.ok:
		return
	var yaw0: float = scene.cam_yaw
	var pitch0: float = scene.cam_pitch
	var heading0: float = scene.heading_angle
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	scene.combat.invulnerable_until = 1e12
	scene.flying = false
	var stats := {"frames": 0, "worst": INF, "worst_at": Vector3.ZERO, "low": 0, "blocked": 0, "block_at": Vector3.ZERO, "flips": 0, "last_dd": 0.0, "last_d": -1.0}
	var pitches := [0.24, -0.4, 0.75, 1.2]
	# 1) the footpath, 1500 ticks up from the village edge
	var tr: Array = m.trail
	var s0: Vector3 = tr[0]
	scene.player.position = Vector3(s0.x, scene._ground_height(s0.x, s0.z) + 0.2, s0.z)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(30)
	var idx := 0
	for tick in 1500:
		var p: Vector3 = scene.player.position
		while idx < tr.size() - 2 and Vector2(tr[idx].x - p.x, tr[idx].z - p.z).length() < 1.6:
			idx += 1
		var w := Vector2(tr[idx].x - p.x, tr[idx].z - p.z)
		_cam_orbit_input(scene, w, tick, pitches)
		await v.physics_frame
		_cam_sample(scene, space, m, stats)
	var path_end: Vector3 = scene.player.position
	# 2) along (across) a steep slope near the footpath, 4 s each way
	var s := _find_steep(m, path_end)
	v._check(not s.is_empty(), "Found a steep slope for the camera check")
	if not s.is_empty():
		var sp: Vector3 = s.p
		var up: Vector3 = s.up
		scene.player.position = sp + Vector3(0.0, 0.2, 0.0)
		scene.player.velocity = Vector3.ZERO
		scene.cam_yaw = atan2(-up.x, -up.z) # camera on the uphill side
		scene.notify_teleport()
		await v._frames(30)
		var along := Vector2(-up.z, up.x)
		for tick in 960:
			var dirv := along if (tick / 240) % 2 == 0 else -along
			_cam_orbit_input(scene, dirv, tick, pitches)
			await v.physics_frame
			_cam_sample(scene, space, m, stats)
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		Input.action_release(a)
	await v._frames(3)
	# the worst case on film: standing on the steep slope, the camera swung
	# round to the uphill side, at three pitches
	if not s.is_empty():
		var up2: Vector3 = s.up
		scene.player.position = s.p + Vector3(0.0, 0.2, 0.0)
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		var shot := 0
		for pitch in [0.24, -0.4, 0.75]:
			scene.cam_yaw = atan2(-up2.x, -up2.z)
			scene.cam_pitch = pitch
			for i in 70:
				await v.physics_frame
				_cam_sample(scene, space, m, stats)
			shot += 1
			print("DIAG camera slope shot %d: cam %s, player %s, boom %s" % [shot, scene.camera.global_position, scene.player.global_position, scene.cam_debug])
			await v._capture("camera-slope-uphill-%d.png" % shot)
	print("DIAG camera terrain: %d ticks, lowest %.2f m at %s, %d under 0.3 m, %d blocked (e.g. %s), %d in/out flips, footpath to %s" % [stats.frames, stats.worst, stats.worst_at, stats.low, stats.blocked, stats.block_at, stats.flips, path_end])
	v._check(stats.frames > 2000 and stats.low == 0, "Follow camera stays >= 0.3 m over the mountain while walking and orbiting (lowest %.2f m over %d ticks)" % [stats.worst, stats.frames])
	v._check(stats.blocked == 0, "No mountain ground between the follow camera and the player's head (%d of %d ticks blocked)" % [stats.blocked, stats.frames])
	v._check(stats.flips <= stats.frames / 100, "Follow camera boom doesn't flip in and out tick to tick (%d flips)" % stats.flips)
	scene.combat.invulnerable_until = 0.0
	scene.cam_yaw = yaw0
	scene.cam_pitch = pitch0
	scene.heading_angle = heading0
	if scene.player_visual != null:
		scene.player_visual.rotation = Vector3(0.0, heading0, 0.0)


# Holds the move keys (real Input, analog strengths) so the player heads
# along world direction `w` whatever the camera's yaw, while the camera
# orbits 360 deg every 240 ticks and steps through `pitches` each turn.
static func _cam_orbit_input(scene, w: Vector2, tick: int, pitches: Array) -> void:
	scene.cam_yaw = fposmod(scene.cam_yaw + TAU / 240.0, TAU)
	scene.cam_pitch = pitches[(tick / 240) % pitches.size()]
	var d := w.normalized() if w.length() > 0.01 else Vector2.ZERO
	var y: float = scene.cam_yaw
	var f := d.x * sin(y) + d.y * cos(y)
	var r := -d.x * cos(y) + d.y * sin(y)
	for pair in [["move_forward", f], ["move_back", -f], ["move_right", r], ["move_left", -r]]:
		if pair[1] > 0.02:
			Input.action_press(pair[0], pair[1])
		else:
			Input.action_release(pair[0])


static func _cam_sample(scene, space: PhysicsDirectSpaceState3D, m, stats: Dictionary) -> void:
	var c: Vector3 = scene.camera.global_position
	var head: Vector3 = scene.player.global_position + Vector3(0.0, scene.CAM_HEAD_Y, 0.0)
	var clear: float = c.y - scene._ground_height(c.x, c.z, c.y)
	stats.frames += 1
	if clear < stats.worst:
		stats.worst = clear
		stats.worst_at = c
	if clear < 0.3:
		stats.low += 1
	var a := space.intersect_ray(PhysicsRayQueryParameters3D.create(head, c, m.TERRAIN_LAYER))
	var b := space.intersect_ray(PhysicsRayQueryParameters3D.create(c, head, m.TERRAIN_LAYER))
	if not a.is_empty() or not b.is_empty():
		if stats.blocked == 0:
			stats.block_at = c
		stats.blocked += 1
	var d: float = scene.cam_debug.get("dist", -1.0)
	if stats.last_d >= 0.0 and d >= 0.0:
		var dd: float = d - stats.last_d
		if absf(dd) > 0.03 and absf(stats.last_dd) > 0.03 and signf(dd) != signf(stats.last_dd):
			stats.flips += 1
		stats.last_dd = dd
	stats.last_d = d


# A steep (40-48 deg) walkable slope that keeps rising 5 m over the next 8 m
# uphill, nearest to `near`.
static func _find_steep(m, near: Vector3) -> Dictionary:
	var best := {}
	var best_d := INF
	for iz in range(8, m.n - 8, 3):
		for ix in range(8, m.n - 8, 3):
			var x: float = m.x0 + ix
			var z: float = m.z0 + iz
			if not m.in_zone(x, z) or m.height(x, z) < 3.0:
				continue
			var sl: float = m.slope_at(x, z)
			if sl < 0.85 or sl > 1.1:
				continue
			var u := Vector3(m.height(x + 0.7, z) - m.height(x - 0.7, z), 0.0, m.height(x, z + 0.7) - m.height(x, z - 0.7)).normalized()
			if m.height(x + u.x * 8.0, z + u.z * 8.0) - m.height(x, z) < 5.0:
				continue
			var dd := Vector2(x - near.x, z - near.z).length()
			if dd < best_d:
				best_d = dd
				best = {"p": Vector3(x, m.height(x, z), z), "up": u}
	return best


# The cliff nearest the footpath start: a >= 4.5 m rise over 3 m (56 deg+)
# along +/-x or +/-z, with walkable, level ground in front of its foot.
# (tr: Transit; the roads it cut through the passes are meant to be walked,
# so a cliff with one of them within 12 m doesn't count)
static func _find_cliff(m, near: Vector3, tr = null) -> Dictionary:
	var best := {}
	var best_d := INF
	var n: int = m.n
	for iz in range(8, n - 8, 2):
		for ix in range(8, n - 8, 2):
			var x: float = m.x0 + ix
			var z: float = m.z0 + iz
			if not m.in_zone(x, z) or (x > 8.0 and x < 78.0 and z > -262.0 and z < -135.0):
				continue # not the waterfall and its gorge (kept as they were)
			var h0: float = m.height(x, z)
			if h0 < 1.0:
				continue
			for d in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
				var rise: float = m.height(x + d.x * 3.0, z + d.z * 3.0) - h0
				var half: float = m.height(x + d.x * 1.5, z + d.z * 1.5) - h0
				if rise < 4.5 or half < 2.0 or rise - half < 2.0:
					continue
				var before: float = absf(h0 - m.height(x - d.x * 3.0, z - d.z * 3.0))
				var side: float = absf(m.height(x + d.z * 2.0, z + d.x * 2.0) - m.height(x - d.z * 2.0, z - d.x * 2.0))
				if before > 1.2 or side > 1.5:
					continue
				var dd := Vector2(x - near.x, z - near.z).length()
				if dd < best_d and tr != null and tr.ok:
					var roadside := false
					for k in range(-4, 5):
						if tr.on_road(x + d.x * float(k) * 3.0, z + d.z * float(k) * 3.0, 6.0):
							roadside = true
							break
					if roadside:
						continue
				if dd < best_d:
					best_d = dd
					best = {"foot": Vector3(x, h0, z), "dir": d, "top": h0 + rise}
	return best


# Summit flags (wave 4 Task 3): stand the player at one of the 5 chosen
# summits and let the real proximity check (Summits.update, ticking every
# 0.2 s through _physics_process) fire the first-touch reward.
static func run_summits(v, scene) -> void:
	var s = scene.summits
	v._check(s != null and s.points.size() == 5, "5 summit flags are placed (%d)" % (s.points.size() if s != null else 0))
	if s == null or s.points.is_empty():
		return
	# The mountain-walk check above already reaches the main summit (the
	# footpath's end, which _pick_summits always anchors as one of the 5) —
	# so pick one that's still untouched to prove the first-touch reward.
	var pt: Dictionary = s.points[0]
	for cand in s.points:
		if not cand.reached:
			pt = cand
			break
	var coins0: int = scene.inventory.coins
	var xp0: int = scene.stats.xp
	var level0: int = scene.stats.level
	var pos: Vector3 = pt.pos
	scene.player.position = pos + Vector3(0.5, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(30)
	v._check(pt.reached, "Touching %s records the summit as reached" % pt.name)
	v._check(scene.inventory.coins >= coins0 + 20, "The summit reward pays 20 xu (%d -> %d)" % [coins0, scene.inventory.coins])
	v._check(scene.stats.xp > xp0 or scene.stats.level > level0, "The summit reward pays 40 KN (xp %d -> %d)" % [xp0, scene.stats.xp])
	var toast_now: String = scene.toast_label.text if scene.toast_label != null else ""
	var toast_queued: bool = scene.toast_queue.any(func(m): return "Chinh phục" in m)
	v._check("Chinh phục" in toast_now or toast_queued, "The summit toast names the peak (%s)" % toast_now)


# SDFGI crash guard (final-review I2/I3): a fast orbit flick keeps GI on; a
# teleport turns it off, and it only returns after at least 300 ms.
static func run_sdfgi_guard(v, scene) -> void:
	var rl = scene.realism
	var env: Environment = scene.environment_settings
	# The flick is swung in the open (the middle of the kids' football ground),
	# not wherever the archery checks left the player: there a swing could carry
	# the camera over a roof or into a wall, whose ground/boom clamps lift or pull
	# it in by more than the guard's jump distance in one tick. The bow is lowered
	# and the camera's glide has settled before it starts.
	scene.player.position = Vector3(-0.5, 0.5, -134.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	for i in 600:
		var aiming: bool = scene.archery != null and float(scene.archery.aim_blend) > 0.001
		if rl._gi_resume_frame < 0 and not rl._gi_settling and not aiming:
			break
		await v._frames(1)
	if rl.quality < 3 or not env.sdfgi_enabled:
		print("SKIP SDFGI guard checks: quality=%d sdfgi=%s" % [rl.quality, env.sdfgi_enabled])
		return
	var gi_kept := true
	var cam_prev: Vector3 = scene.camera.global_position
	var cam_step := 0.0
	for flick in 4:
		scene.cam_yaw += 0.76 # a ~190 px mouse flick in one tick (0.004 rad/px)
		for i in 10:
			await v._frames(1)
			var cam_now: Vector3 = scene.camera.global_position
			cam_step = maxf(cam_step, cam_now.distance_to(cam_prev))
			cam_prev = cam_now
			if gi_kept and not env.sdfgi_enabled:
				print("DIAG sdfgi flick %d frame %d: GI off, camera %s, largest step per frame so far %.2f m, settling %s, player %s" % [flick, i, cam_now, cam_step, rl._gi_settling, scene.player.global_position])
			gi_kept = gi_kept and env.sdfgi_enabled
	v._check(gi_kept, "A fast camera orbit keeps SDFGI on")
	scene.player.position = scene.respawn_point()
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	var t0 := Time.get_ticks_msec()
	v._check(not env.sdfgi_enabled, "A teleport turns SDFGI off")
	var back_ms := -1
	for i in 600:
		await v._frames(1)
		if env.sdfgi_enabled:
			back_ms = Time.get_ticks_msec() - t0
			break
	print("SDFGI back after teleport: %d ms" % back_ms)
	v._check(back_ms >= 300, "SDFGI returns after a teleport, no sooner than 300 ms")

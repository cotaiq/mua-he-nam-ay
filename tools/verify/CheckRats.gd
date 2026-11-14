extends RefCounted

# Rat-hunt checks and helpers (split out of VerifyGame.gd).
# `v` = the verifier tree.


# Rat hunt fix (2026-09-27): "Cầm rổ bắt chuột" driven with real inputs
# (E, F, WASD steered by cam_yaw, Shift, Z creep). The rats are never
# moved or frozen by the check; only the player is placed (notify_teleport).
static func _rat_release() -> void:
	for act in ["move_forward", "move_back", "move_left", "move_right", "move_run", "move_jump", "move_sneak", "act_interact", "act_pickup"]:
		if InputMap.has_action(act):
			Input.action_release(act)


# The drawn surface under a point: a ray down onto the terrain and the
# ground-cover layer (19), else the map's ground height.
static func _rat_surface(scene, x: float, z: float) -> float:
	var base: float = scene._ground_height(x, z)
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, base + 0.6, z), Vector3(x, base - 0.6, z), 1 | (1 << 18))
	q.exclude = [scene.player.get_rid()]
	var hit: Dictionary = scene.get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or (hit.normal as Vector3).y < 0.6 or float(hit.position.y) > base + 0.35:
		return base
	return float(hit.position.y)


static func _rat_free(rh) -> Array:
	return rh.rats.filter(func(r): return str(r.state) in ["idle", "peek", "scurry"] and (r.node as Node3D).visible)


static func _rat_nearest(scene, rats: Array, far := false) -> Array:
	var p: Vector3 = scene.player.global_position
	var at := Vector2(p.x, p.z)
	rats.sort_custom(func(a, b): return (a.pos.distance_to(at) > b.pos.distance_to(at)) if far else (a.pos.distance_to(at) < b.pos.distance_to(at)))
	return rats


# Walks (Z creep / Shift run) toward rat `r` until within `stop` m, steering
# with the camera yaw. Stops early once the rat is scared.
static func _rat_approach(v, scene, r, stop: float, sneak: bool, run: bool, max_ticks := 900) -> Dictionary:
	var flights0 := int(r.flights)
	var scared := false
	if sneak:
		Input.action_press("move_sneak")
	if run:
		Input.action_press("move_run")
	Input.action_press("move_forward")
	var reached := false
	for i in max_ticks:
		await v.physics_frame
		var p: Vector3 = scene.player.global_position
		var d: Vector2 = r.pos - Vector2(p.x, p.z)
		if str(r.state) in ["flee", "burrow", "hidden"] or int(r.flights) != flights0:
			scared = true
			break
		if d.length() <= stop:
			reached = true
			break
		scene.cam_yaw = atan2(d.x, d.y)
	Input.action_release("move_forward")
	Input.action_release("move_run")
	Input.action_release("move_sneak")
	return {"reached": reached, "scared": scared}


static func _rat_wait_slam(v, rh, ticks: int) -> void:
	for k in ticks:
		await v.physics_frame
		if rh.slam.get("phase", "") != "slam":
			break


static func run(v, scene) -> void:
	var rh = scene.rat_hunt
	v._check(rh != null and rh.rats.size() == 5, "Rat hunt: 5 rats on the plank yard (%d)" % (rh.rats.size() if rh != null else 0))
	if rh == null or rh.rats.size() < 5:
		return
	var RR = rh.RatRules
	v._w4_reset(scene)
	_rat_release()
	scene._set_time(false)
	scene.combat.invulnerable_until = 1e12
	if scene.stats != null:
		scene.stats.hp = scene.stats.max_hp()
	if not scene.activity.is_empty():
		scene._end_activity(false)
	# start at the granary with E
	await v._place(scene, Vector3(14.3, 0.0, -17.6))
	await v._frames(10)
	var prompt0: String = scene._prompt()
	v._check(prompt0.begins_with("E · Cầm rổ bắt chuột"), "Rat hunt: by the granary the prompt offers E (%s)" % prompt0)
	await v._tap("act_interact")
	v._check(scene.activity.get("id") == "rats", "Rat hunt: E starts it")
	if scene.activity.get("id") != "rats":
		return
	await v._frames(4)
	var prompt1: String = scene._prompt()
	v._check(prompt1.contains("F úp rổ") and prompt1.contains("rón rén") and prompt1.ends_with("E để dừng"), "Rat hunt: the prompt says F slams, Z creeps, E stops (%s)" % prompt1)
	var hb: Node3D = rh.basket_hand
	v._check(hb != null and hb.visible and hb.is_inside_tree() and hb.get_parent() == scene._player_hand(), "Rat hunt: the rổ is in the player's right hand")
	var all_back := true
	var back_info := []
	for r in rh.rats:
		all_back = all_back and (r.node as Node3D).visible and str(r.state) != "caught" and r.pos.distance_to(r.base) < 0.3
		back_info.append("%s %.2f" % [r.state, r.pos.distance_to(r.base)])
	v._check(all_back, "Rat hunt: starting puts all 5 rats back at their spots (%s)" % ", ".join(back_info))
	# the rats live: feet on the drawn surface, facing the way they run
	var worst_y := 0.0
	var worst_face := 0.0
	var moving_samples := 0
	var last := {}
	for i in 300:
		await v.physics_frame
		for r in rh.rats:
			var n: Node3D = r.node
			if not n.visible:
				last.erase(n)
				continue
			var gp := n.global_position
			worst_y = maxf(worst_y, absf(gp.y - _rat_surface(scene, gp.x, gp.z)))
			if last.has(n):
				var vel := Vector2(gp.x - last[n].x, gp.z - last[n].z) * float(Engine.physics_ticks_per_second)
				if vel.length() > 0.5:
					moving_samples += 1
					worst_face = maxf(worst_face, absf(rad_to_deg(angle_difference(n.rotation.y, atan2(vel.x, vel.y)))))
			last[n] = gp
	v._check(worst_y < 0.03, "Rat hunt: the rats' feet stay on the drawn surface (worst %.3f m)" % worst_y)
	v._check(moving_samples > 10 and worst_face < 20.0, "Rat hunt: a moving rat faces the way it runs (worst %.1f° over %d samples)" % [worst_face, moving_samples])
	# creeping (Z) up to ~1.6 m doesn't scare a rat, and F then catches it
	var crept := false
	var caught := false
	for attempt in 5:
		var free := _rat_free(rh)
		if free.is_empty():
			await v._frames(90)
			continue
		var target = _rat_nearest(scene, free)[0]
		var res: Dictionary = await _rat_approach(v, scene, target, 1.6, true, false)
		print("RAT creep attempt %d: reached=%s scared=%s speed=%.2f" % [attempt, res.reached, res.scared, rh.player_speed])
		if not res.reached:
			await v._frames(90)
			continue
		crept = true
		var p2: Vector3 = scene.player.global_position
		var in_cone: bool = RR.in_catch_cone(Vector2(p2.x, p2.z), scene.heading_angle, target.pos)
		var coins0: int = scene.inventory.coins
		await v._tap("act_pickup")
		await _rat_wait_slam(v, rh, 60)
		if not in_cone or rh.last_result != "caught":
			print("RAT slam after creep: in_cone=%s result=%s state=%s" % [in_cone, rh.last_result, target.state])
			for k in 120:
				await v.physics_frame
				if rh.slam.is_empty():
					break
			await v._frames(60)
			continue
		v._check(str(target.state) == "trapped", "Rat hunt: F slams the rổ over the rat inside the cone (%s)" % target.state)
		var bw: Vector3 = rh.basket_world.global_position
		v._check(rh.basket_world.visible and rh.basket_world.global_basis.y.y < -0.9 and Vector2(bw.x, bw.z).distance_to(target.pos) < 0.2, "Rat hunt: the upside-down basket sits over the trapped rat")
		for k in 150:
			await v.physics_frame
			if rh.slam.is_empty():
				break
		v._check(rh.score == 1 and str(target.state) == "caught" and not (target.node as Node3D).visible and scene.inventory.coins == coins0 + rh.COIN_PER_RAT, "Rat hunt: after the wriggle it counts 1/5 and pays %d xu (score %d, +%d xu)" % [rh.COIN_PER_RAT, rh.score, scene.inventory.coins - coins0])
		v._check(rh.basket_hand.visible and not rh.basket_world.visible, "Rat hunt: the rổ comes back to the hand")
		caught = true
		break
	v._check(crept, "Rat hunt: creeping (Z) up to 1.6 m doesn't scare a rat")
	v._check(caught, "Rat hunt: a slam at a crept-up rat inside the cone catches it")
	# a slam facing away from a rat right behind the player misses it
	await v._frames(70)
	var behind_ok := false
	for attempt in 5:
		var free := _rat_free(rh)
		if free.is_empty():
			await v._frames(120)
			continue
		var target = _rat_nearest(scene, free)[0]
		# stop just outside the 1.5 m creep scare radius (RatRules.SCARE_SNEAK):
		# at or inside it the rat's own perception can flee it on the very
		# tick the player arrives, racing the "reached" check below.
		var res: Dictionary = await _rat_approach(v, scene, target, 1.6, true, false)
		if not res.reached:
			await v._frames(90)
			continue
		# turn round: a short creep back (S) faces the player away from it
		Input.action_press("move_sneak")
		Input.action_press("move_back")
		await v._frames(3)
		Input.action_release("move_back")
		Input.action_release("move_sneak")
		await v._frames(10)
		var p2: Vector3 = scene.player.global_position
		var d: float = target.pos.distance_to(Vector2(p2.x, p2.z))
		var in_cone: bool = RR.in_catch_cone(Vector2(p2.x, p2.z), scene.heading_angle, target.pos)
		var any_in_cone := false
		for r in _rat_free(rh):
			any_in_cone = any_in_cone or RR.in_catch_cone(Vector2(p2.x, p2.z), scene.heading_angle, r.pos)
		if any_in_cone:
			continue # another rat in front: not the test we want
		await v._tap("act_pickup")
		await _rat_wait_slam(v, rh, 60)
		print("RAT miss attempt %d: in_cone=%s d=%.2f result=%s state=%s" % [attempt, in_cone, d, rh.last_result, target.state])
		# d has slack: the target can still be mid scurry-burst (~2.5 m/s,
		# RatRules) while the player's short turn-round plays out, so it may
		# have moved well past the ~1.6 m the player stopped at. Bounded well
		# under MISS_SCARE (4.0 m) still confirms this was the nearby rat.
		v._check(not in_cone and d < 3.5 and rh.last_result == "miss" and str(target.state) != "trapped", "Rat hunt: a slam facing away from a rat %.1f m behind misses it (%s)" % [d, rh.last_result])
		var fled := 0
		for r in rh.rats:
			if str(r.state) in ["flee", "burrow", "hidden"]:
				fled += 1
		v._check(fled >= 1, "Rat hunt: a miss scares the rats close by (%d running or hiding)" % fled)
		behind_ok = true
		break
	v._check(behind_ok, "Rat hunt: found a rat to miss")
	for k in 90:
		await v.physics_frame
		if rh.slam.is_empty():
			break
	# running at a rat: it hears the player from ~5 m and runs away
	await v._frames(420) # everyone out of the burrows again
	var ran_ok := false
	for attempt in 4:
		var free := _rat_free(rh)
		if free.is_empty():
			await v._frames(120)
			continue
		var target = _rat_nearest(scene, free, true)[0]
		var p: Vector3 = scene.player.global_position
		if target.pos.distance_to(Vector2(p.x, p.z)) < 6.5:
			# back off first (walking) so the run starts outside 5 m
			Input.action_press("move_forward")
			for k in 240:
				await v.physics_frame
				p = scene.player.global_position
				var here := Vector2(p.x, p.z)
				var away: Vector2 = here - target.pos
				if away.length() > 7.0:
					break
				var dir: Vector2 = away.normalized()
				if here.x > 22.5 or here.x < 15.0 or here.y > -12.5 or here.y < -19.5:
					dir = (dir + (Vector2(19.0, -16.0) - here).normalized() * 1.5).normalized() # stay on the yard
				scene.cam_yaw = atan2(dir.x, dir.y)
			Input.action_release("move_forward")
			await v._frames(40)
			if not (str(target.state) in ["idle", "peek", "scurry"]):
				continue
		var res: Dictionary = await _rat_approach(v, scene, target, 0.6, false, true, 300)
		if not res.scared:
			continue
		var pp: Vector3 = scene.player.global_position
		var at_scare := Vector2(pp.x, pp.z).distance_to(target.pos)
		var from_pos: Vector2 = target.pos
		var away_dir: Vector2 = (target.pos - Vector2(pp.x, pp.z)).normalized()
		await v._frames(36)
		var moved: Vector2 = target.pos - from_pos
		print("RAT run: scared at %.2f m, moved %.2f m (%.2f away), state %s" % [at_scare, moved.length(), moved.dot(away_dir), target.state])
		v._check(at_scare > 3.6 and at_scare <= 5.3, "Rat hunt: a running player is heard from ~5 m (%.2f m)" % at_scare)
		v._check(moved.dot(away_dir) > 0.5 or str(target.state) == "hidden", "Rat hunt: the rat runs away from the running player (%.2f m away, %s)" % [moved.dot(away_dir), target.state])
		ran_ok = true
		break
	_rat_release()
	v._check(ran_ok, "Rat hunt: found a rat to run at")
	# winning: the score set to 4, one more real catch wins and pays
	await v._frames(420)
	rh.score = RR.WIN - 1
	var coins_w: int = scene.inventory.coins
	var candy0: int = scene.inventory.count("keo_lac")
	var xp0: int = v._total_xp(scene.stats)
	var won := false
	for attempt in 6:
		var free := _rat_free(rh)
		if free.is_empty():
			await v._frames(120)
			continue
		var wt = _rat_nearest(scene, free)[0]
		# 1.6 m, same margin outside RatRules.SCARE_SNEAK (1.5 m) as the
		# earlier creep-catch check: at 1.4-1.5 m the rat's own perception
		# can flee it the instant the player arrives.
		var res: Dictionary = await _rat_approach(v, scene, wt, 1.6, true, false)
		if not res.reached:
			await v._frames(90)
			continue
		await v._tap("act_pickup")
		for k in 200:
			await v.physics_frame
			if rh.slam.is_empty() or scene.activity.is_empty():
				break
		print("RAT win attempt %d: score=%d last_result=%s activity_empty=%s" % [attempt, rh.score, rh.last_result, scene.activity.is_empty()])
		if scene.activity.is_empty():
			won = true
			break
		await v._frames(60)
	v._check(won and not rh.active, "Rat hunt: the 5th catch wins and ends the game")
	v._check(scene.inventory.coins - coins_w == rh.COIN_PER_RAT + rh.WIN_COINS and scene.inventory.count("keo_lac") - candy0 == 2 and v._total_xp(scene.stats) > xp0, "Rat hunt: winning pays %d xu, 2 kẹo lạc and XP (+%d xu, +%d kẹo, +%d KN)" % [rh.COIN_PER_RAT + rh.WIN_COINS, scene.inventory.coins - coins_w, scene.inventory.count("keo_lac") - candy0, v._total_xp(scene.stats) - xp0])
	v._check(not rh.basket_hand.visible and not rh.basket_world.visible, "Rat hunt: after the game the rổ is gone from the hand")
	# starting again: all 5 back, nothing caught, score 0; E stops
	var caught_before: int = rh.rats.filter(func(r): return str(r.state) == "caught").size()
	await v._place(scene, Vector3(14.3, 0.0, -17.6))
	await v._frames(10)
	await v._tap("act_interact")
	var reset_ok: bool = scene.activity.get("id") == "rats" and rh.score == 0
	for r in rh.rats:
		reset_ok = reset_ok and (r.node as Node3D).visible and str(r.state) != "caught" and not (r.node as Node3D).get_meta("caught", false) and r.pos.distance_to(r.base) < 0.3
	v._check(caught_before >= 2 and reset_ok, "Rat hunt: starting again brings all 5 rats back (%d had been caught)" % caught_before)
	await v._tap("act_interact")
	v._check(scene.activity.is_empty() and not rh.active and not rh.basket_hand.visible, "Rat hunt: E stops the game and puts the rổ away")
	_rat_release()

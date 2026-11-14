extends RefCounted

# Bicycle and races checks (split out of VerifyGame.gd).
# `v` = the verifier tree; the _race_* helpers stay there (CheckWolves
# shares them).

const RaceRules = preload("res://game/life/activities/RaceRules.gd")


# The player's bicycle (wave 4 Task 1): parked in the Nhà em yard; E beside it
# mounts (the prompt says so first); a scripted ride 20 m up the west village
# road moves the bike, turns the wheels and the crank, and keeps both feet on
# their pedals (the ball of each foot within 5 cm of the pedal, 60 sampled
# frames) and both fists on the grips; E stops and gets off; hitting the
# fence at speed and steep mountain ground off the path both throw the rider;
# the save keeps where the bike was left.
static func run_bike(v, scene) -> void:
	var b = scene.bike
	v._check(b != null, "The player's bicycle exists")
	if b == null:
		return
	var HB = preload("res://game/life/village/HouseBuilder.gd")
	var yard: Rect2 = HB.lot_rect()
	v._check(yard.has_point(Vector2(b.global_position.x, b.global_position.z)) and b.state == 0, "The bicycle is parked in the Nhà em yard (%s)" % b.global_position)
	scene.combat.invulnerable_until = 0.0
	for act in ["move_forward", "move_back", "move_left", "move_right", "move_run", "move_jump", "act_interact"]:
		Input.action_release(act) # nothing held over from the HUD checks
	# out on the west village road, the player beside it
	var start := Vector3(-46.6, 0.0, -8.0)
	start.y = scene._ground_height(start.x, start.z)
	b.place(start, 0.0)
	scene.player.global_position = start + Vector3(0.6, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	for i in 90: # no dash or jump still carrying the player
		if scene.roll_left <= 0.0 and scene.player.is_on_floor():
			break
		await v._frames(1)
	scene.player.global_position = start + Vector3(0.6, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	await v._frames(10)
	v._check(Vector2(scene.player.global_position.x - start.x - 0.6, scene.player.global_position.z - start.z).length() < 0.15, "The player stays where placed beside the bike (%s)" % scene.player.global_position)
	var probe := PhysicsRayQueryParameters3D.create(b.global_position + Vector3(-1.0, 0.45, 0.0), b.global_position + Vector3(1.0, 0.45, 0.0))
	probe.exclude = [scene.player.get_rid()]
	v._check(not scene.player.get_world_3d().direct_space_state.intersect_ray(probe).is_empty(), "The parked bike is solid (a collider across the frame)")
	var prompt: String = scene._prompt()
	v._check(prompt == "E · Lên xe đạp", "Beside the bike the prompt is E · Lên xe đạp (%s)" % prompt)
	scene._interact()
	v._check(b.riding_or_mounting(), "E beside the bike mounts it")
	await v._frames(40)
	v._check(b.riding() and scene._prompt().ends_with("E xuống xe"), "Riding: the prompt offers E to get off (%s)" % scene._prompt())
	var hand = scene.player_rig.get("realism", {}).get("hand_r")
	v._check(hand != null and not hand.visible, "Riding hides the held tool")
	var p0: Vector3 = b.global_position
	var crank0: float = b.crank
	b.input_override = {"throttle": 1.0, "steer": 0.0}
	var worst_foot := 0.0
	var worst_hand := 0.0
	var samples := 0
	var crank_turned := 0.0
	var wheel_turned := 0.0
	var last_crank: float = b.crank
	var last_wheel: float = b.wheel_angle
	var t0 := Engine.get_physics_frames()
	var ridden := 0.0
	# 20 m of pedalling, then (at a low frame rate, where fewer frames are
	# drawn per metre) brake and keep sampling the seated rider to 60 frames
	while (ridden < 20.0 or samples < 60) and Engine.get_physics_frames() - t0 < 1800:
		if ridden >= 20.0:
			b.input_override = {"throttle": 0.0, "steer": 0.0, "hard": true}
		await v.physics_frame
		await v.process_frame
		crank_turned += absf(wrapf(b.crank - last_crank, -PI, PI))
		wheel_turned += absf(wrapf(b.wheel_angle - last_wheel, -PI, PI))
		last_crank = b.crank
		last_wheel = b.wheel_angle
		if ridden < 20.0:
			ridden = Vector2(b.global_position.x - p0.x, b.global_position.z - p0.z).length()
		if b.modifier != null and Engine.get_process_frames() - int(b.modifier.posed_frame) <= 2 and samples < 60:
			samples += 1
			worst_foot = maxf(worst_foot, maxf(float(b.modifier.foot_error[0]), float(b.modifier.foot_error[1])))
			worst_hand = maxf(worst_hand, maxf(float(b.modifier.hand_error[0]), float(b.modifier.hand_error[1])))
	v._check(ridden >= 20.0 and b.fall_count == 0, "Scripted pedalling rides the bike 20 m up the village road (%.1f m, %.1f m/s, %d falls)" % [ridden, b.speed, b.fall_count])
	v._check(scene.player.global_position.distance_to(b.global_position) < 0.3, "The rider's body travels with the bike")
	v._check(wheel_turned > 20.0 / 0.28 * 0.8 and crank_turned > 5.0, "The wheels and the crank turn (wheel %.0f rad, crank %.0f rad)" % [wheel_turned, crank_turned])
	v._check(samples >= 60 and worst_foot < 0.05, "Both feet stay on their pedals: worst %.3f m over %d posed frames" % [worst_foot, samples])
	v._check(worst_hand < 0.05, "Both fists stay on the grips: worst %.3f m" % worst_hand)
	# a turn leans into it, coasting stops the crank with the feet level
	# physics ticks, not drawn frames: the same turn at any frame rate
	var falls0: int = b.fall_count
	b.speed = 5.0 # the turn starts rolling; a short one, clear of the road's traffic
	b.input_override = {"throttle": 1.0, "steer": -1.0}
	for i in 40:
		await v.physics_frame
	await v.process_frame
	v._check(b.fall_count == falls0, "No fall during the turn (last_fall=%s)" % b.last_fall)
	v._check(b.lean < -0.2, "Steering right leans the bike right (%.1f deg)" % rad_to_deg(b.lean))
	b.input_override = {"throttle": 0.0, "steer": 0.0}
	for i in 80:
		await v.physics_frame
	await v.process_frame
	var level := absf(sin(b.crank)) > 0.98
	v._check(not b.pedalling and level, "Coasting stops the crank with the pedals level (crank %.0f deg, speed %.2f m/s, foot_down %.2f, walk %.2f, at %s)" % [rad_to_deg(b.crank), b.speed, b.foot_down, b.walk, b.global_position])
	await _check_bike_foot_down(v, scene, b)
	# E: brake to a stop and step off
	scene._interact()
	for i in 200:
		await v.physics_frame
		if b.state == 0:
			break
	await v._frames(5)
	v._check(b.state == 0 and not b.riding_or_mounting() and b.speed == 0.0, "E stops the bike and gets off")
	v._check(hand != null and hand.visible, "Getting off shows the held tool again")
	v._check(scene.player.global_position.distance_to(b.global_position) > 0.3 and scene.player.global_position.distance_to(b.global_position) < 1.0, "The rider stands beside the parked bike")
	# save: where the bike was left
	var saved: Dictionary = preload("res://game/SaveGame.gd").collect(scene)
	var bp: Array = saved.get("bike", {}).get("pos", [])
	v._check(bp.size() == 3 and Vector3(bp[0], bp[1], bp[2]).distance_to(b.global_position) < 0.01, "The save keeps where the bike was left")
	# into the fence at 8 m/s: the bike stops against it, the rider stays on (no falls)
	var hp0: float = scene.stats.hp
	var fence_x: float = HB.LOT_CENTRE.x - float(HB.FENCE_ZF)
	var crash_at := Vector3(fence_x - 2.2, 0.0, 10.5)
	crash_at.y = scene._ground_height(crash_at.x, crash_at.z)
	b.place(crash_at, PI * 0.5)
	scene.player.global_position = crash_at + Vector3(0.0, 0.3, 0.6)
	scene.notify_teleport()
	await v._frames(5)
	v._check(b.mount(), "Mount again for the fence check")
	await v._frames(35)
	var falls_f: int = b.fall_count
	b.speed = 8.0
	b.input_override = {"throttle": 1.0, "steer": 0.0}
	for i in 90:
		await v.physics_frame
	b.input_override = {}
	v._check(not b.is_fallen() and b.fall_count == falls_f and scene.stats.hp >= hp0 and b.speed < 2.0, "Riding into the fence at 8 m/s stops the bike without a fall (speed %.1f, hp %.0f -> %.0f)" % [b.speed, hp0, scene.stats.hp])
	# back home, parked, and back to full health for the checks after this
	var home_p: Vector3 = scene.home.bike_point()
	b.place(home_p, scene.home.bike_yaw())
	scene.stats.hp = scene.stats.max_hp()
	scene.player.global_position = scene.respawn_point()
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(5)


# Stopped on the bike (feedback 2026-09-27): a foot goes down on the road and
# the bike tilts onto it (a bike never balances at rest on its own), the
# other foot stays on its pedal; S held at a stop (the real key) walks the
# bike back slowly, letting go stops it. Leaves the rider stopped, on the bike.
static func _check_bike_foot_down(v, scene, b) -> void:
	b.input_override = {"throttle": 0.0, "steer": 0.0, "hard": true}
	for i in 90:
		await v.physics_frame
	b.input_override = {}
	for i in 60:
		await v.physics_frame
	await v.process_frame
	await v.process_frame
	var fresh: bool = b.modifier != null and Engine.get_process_frames() - int(b.modifier.posed_frame) <= 2
	v._check(b.riding() and b.speed == 0.0 and b.foot_down > 0.95 and absf(absf(b.lean) - deg_to_rad(8.0)) < deg_to_rad(1.0) and signf(b.lean) == b.foot_side, "Stopped, a foot goes down and the bike tilts onto it, not balancing on its own (foot_down %.2f, roll %.1f deg, side %.0f)" % [b.foot_down, rad_to_deg(b.lean), b.foot_side])
	var planted := 0 if b.foot_side > 0.0 else 1
	var sole_gap := 1.0
	if fresh:
		var ball: Vector3 = b.modifier.ball_world[planted] # where the posed ball joint ended up
		var q := PhysicsRayQueryParameters3D.create(ball + Vector3(0.0, 0.5, 0.0), ball - Vector3(0.0, 1.0, 0.0))
		q.exclude = [scene.player.get_rid()]
		var hit: Dictionary = scene.player.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			sole_gap = ball.y - b.SOLE_GROUND - float(hit.position.y)
	v._check(fresh and absf(sole_gap) < 0.03 and float(b.modifier.foot_error[planted]) < 0.05, "...the planted sole stands on the drawn ground (%.3f m off it, foot error %.3f m)" % [sole_gap, float(b.modifier.foot_error[planted]) if fresh else -1.0])
	v._check(fresh and float(b.modifier.foot_error[1 - planted]) < 0.05 and not b.pedalling, "...and the other foot stays on its pedal (%.3f m)" % (float(b.modifier.foot_error[1 - planted]) if fresh else -1.0))
	v._check("lùi" in scene._prompt(), "The riding prompt says S walks the bike back (%s)" % scene._prompt())
	# S held at a stop: walks back
	var fwd := Vector3(sin(b.heading), 0.0, cos(b.heading))
	var p0: Vector3 = b.global_position
	var slowest := 0.0
	Input.action_press("move_back")
	for i in 90:
		await v.physics_frame
		slowest = minf(slowest, b.speed)
	var back_by := -Vector2(b.global_position.x - p0.x, b.global_position.z - p0.z).dot(Vector2(fwd.x, fwd.z))
	var walking: bool = b.walk > 0.9 and not b.pedalling
	v._check(b.speed < 0.0 and slowest > -1.05 and back_by >= 0.5 and walking and b.fall_count == 0, "Holding S at a stop walks the bike back slowly, both feet on the road (speed %.2f m/s, slowest %.2f, %.2f m back, walk %.2f)" % [b.speed, slowest, back_by, b.walk])
	Input.action_release("move_back")
	for i in 40:
		await v.physics_frame
	v._check(b.speed == 0.0 and b.riding(), "Letting go of S stops it (%.2f m/s)" % b.speed)


static func run_races(v, scene) -> void:
	var r = scene.races
	v._check(r != null and r.courses.size() == 3, "The three race courses exist (%s)" % [r.courses.keys() if r != null else []])
	if r == null or r.courses.size() < 3:
		return
	var RR = RaceRules
	var b = scene.bike
	scene.combat.invulnerable_until = 1e9
	for act in ["move_forward", "move_back", "move_left", "move_right", "move_run", "move_jump", "act_interact"]:
		Input.action_release(act)
	if b.riding_or_mounting():
		b.dismount(true)
	var dh: Dictionary = r.courses["do_deo"]
	var loop: Dictionary = r.courses["vong_lang"]
	var climb: Dictionary = r.courses["leo_dinh"]
	v._check(dh.gates.size() >= 10 and dh.gates.size() <= 14, "Đổ đèo has %d gate arches (10-14)" % dh.gates.size())
	var top_d: float = Vector2(climb.gates[climb.gates.size() - 1].pos.x - 57.0, climb.gates[climb.gates.size() - 1].pos.z + 331.0).length()
	v._check(top_d < 3.0, "Leo đỉnh finishes at the main summit flag (%.1f m from (57, -331))" % top_d)
	var coins0: int = scene.inventory.coins
	var xp0: int = v._total_xp(scene.stats)
	var falls0: int = b.fall_count # the bike checks before this one crash on purpose

	# --- Đổ đèo: from the ridge below the summit down to the village edge ---
	var prompt: String = await v._race_board(scene, r, "do_deo")
	v._check(prompt == "E · Đua: Đổ đèo (chưa có kỷ lục)", "At the Đổ đèo board the prompt offers the race (%s)" % prompt)
	scene._interact()
	v._check(r.racing() and r.run.state == "countdown" and b.riding_or_mounting(), "E at the board starts the countdown on the bike, at the start line")
	r.autopilot = true
	# The bike's speed on every physics tick of the countdown (it runs on physics
	# time). Sampling once after 40 drawn frames read the bike after "Xuất phát!"
	# whenever the frames were slow (40 frames at 3+ ticks each outlast the 3 s),
	# when the autopilot was already pedalling.
	var held := 0.0
	var held_ticks := 0
	var t_count0 := Engine.get_physics_frames()
	while r.racing() and r.run.state == "countdown" and Engine.get_physics_frames() - t_count0 < int((RaceRules.COUNTDOWN + 1.0) * Engine.physics_ticks_per_second):
		held = maxf(held, absf(b.speed))
		held_ticks += 1
		await v.physics_frame
	await v._race_until(scene, func(): return r.run.state == "running", 400)
	if held >= 0.2:
		print("DIAG bike countdown: %d ticks sampled, fastest %.2f m/s, state %s" % [held_ticks, held, r.run.get("state", "")])
	v._check(held < 0.2 and held_ticks >= Engine.physics_ticks_per_second and r.run.state == "running", "The bike is held through 3-2-1, then Xuất phát! starts the timer (%.2f m/s at most over %d ticks of it)" % [held, held_ticks])
	var from: Vector3 = b.global_position
	await v._race_until(scene, func(): return int(r.run.passed) >= 3 or not r.racing(), 60 * 40)
	var ridden: float = from.distance_to(b.global_position)
	v._check(int(r.run.passed) >= 3 and b.fall_count == falls0, "Real riding down the footpath passes the first 3 arches (%d passed, %.0f m, %.1f s, falls %d)" % [int(r.run.passed), ridden, float(r.run.time), b.fall_count - falls0])
	r.autopilot = true
	var done: bool = await v._race_steps(scene, r, dh)
	var res: Dictionary = r.last_result
	v._check(done and res.get("course", "") == "do_deo" and float(res.get("time", 0.0)) > 5.0, "Đổ đèo finishes through every arch in order (%s)" % res)
	v._check(absf(RR.best(r.records, "do_deo") - float(res.get("time", -1.0))) < 0.001, "The Đổ đèo time is stored as the record (%s)" % RR.fmt(RR.best(r.records, "do_deo")))
	v._check(res.get("first", false) and scene.inventory.coins >= coins0 + 30, "The first finish pays 30 xu (%d -> %d)" % [coins0, scene.inventory.coins])
	v._check(v._total_xp(scene.stats) >= xp0 + 50, "The first finish pays 50 KN (%d -> %d)" % [xp0, v._total_xp(scene.stats)])
	v._check(r.hud.visible and r.hud.result_box.visible, "The RaceHUD shows the result")
	r.autopilot = false
	b.input_override = {}
	b.dismount(true)
	await v._frames(3)
	var t1: String = RR.fmt(float(res.get("time", 0.0)))
	var again: String = await v._race_board(scene, r, "do_deo")
	v._check(again == "E · Đua: Đổ đèo (kỷ lục %s)" % t1, "The board prompt now shows the record (%s)" % again)
	r.autopilot = false
	b.input_override = {}

	# --- Vòng quanh làng: 2 laps against the 2 pupils ---
	prompt = await v._race_board(scene, r, "vong_lang")
	v._check(prompt.begins_with("E · Đua: Vòng quanh làng"), "At the village loop board the prompt offers the race (%s)" % prompt)
	scene._interact()
	r.autopilot = true
	await v._frames(20)
	var pupils_ok: bool = r.riders.size() == 2
	for x in r.riders:
		pupils_ok = pupils_ok and x.body != null and x.bike.riding() and x.bike.modifier != null and x.bike.modifier.active
	v._check(pupils_ok, "2 pupil riders sit on their bicycles on the grid (BikePose on)")
	var pupil_child: bool = true
	for x in r.riders:
		pupil_child = pupil_child and x.has("info") and x.info.get("model") != null
	v._check(pupil_child, "The riders are pupils built by RealismCharacters")
	await v._race_until(scene, func(): return r.run.state == "running", 400)
	var npc0: Array = r.rider_progress()
	var worst := 0.0
	var ok_ticks := 0
	for i in 60 * 14:
		await v.physics_frame
		if int(r.run.passed) >= 2 or not r.racing():
			break
		for x in r.riders:
			var m = x.bike.modifier
			if m != null and Engine.get_process_frames() - int(m.posed_frame) <= 2 and x.speed > 1.0:
				worst = maxf(worst, maxf(float(m.foot_error[0]), float(m.foot_error[1])))
				ok_ticks += 1
	var npc1: Array = r.rider_progress()
	v._check(int(r.run.passed) >= 2 and b.fall_count == falls0, "Real riding round the village loop passes its first 2 gates (%d, %.1f s)" % [int(r.run.passed), float(r.run.time)])
	v._check(float(npc1[0]) - float(npc0[0]) > 20.0 and float(npc1[1]) - float(npc0[1]) > 20.0, "The pupil riders ride the course (%s -> %s)" % [npc0, npc1])
	v._check(ok_ticks > 30 and worst < 0.05, "The pupils' feet stay on their pedals (worst %.3f m over %d samples)" % [worst, ok_ticks])
	v._check(r.race_place() >= 1 and r.race_place() <= 3, "The HUD has a race position (%d/3)" % r.race_place())
	# a missed gate: across its line 5 m beside it, then it still counts next
	r.autopilot = false
	b.input_override = {"throttle": 0.0, "brake": 1.0, "hard": true}
	b.speed = 0.0
	var gk: int = RR.next_gate(r.run)
	var g: Dictionary = loop.gates[gk]
	var gd := Vector3(g.d.x, 0.0, g.d.y)
	var gside := Vector3(-g.d.y, 0.0, g.d.x)
	var n_before: int = int(r.run.passed)
	await v._race_step(scene, r, loop, float(g.s) - 2.0, 0.0)
	scene.player.global_position = g.pos - gd * 1.5 + gside * (float(g.w) + 1.4) + Vector3(0.0, 0.25, 0.0)
	await v.physics_frame
	await v.physics_frame
	scene.player.global_position = g.pos + gd * 1.5 + gside * (float(g.w) + 1.4) + Vector3(0.0, 0.25, 0.0)
	await v.physics_frame
	await v.physics_frame
	var miss_toast: bool = "Bỏ lỡ cổng" in scene.toast_label.text or scene.toast_queue.any(func(m): return "Bỏ lỡ cổng" in m)
	v._check(miss_toast and int(r.run.passed) == n_before and r.racing(), "Passing beside a gate: Bỏ lỡ cổng! and it does not count (%s, %d)" % [scene.toast_label.text, int(r.run.passed)])
	r.autopilot = true
	var lap_seen := false
	var guard := 0
	while r.racing() and guard < 30:
		guard += 1
		var k: int = RR.next_gate(r.run)
		var gg: Dictionary = loop.gates[k]
		var n0: int = int(r.run.passed)
		await v._race_step(scene, r, loop, float(gg.s) - 5.0, 4.5)
		await v._race_until(scene, func(): return int(r.run.passed) > n0 or not r.racing(), 240)
		if int(r.run.passed) == loop.gates.size():
			lap_seen = RR.lap(r.run) == 2
		if int(r.run.passed) == n0 and r.racing():
			print("DIAG race loop: gate %d not passed" % k)
			break
	res = r.last_result
	v._check(lap_seen, "One loop through all 6 gates counts lap 2/2")
	v._check(res.get("course", "") == "vong_lang" and int(res.get("place", 0)) >= 1 and int(res.get("place", 0)) <= 3, "The village loop finishes after 2 laps with a place (%s)" % res)
	v._check(RR.best(r.records, "vong_lang") > 0.0, "The loop time is stored as the record")
	r.autopilot = false
	b.input_override = {}

	# cancels: E at the board, 40 m off course, getting off the bike
	await v._race_board(scene, r, "vong_lang")
	scene._interact()
	await v._race_until(scene, func(): return r.run.state == "running", 400)
	await v._race_board(scene, r, "vong_lang") # ride over to the board (riding)
	var cancel_prompt: String = scene._prompt()
	scene._interact()
	v._check(cancel_prompt.begins_with("E · Hủy cuộc đua") and not r.racing(), "E at the start board cancels the race (%s)" % cancel_prompt)
	await v._frames(5)
	await v._race_board(scene, r, "vong_lang")
	scene._interact()
	await v._race_until(scene, func(): return r.run.state == "running", 400)
	var far: Vector3 = loop.start + Vector3(0.0, 0.0, 60.0)
	scene.player.global_position = Vector3(far.x, scene._ground_height(far.x, far.z) + 0.3, far.z)
	scene.notify_teleport()
	await v._frames(4)
	v._check(not r.racing() and "quá xa" in r.last_cancel, "Moving 40 m off the course cancels (%s)" % r.last_cancel)
	await v._race_board(scene, r, "vong_lang")
	scene._interact()
	await v._race_until(scene, func(): return r.run.state == "running", 400)
	b.dismount(true)
	await v._frames(3)
	v._check(not r.racing() and "Xuống xe" in r.last_cancel, "Getting off the bike cancels (%s)" % r.last_cancel)

	# --- Leo đỉnh: on foot from the trail start to the summit flag ---
	if b.riding_or_mounting():
		b.dismount(true)
	await v._frames(3)
	prompt = await v._race_board(scene, r, "leo_dinh")
	v._check(prompt.begins_with("E · Đua: Leo đỉnh"), "At the trail start the prompt offers Leo đỉnh (%s)" % prompt)
	scene._interact()
	v._check(r.racing() and scene.movement_locked, "The climb's countdown holds the player still")
	await v._race_until(scene, func(): return r.run.state == "running", 400)
	v._check(not scene.movement_locked, "Xuất phát! lets the player go")
	var gate1: Dictionary = climb.gates[1]
	var walk_pts: Array = []
	var s := 4.0
	while s < float(gate1.s) + 7.0:
		walk_pts.append(r._pos_at(climb, s))
		s += 4.0
	var walked: bool = await v._walk(scene, walk_pts, 400)
	v._check(walked and int(r.run.passed) >= 2, "Walking up the footpath passes the first 2 markers (%d, %.1f s)" % [int(r.run.passed), float(r.run.time)])
	var climbed: bool = await v._race_steps(scene, r, climb)
	res = r.last_result
	v._check(climbed and res.get("course", "") == "leo_dinh", "Leo đỉnh finishes at the summit flag (%s)" % res)
	v._check(RR.best(r.records, "leo_dinh") > 0.0, "The climb time is stored as the record")
	# flying cancels the climb
	await v._race_board(scene, r, "leo_dinh")
	scene._interact()
	await v._race_until(scene, func(): return r.run.state == "running", 400)
	scene._toggle_fly()
	await v._frames(3)
	v._check(not r.racing() and r.last_cancel == "Không được bay khi thi leo núi!", "Flying on the climb cancels it: %s" % r.last_cancel)
	if scene.flying:
		scene._toggle_fly()
	await v._frames(20)
	# the save keeps the records
	var saved: Dictionary = preload("res://game/SaveGame.gd").collect(scene)
	var rr: Dictionary = saved.get("race_records", {})
	v._check(rr.size() == 3 and float(rr.get("do_deo", {}).get("best", -1.0)) > 0.0, "The save keeps race_records for all 3 courses (%s)" % [rr.keys()])
	# back home, parked
	scene.flying = false
	b.input_override = {}
	b.place(scene.home.bike_point(), scene.home.bike_yaw())
	scene.movement_locked = false
	scene.player.global_position = scene.respawn_point()
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	scene.combat.invulnerable_until = 0.0
	await v._frames(5)

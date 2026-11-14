extends RefCounted

# Wolf pack / alpha / wave-4 faint & save / ghost-fight checks (split out
# of VerifyGame.gd). `v` = the verifier tree; _w4_reset and the _race_*
# helpers stay there (CheckRats / CheckBike share them).


# Wave 4 Task 5: the mountain wolf pack at night and Sói đầu đàn in Hang Dơi.
# A pack spawns at night on a den up the slope (never near the village),
# stands on the heightfield, howls, circles the player 6-8 m out, lunges
# from the flank one at a time, bites, dies to Kame and flees at half
# strength. The alpha is in the big chamber on the cave floor with the boss
# bar, attacks, keeps its summons at 2, pays nanh + da sói and 150 KN, and
# stays dead for 3 real days.
const WolfRulesRef = preload("res://game/life/WolfRules.gd")


static func _wolf_wait(v, seconds: float, cond := Callable()) -> bool:
	var t0 := Engine.get_physics_frames()
	while Engine.get_physics_frames() - t0 < int(seconds * Engine.physics_ticks_per_second):
		await v.physics_frame
		if cond.is_valid() and cond.call():
			return true
	return false


# The model pivot (the paws) against the ground under the wolf.
static func _wolf_grounded(scene, w) -> float:
	var b: Node3D = w.body
	var p: Vector3 = b.global_position
	return absf(p.y - scene._ground_height(p.x, p.z, w.global_position.y + 0.6))


static func run_wolves(v, scene) -> void:
	var wp = scene.wolf_pack
	var st = scene.stats
	v._check(wp != null and wp.dens.size() == 2, "Two wolf dens on the mountain slopes (%d)" % (wp.dens.size() if wp != null else 0))
	if wp == null or wp.dens.size() < 2:
		return
	for act in ["move_forward", "move_back", "move_left", "move_right", "move_run", "move_jump"]:
		Input.action_release(act)
	if scene.cave != null:
		scene.cave.flashlight_on = false
	var m = scene.mountains
	var village_ok := true
	for den in wp.dens:
		village_ok = village_ok and m.in_zone(den.x, den.z) and Vector2(den.x + 8.0, den.z + 25.0).length() >= 150.0
	v._check(village_ok, "Every den is in the mountain zone, 150 m or more from the village (%s)" % str(wp.dens))
	# by day nothing spawns at a den
	scene._set_time(false)
	var p: Dictionary = wp.packs[0]
	var den: Vector3 = p.den
	var away := Vector3(den.x - wp.dens[1].x, 0.0, den.z - wp.dens[1].z).normalized()
	await v._place(scene, den + away * 32.0)
	await _wolf_wait(v, 2.5)
	v._check(p.state == "none", "By day no wolf pack spawns (%s)" % p.state)
	# night: the pack appears
	scene._set_time(true)
	await v._frames(2)
	var spawned: bool = await _wolf_wait(v, 4.0, func(): return p.state != "none")
	v._check(spawned and p.wolves.size() >= 3 and p.wolves.size() <= 4, "At night a pack of 3-4 wolves spawns at the den (%d)" % p.wolves.size())
	if not spawned:
		scene._set_time(false)
		return
	await _wolf_wait(v, 1.0)
	var worst := 0.0
	var worst_body := 0.0
	var wolves_ok := true
	for w in p.wolves:
		var g: float = m.height(w.global_position.x, w.global_position.z)
		worst = maxf(worst, absf(w.global_position.y - g))
		worst_body = maxf(worst_body, _wolf_grounded(scene, w))
		wolves_ok = wolves_ok and m.in_zone(w.global_position.x, w.global_position.z)
	v._check(wolves_ok and worst < 0.2, "The wolves stand on the mountain heightfield (worst %.2f m)" % worst)
	v._check(worst_body < 0.08, "...their paws (model pivot) sit on the ground (worst %.3f m)" % worst_body)
	var clip_ok := true
	var clips: Array = []
	for w in p.wolves:
		var ap: AnimationPlayer = null
		for a in scene.realism.fauna.animals:
			if a.node == w.body:
				ap = a.player
		clip_ok = clip_ok and ap != null and ap.is_playing()
		clips.append(ap.current_animation if ap != null else "none")
	v._check(clip_ok, "Each wolf plays a Wolf.glb clip (%s)" % str(clips))
	var in_village := 0
	for e in scene.enemies.enemies:
		if is_instance_valid(e) and str(e.kind).begins_with("wolf") and Vector2(e.global_position.x + 8.0, e.global_position.z + 25.0).length() < 150.0:
			in_village += 1
	v._check(in_village == 0, "No wolf anywhere near the village (%d)" % in_village)
	# walk up: the pack howls, then circles
	var howls0: int = wp.howls
	scene.combat.invulnerable_until = 0.0
	await v._place(scene, den + away * 12.0)
	var howled: bool = await _wolf_wait(v, 4.0, func(): return wp.howls > howls0)
	v._check(howled and scene.toast_label.text.find("sói tru") != -1, "The pack howls when it spots the player (%s)" % scene.toast_label.text)
	var hunting: bool = await _wolf_wait(v, 4.0, func(): return p.state == "hunt")
	v._check(hunting, "...then goes on the hunt (%s)" % p.state)
	# stand still and watch: ring distances, one lunger at a time, bites
	var hp_start: float = st.hp
	var max_lungers := 0
	var ring_samples := 0
	var ring_ok := 0
	var lunges0 := 0
	for w in p.wolves:
		lunges0 += int(w.lunges)
	var flank_ok := true
	var t0 := Engine.get_physics_frames()
	var pl: Vector3 = scene.player.global_position
	# 14 s, not 8: confirmed timing-flaky by probe (identical code and
	# terrain, run fresh back-to-back, gave 89/89 and 107/107 samples in two
	# runs here, against 140/166, 8/8 and 79/97 logged across the 4 GPU runs
	# in task-7-report.md) — the wolves chase a continuously-orbiting
	# slot_target (WolfPack._ring's p.orbit) at a capped run speed, so how
	# many of them settle within 1.5 m of it (the sample gate) during any
	# fixed window is itself timing-sensitive, before the actual 6-8 m ring
	# distance is even measured. A longer window feeds the same 90%/5-9m
	# assertion (unchanged) more samples to average over instead of relying
	# on whichever few seconds a short window happens to catch.
	while Engine.get_physics_frames() - t0 < 14 * Engine.physics_ticks_per_second:
		await v.physics_frame
		st.hp = maxf(st.hp, st.max_hp() * 0.6) # keep the player up for the whole watch
		scene.player.velocity = Vector3.ZERO
		pl = scene.player.global_position
		var f := Vector3(sin(scene.heading_angle), 0.0, cos(scene.heading_angle))
		var n_lunge := 0
		for w in wp.alive(p):
			if w.role == "lunge":
				n_lunge += 1
				if w.lunge_phase == 0 and w.role_time < 0.03:
					flank_ok = flank_ok and WolfRulesRef.flank_angle(pl, f, w.global_position) >= WolfRulesRef.FRONT_HALF_DEG - 1.0
			elif w.role == "circle" and w.global_position.distance_to(w.slot_target) < 1.5:
				ring_samples += 1
				var d := Vector2(w.global_position.x - pl.x, w.global_position.z - pl.z).length()
				if d >= 5.0 and d <= 9.0:
					ring_ok += 1
		max_lungers = maxi(max_lungers, n_lunge)
	var lunges := -lunges0
	var bites := 0
	for w in p.wolves:
		if is_instance_valid(w):
			lunges += int(w.lunges)
			bites += int(w.bites_landed)
	v._check(ring_samples > 30 and float(ring_ok) / float(maxi(ring_samples, 1)) > 0.9, "Holding wolves circle the player 6-8 m out (%d of %d samples)" % [ring_ok, ring_samples])
	v._check(lunges >= 1 and max_lungers == 1, "One wolf at a time lunges while the others hold (%d lunges, at most %d at once)" % [lunges, max_lungers])
	v._check(flank_ok, "Lunges start from the flank, not from in front of the player")
	v._check(bites >= 1, "The wolves attack: bites land on the player (%d, hp %.0f -> %.0f)" % [bites, hp_start, st.hp])
	await v._capture("godot-wolves-night.png")
	# Kame kills them; at half the pack down the rest flee
	scene.combat.invulnerable_until = 1e12
	var killed := 0
	for round_i in 2:
		var target = null
		for w in wp.alive(p):
			if target == null or w.global_position.distance_to(pl) < target.global_position.distance_to(pl):
				target = w
		if target == null:
			break
		var shots := 0
		while target.is_alive() and shots < 6:
			var tp: Vector3 = target.global_position
			var dir := Vector3(tp.x - pl.x, 0.0, tp.z - pl.z).normalized()
			await v._place(scene, tp - dir * 2.4)
			tp = target.global_position
			var aim := Vector3(tp.x - scene.player.position.x, 0.0, tp.z - scene.player.position.z)
			scene.heading_angle = atan2(aim.x, aim.z)
			scene.skills.cooldowns["kame"] = 0.0
			st.chi = st.max_chi()
			scene.player_skills.release_kame(1.2)
			shots += 1
			await v._frames(2)
		if not target.is_alive():
			killed += 1
		else:
			print("DIAG wolves: round %d, %d shots, target hp %.1f state %d role %s at %.1f m, player %s, pack %s" % [round_i, shots, float(target.hp), int(target.state), str(target.get("role")), target.global_position.distance_to(scene.player.global_position), scene.player.global_position, p.state])
		await v._frames(2)
	v._check(killed == 2, "Kame kills wolves (%d killed)" % killed)
	var fled: bool = await _wolf_wait(v, 2.0, func(): return p.state == "flee" or p.state == "none")
	v._check(fled and wp.flees >= 1, "With half the pack down the rest flee (%s)" % p.state)
	var rest: Array = wp.alive(p)
	if not rest.is_empty():
		var d0: float = rest[0].global_position.distance_to(scene.player.global_position)
		await _wolf_wait(v, 1.5)
		var d1: float = rest[0].global_position.distance_to(scene.player.global_position) if is_instance_valid(rest[0]) else 99.0
		v._check(d1 > d0 + 2.0, "...running away from the player (%.1f -> %.1f m)" % [d0, d1])
	scene._set_time(false)
	await v._frames(2)
	for q in wp.packs:
		if not q.cave:
			wp._despawn_pack(q)
			q.cleared_unix = -1.0
	await _check_wolf_alpha(v, scene, wp)


static func _check_wolf_alpha(v, scene, wp) -> void:
	var c = scene.cave
	var st = scene.stats
	if c == null:
		v._check(false, "Hang Dơi exists for Sói đầu đàn")
		return
	scene.combat.invulnerable_until = 1e12
	var entry: Vector3 = c.point_at(c.BIG_CHAMBER.x - 1.0, 0.0)
	scene.player.position = entry + Vector3(0.0, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	var t: Vector3 = c.tangent_at(c.BIG_CHAMBER.x)
	scene.heading_angle = atan2(t.x, t.z)
	scene.cam_yaw = scene.heading_angle
	scene.notify_teleport()
	var came: bool = await _wolf_wait(v, 3.0, func(): return wp.alpha != null and is_instance_valid(wp.alpha))
	var a = wp.alpha
	v._check(came, "Sói đầu đàn is in Hang Dơi's big chamber by day")
	if not came:
		return
	await _wolf_wait(v, 1.0)
	await _wolf_wait(v, 4.0, func(): return a.role != "leap" and a.is_on_floor()) # not mid-leap
	var mid: Vector3 = c.big_chamber_center()
	var fy: float = c.ground_at(a.global_position.x, a.global_position.z, a.global_position.y + 0.6)
	v._check(Vector2(a.global_position.x - mid.x, a.global_position.z - mid.z).length() < 9.5 and c.inside(a.global_position + Vector3(0, 0.5, 0)), "It guards the middle of the chamber (%s)" % a.global_position)
	v._check(absf(a.global_position.y - fy) < 0.2 and _wolf_grounded(scene, a) < 0.08, "It stands on the cave floor, not the mountain above (y %.2f, floor %.2f)" % [a.global_position.y, fy])
	v._check(is_equal_approx(a.max_hp, st.enemy_hp(400.0)), "Sói đầu đàn has 400 HP before difficulty (%.0f)" % a.max_hp)
	var ch = scene.get_node("HUD").combat_hud
	await v._frames(3)
	v._check(scene.enemies.active_boss() == a and ch.boss_box.visible and ch.boss_name.text.find("Sói đầu đàn") != -1, "The boss bar shows Sói đầu đàn (%s)" % ch.boss_name.text)
	# with the lamp on, let it attack
	if scene.inventory.has("den_pin"):
		scene.equip("den_pin", false)
		c.flashlight_on = true
	scene.combat.invulnerable_until = 0.0
	var attacked: bool = await _wolf_wait(v, 12.0, func():
		st.hp = maxf(st.hp, st.max_hp() * 0.6)
		return a.moves.size() >= 2 and a.bites_landed >= 1)
	v._check(attacked, "Sói đầu đàn attacks (moves %s, hits %d)" % [str(a.moves), a.bites_landed])
	scene.combat.invulnerable_until = 1e12
	await v._capture("godot-wolf-alpha.png")
	# the summon howl stays capped at 2 alive
	a.hp = a.max_hp * 0.6
	var max_alive := 0
	for i in 4:
		a.cooldowns["howl"] = 0.0
		a.cooldowns["leap"] = 5.0
		a.cooldowns["combo"] = 5.0
		await _wolf_wait(v, 3.0)
		max_alive = maxi(max_alive, a.alive_summons())
	v._check(a.moves.has("howl") and max_alive > 0 and max_alive <= 2, "Its howl calls wolves, never more than 2 alive (max %d)" % max_alive)
	var summon_floor := true
	for s in a.summons:
		if is_instance_valid(s):
			summon_floor = summon_floor and c.inside(s.global_position + Vector3(0, 0.4, 0))
	v._check(summon_floor, "The called wolves are inside the cave, on its floor")
	# too close for its long body: it gives ground still facing the player,
	# and its paws step backwards (Walk played in reverse), not forwards
	for k in ["leap", "combo", "howl"]:
		a.cooldowns[k] = 9.0
	await _wolf_wait(v, 3.0, func(): return a.role == "stalk" and a.is_on_floor())
	var af := Vector3(sin(a.rotation.y), 0.0, cos(a.rotation.y))
	var close_at: Vector3 = a.global_position + af * 1.45
	close_at.y = c.ground_at(close_at.x, close_at.z, a.global_position.y + 0.6) + 0.1
	scene.player.global_position = close_at
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	var d_close: float = Vector2(a.global_position.x - close_at.x, a.global_position.z - close_at.z).length()
	var ticks := {"back": 0, "fwd": 0} # a lambda captures locals by value: count in a dictionary
	await _wolf_wait(v, 1.2, func():
		for an in scene.realism.fauna.animals:
			if an.node == a.body and an.player != null and an.player.is_playing() and str(an.player.current_animation).ends_with("Walk"):
				if an.player.speed_scale < 0.0:
					ticks.back += 1
				else:
					ticks.fwd += 1
		for k in ["leap", "combo", "howl"]:
			a.cooldowns[k] = 9.0
		return false)
	var d_after: float = Vector2(a.global_position.x - scene.player.global_position.x, a.global_position.z - scene.player.global_position.z).length()
	v._check(d_after > d_close + 0.2 and int(ticks.back) > 0 and int(ticks.back) >= int(ticks.fwd), "Too close, Sói đầu đàn backs off with its walk played backwards (%.2f -> %.2f m, %d back / %d forward ticks)" % [d_close, d_after, ticks.back, ticks.fwd])
	# defeat: drops, KN, the 3-day wait
	var xp0: int = st.xp
	var lv0: int = st.level
	var nanh0: int = scene.inventory.count("nanh_soi")
	var da0: int = scene.inventory.count("da_soi")
	scene.combat.hit_sphere(a.global_position, 2.0, 99999.0, 0.0, {})
	await v._frames(3)
	v._check(not a.is_alive() and wp.alpha_defeated_unix > 0.0, "Sói đầu đàn can be beaten")
	v._check(scene.inventory.count("nanh_soi") == nanh0 + 1 and scene.inventory.count("da_soi") == da0, "It leaves one broken nanh sói and no da sói (%d, %d)" % [scene.inventory.count("nanh_soi"), scene.inventory.count("da_soi")])
	v._check(st.xp >= xp0 + 150 or st.level > lv0, "It gives 150 KN (%d -> %d)" % [xp0, st.xp])
	v._check(scene.toast_label.text.find("Sói đầu đàn") != -1, "A toast tells of the win (%s)" % scene.toast_label.text)
	var saved: Dictionary = load("res://game/SaveGame.gd").collect(scene)
	v._check(saved.has("wolves") and float(saved.wolves.get("alpha_defeated_unix", -1.0)) > 0.0, "The save records when it was beaten")
	var back_days: float = wp.alpha_back_in() / 86400.0
	v._check(back_days > 2.99 and back_days <= 3.0, "It comes back in 3 real days (%.2f)" % back_days)
	await _wolf_wait(v, 6.0)
	v._check(wp.alpha == null or not is_instance_valid(wp.alpha), "Beaten, it does not come back while the player waits")
	wp.alpha_defeated_unix = scene.clock.unix() - 3.0 * 86400.0 - 1.0
	var back: bool = await _wolf_wait(v, 3.0, func(): return wp.alpha != null and is_instance_valid(wp.alpha) and wp.alpha.is_alive())
	v._check(back, "3 real days later it guards the chamber again")
	if back:
		wp.alpha.despawn()
		wp.alpha = null
	wp.alpha_defeated_unix = scene.clock.unix() # keep it away for the rest of this run
	for q in wp.packs.duplicate():
		if q.cave:
			wp._despawn_pack(q)
			wp.packs.erase(q)
	c.flashlight_on = false
	st.hp = st.max_hp()


static func _w4_stand(v, scene, at: Vector3, face: Vector3) -> void:
	scene.player.global_position = at + Vector3(0.0, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.heading_angle = atan2(face.x, face.z)
	scene.notify_teleport()
	await v._frames(8)


# Wave 4 integration (Task 7). The E chain where the new things meet: what
# the prompt says is what the key does, with the parked bike beside a race
# board, a treasure chest and a herb, and a herb beside the lit torch.
static func run_e_chain_w4(v, scene) -> void:
	var b = scene.bike
	var r = scene.races
	var t = scene.treasure
	var h = scene.herbs
	if b == null or r == null or t == null or h == null:
		v._check(false, "Bike, races, treasure and herbs exist for the E-chain checks")
		return
	scene._set_time(false)
	scene.combat.invulnerable_until = 1e12
	v._w4_reset(scene)
	await v._frames(3)
	# 1. the village loop's start board with the bike parked right beside it
	var loop: Dictionary = r.courses["vong_lang"]
	var tb: Vector3 = r._dir_at(loop, float(r.project(loop, loop.board)[0]))
	var stand: Vector3 = loop.board + tb * 1.2
	var side: Vector3 = tb.cross(Vector3.UP).normalized()
	var bp: Vector3 = stand + side * 1.1
	bp.y = scene._ground_height(bp.x, bp.z)
	b.place(bp, atan2(tb.x, tb.z))
	var p1: String = await v._race_board(scene, r, "vong_lang")
	v._check(p1.begins_with("E · Đua: Vòng quanh làng") and b.can_mount(), "By the race board with the bike parked beside it, the prompt is the race's (%s, bike in reach %s)" % [p1, b.can_mount()])
	await v._tap("act_interact")
	v._check(r.racing() and b.riding_or_mounting(), "...and E starts the race on the bike, as the prompt says (%s)" % r.run.get("state", "none"))
	await v._race_until(scene, func(): return r.run.state == "running", 400)
	await v._race_board(scene, r, "vong_lang")
	var p2: String = scene._prompt()
	await v._tap("act_interact")
	v._check(p2.begins_with("E · Hủy cuộc đua") and not r.racing() and r.last_cancel == "Đã hủy cuộc đua.", "Riding at the board mid-race: the prompt offers to cancel and E cancels (%s / %s)" % [p2, r.last_cancel])
	await v._frames(3)
	# still on the bike by the board: the board's E (race again) or the bike's (get off)
	var p3: String = scene._prompt()
	await v._tap("act_interact")
	var did3 := false
	if p3.begins_with("E · Đua: Vòng quanh làng"):
		did3 = r.racing()
	elif p3.ends_with("E xuống xe"):
		did3 = await v._race_until(scene, func(): return b.state == 0, 300)
	v._check(did3, "Still on the bike by the board, E does what the prompt says (%s)" % p3)
	v._w4_reset(scene)
	await v._frames(20) # the cancelled result fades, the riders leave the grid
	# 2. treasure chest 2 (at the waterfall) with the bike parked beside it
	var c2: Dictionary = t.chests[1]
	var cstand: Vector3 = c2.pos + c2.facing * 1.2
	var cside: Vector3 = (c2.facing as Vector3).cross(Vector3.UP).normalized()
	var cb: Vector3 = cstand + cside * 1.0
	cb.y = scene._ground_height(cb.x, cb.z, cstand.y + 0.5)
	b.place(cb, atan2(c2.facing.x, c2.facing.z))
	await _w4_stand(v, scene, cstand, -c2.facing)
	var was_open: bool = t.opened[1]
	var cp: String = scene._prompt()
	await v._tap("act_interact")
	var agree := false
	if cp == "E · Lên xe đạp":
		agree = b.riding_or_mounting() and t.opened[1] == was_open
	elif cp == "E · Mở rương":
		agree = t.opened[1] and not b.riding_or_mounting()
	v._check(agree, "By chest 2 with the bike parked beside it, E does what the prompt says (%s)" % cp)
	v._w4_reset(scene)
	b.place(scene.home.bike_point(), scene.home.bike_yaw())
	await _w4_stand(v, scene, cstand, -c2.facing)
	var cp2: String = scene._prompt()
	var coins0: int = scene.inventory.coins
	var closed2: bool = not t.opened[1]
	if closed2:
		await v._tap("act_interact")
		await v._frames(5)
	v._check(t.opened[0] and t.opened[1] and (cp2 == "E · Mở rương" or not closed2), "With chest 1 open, E · Mở rương at chest 2 opens it (%s, %d -> %d xu)" % [cp2, coins0, scene.inventory.coins])
	await v._race_until(scene, func(): return scene.player_skills.anim_override() == "", 240)
	# 3. a linh chi on its ledge with the bike parked beside it
	var k := -1
	for i in h.linh_chi.size():
		if not h.linh_chi[i].taken:
			k = i
			break
	if k < 0:
		v._check(false, "An unpicked linh chi for the E-chain check")
		return
	var herb: Dictionary = h.linh_chi[k]
	var hstand: Vector3 = herb.pos + Vector3(0.6, 0.6, 0.0)
	b.place(Vector3(hstand.x - 0.2, scene._ground_height(hstand.x - 0.2, hstand.z + 0.9), hstand.z + 0.9), 0.0)
	scene.player.position = hstand
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(6)
	var hp: String = scene._prompt()
	var n0: int = scene.inventory.count("linh_chi")
	# the nearer of the two wins the prompt (final fix M1)
	var pp: Vector3 = scene.player.position
	var herb_d := Vector2(pp.x - herb.pos.x, pp.z - herb.pos.z).length()
	var bike_d := Vector2(pp.x - b.global_position.x, pp.z - b.global_position.z).length()
	var herb_up: bool = absf(pp.y - herb.pos.y) <= 1.5
	v._check(hp.begins_with("F · Hái Linh chi") if (herb_up and herb_d < bike_d) else hp.begins_with("E · Lên xe đạp"), "By a linh chi with the bike parked beside it the nearer one wins the prompt (herb %.2f m, bike %.2f m: %s)" % [herb_d, bike_d, hp])
	if hp.begins_with("E · Lên xe đạp"):
		await v._tap("act_interact")
		var mounted: bool = b.riding_or_mounting()
		await v._tap("act_pickup") # only E is live on the bike
		v._check(mounted and scene.inventory.count("linh_chi") == n0 and not herb.taken, "By a linh chi with the bike beside it the prompt is E · Lên xe đạp: E mounts, and F on the bike picks nothing")
	else:
		await v._tap("act_pickup")
		v._check(hp.begins_with("F · Hái Linh chi") and scene.inventory.count("linh_chi") == n0 + 1, "By a linh chi with the bike beside it, F does what the prompt says (%s)" % hp)
	v._w4_reset(scene)
	b.place(scene.home.bike_point(), scene.home.bike_yaw())
	await v._frames(3)
	# 4. the same linh chi with the lit torch in hand: F picks the herb, the torch stays lit
	herb.taken = false
	if herb.node != null:
		herb.node.visible = true
	if not scene.inventory.has("den_pin"):
		scene.inventory.add("den_pin", 1)
	scene.equip("den_pin", false)
	scene.cave.flashlight_on = true
	scene.player.position = hstand
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(6)
	var fp: String = scene._prompt()
	var n1: int = scene.inventory.count("linh_chi")
	await v._tap("act_pickup")
	v._check(fp.begins_with("F · Hái Linh chi") and scene.inventory.count("linh_chi") == n1 + 1 and scene.cave.flashlight_lit(), "With the lit torch by a linh chi the prompt is F · Hái and F picks it, the torch stays on (%s)" % fp)
	await v._frames(3)
	var fp2: String = scene._prompt()
	await v._tap("act_pickup")
	v._check((fp2 == "F · Tắt đèn pin" or not fp2.begins_with("F ·")) and not scene.cave.flashlight_lit(), "Picked, F falls back to the torch and switches it off (%s)" % fp2)
	scene.equip("tay_khong", false)
	scene.inventory.remove("linh_chi", scene.inventory.count("linh_chi"))
	await v._race_until(scene, func(): return scene.player_skills.anim_override() == "", 240)


static func _restore_pouch(scene) -> void:
	if not scene.pouch_data().is_empty():
		scene.service.request_now("pouch_pickup")
		scene._pouch_sync()


static func _w4_faint(v, scene) -> bool:
	scene.combat.invulnerable_until = 0.0
	scene.combat.parry_until = 0.0
	scene.combat.hurt_player(99999.0, scene.player.global_position, null, false)
	var fainted: bool = scene.stats.dead
	await v._race_until(scene, func(): return not scene.stats.dead, 8 * Engine.physics_ticks_per_second)
	await v._frames(3)
	_restore_pouch(scene) # the coins spilled by the faint come back so later checks see the same purse
	scene.combat.invulnerable_until = 1e12
	return fainted and not scene.stats.dead


# Fainting in the new places: on the bike, mid-race (on the bike, and in
# the climb's countdown, which holds the player), and deep in Hang Dơi with
# the torch lit. Every owner lets go: no rider left on a bike, no race, no
# movement lock, the torch out, and the daylight back after the respawn.
static func run_faints_w4(v, scene) -> void:
	var b = scene.bike
	var r = scene.races
	var c = scene.cave
	scene._set_time(false)
	v._w4_reset(scene)
	scene.stats.hp = scene.stats.max_hp()
	# 1. on the bike, on the west village road
	var road := Vector3(-46.6, 0.0, -8.0)
	road.y = scene._ground_height(road.x, road.z)
	b.place(road, 0.0)
	await _w4_stand(v, scene, road + Vector3(0.6, 0.0, 0.0), Vector3.FORWARD)
	b.mount()
	await v._race_until(scene, func(): return b.riding(), 240)
	b.input_override = {"throttle": 1.0, "steer": 0.0}
	await v._race_until(scene, func(): return b.speed > 2.0, 240)
	var rode: bool = b.riding()
	var ok1: bool = await _w4_faint(v, scene)
	var hand = scene.player_rig.get("realism", {}).get("hand_r")
	v._check(rode and ok1 and not b.riding_or_mounting() and (b.modifier == null or not b.modifier.active) and not scene.movement_locked, "Fainting while riding: off the bike, BikePose off, nothing locked (state %d)" % b.state)
	v._check(scene.player.global_position.distance_to(scene.respawn_point()) < 1.5 and hand != null and hand.visible, "...the player wakes at the respawn point with the tool in hand again")
	b.input_override = {}
	# 2. mid-race on the bike: the village loop, running
	scene.stats.hp = scene.stats.max_hp()
	b.place(scene.home.bike_point(), scene.home.bike_yaw())
	await v._race_board(scene, r, "vong_lang")
	scene._interact()
	await v._race_until(scene, func(): return r.run.state == "running", 400)
	var running: bool = r.racing() and r.run.state == "running"
	var ok2: bool = await _w4_faint(v, scene)
	v._check(running and ok2 and not r.racing() and "Ngất xỉu" in r.last_cancel and not b.riding_or_mounting() and b.input_override.is_empty(), "Fainting mid-race cancels it and lets go of the bike (%s)" % r.last_cancel)
	await v._frames(20)
	# 3. in the climb's countdown, which holds the player still
	scene.stats.hp = scene.stats.max_hp()
	await v._race_board(scene, r, "leo_dinh")
	scene._interact()
	var held: bool = r.racing() and r.run.state == "countdown" and scene.movement_locked
	var ok3: bool = await _w4_faint(v, scene)
	v._check(held and ok3 and not r.racing() and not scene.movement_locked, "Fainting in the climb's countdown cancels it and frees the player (locked before %s)" % held)
	await v._frames(20)
	# 4. deep in Hang Dơi with the torch lit
	scene.stats.hp = scene.stats.max_hp()
	if not scene.inventory.has("den_pin"):
		scene.inventory.add("den_pin", 1)
	scene.equip("den_pin", false)
	c.flashlight_on = true
	var deep: Vector3 = c.point_at(40.0, 0.0)
	scene.player.global_position = deep + Vector3(0.0, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._race_until(scene, func(): return c.darkness > 0.9, 300)
	var dark_lit: bool = c.darkness > 0.9 and c.flashlight_lit() and c.spot.visible
	var ok4: bool = await _w4_faint(v, scene)
	await v._frames(30)
	var sun: DirectionalLight3D = scene.realism.sun
	v._check(dark_lit and ok4 and not c.flashlight_lit() and not c.spot.visible, "Fainting in the cave with the torch lit puts the torch out (lit before %s)" % dark_lit)
	v._check(not c.inside(scene.player.global_position, 1.0) and c.darkness < 0.01 and scene.environment_settings.ambient_light_energy > 0.5 and sun.directional_shadow_pancake_size < 80.0, "...and wakes outside in the daylight: ambient %.2f, darkness %.2f" % [scene.environment_settings.ambient_light_energy, c.darkness])
	scene.equip("tay_khong", false)
	scene.stats.hp = scene.stats.max_hp()


# Every wave 4 save key round-trips through the file, and a save without
# them (an older v2 save) loads each one's default.
static func run_save_w4(v, scene) -> void:
	var SG = load("res://game/SaveGame.gd")
	var b = scene.bike
	var h = scene.herbs
	var sm = scene.summits
	var t = scene.treasure
	var wp = scene.wolf_pack
	var r = scene.races
	v._w4_reset(scene)
	# a state worth saving: some herbs picked, a summit or two, the alpha beaten, the bike left out
	h.regrow_check()
	h.linh_chi[2].taken = true
	h.lan_rung[1].taken = true
	if not sm.points.is_empty():
		sm.points[0].reached = true
		sm.points[min(2, sm.points.size() - 1)].reached = true
	wp.alpha_defeated_unix = floorf(scene.clock.unix()) - 1234.0
	var bike_at := Vector3(-46.6, 0.0, -2.0)
	bike_at.y = scene._ground_height(bike_at.x, bike_at.z)
	b.place(bike_at, 1.1)
	var want := {"summits": sm.to_dict(), "herbs": h.to_dict(), "treasure": t.to_dict(), "wolves": wp.to_dict(), "race_records": r.to_dict()}
	var data: Dictionary = SG.collect(scene)
	var path := "user://verify_w4_save.json"
	v._check(SG.write(data, path), "The wave 4 save writes")
	var back: Dictionary = SG.read(path)
	for key in ["summits", "herbs", "treasure", "wolves", "race_records", "bike"]:
		v._check(back.has(key), "The save file has the \"%s\" key" % key)
	# scramble everything, then load it back
	h.from_dict({})
	sm.from_dict({})
	t.from_dict({})
	wp.from_dict({})
	r.from_dict({})
	b.place(scene.home.bike_point(), scene.home.bike_yaw())
	SG.apply(scene, back)
	var got := {"summits": sm.to_dict(), "herbs": h.to_dict(), "treasure": t.to_dict(), "wolves": wp.to_dict(), "race_records": r.to_dict()}
	for key in want:
		v._check(JSON.stringify(got[key]) == JSON.stringify(want[key]), "The save round-trips %s (%s)" % [key, JSON.stringify(got[key])])
	v._check(b.global_position.distance_to(bike_at) < 0.05 and absf(wrapf(b.heading - 1.1, -PI, PI)) < 0.01 and b.state == 0, "The save round-trips where the bike was left and its heading (%s, %.2f)" % [b.global_position, b.heading])
	v._check(h.linh_chi[2].taken and h.lan_rung[1].taken and (h.linh_chi[2].node == null or not h.linh_chi[2].node.visible), "...picked herbs stay picked (and hidden) the same day")
	# an older v2 save without any wave 4 key: every one takes its default
	var old: Dictionary = back.duplicate(true)
	for key in ["summits", "herbs", "treasure", "wolves", "race_records", "bike"]:
		old.erase(key)
	# ...nor the service's copy of the opened chests: they moved into core
	# (profile/flags/treasure_opened, TreasureActions) after the wave 4 saves, and
	# Treasure.from_dict takes core's copy over the "treasure" block, so a save with
	# that flag still in "core" is not an older save
	var old_flags = ((old.get("core", {}) as Dictionary).get("profile", {}) as Dictionary).get("flags", {})
	if old_flags is Dictionary:
		(old_flags as Dictionary).erase("treasure_opened")
	SG.apply(scene, old)
	var reached := 0
	for pt in sm.points:
		if pt.reached:
			reached += 1
	var none_taken := true
	for f in h.linh_chi + h.lan_rung:
		none_taken = none_taken and not f.taken
	if not (reached == 0 and none_taken and not t.opened.has(true) and not t.sign_taken and wp.alpha_defeated_unix < 0.0 and r.to_dict().is_empty()):
		print("DIAG older save: summits %d, herbs untouched %s, chests %s, sign %s, alpha %.0f, records %s" % [reached, none_taken, t.opened, t.sign_taken, wp.alpha_defeated_unix, r.to_dict()])
	v._check(reached == 0 and none_taken and not t.opened.has(true) and not t.sign_taken and wp.alpha_defeated_unix < 0.0 and r.to_dict().is_empty(), "An older save without the wave 4 keys loads their defaults (no summit, every herb, chests shut, alpha unbeaten, no records)")
	v._check(b.global_position.distance_to(bike_at) < 0.05, "...and without a \"bike\" key the bike stays where it is")
	# a save taken while riding loads with the bike parked there and the
	# player stepped off beside it, not inside its box collider (final fix)
	b.place(bike_at, 1.1)
	scene.player.global_position = bike_at + Vector3(cos(1.1), 0.0, -sin(1.1)) * 0.6 + Vector3(0.0, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(5)
	b.mount()
	await v._frames(40)
	var rode: bool = b.riding()
	var ride_save: Dictionary = SG.collect(scene)
	SG.apply(scene, ride_save)
	await v._frames(20)
	var off: Vector3 = scene.player.global_position - b.global_position
	var flat := Vector2(off.x, off.z).length()
	v._check(rode and b.state == 0 and not b.riding_or_mounting() and not scene._bike_riding() and flat > 0.45 and flat < 1.5 and absf(off.y) < 0.6, "A save taken riding loads dismounted beside the parked bike (rode %s, state %d, %.2f m off)" % [rode, b.state, flat])
	SG.apply(scene, back) # back to the real state for what follows
	b.place(scene.home.bike_point(), scene.home.bike_yaw())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# Combat feedback fix (2026-09-27): "flying for a moment drains all stamina"
# and "I attack the ghosts but can't kill them". (a) a level-1 flight with
# Shift held lasts >= 20 s and ends in a glide, not a drop; (b) a Ma đêm
# dies to the real Q input at level 1 on the default difficulty within one
# stamina bar; (c) every visible ghost mesh near the manor belongs to a
# hittable enemy; (d) a manor Hồn ma dies, dissolves and drops Tinh hồn.
static func _cf_hold_ticks(v, seconds: float) -> void:
	var t0 := Engine.get_physics_frames()
	while Engine.get_physics_frames() - t0 < int(seconds * Engine.physics_ticks_per_second):
		await v.physics_frame


# One Q swing through Input.action_press -> PlayerSkills.process_input.
# True if the swing fired (combo timer refreshed). Watches `e` for its hit
# flash and HP bar meanwhile.
static func _cf_swing(v, scene, e, seen: Dictionary) -> bool:
	var ps = scene.player_skills
	await v.physics_frame
	var before: float = ps.combo_timer
	Input.action_press("act_attack")
	await v.physics_frame
	await v.physics_frame
	Input.action_release("act_attack")
	var fired := false
	for i in 18:
		await v.physics_frame
		if ps.combo_timer > before + 0.05:
			fired = true
		if is_instance_valid(e) and e.flash_left > 0.0 and e._fx_now.x > 0.5:
			seen["flash"] = true
		if is_instance_valid(e) and e.bar_back.visible:
			seen["bar"] = true
	return fired


# Keeps the player within stick reach of `e` (it drifts and chases) and
# facing it.
static func _cf_face(scene, e, gap: float) -> void:
	var p: Vector3 = scene.player.global_position
	var rel: Vector3 = e.global_position - p
	rel.y = 0.0
	if rel.length() > gap + 0.3 or rel.length() < 0.6:
		var dir := rel.normalized() if rel.length() > 0.05 else Vector3(0.0, 0.0, 1.0)
		var at: Vector3 = e.global_position - dir * gap
		scene.player.global_position = Vector3(at.x, scene._ground_height(at.x, at.z, e.floor_ref) + 0.05, at.z)
		scene.player.velocity = Vector3.ZERO
		rel = e.global_position - scene.player.global_position
	scene.heading_angle = atan2(rel.x, rel.z)


static func run_ghost_fight(v, scene) -> void:
	v._w4_reset(scene)
	for act in ["move_back", "act_attack", "act_fly"]:
		Input.action_release(act)
	var st = scene.stats
	var ps = scene.player_skills
	var saved := [st.level, st.xp, st.points, st.difficulty, scene.enemies.boss_defeated, scene.equipped]
	var fresh_diff: int = load("res://game/PlayerStats.gd").new().difficulty
	v._check(fresh_diff == 1, "New games start on Thường (difficulty %d)" % fresh_diff)
	st.level = 1
	st.difficulty = fresh_diff
	st.hp = st.max_hp()
	st.chi = st.max_chi()
	scene.equip("tay_khong", false)
	scene.enemies.boss_defeated = true # keep the manor boss out of these checks
	await _w4_stand(v, scene, scene.respawn_point() + Vector3(0.0, 0.0, 3.0), Vector3(0.0, 0.0, 1.0))

	# (a) level-1 flight with Shift held the whole time
	scene.skills.cooldowns["flight"] = 0.0
	st.stamina = st.max_stamina()
	st.since_stamina = 99.0
	Input.action_press("move_run")
	await v.physics_frame
	var t0 := Engine.get_physics_frames()
	Input.action_press("act_fly")
	await v.physics_frame
	await v.physics_frame
	Input.action_release("act_fly")
	v._check(scene.flying, "Level 1: V takes off (stamina %.0f)" % st.stamina)
	Input.action_press("move_jump")
	await _cf_hold_ticks(v, 1.5)
	Input.action_release("move_jump")
	var tps := float(Engine.physics_ticks_per_second)
	var max_speed := 0.0
	while scene.flying and not ps.flight_exhausted and Engine.get_physics_frames() - t0 < int(45.0 * tps):
		var fwd := int(float(Engine.get_physics_frames() - t0) / tps) % 2 == 0
		Input.action_press("move_forward" if fwd else "move_back")
		Input.action_release("move_back" if fwd else "move_forward")
		await v.physics_frame
		max_speed = maxf(max_speed, Vector2(scene.player.velocity.x, scene.player.velocity.z).length())
	var airtime := float(Engine.get_physics_frames() - t0) / tps
	var toast: String = scene.toast_label.text
	Input.action_release("move_forward")
	Input.action_release("move_back")
	v._check(airtime >= 20.0 and ps.flight_exhausted, "Level-1 flight with Shift held lasts %.1f s before stamina runs out (>= 20 s)" % airtime)
	v._check(max_speed >= scene.FLY_SPEED - 0.05, "Shift in flight is not slower than plain flight (%.2f vs %.2f m/s)" % [max_speed, scene.FLY_SPEED])
	v._check(toast.find("Mệt quá") != -1, "Out of stamina in the air says so (%s)" % toast)
	var worst := 0.0
	var t1 := Engine.get_physics_frames()
	while scene.flying and Engine.get_physics_frames() - t1 < int(40.0 * tps):
		await v.physics_frame
		worst = minf(worst, scene.player.velocity.y)
	Input.action_release("move_run")
	v._check(not scene.flying and worst > -3.5, "Then it glides down and lands (fastest descent %.1f m/s)" % worst)
	v._check(st.stamina > 0.0, "Stamina already came back on the glide down (%.1f)" % st.stamina)
	await v._frames(10)

	# (b) a Ma đêm killed through the real Q input path
	v._w4_reset(scene)
	await _w4_stand(v, scene, scene.respawn_point() + Vector3(0.0, 0.0, 3.0), Vector3(0.0, 0.0, 1.0))
	st.hp = st.max_hp()
	st.stamina = st.max_stamina()
	st.since_stamina = 99.0
	scene.combat.invulnerable_until = scene.combat.clock + 1e6 # its knock-back would push the player out of reach
	var p: Vector3 = scene.player.global_position
	var ghost = scene.enemies.spawn("ghost", p + Vector3(0.0, 0.0, 1.5))
	await v._frames(3)
	v._check(is_equal_approx(ghost.max_hp, 55.0), "Ma đêm has 55 HP at level 1 on Thường (%.0f)" % ghost.max_hp)
	var cost: float = scene.skills.v("combo", "cost")
	var swings := 0
	var fired := 0
	var seen := {}
	var low: float = st.stamina
	while ghost.is_alive() and swings < 14:
		_cf_face(scene, ghost, 1.3)
		if await _cf_swing(v, scene, ghost, seen):
			fired += 1
		swings += 1
		low = minf(low, st.stamina)
	v._check(not ghost.is_alive() and fired > 0, "Level 1 unmasks a Ma đêm with %d Q presses (%d swings fired)" % [swings, fired])
	var crook = null
	for e in scene.enemies.enemies:
		if is_instance_valid(e) and str(e.kind) == "ghost_crook" and e.global_position.distance_to(ghost.global_position) < 3.0:
			crook = e
	v._check(crook != null and int(crook.state) == 9, "...and a dazed crook stands where the ghost was (%s)" % ("none" if crook == null else "state %d" % int(crook.state)))
	if crook != null:
		crook.despawn()
	v._check(float(fired) * cost <= st.max_stamina() and low >= 0.0 and scene.toast_label.text.find("Hết thể lực") == -1, "...within one stamina bar (%.0f spent, lowest %.0f)" % [float(fired) * cost, low])
	v._check(seen.has("flash") and seen.has("bar"), "The ghost flashes white and shows its HP bar when hit (%s)" % seen)
	await v._frames(20)

	# (c) every ghost mesh near the manor is a hittable enemy
	var manor: Vector3 = scene.enemies.MANOR
	await _w4_stand(v, scene, Vector3(manor.x, 0.0, manor.z + 34.0), Vector3(0.0, 0.0, -1.0))
	await _cf_hold_ticks(v, 2.5) # Enemies ticks once a second
	var wisps: Array = scene.enemies.wisps()
	var meshes := 0
	var loose: Array = []
	for mi in scene.scene_root.find_children("", "MeshInstance3D", true, false):
		if not mi.is_visible_in_tree():
			continue
		var m = mi.material_override
		var shader_path: String = str(m.shader.resource_path) if (m is ShaderMaterial and m.shader != null) else ""
		var ghostly: bool = shader_path.ends_with("realism_ghost.gdshader") or shader_path.ends_with("ghost_wraith_mix.gdshader")
		if not ghostly or Vector2(mi.global_position.x - manor.x, mi.global_position.z - manor.z).length() > 30.0:
			continue
		meshes += 1
		var n: Node = mi
		var ok := false
		while n != null and not ok:
			ok = n in scene.combat.hittables or n.has_meta("non_hostile")
			n = n.get_parent()
		if not ok:
			loose.append(str(mi.get_path()))
	v._check(wisps.size() >= 17 and meshes > 0 and loose.is_empty(), "Every visible ghost near the manor is a hittable enemy (%d wisps, %d ghost meshes, loose %s)" % [wisps.size(), meshes, loose.slice(0, 3)])

	# (d) a manor Hồn ma dies, dissolves, pays XP and drops Tinh hồn
	var w = null
	var spot := Vector3(49.0, 0.0, -89.5)
	for e in wisps:
		if e.floor_ref == 0.0 and (w == null or e.global_position.distance_to(spot) < w.global_position.distance_to(spot)):
			w = e
	v._check(w != null, "A ground-floor Hồn ma exists")
	if w != null:
		v._check(is_equal_approx(w.max_hp, 25.0), "Hồn ma has 25 HP (%.0f)" % w.max_hp)
		var souls0: int = scene.inventory.count("tinh_hon")
		var xp0: int = st.xp
		var lv0: int = st.level
		var presses := 0
		seen = {}
		var kn := false
		while w.is_alive() and presses < 8:
			_cf_face(scene, w, 1.2)
			await _cf_swing(v, scene, w, seen)
			presses += 1
			if not w.is_alive():
				for n in scene.combat.numbers:
					if is_instance_valid(n.node) and str(n.node.text).ends_with("KN"):
						kn = true
		v._check(not w.is_alive() and (st.xp > xp0 or st.level > lv0) and kn, "A Hồn ma dies to %d Q presses and floats +KN (xp %d -> %d)" % [presses, xp0, st.xp])
		v._check(scene.inventory.count("tinh_hon") == souls0 + 1, "It releases one Tinh hồn (%d -> %d)" % [souls0, scene.inventory.count("tinh_hon")])
		var mid := -1.0
		var shader_mid := -1.0
		await _cf_hold_ticks(v, 0.25) # a quarter second into the ~0.8 s dissolve (the swing helper returns a varying few frames after the kill)
		if is_instance_valid(w):
			mid = w.dissolve
			if not w._fx_mats.is_empty() and w._fx_mats[0] is ShaderMaterial:
				shader_mid = float(w._fx_mats[0].get_shader_parameter("dissolve"))
		await _cf_hold_ticks(v, 0.75)
		v._check(mid > 0.1 and mid < 1.0 and shader_mid > 0.1 and (not is_instance_valid(w) or not w.visible), "It dissolves over ~0.8 s (%.2f / shader %.2f some frames after the kill) and is gone after" % [mid, shader_mid])

	scene.combat.invulnerable_until = 0.0
	st.level = saved[0]
	st.xp = saved[1]
	st.points = saved[2]
	st.difficulty = saved[3]
	scene.enemies.boss_defeated = saved[4]
	scene.equip(saved[5], false)
	st.hp = st.max_hp()
	st.stamina = st.max_stamina()
	await _w4_stand(v, scene, scene.respawn_point(), Vector3(0.0, 0.0, 1.0))

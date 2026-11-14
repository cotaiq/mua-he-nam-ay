extends "res://tools/CaptureWorld.gd"
# The 2026-09-28 pass, checked on screen: outer-world enemies (crabs on the
# beach, a paddy snake, city strays), the new weapons in hand, the new FX
# (swing trail, shock ring, dust, splash), sea swimming, the terrain relief,
# talking to a city walker and a xe ôm ride. PNGs to artifacts/world/arsenal_*.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureArsenal.gd -- --fresh
# With `--fan` only the plan 4b M6 shots are taken (Quạt Ba Tiêu in hand and its gust
# lifting two crooks and a stray dog, Định thân pháp tying a crook, the hotbar slot
# cooling down) in the village: arsenal_fan_* and arsenal_dinh_than_*.


func _hour(scene, h: int) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": h, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1


func _player_shot(scene, name: String, back := 3.2, up := 1.4, side := 1.2) -> void:
	var p: Vector3 = scene.player.global_position
	var h: float = scene.heading_angle
	var f := Vector3(sin(h), 0.0, cos(h))
	var r := Vector3(f.z, 0.0, -f.x)
	await _shot(scene, "arsenal_" + name, p + f * back + r * side + Vector3(0.0, up, 0.0), p + Vector3(0.0, 0.9, 0.0))


func _enemy_of(scene, kind: String, near: Vector3, r: float) -> Node3D:
	for e in scene.enemies.enemies:
		if is_instance_valid(e) and e.kind == kind and e.global_position.distance_to(near) < r:
			return e
	return null


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _ahead(scene, forward: float, side: float) -> Vector3:
	var p: Vector3 = scene.player.global_position
	var h: float = scene.heading_angle
	var f := Vector3(sin(h), 0.0, cos(h))
	var r := Vector3(f.z, 0.0, -f.x)
	var q := p + f * forward + r * side
	q.y = scene._ground_height(q.x, q.z)
	return q


# The fan's gust and Định thân pháp, checked on screen (plan 4b M6).
func _fan_shots(scene, layers: Array) -> void:
	var ChestActions = preload("res://game/core/actions/ChestActions.gd")
	await _wait_s(4.0)
	scene.stats.stamina = 100.0
	scene.service.apply(ChestActions.unlock_events("skill_dinh_than", "Định thân pháp"))
	scene.service.apply(ChestActions.unlock_events("weapon_quat_ba_tieu", "Quạt Ba Tiêu"))
	await _frames(5)
	scene.equip("quat_ba_tieu", false)
	await _frames(20)
	print("FAN in bag=", scene.inventory.count("quat_ba_tieu"), " equipped=", scene.equipped)
	await _player_shot(scene, "fan_hold", 2.4, 1.3, 1.0)
	await _player_shot(scene, "fan_hold_side", 0.3, 1.2, 2.4)
	# two crooks and a dog in the cone, a few metres ahead
	scene.enemies.set_process(false)
	var a = scene.enemies.spawn("thief", _ahead(scene, 4.0, -0.8))
	var b = scene.enemies.spawn("thief", _ahead(scene, 5.0, 1.0))
	var c = scene.enemies.spawn("stray", _ahead(scene, 3.2, 0.2))
	await _frames(8)
	var crooks := [a, b, c]
	for e in crooks:
		e.set_physics_process(false) # hold them where they stand for the picture
	var lifted: int = scene.player_skills.fan_swing()
	print("FAN lifted=", lifted, " states=", crooks.map(func(e): return e.state))
	await _frames(3)
	var mid: Vector3 = _ahead(scene, 4.0, 0.0)
	var p: Vector3 = scene.player.global_position
	var h: float = scene.heading_angle
	var f := Vector3(sin(h), 0.0, cos(h))
	var r := Vector3(f.z, 0.0, -f.x)
	await _shot(scene, "arsenal_fan_swing", p - f * 3.0 + r * 3.2 + Vector3(0.0, 2.2, 0.0), mid + Vector3(0.0, 1.5, 0.0))
	var fin = scene.combat._finisher
	var top: float = 0.0
	var t_wait := Time.get_ticks_msec()
	while top < 5.4 and Time.get_ticks_msec() - t_wait < 3000:
		await process_frame
		top = 0.0
		for e in crooks:
			var vis = fin._visual_of(e)
			top = maxf(top, vis.position.y if vis != null else 0.0)
	print("FAN visual height at the apex shot: ", top)
	var high_cam: Vector3 = p - f * 4.5 + Vector3(0.0, 3.0, 0.0)
	scene.free_cam = _safe_cam(scene, high_cam, mid + Vector3(0.0, 4.2, 0.0))
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	print("CAPTURED apex ok=", img.save_png(ProjectSettings.globalize_path("res://artifacts/world/arsenal_fan_apex.png")) == OK)
	await _wait_s(0.5)
	await RenderingServer.frame_post_draw
	img = root.get_texture().get_image()
	print("CAPTURED falling ok=", img.save_png(ProjectSettings.globalize_path("res://artifacts/world/arsenal_fan_apex2.png")) == OK)
	await _wait_s(1.4)
	print("FAN after the fall: states=", crooks.map(func(e): return e.state), " (STUNNED=", a.State.STUNNED, ") visual y=", crooks.map(func(e): return snappedf(fin._visual_of(e).position.y, 0.01)))
	await _shot(scene, "arsenal_fan_landed", p - f * 3.0 + r * 3.2 + Vector3(0.0, 2.2, 0.0), mid + Vector3(0.0, 1.0, 0.0))
	for e in crooks:
		e.despawn()
	# Định thân pháp: one crook 5 m ahead, tied at once, the slot cooling down
	var d = scene.enemies.spawn("thief", _ahead(scene, 5.0, 0.3))
	await _frames(6)
	d.set_physics_process(false)
	scene.stats.stamina = 100.0
	var res: String = scene.player_skills.try_dinh_than()
	print("DINH THAN result='", res, "' state=", d.state, " (TIED=", d.State.TIED, ") stamina=", scene.stats.stamina, " ratio=", scene.player_skills.dinh_than_ratio())
	var dp: Vector3 = d.global_position
	await _wait_s(0.3)
	await _shot(scene, "arsenal_dinh_than_ring", dp + (p - dp).normalized() * 3.6 + r * 1.4 + Vector3(0.0, 2.6, 0.0), dp + Vector3(0.0, 0.5, 0.0))
	await _wait_s(0.5)
	await _shot(scene, "arsenal_dinh_than_tied", dp + (p - dp).normalized() * 2.6 + r * 1.2 + Vector3(0.0, 1.5, 0.0), dp + Vector3(0.0, 0.8, 0.0))
	# the hotbar with the slot sweeping (the game's own camera, HUD on)
	for n in layers:
		n.visible = true
	scene.free_cam = {}
	await _frames(6)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://artifacts/world/arsenal_dinh_than_hud.png")
	print("CAPTURED ", path, " ok=", image.save_png(path) == OK)
	d.despawn()
	# plan 4b final fix C3: the gust on a real wolf. It is staggered in the air (still a
	# target, never stunned) and gallops off when it lands.
	scene.stats.stamina = 100.0
	scene.player_skills._fan_left = 0.0
	var wolf = scene.enemies.spawn("wolf", _ahead(scene, 4.0, 0.3))
	await _frames(6)
	var wolf_hp: float = wolf.hp
	var n_wolf: int = scene.player_skills.fan_swing()
	print("FAN WOLF lifted=", n_wolf, " state=", wolf.state, " (STAGGER=", wolf.State.STAGGER, " STUNNED=", wolf.State.STUNNED, ") hittable=", wolf in scene.combat.hittables, " hp kept=", is_equal_approx(wolf.hp, wolf_hp))
	await _wait_s(0.7)
	var wp: Vector3 = wolf.global_position
	var wvis = fin._visual_of(wolf)
	print("FAN WOLF in the air: model y=", snappedf(wvis.position.y if wvis != null else -1.0, 0.01), " state=", wolf.state, " hittable=", wolf in scene.combat.hittables)
	scene.free_cam = _safe_cam(scene, p - f * 4.5 + Vector3(0.0, 3.0, 0.0), wp + Vector3(0.0, 4.0, 0.0))
	await RenderingServer.frame_post_draw
	img = root.get_texture().get_image()
	print("CAPTURED wolf apex ok=", img.save_png(ProjectSettings.globalize_path("res://artifacts/world/arsenal_fan_wolf_apex.png")) == OK)
	await _wait_s(1.6)
	print("FAN WOLF landed: state=", wolf.state, " (DEAD=", wolf.State.DEAD, ") role=", wolf.role, " hittable=", wolf in scene.combat.hittables)
	await _shot(scene, "arsenal_fan_wolf_flees", p - f * 3.0 + r * 3.2 + Vector3(0.0, 2.2, 0.0), wolf.global_position + Vector3(0.0, 0.8, 0.0))
	await _wait_s(1.0)
	print("FAN WOLF gallop: dist from player=", snappedf(wolf.global_position.distance_to(p), 0.1))
	await _shot(scene, "arsenal_fan_wolf_gone", p - f * 3.0 + r * 3.2 + Vector3(0.0, 2.2, 0.0), wolf.global_position + Vector3(0.0, 0.8, 0.0))
	wolf.despawn()
	scene.enemies.set_process(true)


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	_hour(scene, 10)
	scene.combat.invulnerable_until = 1e9
	scene.stats.level = 12
	for id in ["iron", "quake", "kick", "spin"]:
		scene.skills.ranks[id] = 2
	for n in scene.find_children("", "CanvasLayer", true, false):
		n.visible = false
	if "--fan" in OS.get_cmdline_user_args():
		var hidden: Array = scene.find_children("", "CanvasLayer", true, false)
		await _fan_shots(scene, hidden)
		quit()
		return
	var sp: Dictionary = scene.world_terrain.meta.spawn_points
	# ---- beach crabs
	var be: Array = sp.beach_east
	await _settle_at(scene, float(be[0]) - 40.0, float(be[1]) - 60.0)
	for i in 30:
		await _frames(10)
		if _enemy_of(scene, "crab", scene.player.global_position, 80.0) != null:
			break
	var crab := _enemy_of(scene, "crab", scene.player.global_position, 80.0)
	print("ARSENAL zones resolved: ", scene.enemies.zones.filter(func(z): return z.get("resolved", false)).map(func(z): return z.id))
	print("ARSENAL crab: ", crab.global_position if crab != null else "none", " enemies=", scene.enemies.enemies.size())
	if crab != null:
		scene.enemies.set_process(false)
		var c := crab.global_position
		scene.player.global_position = c + Vector3(2.5, 0.5, 0.0)
		scene.notify_teleport()
		await _frames(40)
		await _shot(scene, "arsenal_crab", c + Vector3(1.6, 0.9, 1.4), c + Vector3(0.0, 0.2, 0.0))
		scene.enemies.set_process(true)
	# ---- sea swimming
	var sea_x := float(be[0]) + 60.0
	var sea_z := float(be[1]) - 40.0
	for k in 40:
		if scene._sea_depth(sea_x, sea_z) > 1.6:
			break
		sea_x += 6.0
	scene.player.global_position = Vector3(sea_x, scene._sea_level() - 1.0, sea_z)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	Input.action_press("move_forward")
	await _frames(60)
	print("ARSENAL sea: depth=%.1f mode=%s swimming=%s y=%.2f" % [scene._sea_depth(sea_x, sea_z), scene.player_ctl.mode_name() if scene.player_ctl != null else "-", scene.sea_swimming, scene.player.global_position.y])
	var pz: Vector3 = scene.player.global_position
	print("ARSENAL swim debug: surface=%.2f wave=%.2f vis=%s visual=%s at %s" % [scene._sea_surface(pz.x, pz.z), scene.world_ocean.wave_height(pz.x, pz.z, Time.get_ticks_msec() * 0.001), scene.player.visible, scene.player_visual.global_position if scene.player_visual != null else "-", pz])
	await _player_shot(scene, "swim", 3.6, 1.6, 1.8)
	await _frames(20)
	await _player_shot(scene, "swim2", -3.0, 1.2, 2.5)
	Input.action_release("move_forward")
	if "--swim" in OS.get_cmdline_user_args():
		quit()
		return
	# ---- weapons in hand, trail, quake, dust (back on the sand)
	await _settle_at(scene, float(be[0]) - 40.0, float(be[1]) + 10.0)
	await _frames(30)
	for id in ["kiem_go", "gay_tam_vong", "na_cao_su"]:
		scene.inventory.add(id, 1)
	scene.inventory.add("soi", 20)
	for id in ["kiem_go", "gay_tam_vong", "na_cao_su"]:
		scene.equip(id, false)
		await _frames(20)
		await _player_shot(scene, "hold_" + id, 2.2, 1.3, 0.9)
	scene.equip("kiem_go", false)
	scene.player_skills._combo()
	await _frames(3)
	await _player_shot(scene, "slash", 3.0, 1.6, 1.2)
	await _frames(40)
	scene.player_skills._quake()
	await _frames(6)
	await _player_shot(scene, "quake", 5.5, 3.2, 2.0)
	await _frames(40)
	scene.stats.stamina = 100.0
	scene.player_skills._kick()
	await _frames(8)
	await _player_shot(scene, "kick", 4.0, 1.8, 2.0)
	await _frames(60)
	scene.equip("na_cao_su", false)
	scene.player_skills._sling()
	await _frames(4)
	await _player_shot(scene, "sling", 3.0, 1.5, 1.6)
	# ---- terrain relief: sand and a road, low grazing views
	var sp_at: Vector3 = scene.player.global_position
	await _shot(scene, "arsenal_terrain_sand", sp_at + Vector3(4.0, 1.6, 4.0), sp_at + Vector3(-6.0, 0.0, -6.0))
	var pd: Array = sp.paddies
	await _settle_at(scene, float(pd[0]) + 60.0, float(pd[1]) + 40.0)
	await _frames(60)
	var sn := _enemy_of(scene, "snake", scene.player.global_position, 90.0)
	print("ARSENAL snake: ", sn.global_position if sn != null else "none")
	if sn != null:
		scene.enemies.set_process(false)
		var s := sn.global_position
		await _shot(scene, "arsenal_snake", s + Vector3(1.4, 0.9, 1.2), s + Vector3(0.0, 0.1, 0.0))
		scene.enemies.set_process(true)
	var pp: Vector3 = scene.player.global_position
	await _shot(scene, "arsenal_terrain_paddy", pp + Vector3(6.0, 2.0, 6.0), pp + Vector3(-8.0, 0.0, -8.0))
	# ---- the city: talk to a walker
	var cy: Array = sp.city
	await _settle_at(scene, float(cy[0]) + 20.0, float(cy[1]) + 60.0)
	await _frames(120)
	var cl = scene.city_life
	var best: Dictionary = cl.nearest_person(scene.player.global_position, 60.0)
	if not best.is_empty():
		var q: Vector3 = (best.node as Node3D).global_position
		scene.player.global_position = q + Vector3(1.4, 0.3, 0.0)
		scene.notify_teleport()
		await _frames(5)
		print("ARSENAL talk prompt: ", scene._prompt())
		scene._interact()
		await _frames(10)
		await _shot(scene, "arsenal_talk", q + Vector3(3.0, 2.2, 2.5), q + Vector3(0.0, 1.6, 0.0))
	else:
		print("ARSENAL talk: nobody near")
	# ---- dusk: city strays
	_hour(scene, 18)
	await _settle_at(scene, float(cy[0]) - 130.0, float(cy[1]) + 70.0)
	await _frames(150)
	var st := _enemy_of(scene, "stray", scene.player.global_position, 90.0)
	print("ARSENAL stray: ", st.global_position if st != null else "none", " state=", st.state if st != null else -1)
	if st != null:
		var s2 := st.global_position
		await _shot(scene, "arsenal_stray", s2 + Vector3(3.0, 1.6, 3.0), s2 + Vector3(0.0, 0.5, 0.0))
	_hour(scene, 10)
	# ---- xe ôm from the village station
	var tr = scene.transit
	var stp: Vector3 = tr.stops[0].pos
	await _settle_at(scene, stp.x + 2.0, stp.z + 2.0)
	scene.player.global_position = stp + Basis(Vector3.UP, float(tr.stops[0].yaw)) * Vector3(0.0, 0.5, -1.4)
	scene.notify_teleport()
	await _frames(20)
	var moto_opt: Array = []
	for o: Array in tr._options(0, "moto"):
		if String(o[4]) == "moto":
			moto_opt = o
			break
	var coins0: int = scene.inventory.coins
	tr._buy(moto_opt)
	var t0 := Time.get_ticks_msec()
	while tr.trip == "wait" and Time.get_ticks_msec() - t0 < 40000:
		await process_frame
	print("ARSENAL xe om: paid %d, arrived in %d ms, trip=%s" % [coins0 - scene.inventory.coins, Time.get_ticks_msec() - t0, tr.trip])
	await _frames(150)
	scene.free_cam = {}
	var bus: Dictionary = tr.trip_bus
	if bus.get("node") != null:
		var bn: Node3D = bus.node
		await _shot(scene, "arsenal_xeom", bn.global_position + bn.global_transform.basis * Vector3(-3.0, 1.6, 2.5), bn.global_position + Vector3(0.0, 1.0, 0.0))
	print("ARSENAL fps=%.0f" % Engine.get_frames_per_second())
	quit()

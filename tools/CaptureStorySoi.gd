extends "res://tools/CaptureWorld.gd"
# Plan 6 S8: the story "Sói đầu đàn" on screen. Modes (after --):
#   --survey   the valley from above: camp, felled ground, den, plots
#   --props    the paw prints, the camp, the stumps, the den and cubs, the alpha, the plots, the ranger
#   --friend   the friendly wolf on the footpath (day)
#   --run      the five steps, scripted (loggers knocked out and tied for real, police walk in)
#   --finale   only the last quest (planting) and the closing cutscene
# PNGs to artifacts/story_soi/. Usage:
#   godot --position -4000,-4000 --path D:/game --script res://tools/CaptureStorySoi.gd -- --fresh --props


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _snap(name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://artifacts/story_soi/%s.png" % name)
	print("CAPTURED ", path, " ", image.get_size(), " ok=", image.save_png(path) == OK)


func _at_hour(scene, hour: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": int(hour), "minute": int((hour - floorf(hour)) * 60.0), "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1


func _cam(scene, pos: Vector3, look: Vector3) -> void:
	scene.free_cam = {"pos": pos, "look": look}
	await _frames(4)


func _start() -> Node:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	scene.combat.invulnerable_until = 1e9
	return scene


func _put_player(scene, x: float, z: float) -> void:
	scene.player.position = Vector3(x, scene._ground_height(x, z) + 0.2, z)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()


func _hud(scene, on: bool) -> void:
	var h = scene.get_node_or_null("HUD")
	if h != null:
		h.visible = on


func _g(scene, x: float, y_above: float, z: float) -> Vector3:
	return Vector3(x, scene._ground_height(x, z) + y_above, z)


func _until(cond: Callable, timeout: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(timeout * 1000.0):
		if cond.call():
			return true
		await process_frame
	return cond.call()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var scene = await _start()
	_at_hour(scene, 10.0)
	await _wait_s(4.0)
	if args.has("--survey"):
		await _survey(scene)
	if args.has("--props"):
		await _props(scene)
	if args.has("--friend"):
		await _friend(scene)
	if args.has("--hen"):
		await _hen(scene)
	if args.has("--finale"):
		await _finale(scene)
	if args.has("--run"):
		await _story(scene)
	quit()


func _show_all(scene) -> void:
	scene.lam_tac.force = {"prints": true, "camp": true, "stumps": true, "den": true, "cubs": true, "alpha": true}
	scene.cay_con.force = {"plots": true, "planted": 2, "next": 2, "ranger": true}
	scene.lam_tac._apply_state()
	scene.cay_con._apply_state(true)


func _survey(scene) -> void:
	_hud(scene, false)
	_put_player(scene, 26.0, -216.0)
	await _wait_s(6.0)
	print("SOI camp ", scene.lam_tac.camp_pos, " den ", scene.lam_tac.den_pos, " stumps ", scene.lam_tac._stump_spots.size())
	_show_all(scene)
	await _wait_s(2.0)
	await _cam(scene, Vector3(30.0, 75.0, -222.0), Vector3(30.0, 30.0, -222.0))
	await _wait_s(1.5)
	await _snap("v01_hilltop_from_above")
	await _cam(scene, Vector3(12.0, 46.0, -200.0), Vector3(30.0, 32.0, -222.0))
	await _wait_s(1.0)
	await _snap("v02_hilltop_from_the_trail")
	await _cam(scene, Vector3(60.0, 46.0, -240.0), Vector3(28.0, 32.0, -221.0))
	await _wait_s(1.0)
	await _snap("v03_hilltop_from_the_east")


func _props(scene) -> void:
	_hud(scene, false)
	_put_player(scene, 26.0, -216.0)
	await _wait_s(6.0)
	_show_all(scene)
	await _wait_s(2.0)
	var lt = scene.lam_tac
	var c: Vector3 = lt.camp_pos
	var d: Vector3 = lt.den_pos
	# camp by day
	await _cam(scene, c + Vector3(-9.0, 3.4, 8.0), c + Vector3(1.5, 0.8, 0.0))
	await _wait_s(1.0)
	await _snap("p01_camp_day_wide")
	await _cam(scene, c + Vector3(-4.6, 1.8, 1.5), c + Vector3(1.0, 0.7, 2.4))
	await _snap("p02_camp_saw_fire")
	await _cam(scene, c + Vector3(1.5, 2.4, 10.0), c + Vector3(4.0, 0.9, 4.5))
	await _snap("p03_tents")
	await _cam(scene, c + Vector3(-9.0, 2.2, -8.0), c + Vector3(-4.0, 0.8, -4.2))
	await _snap("p04_log_pile")
	# camp at night
	_at_hour(scene, 21.5)
	await _wait_s(3.0)
	await _cam(scene, c + Vector3(-7.0, 2.6, 6.0), c + Vector3(1.0, 0.8, 0.5))
	await _wait_s(1.0)
	await _snap("p05_camp_night")
	_at_hour(scene, 10.0)
	await _wait_s(2.0)
	# stumps and the hilltop
	await _cam(scene, Vector3(20.0, 40.0, -206.0), Vector3(34.0, 32.0, -226.0))
	await _snap("p06_felled_ground")
	# the den and the cubs
	await _cam(scene, d + Vector3(5.5, 1.8, -5.0), d + Vector3(-0.3, 0.6, 0.2))
	await _wait_s(1.0)
	await _snap("p07_den_cubs")
	await _cam(scene, d + Vector3(2.4, 1.0, -1.8), d + Vector3(-0.3, 0.35, 0.3))
	await _snap("p08_cubs_close")
	# the alpha in front of the den
	await _cam(scene, lt.guard_pos + Vector3(2.0, 1.6, -6.0), lt.guard_pos + Vector3(-1.0, 1.0, 0.5))
	await _wait_s(1.0)
	await _snap("p09_alpha_guard_side")
	await _cam(scene, lt.guard_pos + Vector3(6.0, 1.7, 0.5), lt.guard_pos + Vector3(-3.0, 0.9, 0.0))
	await _snap("p10_alpha_guard_front")
	# the alpha on the hill
	lt.force = {"prints": true, "camp": false, "stumps": true, "den": true, "cubs": true, "alpha": false}
	lt.force_ridge = true
	lt._apply_state()
	await _wait_s(2.0)
	var r: Vector3 = lt.ridge_pos
	print("SOI alpha puppet visible=", lt.alpha_puppet.node.visible, " mode=", lt.alpha_puppet.mode, " at ", lt.alpha_puppet.node.global_position)
	await _cam(scene, Vector3(30.0, 35.4, -219.0), r + Vector3(0, 1.0, 0))
	await _snap("p11_alpha_on_the_hill")
	# the plots, the ranger, the gear
	var cc = scene.cay_con
	await _cam(scene, Vector3(30.0, 36.0, -226.0), Vector3(29.0, 32.6, -216.5))
	await _wait_s(1.0)
	await _snap("p12_plots_wide")
	var p3 := Places.point("o_cay_3")
	await _cam(scene, _g(scene, p3.x + 1.6, 1.6, p3.z - 3.4), _g(scene, p3.x, 0.4, p3.z))
	await _snap("p13_plot3_next")
	var kp := Places.point("kiem_lam_nui")
	await _cam(scene, _g(scene, kp.x + 2.4, 1.5, kp.z - 3.0), _g(scene, kp.x - 0.5, 1.1, kp.z))
	await _snap("p14_ranger_gear")
	# grown trees (story done)
	cc.force = {"plots": true, "planted": 5, "next": -1, "ranger": false, "grown": true}
	cc._apply_state(true)
	await _wait_s(1.0)
	await _cam(scene, Vector3(30.0, 36.0, -226.0), Vector3(29.0, 33.0, -216.5))
	await _snap("p15_trees_grown")
	# the paw prints
	var pr := Places.point("dau_chan")
	_put_player(scene, pr.x, pr.z + 6.0)
	await _wait_s(4.0)
	_at_hour(scene, 19.8)
	await _wait_s(2.0)
	await _cam(scene, _g(scene, pr.x - 4.5, 1.9, pr.z + 1.5), _g(scene, pr.x, 0.4, pr.z + 5.0))
	await _wait_s(1.0)
	await _snap("p16_paw_prints_night")
	_at_hour(scene, 10.0)
	await _wait_s(2.0)
	await _cam(scene, _g(scene, pr.x - 7.0, 3.6, pr.z + 9.0), _g(scene, pr.x, 0.3, pr.z + 2.0))
	await _snap("p17_paw_prints_day")
	scene.free_cam = {}
	_hud(scene, true)


func _hen(scene) -> void:
	_hud(scene, false)
	var c := Places.point("rooster")
	_put_player(scene, c.x + 3.0, c.z + 8.0)
	await _wait_s(6.0)
	await _cam(scene, Vector3(c.x, 45.0, c.z + 0.01), Vector3(c.x, 0.0, c.z))
	await _wait_s(1.5)
	await _snap("h01_rooster_top")
	await _cam(scene, _g(scene, c.x - 7.0, 3.5, c.z + 7.0), _g(scene, c.x, 0.5, c.z))
	await _snap("h02_rooster_side")
	await _cam(scene, _g(scene, c.x + 7.0, 3.5, c.z + 7.0), _g(scene, c.x, 0.5, c.z))
	await _snap("h03_rooster_side2")
	scene.free_cam = {}
	_hud(scene, true)


func _friend(scene) -> void:
	_hud(scene, false)
	var wp = scene.wolf_pack
	scene.core.set_at("profile/unlocks", ["story_cay_gao", "story_soi_dau_dan"])
	var m = scene.mountains
	var i := 70
	var p: Vector3 = m.trail[i]
	_put_player(scene, p.x, p.z)
	await _wait_s(5.0)
	# pin the clock to a slot the friend is out in
	var day: int = scene.clock.core_day_index()
	var minute := 600.0
	for k in 30:
		if wp.friend_slot_open(day, minute):
			break
		minute += wp.FRIEND_SLOT_MIN
	_at_hour(scene, minute / 60.0)
	await _wait_s(4.0)
	print("SOI friendly=", wp.friendly, " slot_open=", wp.friend_slot_open(day, float(scene.minute)), " minute=", scene.minute, " friend=", wp.friend)
	await _until(func() -> bool: return wp.friend != null and is_instance_valid(wp.friend), 15.0)
	print("SOI friend appeared: ", wp.friend != null, " visits=", wp.friend_visits)
	if wp.friend != null:
		await _wait_s(5.0)
		var f: Vector3 = wp.friend.global_position
		print("SOI friend at ", f, " goal ", wp.friend.friend_goal, " d=", f.distance_to(scene.player.global_position))
		await _cam(scene, scene.player.global_position + Vector3(-3.0, 2.2, 4.0), f + Vector3(0, 0.9, 0))
		await _snap("f01_friend_ahead")
		await _wait_s(4.0)
		f = wp.friend.global_position
		await _cam(scene, f + Vector3(4.0, 1.4, 5.0), f + Vector3(0, 0.9, 0))
		await _snap("f02_friend_close")
		# the child steps up the path: the guide moves on
		var q: Vector3 = m.trail[i + 12]
		_put_player(scene, q.x, q.z)
		await _wait_s(8.0)
		print("SOI friend after the child moved: ", wp.friend.global_position if wp.friend != null else null, " child ", scene.player.global_position)
		scene.free_cam = {}
		await _snap("f03_friend_guide_view")
	_hud(scene, true)


# Writes the state a save would have at the start of the last quest.
func _state_last(scene, sub_step: int) -> void:
	scene.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	scene.core.set_at("story/cay_gao", {"step": 5, "done": true})
	scene.core.set_at("story/dinh_thu", {"step": 9, "done": true})
	for i in 4:
		scene.core.set_at("quests/story_soi_dau_dan_%d" % i, {"s": "done", "step": 9, "n": 3, "day": 1})
	scene.core.set_at("quests/story_soi_dau_dan_4", {"s": "active", "step": sub_step, "n": 0, "day": 1})
	scene.core.set_at("story/soi_dau_dan", {"step": 4, "done": false})


func _read(scene, name: String, snap_at: Array) -> void:
	var d = scene.story_runner.dialogue
	if not await _until(func() -> bool: return d != null and d.is_playing(), 6.0):
		print("STORY no dialogue for ", name)
		return
	var guard := 0
	var last := -1
	while d.is_playing() and guard < 40:
		guard += 1
		var i: int = d.line_index()
		if i != last:
			last = i
			await _wait_s(0.3)
			d.press()
			await _wait_s(0.35)
			if i in snap_at:
				await _snap("%s_%d" % [name, i])
		d.press()
		await _wait_s(0.25)
	await _wait_s(0.6)


func _film(scene, name: String, snap_at: Array) -> void:
	var r = scene.story_runner
	if not await _until(func() -> bool: return r.cutscene != null and r.cutscene.is_playing(), 10.0):
		print("STORY no cutscene for ", name)
		return
	var seen := -1
	var guard := 0
	while r.cutscene.is_playing() and guard < 6000:
		guard += 1
		var i: int = r.cutscene.shot_index()
		if i != seen:
			seen = i
			if i in snap_at:
				await _wait_s(1.8)
				if r.cutscene.is_playing() and r.cutscene.shot_index() == i:
					await _snap("%s_shot%02d" % [name, i])
		await process_frame
	await _wait_s(0.8)


func _finale(scene) -> void:
	var r = scene.story_runner
	_state_last(scene, 0)
	_at_hour(scene, 16.0)
	var kp := Places.point("kiem_lam_nui")
	_put_player(scene, kp.x + 2.0, kp.z + 3.0)
	scene.cay_con._apply_state(true)
	await _wait_s(6.0)
	scene.cay_con._apply_state(true)
	var cc = scene.cay_con
	print("SOI planting at start: ", CayConRef.planting({"story": scene.core.get_at("story", {}), "quests": scene.core.get_at("quests", {})}))
	_put_player(scene, kp.x, kp.z + 1.8)
	await _wait_s(1.5)
	print("SOI prompt at the ranger: ", cc.prompt())
	cc.interact()
	await _read(scene, "n1_nhan_cay", [0])
	for k in 5:
		var pp := Places.point("o_cay_%d" % (k + 1))
		_put_player(scene, pp.x, pp.z + 1.3)
		await _wait_s(1.4)
		print("SOI prompt at plot %d: %s" % [k + 1, cc.prompt()])
		if k == 0 or k == 4:
			scene.free_cam = {"pos": _g(scene, pp.x + 1.8, 1.3, pp.z + 3.2), "look": _g(scene, pp.x, 0.4, pp.z)}
			await _wait_s(0.6)
			await _snap("n2_plot%d_prompt" % (k + 1))
			scene.free_cam = {}
		cc.interact()
		await _read(scene, "n3_plant%d" % (k + 1), [])
		await _wait_s(1.2)
	print("SOI quest 4 after the plots: ", scene.core.get_at("quests/story_soi_dau_dan_4", {}))
	await _film(scene, "n4_finale", [0, 1, 2, 3, 4, 5, 6, 7, 8])
	await _wait_s(2.0)
	print("SOI done=", scene.core.get_at("story/soi_dau_dan/done", false), " unlocks=", scene.core.get_at("profile/unlocks", []), " stamps=", scene.core.get_at("season/stamps", 0))
	await _snap("n5_after")


const Places = preload("res://game/Places.gd")
const CayConRef = preload("res://game/story/props/CayCon.gd")


func _story(scene) -> void:
	var r = scene.story_runner
	scene.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	scene.core.set_at("story/cay_gao", {"step": 5, "done": true})
	scene.core.set_at("story/dinh_thu", {"step": 9, "done": true}) # the chapter-2 legend (another lane) goes first otherwise
	var coins0: int = scene.inventory.coins
	# ---- step 0: bedtime
	_at_hour(scene, 21.0)
	_put_player(scene, 0.0, 16.0)
	await _wait_s(2.0)
	r.kick()
	await _wait_s(1.0)
	print("STORY started: ", scene.core.get_at("story/soi_dau_dan", {}))
	scene.home.slept.emit()
	if not await _until(func() -> bool: return r.storybook != null and r.storybook.is_playing(), 6.0):
		print("STORY no storybook")
	var sb = r.storybook
	await _wait_s(1.5)
	var page := 0
	var guard := 0
	while sb.is_playing() and guard < 30:
		guard += 1
		sb.press()
		await _wait_s(0.5)
		await _snap("s0_%d_%s" % [page, "end" if sb.ending() else "page"])
		sb.press()
		await _wait_s(1.4)
		page += 1
	await _wait_s(1.0)
	print("STORY after bedtime: step=", scene.core.get_at("story/soi_dau_dan/step", -1), " quest1=", scene.core.get_at("quests/story_soi_dau_dan_1/s", ""))
	# ---- step 1: the howl and the prints
	await _read(scene, "s1_howl", [0, 4])
	var pr := Places.point("dau_chan")
	_at_hour(scene, 21.5)
	_put_player(scene, pr.x, pr.z + 2.0)
	scene.free_cam = {}
	await _wait_s(3.0)
	await _snap("s1_at_the_prints")
	await _read(scene, "s1_prints", [0, 3])
	print("STORY after the prints: step=", scene.core.get_at("story/soi_dau_dan/step", -1), " quest2=", scene.core.get_at("quests/story_soi_dau_dan_2/s", ""))
	# ---- step 2: the ranger, the camp, the den
	_at_hour(scene, 10.0)
	await _wait_s(3.0)
	var st = scene.cay_con.station_pos
	_put_player(scene, st.x - 3.2, st.z)
	await _wait_s(2.0)
	print("STORY prompt at the station: ", scene.cay_con.prompt())
	scene.cay_con.interact()
	await _read(scene, "s2_ranger", [1])
	print("STORY quest 2: ", scene.core.get_at("quests/story_soi_dau_dan_2", {}))
	var c: Vector3 = scene.lam_tac.camp_pos
	_put_player(scene, c.x - 12.0, c.z + 14.0)
	await _wait_s(8.0)
	scene.free_cam = {"pos": c + Vector3(-9.0, 3.4, 8.0), "look": c + Vector3(1.5, 0.8, 0.0)}
	await _wait_s(2.0)
	await _snap("s2_camp_seen")
	scene.free_cam = {}
	_put_player(scene, c.x - 3.0, c.z + 7.0)
	await _wait_s(2.0)
	print("STORY quest 2 after the camp: ", scene.core.get_at("quests/story_soi_dau_dan_2", {}))
	var d: Vector3 = scene.lam_tac.den_pos
	_put_player(scene, d.x + 3.0, d.z - 3.5)
	scene.free_cam = {"pos": d + Vector3(5.0, 1.6, -6.5), "look": d + Vector3(0.3, 0.7, 0.8)}
	await _wait_s(2.5)
	await _snap("s2_den_reached")
	await _read(scene, "s2_den", [0, 2, 4])
	scene.free_cam = {}
	print("STORY after the den: step=", scene.core.get_at("story/soi_dau_dan/step", -1), " quest3=", scene.core.get_at("quests/story_soi_dau_dan_3/s", ""))
	# ---- step 3: the loggers
	_put_player(scene, c.x - 6.0, c.z + 16.0)
	await _wait_s(6.0)
	var lt = scene.lam_tac
	print("STORY loggers made: ", lt.loggers.size())
	scene.free_cam = {"pos": c + Vector3(-9.0, 3.4, 8.0), "look": c + Vector3(1.5, 0.8, 0.0)}
	await _wait_s(1.0)
	await _snap("s3_loggers_at_camp")
	scene.free_cam = {}
	var tied := 0
	var rounds := 0
	while tied < 3 and rounds < 8:
		rounds += 1
		var target = null
		for e in lt.loggers:
			if is_instance_valid(e) and e.is_alive():
				target = e
				break
		if target == null:
			await _wait_s(2.0)
			continue
		var tp: Vector3 = target.global_position
		_put_player(scene, tp.x - 1.3, tp.z + 0.4)
		await _wait_s(0.4)
		target.take_hit(9999.0, Vector3(0, 0, -1), {"stick": true})
		await _wait_s(0.6)
		print("STORY logger state ", target.state, " prompt: ", scene.police.prompt())
		if rounds == 1:
			await _cam(scene, tp + Vector3(-2.5, 1.6, 2.0), tp + Vector3(0, 0.8, 0))
			await _snap("s3_stunned_logger")
			scene.free_cam = {}
		scene.police.interact()
		tied += 1
		await _wait_s(0.6)
	await _cam(scene, c + Vector3(-9.0, 3.4, 8.0), c + Vector3(1.5, 0.8, 0.0))
	await _wait_s(6.0)
	await _snap("s3_police_arrive")
	scene.free_cam = {}
	await _until(func() -> bool: return str(scene.core.get_at("quests/story_soi_dau_dan_3/s", "")) == "done", 180.0)
	print("STORY quest 3 after the arrests: ", scene.core.get_at("quests/story_soi_dau_dan_3", {}))
	await _film(scene, "s3_shield", [0, 1, 2, 3, 4, 5, 6, 7])
	print("STORY after the shield: step=", scene.core.get_at("story/soi_dau_dan/step", -1))
	# ---- step 4: the planting
	_at_hour(scene, 16.0)
	var kp := Places.point("kiem_lam_nui")
	_put_player(scene, kp.x, kp.z + 1.8)
	await _wait_s(3.0)
	print("STORY prompt at the ranger: ", scene.cay_con.prompt())
	scene.cay_con.interact()
	await _read(scene, "s4_nhan_cay", [0])
	for k in 5:
		var pp := Places.point("o_cay_%d" % (k + 1))
		_put_player(scene, pp.x, pp.z + 1.3)
		await _wait_s(1.4)
		print("STORY prompt at plot %d: %s" % [k + 1, scene.cay_con.prompt()])
		scene.cay_con.interact()
		await _read(scene, "s4_plant%d" % (k + 1), [])
		await _wait_s(1.0)
	await _film(scene, "s4_finale", [0, 1, 2, 3, 4, 5, 6, 7, 8])
	await _wait_s(2.0)
	await _snap("s4_after")
	print("STORY done=", scene.core.get_at("story/soi_dau_dan/done", false), " coins +", scene.inventory.coins - coins0, " stamps=", scene.core.get_at("season/stamps", 0), " unlocks=", scene.core.get_at("profile/unlocks", []))

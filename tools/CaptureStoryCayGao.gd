extends "res://tools/CaptureWorld.gd"
# Plan 6 S6: the kapok legend on screen. Modes (after --):
#   --survey   overview shots of the village entrance
#   --props    the tree (bloom / green), the memorial, Bà Lụa, the two old villagers, the letter pieces
#   --run      the five steps of the legend, scripted, one or more shots each
# PNGs to artifacts/story_gao/. Usage:
#   godot --position -4000,-4000 --path D:/game --script res://tools/CaptureStoryCayGao.gd -- --fresh --props


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _snap(name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://artifacts/story_gao/%s.png" % name)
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


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var scene = await _start()
	_at_hour(scene, 10.0)
	await _wait_s(4.0)
	if args.has("--survey"):
		await _survey(scene)
	if args.has("--probe"):
		_probe(scene)
	if args.has("--props"):
		await _props(scene)
	if args.has("--run"):
		await _story(scene)
	if args.has("--finale"):
		await _finale(scene)
	quit()


func _survey(scene) -> void:
	for spec in [["top_c", Vector3(12, 45, 8), Vector3(12, 0, 0)], ["top_d", Vector3(0, 45, -8), Vector3(0, 0, -14)]]:
		_put_player(scene, spec[2].x, spec[2].z)
		await _cam(scene, spec[1], spec[2])
		await _wait_s(1.5)
		await _snap(spec[0])


func _probe(scene) -> void:
	var c := Vector3(12.0, 0, 6.0)
	for n in root.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := n as MultiMeshInstance3D
		var mm := mmi.multimesh
		if mm == null or mm.mesh == null:
			continue
		var hits := 0
		var tall := mm.mesh.get_aabb().size.y
		for i in mm.instance_count:
			var o := (mmi.global_transform * mm.get_instance_transform(i)).origin
			if Vector2(o.x - c.x, o.z - c.y if false else o.z - c.z).length() < 4.5:
				hits += 1
		if hits > 0:
			print("PROBE ", n.get_path(), " n=", mm.instance_count, " hits=", hits, " mesh_h=", tall)
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var ab: AABB = (n as MeshInstance3D).global_transform * (n as MeshInstance3D).get_aabb()
		if Vector2(ab.get_center().x - c.x, ab.get_center().z - c.z).length() < 4.5 and ab.size.y > 3.0 and ab.size.x < 3.0:
			print("PROBE mesh ", n.get_path(), " ", ab.position, " ", ab.size)


func _props(scene) -> void:
	_hud(scene, false)
	var tree: Vector3 = scene.cay_gao.tree_pos
	print("TREE ", tree, " built=", scene.cay_gao._built, " memorial ", scene.nha_bia.centre, " folk lady=", not scene.story_folk.lady.is_empty(), " elders=", scene.story_folk.elders.keys())
	_put_player(scene, 8.0, 9.0)
	await _wait_s(2.0)
	scene.cay_gao.hold = true
	var m: Vector3 = scene.nha_bia.centre
	var seat: Vector3 = scene.story_folk.lady.seat
	var hollow: Vector3 = scene.cay_gao.hollow_pos()
	# day, blossoms
	await _cam(scene, tree + Vector3(-12.0, 3.5, 9.0), tree + Vector3(0, 7.0, 0))
	await _wait_s(1.0)
	await _snap("p01_tree_wide_bloom")
	await _cam(scene, tree + Vector3(-6.5, 2.2, 1.5), tree + Vector3(-1.0, 3.4, 0.5))
	await _snap("p02_tree_foot_bloom")
	await _cam(scene, tree + Vector3(-5.0, 1.5, -3.5), hollow + Vector3(0.6, 0.6, 0.4))
	await _snap("p03_hollow_bench_day")
	# leaves
	scene.cay_gao.bloom = false
	scene.cay_gao._build_crown()
	await _cam(scene, tree + Vector3(-12.0, 3.5, 9.0), tree + Vector3(0, 7.0, 0))
	await _wait_s(0.5)
	await _snap("p04_tree_wide_green")
	scene.cay_gao.bloom = true
	scene.cay_gao._build_crown()
	# the memorial by day
	await _cam(scene, m + Vector3(-6.0, 1.8, -5.3), m + Vector3(0, 1.3, 0))
	await _snap("p05_memorial_day_front")
	await _cam(scene, m + Vector3(-3.0, 1.5, 2.6), m + Vector3(1.0, 1.2, -0.2))
	await _snap("p06_memorial_day_close")
	await _cam(scene, m + Vector3(6.6, 2.5, -7.0), m + Vector3(0, 1.4, 0))
	await _snap("p07_memorial_day_back")
	# the elders
	var tu: Vector3 = scene.story_folk.elders.cu_tu.pos
	var nam: Vector3 = scene.story_folk.elders.cu_nam.pos
	await _cam(scene, tu + Vector3(-3.0, 1.5, 0.6), tu + Vector3(0, 0.9, 0))
	await _snap("p08_cu_tu")
	await _cam(scene, nam + Vector3(3.2, 1.5, 0.6), nam + Vector3(0, 0.9, 0))
	await _snap("p09_cu_nam")
	# night: Bà Lụa
	_at_hour(scene, 21.5)
	await _wait_s(3.0)
	await _cam(scene, seat + Vector3(-3.2, 1.4, -2.6), seat + Vector3(0, 0.9, 0))
	await _wait_s(1.0)
	await _snap("p10_lady_night_close")
	await _cam(scene, seat + Vector3(-7.0, 2.2, -4.0), tree + Vector3(-1.0, 2.0, 0.6))
	await _snap("p11_lady_night_wide")
	await _cam(scene, tree + Vector3(-11.0, 3.0, -2.0), tree + Vector3(0.0, 6.0, 0))
	await _snap("p12_tree_night")
	await _cam(scene, m + Vector3(-4.2, 1.8, -2.2), m + Vector3(0, 1.1, 0))
	await _snap("p13_memorial_night")
	# the letter pieces (quest 2 active)
	_at_hour(scene, 10.0)
	scene.core.set_at("quests/story_cay_gao_2", {"s": "active", "step": 3, "n": 0, "day": 1})
	scene.cay_gao._apply_state()
	await _wait_s(2.0)
	await _cam(scene, hollow + Vector3(-3.2, 0.5, -1.4), hollow + Vector3(0, 1.05, 0))
	await _snap("p14_piece_hollow")
	var spots: Array = scene.cay_gao.piece_spots()
	await _cam(scene, spots[1] + Vector3(-1.6, 1.3, 1.6), spots[1] + Vector3(0, 0.05, 0))
	await _snap("p15_piece_ground")
	# the lit incense
	scene.nha_bia.set_lit(true)
	await _cam(scene, scene.nha_bia.incense_spot() + Vector3(-2.0, 1.3, 0.7), scene.nha_bia.incense_spot() + Vector3(0, 0.95, 0))
	await _wait_s(2.0)
	await _snap("p16_incense_lit")
	# petals
	scene.cay_gao.start_rain(30.0)
	_at_hour(scene, 21.5)
	await _wait_s(3.0)
	await _cam(scene, m + Vector3(6.0, 3.4, -3.0), tree + Vector3(-2.0, 4.6, 2.5))
	await _wait_s(1.0)
	await _snap("p17_petals")
	_hud(scene, true)


func _until(cond: Callable, timeout: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(timeout * 1000.0):
		if cond.call():
			return true
		await process_frame
	return cond.call()


# Reads a dialogue to the end, one press per line (the first completes the typing, the second turns the line);
# snaps the lines whose index is in `snap_at`.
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
			d.press() # the whole line
			await _wait_s(0.35)
			if i in snap_at:
				await _snap("%s_%d" % [name, i])
		d.press()
		await _wait_s(0.25)
	await _wait_s(0.6)


# Plays a cutscene to the end, snapping the shots whose index is in `snap_at` (1.8 s into the shot).
func _film(scene, name: String, snap_at: Array) -> void:
	var r = scene.story_runner
	var t_wait := Time.get_ticks_msec()
	if not await _until(func() -> bool: return r.cutscene != null and r.cutscene.is_playing(), 8.0):
		print("STORY no cutscene for ", name)
		return
	print("STORY film ", name, " playing after ", Time.get_ticks_msec() - t_wait, " ms of waiting (the dialogue closed about 600 ms before)")
	var seen := -1
	var guard := 0
	while r.cutscene.is_playing() and guard < 4000:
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


# Jumps to the last quest (state written like a save would have it) and plays the incense and the finale.
func _finale(scene) -> void:
	var r = scene.story_runner
	var folk = scene.story_folk
	var m: Vector3 = scene.nha_bia.centre
	scene.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	for i in 3:
		scene.core.set_at("quests/story_cay_gao_%d" % (i + 1), {"s": "done", "step": 9, "n": 0, "day": 1})
	scene.core.set_at("quests/story_cay_gao_4", {"s": "active", "step": 3, "n": 0, "day": 1})
	scene.core.set_at("story/cay_gao", {"step": 4, "done": false})
	_at_hour(scene, 21.5)
	_put_player(scene, scene.nha_bia.incense_spot().x - 1.4, scene.nha_bia.incense_spot().z - 0.6)
	scene.cay_gao._refresh()
	await _wait_s(6.0)
	scene.free_cam = {"pos": m + Vector3(-4.2, 1.5, 2.6), "look": m + Vector3(0.6, 1.2, 0.4)}
	await _wait_s(1.0)
	await _snap("f0_lady_at_memorial")
	scene.nha_bia.interact()
	await _read(scene, "f1_incense", [0])
	scene.free_cam = {}
	print("STORY quest4 after the incense: ", scene.core.get_at("quests/story_cay_gao_4", {}))
	await _film(scene, "f2_finale", [0, 1, 2, 3, 4, 5])
	await _wait_s(2.0)
	print("STORY done=", scene.core.get_at("story/cay_gao/done", false), " pages=", scene.core.get_at("profile/pages/dinh_than", 0), " stamps=", scene.core.get_at("season/stamps", 0))


func _story(scene) -> void:
	var r = scene.story_runner
	var folk = scene.story_folk
	var tree: Vector3 = scene.cay_gao.tree_pos
	var seat: Vector3 = folk.lady.seat
	var m: Vector3 = scene.nha_bia.centre
	scene.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	scene.cay_gao.hold = false
	var coins0: int = scene.inventory.coins
	# ---- step 0: Ba ke (bedtime story)
	_at_hour(scene, 21.0)
	_put_player(scene, 0.0, 16.0)
	await _wait_s(2.0)
	r.kick()
	await _wait_s(1.0)
	print("STORY started: ", scene.core.get_at("story/cay_gao", {}))
	scene.home.slept.emit()
	if not await _until(func() -> bool: return r.storybook != null and r.storybook.is_playing(), 6.0):
		print("STORY no storybook")
	var sb = r.storybook
	await _wait_s(1.5)
	var page := 0
	var guard := 0
	while sb.is_playing() and guard < 30:
		guard += 1
		sb.press() # completes the line
		await _wait_s(0.5)
		await _snap("s0_%d_%s" % [page, "end" if sb.ending() else "page"])
		sb.press() # turns the page
		await _wait_s(1.4)
		page += 1
	await _wait_s(1.0)
	print("STORY after bedtime: step=", scene.core.get_at("story/cay_gao/step", -1), " quest1=", scene.core.get_at("quests/story_cay_gao_1/s", ""))
	# ---- step 1: the dare, then the night at the tree
	await _read(scene, "s1_dare", [0, 3])
	_at_hour(scene, 21.5)
	_put_player(scene, tree.x - 7.0, tree.z - 1.5)
	scene.free_cam = {"pos": tree + Vector3(-7.5, 1.7, -3.5), "look": seat + Vector3(0, 1.0, 0)}
	await _wait_s(3.0)
	await _snap("s1_night_tree")
	await _read(scene, "s1_seen", [1, 4, 8])
	scene.free_cam = {}
	print("STORY after night: step=", scene.core.get_at("story/cay_gao/step", -1), " quest2=", scene.core.get_at("quests/story_cay_gao_2/s", ""))
	# ---- step 2: the investigation, by day
	_at_hour(scene, 10.0)
	await _wait_s(3.0)
	var tu: Vector3 = folk.elders.cu_tu.pos
	_put_player(scene, tu.x - 1.7, tu.z)
	scene.free_cam = {"pos": tu + Vector3(-3.2, 1.5, 1.4), "look": tu + Vector3(0, 0.9, 0)}
	await _wait_s(1.5)
	print("STORY prompt near cu_tu: ", folk.prompt())
	folk.interact()
	await _read(scene, "s2_cu_tu", [1, 3])
	var nam: Vector3 = folk.elders.cu_nam.pos
	_put_player(scene, nam.x + 1.7, nam.z)
	scene.free_cam = {"pos": nam + Vector3(3.2, 1.5, 1.4), "look": nam + Vector3(0, 0.9, 0)}
	await _wait_s(1.5)
	folk.interact()
	await _read(scene, "s2_cu_nam", [1, 4])
	var sp: Vector3 = scene.elder.spot()
	_put_player(scene, sp.x - 1.6, sp.z)
	scene.free_cam = {"pos": sp + Vector3(-3.0, 1.5, 2.0), "look": sp + Vector3(0, 1.0, 0)}
	await _wait_s(1.5)
	print("STORY prompt near the elder: ", scene.elder.prompt())
	scene.elder.interact()
	await _wait_s(1.0)
	scene.elder.ask_topic("truyen_thuyet")
	await _wait_s(2.5)
	scene.free_cam = {}
	await _snap("s2_elder_answer")
	scene.elder.close_panel()
	await _wait_s(0.5)
	print("STORY quest2 after the three talks: ", scene.core.get_at("quests/story_cay_gao_2", {}))
	# the three pieces
	var spots: Array = scene.cay_gao.piece_spots()
	for i in 3:
		var at: Vector3 = spots[i]
		var away := Vector3(-1.2, 0, -0.6) if i == 0 else Vector3(-1.0, 0, 0.6)
		_put_player(scene, at.x + away.x, at.z + away.z)
		scene.free_cam = {"pos": at + Vector3(-2.6, 1.4, -1.0), "look": at + Vector3(0, 0.8 if i == 0 else 0.1, 0)}
		await _wait_s(1.6)
		print("STORY prompt at piece %d: %s" % [i + 1, scene.cay_gao.prompt()])
		if i == 0:
			await _snap("s2_piece_prompt")
		scene.cay_gao.interact()
		if i < 2:
			await _wait_s(0.5)
			if r.dialogue != null and r.dialogue.is_playing():
				await _read(scene, "s2_piece%d" % (i + 1), [0])
		else:
			await _wait_s(1.0)
	scene.free_cam = {"pos": seat + Vector3(-4.0, 1.7, -3.0), "look": seat + Vector3(1.0, 1.0, 0)}
	await _read(scene, "s2_letter", [0, 1, 3])
	scene.free_cam = {}
	print("STORY after the letter: step=", scene.core.get_at("story/cay_gao/step", -1), " bag pieces=", scene.inventory.count("manh_thu"))
	# ---- step 3: face to face, at night
	_at_hour(scene, 21.5)
	await _wait_s(3.0)
	_put_player(scene, seat.x - 1.8, seat.z - 0.8)
	await _wait_s(1.5)
	print("STORY prompt at the lady: ", folk.prompt())
	folk.interact()
	await _film(scene, "s3_face", [0, 1, 4, 6, 9, 12])
	print("STORY after the face to face: step=", scene.core.get_at("story/cay_gao/step", -1))
	# ---- step 4: the name, the walk, the incense
	scene.free_cam = {"pos": m + Vector3(-3.6, 1.7, -2.6), "look": m + Vector3(1.4, 1.2, 0.2)}
	_put_player(scene, scene.nha_bia.stele_spot().x - 1.6, scene.nha_bia.stele_spot().z)
	await _wait_s(2.0)
	print("STORY prompt at the stele: ", scene.nha_bia.prompt())
	scene.nha_bia.interact()
	await _read(scene, "s4_stele", [0, 1])
	scene.free_cam = {}
	_put_player(scene, seat.x - 1.8, seat.z - 0.8)
	await _wait_s(2.0)
	print("STORY prompt inviting: ", folk.prompt())
	folk.interact()
	await _read(scene, "s4_invite", [1])
	await _wait_s(1.0)
	# walk to the memorial, she follows
	_put_player(scene, seat.x + 2.0, seat.z - 2.0)
	scene.free_cam = {"pos": tree + Vector3(-9.0, 2.2, -6.0), "look": tree + Vector3(3.0, 1.0, 1.0)}
	await _wait_s(2.0)
	var w := Vector3(seat.x + 3.0, 0, seat.z + 1.0)
	for k in 5:
		w = w.lerp(Vector3(m.x - 1.4, 0, m.z - 1.2), 0.3)
		_put_player(scene, w.x, w.z)
		await _wait_s(1.0)
	await _snap("s4_walk_follow")
	_put_player(scene, m.x - 1.6, m.z - 1.4)
	await _wait_s(1.0)
	scene.free_cam = {"pos": m + Vector3(-6.0, 2.0, -5.0), "look": m + Vector3(-1.0, 1.0, 0.5)}
	await _wait_s(3.0)
	await _snap("s4_walk_arrive")
	print("STORY last quest: ", scene.core.get_at("quests/story_cay_gao_4", {}))
	await _until(func() -> bool: return folk.lady.node.global_position.distance_to(folk.memorial_spot()) < 0.5, 20.0)
	scene.free_cam = {"pos": m + Vector3(-4.2, 1.5, 2.6), "look": m + Vector3(0.6, 1.2, 0.4)}
	await _wait_s(1.5)
	await _snap("s4_lady_at_memorial")
	_put_player(scene, scene.nha_bia.incense_spot().x - 1.4, scene.nha_bia.incense_spot().z - 0.6)
	await _wait_s(1.0)
	print("STORY prompt at the bowl: ", scene.nha_bia.prompt())
	scene.nha_bia.interact()
	await _read(scene, "s4_incense", [0])
	scene.free_cam = {}
	await _film(scene, "s4_finale", [0, 1, 2, 3, 4, 5])
	await _wait_s(2.0)
	await _snap("s4_after")
	var done: bool = bool(scene.core.get_at("story/cay_gao/done", false))
	print("STORY done=", done, " coins +", scene.inventory.coins - coins0, " pages=", scene.core.get_at("profile/pages/dinh_than", 0), " stamps=", scene.core.get_at("season/stamps", 0), " unlocks=", scene.core.get_at("profile/unlocks", []))
	print("STORY CHECK ", "PASS" if done and scene.inventory.coins - coins0 == 30 else "FAIL")

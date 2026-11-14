extends "res://tools/CaptureWorld.gd"
# Plan 6 S7: the manor legend on screen. Modes (after --):
#   --survey   overview shots of the manor yard, plus probes of the ground
#   --props    the well, the family book, the lantern, the servant's spirit
#   --run      the steps of the legend, scripted, shots at each
# PNGs to artifacts/story_dt/. Usage:
#   godot --position -4000,-4000 --path D:/game --script res://tools/CaptureStoryDinhThu.gd -- --fresh --survey


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _snap(name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://artifacts/story_dt/%s.png" % name)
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
	if args.has("--probe"):
		_probe(scene)
	if args.has("--inside"):
		await _inside(scene)
	if args.has("--props"):
		await _props(scene)
	if args.has("--win"):
		await _win(scene)
	if args.has("--run"):
		await _story(scene)
	if args.has("--finale"):
		await _finale(scene)
	if args.has("--lights"):
		await _lights(scene)
	quit()


func _survey(scene) -> void:
	_hud(scene, false)
	# ground heights on a grid west of the manor (x 30..52, z -105..-75)
	for z in range(-105, -74, 5):
		var row := ""
		for x in range(28, 56, 4):
			row += "%6.1f" % scene._ground_height(float(x), float(z))
		print("GROUND z=%d: %s" % [z, row])
	_put_player(scene, 45.0, -90.0)
	await _wait_s(2.0)
	await _cam(scene, Vector3(46, 60, -90), Vector3(46, 0, -89.9))
	await _wait_s(1.5)
	await _snap("v01_top")
	await _cam(scene, Vector3(30, 6, -90), Vector3(54, 3, -90))
	await _snap("v02_front_from_west")
	await _cam(scene, Vector3(40, 8, -74), Vector3(52, 2, -90))
	await _snap("v03_front_from_south")
	await _cam(scene, Vector3(40, 8, -106), Vector3(52, 2, -90))
	await _snap("v04_front_from_north")
	_hud(scene, true)


func _probe(scene) -> void:
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	for z in [-97.5, -96.5, -95.5, -94.0, -92.0, -90.5, -89.2, -88.0, -86.0, -84.0, -82.5, -81.5, -80.5]:
		var q := PhysicsRayQueryParameters3D.create(Vector3(38.0, 0.8, z), Vector3(53.0, 0.8, z))
		var h := space.intersect_ray(q)
		print("PROBE east z=%.1f first hit x=%s" % [z, "none" if h.is_empty() else "%.2f (%s)" % [h.position.x, str(h.collider.get_path())]])
	for x in [44.0, 46.0, 48.0, 50.0, 51.5]:
		var q2 := PhysicsRayQueryParameters3D.create(Vector3(x, 0.8, -100.0), Vector3(x, 0.8, -78.0))
		var h2 := space.intersect_ray(q2)
		print("PROBE south x=%.1f first hit z=%s" % [x, "none" if h2.is_empty() else "%.2f" % h2.position.z])
		var q3 := PhysicsRayQueryParameters3D.create(Vector3(x, 0.8, -78.0), Vector3(x, 0.8, -100.0))
		var h3 := space.intersect_ray(q3)
		print("PROBE north x=%.1f first hit z=%s" % [x, "none" if h3.is_empty() else "%.2f" % h3.position.z])


func _inside(scene) -> void:
	_hud(scene, false)
	_put_player(scene, 50.0, -89.2)
	await _wait_s(2.0)
	var shots := [
		["i1_in_door", Vector3(50.6, 1.6, -89.2), Vector3(58, 1.2, -89.2)],
		["i2_nw_room", Vector3(53.2, 2.2, -90.0), Vector3(59, 0.8, -93.5)],
		["i3_sw_room", Vector3(53.2, 2.2, -88.4), Vector3(59, 0.8, -85.0)],
		["i4_nw_far", Vector3(63.0, 2.2, -90.0), Vector3(54, 0.8, -94.0)],
		["i5_sw_far", Vector3(63.0, 2.2, -88.4), Vector3(54, 0.8, -84.5)],
	]
	for sh in shots:
		await _cam(scene, sh[1], sh[2])
		await _wait_s(0.6)
		await _snap(sh[0])
	_at_hour(scene, 22.0)
	await _wait_s(2.0)
	await _cam(scene, Vector3(40, 3.0, -86), Vector3(52, 2.0, -88))
	await _snap("i6_night_front")
	_hud(scene, true)


func _state(scene, step: int, quests: Dictionary) -> void:
	scene.core.set_at("story/dinh_thu", {"step": step, "done": false})
	for k in quests:
		scene.core.set_at("quests/story_dinh_thu_%s" % k, quests[k])
	scene.manor.well._refresh()
	scene.manor.book._refresh()


func _props(scene) -> void:
	_hud(scene, false)
	var w = scene.manor.well
	var b = scene.manor.book
	print("PROPS well=", w.centre, " built=", w._built, " book=", b.centre, " built=", b._built)
	var wc: Vector3 = w.centre
	var hc: Vector3 = w.spirit_spot()
	var gc: Vector3 = w.grave_spot()
	_put_player(scene, 43.0, -88.0)
	# day: the well and the yard, nothing of the legend
	scene.enemies.boss_defeated = true
	await _wait_s(1.5)
	await _cam(scene, wc + Vector3(-3.6, 1.6, -1.6), wc + Vector3(0, 0.9, 0))
	await _snap("p01_well_day")
	await _cam(scene, wc + Vector3(-5.5, 2.4, 3.5), Vector3(50.5, 1.2, -88.5))
	await _snap("p02_yard_day")
	# night, the glint and the lamp
	_state(scene, 4, {"4": {"s": "active", "step": 0, "n": 0, "day": 1}})
	_at_hour(scene, 22.0)
	await _wait_s(3.0)
	await _cam(scene, wc + Vector3(-1.4, 1.9, -1.4), wc + Vector3(0, 0.4, 0))
	await _snap("p03_well_glint_night")
	await _cam(scene, Vector3(41, 2.4, -95.5), Vector3(52.5, 1.6, -92.7))
	await _snap("p04_lamp_from_outside")
	_put_player(scene, 52.9, -91.4)
	_at_hour(scene, 10.0)
	await _wait_s(2.0)
	var bc: Vector3 = b.centre
	await _cam(scene, bc + Vector3(1.7, 1.5, 1.4), bc + Vector3(0, 0.85, 0))
	await _snap("p05_book_table")
	# pulling the rope
	_put_player(scene, wc.x - 1.5, wc.z)
	await _wait_s(1.0)
	await _cam(scene, wc + Vector3(-3.0, 1.8, -1.6), wc + Vector3(0, 1.0, 0))
	print("PROMPT ", w.prompt())
	for i in 6:
		w.interact()
		await _wait_s(1.6)
		if scene.story_runner.dialogue != null and scene.story_runner.dialogue.is_playing():
			var d = scene.story_runner.dialogue
			var g := 0
			while d.is_playing() and g < 20:
				g += 1
				d.press()
				await _wait_s(0.3)
				d.press()
				await _wait_s(0.3)
		await _wait_s(0.8)
		print("PROMPT ", w.prompt(), " stage=", w.stage, " pulls=", w.pulls, " jade=", scene.inventory.count("ngoc_gieng"))
		await _snap("p06_pull_%d" % i)
	# spirit and grave
	scene.inventory.remove("ngoc_gieng", 1)
	_at_hour(scene, 21.0)
	_state(scene, 5, {"5": {"s": "done", "step": 2, "n": 0, "day": 1}})
	await _wait_s(2.0)
	await _cam(scene, hc + Vector3(-3.4, 1.6, 0.4), hc + Vector3(0, 1.1, 0))
	await _snap("p07_spirit")
	await _cam(scene, Vector3(40.6, 1.7, -84.0), Vector3(49.0, 1.2, -88.0))
	await _snap("p08_spirit_wide")
	_at_hour(scene, 9.0)
	_state(scene, 7, {"6": {"s": "done", "step": 2, "n": 0, "day": 1}})
	await _wait_s(2.0)
	await _cam(scene, gc + Vector3(-3.0, 1.3, 0.3), gc + Vector3(0, 0.55, 0))
	await _snap("p09_grave")
	await _cam(scene, Vector3(44.0, 1.6, -92.0), Vector3(48.5, 0.8, -87.5))
	await _snap("p10_grave_wide")
	_hud(scene, true)


func _win(scene) -> void:
	_hud(scene, false)
	_put_player(scene, 44.0, -89.0)
	scene.enemies.boss_defeated = true
	await _wait_s(2.0)
	# facade windows: look straight east at each z, from 4 m off the wall
	for z in [-95.0, -92.7, -89.2, -85.7, -83.0]:
		await _cam(scene, Vector3(47.6, 1.6, z), Vector3(52.0, 1.6, z))
		await _snap("w_z%d" % int(-z * 10))
	_hud(scene, true)


# Reads a dialogue to the end, one press per line (the first completes the typing, the second turns the line);
# snaps the lines whose index is in `snap_at`.
func _read(scene, name: String, snap_at: Array) -> void:
	var d = scene.story_runner.dialogue
	if not await _until(func() -> bool: return scene.story_runner.dialogue != null and scene.story_runner.dialogue.is_playing(), 8.0):
		print("STORY no dialogue for ", name)
		return
	d = scene.story_runner.dialogue
	var guard := 0
	var last := -1
	while d.is_playing() and guard < 60:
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


# Plays a cutscene to the end, snapping the shots whose index is in `snap_at` (1.8 s into the shot).
func _film(scene, name: String, snap_at: Array) -> void:
	var r = scene.story_runner
	if not await _until(func() -> bool: return r.cutscene != null and r.cutscene.is_playing(), 10.0):
		print("STORY no cutscene for ", name)
		return
	print("STORY film ", name, " playing")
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


func _state_line(scene, tag: String) -> void:
	print("STORY ", tag, ": story=", scene.core.get_at("story/dinh_thu", {}), " quests=", [scene.core.get_at("quests/story_dinh_thu_%d/s" % [1], ""), scene.core.get_at("quests/story_dinh_thu_2/s", ""), scene.core.get_at("quests/story_dinh_thu_3/s", ""), scene.core.get_at("quests/story_dinh_thu_4/s", ""), scene.core.get_at("quests/story_dinh_thu_5/s", ""), scene.core.get_at("quests/story_dinh_thu_6/s", "")])


func _story(scene) -> void:
	var r = scene.story_runner
	var w = scene.manor.well
	var b = scene.manor.book
	var wc: Vector3 = w.centre
	scene.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	scene.core.set_at("story/cay_gao", {"step": 5, "done": true})
	var coins0: int = scene.inventory.coins
	# ---- step 0: Ba ke (bedtime story)
	_at_hour(scene, 21.0)
	_put_player(scene, 0.0, 16.0)
	await _wait_s(2.0)
	r.kick()
	await _wait_s(1.0)
	_state_line(scene, "started")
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
	_state_line(scene, "after bedtime")
	# ---- step 1: the dare, then the night at the gate
	await _read(scene, "s1_dare", [0, 4])
	_put_player(scene, 43.2, -89.5)
	scene.free_cam = {"pos": Vector3(42.6, 1.9, -90.8), "look": Vector3(52.0, 1.7, -92.85)}
	await _wait_s(4.0)
	await _snap("s1_lamp_from_gate")
	scene.free_cam = {"pos": Vector3(42.0, 2.2, -84.5), "look": Vector3(50.5, 0.5, -84.8)}
	await _wait_s(1.0)
	await _snap("s1_well_glint_from_gate")
	scene.free_cam = {}
	await _read(scene, "s1_seen", [1, 3])
	_state_line(scene, "after the lamp")
	print("STORY boss gate (calm expected): ", scene.manor.boss_allowed())
	# ---- step 2: the family book, by day
	_at_hour(scene, 10.0)
	await _wait_s(2.0)
	var bc: Vector3 = b.centre
	_put_player(scene, bc.x + 0.9, bc.z + 0.9)
	await _wait_s(1.5)
	print("STORY prompt at the book: ", b.prompt())
	scene.free_cam = {"pos": bc + Vector3(1.9, 1.5, 1.6), "look": bc + Vector3(0, 0.85, 0)}
	await _wait_s(1.0)
	await _snap("s2_book_prompt")
	b.interact()
	await _wait_s(1.5)
	await _read(scene, "s2_gia_pha", [0, 1, 2])
	scene.free_cam = {}
	_state_line(scene, "after the book")
	# ---- step 3: the eldest
	var sp: Vector3 = scene.elder.spot()
	_put_player(scene, sp.x - 1.6, sp.z)
	await _wait_s(1.5)
	print("STORY prompt near the elder: ", scene.elder.prompt())
	scene.elder.interact()
	await _wait_s(1.0)
	scene.elder.close_panel()
	await _read(scene, "s3_cu_ke", [0, 2, 4])
	_state_line(scene, "after the elder")
	# ---- step 4: the well
	_put_player(scene, wc.x - 1.5, wc.z)
	await _wait_s(2.0)
	scene.free_cam = {"pos": wc + Vector3(-3.4, 1.8, -1.6), "look": wc + Vector3(0, 1.0, 0)}
	for i in 6:
		var pr: String = w.prompt()
		print("STORY well prompt: ", pr, " jade=", scene.inventory.count("ngoc_gieng"))
		if pr == "" or scene.inventory.count("ngoc_gieng") > 0:
			break
		w.interact()
		await _wait_s(1.4)
		if r.dialogue != null and r.dialogue.is_playing():
			await _read(scene, "s4_well%d" % i, [0])
		await _wait_s(0.9)
		await _snap("s4_pull_%d" % i)
	scene.free_cam = {}
	await _read(scene, "s4_ngoc", [0, 1])
	_state_line(scene, "after the jade")
	await _fight_and_end(scene, coins0)


func _fight_and_end(scene, coins0: int) -> void:
	var r = scene.story_runner
	var w = scene.manor.well
	var sp: Vector3 = scene.elder.spot()
	# ---- step 5: the fight (the boss dies to one big hit; the win event does the rest)
	await _read(scene, "s5_truoc_tran", [0, 1])
	print("STORY boss gate (fight expected): ", scene.manor.boss_allowed(), " defeated=", scene.enemies.boss_defeated)
	_at_hour(scene, 20.0)
	_put_player(scene, 47.0, -89.4)
	await _wait_s(5.0)
	print("STORY boss: ", scene.enemies.boss, " alive=", scene.enemies.boss != null and is_instance_valid(scene.enemies.boss) and scene.enemies.boss.is_alive())
	await _snap("s5_boss_in_yard")
	if scene.enemies.boss != null and is_instance_valid(scene.enemies.boss):
		var b = scene.enemies.boss
		b.take_hit(99999.0, Vector3.ZERO, {})
		scene.combat.enemy_killed.emit(b) # what Combat does after a killing blow (the spawner's bookkeeping)
	await _film(scene, "s5_hon_nguoi_hau", [0, 1, 3, 5, 7])
	_state_line(scene, "after the spirit")
	# ---- step 6: clear her name
	_at_hour(scene, 11.0)
	_put_player(scene, sp.x - 1.6, sp.z)
	await _wait_s(2.0)
	print("STORY bag: jade=", scene.inventory.count("ngoc_gieng"), " book=", scene.inventory.count("gia_pha_cu"))
	scene.elder.interact()
	await _wait_s(1.0)
	scene.elder.close_panel()
	await _wait_s(1.0)
	scene.elder.interact()
	await _wait_s(1.0)
	scene.elder.close_panel()
	await _read(scene, "s6_minh_oan", [1, 2])
	_state_line(scene, "after the elder speaks up")
	# ---- step 7: the grave
	await _film(scene, "s7_dung_mo", [0, 1, 3, 4, 5])
	await _wait_s(2.0)
	_at_hour(scene, 9.0)
	_put_player(scene, 45.5, -89.5)
	await _wait_s(2.0)
	var gc: Vector3 = w.grave_spot()
	scene.free_cam = {"pos": gc + Vector3(-3.6, 1.7, 1.2), "look": gc + Vector3(0.6, 0.6, 0)}
	await _wait_s(1.0)
	await _snap("s7_after_grave")
	scene.free_cam = {}
	var done: bool = bool(scene.core.get_at("story/dinh_thu/done", false))
	print("STORY done=", done, " coins +", scene.inventory.coins - coins0, " pages=", scene.core.get_at("profile/pages/dinh_than", 0), " stamps=", scene.core.get_at("season/stamps", 0), " unlocks=", scene.core.get_at("profile/unlocks", []))
	print("STORY CHECK ", "PASS" if done and scene.inventory.coins - coins0 == 40 else "FAIL")


# Jumps to the fight: the first four steps written into the state like a save would have them.
func _finale(scene) -> void:
	scene.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	scene.core.set_at("story/cay_gao", {"step": 5, "done": true})
	for i in range(1, 5):
		scene.core.set_at("quests/story_dinh_thu_%d" % i, {"s": "done", "step": 9, "n": 0, "day": 1})
	scene.core.set_at("quests/story_dinh_thu_5", {"s": "active", "step": 0, "n": 0, "day": 1})
	scene.core.set_at("story/dinh_thu", {"step": 5, "done": false})
	scene.inventory.add("ngoc_gieng", 1)
	scene.inventory.add("gia_pha_cu", 1)
	scene.enemies.boss_defeated = true # freed before: the legend's fight brings it back
	scene.story_runner._hooked["dinh_thu|5|on_start"] = true
	var coins0: int = scene.inventory.coins
	await _fight_and_end(scene, coins0)


# Lists the lights that are on near the yard after the boss is freed (why is the meeting red?).
func _lights(scene) -> void:
	scene.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	scene.core.set_at("story/cay_gao", {"step": 5, "done": true})
	for i in range(1, 5):
		scene.core.set_at("quests/story_dinh_thu_%d" % i, {"s": "done", "step": 9, "n": 0, "day": 1})
	scene.core.set_at("quests/story_dinh_thu_5", {"s": "active", "step": 0, "n": 0, "day": 1})
	scene.core.set_at("story/dinh_thu", {"step": 5, "done": false})
	scene.movement_locked = true # nothing of the story plays over this
	scene.enemies.boss_defeated = true
	_at_hour(scene, 20.0)
	_put_player(scene, 47.0, -89.4)
	await _wait_s(5.0)
	var boss = scene.enemies.boss
	print("LIGHTS boss=", boss)
	for n in root.find_children("*", "CharacterBody3D", true, false):
		if n.get("kind") != null and str(n.get("kind")) == "boss":
			print("LIGHTS before: a boss ", n.get_instance_id(), " at ", n.global_position, " alive=", n.is_alive(), " is_scene_boss=", n == boss)
	boss.take_hit(99999.0, Vector3.ZERO, {})
	scene.combat.enemy_killed.emit(boss)
	await _wait_s(0.5)
	for n in root.find_children("*", "CharacterBody3D", true, false):
		if n.get("kind") != null and str(n.get("kind")) == "boss":
			print("LIGHTS +0.5s: a boss ", n.get_instance_id(), " at ", n.global_position, " alive=", n.is_alive(), " is_scene_boss=", n == boss, " defeated=", scene.enemies.boss_defeated)
	await _wait_s(3.0)
	for n in root.find_children("*", "CharacterBody3D", true, false):
		if n.get("kind") != null and str(n.get("kind")) == "boss":
			print("LIGHTS +3.5s: a boss ", n.get_instance_id(), " at ", n.global_position, " alive=", n.is_alive(), " is_scene_boss=", n == boss, " defeated=", scene.enemies.boss_defeated, " enemies.boss=", scene.enemies.boss)
	for l in root.find_children("*", "Light3D", true, false):
		var l3 := l as Light3D
		if l3.is_visible_in_tree() and l3.light_energy > 0.0 and l3.global_position.distance_to(Vector3(47, 1.5, -89)) < 16.0 and not (l3 is DirectionalLight3D):
			print("LIGHTS ", l3.get_path(), " color=", l3.light_color, " energy=", l3.light_energy, " at ", l3.global_position)
	print("LIGHTS boss visible=", boss.visible, " state=", boss.state)

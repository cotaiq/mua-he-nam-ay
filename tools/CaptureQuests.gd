extends "res://tools/CaptureWorld.gd"
# Plan 3 Q6, checked on screen and by a scripted play: the intro chain nm_1..nm_4
# (told through quest_tracker.notify, a real notice-board job finished through
# VillageJobs), the five station quests, the rubbish bags along the stream
# (real F pick-ups), the post office's letter to the city market. Prints QUEST
# lines and saves PNGs to artifacts/quests/.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureQuests.gd -- --fresh [--nocap]


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _snap(scene, name: String, cam_pos: Vector3, look: Vector3) -> void:
	scene.free_cam = _safe_cam(scene, cam_pos, look)
	await _frames(4)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var dir := DirAccess.open("res://artifacts")
	if dir != null and not dir.dir_exists("quests"):
		dir.make_dir("quests")
	var path := ProjectSettings.globalize_path("res://artifacts/quests/%s.png" % name)
	print("CAPTURED ", path, " ok=", image.save_png(path) == OK)


func _state(scene, id: String) -> String:
	var q = scene.core.get_at("quests/" + id, {})
	return "%s@%d" % [str(q.get("s", "-")), int(q.get("step", 0))] if q is Dictionary and not q.is_empty() else "-"


func _states(scene, ids: Array) -> String:
	var out := []
	for id in ids:
		out.append("%s=%s" % [id, _state(scene, str(id))])
	return " ".join(out)


func _tp(scene, p: Vector3, wait := 1.2) -> void:
	scene.player.position = Vector3(p.x, scene._ground_height(p.x, p.z) + 1.0, p.z)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _wait_s(wait)


func _notify(scene, e: Dictionary) -> void:
	scene.quest_tracker.notify(e)
	await scene.quest_tracker.flush()


func _run() -> void:
	var nocap := "--nocap" in OS.get_cmdline_user_args()
	var t_start := Time.get_ticks_msec()
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	await _wait_s(5.0)
	var svc = scene.service
	var vj = scene.village_jobs
	var gv = scene.givers
	if "--sign" in OS.get_cmdline_user_args():
		var sa2 = gv.sign_ats.get("truong_thon")
		var ep2: Vector3 = gv.pos_of("truong_thon")
		print("SIGN at ", sa2)
		await _tp(scene, ep2 + Vector3(0.0, 0.0, 6.0), 2.0)
		var views := {"front4": Vector3(0.0, 0.0, 4.0), "front8": Vector3(0.5, 0.0, 8.0), "east": Vector3(4.5, 0.0, 6.0), "west": Vector3(-4.5, 0.0, 6.0), "road": Vector3(9.0, 0.0, 12.0)}
		for k in views:
			var cpos: Vector3 = Vector3(sa2.x, 0.0, ep2.z) + views[k]
			await _snap(scene, "sign_" + k, Vector3(cpos.x, scene._ground_height(cpos.x, cpos.z) + 1.7, cpos.z), sa2)
		quit(0)
		return
	if "--litter" in OS.get_cmdline_user_args():
		# only the rubbish: each bag from the side and from above, and the stream between them
		var lit0 = scene.litter
		var i := 0
		for b in lit0.bags:
			i += 1
			print("LITTER bag ", i, " at ", b.pos, " water=", scene.valley_dressing.is_water(b.pos.x, b.pos.z))
			await _tp(scene, b.pos + Vector3(1.4, 0.0, 0.0), 2.5)
			await _snap(scene, "bag_%d_close" % i, b.pos + Vector3(2.4, 1.4, 2.2), b.pos + Vector3(0, 0.3, 0))
			await _snap(scene, "bag_%d_wide" % i, b.pos + Vector3(-9.0, 6.0, 9.0), b.pos + Vector3(0, 0.0, 0))
		quit(0)
		return
	var intro := ["nm_1", "nm_2", "nm_3", "nm_4"]
	var stations := ["ca_bat_moc_tui", "ty_cho_lac", "kl_nhat_rac", "bd_thu_len_pho", "nvh_treo_co"]
	print("QUEST start: ", _states(scene, intro), " jobs=", vj.jobs.size(), " day=", svc.day())
	for j in vj.jobs:
		print("QUEST posting: ", j.qid, " ", j.template, " giver=", j.giver, " state=", j.state, " xu=", j.xu, " xp=", j.xp)
	print("QUEST hud line: '", scene.get_node("HUD").quest_hud.line_text(), "'")
	var coins0: int = scene.inventory.coins
	var xp0: int = scene.stats.xp
	# nm_1: Mẹ, then ông trưởng thôn
	await _notify(scene, {"type": "talk", "target": "me"})
	await _notify(scene, {"type": "talk", "target": "truong_thon"})
	print("QUEST after Me + elder: ", _states(scene, intro), " coins+", scene.inventory.coins - coins0)
	# nm_2: walk to the board (go_to by the tracker), read it (E), take a job
	var bp: Vector3 = gv.pos_of("bang_tin")
	await _tp(scene, bp + Vector3(-1.5, 0.0, 0.0), 1.6)
	print("QUEST at the board: ", _states(scene, intro))
	scene.quest_tracker._goto_t = 1.0
	await _wait_s(1.0)
	print("QUEST board prompt='", gv.prompt(), "' interact=", gv.interact(), " panel=", gv.panel != null)
	await _wait_s(0.6)
	if not nocap:
		var hud_layers: Array = scene.find_children("", "CanvasLayer", true, false)
		await _snap(scene, "board_panel", bp + Vector3(-4.6, 2.0, 2.2), bp + Vector3(0, 1.5, 0))
		# the window itself, HUD included
		await RenderingServer.frame_post_draw
		var full := root.get_texture().get_image()
		full.save_png(ProjectSettings.globalize_path("res://artifacts/quests/board_panel_hud.png"))
	print("QUEST board offers: ", gv.offers_for("bang_tin"), " sheets visible=", gv._sheets.filter(func(s): return s.visible).size())
	var first: Dictionary = vj.jobs[0]
	await gv.accept(str(first.qid))
	await _wait_s(0.3)
	print("QUEST after taking ", first.qid, ": ", _states(scene, intro + [str(first.qid)]), " job.state=", first.state, " thu=", scene.inventory.count("thu"), " board used=", svc.state.get_at("daily/counters/board", 0))
	gv.close_panel()
	# finish it the way the world does (bag jobs: the items, then VillageJobs.interact / _finish)
	var need: Dictionary = preload("res://game/life/village/JobRules.gd").needs(first)
	if not need.is_empty() and str(first.template) != "mang_thu":
		scene.give_item(str(need.item), int(need.n), false)
	if str(first.template) in ["dat_trau", "tim_ga"]:
		vj._finish(first, "Cảm ơn cháu!")
	elif str(first.template) == "mang_thu":
		vj.interact(str(first.params.to))
	else:
		vj.interact(str(first.giver))
	await _wait_s(0.4)
	print("QUEST job done: ", _states(scene, intro + [str(first.qid)]), " coins+", scene.inventory.coins - coins0, " xp+", scene.stats.xp - xp0, " toast='", scene.toast_label.text.replace("\n", " / "), "'")
	# nm_3: tell the elder; nm_4: the police and the vet
	await _notify(scene, {"type": "talk", "target": "truong_thon"})
	var c1: int = scene.inventory.coins
	var x1: int = scene.stats.xp
	await _notify(scene, {"type": "talk", "target": "cong_an"})
	await _notify(scene, {"type": "talk", "target": "thu_y"})
	print("QUEST intro end: ", _states(scene, intro), " nm_4 paid coins+", scene.inventory.coins - c1, " xp+", scene.stats.xp - x1, " toast='", scene.toast_label.text.replace("\n", " / "), "'")
	# the stations
	for id in stations:
		var r: Dictionary = await svc.request("quest_accept", {"id": id})
		print("QUEST accept ", id, ": ok=", r.ok, " ", r.get("error", ""))
	print("QUEST stations: ", _states(scene, stations), " thu=", scene.inventory.count("thu"))
	# ca_bat_moc_tui / nvh_treo_co / ty_cho_lac
	await _notify(scene, {"type": "subdue", "kind": "thief"})
	await _notify(scene, {"type": "talk", "target": "cong_an"})
	await _notify(scene, {"type": "talk", "target": "truong_thon"})
	await _notify(scene, {"type": "talk", "target": "nha_van_hoa"})
	var lp: Vector3 = preload("res://game/Places.gd").point("cho_lac")
	await _tp(scene, lp, 1.2)
	scene.quest_tracker._goto_t = 1.0
	await _wait_s(0.8)
	await _notify(scene, {"type": "talk", "target": "thu_y"})
	if not nocap:
		await _snap(scene, "cho_lac", lp + Vector3(6.0, 3.0, 6.0), lp + Vector3(0, 0.8, 0))
	print("QUEST police/vet/hall: ", _states(scene, ["ca_bat_moc_tui", "ty_cho_lac", "nvh_treo_co"]))
	# the rubbish: real bags, real F
	var lit = scene.litter
	print("QUEST litter bags=", lit.bags.size())
	for b in lit.bags:
		print("QUEST bag at ", b.pos, " water=", scene.valley_dressing.is_water(b.pos.x, b.pos.z), " near_water=", scene.valley_dressing.water_near(b.pos.x, b.pos.z, 4.0))
	var shown := 0
	for b in lit.bags:
		await _tp(scene, b.pos + Vector3(0.9, 0.0, 0.0), 0.8)
		var prompt: String = scene._prompt()
		if shown < 2 and not nocap:
			shown += 1
			await _snap(scene, "litter_%d" % shown, b.pos + Vector3(2.2, 1.5, 2.0), b.pos + Vector3(0, 0.3, 0))
		scene._pickup()
		await _wait_s(0.3)
		print("QUEST F at bag: prompt='", prompt, "' rac=", scene.inventory.count("rac"), " collect step: ", _state(scene, "kl_nhat_rac"))
	scene.quest_tracker._collect_dirty = true
	scene.quest_tracker._collect_cd = 0.0
	await _wait_s(1.0)
	print("QUEST after 5 bags: ", _state(scene, "kl_nhat_rac"), " compass=", scene.get_node("HUD").quest_hud.compass_state())
	if not nocap and lit.bags.size() >= 3:
		var mid: Dictionary = lit.bags[2]
		await _snap(scene, "stream_wide", mid.pos + Vector3(-12.0, 7.0, 10.0), mid.pos + Vector3(4.0, 0.0, -6.0))
	var kp: Vector3 = gv.pos_of("kiem_lam")
	await _tp(scene, kp + Vector3(0.0, 0.0, 2.0), 0.8)
	print("QUEST at the ranger: prompt='", gv.prompt(), "' interact=", gv.interact())
	await _wait_s(0.8)
	gv.close_panel()
	print("QUEST rubbish delivered: ", _state(scene, "kl_nhat_rac"), " rac=", scene.inventory.count("rac"), " bags left=", lit.bags_left())
	# the letter to the city market
	var cp: Vector3 = gv.pos_of("cho_tp")
	print("QUEST cho_tp at ", cp, " npc built=", gv._npcs.has("cho_tp"))
	await _tp(scene, cp + Vector3(0.0, 0.0, 1.8), 6.0)
	print("QUEST at the market: prompt='", gv.prompt(), "' thu=", scene.inventory.count("thu"), " interact=", gv.interact())
	await _wait_s(0.6)
	if not nocap:
		await _snap(scene, "cho_tp", cp + Vector3(1.6, 1.8, 3.2), cp + Vector3(0, 1.3, 0))
	gv.close_panel()
	print("QUEST letter: ", _state(scene, "bd_thu_len_pho"), " thu=", scene.inventory.count("thu"))
	print("QUEST final: ", _states(scene, intro + stations), " coins+", scene.inventory.coins - coins0, " xp+", scene.stats.xp - xp0)
	# the elder's door sign
	if not nocap:
		var ep: Vector3 = gv.pos_of("truong_thon")
		var e = gv.entry("truong_thon")
		var sa = gv.sign_ats.get("truong_thon")
		print("QUEST elder sign at ", sa)
		if sa != null:
			await _tp(scene, ep + Vector3(0.0, 0.0, 5.0), 1.0)
			await _snap(scene, "elder_sign", sa + Vector3(0.0, -0.3, 5.5), sa)
			await _snap(scene, "elder_sign_east", sa + Vector3(5.5, 0.2, 4.5), sa)
			await _snap(scene, "elder_sign_west", sa + Vector3(-5.5, 0.2, 4.5), sa)
			await _snap(scene, "elder_sign_far", sa + Vector3(2.0, -0.5, 11.0), sa)
	print("QUEST done in %.0f s" % ((Time.get_ticks_msec() - t_start) / 1000.0))
	quit(0)

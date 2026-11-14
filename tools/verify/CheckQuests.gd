extends RefCounted

# Quest, story, bike-recovery and midnight-rollover checks
# (split out of VerifyGame.gd). `v` = the verifier tree.


# Plan 3, Q6: the quests as content. On a clean book (the real one is put back at
# the end): the intro nm_1..nm_4 told through quest_tracker.notify with a real
# notice-board job in the middle (taken at the board, finished through
# VillageJobs, paid once), the five station quests, the rubbish bags on the
# stream bank (real F), the letter to the city market, a new day's postings.
static func run_quests(v, scene) -> void:
	var svc = scene.service
	var qt = scene.quest_tracker
	var vj = scene.village_jobs
	var gv = scene.givers
	var saved: Dictionary = (scene.core.get_at("quests", {}) as Dictionary).duplicate(true)
	var saved_board: int = int(scene.core.get_at("daily/counters/board", 0))
	var saved_pin = scene.core.get_at("profile/flags/pinned_quest", "")
	var st = scene.stats
	scene.combat.invulnerable_until = 1e9
	scene.core.set_at("quests", {})
	scene.core.set_at("profile/flags/pinned_quest", "")
	scene.core.set_at("daily/counters/board", 0)
	await vj._post_board()
	vj._sync(true)
	await svc.request("quest_auto")
	var step := func(id: String) -> String:
		var q = scene.core.get_at("quests/" + id, {})
		return "%s@%d" % [str(q.get("s", "-")), int(q.get("step", 0))] if q is Dictionary and not q.is_empty() else "-"
	v._check(vj.jobs.size() == 3 and gv.offers_for("bang_tin").size() == 3, "Quests: the board posts three sheets (%d jobs, %d offers)" % [vj.jobs.size(), gv.offers_for("bang_tin").size()])
	v._check(str(step.call("nm_1")).begins_with("active") and step.call("nm_2") == "-", "Quests: a new book starts with nm_1 only (%s)" % step.call("nm_1"))
	var coins0: int = scene.inventory.coins
	var xp0: int = v._total_xp(st)
	# nm_1
	qt.notify({"type": "talk", "target": "me"})
	await qt.flush()
	qt.notify({"type": "talk", "target": "truong_thon"})
	await qt.flush()
	v._check(str(step.call("nm_1")).begins_with("done") and str(step.call("nm_2")).begins_with("active") and scene.inventory.coins - coins0 == 5, "Quests: nm_1 done (+5 xu), nm_2 begins (%s %s)" % [step.call("nm_1"), step.call("nm_2")])
	# nm_2: at the board, read it, take the first sheet
	var bp: Vector3 = gv.pos_of("bang_tin")
	await v._place(scene, bp + Vector3(-1.5, 0.0, 0.0))
	qt._goto_t = 1.0
	await v._frames(20)
	await qt.flush()
	v._check(int(scene.core.get_at("quests/nm_2/step", 0)) == 1, "Quests: walking up to the board moves nm_2 on")
	v._check(gv.prompt() == "E · Xem bảng tin" and gv.interact(), "Quests: E at the board opens it")
	await qt.flush()
	var first: Dictionary = vj.jobs[0]
	await gv.accept(str(first.qid))
	gv.close_panel()
	await v._frames(3) # VillageJobs follows the book on the next idle frame
	v._check(str(first.state) == "active" and str(step.call("nm_2")).begins_with("done") and str(step.call("nm_3")).begins_with("active"), "Quests: taking a sheet finishes nm_2 and begins nm_3 (%s %s)" % [step.call("nm_2"), step.call("nm_3")])
	# the job, finished through VillageJobs; paid once
	var need: Dictionary = preload("res://game/life/village/JobRules.gd").needs(first)
	if not need.is_empty() and str(first.template) != "mang_thu":
		scene.give_item(str(need.item), int(need.n), false)
	var pay_coins: int = scene.inventory.coins
	var pay_xp: int = v._total_xp(st)
	if str(first.template) in ["dat_trau", "tim_ga"]:
		vj._finish(first, "Cảm ơn cháu!")
	elif str(first.template) == "mang_thu":
		vj.interact(str(first.params.to))
	else:
		vj.interact(str(first.giver))
	v._check(str(first.state) == "done" and str(step.call(str(first.qid))).begins_with("done"), "Quests: the sheet's job is done in the book and in the world")
	v._check(scene.inventory.coins - pay_coins == int(first.xu) and v._total_xp(st) - pay_xp == int(first.xp), "Quests: it paid %d xu and %d KN, once (+%d xu, +%d KN)" % [int(first.xu), int(first.xp), scene.inventory.coins - pay_coins, v._total_xp(st) - pay_xp])
	v._check(str(step.call("nm_3")) == "active@1", "Quests: nm_3 is on its last step (%s)" % step.call("nm_3"))
	qt.notify({"type": "talk", "target": "truong_thon"})
	await qt.flush()
	var c4: int = scene.inventory.coins
	var x4: int = v._total_xp(st)
	qt.notify({"type": "talk", "target": "cong_an"})
	await qt.flush()
	qt.notify({"type": "talk", "target": "thu_y"})
	await qt.flush()
	v._check(str(step.call("nm_4")).begins_with("done") and scene.inventory.coins - c4 == 30 and v._total_xp(st) - x4 == 60, "Quests: nm_4 pays 30 xu and 60 KN (%s, +%d xu, +%d KN)" % [step.call("nm_4"), scene.inventory.coins - c4, v._total_xp(st) - x4])
	# the stations
	for id in ["ca_bat_moc_tui", "ty_cho_lac", "kl_nhat_rac", "bd_thu_len_pho", "nvh_treo_co"]:
		var r: Dictionary = await svc.request("quest_accept", {"id": id})
		v._check(r.ok, "Quests: %s can be taken after the intro (%s)" % [id, str(r.get("error", ""))])
	v._check(scene.inventory.count("thu") == 1, "Quests: the post office handed over the letter")
	qt.notify({"type": "subdue", "kind": "thief"})
	await qt.flush()
	qt.notify({"type": "talk", "target": "cong_an"})
	await qt.flush()
	v._check(str(step.call("ca_bat_moc_tui")).begins_with("done"), "Quests: one thief and a word with the police finish ca_bat_moc_tui")
	var lp: Vector3 = preload("res://game/Places.gd").point("cho_lac")
	await v._place(scene, lp)
	qt._goto_t = 1.0
	await v._frames(20)
	await qt.flush()
	qt.notify({"type": "talk", "target": "thu_y"})
	await qt.flush()
	v._check(str(step.call("ty_cho_lac")).begins_with("done"), "Quests: the lost dog's field, then the vet, finish ty_cho_lac")
	qt.notify({"type": "talk", "target": "truong_thon"})
	await qt.flush()
	qt.notify({"type": "talk", "target": "nha_van_hoa"})
	await qt.flush()
	v._check(str(step.call("nvh_treo_co")).begins_with("done"), "Quests: the elder and the hall finish nvh_treo_co")
	# the rubbish bags: five, on dry ground beside the water, picked up with the real F
	var lit = scene.litter
	v._check(lit != null and lit.bags.size() == 5, "Quests: five rubbish bags lie along the stream (%d)" % (lit.bags.size() if lit != null else -1))
	var beside := true
	for b in lit.bags:
		beside = beside and not scene.valley_dressing.is_water(b.pos.x, b.pos.z) and scene.valley_dressing.water_near(b.pos.x, b.pos.z, 4.0)
	v._check(beside, "Quests: every bag is on dry ground within 4 m of the water")
	for b in lit.bags:
		await v._place(scene, b.pos + Vector3(0.9, 0.0, 0.0))
		v._check(scene._prompt() == "F · Nhặt túi rác", "Quests: the prompt beside a bag (%s)" % scene._prompt())
		scene._pickup()
	qt._collect_dirty = true
	qt._collect_cd = 0.0
	await v._frames(40)
	await qt.flush()
	v._check(scene.inventory.count("rac") == 5 and str(step.call("kl_nhat_rac")) == "active@1" and lit.bags_left() == 0, "Quests: five bags picked, the ranger is next (%d rac, %s)" % [scene.inventory.count("rac"), step.call("kl_nhat_rac")])
	qt.notify({"type": "talk", "target": "kiem_lam"})
	await qt.flush()
	v._check(str(step.call("kl_nhat_rac")).begins_with("done") and scene.inventory.count("rac") == 0, "Quests: the ranger takes the five bags")
	# the letter to the market: the giver stands in the city
	var cp: Vector3 = gv.pos_of("cho_tp")
	v._check(is_finite(cp.x) and absf(cp.x + 3.7) < 0.5 and absf(cp.z + 959.3) < 0.5 and gv._npcs.has("cho_tp"), "Quests: the city market giver stands at the market (%s)" % [cp])
	# E at the seller, among the stalls: the giver wins over the city vendors (plan 3 final I3)
	await v._place(scene, cp + Vector3(0.0, 0.0, 1.0))
	await v._frames(6)
	var seller_prompt: String = scene._prompt()
	v._check(seller_prompt.begins_with("E · Nói chuyện"), "Quests: at the market seller E talks to her, not to a stall (%s)" % seller_prompt)
	scene._interact()
	await v._frames(4)
	await qt.flush()
	v._check(str(step.call("bd_thu_len_pho")).begins_with("done") and scene.inventory.count("thu") == 0, "Quests: the letter is handed in at the market")
	# a new day: the sheets change and the cap is back
	var real_today: Callable = scene.service.today
	scene.service.today = func() -> int: return int(real_today.call()) + 1
	vj._new_day(vj._today(), true)
	await v._frames(2)
	var fresh: Array = vj.jobs.map(func(j): return str(j.qid))
	v._check(fresh.size() == 3 and not fresh.has(str(first.qid)) and int(scene.core.get_at("daily/counters/board", 0)) == 0, "Quests: the next day has three new sheets and a fresh cap (%s)" % [fresh])
	scene.service.today = real_today
	# the real book back
	scene.core.set_at("quests", saved)
	scene.core.set_at("daily/counters/board", saved_board)
	scene.core.set_at("profile/flags/pinned_quest", saved_pin)
	scene.inventory.remove("rac", scene.inventory.count("rac"))
	scene.inventory.remove("thu", scene.inventory.count("thu"))
	await vj._post_board()
	vj._sync(true)
	scene.quest_tracker.refresh_defs()
	if scene.get_node("HUD").quest_hud != null:
		scene.get_node("HUD").quest_hud.refresh(true)


static func run_story(v, scene) -> void:
	var DataStore = preload("res://game/core/DataStore.gd")
	var StoryRules = preload("res://game/core/StoryRules.gd")
	var Opening = preload("res://game/story/Opening.gd")
	# the opening's words load from data (the opening itself is skipped under --script)
	var op: Dictionary = DataStore.table("opening")
	v._check(Opening.lines().size() >= 3 and op.get("create") is Dictionary and str(op.create.get("start", "")) != "", "Story: the opening's lines and the character creation words load")
	v._check(not Opening.wanted("", PackedStringArray(["--fresh"])) and Opening.wanted("", PackedStringArray(["--fresh", "--opening"])), "Story: a --fresh run skips the opening unless --opening is given")
	# the three legends are valid data, in chapter order
	var all: Dictionary = StoryRules.stories(false)
	for id in ["cay_gao", "dinh_thu", "soi_dau_dan"]:
		v._check(all.has(id), "Story: %s is loaded" % id)
		if all.has(id):
			var bad: Array = StoryRules.validate(all[id])
			v._check(bad.is_empty(), "Story: %s validates (%s)" % [id, str(bad)])
	var bad_data := DataStore.problems().filter(func(m): return str(m).contains("stories") or str(m).contains("story_"))
	v._check(bad_data.is_empty(), "Story: the data check finds no story problem (%s)" % str(bad_data))
	# after the intro (nm_4) the first legend is available, and only that one
	var none := {}
	var after_intro := {"nm_4": {"s": "done", "step": 2, "n": 0, "day": 1}}
	v._check(StoryRules.available(all, none, after_intro).has("cay_gao"), "Story: cay_gao is available once nm_4 is done")
	v._check(not StoryRules.available(all, none, {}).has("cay_gao"), "Story: nothing before the intro is over")
	var next: Array = StoryRules.available(all, {"cay_gao": {"step": 5, "done": true}}, after_intro)
	v._check(next.has("dinh_thu") and not next.has("soi_dau_dan"), "Story: after cay_gao only dinh_thu follows; the wolf story waits for it (%s)" % str(next))
	# Bà in the house, the three friends in the village, the runner on the scene
	v._check(scene.story_runner != null, "Story: the story runner is on the scene")
	v._check(scene.home != null and scene.home.grandma != null and is_instance_valid(scene.home.grandma), "Story: Bà nội is in the house")
	v._check(scene.friends != null and scene.friends.kids.size() == 3 and not scene.friends.kid("ti").is_empty() and not scene.friends.kid("hoa").is_empty() and not scene.friends.kid("teo").is_empty(), "Story: Cu Tí, Cái Hoa and Thằng Tèo exist")


# Plan 3 Q7: the bicycle can never be lost. 500 m from home + a new day = it is back in
# the yard (Mẹ's toast); bike_recall costs 10 xu (5 xu: refused); the board at the bus
# stop calls it home (E), and ông trưởng thôn's hint names a place without numbers.
static func run_bike_recovery(v, scene) -> void: # coroutine
	var b = scene.bike
	v._check(b != null and scene.bike_recall != null, "Bike recovery: the bike and the bus-stop board exist")
	if b == null or scene.bike_recall == null:
		return
	var coins0: int = scene.inventory.coins
	var home: Vector3 = scene.home.bike_point()
	var yaw: float = scene.home.bike_yaw()
	scene.player.global_position = home + Vector3(2.0, 0.6, 3.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	b.bring_home()
	v._check(not b.lost(), "Bike recovery: a bike in the yard is not lost")
	var far := Vector3(home.x + 500.0, 0.0, home.z)
	far.y = scene._ground_height(far.x, far.z)
	b.place(far, 1.0)
	v._check(b.lost(), "Bike recovery: 500 m from home is lost (%s)" % b.global_position)
	var hint: String = b.where_hint()
	var digits := RegEx.create_from_string("[0-9]")
	v._check(hint != "" and digits.search(hint) == null, "Bike recovery: the hint names a place, no numbers ('%s')" % hint)
	v._check(str(scene.elder.hint_state().get("bike_hint", "")) == hint, "Bike recovery: ông trưởng thôn is given the same hint")
	scene.toast_queue.clear()
	scene._bike_new_day() # the morning recovery alone: the global new_day would also roll the village jobs and the story
	await v._frames(4)
	var d := Vector2(b.global_position.x - home.x, b.global_position.z - home.z).length()
	v._check(d < 0.5 and b.state == 0, "Bike recovery: the next morning the bike is in the yard (%.1f m from its spot)" % d)
	v._check(not b.lost(), "Bike recovery: and no longer lost")
	var told: bool = "công an" in scene.toast_label.text
	for t in scene.toast_queue:
		told = told or "công an" in str(t)
	v._check(told, "Bike recovery: Mẹ tells about the police (%s)" % scene.toast_label.text)
	# a ridden bike is left alone
	b.place(far, 1.0)
	b.state = 2 # RIDING
	var brought: bool = b.on_new_day()
	v._check(not brought and b.global_position.distance_to(far) < 1.0, "Bike recovery: a bike being ridden is not taken away")
	b.state = 0
	# the child standing beside a bike that is far from home keeps it (plan 3 final I1)
	b.place(far, 1.0)
	scene.player.global_position = far + Vector3(3.0, 0.6, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(3)
	scene._bike_new_day()
	v._check(b.global_position.distance_to(far) < 1.0 and b.lost(), "Bike recovery: the morning does not take a bike from beside the player (%s)" % b.global_position)
	scene.player.global_position = home + Vector3(2.0, 0.6, 3.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await v._frames(3)
	# the action
	scene.inventory.coins = 5
	var r: Dictionary = await scene.service.request("bike_recall")
	v._check(not bool(r.ok) and str(r.error) == "cannot_afford" and scene.inventory.coins == 5, "Bike recovery: 5 xu is not enough (%s, %d xu)" % [str(r.get("error", "")), scene.inventory.coins])
	scene.inventory.coins = 20
	r = await scene.service.request("bike_recall")
	v._check(bool(r.ok) and scene.inventory.coins == 10, "Bike recovery: 20 xu pays 10 (%d left)" % scene.inventory.coins)
	# the board at the bus stop
	var spot: Vector3 = scene.bike_recall.spot()
	v._check(spot != Vector3.INF, "Bike recovery: the board stands by the village bus stop (%s)" % spot)
	if spot != Vector3.INF:
		b.place(far, 1.0)
		scene.player.global_position = spot + Vector3(0.0, 0.6, 0.0)
		scene.player.velocity = Vector3.ZERO
		scene.notify_teleport()
		scene.inventory.coins = 20
		await v._frames(6)
		v._check(scene._prompt() == "E · Gọi xe đạp về (10 xu)", "Bike recovery: the board's prompt with the bike far away (%s)" % scene._prompt())
		scene._interact()
		await v._frames(6)
		var d2 := Vector2(b.global_position.x - home.x, b.global_position.z - home.z).length()
		v._check(d2 < 0.5 and scene.inventory.coins == 10, "Bike recovery: E at the board brings it home for 10 xu (%.1f m, %d xu)" % [d2, scene.inventory.coins])
		await v._frames(6)
		v._check(not scene._prompt().begins_with("E · Gọi xe đạp"), "Bike recovery: no prompt once the bike is home (%s)" % scene._prompt())
	b.bring_home()
	scene.inventory.coins = coins0
	scene.player.global_position = home + Vector3(2.0, 0.6, 3.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()


# Final fix M-midnight / M5: the in-play day rollover toasts, lets a led
# buffalo walk home (no jump) and takes back the letter; a save from an
# earlier day loads without a stale letter.
static func run_midnight(v, scene) -> void:
	var vj = scene.village_jobs
	var b: Node3D = scene.buffalo
	var ids: Array = vj.villager_ids()
	scene.combat.invulnerable_until = 1e9
	var trau: Dictionary = scene.jobs_force("dat_trau", str(ids[1]))
	vj.interact(str(ids[1]))
	var thu_job: Dictionary = scene.jobs_force("mang_thu", str(ids[0]))
	vj.interact(str(ids[0]))
	v._check(trau.state == "active" and thu_job.state == "active" and scene.inventory.has("thu"), "A dat_trau and a mang_thu job are active, the letter in the bag")
	await v._place(scene, b.position + Vector3(1.6, 0.0, 0.0))
	await v._frames(10)
	# lead it a few metres off its grazing loop first
	var p0: Vector3 = scene.player.position
	await v._walk(scene, [p0 + Vector3(0.0, 0.0, 4.0), p0 + Vector3(-4.0, 0.0, 6.0)], 600)
	await v._frames(60)
	var led: bool = vj.buffalo_following
	var at: Vector3 = b.position
	print("DIAG buffalo before: blocked %.2f loop_d %.2f jobs %s" % [float(vj._blocked.get(b, 0.0)), b.position.distance_to(vj.buffalo_loop_pos()), vj.jobs.map(func(j): return str(j.get("template", "")) + ":" + str(j.get("state", "")))])
	# the rollover, as the game's new_day runs it: the service's day moves on, the board posts anew
	var real_today: Callable = scene.service.today
	scene.service.today = func() -> int: return int(real_today.call()) + 1
	vj._new_day(vj._today(), true)
	await v._frames(1)
	scene.service.today = real_today
	await vj._post_board() # today's sheets again (the rollover cleared them as yesterday's)
	vj._sync(true)
	print("DIAG midnight: led=%s following=%s returning=%s held=%s moved=%.2f" % [led, vj.buffalo_following, vj.buffalo_returning, vj.buffalo_held, b.position.distance_to(at)])
	v._check(led and not vj.buffalo_following and vj.buffalo_returning and b.position.distance_to(at) < 0.5, "At midnight the led buffalo stops and starts walking home, no jump")
	v._check(scene.toast_label.text == vj.NEW_DAY_TOAST or vj.NEW_DAY_TOAST in scene.toast_queue, "The rollover toasts \"%s\" (%s)" % [vj.NEW_DAY_TOAST, scene.toast_label.text])
	v._check(not scene.inventory.has("thu"), "The rollover takes back yesterday's letter")
	await v._place(scene, Vector3(-20.0, 0.0, 20.0))
	for i in 900:
		await v.physics_frame
		if not vj.buffalo_held:
			break
	v._check(not vj.buffalo_held, "After the rollover the buffalo walks back onto its grazing loop")
	# a save carrying a letter, loaded on a later day
	scene.jobs_force("mang_thu", str(ids[0]))
	vj.interact(str(ids[0]))
	v._check(scene.inventory.has("thu"), "A new letter is in the bag")
	scene.service.today = func() -> int: return int(real_today.call()) + 1 # loaded on a later day: no posting of that day yet
	vj.from_dict({})
	scene.service.today = real_today
	v._check(not scene.inventory.has("thu") and vj.active("mang_thu").is_empty(), "Loading an earlier day's jobs drops the stale letter")
	scene.jobs_force("hai_xoai", str(ids[0])) # the letter job is gone from the book too: leave an offered job
	vj._sync(true)

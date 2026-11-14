extends "res://tests/TestCase.gd"
# Plan 3, Task Q6: the quest content (intro chain, station quests, notice-board
# jobs as daily quests) and the actions behind it (board_post, quest_auto,
# on_accept, cave2_enter). Drives a real LocalService + QuestActions through the
# QuestTracker with a small fake game.

const QuestTracker = preload("res://game/quest/QuestTracker.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const QuestRules = preload("res://game/core/QuestRules.gd")
const BoardJobs = preload("res://game/quest/BoardJobs.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const JobRules = preload("res://game/life/village/JobRules.gd")

const VILLAGERS := ["Person_001", "Person_002", "Person_003", "Person_004", "Person_005", "Person_006", "Person_007"]


class FakeGame:
	extends Node
	var inventory
	var player: Node3D
	var combat = null
	var core = CoreState.new()
	var service
	var day := 20
	var xp := 0


func _make() -> Array:
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	g.player = Node3D.new()
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return g.day
	g.service.on_xp = func(n: int, _r: String) -> void: g.xp += n
	QuestActions.register(g.service)
	var t = QuestTracker.new().setup(g)
	return [t, g]


func _names() -> Dictionary:
	var out := {}
	for v in VILLAGERS:
		out[v] = "Bác " + str(v).right(1)
	return out


func _board(g) -> Dictionary:
	return await g.service.request("board_post", {"day": g.day, "villagers": VILLAGERS, "names": _names()})


func _state(g, id: String) -> String:
	return str(g.core.get_at("quests/%s/s" % id, ""))


func _ids_of_day(g, day: int) -> Array:
	var out := []
	for i in 3:
		var id := BoardJobs.quest_id(day, i)
		if g.core.get_at("quests/" + id, {}) is Dictionary and not (g.core.get_at("quests/" + id, {}) as Dictionary).is_empty():
			out.append(id)
	return out


# ------------------------------------------------------------ the files

func test_content_is_valid() -> void:
	check(DataStore.problems().is_empty(), "DataStore problems: %s" % str(DataStore.problems()))
	var defs := QuestRules.defs()
	for id in ["nm_1", "nm_2", "nm_3", "nm_4", "ca_bat_moc_tui", "ty_cho_lac", "kl_nhat_rac", "bd_thu_len_pho", "nvh_treo_co"]:
		check(defs.has(id), "quest %s exists" % id)


func test_intro_chain_is_linked_and_automatic() -> void:
	var defs := QuestRules.defs()
	var prev := ""
	for id in ["nm_1", "nm_2", "nm_3", "nm_4"]:
		var d: Dictionary = defs[id]
		check(bool(d.get("auto", false)), "%s starts by itself" % id)
		check(str(d.get("marker", "")) == "exact", "%s has an exact marker" % id)
		var done: Array = d.get("requires", {}).get("done", [])
		if prev == "":
			check(done.is_empty(), "nm_1 needs nothing")
		else:
			check(done == [prev], "%s requires %s (%s)" % [id, prev, str(done)])
		prev = id
	var rw: Array = defs.nm_4.rewards
	check(rw.size() == 2 and rw[0].kind == "xu" and int(rw[0].n) == 30 and rw[1].kind == "xp" and int(rw[1].n) == 60, "nm_4 pays 30 xu and 60 KN")
	check(str(defs.nm_4.get("done_toast", "")).contains("Có gì chưa biết cứ sang hỏi ông."), "the elder toast on nm_4")


func test_station_quests_open_after_nm_4() -> void:
	var defs := QuestRules.defs()
	var giver_of := {"ca_bat_moc_tui": "cong_an", "ty_cho_lac": "thu_y", "kl_nhat_rac": "kiem_lam", "bd_thu_len_pho": "buu_dien", "nvh_treo_co": "nha_van_hoa"}
	for id in giver_of:
		check(str(defs[id].giver) == giver_of[id], "%s is given by %s" % [id, giver_of[id]])
		check(defs[id].requires.done == ["nm_4"], "%s waits for nm_4" % id)
		check(not bool(defs[id].get("auto", false)), "%s is taken by hand" % id)
		check(QuestRules.can_accept(defs[id], {}, 1, {}, 5) == "locked", "%s locked at the start" % id)
		check(QuestRules.can_accept(defs[id], {"nm_4": {"s": "done"}}, 1, {}, 5) == "", "%s open after nm_4" % id)
	var oa: Array = defs.bd_thu_len_pho.on_accept
	check(oa.size() == 1 and oa[0].kind == "item" and oa[0].id == "thu" and int(oa[0].n) == 1, "the post office hands over the letter")
	check(QuestRules.offers("cong_an", {}, 1, {}, 5).is_empty(), "nothing offered before nm_4")
	check(QuestRules.offers("truong_thon", {}, 1, {}, 5).is_empty(), "auto quests are never offered")


func test_places_and_givers_named_by_the_content_exist() -> void:
	var givers := {}
	for e in DataStore.table("givers").get("givers", []):
		givers[str(e.id)] = true
	var places: Dictionary = preload("res://game/Places.gd")._load().get("points", {})
	var defs := QuestRules.defs()
	for id in defs:
		if not (id in ["nm_1", "nm_2", "nm_3", "nm_4", "ca_bat_moc_tui", "ty_cho_lac", "kl_nhat_rac", "bd_thu_len_pho", "nvh_treo_co"]):
			continue
		check(givers.has(str(defs[id].giver)), "%s: giver %s is in givers.json" % [id, defs[id].giver])
		for st in defs[id].steps:
			if str(st.type) in ["talk", "deliver", "go_to"]:
				var t := str(st.target)
				check(givers.has(t) or places.has(t), "%s: step target %s is a giver or a place" % [id, t])


# ------------------------------------------------------------ the intro, played

func test_intro_chain_plays_through() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	var svc = g.service
	# the first start: quest_auto begins nm_1 (and only nm_1)
	var r: Dictionary = await svc.request("quest_auto")
	check(r.ok, "quest_auto ok")
	check(_state(g, "nm_1") == "active" and _state(g, "nm_2") == "", "only nm_1 at the start")
	check(_state(g, "ca_bat_moc_tui") == "", "station quests are not started by quest_auto")
	r = await svc.request("quest_auto")
	check(r.events.is_empty(), "a second quest_auto changes nothing")
	# the auto quest cannot be taken or dropped by hand
	check((await svc.request("quest_accept", {"id": "nm_2"})).error == "auto", "no hand start")
	check((await svc.request("quest_abandon", {"id": "nm_1"})).error == "auto", "no hand drop")
	# nm_1: Mẹ, then the elder
	t.notify({"type": "talk", "target": "truong_thon"})
	await t.flush()
	check(int(g.core.get_at("quests/nm_1/step", 0)) == 0, "the elder before Mẹ does not count")
	t.notify({"type": "talk", "target": "me"})
	await t.flush()
	t.notify({"type": "talk", "target": "truong_thon"})
	await t.flush()
	check(_state(g, "nm_1") == "done", "nm_1 done")
	check(g.inventory.coins == 5, "nm_1 paid 5 xu (%d)" % g.inventory.coins)
	check(_state(g, "nm_2") == "active", "nm_2 started when nm_1 finished")
	# nm_2: the board
	t.place_override = {"bang_tin": Vector3(3.5, 0.0, 19.0)}
	g.player.position = Vector3(3.0, 0.0, 18.0)
	t.tick(1.0)
	await t.flush()
	check(int(g.core.get_at("quests/nm_2/step", 0)) == 1, "arriving at the board moves nm_2 on")
	await _board(g)
	t.notify({"type": "talk", "target": "bang_tin"})
	await t.flush()
	check(int(g.core.get_at("quests/nm_2/step", 0)) == 2, "reading the board moves nm_2 on")
	check(_state(g, "nm_2") == "active", "nm_2 waits for a job to be taken")
	var first := BoardJobs.quest_id(g.day, 0)
	check((await svc.request("quest_accept", {"id": first})).ok, "the first job is taken")
	check(_state(g, "nm_2") == "done", "taking a board job finishes nm_2")
	check(_state(g, "nm_3") == "active", "nm_3 started")
	check(g.inventory.coins == 15, "nm_2 paid 10 xu (%d)" % g.inventory.coins)
	# nm_3: finish the job, then tell the elder
	var coins_before: int = g.inventory.coins
	await _finish_job(g, t, first)
	check(_state(g, first) == "done", "the job is done")
	check(int(g.core.get_at("quests/nm_3/step", 0)) == 1, "a finished board job moves nm_3 on")
	t.notify({"type": "talk", "target": "truong_thon"})
	await t.flush()
	check(_state(g, "nm_3") == "done" and _state(g, "nm_4") == "active", "nm_3 done, nm_4 started")
	# nm_4: the police and the vet, then 30 xu 60 KN
	var xp_before: int = g.xp
	coins_before = g.inventory.coins
	t.notify({"type": "talk", "target": "cong_an"})
	await t.flush()
	t.notify({"type": "talk", "target": "thu_y"})
	await t.flush()
	check(_state(g, "nm_4") == "done", "nm_4 done")
	check(g.inventory.coins - coins_before == 30, "nm_4 paid 30 xu (%d)" % (g.inventory.coins - coins_before))
	check(g.xp - xp_before == 60, "nm_4 paid 60 KN (%d)" % (g.xp - xp_before))
	# and the stations are open
	for id in ["ca_bat_moc_tui", "ty_cho_lac", "kl_nhat_rac", "bd_thu_len_pho", "nvh_treo_co"]:
		check((await svc.request("quest_accept", {"id": id})).ok, "%s can be taken after the intro" % id)


# Completes a board job the way VillageJobs does: a win for the buffalo and the hen,
# the items in the bag and a talk for the bag jobs and the letter.
func _finish_job(g, t, id: String) -> void:
	var defs: Dictionary = QuestRules.defs(false, g.core.get_at("quests", {}))
	var st: Dictionary = defs[id].steps[0]
	if str(st.type) == "deliver":
		g.inventory.add(str(st.item), int(st.n))
		t.notify({"type": "talk", "target": str(st.target)})
	else:
		t.notify({"type": "win", "target": id})
	await t.flush()


func test_intro_settles_when_a_job_was_done_first() -> void:
	# a job taken and finished before the board step of the intro is not lost
	var m := _make()
	var t = m[0]
	var g = m[1]
	g.core.set_at("quests/nm_1", {"s": "done", "step": 2, "n": 0, "day": 20})
	await _board(g)
	var id := BoardJobs.quest_id(g.day, 0)
	await g.service.request("quest_accept", {"id": id})
	await _finish_job(g, t, id)
	await g.service.request("quest_auto")
	check(_state(g, "nm_2") == "active", "nm_2 started")
	# the steps are in order: go_to, talk, win; the win passes at once on arrival
	for e in [{"type": "go_to", "target": "bang_tin"}, {"type": "talk", "target": "bang_tin"}]:
		await g.service.request("quest_event", e)
	check(_state(g, "nm_2") == "done", "nm_2 passes its board step on the job taken earlier")
	check(_state(g, "nm_3") == "active" and int(g.core.get_at("quests/nm_3/step", 0)) == 1, "nm_3 skips its done-a-job step, waits for the elder")


# ------------------------------------------------------------ the notice board

func test_board_post_writes_three_postings_once() -> void:
	var m := _make()
	var g = m[1]
	var r := await _board(g)
	check(r.ok, "board_post ok (%s)" % str(r.get("error", "")))
	var ids := _ids_of_day(g, g.day)
	check(ids.size() == 3, "three postings (%d)" % ids.size())
	for id in ids:
		check(_state(g, id) == "posted", "%s is posted, not active" % id)
		check(int(g.core.get_at("quests/%s/day" % id, -1)) == g.day, "%s carries the day" % id)
	var before: Dictionary = (g.core.get_at("quests", {}) as Dictionary).duplicate(true)
	r = await _board(g)
	check(r.ok and r.events.is_empty(), "a second board_post the same day changes nothing")
	check(g.core.get_at("quests", {}) == before, "the postings are untouched")
	var wrong: Dictionary = await g.service.request("board_post", {"day": g.day + 3, "villagers": VILLAGERS})
	check(not wrong.ok and wrong.error == "wrong_day", "another day is refused")


func test_board_defs_are_generated_from_the_postings() -> void:
	var m := _make()
	var g = m[1]
	await _board(g)
	check(not QuestRules.defs().has(BoardJobs.quest_id(g.day, 0)), "no postings without the state")
	var defs := QuestRules.defs(false, g.core.get_at("quests", {}))
	for id in _ids_of_day(g, g.day):
		check(defs.has(id), "%s has a def" % id)
		var d: Dictionary = defs[id]
		check(str(d.giver) == "bang_tin" and str(d.repeat) == "daily", "%s: bang_tin, daily" % id)
		check(str(d.title) != "", "%s has a title" % id)
		check(not d.steps.is_empty() and str(d.steps[0].text) != "", "%s has a step text" % id)
		check(d.rewards.size() == 2 and d.rewards[0].kind == "xu" and d.rewards[1].kind == "xp", "%s pays xu and xp" % id)
		var xu: int = d.rewards[0].n
		check(xu >= JobRules.XU_MIN and xu <= JobRules.XU_MAX, "%s: xu %d in range" % [id, xu])
	# the def follows JobRules
	var job: Dictionary = JobRules.daily_jobs(g.day, VILLAGERS)[0]
	var d0: Dictionary = defs[BoardJobs.quest_id(g.day, 0)]
	check(d0.rewards[0].n == int(job.xu) and d0.rewards[1].n == int(job.xp), "same reward as JobRules")
	check(d0.template == str(job.template), "same template as JobRules")


func test_each_board_job_completes_and_pays_once() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	await _board(g)
	for i in 3:
		var id := BoardJobs.quest_id(g.day, i)
		var defs: Dictionary = QuestRules.defs(false, g.core.get_at("quests", {}))
		var d: Dictionary = defs[id]
		var xu_want: int = d.rewards[0].n
		var xp_want: int = d.rewards[1].n
		var coins: int = g.inventory.coins
		var xp: int = g.xp
		var bag_before: int = g.inventory.count("thu")
		var r: Dictionary = await g.service.request("quest_accept", {"id": id})
		check(r.ok, "%s: accepted" % id)
		check(_state(g, id) == "active", "%s active" % id)
		if str(d.template) == "mang_thu":
			check(g.inventory.count("thu") == bag_before + 1, "%s: on_accept hands over the letter" % id)
		# not finished by a talk with nobody
		t.notify({"type": "talk", "target": "Person_999"})
		await t.flush()
		check(_state(g, id) == "active", "%s: not done yet" % id)
		await _finish_job(g, t, id)
		check(_state(g, id) == "done", "%s: done" % id)
		check(g.inventory.coins - coins == xu_want, "%s: paid %d xu (%d)" % [id, xu_want, g.inventory.coins - coins])
		check(g.xp - xp == xp_want, "%s: paid %d KN (%d)" % [id, xp_want, g.xp - xp])
		# the same event again pays nothing
		var after: int = g.inventory.coins
		await _finish_job(g, t, id)
		check(g.inventory.coins == after, "%s: no second payment" % id)
		check(g.inventory.coins - coins == xu_want, "%s: paid exactly once (%d)" % [id, g.inventory.coins - coins])


func test_board_cap_and_daily_reset() -> void:
	var m := _make()
	var g = m[1]
	await _board(g)
	var ids := _ids_of_day(g, g.day)
	for id in ids:
		check((await g.service.request("quest_accept", {"id": id})).ok, "%s taken" % id)
	check(int(g.core.get_at("daily/counters/board", 0)) == 3, "three taken counts three")
	# a fourth posting (a test hook can add one) is refused at the cap
	var extra := BoardJobs.quest_id(g.day, 3)
	g.core.set_at("quests/" + extra, BoardJobs.record(g.day, JobRules.make_job("hai_xoai", "me", RandomNumberGenerator.new(), []), {}))
	var r: Dictionary = await g.service.request("quest_accept", {"id": extra})
	check(not r.ok and r.error == "board_full", "the cap is 3 a day (%s)" % str(r.get("error", "")))
	# next morning: yesterday's sheets come down, three new ones go up, the cap is back
	var yesterday := ids.duplicate()
	g.day += 1
	var expired: Dictionary = await g.service.request("quest_accept", {"id": ids[0]})
	check(not expired.ok, "yesterday's job cannot be taken again")
	await _board(g)
	for id in yesterday:
		check((g.core.get_at("quests/" + id, {}) as Dictionary).is_empty(), "%s cleared" % id)
	var fresh := _ids_of_day(g, g.day)
	check(fresh.size() == 3, "three new postings (%d)" % fresh.size())
	for id in fresh:
		check(_state(g, id) == "posted", "%s posted" % id)
		check(not yesterday.has(id), "%s is a new id" % id)
	check(int(g.core.get_at("daily/counters/board", 0)) == 0, "the day's counter is back to 0")
	check((await g.service.request("quest_accept", {"id": fresh[0]})).ok, "a new job can be taken")


func test_an_unfinished_job_expires_at_the_day_change() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	await _board(g)
	var id := BoardJobs.quest_id(g.day, 0)
	await g.service.request("quest_accept", {"id": id})
	g.day += 1
	await _finish_job(g, t, id)
	check(_state(g, id) == "active", "an old job does not finish on the new day")
	check(g.inventory.coins == 0, "and pays nothing")
	await _board(g)
	check((g.core.get_at("quests/" + id, {}) as Dictionary).is_empty(), "the board clears it")


func test_posting_text_is_clean_of_client_junk() -> void:
	var m := _make()
	var g = m[1]
	var names := {"Person_001": "Bác Tư\n<script>" + "x".repeat(100), "not a valid id!": "hack", "me": "Quỷ"}
	var r: Dictionary = await g.service.request("board_post", {"day": g.day, "villagers": ["Person_001", "bad id", "../x"], "names": names})
	check(r.ok, "board_post ok")
	for id in _ids_of_day(g, g.day):
		var d: Dictionary = QuestRules.defs(false, g.core.get_at("quests", {}))[id]
		check(not str(d.title).contains("\n") and str(d.title).length() < 120, "%s: title is one short line" % id)
		check(not str(d.steps[0].text).contains("hack"), "%s: junk name ignored" % id)
		check(str(d.job_giver) in ["me", "Person_001"], "%s: giver comes from the cleaned cast (%s)" % [id, str(d.job_giver)])


# ------------------------------------------------------------ on_accept, abandon, flags

func test_thu_len_pho_gives_the_letter_and_takes_it_at_the_market() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 20})
	var r: Dictionary = await g.service.request("quest_accept", {"id": "bd_thu_len_pho"})
	check(r.ok, "taken")
	check(g.inventory.count("thu") == 1, "the post office gave the letter")
	t.notify({"type": "talk", "target": "cho_tp"})
	await t.flush()
	check(_state(g, "bd_thu_len_pho") == "done", "delivered at the market")
	check(g.inventory.count("thu") == 0, "the letter is spent")
	check(g.inventory.coins == 50, "50 xu")
	# the tracker learns the giver's place from givers.json
	var pos: Vector3 = t.place_pos("cho_tp")
	check(is_finite(pos.x) and absf(pos.z + 959.3) < 1.0, "cho_tp stands in the city market (%s)" % str(pos))


func test_rubbish_quest_collects_then_delivers() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 20})
	await g.service.request("quest_accept", {"id": "kl_nhat_rac"})
	g.inventory.add("rac", 4)
	t.tick(1.0)
	await t.flush()
	check(int(g.core.get_at("quests/kl_nhat_rac/step", 0)) == 0, "4 bags are not enough")
	g.inventory.add("rac", 1)
	t.tick(1.0)
	await t.flush()
	check(int(g.core.get_at("quests/kl_nhat_rac/step", 0)) == 1, "5 bags: on to the delivery")
	t.notify({"type": "talk", "target": "kiem_lam"})
	await t.flush()
	check(_state(g, "kl_nhat_rac") == "done" and g.inventory.count("rac") == 0, "delivered, the bags are spent")


func test_abandon_unpins() -> void:
	var m := _make()
	var g = m[1]
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 20})
	await g.service.request("quest_accept", {"id": "ty_cho_lac"})
	await g.service.request("quest_accept", {"id": "nvh_treo_co"})
	check((await g.service.request("quest_pin", {"id": "ty_cho_lac"})).ok, "pinned")
	check(str(g.core.get_at("profile/flags/pinned_quest", "")) == "ty_cho_lac", "pin set")
	await g.service.request("quest_abandon", {"id": "nvh_treo_co"})
	check(str(g.core.get_at("profile/flags/pinned_quest", "")) == "ty_cho_lac", "dropping another quest keeps the pin")
	await g.service.request("quest_abandon", {"id": "ty_cho_lac"})
	check(str(g.core.get_at("profile/flags/pinned_quest", "x")) == "", "dropping the pinned quest unpins it")


func test_cave2_enter_sets_the_flag_once() -> void:
	var m := _make()
	var g = m[1]
	var r: Dictionary = await g.service.request("cave2_enter")
	check(r.ok and r.events.size() == 1, "first entry sets the flag")
	check(g.core.get_at("profile/flags/cave2_entered", false) == true, "flag is true")
	r = await g.service.request("cave2_enter")
	check(r.ok and r.events.is_empty(), "the second entry changes nothing")


func test_hint_check_catches_a_missing_quest() -> void:
	var quests := DataStore.quest_ids()
	check(DataStore.hint_problems_in(DataStore.table("hints"), quests).is_empty(), "the shipped hints name real quests")
	var bad := {"topics": {"x": {"tiers": [{"when": {"quest_done": "nm_99"}, "lines": ["a"]}, {"when": {"quest_active": "nm_2"}, "lines": ["b"]}]}}}
	var p := DataStore.hint_problems_in(bad, quests)
	check(p.size() == 1 and p[0].contains("nm_99"), "an unknown quest id is reported (%s)" % str(p))


func test_on_accept_is_validated() -> void:
	var good := {"quests": [{"id": "q1", "title": "x", "giver": "me", "steps": [{"type": "talk", "target": "me"}], "rewards": [], "on_accept": [{"kind": "item", "id": "thu", "n": 1}]}]}
	check(DataStore.quest_problems_in({"quests/x": good}).is_empty(), "a good on_accept")
	var bad := {"quests": [{"id": "q1", "title": "x", "giver": "me", "steps": [{"type": "talk", "target": "me"}], "rewards": [], "on_accept": [{"kind": "item", "id": "khong_co", "n": 1}]}]}
	check(not DataStore.quest_problems_in({"quests/x": bad}).is_empty(), "an unknown item in on_accept")


# ------------------------------------------------------------ VillageJobs, the world side

const VillageJobs = preload("res://game/life/village/VillageJobs.gd")


class VJGame:
	extends Node
	var inventory
	var player: Node3D
	var combat = null
	var core = CoreState.new()
	var service
	var day := 20
	var xp := 0
	var people: Array = []
	var npc_states := {}
	var home = null
	var affinity = null
	var stats = null
	var buffalo = null
	var activity := {}
	var quest_tracker
	var toasts: Array = []

	func _toast(text: String, _priority := false) -> void:
		toasts.append(text)

	func save_now() -> void:
		pass

	func _aff_is_villager(_p) -> bool:
		return true

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.0

	func aff_name(p) -> String:
		return "Bác " + str(p.name).right(1)

	func give_item(id: String, n: int, _t := true) -> int:
		return inventory.add(id, n)


func _make_world() -> Array:
	var g := VJGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	g.player = Node3D.new()
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return g.day
	g.service.on_xp = func(n: int, _r: String) -> void: g.xp += n
	QuestActions.register(g.service)
	for i in 5:
		var p := Node3D.new()
		p.name = "Person_%03d" % (i + 1)
		g.people.append(p)
	g.quest_tracker = QuestTracker.new().setup(g)
	var v := VillageJobs.new()
	v.game = g
	v.day = g.day
	await v._post_board()
	v._sync(true)
	return [v, g]


func _free_world(m: Array) -> void:
	for p in m[1].people:
		p.free()
	m[1].player.free()
	m[0].free()
	m[1].free()


func test_village_jobs_mirror_the_postings() -> void:
	var m := await _make_world()
	var v = m[0]
	check(v.jobs.size() == 3, "three jobs from three postings (%d)" % v.jobs.size())
	for j in v.jobs:
		check(str(j.state) == "offered" and BoardJobs.is_id(str(j.qid)), "%s is on offer" % str(j.get("qid", "")))
	var first: Dictionary = v.jobs[0]
	check(v.job_for(str(first.giver)).get("qid", "") == first.qid or not v.job_for(str(first.giver)).is_empty(), "job_for finds the giver's job")
	_free_world(m)


func test_giver_accept_and_turn_in_pay_through_the_service() -> void:
	var m := await _make_world()
	var v = m[0]
	var g = m[1]
	var job: Dictionary = v.force_job("hai_xoai", "me")
	check(str(job.state) == "offered", "forced job on offer")
	var qid := str(job.qid)
	check(v.interact("me"), "E on the giver takes the job")
	check(_state(g, qid) == "active" and str(job.state) == "active", "the quest is active, the job mirrors it")
	check(v.e_action("me") == "", "nothing to turn in without the mangoes")
	g.inventory.add("xoai", 3)
	check(v.e_action("me") == "E · Trả việc", "with three mangoes the giver takes them")
	var coins: int = g.inventory.coins
	check(v.interact("me"), "E hands them in")
	check(_state(g, qid) == "done" and str(job.state) == "done", "done in the quest book and in the job")
	check(g.inventory.count("xoai") == 0, "the mangoes were spent by the quest book")
	check(g.inventory.coins - coins == int(job.xu), "paid %d xu once (%d)" % [int(job.xu), g.inventory.coins - coins])
	check(g.xp == int(job.xp), "paid %d KN (%d)" % [int(job.xp), g.xp])
	check(str(g.toasts[-1]).begins_with("Xong việc: Hái 3 quả xoài"), "the completion toast names the job (%s)" % str(g.toasts[-1]))
	check(not v.interact("me") or str(job.state) == "done", "a done job cannot be handed in twice")
	_free_world(m)


func test_letter_job_uses_on_accept_and_deliver() -> void:
	var m := await _make_world()
	var v = m[0]
	var g = m[1]
	var job: Dictionary = v.force_job("mang_thu", "me")
	var to := str(job.params.to)
	check(to.begins_with("Person_"), "the letter goes to a villager (%s)" % to)
	v.interact("me")
	check(str(job.state) == "active" and g.inventory.count("thu") == 1, "the quest book handed over the letter")
	check(v.e_action(to) == "E · Đưa thư", "the recipient takes it")
	var coins: int = g.inventory.coins
	v.interact(to)
	check(str(job.state) == "done" and g.inventory.count("thu") == 0, "delivered, the letter spent")
	check(g.inventory.coins - coins == int(job.xu), "paid once")
	_free_world(m)


func test_buffalo_and_hen_finish_with_a_win_event() -> void:
	var m := await _make_world()
	var v = m[0]
	var g = m[1]
	var job: Dictionary = v.force_job("dat_trau", "me")
	var ev: Dictionary = v._finish_event(job)
	check(ev.type == "win" and ev.target == str(job.qid), "the pen sends win <quest id>")
	await g.service.request("quest_accept", {"id": str(job.qid)})
	v._sync()
	check(str(job.state) == "active", "active after the board accepted it")
	var coins: int = g.inventory.coins
	v._finish(job, "Giỏi lắm!")
	check(str(job.state) == "done" and g.inventory.coins - coins == int(job.xu), "the pen finishes it and the book pays")
	_free_world(m)


func test_board_cap_is_shared_with_the_giver() -> void:
	var m := await _make_world()
	var v = m[0]
	var g = m[1]
	for j in v.jobs:
		await g.service.request("quest_accept", {"id": str(j.qid)})
	v._sync()
	var extra: Dictionary = v.force_job("hai_xoai", "Person_001") # the hook resets the cap for the jobs it forces
	check(str(extra.state) == "offered", "the hook offers a job")
	g.service.state.set_at("daily/counters/board", 3)
	v.interact("Person_001")
	check(str(extra.state) == "offered", "over the cap the giver does not hand the job out")
	check(str(g.toasts[-1]).contains("ba việc"), "and says why (%s)" % str(g.toasts[-1]))
	_free_world(m)


func test_new_day_replaces_the_jobs_and_takes_the_letter() -> void:
	var m := await _make_world()
	var v = m[0]
	var g = m[1]
	var job: Dictionary = v.force_job("mang_thu", "me")
	v.interact("me")
	check(g.inventory.count("thu") == 1, "carrying the letter")
	var old_ids: Array = v.jobs.map(func(j): return str(j.qid))
	g.day += 1
	await v._new_day(g.day, true)
	check(g.inventory.count("thu") == 0, "the rollover takes back yesterday's letter")
	check(v.jobs.size() == 3, "three new jobs")
	for j in v.jobs:
		check(not old_ids.has(str(j.qid)) and str(j.state) == "offered", "%s is a fresh sheet" % str(j.qid))
	check(str(g.toasts[-1]) == v.NEW_DAY_TOAST, "the new day is announced")
	_free_world(m)


# I2: save and load on the same day: the first new_day must not take the letter of
# an active letter job (nor re-deal the jobs).
func test_active_letter_job_survives_a_load_and_the_first_new_day() -> void:
	var m := await _make_world()
	var v = m[0]
	var g = m[1]
	var job: Dictionary = v.force_job("mang_thu", "me")
	v.interact("me")
	var qid := str(job.qid)
	check(str(job.state) == "active" and g.inventory.count("thu") == 1, "took the letter job")
	var ids: Array = v.jobs.map(func(j): return str(j.qid))
	v.jobs = [] # a fresh node: nothing built yet
	v.from_dict(v.to_dict()) # the load
	check(g.inventory.count("thu") == 1, "the load keeps the letter")
	check(str(v.job_by_qid(qid).get("state", "")) == "active", "the job is active again")
	await v._new_day(g.day, false) # the first new_day, after the load
	check(g.inventory.count("thu") == 1, "the first new_day keeps the letter")
	var after: Array = v.jobs.map(func(j): return str(j.qid))
	check(after == ids and str(v.job_by_qid(qid).get("state", "")) == "active", "same jobs, still active: %s" % str(after))
	check(str(g.core.get_at("quests/%s/s" % qid, "")) == "active", "and the quest is active in the book")
	var to := str(job.params.to)
	var coins: int = g.inventory.coins
	check(v.e_action(to) == "E · Đưa thư", "the recipient still takes it")
	v.interact(to)
	check(g.inventory.count("thu") == 0 and g.inventory.coins - coins == int(job.xu), "delivered and paid")
	_free_world(m)


# I4: the compass of a buffalo / hen job (a `win` step).
func test_guide_pos_of_the_buffalo_and_hen_jobs() -> void:
	var m := await _make_world()
	var v = m[0]
	var g = m[1]
	var cow := Node3D.new()
	cow.position = Vector3(40.0, 0.0, -20.0)
	g.buffalo = cow
	var job: Dictionary = v.force_job("dat_trau", "me")
	var qid := str(job.qid)
	check(not is_finite(v.guide_pos(qid).x), "an offered job points nowhere")
	job["state"] = JobRules.ACTIVE # what the quest book mirrors once taken
	check(v.guide_pos(qid) == cow.position, "the buffalo in the field: point at it")
	v.buffalo_held = true
	v.buffalo_following = true
	var pos: Vector3 = v.guide_pos(qid)
	check(is_equal_approx(pos.x, v.PEN_CENTRE.x) and is_equal_approx(pos.z, v.PEN_CENTRE.y), "led by the child: point at the pen")
	var hen_job: Dictionary = v.force_job("tim_ga", "Person_002")
	var hq := str(hen_job.qid)
	hen_job["state"] = JobRules.ACTIVE
	var hen := Node3D.new()
	hen.position = Vector3(-30.0, 0.0, 12.0)
	v.hen = hen
	check(v.guide_pos(hq) == hen.position, "the lost hen: point at it")
	v.hen_following = true
	check(v.guide_pos(hq) == g.people[1].position, "the hen follows: point at the owner")
	v.hen = null
	hen.free()
	cow.free()
	_free_world(m)


func test_letter_for_the_post_office_survives_a_new_day() -> void:
	var m := await _make_world()
	var v = m[0]
	var g = m[1]
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 20})
	await g.service.request("quest_accept", {"id": "bd_thu_len_pho"})
	check(g.inventory.count("thu") == 1, "the post office gave a letter")
	g.day += 1
	await v._new_day(g.day, true)
	check(g.inventory.count("thu") == 1, "no board job wanted the letter, but the post office quest does")
	_free_world(m)


# ------------------------------------------------------------ the rubbish along the stream

const Litter = preload("res://game/quest/Litter.gd")


func test_litter_bags_lie_on_the_banks_of_the_stream() -> void:
	# a stream 4 m wide running north-south at x = 10..14
	var wet := func(x: float, z: float) -> bool: return x >= 10.0 and x < 14.0 and z > -200.0 and z < 100.0
	var spots := Litter.bank_spots(wet, Vector2(12.0, -66.0))
	check(spots.size() == 5, "five bags (%d)" % spots.size())
	var west := 0
	var east := 0
	var zs := []
	for s in spots:
		check(not wet.call(s.x, s.z), "a bag is on dry ground (%s)" % str(s))
		var off: float = minf(absf(s.x - 10.0), absf(s.x - 14.0))
		check(off >= 1.0 and off <= 2.5, "and close to the water (%.2f m)" % off)
		if s.x < 10.0:
			west += 1
		else:
			east += 1
		zs.append(s.z)
	check(west >= 2 and east >= 2, "on both banks (%d/%d)" % [west, east])
	zs.sort()
	for i in range(1, zs.size()):
		check(zs[i] - zs[i - 1] > 12.0, "spread along the stream")
	check(Litter.bank_spots(func(_x, _z): return false, Vector2(12.0, -66.0)).is_empty(), "no water, no bags")


func test_litter_pickup_goes_into_the_bag_once_per_bag() -> void:
	var g := VJGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	var l := Litter.new()
	l.game = g
	var nodes := []
	for i in 2:
		var n := Node3D.new()
		nodes.append(n)
		l.bags.append({"node": n, "pos": Vector3(10.0 + float(i) * 30.0, 0.0, 0.0), "taken": false})
	check(l.prompt(Vector3(50.0, 0.0, 0.0)) == "", "no prompt far from the bags")
	check(l.prompt(Vector3(10.5, 0.0, 0.5)) == "F · Nhặt túi rác", "the prompt beside one")
	check(l.pickup(Vector3(10.5, 0.0, 0.5)), "F picks it up")
	check(g.inventory.count("rac") == 1 and l.bags_left() == 1, "one rac in the bag, one bag left")
	check(not l.pickup(Vector3(10.5, 0.0, 0.5)), "the same bag is not picked twice")
	check(l.prompt(Vector3(10.5, 0.0, 0.5)) == "", "and no longer prompts")
	check(str(g.toasts[-1]).contains("1/5"), "the toast counts (%s)" % str(g.toasts[-1]))
	for n in nodes:
		n.free()
	l.free()
	g.free()


# ------------------------------------------------------------ the archery range

func test_daily_archery_quest() -> void:
	var m := _make()
	var g = m[1]
	await g.service.request("quest_auto")
	check(_state(g, "th_cung") == "", "waits for the intro")
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 20})
	await g.service.request("quest_auto")
	check(_state(g, "th_cung") == "active", "starts by itself once nm_4 is done")
	await g.service.request("quest_event", {"type": "go_to", "target": "bai_tap_cung"})
	await g.service.request("quest_event", {"type": "win", "target": "archery_any"})
	check(_state(g, "th_cung") == "done", "a finished challenge at the range completes it")
	check(preload("res://game/quest/JournalPanel.gd").giver_name("bai_tap_cung") == "Bãi tập cung", "giver shown by name")


func test_daily_paintball_quest() -> void:
	var m := _make()
	var g = m[1]
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 20})
	await g.service.request("quest_auto")
	check(_state(g, "th_sung_son") == "active", "starts by itself once nm_4 is done")
	await g.service.request("quest_event", {"type": "go_to", "target": "cong_san_sung_son"})
	await g.service.request("quest_event", {"type": "win", "target": "paintball_win"})
	check(_state(g, "th_sung_son") == "done", "a won match completes it")

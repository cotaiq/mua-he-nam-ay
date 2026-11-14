extends "res://tests/TestCase.gd"
# Plan 3, Task Q2: game/quest/QuestTracker.gd turns what happens in the scene
# (kills, items in the bag, arriving somewhere, talking) into quest_event
# requests. `game` is a small fake with a real LocalService and QuestActions.

const QuestTracker = preload("res://game/quest/QuestTracker.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const BoardJobs = preload("res://game/quest/BoardJobs.gd")
const JobRules = preload("res://game/life/village/JobRules.gd")


class FakeCombat:
	extends Node
	signal enemy_killed(enemy)


class FakeEnemy:
	extends RefCounted
	var kind := "thief"


class FakeGame:
	extends Node
	var inventory
	var player: Node3D
	var combat
	var core = CoreState.new()
	var service
	var level := 1
	var village_jobs = null


func _make() -> Array:
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	g.player = Node3D.new()
	g.combat = FakeCombat.new()
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return 10
	g.service.level = func() -> int: return g.level
	g.service.set_meta("include_test", true)
	QuestActions.register(g.service)
	var t = QuestTracker.new().setup(g)
	t.place_override = {"cho": Vector3(100.0, 0.0, 50.0), "me": Vector3(0.0, 0.0, 16.0)}
	return [t, g]


func _state(g, id: String) -> String:
	return str(g.core.get_at("quests/%s/s" % id, ""))


func test_two_thieves_finish_t_b() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	g.core.set_at("quests/t_a", {"s": "done", "step": 3, "n": 0, "day": 10})
	g.level = 2
	check((await g.service.request("quest_accept", {"id": "t_b"})).ok, "t_b accepted")
	g.combat.enemy_killed.emit(FakeEnemy.new())
	await t.flush()
	check(_state(g, "t_b") == "active" and int(g.core.get_at("quests/t_b/n", 0)) == 1, "one thief so far")
	var dog := FakeEnemy.new()
	dog.kind = "dog"
	g.combat.enemy_killed.emit(dog)
	await t.flush()
	check(int(g.core.get_at("quests/t_b/n", 0)) == 1, "a dog is not a thief")
	g.combat.enemy_killed.emit(FakeEnemy.new())
	await t.flush()
	check(_state(g, "t_b") == "done", "two thieves: done")
	check(g.inventory.coins == 50, "50 xu paid (%d)" % g.inventory.coins)


func test_two_kills_in_one_frame_both_count() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	g.core.set_at("quests/t_a", {"s": "done", "step": 3, "n": 0, "day": 10})
	g.level = 2
	await g.service.request("quest_accept", {"id": "t_b"})
	g.combat.enemy_killed.emit(FakeEnemy.new())
	g.combat.enemy_killed.emit(FakeEnemy.new())
	await t.flush()
	check(_state(g, "t_b") == "done", "kills are never merged")


func test_collect_moves_to_deliver() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	await g.service.request("quest_accept", {"id": "t_a"})
	t.notify({"type": "talk", "target": "me"})
	await t.flush()
	check(int(g.core.get_at("quests/t_a/step", -1)) == 1, "talked: on the collect step")
	check(t.active_steps()[0].text == "Hái 3 xoài", "collect text")
	g.inventory.add("xoai", 3)
	t.tick(1.0)
	await t.flush()
	check(int(g.core.get_at("quests/t_a/step", -1)) == 2, "3 mangoes in the bag: on the deliver step")
	var steps: Array = t.active_steps()
	check(steps.size() == 1 and steps[0].text == "Đưa Mẹ", "active step text is the current one")
	check(steps[0].id == "t_a" and int(steps[0].step) == 2 and steps[0].target == "me" and steps[0].marker == "exact", "entry fields")
	check(steps[0].pos == Vector3(0.0, 0.0, 16.0), "the giver's place is the marker")
	t.notify({"type": "talk", "target": "me"})
	await t.flush()
	check(_state(g, "t_a") == "done" and g.inventory.count("xoai") == 0, "delivered")
	check(t.active_steps().is_empty(), "nothing active any more")


func test_collect_is_throttled() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	await g.service.request("quest_accept", {"id": "t_a"})
	t.notify({"type": "talk", "target": "me"})
	await t.flush()
	g.inventory.add("xoai", 1)
	t.tick(0.3)
	await t.flush()
	var before: int = g.service.history.size()
	g.inventory.add("xoai", 1)
	t.tick(0.05) # less than a quarter of a second since the last check
	await t.flush()
	check(g.service.history.size() == before, "no second check within 0.25 s")
	g.inventory.add("xoai", 1)
	t.tick(0.3)
	await t.flush()
	check(int(g.core.get_at("quests/t_a/step", -1)) == 2, "later check passes the step")


func test_go_to_by_distance() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	await g.service.request("quest_accept", {"id": "t_daily"})
	g.player.position = Vector3(90.0, 0.0, 50.0) # 10 m away, radius 5
	t.tick(0.6)
	await t.flush()
	check(_state(g, "t_daily") == "active", "still too far")
	g.player.position = Vector3(96.0, 3.0, 50.0) # 4 m
	t.tick(0.2)
	await t.flush()
	check(_state(g, "t_daily") == "active", "not checked yet (every 0.5 s)")
	t.tick(0.4)
	await t.flush()
	check(_state(g, "t_daily") == "done", "inside the radius: arrived")


func test_duplicate_events_merge() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	await g.service.request("quest_accept", {"id": "t_a"})
	var before: int = g.service.history.size()
	t.notify({"type": "talk", "target": "me"})
	t.notify({"type": "talk", "target": "me"})
	await t.flush()
	check(g.service.history.size() == before + 1, "one request for two identical events")
	check(int(g.core.get_at("quests/t_a/step", -1)) == 1, "advanced once")


func test_unknown_place_has_no_marker() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	t.place_override = {}
	await g.service.request("quest_accept", {"id": "t_a"})
	var s: Array = t.active_steps()
	# t_a's first step talks to "me", which givers.json (Q3) now places: a marker
	check(s.size() == 1 and is_finite(s[0].pos.x), "a giver in givers.json has a place")
	check(not is_finite(t.place_pos("khong_co_noi_nay").x), "no known place: pos is infinite, not zero")


class NotifyGame:
	extends Node
	var quest_tracker = null


func test_talk_mother_notifies_the_tracker() -> void:
	var g := NotifyGame.new()
	var t = QuestTracker.new()
	g.quest_tracker = t
	var home = load("res://game/life/village/Home.gd").new()
	home.game = g
	await home.talk_mother()
	check(t._pending == [{"type": "talk", "target": "me"}], "talking to Mẹ queues a talk event (%s)" % str(t._pending))


# ------------------------------------------------------------ exact markers (plan 3 final fix I4)

class FakeVillage:
	extends Node
	var people := {}
	var guide := Vector3.INF

	func node_of(id: String):
		return people.get(id)

	func guide_pos(_qid: String) -> Vector3:
		return guide


func _post(g, index: int, template: String, giver: String, params: Dictionary) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var job := JobRules.make_job(template, giver, rng, ["Person_001", "Person_002"])
	for k in params:
		job.params[k] = params[k]
	var id := BoardJobs.quest_id(10, index)
	var rec := BoardJobs.record(10, job, {})
	rec["s"] = "active"
	g.core.set_at("quests/" + id, rec)
	return id


func _step_of(t, id: String) -> Dictionary:
	for s in t.active_steps():
		if s.id == id:
			return s
	return {}


func test_station_report_back_and_post_office_are_exact() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	t.place_override = {}
	t.refresh_defs()
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 10})
	g.core.set_at("quests/ca_bat_moc_tui", {"s": "active", "step": 1, "n": 0, "day": 10})
	g.core.set_at("quests/ty_cho_lac", {"s": "active", "step": 0, "n": 0, "day": 10})
	g.core.set_at("quests/bd_thu_len_pho", {"s": "active", "step": 0, "n": 0, "day": 10})
	var back := _step_of(t, "ca_bat_moc_tui")
	check(back.marker == "exact" and is_finite(back.pos.x), "the police report-back step is exact with a position: %s" % str(back))
	check(back.pos == t.place_pos("cong_an"), "at the police post")
	var dog := _step_of(t, "ty_cho_lac")
	check(dog.marker == "coarse", "searching a field for the dog stays coarse: %s" % dog.get("marker", ""))
	var letter := _step_of(t, "bd_thu_len_pho")
	check(letter.marker == "exact" and is_finite(letter.pos.x), "the letter to the city seller: exact, at cho_tp")
	g.core.set_at("quests/ty_cho_lac", {"s": "active", "step": 1, "n": 0, "day": 10})
	var vet := _step_of(t, "ty_cho_lac")
	check(vet.marker == "exact" and is_finite(vet.pos.x), "and the vet's report-back is exact")
	g.free()


func test_board_job_targets_have_positions() -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	var vj := FakeVillage.new()
	var bac := Node3D.new()
	bac.position = Vector3(12.0, 0.0, -30.0)
	var chi := Node3D.new()
	chi.position = Vector3(-4.0, 0.0, 22.0)
	vj.people = {"Person_001": bac, "Person_002": chi}
	g.village_jobs = vj
	vj.add_child(bac)
	vj.add_child(chi)
	g.add_child(vj)
	var letter := _post(g, 0, "mang_thu", "me", {"to": "Person_001"})
	var mango := _post(g, 1, "hai_xoai", "Person_002", {})
	var buffalo := _post(g, 2, "dat_trau", "Person_002", {})
	t.refresh_defs()
	var a := _step_of(t, letter)
	check(a.marker == "exact" and a.pos == Vector3(12.0, 0.0, -30.0), "the letter's recipient is the villager's place: %s" % str(a.get("pos")))
	var b := _step_of(t, mango)
	check(b.marker == "exact" and b.pos == Vector3(-4.0, 0.0, 22.0), "the mangoes go to the giver's place: %s" % str(b.get("pos")))
	vj.guide = Vector3(31.0, 0.0, -8.0)
	var c := _step_of(t, buffalo)
	check(c.marker == "exact" and c.pos == Vector3(31.0, 0.0, -8.0), "the buffalo job points where the village jobs say: %s" % str(c.get("pos")))
	vj.people.clear()
	check(not is_finite(_step_of(t, letter).pos.x), "a villager not in the scene: no marker, no crash")
	g.free()


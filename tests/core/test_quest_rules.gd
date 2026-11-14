extends "res://tests/TestCase.gd"

const QuestRules = preload("res://game/core/QuestRules.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const DataStore = preload("res://game/core/DataStore.gd")


func _svc():
	var inv = Inventory.new()
	inv.coins = 0
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 10
	QuestActions.register(s)
	s.set_meta("include_test", true)
	return s


func _defs() -> Dictionary:
	return QuestRules.defs(true)


func test_defs_and_offers() -> void:
	var d := _defs()
	check(d.has("t_a") and d.has("t_b"), "fixture loaded")
	check(not QuestRules.defs().has("t_a"), "test quests hidden by default")
	var offers := QuestRules.offers("truong_thon", {}, 1, {}, 10, true)
	check(offers == ["t_a"], "only t_a open at level 1 (%s)" % str(offers))
	check(QuestRules.can_accept(d.t_b, {"t_a": {"s": "done"}}, 1, {}, 10) == "level", "level gate")
	check(QuestRules.can_accept(d.t_b, {}, 5, {}, 10) == "locked", "needs t_a")


func test_advance_steps() -> void:
	var d := _defs()
	var q := {"s": "active", "step": 0, "n": 0, "day": 10}
	var have := func(_item: String) -> int: return 0
	var r := QuestRules.advance(d.t_a, q, {"type": "talk", "target": "khac"}, have)
	check(not r.changed, "wrong person")
	r = QuestRules.advance(d.t_a, q, {"type": "talk", "target": "me"}, have)
	check(r.changed and int(r.q.step) == 1, "talked")
	var three := func(_item: String) -> int: return 3
	r = QuestRules.advance(d.t_a, r.q, {"type": "collect", "item": "xoai"}, three)
	check(r.changed and int(r.q.step) == 2, "collected")
	r = QuestRules.advance(d.t_a, r.q, {"type": "talk", "target": "me"}, three)
	check(r.done and r.spend == [{"item": "xoai", "n": 3}], "delivered, spends the mangoes")


func test_subdue_counts() -> void:
	var d := _defs()
	var q := {"s": "active", "step": 0, "n": 0, "day": 10}
	var none := func(_i: String) -> int: return 0
	var r := QuestRules.advance(d.t_b, q, {"type": "subdue", "kind": "thief"}, none)
	check(r.changed and not r.done and int(r.q.n) == 1, "one of two")
	r = QuestRules.advance(d.t_b, r.q, {"type": "subdue", "kind": "dog"}, none)
	check(not r.changed, "a dog is not a thief")
	r = QuestRules.advance(d.t_b, r.q, {"type": "subdue", "kind": "thief"}, none)
	check(r.done, "two")


func test_service_flow() -> void:
	var s = _svc()
	check((await s.request("quest_accept", {"id": "t_a"})).ok, "accepted")
	check((await s.request("quest_accept", {"id": "t_a"})).error == "active", "not twice")
	await s.request("quest_event", {"type": "talk", "target": "me"})
	s.inventory.add("xoai", 3)
	await s.request("quest_event", {"type": "collect", "item": "xoai"})
	var r: Dictionary = await s.request("quest_event", {"type": "talk", "target": "me"})
	check(r.ok and s.inventory.count("xoai") == 0 and s.inventory.coins == 20, "done: mangoes given, 20 xu")
	check(str(s.state.get_at("quests/t_a/s")) == "done", "marked done")


func test_daily_board_cap_and_reset() -> void:
	var s = _svc()
	check((await s.request("quest_accept", {"id": "t_daily"})).ok, "board job taken")
	await s.request("quest_event", {"type": "go_to", "target": "cho"})
	check(str(s.state.get_at("quests/t_daily/s")) == "done", "done today")
	check((await s.request("quest_accept", {"id": "t_daily"})).error == "done", "not again today")
	s.today = func() -> int: return 11
	check((await s.request("quest_accept", {"id": "t_daily"})).ok, "again tomorrow")


func test_no_progress_from_params() -> void:
	var s = _svc()
	await s.request("quest_accept", {"id": "t_b"})
	check(s.state.get_at("quests/t_b") == null, "locked quest not accepted")
	var r: Dictionary = await s.request("quest_event", {"type": "subdue", "kind": "thief", "n": 99})
	# the deed ledger (systemic pass) still notes one thief, never the 99 of the params, and no quest moves
	var quest_writes: Array = r.events.filter(func(e): return str(e.get("path", "")).begins_with("quests/"))
	var counted: Array = r.events.filter(func(e): return str(e.get("type", "")) == "add")
	check(r.ok and quest_writes.is_empty(), "no active quest, nothing happens")
	check(counted.all(func(e): return int(e.n) == 1), "the ledger counts one deed, whatever n says")


# ---- extra assertions (beyond the brief) ----

func test_level_callable_and_unlock() -> void:
	var s = _svc()
	s.level = func() -> int: return 2
	# finish t_a, then t_b becomes acceptable at level 2
	await s.request("quest_accept", {"id": "t_a"})
	await s.request("quest_event", {"type": "talk", "target": "me"})
	s.inventory.add("xoai", 3)
	await s.request("quest_event", {"type": "collect", "item": "xoai"})
	await s.request("quest_event", {"type": "talk", "target": "me"})
	check((await s.request("quest_accept", {"id": "t_b"})).ok, "t_b accepted at level 2 after t_a")
	check((await s.request("quest_accept", {"id": "nope"})).error == "no_quest", "unknown quest")


func test_collect_settles_at_once() -> void:
	var d := _defs()
	var q := {"s": "active", "step": 0, "n": 0, "day": 10}
	var three := func(_i: String) -> int: return 3
	var r := QuestRules.advance(d.t_a, q, {"type": "talk", "target": "me"}, three)
	check(int(r.q.step) == 2, "bag already has 3 xoai: collect step passes at once (step %d)" % int(r.q.step))


func test_board_cap() -> void:
	var s = _svc()
	s.state.data["daily"]["day"] = 10
	s.state.data["daily"]["counters"] = {"board": 3}
	check((await s.request("quest_accept", {"id": "t_daily"})).error == "board_full", "three board jobs a day")


func test_abandon() -> void:
	var s = _svc()
	await s.request("quest_accept", {"id": "t_a"})
	check((await s.request("quest_abandon", {"id": "t_b"})).error != "", "not active: refused")
	check((await s.request("quest_abandon", {"id": "t_a"})).ok, "abandoned")
	check((await s.request("quest_accept", {"id": "t_a"})).ok, "can be taken again")


func test_quest_tables_valid() -> void:
	var bad := DataStore.problems().filter(func(p: String) -> bool: return p.begins_with("quests"))
	check(bad.is_empty(), "quest tables valid: %s" % str(bad))


# ---- Q2: bad data must be reported by DataStore and never raise in the rules ----

func test_datastore_reports_bad_rewards_and_steps() -> void:
	var bad := {"quests/bad": {"quests": [
		{"id": "b_reward", "title": "x", "giver": "g", "steps": [{"type": "talk", "target": "me"}],
			"rewards": [{"kind": "gold", "id": "", "n": 1}, {"kind": "item", "id": "khong_co_mon_nay", "n": 1},
				{"kind": "material", "id": "khong_co_vat_lieu", "n": 1}, {"kind": "xu", "id": "", "n": 0}, "junk"]},
		{"id": "b_steps", "title": "x", "giver": "g", "rewards": [],
			"steps": [{"type": "collect", "item": "khong_co_mon_nay", "n": 1}, {"type": "collect", "item": "xoai", "n": 0},
				{"type": "deliver", "item": "xoai", "n": 1}, {"type": "talk"}, {"type": "go_to", "target": ""}, {"type": "subdue", "kind": "thief", "n": 2}]},
		{"id": "b_ok", "title": "x", "giver": "g", "rewards": [{"kind": "xu", "id": "", "n": 5}, {"kind": "item", "id": "xoai", "n": 2}],
			"steps": [{"type": "collect", "item": "xoai", "n": 3}, {"type": "deliver", "item": "xoai", "n": 3, "target": "me"}]},
	]}}
	var p := DataStore.quest_problems_in(bad)
	var text := "\n".join(p)
	check(text.contains("b_reward") and text.contains("gold"), "unknown reward kind reported: " + text)
	check(text.contains("khong_co_mon_nay"), "unknown item reported")
	check(text.contains("khong_co_vat_lieu"), "unknown material reported")
	check(text.contains("b_reward") and text.contains("amount"), "reward n < 1 reported")
	check(text.contains("b_reward") and text.contains("not an object"), "a reward that is not an object reported")
	check(text.contains("b_steps") and text.contains("collect") and text.contains("n"), "collect n reported")
	check(text.contains("target"), "missing target reported")
	check(p.size() >= 9, "each problem on its own line (%d): %s" % [p.size(), text])
	check(not text.contains("b_ok"), "a good quest has no problems: " + text)


func test_rules_survive_malformed_steps_and_rewards() -> void:
	var none := func(_i: String) -> int: return 0
	var q := {"s": "active", "step": 0, "n": 0, "day": 1}
	var junk := {"id": "j", "steps": ["junk"], "rewards": ["junk"]}
	var r := QuestRules.advance(junk, q, {"type": "talk", "target": "me"}, none)
	check(not r.changed, "a step that is not an object: nothing happens")
	var noitem := {"id": "j", "steps": [{"type": "collect"}], "rewards": []}
	r = QuestRules.advance(noitem, q, {"type": "collect", "item": ""}, none)
	check(not r.changed, "a collect step without an item never passes")
	r = QuestRules.advance({"id": "j", "steps": [{"type": "deliver", "target": "me"}]}, q, {"type": "talk", "target": "me"}, none)
	check(not r.changed, "a deliver step without an item never passes")
	var skip := {"id": "j", "steps": [{"type": "talk", "target": "me"}, "junk", {"type": "collect"}, {"type": "talk", "target": "x"}]}
	r = QuestRules.advance(skip, q, {"type": "talk", "target": "me"}, none)
	check(r.changed and int(r.q.step) == 3, "malformed steps after this one are skipped (step %d)" % int(r.q.step))
	var s := QuestRules.start(junk, 1, none)
	check(not s.done, "start does not raise on a junk first step")
	var ev := QuestRules.reward_events({"title": "T", "rewards": ["junk", {"kind": "xu"}, {"kind": "xu", "id": "", "n": 5}, 7]})
	var grants := ev.filter(func(e): return e.type == "grant")
	check(grants.size() == 1 and int(grants[0].n) == 5, "only the good reward is paid")
	var none_rewards := QuestRules.reward_events({"title": "T", "rewards": "junk"})
	check(none_rewards.size() == 1, "rewards that is not an array: only the toast")


func test_pin() -> void:
	var s = _svc()
	check((await s.request("quest_pin", {"id": "t_a"})).error == "not_active", "cannot pin a quest that is not active")
	await s.request("quest_accept", {"id": "t_a"})
	var r: Dictionary = await s.request("quest_pin", {"id": "t_a"})
	check(r.ok and str(s.state.get_at("profile/flags/pinned_quest", "")) == "t_a", "t_a pinned in profile/flags/pinned_quest")
	check((await s.request("quest_pin", {"id": "nope"})).error == "no_quest", "unknown quest")
	check((await s.request("quest_pin", {"id": ""})).ok and str(s.state.get_at("profile/flags/pinned_quest", "x")) == "", "empty id unpins")
	await s.request("quest_abandon", {"id": "t_a"})
	await s.request("quest_pin", {"id": "t_a"})
	check(str(s.state.get_at("profile/flags/pinned_quest", "")) == "", "a dropped quest cannot be pinned")


func test_pin_clears_when_quest_done() -> void:
	var s = _svc()
	await s.request("quest_accept", {"id": "t_a"})
	await s.request("quest_pin", {"id": "t_a"})
	s.inventory.add("xoai", 3)
	await s.request("quest_event", {"type": "talk", "target": "me"})
	await s.request("quest_event", {"type": "collect", "item": "xoai"})
	await s.request("quest_event", {"type": "talk", "target": "me"})
	check(str(s.state.get_at("quests/t_a/s", "")) == "done", "t_a finished")
	check(str(s.state.get_at("profile/flags/pinned_quest", "")) == "", "finishing the pinned quest unpins it")


func test_accept_refuses_story_and_auto_quests() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("quest_accept", {"id": "story_test_story_1"})
	check(not r.ok and r.error == "auto", "a story quest cannot be taken by hand: %s" % str(r))
	var t: Dictionary = s.request_now("quest_accept", {"id": "t_a"})
	check(t.ok, "a normal quest still can")

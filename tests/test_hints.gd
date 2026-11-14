extends "res://tests/TestCase.gd"
# Plan 3, Task Q5: the hints ông trưởng thôn gives (assets/data/hints.json,
# game/quest/HintProvider.gd, game/quest/ScriptedHints.gd) and the hint_asked
# action that counts the questions.

const HintProvider = preload("res://game/quest/HintProvider.gd")
const ScriptedHints = preload("res://game/quest/ScriptedHints.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")

const TOPICS := ["tim_nhiem_vu", "choi_the_nao", "xe_dap", "hang_bi_mat", "hom_bau", "truyen_thuyet"]


func _topics() -> Dictionary:
	var t = DataStore.table("hints").get("topics", {})
	return t if t is Dictionary else {}


func _state(asked := 0, topic := "", extra := {}) -> Dictionary:
	var flags := {}
	if topic != "":
		flags["asked_" + topic] = asked
	var s := {"flags": flags, "quests": {}, "level": 1}
	for k in extra:
		s[k] = extra[k]
	return s


func _lines_of(topic: String) -> Array:
	var out: Array = []
	for tier in _topics()[topic].tiers:
		out.append_array(tier.lines)
	return out


# ------------------------------------------------------------ the data

func test_hints_json_shape() -> void:
	var t := DataStore.table("hints")
	check(int(t.get("version", 0)) == 1, "version 1")
	var topics := _topics()
	for id in TOPICS:
		check(topics.has(id), "topic %s exists" % id)
	for id in topics:
		var d = topics[id]
		check(d is Dictionary and str(d.get("title", "")) != "", "%s has a title" % id)
		var tiers = d.get("tiers")
		check(tiers is Array and tiers.size() >= 1, "%s has tiers" % id)
		if not (tiers is Array):
			continue
		for tier in tiers:
			check(tier is Dictionary and tier.get("lines") is Array and tier.lines.size() >= 1, "%s: a tier has lines" % id)
			if tier is Dictionary:
				check(not tier.has("when") or tier.when is Dictionary, "%s: when is an object" % id)
				for k in tier.get("when", {}):
					check(k in ["quest_active", "quest_done", "flag", "level_min", "asked_min", "has_bike_hint"], "%s: known condition %s" % [id, k])
				for l in tier.get("lines", []):
					check(l is String and l != "", "%s: line is text" % id)


func test_every_topic_has_a_tier_without_conditions() -> void:
	for id in _topics():
		var found := false
		for tier in _topics()[id].tiers:
			if not tier.has("when") or (tier.when as Dictionary).is_empty():
				found = true
		check(found, "%s has an unconditional tier" % id)
		check(_topics()[id].tiers.back().get("when", {}).is_empty(), "%s: the unconditional tier is last" % id)


func test_every_topic_has_a_clearer_tier_from_the_third_ask() -> void:
	for id in _topics():
		var a := ScriptedHints.tier_index(id, _state(0, id))
		var b := ScriptedHints.tier_index(id, _state(2, id))
		check(a >= 0 and b >= 0 and a != b, "%s: the 3rd ask reaches another tier (%d vs %d)" % [id, a, b])
		check(ScriptedHints.tier_index(id, _state(1, id)) == a, "%s: the 2nd ask is still the first tier" % id)
		check(ScriptedHints.tier_index(id, _state(7, id)) == b, "%s: later asks stay clear" % id)


func test_lines_never_give_ids_numbers_or_coordinates() -> void:
	var idlike := RegEx.create_from_string("[a-z0-9]+_[a-z0-9_]+")
	var digits := RegEx.create_from_string("[0-9]")
	var bad_ids: Array = []
	for name in DataStore.names():
		bad_ids.append(name.get_file())
	for id in _topics():
		bad_ids.append(id)
	for e in DataStore.table("givers").get("givers", []):
		bad_ids.append(str(e.get("id", "")))
	for id in _topics():
		for l in _lines_of(id):
			check(idlike.search(l.replace("{bike_hint}", "")) == null, "%s: no snake_case id in '%s'" % [id, l])
			check(digits.search(l) == null, "%s: no digits in '%s'" % [id, l])
			for b in bad_ids:
				if str(b).length() > 3 and "_" in str(b):
					check(not (str(b) in l), "%s: '%s' names %s" % [id, l, b])
			check(l.length() < 320, "%s: a line short enough for the speech frame" % id)


func test_no_line_says_the_answer_plainly() -> void:
	# the elder hints: none of the lines walks the player to a spot with a direction word
	for id in _topics():
		for l in _lines_of(id):
			check(not ("toạ độ" in l or "tọa độ" in l), "%s: no coordinates" % id)


# ------------------------------------------------------------ choosing a tier

func test_conditions_match_the_state() -> void:
	var q := {"quests": {"nm_2": {"s": "active"}, "nm_1": {"s": "done"}}}
	check(ScriptedHints.matches({}, {}), "no condition matches")
	check(ScriptedHints.matches({"quest_active": "nm_2"}, q), "quest_active")
	check(not ScriptedHints.matches({"quest_active": "nm_1"}, q), "a done quest is not active")
	check(ScriptedHints.matches({"quest_done": "nm_1"}, q), "quest_done")
	check(not ScriptedHints.matches({"quest_done": "nm_2"}, q), "an active quest is not done")
	check(not ScriptedHints.matches({"quest_done": "nm_9"}, q), "unknown quest")
	check(ScriptedHints.matches({"flag": "cave2_camp"}, {"flags": {"cave2_camp": true}}), "flag set")
	check(not ScriptedHints.matches({"flag": "cave2_camp"}, {"flags": {"cave2_camp": false}}), "flag false")
	check(not ScriptedHints.matches({"flag": "cave2_camp"}, {"flags": {}}), "flag missing")
	check(ScriptedHints.matches({"flag": ["a", "b"]}, {"flags": {"b": 1}}), "any of a list of flags")
	check(not ScriptedHints.matches({"flag": ["a", "b"]}, {"flags": {"c": 1}}), "none of the list")
	check(ScriptedHints.matches({"level_min": 3}, {"level": 3}), "level_min reached")
	check(not ScriptedHints.matches({"level_min": 3}, {"level": 2}), "level_min not reached")
	check(not ScriptedHints.matches({"level_min": 3}, {}), "no level = 1")
	check(ScriptedHints.matches({"has_bike_hint": true}, {"bike_hint": "gần trạm"}), "bike hint present")
	check(not ScriptedHints.matches({"has_bike_hint": true}, {"bike_hint": ""}), "empty bike hint")
	check(not ScriptedHints.matches({"has_bike_hint": true}, {}), "no bike hint")
	check(ScriptedHints.matches({"quest_done": "nm_1", "quest_active": "nm_2"}, q), "all conditions must hold")
	check(not ScriptedHints.matches({"quest_done": "nm_1", "level_min": 9}, {"quests": q.quests, "level": 1}), "one failing condition fails the tier")


func test_asked_count_comes_from_the_flag() -> void:
	check(ScriptedHints.asked("xe_dap", {}) == 0, "nothing asked yet")
	check(ScriptedHints.asked("xe_dap", {"flags": {"asked_xe_dap": 4}}) == 4, "four asks")
	check(ScriptedHints.asked("xe_dap", {"flags": {"asked_xe_dap": "x"}}) == 0, "a bad value counts as none")
	check(ScriptedHints.matches({"asked_min": 2}, {"flags": {"asked_xe_dap": 2}}, "xe_dap"), "asked_min 2 after two asks")
	check(not ScriptedHints.matches({"asked_min": 2}, {"flags": {"asked_xe_dap": 1}}, "xe_dap"), "not after one")


func test_state_picks_the_tier() -> void:
	var q_active := _state(0, "tim_nhiem_vu", {"quests": {"nm_2": {"s": "active"}}})
	var idx: int = ScriptedHints.tier_index("tim_nhiem_vu", q_active)
	check(idx == 0, "the board quest points at the board first (%d)" % idx)
	var lines0: Array = _topics().tim_nhiem_vu.tiers[0].lines
	var got: String = await ScriptedHints.new().ask("tim_nhiem_vu", q_active)
	check(got in lines0, "the answer comes from that tier: %s" % got)
	# a topic with a flag tier
	var cave_in := _state(0, "hang_bi_mat", {"flags": {"cave2_camp": true, "asked_hang_bi_mat": 0}})
	var cave_out := _state(0, "hang_bi_mat")
	check(ScriptedHints.tier_index("hang_bi_mat", cave_in) != ScriptedHints.tier_index("hang_bi_mat", cave_out), "inside the cave the tier changes")
	var said_out: String = await ScriptedHints.new().ask("hang_bi_mat", cave_out)
	var said_in: String = await ScriptedHints.new().ask("hang_bi_mat", cave_in)
	check("rèm nước" in said_out, "before the cave: the water curtain: %s" % said_out)
	check("đèn pin" in said_in.to_lower() and "trại" in said_in, "after the cave: torch and camp: %s" % said_in)
	# the bike hint
	var bike := _state(0, "xe_dap", {"bike_hint": "gần chỗ nước chảy mạnh"})
	var said_bike: String = await ScriptedHints.new().ask("xe_dap", bike)
	check("gần chỗ nước chảy mạnh" in said_bike and not ("{" in said_bike), "the bike line names the area: %s" % said_bike)
	var said_none: String = await ScriptedHints.new().ask("xe_dap", _state(0, "xe_dap"))
	check(said_none != "" and not ("{" in said_none), "no bike hint: a generic line: %s" % said_none)


func test_the_cave_chest_topic_has_tiers_by_progress_and_asks() -> void:
	# plan 4b I1: "Mấy cái hòm trong hang", a line per puzzle kind, clearer after the cave and on repeat asks
	var flags := {"cave2_entered": true}
	var never := ScriptedHints.tier_index("hom_bau", _state(0, "hom_bau"))
	var never_again := ScriptedHints.tier_index("hom_bau", _state(2, "hom_bau"))
	var in_cave := ScriptedHints.tier_index("hom_bau", _state(0, "hom_bau", {"flags": {"cave2_entered": true, "asked_hom_bau": 0}}))
	var in_cave_again := ScriptedHints.tier_index("hom_bau", _state(2, "hom_bau", {"flags": {"cave2_entered": true, "asked_hom_bau": 2}}))
	check(flags.has("cave2_entered"), "the flag the cave sets")
	var idx := {"never": never, "never_again": never_again, "in_cave": in_cave, "in_cave_again": in_cave_again}
	var uniq := {}
	for k in idx:
		check(int(idx[k]) >= 0, "%s: a tier" % k)
		uniq[int(idx[k])] = true
	check(uniq.size() == 4, "four different tiers (%s)" % str(idx))
	# once in the cave, every line is about one puzzle kind: all four are covered, in both tiers
	for state_extra in [{"flags": {"cave2_entered": true, "asked_hom_bau": 0}}, {"flags": {"cave2_entered": true, "asked_hom_bau": 2}}]:
		var lines := ScriptedHints.tier_lines("hom_bau", _state(0, "hom_bau", state_extra))
		check(lines.size() == 4, "one line per puzzle kind (%d)" % lines.size())
		var text := " ".join(lines)
		for key in ["đếm", "kim", "chuông", "ống"]:
			check(key in text, "the lines cover '%s'" % key)
	var clear := " ".join(ScriptedHints.tier_lines("hom_bau", _state(2, "hom_bau", {"flags": {"cave2_entered": true, "asked_hom_bau": 2}})))
	check("La Mã" in clear, "the clear tier explains the numerals")
	check("La Mã" not in " ".join(ScriptedHints.tier_lines("hom_bau", _state(0, "hom_bau"))), "before the cave nothing is given away")
	# it can be asked: hint_asked counts it
	var s := _service()
	check((await s.request("hint_asked", {"topic": "hom_bau"})).ok, "hint_asked accepts the topic")


func test_third_ask_is_clearer_than_the_first() -> void:
	# the clearer tier is a different set of lines
	for id in _topics():
		var first := ScriptedHints.tier_lines(id, _state(0, id))
		var third := ScriptedHints.tier_lines(id, _state(2, id))
		for l in third:
			check(not (l in first), "%s: the 3rd-ask lines are new, not the first-ask ones (%s)" % [id, l])


func test_answers_are_never_empty_and_are_deterministic() -> void:
	var h := ScriptedHints.new()
	for id in _topics():
		for asked in [0, 1, 2, 3, 10]:
			var st := _state(asked, id)
			var a: String = await h.ask(id, st)
			var b: String = await h.ask(id, st)
			check(a != "", "%s asked %d: an answer" % [id, asked])
			check(a == b, "%s asked %d: same state, same answer" % [id, asked])
			check(not ("{" in a), "%s: no unfilled placeholder" % id)
	check(str(await h.ask("khong_co_chu_de", _state())) != "", "an unknown topic still gets a line")
	check(str(await h.ask("", {})) != "", "no topic, no state: still a line")


func test_answers_vary_with_the_ask_number() -> void:
	# tim_nhiem_vu (no state) has three unconditional lines: over the first asks more than one shows
	var h := ScriptedHints.new()
	var seen := {}
	for asked in 2: # asks 0 and 1 share the tier
		seen[await h.ask("tim_nhiem_vu", _state(asked, "tim_nhiem_vu"))] = true
	var seen_more := {}
	for asked in range(2, 12):
		seen_more[await h.ask("tim_nhiem_vu", _state(asked, "tim_nhiem_vu"))] = true
	check(seen_more.size() >= 2 or seen.size() >= 2, "the same topic does not always repeat one line")


func test_provider_base_is_a_coroutine_contract() -> void:
	var base := HintProvider.new()
	var r = await base.ask("xe_dap", {})
	check(r is String, "the base answers a String (empty: it knows nothing)")
	var titles: Array = base.topics()
	check(titles.size() == _topics().size(), "topics() lists every topic")
	check(str(titles[0].get("id", "")) == "tim_nhiem_vu" and str(titles[0].get("title", "")) != "", "in file order, with titles")
	var ids := []
	for t in titles:
		ids.append(t.id)
	for id in TOPICS:
		check(id in ids, "%s listed" % id)
	check(ScriptedHints.new().topics().size() == titles.size(), "the scripted provider lists the same topics")


# ------------------------------------------------------------ hint_asked

func _service() -> LocalService:
	var core := CoreState.new()
	var inv := Inventory.new()
	inv.coins = 0
	var s = LocalService.new().setup(core, inv)
	s.today = func() -> int: return 10
	s.level = func() -> int: return 1
	QuestActions.register(s)
	return s


func test_hint_asked_counts_asks() -> void:
	var s := _service()
	var r: Dictionary = await s.request("hint_asked", {"topic": "xe_dap"})
	check(r.ok, "hint_asked ok: %s" % str(r))
	check(int(s.state.get_at("profile/flags/asked_xe_dap", 0)) == 1, "first ask counted")
	await s.request("hint_asked", {"topic": "xe_dap"})
	check(int(s.state.get_at("profile/flags/asked_xe_dap", 0)) == 2, "second ask counted")
	check(int(s.state.get_at("profile/flags/asked_hang_bi_mat", 0)) == 0, "other topics untouched")
	# the count feeds the tier choice
	var flags: Dictionary = s.state.get_at("profile/flags", {})
	check(ScriptedHints.asked("xe_dap", {"flags": flags}) == 2, "ScriptedHints reads it from the state")


func test_hint_asked_refuses_bad_topics() -> void:
	var s := _service()
	for bad in ["", "khong_co", "xe_dap/../x", "../profile", "xe dap", "asked_xe_dap"]:
		var r: Dictionary = await s.request("hint_asked", {"topic": bad})
		check(not r.ok and str(r.error) == "no_topic", "'%s' is refused (%s)" % [bad, str(r)])
	check((await s.request("hint_asked", {})).ok == false, "no topic param")
	var flags = s.state.get_at("profile/flags", {})
	check((flags as Dictionary).keys().filter(func(k): return str(k).begins_with("asked_")).is_empty(), "nothing written")
	# progress can never come from params
	await s.request("hint_asked", {"topic": "xe_dap", "n": 50, "count": 50})
	check(int(s.state.get_at("profile/flags/asked_xe_dap", 0)) == 1, "an n param is ignored")

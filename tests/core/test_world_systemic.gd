extends "res://tests/TestCase.gd"
# The systemic pass (2026-10-28) in the core: quests that read the world
# (state steps, alternatives, deeds done before a step came up, repair of
# impossible steps), the ecology of the enemy zones (thinning, wariness,
# regrowth, the floor quests keep, situations that rise from neglect and are
# settled by any means), the witness reputation, and that all of it survives
# a save. Headless: LocalService + the action modules, no scene.

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const WorldActions = preload("res://game/core/actions/WorldActions.gd")
const QuestRules = preload("res://game/core/QuestRules.gd")
const EcologyRules = preload("res://game/core/EcologyRules.gd")

var _day := 10


func _svc():
	var s = LocalService.new().setup(CoreState.new(), Inventory.new())
	s.today = func() -> int: return _day
	s.level = func() -> int: return 10
	s.set_meta("include_test", true)
	QuestActions.register(s)
	WorldActions.register(s)
	return s


func _have_none() -> Callable:
	return func(_i: String) -> int: return 0


func _ctx(values: Dictionary) -> Callable:
	return func(path: String, fallback = null): return values.get(path, fallback)


# ---------------------------------------------------------------- QuestRules
func test_alternatives_any_way_passes_the_step() -> void:
	var def := {"id": "x", "repeat": "once", "steps": [
		{"type": "subdue", "kind": "fox", "n": 2, "any": [{"type": "win", "target": "bay_cao"}]},
		{"type": "talk", "target": "kiem_lam"}]}
	var q: Dictionary = QuestRules.start(def, 1, _have_none()).q
	var r := QuestRules.advance(def, q, {"type": "win", "target": "bay_cao"}, _have_none())
	check(r.changed and int(r.q.step) == 1, "the trap (an alternative) passes the step at once")
	r = QuestRules.advance(def, q, {"type": "subdue", "kind": "fox"}, _have_none())
	check(int(r.q.step) == 0 and int(r.q.n) == 1, "one fox: half way")
	r = QuestRules.advance(def, r.q, {"type": "subdue", "kind": "fox"}, _have_none())
	check(int(r.q.step) == 1, "two foxes: through the other way")
	var kinds := {"id": "k", "steps": [{"type": "subdue", "kinds": ["dog", "stray"], "n": 2}]}
	q = QuestRules.start(kinds, 1, _have_none()).q
	r = QuestRules.advance(kinds, q, {"type": "subdue", "kind": "stray"}, _have_none())
	r = QuestRules.advance(kinds, r.q, {"type": "subdue", "kind": "dog"}, _have_none())
	check(r.done, "a step may take any of several kinds")


func test_state_step_passes_by_the_world_not_by_a_report() -> void:
	var def := {"id": "s", "steps": [{"type": "state", "path": "world/zones/z/pop", "op": "<=", "value": 800, "fallback": 1000}]}
	var q: Dictionary = QuestRules.start(def, 1, _have_none(), _ctx({})).q
	check(str(q.s) == "active", "the zone is full: not yet")
	var r := QuestRules.advance(def, q, {"type": "check"}, _have_none(), _ctx({"world/zones/z/pop": 900}))
	check(not r.changed, "900 is not calm yet")
	r = QuestRules.advance(def, q, {"type": "talk", "target": "anyone"}, _have_none(), _ctx({"world/zones/z/pop": 700}))
	check(r.done, "any event re-reads the world: calm now, done")
	var already: Dictionary = QuestRules.start(def, 1, _have_none(), _ctx({"world/zones/z/pop": 500}))
	check(already.done, "already true when taken: done at once")


func test_daily_steps_count_what_was_done_earlier_today() -> void:
	var daily := {"id": "d", "repeat": "daily", "steps": [{"type": "subdue", "kind": "fox", "n": 3}, {"type": "talk", "target": "kiem_lam"}]}
	var two: Dictionary = QuestRules.start(daily, 1, _have_none(), _ctx({"daily/counters/deed_subdue_fox": 2})).q
	check(int(two.step) == 0 and int(two.n) == 2, "two foxes this morning: 2 of 3 already")
	var three: Dictionary = QuestRules.start(daily, 1, _have_none(), _ctx({"daily/counters/deed_subdue_fox": 3})).q
	check(int(three.step) == 1, "three this morning: straight on to the report")
	var lifetime: Dictionary = QuestRules.start(daily, 1, _have_none(), _ctx({"world/deeds/deed_subdue_fox": 50})).q
	check(int(lifetime.n) == 0, "a daily challenge never counts earlier days (an old save is not done at once)")
	var once := {"id": "o", "repeat": "once", "steps": [{"type": "subdue", "kind": "fox", "n": 1}]}
	check(int(QuestRules.start(once, 1, _have_none(), _ctx({"daily/counters/deed_subdue_fox": 5})).q.step) == 0, "a once quest counts from when it is taken")
	var ever := {"id": "e", "repeat": "once", "steps": [{"type": "subdue", "kind": "fox", "n": 4, "credit": "ever"}]}
	check(QuestRules.start(ever, 1, _have_none(), _ctx({"world/deeds/deed_subdue_fox": 4})).done, "credit ever: a lifetime of foxes counts")
	var tagged := {"id": "t", "repeat": "daily", "steps": [{"type": "subdue", "kind": "thief", "tag": "lam_tac", "n": 1}]}
	check(int(QuestRules.start(tagged, 1, _have_none(), _ctx({"daily/counters/deed_subdue_thief": 3})).q.step) == 0, "untagged crooks never count for a tagged step")
	check(QuestRules.start(tagged, 1, _have_none(), _ctx({"daily/counters/deed_subdue_thief__lam_tac": 1})).done, "its own tag does")


func test_shipped_quests_stay_valid() -> void:
	var defs := QuestRules.defs(false)
	for id in defs:
		var steps := QuestRules.steps_of(defs[id])
		for i in steps.size():
			check(QuestRules._valid_step(steps[i], defs[id], i), "%s step %d valid" % [id, i])


# ---------------------------------------------------------------- QuestActions
func test_event_keeps_a_deed_ledger_and_a_challenge_taken_later_counts_it() -> void:
	var s = _svc()
	s.state.set_at("quests/nm_4", {"s": "done", "step": 9, "n": 0, "day": 1})
	for i in 3:
		s.request_now("quest_event", {"type": "subdue", "kind": "fox"})
	check(int(s.state.get_at("daily/counters/deed_subdue_fox", 0)) == 3, "today's foxes")
	check(int(s.state.get_at("world/deeds/deed_subdue_fox", 0)) == 3, "and all time")
	var r: Dictionary = s.request_now("quest_accept", {"id": "th_cao_ranh"})
	check(r.ok, "the fox challenge taken at noon")
	check(int(s.state.get_at("quests/th_cao_ranh/step", -1)) == 1, "the morning's three foxes count: go and report")
	s.request_now("quest_event", {"type": "subdue", "kind": "not_a_kind"})
	check(s.state.get_at("world/deeds/deed_subdue_not_a_kind", null) == null, "an unknown kind writes nothing")
	s.request_now("quest_event", {"type": "subdue", "kind": "fox", "tag": "a/b"})
	check(int(s.state.get_at("world/deeds/deed_subdue_fox", 0)) == 3, "a tag that is not a plain word writes nothing")


func test_repair_gives_back_a_lost_letter_and_drops_vanished_quests() -> void:
	var s = _svc()
	var defs := QuestRules.defs(false)
	var letter_id := ""
	for id in defs:
		var d: Dictionary = defs[id]
		for st in QuestRules.steps_of(d):
			if st is Dictionary and str(st.get("type", "")) == "deliver":
				for r in d.get("on_accept", []):
					if str(r.get("id", "")) == str(st.get("item", "")):
						letter_id = str(id)
	if letter_id == "":
		check(true, "no shipped quest hands over what it asks to deliver: nothing to repair")
	else:
		var d: Dictionary = defs[letter_id]
		var steps := QuestRules.steps_of(d)
		var di := 0
		for i in steps.size():
			if str(steps[i].get("type", "")) == "deliver":
				di = i
		s.state.set_at("quests/" + letter_id, {"s": "active", "step": di, "n": 0, "day": _day})
		var item := str(steps[di].item)
		check(s.inventory.count(item) == 0, "the letter was lost")
		s.request_now("quest_repair", {})
		check(s.inventory.count(item) >= 1, "%s: someone hands it back" % letter_id)
		s.request_now("quest_repair", {})
		check(s.inventory.count(item) == maxi(1, int(steps[di].get("n", 1))), "only what is missing, never more")
	s.state.set_at("quests/gone_from_data", {"s": "active", "step": 0, "n": 0, "day": _day})
	s.request_now("quest_repair", {})
	check((s.state.get_at("quests/gone_from_data", {}) as Dictionary).is_empty(), "a quest whose def vanished is dropped")


# ---------------------------------------------------------------- ecology
func _pest_zone() -> Dictionary:
	for z in EcologyRules.zones():
		if str(z.get("type", "")) == "field_rat":
			return z
	return {}


func test_hunting_thins_a_zone_and_makes_it_wary_and_it_grows_back() -> void:
	var s = _svc()
	var z := _pest_zone()
	check(not z.is_empty(), "a rat zone exists")
	var id := str(z.id)
	var before: Dictionary = EcologyRules.state_of(s.state.get_at("world", {}), id)
	check(int(before.pop) == EcologyRules.FULL and int(before.wary) == 0, "untouched: full and calm")
	check(s.request_now("world_subdue", {"zone": id, "kind": "field_rat"}).ok, "a rat driven off there")
	var after: Dictionary = EcologyRules.state_of(s.state.get_at("world", {}), id)
	check(int(after.pop) < EcologyRules.FULL and int(after.wary) > 0, "fewer and warier")
	check(not s.request_now("world_subdue", {"zone": id, "kind": "fox"}).ok, "a fox does not count for a rat zone")
	check(not s.request_now("world_subdue", {"zone": "nowhere", "kind": "fox"}).ok, "an unknown zone is refused")
	for i in 40:
		s.request_now("world_subdue", {"zone": id, "kind": "field_rat"})
	check(int(EcologyRules.state_of(s.state.get_at("world", {}), id).pop) == EcologyRules.FLOOR, "never wiped out")
	_day += 1
	s.request_now("world_new_day", {})
	var grown: Dictionary = EcologyRules.state_of(s.state.get_at("world", {}), id)
	check(int(grown.pop) > EcologyRules.FLOOR and int(grown.wary) < int(after.wary) + 40 * EcologyRules.WARY_HIT, "a day later: some back, calmer")
	var again: Dictionary = s.request_now("world_new_day", {})
	check((again.events as Array).is_empty(), "once a day")
	check(EcologyRules.allowed(4, EcologyRules.FLOOR) == 1 and EcologyRules.allowed(4, 1300) == 6, "spawn count follows the population")
	check(EcologyRules.respawn_minutes(180.0, 300) > EcologyRules.respawn_minutes(180.0, 1200), "a thinned zone refills slower")


func test_an_active_quest_keeps_its_animals_around() -> void:
	var s = _svc()
	s.state.set_at("quests/nm_4", {"s": "done", "step": 9, "n": 0, "day": 1})
	s.request_now("quest_accept", {"id": "th_cao_ranh"})
	var fox := ""
	for z in EcologyRules.zones():
		if str(z.get("type", "")) == "fox":
			fox = str(z.id)
			break
	for i in 40:
		s.request_now("world_subdue", {"zone": fox, "kind": "fox"})
	_day += 1
	# the challenge is daily: yesterday's is stale, so take today's again before the morning
	s.state.set_at("quests/th_cao_ranh", {"s": "active", "step": 0, "n": 0, "day": _day})
	s.request_now("world_new_day", {})
	check(int(EcologyRules.state_of(s.state.get_at("world", {}), fox).pop) >= EcologyRules.DEMAND_FLOOR, "the foxes the challenge needs come back")


func test_a_neglected_pest_zone_raises_a_situation_settled_by_any_means() -> void:
	var s = _svc()
	for d in 6: # before the intro is over nobody asks the child
		_day += 1
		s.request_now("world_new_day", {})
	var early := 0
	for id in s.state.get_at("quests", {}):
		if EcologyRules.is_situation_id(str(id)):
			early += 1
	check(early == 0, "no situation before nm_4")
	s.state.set_at("quests/nm_4", {"s": "done", "step": 9, "n": 0, "day": 1})
	var seen := ""
	for d in 8:
		_day += 1
		s.request_now("world_new_day", {})
		for id in s.state.get_at("quests", {}):
			if EcologyRules.is_situation_id(str(id)) and str(s.state.get_at("quests/%s/s" % id, "")) == "active":
				seen = str(id)
		if seen != "":
			break
	check(seen != "", "left alone for days, a pest zone overfills and the village complains")
	if seen == "":
		return
	var zone := str(s.state.get_at("quests/%s/zone" % seen, ""))
	var kind := str(EcologyRules.zone_def(zone).type)
	check(EcologyRules.PESTS.has(kind), "a pest kind")
	var def: Dictionary = QuestRules.defs(true, s.state.get_at("quests", {})).get(seen, {})
	check(not def.is_empty() and str(def.steps[0].type) == "state", "its def comes from the state: a world condition")
	check(s.request_now("quest_abandon", {"id": "nothing"}).ok == false, "abandon still checks the id")
	var coins_before: int = s.inventory.coins
	var n := 0
	while str(s.state.get_at("quests/%s/s" % seen, "")) == "active" and n < 30:
		s.request_now("world_subdue", {"zone": zone, "kind": kind}) # a blow, a fan, an arrow, a rout: all reach here
		n += 1
	check(str(s.state.get_at("quests/%s/s" % seen, "")) == "done", "the zone calmed: settled (after %d)" % n)
	check(s.inventory.coins > coins_before, "and the village pays")
	# nobody complains about the same zone again at once
	_day += 1
	s.request_now("world_new_day", {})
	check(str(s.state.get_at("quests/%s/s" % seen, "")) == "done", "settled stays settled the next day")


func test_situation_abandon_is_allowed() -> void:
	var s = _svc()
	var z := _pest_zone()
	var sid := EcologyRules.situation_id(str(z.id))
	s.state.set_at("quests/" + sid, {"s": "active", "step": 0, "n": 0, "day": _day, "zone": str(z.id), "kind": "field_rat"})
	check(s.request_now("quest_abandon", {"id": sid}).ok, "a situation can be left to others")


# ---------------------------------------------------------------- witnesses
func test_witnessed_deeds_move_the_childs_name_within_caps() -> void:
	var s = _svc()
	check(not s.request_now("witness", {"deed": "steal_cake", "seen": 2}).ok, "unknown deed refused")
	s.request_now("witness", {"deed": "rescue", "seen": 0})
	check(int(s.state.get_at("profile/reputation", 0)) == 0, "nobody saw it: nothing")
	for i in 5:
		s.request_now("witness", {"deed": "rescue", "seen": 2})
	check(int(s.state.get_at("profile/reputation", 0)) == 3, "three a day at most")
	for i in 5:
		s.request_now("witness", {"deed": "vandal", "seen": 1})
	check(int(s.state.get_at("profile/reputation", 0)) == 0, "smashing jars in front of people costs it")
	_day += 1
	s.request_now("witness", {"deed": "vandal", "seen": 1})
	check(int(s.state.get_at("profile/reputation", 0)) == -1, "a new day, a new cap")


# ---------------------------------------------------------------- save
func test_world_state_survives_a_save_and_an_old_save_upgrades() -> void:
	var s = _svc()
	var z := _pest_zone()
	s.request_now("world_subdue", {"zone": str(z.id), "kind": "field_rat"})
	s.request_now("quest_event", {"type": "subdue", "kind": "fox"})
	var c2 := CoreState.new()
	c2.from_dict(JSON.parse_string(JSON.stringify(s.state.to_dict())))
	check(int(EcologyRules.state_of(c2.get_at("world", {}), str(z.id)).pop) < EcologyRules.FULL, "the thinned zone is remembered")
	check(int(c2.get_at("world/deeds/deed_subdue_fox", 0)) == 1, "the ledger is remembered")
	var old := CoreState.new()
	var d: Dictionary = CoreState.default_data()
	d.erase("world")
	old.from_dict(d)
	check(old.get_at("world/zones", null) is Dictionary, "a save from before the world memory gets an empty one")


func test_a_villagers_memory_of_a_deed_is_saved_and_told_once() -> void:
	var Affinity = preload("res://game/life/npc/Affinity.gd")
	var a = Affinity.new()
	check(a.witness("Person_003", "vandal", 5) < 0, "a smashed jar seen: fonder no more")
	check(a.witness("Person_004", "rescue", 5) > 0, "a crook caught seen: fonder")
	check(a.witness("Person_004", "nonsense", 5) == 0, "an unknown deed does nothing")
	var b = Affinity.new()
	b.from_dict(JSON.parse_string(JSON.stringify(a.to_dict())))
	check(b.value("Person_003") == a.value("Person_003"), "fondness saved")
	check(b.take_memory_line("Person_004", 6) == Affinity.DEED_LINES.rescue, "the memory survives a save and is told at the next greeting")
	check(b.take_memory_line("Person_004", 6) == "", "told once")
	check(b.take_memory_line("Person_003", 5 + Affinity.MEMORY_DAYS + 1) == "", "forgotten after a few days")

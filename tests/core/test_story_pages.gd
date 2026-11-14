extends "res://tests/TestCase.gd"
# Plan 6 final review C1: a technique page paid by a story unlocks the technique
# exactly like a chest's page does (PageRules), surplus pages never fire the
# unlock again, and technique_items repairs a technique whose pages are complete
# but whose unlock is missing. Real LocalService with ChestActions + StoryActions.

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const ChestActions = preload("res://game/core/actions/ChestActions.gd")
const StoryActions = preload("res://game/core/actions/StoryActions.gd")
const StoryRules = preload("res://game/core/StoryRules.gd")
const PuzzleRules = preload("res://game/core/PuzzleRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")

const SEED := 4242
const SKILL := "skill_dinh_than"


func _svc():
	StoryRules.reload()
	var s = LocalService.new().setup(CoreState.new(), Inventory.new())
	s.state.set_at("profile/seed", SEED)
	s.today = func() -> int: return 7
	s.now = func() -> int: return 1000000
	ChestActions.register(s)
	StoryActions.register(s)
	return s


func _unlocked(s) -> int:
	var n := 0
	for u in s.state.get_at("profile/unlocks"):
		if str(u) == SKILL:
			n += 1
	return n


func _pages(s) -> int:
	return int(s.state.get_at("profile/pages/dinh_than", 0))


func _unlock_events(r: Dictionary) -> int:
	return (r.get("events", []) as Array).filter(func(e): return e.type == "unlock" and e.id == SKILL).size()


func _chest(s, id: String) -> Dictionary:
	var def: Dictionary = DataStore.table("chests").chests[id]
	var full := PuzzleRules.generate(str(def.puzzle), str(def.tier), [SEED, id, 0])
	var ans = null
	for k in ["_solution", "_targets", "_sequence"]:
		if full.has(k):
			ans = full[k]
			break
	return s.request_now("chest_try", {"id": id, "answer": ans})


# Puts a story on its last step with the quest of that step already done, so one
# story_step call finishes it and pays its rewards.
func _story_at_the_end(s, id: String) -> void:
	var steps := StoryRules.steps_of(StoryRules.stories(false)[id])
	var last := steps.size() - 1
	s.state.set_at("story/" + id, {"step": last, "done": false})
	if str(steps[last].get("kind", "")) == "quest":
		s.state.set_at("quests/" + StoryRules.quest_id(id, last), {"s": "done", "step": 1, "n": 0, "day": 1})


func _finish(s, id: String) -> Dictionary:
	_story_at_the_end(s, id)
	var r: Dictionary = s.request_now("story_step", {"id": id})
	check(bool(r.get("ok", false)), "%s finishes (%s)" % [id, str(r.get("error", ""))])
	return r


func _toasts(r: Dictionary) -> String:
	var out: Array = []
	for e in r.get("events", []):
		if str(e.get("type", "")) == "toast":
			out.append(str(e.text))
	return " | ".join(out)


func test_the_order_c2_c3_story_c5_unlocks_exactly_once() -> void:
	var s = _svc()
	var unlock_events := 0
	var r := _chest(s, "c2")
	check(bool(r.get("ok", false)), "c2 opens")
	unlock_events += _unlock_events(r)
	r = _chest(s, "c3")
	unlock_events += _unlock_events(r)
	check(_pages(s) >= 2 and _unlocked(s) == (1 if _pages(s) >= 3 else 0), "after c2 and c3 the pages are counted (%d)" % _pages(s))
	r = _finish(s, "cay_gao")
	unlock_events += _unlock_events(r)
	check(_pages(s) >= 3, "the story page counts (%d)" % _pages(s))
	check(_unlocked(s) == 1, "the story page that reaches the need line unlocks the skill")
	check(_toasts(r).contains("Lĩnh hội Định thân pháp!"), "and says so (%s)" % _toasts(r))
	r = _chest(s, "c5")
	check(bool(r.get("ok", false)), "c5 opens")
	unlock_events += _unlock_events(r)
	check(_unlocked(s) == 1, "the skill is unlocked once, not twice (profile/unlocks)")
	check(unlock_events == 1, "and exactly one unlock event was ever emitted (%d)" % unlock_events)


func test_the_story_page_alone_does_not_unlock_below_need() -> void:
	var s = _svc()
	var r := _finish(s, "cay_gao")
	check(_pages(s) == 1 and _unlocked(s) == 0, "one page from the story: not yet")
	check(_toasts(r).contains("(1/3)"), "it says 1/3 (%s)" % _toasts(r))
	check(not _toasts(r).contains("Lĩnh hội"), "no unlock toast")


func test_the_page_that_completes_it_comes_from_the_second_story() -> void:
	var s = _svc()
	s.state.set_at("profile/pages/dinh_than", 2)
	var r := _finish(s, "dinh_thu")
	check(_pages(s) == 3 and _unlocked(s) == 1, "2 pages + the manor legend: unlocked")
	check(_unlock_events(r) == 1, "one unlock event")


func test_surplus_story_pages_never_fire_the_unlock_again() -> void:
	var s = _svc()
	s.state.set_at("profile/pages/dinh_than", 3)
	s.state.data["profile"]["unlocks"].append(SKILL)
	var r := _finish(s, "cay_gao")
	check(_pages(s) == 4, "the page is kept (%d)" % _pages(s))
	check(_unlock_events(r) == 0 and _unlocked(s) == 1, "no second unlock")
	check(not _toasts(r).contains("Lĩnh hội"), "no second 'learnt' toast (%s)" % _toasts(r))
	check(not _toasts(r).contains("4/3"), "and no odd 4/3 count (%s)" % _toasts(r))


func test_technique_items_repairs_a_missing_unlock_once() -> void:
	var s = _svc()
	s.state.set_at("profile/pages/dinh_than", 5) # the state the bug left behind
	check(_unlocked(s) == 0, "no unlock yet")
	var r: Dictionary = s.request_now("technique_items", {})
	check(bool(r.get("ok", false)), "new_day repair runs")
	check(_unlocked(s) == 1 and _unlock_events(r) == 1, "pages >= need without the unlock: unlocked")
	check(_toasts(r).contains("Lĩnh hội Định thân pháp!"), "with its toast (%s)" % _toasts(r))
	r = s.request_now("technique_items", {})
	check(_unlocked(s) == 1 and _unlock_events(r) == 0, "idempotent: nothing the second time")
	# below the need line nothing is repaired
	var s2 = _svc()
	s2.state.set_at("profile/pages/dinh_than", 2)
	s2.request_now("technique_items", {})
	check(_unlocked(s2) == 0, "2 of 3 pages: no unlock")


func test_the_repair_also_gives_a_lost_weapon_technique() -> void:
	var s = _svc()
	s.state.set_at("profile/pages/quat_ba_tieu", 1)
	s.request_now("technique_items", {})
	check((s.state.get_at("profile/unlocks") as Array).has("weapon_quat_ba_tieu"), "the fan technique is unlocked")
	check(s.inventory.count("quat_ba_tieu") == 1, "and the fan is in the bag once")
	s.request_now("technique_items", {})
	check(s.inventory.count("quat_ba_tieu") == 1, "not twice")

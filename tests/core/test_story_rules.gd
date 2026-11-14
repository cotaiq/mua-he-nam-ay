extends "res://tests/TestCase.gd"

const StoryRules = preload("res://game/core/StoryRules.gd")
const StoryActions = preload("res://game/core/actions/StoryActions.gd")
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
	StoryActions.register(s)
	s.set_meta("include_test", true)
	return s


func _good() -> Dictionary:
	return {
		"version": 1, "id": "g", "title": "T", "chapter": 1, "requires": {},
		"cast": {"ong_lao": {"name": "Ông lão"}},
		"steps": [
			{"id": "a", "kind": "bedtime", "scene": "sb", "quest": null},
			{"id": "b", "kind": "quest", "quest": {"title": "Q", "steps": [{"type": "talk", "target": "me", "text": "x"}], "rewards": []}, "on_start": "d1", "on_done": "cs"},
			{"id": "c", "kind": "cutscene", "scene": "cs", "rewards": [{"kind": "xu", "id": "", "n": 5}]},
		],
		"dialogues": {"d1": [{"who": "teo", "text": "Ê"}, {"who": "ong_lao", "text": "Chào"}]},
		"scenes": {
			"sb": {"type": "storybook", "pages": [{"art": "x", "text": "Ngày xưa"}], "narrator_end": "Hết"},
			"cs": {"type": "cutscene", "shots": [{"cam": [0, 1, 2], "look": [0, 1, 0], "t": 4.0, "text": "t", "who": "narrator"}]},
		},
	}


func _has(problems: Array, needle: String) -> bool:
	return "\n".join(problems).contains(needle)


func test_validate_good_and_bad() -> void:
	var p := StoryRules.validate(_good())
	check(p.is_empty(), "good story has no problems: %s" % str(p))
	var d := _good()
	d.erase("id")
	check(_has(StoryRules.validate(d), "id"), "missing id caught")
	d = _good()
	d.dialogues.d1[0].who = "la_hoac"
	check(_has(StoryRules.validate(d), "la_hoac"), "unknown who caught")
	d = _good()
	d.steps[1].quest.steps = []
	check(_has(StoryRules.validate(d), "steps"), "quest step without steps caught")
	d = _good()
	d.steps[0].kind = "nhay_mua"
	check(_has(StoryRules.validate(d), "nhay_mua"), "unknown kind caught")
	d = _good()
	d.steps[0].scene = "khong_co"
	check(_has(StoryRules.validate(d), "khong_co"), "missing scene caught")
	d = _good()
	d.steps[1].on_start = "khong_co_hoi_thoai"
	check(_has(StoryRules.validate(d), "khong_co_hoi_thoai"), "missing on_start target caught")
	d = _good()
	d.steps[1].id = "a"
	check(_has(StoryRules.validate(d), "duplicate"), "duplicate step id caught")
	d = _good()
	d.steps[0]["rewards"] = [{"kind": "xu", "id": "", "n": 1}]
	check(_has(StoryRules.validate(d), "rewards"), "rewards on a non-last step caught")
	d = _good()
	d.steps[1].quest.rewards = [{"kind": "xu", "id": "", "n": 1}]
	check(_has(StoryRules.validate(d), "rewards"), "rewards inside a quest object caught")
	d = _good()
	d.scenes.cs.shots[0].cam = [1, 2]
	check(_has(StoryRules.validate(d), "cam"), "bad cam caught")
	d = _good()
	d.steps = []
	check(_has(StoryRules.validate(d), "steps"), "no steps caught")
	d = _good()
	d.scenes.sb.pages = []
	check(_has(StoryRules.validate(d), "pages"), "storybook without pages caught")
	check(not StoryRules.validate({}).is_empty(), "empty def rejected")


func test_party_and_hint_fields_are_validated() -> void:
	var d := _good()
	d.steps[1]["party"] = true
	d.steps[1]["hint"] = {"hoa": "Đếm số bậc thang.", "ti": ["Ối!", "Tối quá!"]}
	check(StoryRules.validate(d).is_empty(), "party + hint object accepted: %s" % str(StoryRules.validate(d)))
	d.steps[1]["hint"] = "Hoa nói câu này."
	check(StoryRules.validate(d).is_empty(), "a plain string hint accepted")
	d.steps[1]["hint"] = ["Một", "Hai"]
	check(StoryRules.validate(d).is_empty(), "a list of texts accepted")
	d = _good()
	d.steps[1]["party"] = "yes"
	check(_has(StoryRules.validate(d), "party"), "party as a string refused")
	d = _good()
	d.steps[1]["hint"] = {"hao": "Sai tên bạn."}
	check(_has(StoryRules.validate(d), "hao"), "a misspelt friend id is reported")
	d = _good()
	d.steps[1]["hint"] = {"hoa": 5}
	check(_has(StoryRules.validate(d), "hoa"), "a number as a hint text refused")
	d = _good()
	d.steps[1]["hint"] = 7
	check(_has(StoryRules.validate(d), "hint"), "a number as the hint refused")
	d = _good()
	d.steps[1]["hint"] = {}
	check(_has(StoryRules.validate(d), "empty"), "an empty hint object refused")
	d = _good()
	d.steps[1]["hint"] = ["Một", ""]
	check(_has(StoryRules.validate(d), "hint"), "an empty text in the list refused")


func test_stories_data_valid() -> void:
	var t := StoryRules.stories(true)
	check(t.has("test_story"), "test story loaded")
	check(not StoryRules.stories().has("test_story"), "test story hidden by default")
	var bad := DataStore.problems().filter(func(x: String) -> bool: return x.begins_with("stories"))
	check(bad.is_empty(), "story tables valid: %s" % str(bad))


func test_datastore_reports_bad_story_quests() -> void:
	var d := _good()
	d.steps[1].quest.steps = [{"type": "collect", "item": "khong_co_mon_nay", "n": 1}]
	d.steps[2].rewards = [{"kind": "item", "id": "khong_co_mon_nay2", "n": 1}]
	var p := DataStore.story_problems_in({"stories/g": d})
	check(_has(p, "khong_co_mon_nay"), "bad item in a story quest reported: %s" % str(p))
	check(_has(p, "khong_co_mon_nay2"), "bad reward item reported")
	d = _good()
	d.id = "khac"
	check(_has(DataStore.story_problems_in({"stories/g": d}), "file name"), "id must match the file name")
	d = _good()
	d.requires = {"done_quests": ["khong_co_nv"], "stories_done": ["khong_co_truyen"]}
	p = DataStore.story_problems_in({"stories/g": d})
	check(_has(p, "khong_co_nv") and _has(p, "khong_co_truyen"), "unknown requires reported: %s" % str(p))
	check(DataStore.story_problems_in({"stories/g": _good()}).is_empty(), "good story passes DataStore")


func test_quest_def_and_merge() -> void:
	var def: Dictionary = StoryRules.stories(true).test_story
	var qd := StoryRules.quest_def(def, 1)
	check(str(qd.get("id", "")) == "story_test_story_1", "generated id %s" % str(qd.get("id")))
	check(str(qd.get("giver", "")) == "story" and bool(qd.get("auto", false)) and str(qd.get("repeat", "")) == "once", "giver/auto/repeat")
	check(QuestRules.steps_of(qd).size() == 1, "steps carried")
	check((qd.get("rewards", [1]) as Array).is_empty(), "generated quests carry no rewards of their own")
	check(StoryRules.quest_def(def, 0).is_empty(), "a bedtime step has no quest")
	check(StoryRules.quest_def(def, 99).is_empty(), "out of range has no quest")
	check(QuestRules.defs(true).has("story_test_story_1"), "QuestRules.defs merges story quests")
	check(not QuestRules.defs().has("story_test_story_1"), "test story quests hidden by default")
	var problems := DataStore.quest_problems_in({"stories/test_story": {"quests": [qd]}})
	check(problems.is_empty(), "generated quest passes the quest checks: %s" % str(problems))


func test_available_and_current_step() -> void:
	var stories := {
		"b": {"id": "b", "chapter": 2, "requires": {}},
		"a": {"id": "a", "chapter": 1, "requires": {"done_quests": ["nm_4"]}},
		"c": {"id": "c", "chapter": 1, "requires": {"stories_done": ["z"]}},
		"d": {"id": "d", "chapter": 1, "requires": {}},
	}
	var av := StoryRules.available(stories, {}, {})
	check(av == ["d", "b"], "requires respected, chapter then file order: %s" % str(av))
	var qs := {"nm_4": {"s": "done"}}
	av = StoryRules.available(stories, {}, qs)
	check(av == ["a", "d", "b"], "quest done opens a: %s" % str(av))
	av = StoryRules.available(stories, {"z": {"step": 1, "done": true}, "d": {"step": 0, "done": false}}, qs)
	check(av == ["a", "c", "b"], "started ones are not available, story done opens c: %s" % str(av))
	var def: Dictionary = StoryRules.stories(true).test_story
	var cur := StoryRules.current_step(def, {"step": 1, "done": false})
	check(str(cur.get("kind", "")) == "quest" and int(cur.get("index", -1)) == 1, "current step is the quest: %s" % str(cur))
	check(StoryRules.current_step(def, {"step": 3, "done": true}).is_empty(), "done story has no current step")
	check(StoryRules.current_step(def, {}).is_empty(), "not started has no current step")


func test_full_run_through_service() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("story_start", {"id": "nope"})
	check(not r.ok and r.error == "no_story", "unknown story")
	r = s.request_now("story_step", {"id": "test_story"})
	check(not r.ok and r.error == "not_started", "step before start")
	r = s.request_now("story_start", {"id": "test_story"})
	check(r.ok, "start: %s" % str(r))
	check(s.state.get_at("story/test_story", {}) == {"step": 0, "done": false}, "state at step 0")
	r = s.request_now("story_start", {"id": "test_story"})
	check(not r.ok and r.error == "started", "cannot start twice")
	# bedtime: the client reports it was seen
	r = s.request_now("story_step", {"id": "test_story"})
	check(r.ok, "bedtime seen: %s" % str(r))
	check(int(s.state.get_at("story/test_story/step", -1)) == 1, "at the quest step")
	var q = s.state.get_at("quests/story_test_story_1", {})
	check(q is Dictionary and str(q.get("s", "")) == "active", "the quest was started by the story: %s" % str(q))
	# the quest is not finished yet
	r = s.request_now("story_step", {"id": "test_story"})
	check(not r.ok and r.error == "not_ready", "quest not finished: %s" % str(r))
	check(int(s.state.get_at("story/test_story/step", -1)) == 1, "still at step 1")
	# forged params cannot skip it
	r = s.request_now("story_step", {"id": "test_story", "step": 1, "done": true, "s": "done"})
	check(not r.ok and r.error == "not_ready", "forged params do not skip: %s" % str(r))
	check(int(s.state.get_at("story/test_story/step", -1)) == 1, "still at step 1 after the forged call")
	r = s.request_now("quest_event", {"type": "talk", "target": "me"})
	check(r.ok, "quest_event")
	check(str(s.state.get_at("quests/story_test_story_1/s", "")) == "done", "quest done")
	r = s.request_now("story_step", {"id": "test_story", "step": 0})
	check(not r.ok and r.error == "wrong_step", "stale step index refused")
	r = s.request_now("story_step", {"id": "test_story"})
	check(r.ok, "quest step passes: %s" % str(r))
	check(int(s.state.get_at("story/test_story/step", -1)) == 2 and not bool(s.state.get_at("story/test_story/done", true)), "at the cutscene")
	# last step: the cutscene is seen, so done + rewards + unlock
	var before: int = int(s.inventory.coins)
	r = s.request_now("story_step", {"id": "test_story", "step": 2})
	check(r.ok, "cutscene seen: %s" % str(r))
	check(bool(s.state.get_at("story/test_story/done", false)), "story done")
	check("story_test_story" in s.state.data.profile.unlocks, "unlock recorded")
	check(int(s.inventory.coins) == before + 5, "last step reward granted (%d -> %d)" % [before, int(s.inventory.coins)])
	r = s.request_now("story_step", {"id": "test_story"})
	check(not r.ok and r.error == "done", "step after done")
	r = s.request_now("story_start", {"id": "test_story"})
	check(not r.ok, "cannot restart a finished story")


func test_test_story_hidden_without_meta() -> void:
	var s = _svc()
	s.remove_meta("include_test")
	var r: Dictionary = s.request_now("story_start", {"id": "test_story"})
	check(not r.ok and r.error == "no_story", "test story is not startable in a real game")


func test_requires_gate_start() -> void:
	var gated := {"id": "gated", "chapter": 1, "requires": {"done_quests": ["t_a"]}}
	check(StoryRules.available({"gated": gated}, {}, {}).is_empty(), "locked without the quest")
	check(StoryRules.requires_met(gated, {}, {"t_a": {"s": "done"}}), "requires met once the quest is done")
	check(not StoryRules.requires_met(gated, {}, {"t_a": {"s": "active"}}), "an active quest does not count")


func test_story_quest_cannot_be_accepted_by_hand() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("quest_accept", {"id": "story_test_story_1"})
	check(not r.ok and r.error == "auto", "story quest refused before the story starts: %s" % str(r))
	check(s.state.get_at("quests/story_test_story_1", {}).is_empty(), "nothing written")


func test_real_story_cannot_require_test_only() -> void:
	var d := _good()
	d.requires = {"done_quests": ["story_test_story_1"], "stories_done": ["test_story"]}
	var p := DataStore.story_problems_in({"stories/g": d, "stories/test_story": DataStore.table("stories/test_story")})
	check(_has(p, "test-only quest") and _has(p, "test-only story"), "test-only requires reported: %s" % str(p))
	d["test_only"] = true
	p = DataStore.story_problems_in({"stories/g": d, "stories/test_story": DataStore.table("stories/test_story")})
	check(not _has(p, "test-only"), "a test story may require test content")


func test_story_cache_is_stable_and_reloadable() -> void:
	var a := StoryRules.quest_defs(true)
	check(a == StoryRules.quest_defs(true), "cached defs are the same object")
	StoryRules.reload()
	check(StoryRules.quest_defs(true).has("story_test_story_1"), "rebuilt after reload")

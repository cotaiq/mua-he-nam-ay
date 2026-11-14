extends "res://tests/TestCase.gd"
# Plan 6, Task S6: the first village legend, "Bóng áo trắng dưới gốc gạo"
# (assets/data/stories/cay_gao.json) and its scene rules (game/story/props/*).
# The data checks are the whole legend; the scripted run walks its five steps
# through LocalService + QuestTracker + StoryRunner fakes (no frames).

const StoryRules = preload("res://game/core/StoryRules.gd")
const QuestRules = preload("res://game/core/QuestRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const Items = preload("res://game/life/shops/Items.gd")
const Places = preload("res://game/Places.gd")
const QuestTracker = preload("res://game/quest/QuestTracker.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const StoryActions = preload("res://game/core/actions/StoryActions.gd")
const StoryRunner = preload("res://game/story/StoryRunner.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const CayGao = preload("res://game/story/props/CayGao.gd")
const NhaBia = preload("res://game/story/props/NhaBia.gd")
const WhiteLady = preload("res://game/story/props/WhiteLady.gd")

const ID := "cay_gao"
# the dialogues the props play when the child talks to a person or reads the stele
const PROP_DIALOGUES := ["cu_tu_thuong", "cu_tu_ke", "cu_tu_sau", "cu_nam_thuong", "cu_nam_ke", "cu_nam_sau",
	"ba_lua_khoc", "ba_lua_chua_hieu", "ba_lua_di_cung", "ba_lua_sau", "bia_doc", "thap_huong", "hoc_cay", "manh_giay"]


func _def() -> Dictionary:
	var t: Dictionary = DataStore.table("stories/" + ID)
	return t


func _cast_ids(def: Dictionary) -> Array:
	var out: Array = StoryRules.WHO.duplicate()
	var cast = def.get("cast", {})
	if cast is Dictionary:
		out.append_array(cast.keys())
	return out


func _quest_steps(def: Dictionary) -> Array:
	var out: Array = []
	for st in StoryRules.steps_of(def):
		if st is Dictionary and st.get("quest") is Dictionary:
			out.append_array(st.quest.steps)
	return out


# ------------------------------------------------------------ the data

func test_the_story_exists_and_validates_clean() -> void:
	var def := _def()
	check(not def.is_empty(), "assets/data/stories/cay_gao.json is loaded")
	if def.is_empty():
		return
	check(StoryRules.validate(def).is_empty(), "StoryRules.validate: %s" % str(StoryRules.validate(def)))
	check(DataStore.story_problems_in({"stories/" + ID: def}).is_empty(), "DataStore story checks: %s" % str(DataStore.story_problems_in({"stories/" + ID: def})))
	check(StoryRules.stories(false).has(ID), "a real story (not test-only), so the runner can start it")
	check(not bool(def.get("test_only", false)), "not test_only")


func test_requires_the_end_of_the_intro_and_has_five_steps() -> void:
	var def := _def()
	var req: Dictionary = def.get("requires", {})
	check(req.get("done_quests", []) == ["nm_4"], "requires the end of the intro (nm_4)")
	var steps := StoryRules.steps_of(def)
	check(steps.size() == 5, "five steps (got %d)" % steps.size())
	if steps.size() != 5:
		return
	var kinds: Array = []
	for s in steps:
		kinds.append(str(s.kind))
	check(kinds == ["bedtime", "quest", "quest", "quest", "quest"], "bedtime, curious night, investigation, face to face, making it right: %s" % str(kinds))
	for i in [1, 3, 4]:
		check(bool(steps[i].get("night_only", false)), "step %d happens at night (compass only 19:00-05:00)" % i)
	check(not bool(steps[2].get("night_only", false)), "the investigation is done by day")
	for i in 4:
		check(not steps[i].has("rewards") or (steps[i].rewards as Array).is_empty(), "no rewards before the last step (%d)" % i)
	check((steps[4].rewards as Array).size() >= 3, "the last step pays: album stamp, a secret-book page, xp ...")
	var kinds_paid: Array = []
	for r in steps[4].rewards:
		kinds_paid.append(str(r.kind))
	check("page" in kinds_paid and "stamp" in kinds_paid, "an album stamp and one secret-book page")


func test_every_speaker_is_a_fixed_speaker_or_in_the_cast() -> void:
	var def := _def()
	var ok := _cast_ids(def)
	for dn in def.get("dialogues", {}):
		for line in def.dialogues[dn]:
			check(str(line.who) in ok, "dialogue %s: speaker %s" % [dn, str(line.who)])
	for sn in def.get("scenes", {}):
		var sc: Dictionary = def.scenes[sn]
		for shot in sc.get("shots", []):
			check(not shot.has("who") or str(shot.who) in ok, "scene %s: speaker %s" % [sn, str(shot.get("who", ""))])
	for c in ["ba_lua", "cu_tu", "cu_nam"]:
		check(def.get("cast", {}).has(c), "the cast has %s" % c)


func _place_ids() -> Dictionary:
	var out := {}
	for k in Places._load().get("points", {}):
		out[str(k)] = true
	for e in DataStore.table("givers").get("givers", []):
		if e is Dictionary:
			out[str(e.get("id", ""))] = true
	return out


func test_every_target_is_a_place_or_a_giver() -> void:
	var known := _place_ids()
	var def := _def()
	for st in _quest_steps(def):
		var type := str(st.get("type", ""))
		if type in ["talk", "go_to", "deliver"] or str(st.get("target", "")) != "":
			check(known.has(str(st.get("target", ""))), "step %s: target '%s' is a place or a giver" % [type, str(st.get("target", ""))])
		if type == "collect":
			check(Items.has(str(st.item)), "collect item %s exists" % str(st.item))
	for p in ["cay_gao", "nha_bia", "cu_tu", "cu_nam", "ba_lua", "bia_da", "huong", "manh_thu_1", "manh_thu_2", "manh_thu_3"]:
		check(Places._load().get("points", {}).has(p), "places.json has %s" % p)


func test_the_letter_pieces_are_an_unsellable_quest_item() -> void:
	check(Items.has("manh_thu"), "manh_thu exists")
	var d: Dictionary = Items.DATA.get("manh_thu", {})
	check(str(d.get("kind", "")) == "quest" and d.get("sellable", true) == false, "a quest item that cannot be sold")
	check(int(d.get("stack", 0)) >= 3, "the bag holds all three pieces")
	var n := 0
	for st in _quest_steps(_def()):
		if str(st.get("type", "")) == "collect" and str(st.get("item", "")) == "manh_thu":
			n = int(st.n)
	check(n == 3, "the quest asks for three pieces (got %d)" % n)


func test_the_props_dialogues_exist_and_are_gentle() -> void:
	var def := _def()
	for d in PROP_DIALOGUES:
		check(def.get("dialogues", {}).has(d), "dialogue %s is in the story" % d)
	# nothing violent or political in the words
	var banned := ["máu", "xác", "chết", "giết", "súng", "bom", "đạn", "đảng", "chính trị", "địch", "quân thù"]
	var text := JSON.stringify(def).to_lower()
	for w in banned:
		check(not ((" " + w + " ") in text.replace(",", " ").replace(".", " ")), "no '%s' in the words" % w)


func test_the_closing_line_is_the_narrators() -> void:
	var def := _def()
	var found := false
	for sn in def.get("scenes", {}):
		for shot in def.scenes[sn].get("shots", []):
			if str(shot.get("who", "")) == "narrator" and "thủy chung" in str(shot.get("text", "")):
				found = true
	check(found, "the grown-up narrator closes with the word 'thủy chung' in the last cutscene")
	var last: Dictionary = StoryRules.steps_of(def)[4]
	var sc: Dictionary = def.scenes[str(last.on_done)]
	var shots: Array = sc.shots
	check("thủy chung" in str(shots[shots.size() - 1].text), "it is the very last shot")


func test_cutscene_cameras_stay_near_the_tree_and_the_memorial() -> void:
	var tree := Places.point("cay_gao")
	var bia := Places.point("nha_bia")
	var def := _def()
	for sn in def.get("scenes", {}):
		var sc: Dictionary = def.scenes[sn]
		for shot in sc.get("shots", []):
			var cam := Vector3(float(shot.cam[0]), float(shot.cam[1]), float(shot.cam[2]))
			var d: float = minf(Vector2(cam.x - tree.x, cam.z - tree.z).length(), Vector2(cam.x - bia.x, cam.z - bia.z).length())
			check(d < 30.0, "scene %s: a camera %.0f m from the tree and the memorial" % [sn, d])
			check(cam.y > 0.3 and cam.y < 15.0, "scene %s: camera height %.1f" % [sn, cam.y])


# ------------------------------------------------------------ the scene rules

func test_the_tree_blooms_in_spring_and_early_summer_or_once_the_story_is_done() -> void:
	check(CayGao.blooming("tet", false, false), "Tết: red blossoms")
	check(CayGao.blooming("mua_he", false, false), "early summer: red blossoms")
	check(not CayGao.blooming("lua_chin", false, false), "ripe-rice season: green")
	check(not CayGao.blooming("trung_thu", false, false), "mid-autumn: green")
	check(CayGao.blooming("lua_chin", true, false), "the story is done: it blooms for good")
	check(CayGao.blooming("trung_thu", false, true), "the finale: it blooms for the falling petals")


func test_the_white_lady_shows_at_night_only() -> void:
	check(WhiteLady.night_visible(19.0 * 60.0), "19:00")
	check(WhiteLady.night_visible(23.0 * 60.0 + 30.0), "23:30")
	check(WhiteLady.night_visible(2.0 * 60.0), "02:00")
	check(WhiteLady.night_visible(4.0 * 60.0 + 59.0), "04:59")
	check(not WhiteLady.night_visible(5.0 * 60.0), "05:00")
	check(not WhiteLady.night_visible(12.0 * 60.0), "noon")
	check(not WhiteLady.night_visible(18.0 * 60.0 + 45.0), "18:45")


func _q(id: String, s: String, step := 0) -> Dictionary:
	return {"quests": {id: {"s": s, "step": step}}, "story": {}}


func test_what_the_white_lady_does_follows_the_legend() -> void:
	var q3 := "story_cay_gao_3"
	var q4 := "story_cay_gao_4"
	check(WhiteLady.lady_talk({"quests": {}, "story": {}}) == "khoc", "before the investigation ends she only weeps")
	check(WhiteLady.lady_talk(_q("story_cay_gao_2", "active", 1)) == "chua_hieu", "while asking around: not yet")
	check(WhiteLady.lady_talk(_q(q3, "active")) == "gap", "the face to face")
	check(WhiteLady.lady_talk(_q(q4, "active", 0)) == "chua_hieu", "she waits until the child found the name")
	check(WhiteLady.lady_talk(_q(q4, "active", 1)) == "moi", "the child asks her to come along")
	check(WhiteLady.lady_talk(_q(q4, "active", 2)) == "di_cung", "on the way")
	check(WhiteLady.lady_talk({"quests": {}, "story": {"cay_gao": {"step": 5, "done": true}}}) == "sau", "after the story")
	check(WhiteLady.lady_place(_q(q4, "active", 0)) == "tree", "she sits at the tree ...")
	check(WhiteLady.lady_place(_q(q4, "active", 1)) == "tree", "... until she is asked")
	check(WhiteLady.lady_place(_q(q4, "active", 2)) == "follow", "then she follows the child")
	check(WhiteLady.lady_place(_q(q4, "active", 3)) == "memorial", "and waits by the incense bowl")
	check(WhiteLady.lady_place({"quests": {q4: {"s": "done", "step": 4}}, "story": {}}) == "memorial", "at rest after the incense")
	check(WhiteLady.lady_place({"quests": {}, "story": {"cay_gao": {"step": 5, "done": true}}}) == "memorial", "she stays at the memorial once the story is done")
	check(WhiteLady.elder_talk("cu_tu", _q("story_cay_gao_2", "active", 0)) == "ke", "the first elder tells at step 0 of the investigation")
	check(WhiteLady.elder_talk("cu_nam", _q("story_cay_gao_2", "active", 1)) == "ke", "the second at step 1")
	check(WhiteLady.elder_talk("cu_nam", _q("story_cay_gao_2", "active", 0)) == "thuong", "not before it is her turn")
	check(WhiteLady.elder_talk("cu_tu", {"quests": {}, "story": {"cay_gao": {"step": 5, "done": true}}}) == "sau", "thanks once it is over")
	check(WhiteLady.elder_talk("cu_tu", {"quests": {}, "story": {}}) == "thuong", "small talk before")


func test_the_memorial_carries_the_husbands_name() -> void:
	var names: Array = NhaBia.names()
	check(names.size() >= 8, "a stele with a list of names (got %d)" % names.size())
	check(NhaBia.HUSBAND in names, "his name is carved on it")
	var seen := {}
	for n in names:
		check(not seen.has(n), "no name twice: %s" % n)
		seen[n] = true
	check(NhaBia.HEADING != "", "a heading of gratitude")


# ------------------------------------------------------------ the scripted run

class FakeHome:
	extends Node
	signal slept


class FakeGame:
	extends Node
	signal new_day(season)
	var movement_locked := false
	var core = CoreState.new()
	var inventory
	var service
	var quest_tracker
	var camera: Camera3D
	var hud = null
	var home = null
	var shop_panel = null
	var puzzle_host = null


func _root() -> Node:
	return Engine.get_main_loop().root


func _game() -> FakeGame:
	StoryRules.reload()
	var defs := StoryRules.stories(false)
	for k in defs.keys():
		if str(k) != ID:
			defs.erase(k) # other legends (other lanes) must not start first
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return 10
	g.service.level = func() -> int: return 1
	QuestActions.register(g.service)
	StoryActions.register(g.service)
	_root().add_child(g)
	g.camera = Camera3D.new()
	g.add_child(g.camera)
	g.camera.current = true
	g.quest_tracker = QuestTracker.new().setup(g)
	g.add_child(g.quest_tracker)
	g.home = FakeHome.new()
	g.add_child(g.home)
	return g


func _st(g, key := "step") -> int:
	return int(g.core.get_at("story/%s/%s" % [ID, key], -1))


func _qs(g, i: int) -> String:
	return str(g.core.get_at("quests/story_%s_%d/s" % [ID, i], ""))


func _say(g, event: Dictionary) -> void:
	g.quest_tracker.notify(event)
	await g.quest_tracker.flush()


func _skip_all(r) -> void:
	var guard := 0
	while r.ui_busy() and guard < 40:
		guard += 1
		if r.storybook != null and r.storybook.is_playing():
			r.storybook.skip()
		elif r.cutscene != null and r.cutscene.is_playing():
			r.cutscene.skip()
		elif r.dialogue != null and r.dialogue.is_playing():
			r.dialogue.skip()
		else:
			break


func test_a_full_scripted_run_of_the_five_steps() -> void:
	var g := _game()
	var r = StoryRunner.new()
	g.add_child(r)
	r.setup(g)
	r.kick()
	check(_st(g, "step") == -1, "nothing starts before the intro is over")
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	r.kick()
	check(_st(g) == 0, "after nm_4 the legend starts on the bedtime story (step %d)" % _st(g))
	g.home.slept.emit()
	check(r.storybook != null and r.storybook.is_playing(), "Grandma tells it after the child sleeps")
	_skip_all(r)
	check(_st(g) == 1 and _qs(g, 1) == "active", "step 1: the night quest is active (step %d)" % _st(g))
	_skip_all(r) # the friends' dare (on_start)
	await _say(g, {"type": "talk", "target": "cay_gao"})
	_skip_all(r) # they see the white figure (on_done)
	check(_qs(g, 1) == "done" and _st(g) == 2 and _qs(g, 2) == "active", "step 2: the investigation begins (step %d)" % _st(g))
	for who in ["cu_tu", "cu_nam", "truong_thon"]:
		await _say(g, {"type": "talk", "target": who})
	check(_qs(g, 2) == "active", "still looking for the letter")
	g.inventory.add("manh_thu", 3)
	g.quest_tracker.tick(1.0)
	await g.quest_tracker.flush()
	_skip_all(r) # the letter is read (on_done)
	check(_qs(g, 2) == "done" and _st(g) == 3 and _qs(g, 3) == "active", "step 3: face to face (step %d)" % _st(g))
	await _say(g, {"type": "talk", "target": "ba_lua"})
	check(r.cutscene != null and r.cutscene.is_playing(), "her story is a cutscene")
	_skip_all(r)
	check(_st(g) == 4 and _qs(g, 4) == "active", "step 4: making it right (step %d)" % _st(g))
	check(g.inventory.coins == 0, "nothing paid yet")
	for ev in [{"type": "talk", "target": "bia_da"}, {"type": "talk", "target": "ba_lua"}, {"type": "go_to", "target": "nha_bia"}, {"type": "talk", "target": "huong"}]:
		check(_qs(g, 4) == "active", "still on the last quest before %s" % str(ev))
		await _say(g, ev)
	check(_qs(g, 4) == "done", "the incense is lit")
	check(r.cutscene != null and r.cutscene.is_playing(), "the blossoms fall in a cutscene")
	_skip_all(r)
	check(bool(g.core.get_at("story/%s/done" % ID, false)), "the legend is done")
	var xu: int = g.inventory.coins
	check(xu > 0, "xu paid (got %d)" % xu)
	check(int(g.core.get_at("profile/pages/dinh_than", 0)) == 1, "one secret-book page")
	check(int(g.core.get_at("season/stamps", 0)) >= 1, "an album stamp")
	# once only
	var again = await g.service.request("story_step", {"id": ID})
	check(not bool(again.get("ok", false)), "no second payment")
	r.kick()
	check(g.inventory.coins == xu, "the coins are the same after another look")
	check(not r.ui_busy(), "no UI left")
	StoryRules.reload()
	g.free()


func test_the_night_quests_are_marked_night_only() -> void:
	var defs := StoryRules.quest_defs(false)
	for i in [1, 3, 4]:
		check(bool(defs.get("story_%s_%d" % [ID, i], {}).get("night_only", false)), "quest %d shows its compass at night only" % i)
	check(not bool(defs.get("story_%s_2" % ID, {}).get("night_only", true)), "the investigation shows it by day too")


func test_the_friends_walk_with_the_child_on_the_night_of_the_dare_and_give_hints() -> void:
	var steps := StoryRules.steps_of(_def())
	check(bool(steps[1].get("party", false)), "the three friends come along the night of the dare")
	for i in [2, 3, 4]:
		check(not bool(steps[i].get("party", false)), "step %d: the child goes alone" % i)
	for i in [1, 2, 3, 4]:
		var h = steps[i].get("hint")
		check(h is String or h is Dictionary, "step %d has a hint from the friends" % i)
	check(steps[2].hint is Dictionary and steps[2].hint.has("ti") and steps[2].hint.has("hoa"), "the investigation hint is split between Tí and Hoa")


func test_the_white_figure_cannot_be_met_by_day_or_by_a_plain_walk() -> void:
	var active := {"quests": {"story_cay_gao_1": {"s": "active", "step": 0}}, "story": {}}
	check(not WhiteLady.sees_lady(12.0 * 60.0, 2.0, active), "at 12:00 next to the tree: nothing")
	check(not WhiteLady.sees_lady(18.0 * 60.0 + 45.0, 2.0, active), "at 18:45 she is not out yet")
	check(WhiteLady.sees_lady(21.0 * 60.0, 5.0, active), "at 21:00 near the tree: she is seen")
	check(WhiteLady.sees_lady(3.0 * 60.0, 5.0, active), "at 03:00 too")
	check(not WhiteLady.sees_lady(21.0 * 60.0, 25.0, active), "far from the tree: no")
	check(not WhiteLady.sees_lady(21.0 * 60.0, 5.0, {"quests": {}, "story": {}}), "not while the quest is not on")
	# and the quest itself does not answer to walking: only to the prop's talk event
	var g := _game()
	var r = StoryRunner.new()
	g.add_child(r)
	r.setup(g)
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	g.core.set_at("story/cay_gao", {"step": 1, "done": false})
	g.core.set_at("quests/story_cay_gao_1", {"s": "active", "step": 0, "n": 0, "day": 1})
	await _say(g, {"type": "go_to", "target": "cay_gao"})
	check(_qs(g, 1) == "active", "a go_to near the tree (any hour) does not finish the night quest")
	await _say(g, {"type": "talk", "target": "cay_gao"})
	check(_qs(g, 1) == "done", "the prop's talk event does")
	_skip_all(r)
	StoryRules.reload()
	g.free()


func test_the_finale_starts_within_three_seconds_of_the_incense_dialogue() -> void:
	var g := _game()
	var r = StoryRunner.new()
	g.add_child(r)
	r.setup(g)
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	for i in 3:
		g.core.set_at("quests/story_cay_gao_%d" % (i + 1), {"s": "done", "step": 9, "n": 0, "day": 1})
	g.core.set_at("quests/story_cay_gao_4", {"s": "active", "step": 3, "n": 0, "day": 1})
	g.core.set_at("story/cay_gao", {"step": 4, "done": false})
	var def: Dictionary = StoryRules.stories(false)[ID]
	# the incense: the side dialogue is up, the last talk finishes the quest, then the dialogue is closed
	var said: Array = [false]
	var play := func() -> void:
		said[0] = await r.say(def.dialogues.thap_huong, def.cast)
	play.call()
	check(r.ui_busy() and r.dialogue != null and r.dialogue.is_playing(), "the side dialogue is up")
	await _say(g, {"type": "talk", "target": "huong"})
	check(_qs(g, 4) == "done", "the last quest is done while the dialogue is still open")
	check(r.cutscene == null or not r.cutscene.is_playing(), "the finale waits for the dialogue")
	r.dialogue.skip()
	var t0 := Time.get_ticks_msec()
	var started := false
	while Time.get_ticks_msec() - t0 < 3000:
		if r.cutscene != null and r.cutscene.is_playing():
			started = true
			break
		await Engine.get_main_loop().process_frame
	check(started, "the finale cutscene starts within 3 s of the dialogue closing (took %d ms)" % (Time.get_ticks_msec() - t0))
	_skip_all(r)
	check(bool(g.core.get_at("story/%s/done" % ID, false)), "and the legend ends")
	StoryRules.reload()
	g.free()

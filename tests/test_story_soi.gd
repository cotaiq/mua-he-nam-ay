extends "res://tests/TestCase.gd"
# Plan 6, Task S8: the story "Sói đầu đàn" (assets/data/stories/soi_dau_dan.json), its props
# (game/story/props/LamTac.gd, CayCon.gd) and the friendly wolf (WolfPack.gd, WolfAlpha.gd).
# The data checks are the whole story; the scripted run walks its five steps through
# LocalService + QuestTracker + StoryRunner fakes (no frames); the wolf checks run a real
# WolfAlpha in a fake world.

const StoryRules = preload("res://game/core/StoryRules.gd")
const QuestRules = preload("res://game/core/QuestRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const Places = preload("res://game/Places.gd")
const QuestTracker = preload("res://game/quest/QuestTracker.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const StoryActions = preload("res://game/core/actions/StoryActions.gd")
const StoryRunner = preload("res://game/story/StoryRunner.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const LamTac = preload("res://game/story/props/LamTac.gd")
const CayCon = preload("res://game/story/props/CayCon.gd")
const CayGao = preload("res://game/story/props/CayGao.gd")
const WolfPack = preload("res://game/mountain/WolfPack.gd")
const AlphaScript = preload("res://game/mountain/WolfAlpha.gd")
const EnemyScript = preload("res://game/Enemy.gd")
const Stats = preload("res://game/PlayerStats.gd")
const Types = preload("res://game/EnemyTypes.gd")
const SubdueRules = preload("res://game/core/SubdueRules.gd")

const ID := "soi_dau_dan"
const PROP_DIALOGUES := ["d_kiem_lam", "d_nhan_cay", "nhac_cay", "cay_non", "soi_con", "lam_tac_nghi",
	"d_trong_1", "d_trong_2", "d_trong_3", "d_trong_4", "d_trong_5"]


func _def() -> Dictionary:
	return DataStore.table("stories/" + ID)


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
	check(not def.is_empty(), "assets/data/stories/soi_dau_dan.json is loaded")
	if def.is_empty():
		return
	check(StoryRules.validate(def).is_empty(), "StoryRules.validate: %s" % str(StoryRules.validate(def)))
	var tables := {"stories/" + ID: def, "stories/cay_gao": DataStore.table("stories/cay_gao"), "stories/dinh_thu": DataStore.table("stories/dinh_thu")}
	check(DataStore.story_problems_in(tables).is_empty(), "DataStore story checks: %s" % str(DataStore.story_problems_in(tables)))
	check(StoryRules.stories(false).has(ID), "a real story (not test-only), so the runner can start it")


func test_requires_the_intro_and_the_kapok_legend_and_has_five_steps() -> void:
	var def := _def()
	var req: Dictionary = def.get("requires", {})
	check(req.get("done_quests", []) == ["nm_4"], "needs the end of the intro")
	check(req.get("stories_done", []) == ["cay_gao", "dinh_thu"], "comes after both earlier legends (the chapter order is in the data)")
	var others := 0
	for n in DataStore.names():
		if n.begins_with("stories/") and n != "stories/" + ID and not bool(DataStore.table(n).get("test_only", false)):
			others += 1
			check(int(def.get("chapter", 0)) > int(DataStore.table(n).get("chapter", 99)), "%s: the last legend comes after chapter %s" % [n, str(DataStore.table(n).get("chapter"))])
	check(others >= 1, "other legends exist to come after")
	var steps := StoryRules.steps_of(def)
	check(steps.size() == 5, "five steps (got %d)" % steps.size())
	if steps.size() != 5:
		return
	var kinds: Array = []
	for s in steps:
		kinds.append(str(s.kind))
	check(kinds == ["bedtime", "quest", "quest", "quest", "quest"], "bedtime, the howl, the investigation, face to face, making it right: %s" % str(kinds))
	check(bool(steps[1].get("night_only", false)), "the howl is at night")
	for i in [2, 3, 4]:
		check(not bool(steps[i].get("night_only", false)), "step %d can be done by day" % i)
	for i in 4:
		check(not steps[i].has("rewards") or (steps[i].rewards as Array).is_empty(), "no rewards before the last step (%d)" % i)
	var paid: Array = []
	for r in steps[4].rewards:
		paid.append(str(r.kind))
	check("stamp" in paid and "xp" in paid and "xu" in paid, "the last step pays an album stamp, xp and xu: %s" % str(paid))
	check(bool(steps[1].get("party", false)) and bool(steps[4].get("party", false)), "the friends come on the night of the howl and to plant")
	for i in [1, 2, 3, 4]:
		var h = steps[i].get("hint")
		check(h is String or h is Dictionary, "step %d has a hint from the friends" % i)


func test_the_quests_use_the_right_steps() -> void:
	var steps := StoryRules.steps_of(_def())
	var q2: Array = steps[2].quest.steps
	check(q2.size() == 3 and str(q2[0].type) == "talk" and str(q2[0].target) == "kiem_lam", "step 2 starts by talking to the ranger (the giver kiem_lam)")
	check(str(q2[1].type) == "go_to" and str(q2[1].target) == "trai_lam_tac" and str(q2[2].target) == "hang_soi_con", "then the camp and the den")
	var q3: Array = steps[3].quest.steps
	check(q3.size() == 1 and str(q3[0].type) == "subdue" and str(q3[0].kind) == "thief" and int(q3[0].n) == 3, "step 3: three loggers (kind thief, outcome arrest)")
	check(str(q3[0].get("tag", "")) == LamTac.LOGGER_TAG and LamTac.logger_event(5).tag == q3[0].tag, "counting only the camp's own loggers (tag lam_tac)")
	check(SubdueRules.outcome("thief") == "arrest", "a thief is arrested (the police lead them away)")
	var q4: Array = steps[4].quest.steps
	check(q4.size() == 6 and str(q4[0].target) == "kiem_lam_nui", "step 4: the ranger then five plots")
	for i in 5:
		check(str(q4[i + 1].type) == "talk" and str(q4[i + 1].target) == "o_cay_%d" % (i + 1), "planting %d is a talk on o_cay_%d" % [i + 1, i + 1])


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
	for c in ["kiem_lam", "lam_tac"]:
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
	for st in _quest_steps(_def()):
		var type := str(st.get("type", ""))
		if type in ["talk", "go_to", "deliver"] or str(st.get("target", "")) != "":
			check(known.has(str(st.get("target", ""))), "step %s: target '%s' is a place or a giver" % [type, str(st.get("target", ""))])
	for p in ["dau_chan", "trai_lam_tac", "hang_soi_con", "soi_dung", "soi_dinh", "kiem_lam_nui", "o_cay_1", "o_cay_2", "o_cay_3", "o_cay_4", "o_cay_5"]:
		check(Places._load().get("points", {}).has(p), "places.json has %s" % p)


func test_the_places_are_where_the_scene_needs_them() -> void:
	var camp := Places.point("trai_lam_tac")
	var den := Places.point("hang_soi_con")
	var footpath_start := Vector2(20.0, -129.0)
	check(Vector2(camp.x, camp.z).distance_to(footpath_start) > 60.0, "the camp is on the mountain, not in the village")
	check(Vector2(camp.x, camp.z).distance_to(Vector2(den.x, den.z)) > 8.0, "the den is not in the middle of the camp")
	for i in 5:
		var p := Places.point("o_cay_%d" % (i + 1))
		check(Vector2(p.x, p.z).distance_to(Vector2(camp.x, camp.z)) < 40.0, "plot %d is on the same hilltop as the camp" % (i + 1))
		if i > 0:
			var q := Places.point("o_cay_%d" % i)
			check(Vector2(p.x, p.z).distance_to(Vector2(q.x, q.z)) > 2.5, "plots %d and %d do not touch" % [i, i + 1])
	var coop := Places.point("rooster") # the game's own name for it: "chuồng gà"
	var prints := Places.point("dau_chan")
	check(Vector2(prints.x, prints.z).distance_to(Vector2(coop.x, coop.z)) < 14.0, "the paw prints are by the hen coop (the game's \"chuồng gà\" place is inside the school wall, the coop is built just outside it)")


func test_the_props_dialogues_exist_and_the_words_are_gentle() -> void:
	var def := _def()
	for d in PROP_DIALOGUES:
		check(def.get("dialogues", {}).has(d), "dialogue %s is in the story" % d)
	var banned := ["máu", "xác", "chết", "giết", "súng", "bom", "đạn", "đảng", "chính trị", "địch", "quân thù", "đánh chết", "đâm", "chém", "bắn"]
	var text := JSON.stringify(def).to_lower().replace(",", " ").replace(".", " ").replace("!", " ").replace("?", " ")
	for w in banned:
		check(not ((" " + w + " ") in text), "no '%s' in the words" % w)
	check(not ("{" in first_words()), "no stray braces")


func first_words() -> String:
	var t := ""
	for dn in _def().get("dialogues", {}):
		for line in _def().dialogues[dn]:
			t += str(line.text).replace("{player}", "")
	return t


func test_the_closing_line_is_the_narrators_and_the_lesson_is_one_sentence() -> void:
	var def := _def()
	var last: Dictionary = StoryRules.steps_of(def)[4]
	var shots: Array = def.scenes[str(last.on_done)].shots
	check(str(shots[shots.size() - 1].who) == "narrator", "the last shot is the grown-up narrator's")
	check("chung một nhà" in str(shots[shots.size() - 1].text), "it says people and the mountains are one home")
	var book: Dictionary = def.scenes[str(StoryRules.steps_of(def)[0].scene)]
	check(str(book.get("narrator_end", "")) != "", "the bedtime story ends with the narrator's memory")


func test_cutscene_cameras_stay_near_the_places() -> void:
	var anchors: Array = []
	for id in ["trai_lam_tac", "hang_soi_con", "soi_dung", "soi_dinh", "o_cay_1", "o_cay_3", "o_cay_5"]:
		anchors.append(Places.point(id))
	var def := _def()
	for sn in def.get("scenes", {}):
		var sc: Dictionary = def.scenes[sn]
		for shot in sc.get("shots", []):
			var cam := Vector3(float(shot.cam[0]), float(shot.cam[1]), float(shot.cam[2]))
			var best := 1e9
			for a in anchors:
				best = minf(best, Vector2(cam.x - a.x, cam.z - a.z).length())
			check(best < 32.0, "scene %s: a camera %.0f m from the places" % [sn, best])
			check(cam.y > 30.0 and cam.y < 42.0, "scene %s: camera height %.1f is just above the hilltop (33 m)" % [sn, cam.y])


# ------------------------------------------------------------ the scene rules

func _st(story_state: Dictionary, quests := {}) -> Dictionary:
	return {"story": {ID: story_state}, "quests": quests}


func _quest(i: int, s: String, step := 0, n := 0) -> Dictionary:
	return {"story_%s_%d" % [ID, i]: {"s": s, "step": step, "n": n}}


func test_what_shows_follows_the_story() -> void:
	var none := {"story": {}, "quests": {}}
	check(LamTac.story_step(none) == -1 and not LamTac.stumps_visible(none) and not LamTac.camp_visible(none), "nothing before the story starts")
	check(LamTac.story_step(_st({"step": 2, "done": false})) == 2, "step 2")
	check(LamTac.story_step(_st({"step": 5, "done": true})) == 5, "done")
	check(LamTac.prints_visible(_st({"step": 1})) and LamTac.prints_visible(_st({"step": 2})) and not LamTac.prints_visible(_st({"step": 3})), "the prints stay two steps")
	check(not LamTac.prints_visible(_st({"step": 0})), "not before the howl")
	check(LamTac.camp_visible(_st({"step": 2})) and LamTac.camp_visible(_st({"step": 3})), "the camp stands while the child looks and fights")
	check(not LamTac.camp_visible(_st({"step": 4})) and not LamTac.camp_visible(_st({"step": 5, "done": true})), "the camp is gone when the loggers are")
	check(LamTac.stumps_visible(_st({"step": 4})) and LamTac.stumps_visible(_st({"step": 5, "done": true})), "the felled ground stays")
	check(LamTac.den_visible(_st({"step": 2})), "the den in the rock")
	check(not LamTac.cubs_visible(_st({"step": 2}, _quest(2, "active", 1))), "the cubs are not seen before the child heads for the den")
	check(LamTac.cubs_visible(_st({"step": 2}, _quest(2, "active", 2))), "the cubs are seen at the den")
	check(LamTac.cubs_visible(_st({"step": 4})) and LamTac.cubs_visible(_st({"step": 5, "done": true})), "and afterwards")


func test_the_alpha_shows_only_for_the_two_cutscenes() -> void:
	check(LamTac.alpha_mode(_st({"step": 3}, _quest(3, "active"))) == "", "not while the loggers are still there")
	check(LamTac.alpha_mode(_st({"step": 3}, _quest(3, "done"))) == "guard", "in front of the den in the face to face")
	check(LamTac.alpha_mode(_st({"step": 4}, _quest(4, "active", 2))) == "", "not while the child plants")
	check(LamTac.alpha_mode(_st({"step": 4}, _quest(4, "done", 6))) == "ridge", "on the hill in the finale")
	check(LamTac.alpha_mode(_st({"step": 5, "done": true})) == "", "gone once the story is over (the friend is WolfPack's)")


func test_the_quest_says_how_many_loggers_are_left() -> void:
	check(LamTac.loggers_wanted(_st({"step": 3}, _quest(3, "active", 0, 0))) == 3, "three at the start")
	check(LamTac.loggers_wanted(_st({"step": 3}, _quest(3, "active", 0, 1))) == 2, "two after one arrest")
	check(LamTac.loggers_wanted(_st({"step": 3}, _quest(3, "active", 0, 3))) == 0, "none after three")
	check(LamTac.loggers_wanted(_st({"step": 3}, _quest(3, "active", 0, 9))) == 0, "never negative")
	check(LamTac.loggers_wanted(_st({"step": 2}, _quest(2, "active"))) == 0, "none before the fight")
	check(LamTac.loggers_wanted(_st({"step": 4}, _quest(4, "active"))) == 0, "none after it")
	var spots := LamTac.logger_spots(Vector3(10.0, 0.0, 10.0))
	check(spots.size() == 3, "three places round the camp")
	for i in spots.size():
		for j in i:
			check(Vector2(spots[i].x - spots[j].x, spots[i].z - spots[j].z).length() > 3.0, "the loggers stand apart")


func test_a_tagged_subdue_step_counts_only_its_own_tag() -> void:
	var tagged := {"id": "x", "steps": [{"type": "subdue", "kind": "thief", "n": 2, "tag": "lam_tac"}]}
	var plain := {"id": "y", "steps": [{"type": "subdue", "kind": "thief", "n": 2}]}
	var q := {"s": "active", "step": 0, "n": 0, "day": 1}
	var none := func(_i: String) -> int: return 0
	check(not QuestRules.advance(tagged, q, {"type": "subdue", "kind": "thief"}, none).changed, "a city pickpocket (no tag) does not count for the loggers")
	check(not QuestRules.advance(tagged, q, {"type": "subdue", "kind": "thief", "tag": "other"}, none).changed, "nor another tag")
	var r: Dictionary = QuestRules.advance(tagged, q, LamTac.logger_event(1), none)
	r = QuestRules.advance(tagged, r.q, LamTac.logger_event(2), none)
	check(r.done, "two tagged arrests finish it")
	check(not QuestRules.advance(plain, q, LamTac.logger_event(1), none).changed, "a plain thief step does not count a logger twice")
	check(QuestRules.advance(plain, q, {"type": "subdue", "kind": "thief"}, none).changed, "and still counts a pickpocket")


func test_the_planting_follows_the_quest_book() -> void:
	var p := CayCon.planting({"story": {}, "quests": {}})
	check(not bool(p.on), "nothing before step 4")
	p = CayCon.planting(_st({"step": 3}, _quest(3, "active")))
	check(not bool(p.on) and not bool(p.ranger), "not at the fight")
	p = CayCon.planting(_st({"step": 4}, _quest(4, "active", 0)))
	check(bool(p.on) and bool(p.ranger) and bool(p.ranger_talk) and int(p.planted) == 0 and int(p.next) == -1, "step 0: the ranger, no plot yet")
	for k in 5:
		p = CayCon.planting(_st({"step": 4}, _quest(4, "active", k + 1)))
		check(int(p.planted) == k and int(p.next) == k, "sub-step %d: %d planted, plot %d is next" % [k + 1, k, k + 1])
	p = CayCon.planting(_st({"step": 4}, _quest(4, "done", 6)))
	check(int(p.planted) == 5 and int(p.next) == -1 and bool(p.ranger), "all planted for the finale")
	p = CayCon.planting(_st({"step": 5, "done": true}))
	check(bool(p.on) and int(p.planted) == 5 and bool(p.grown) and not bool(p.ranger), "the saplings stay and grow, the ranger is back at his station")
	check(CayCon.station_talk_open(_st({"step": 2}, _quest(2, "active", 0))), "the station talk opens the investigation")
	check(not CayCon.station_talk_open(_st({"step": 2}, _quest(2, "active", 1))), "once")
	check(not CayCon.station_talk_open(_st({"step": 3}, _quest(3, "active"))), "and only in that step")


func test_the_planting_survives_a_save_and_a_load() -> void:
	var core := CoreState.new()
	core.set_at("story/%s" % ID, {"step": 4, "done": false})
	core.set_at("quests/story_%s_4" % ID, {"s": "active", "step": 3, "n": 0, "day": 1})
	var saved := JSON.stringify(core.data)
	var back := CoreState.new()
	back.data = JSON.parse_string(saved)
	var st := {"story": back.get_at("story", {}), "quests": back.get_at("quests", {})}
	var p := CayCon.planting(st)
	check(int(p.planted) == 2 and int(p.next) == 2, "two trees stand and the third is next after a reload (%s)" % str(p))


func test_the_stumps_are_scattered_apart_and_off_the_footpath() -> void:
	var path: Array = []
	for i in 12:
		path.append(Vector3(-16.0, 0.0, -200.0 - float(i) * 3.0))
	var avoid: Array = [[-10.0, -210.0, 7.0]]
	var ok := func(_x: float, _z: float) -> bool: return true
	var a: Array = LamTac.scatter_stumps(1, 12, avoid, path, 4.2, ok)
	var b: Array = LamTac.scatter_stumps(1, 12, avoid, path, 4.2, ok)
	check(a.size() == 12, "twelve stumps found room (%d)" % a.size())
	check(a == b, "the same every time")
	for i in a.size():
		check(Vector2(a[i].x + 10.0, a[i].y + 210.0).length() >= 7.0, "stump %d is off the camp" % i)
		for p in path:
			check(Vector2(a[i].x - p.x, a[i].y - p.z).length() >= 4.2, "stump %d is off the footpath" % i)
		for j in i:
			check(a[i].distance_to(a[j]) >= 2.6, "stumps %d and %d do not overlap" % [i, j])
	var never := func(_x: float, _z: float) -> bool: return false
	check((LamTac.scatter_stumps(1, 5, avoid, path, 4.2, never)).is_empty(), "steep ground takes none")


# ------------------------------------------------------------ the friendly wolf

func test_the_friend_is_read_from_the_unlocks_only() -> void:
	check(not WolfPack.friendly_from([]) and not WolfPack.friendly_from(["story_cay_gao"]), "not friends before the story")
	check(WolfPack.friendly_from(["story_cay_gao", "story_soi_dau_dan"]), "friends after it")
	check(not WolfPack.friendly_from(null) and not WolfPack.friendly_from("story_soi_dau_dan"), "bad data is no friend")
	check(WolfPack.FRIEND_UNLOCK == "story_" + ID, "the unlock StoryActions gives for this story")


func test_the_friend_shows_itself_in_some_slots_only() -> void:
	var open := 0
	var total := 0
	for day in 30:
		for slot in 36:
			total += 1
			if WolfPack.friend_slot_open(day, float(slot) * WolfPack.FRIEND_SLOT_MIN + 3.0):
				open += 1
	var share := float(open) / float(total)
	check(share > 0.3 and share < 0.6, "it is out in about half the slots (%.2f)" % share)
	check(WolfPack.friend_slot_open(7, 600.0) == WolfPack.friend_slot_open(7, 601.0), "the same for the whole slot")
	check(WolfPack.friend_slot_open(7, 600.0) == WolfPack.friend_slot_open(7, 600.0), "and after a reload")


func test_the_guide_walks_ahead_on_the_footpath() -> void:
	var trail: Array = []
	for i in 40:
		trail.append(Vector3(0.0, 0.0, -2.0 * float(i)))
	check(WolfPack.nearest_trail_index(trail, Vector3(1.0, 0.0, -20.0), 10.0) == 10, "the sample nearest the child")
	check(WolfPack.nearest_trail_index(trail, Vector3(60.0, 0.0, -20.0), 10.0) == -1, "off the path: none")
	var g := WolfPack.guide_point(trail, Vector3(1.0, 0.0, -20.0), WolfPack.FRIEND_AHEAD)
	check(is_equal_approx(g.z, -44.0), "the guide stands %d samples ahead (%.1f)" % [WolfPack.FRIEND_AHEAD, g.z])
	var end := WolfPack.guide_point(trail, Vector3(0.0, 0.0, -76.0), WolfPack.FRIEND_AHEAD)
	check(is_equal_approx(end.z, -78.0), "at the end of the path it stops at the last sample")
	check(not WolfPack.guide_point(trail, Vector3(80.0, 0.0, -20.0), 12).is_finite(), "no guide when the child is off the path")


func test_refresh_reads_the_saved_state() -> void:
	var g := _fake_game()
	var pack := WolfPack.new()
	pack.game = g
	check(not pack.refresh_friendly(), "not friends at the start")
	g.core.set_at("profile/unlocks", ["story_soi_dau_dan"])
	check(pack.refresh_friendly() and pack.friendly, "friends once the unlock is in the state")
	var back := CoreState.new()
	back.data = JSON.parse_string(JSON.stringify(g.core.data))
	g.core = back
	g.service.state = back
	check(pack.refresh_friendly(), "and after a save and a load")
	pack.free()
	g.free()


class FakeFx:
	extends RefCounted

	func dust(_p, _k = 1.0) -> void:
		pass

	func confetti(_p, _k = 1.0) -> void:
		pass

	func leaf_whirl(_p, _d, _k = 1.0) -> void:
		pass

	func burst(_a, _b = null, _c = 1.0) -> void:
		pass

	func splash(_a, _b = 1.0) -> void:
		pass

	func ring(_a, _b = 1.0, _c = null, _d = 1.0) -> void:
		pass


class FakeCombat:
	extends "res://game/Combat.gd"

	func _float_text(_pos: Vector3, _text: String, _color: Color, _size := 40) -> Label3D:
		return null

	func _spark(_pos: Vector3) -> void:
		pass

	func _hitstop(_seconds: float) -> void:
		pass


class World:
	extends Node3D
	var stats := Stats.new()
	var scene_root: Node3D
	var realism = null
	var audio = null
	var player: CharacterBody3D
	var world_terrain = null
	var fx = FakeFx.new()
	var cam_shake := 0.0
	var valley_dressing = null
	var fishing = null
	var home = null
	var camera = null
	var cave = null

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.0


func _world() -> Dictionary:
	var w := World.new()
	w.scene_root = Node3D.new()
	w.add_child(w.scene_root)
	w.player = CharacterBody3D.new()
	w.add_child(w.player)
	var c := FakeCombat.new()
	c.game = w
	c.stats = w.stats
	c.skills = null
	w.add_child(c)
	Engine.get_main_loop().root.add_child(w)
	await Engine.get_main_loop().process_frame
	return {"w": w, "c": c}


func _alpha(rig: Dictionary, pos: Vector3):
	var e = AlphaScript.new()
	e.set_physics_process(false)
	e.setup(rig.w, rig.c, "wolf_alpha", pos)
	return e


func _tick(e, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		e._physics_process(0.05)
		t += 0.05


# Ticks the friend in fixed 0.05 s steps until it stands within `near` of goal.
# move_and_slide() slides a body by the ENGINE's last physics-step delta, not
# by the 0.05 s handed to _tick: measured regimes are 0.15 s (the warped
# catch-up step after startup), 1/60 s once real steps run, and 1/60 s x
# Engine.time_scale while a hit-stop (Combat: 0.08) or finisher slow-motion
# (0.4) leaks from an earlier suite whose world died before its timer gave
# the clock back. The friend's real speed then varies run to run and a fixed
# 70 s of ticks could leave it still walking (the CI flake: 2.9 m off, pacing
# at 2.2). Ticks-to-goal with a step cap is exact at every one of those
# scales; the cap only bites a friend that cannot reach its goal at all.
func _walk_to(e, goal: Vector2, near: float, max_steps: int) -> void:
	var steps := 0
	while steps < max_steps and Vector2(e.global_position.x, e.global_position.z).distance_to(goal) > near:
		e._physics_process(0.05)
		steps += 1


func test_a_friendly_alpha_is_no_fight_and_never_bites() -> void:
	var rig: Dictionary = await _world()
	var w: Node3D = rig.w
	var c = rig.c
	var a = _alpha(rig, Vector3(0, 0, 14))
	check(a in c.hittables, "the cave's guardian is a target")
	a.make_friendly()
	check(a.friendly and a.role == "friend", "a friend now")
	check(not (a in c.hittables), "no longer a target: the player's attacks and the leaf fan cannot reach it")
	check(c.fan_gust(Vector3.ZERO, Vector3(0, 0, 1), 20.0, 60.0, 6.0, 1.6) == 0, "the gust does not lift it")
	var hp0: float = a.hp
	check(a.take_hit(500.0, Vector3.ZERO, {}) == 0.0 and is_equal_approx(a.hp, hp0), "a hit does nothing")
	check(a.is_alive(), "alive")
	var hurt0: float = w.stats.hp
	# the child walks right up to it: it backs away, never attacks
	w.player.global_position = Vector3(0, 0, 11)
	_tick(a, 6.0)
	check(is_equal_approx(w.stats.hp, hurt0) and a.bites_landed == 0, "not a scratch on the child")
	var d := Vector2(a.global_position.x, a.global_position.z).distance_to(Vector2(0, 11))
	check(d > 5.0, "it kept its distance (%.1f m)" % d)
	check(a.attack.is_empty() or a.role == "friend", "it never started a move")
	a.free()
	w.free()


func test_the_friend_goes_to_its_goal_and_waits_there() -> void:
	seed(7) # its path wobbles with randf: the outcome must not depend on the tests run before
	var rig: Dictionary = await _world()
	var w: Node3D = rig.w
	var a = _alpha(rig, Vector3(0, 0, 20))
	a.make_friendly()
	w.player.global_position = Vector3.ZERO
	a.friend_goal = Vector3(20, 0, 20)
	var d0 := Vector2(a.global_position.x, a.global_position.z).distance_to(Vector2(20, 20))
	_walk_to(a, Vector2(20, 20), 1.9, 12000)
	var d1 := Vector2(a.global_position.x, a.global_position.z).distance_to(Vector2(20, 20))
	check(d1 < d0 - 3.0, "it trots to the spot ahead (%.1f -> %.1f)" % [d0, d1])
	_tick(a, 60.0)
	var d2 := Vector2(a.global_position.x, a.global_position.z).distance_to(Vector2(20, 20))
	check(d2 < 2.0, "and stands there (%.1f m off)" % d2)
	var moved: float = a.velocity.length()
	check(moved < 0.5, "waiting, not pacing (%.2f)" % moved)
	# its visit is over: it goes off
	a.friend_leaving = true
	a.friend_goal = Vector3(60, 0, 60)
	var d3 := Vector2(a.global_position.x, a.global_position.z).distance_to(Vector2(60, 60))
	_walk_to(a, Vector2(60, 60), d3 - 3.1, 12000)
	var d4 := Vector2(a.global_position.x, a.global_position.z).distance_to(Vector2(60, 60))
	check(d4 < d3 - 3.0, "leaving, it heads for the far spot (%.1f -> %.1f)" % [d3, d4])
	a.free()
	w.free()


func test_the_other_wolves_are_as_they_were() -> void:
	check(Types.DATA.wolf.outcome == "scare" and Types.DATA.wolf_alpha.outcome == "scare", "wolves are still scared off, not arrested")
	check(SubdueRules.outcome("wolf") == "scare", "the rule for wolves is unchanged")
	var rig: Dictionary = await _world()
	var a = _alpha(rig, Vector3(0, 0, 4))
	check(not a.friendly and a.is_guardian() and a.role == "guard", "an alpha nobody made a friend still guards the cave")
	a.free()
	rig.w.free()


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


func _fake_game() -> FakeGame:
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return 10
	g.service.level = func() -> int: return 1
	return g


func _game() -> FakeGame:
	StoryRules.reload()
	var defs := StoryRules.stories(false)
	for k in defs.keys():
		if str(k) != ID:
			defs.erase(k) # other legends (other lanes) must not start first
	var g := _fake_game()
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


func _step(g, key := "step") -> int:
	return int(g.core.get_at("story/%s/%s" % [ID, key], -1))


func _qs(g, i: int) -> String:
	return str(g.core.get_at("quests/story_%s_%d/s" % [ID, i], ""))


func _say(g, event: Dictionary) -> void:
	g.quest_tracker.notify(event)
	await g.quest_tracker.flush()


func _start_denied(g) -> bool:
	var res = await g.service.request("story_start", {"id": ID})
	return not bool(res.get("ok", false)) and _step(g) == -1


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


func _state_of(g) -> Dictionary:
	return {"story": g.core.get_at("story", {}), "quests": g.core.get_at("quests", {})}


func test_a_full_scripted_run_of_the_five_steps() -> void:
	var g := _game()
	var r = StoryRunner.new()
	g.add_child(r)
	r.setup(g)
	r.kick()
	check(_step(g) == -1, "nothing starts before the intro is over")
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	r.kick()
	check(_step(g) == -1, "nor before the first legend is done")
	g.core.set_at("story/cay_gao", {"step": 5, "done": true})
	r.kick()
	check(_step(g) == -1, "nor before the manor legend is done: the order is in the data")
	check(await _start_denied(g), "story_start soi_dau_dan is refused while dinh_thu is not done")
	g.core.set_at("story/dinh_thu", {"step": 6, "done": true})
	r.kick()
	check(_step(g) == 0, "then it starts on the bedtime story (step %d)" % _step(g))
	g.home.slept.emit()
	check(r.storybook != null and r.storybook.is_playing(), "Bà tells it after the child sleeps")
	_skip_all(r)
	check(_step(g) == 1 and _qs(g, 1) == "active", "step 1: the night of the howl (step %d)" % _step(g))
	_skip_all(r) # the howl (on_start)
	await _say(g, {"type": "go_to", "target": "dau_chan"})
	_skip_all(r) # the prints (on_done)
	check(_qs(g, 1) == "done" and _step(g) == 2 and _qs(g, 2) == "active", "step 2: the investigation (step %d)" % _step(g))
	# the ranger, the camp, the den
	check(CayCon.station_talk_open(_state_of(g)), "the station talk is open")
	await _say(g, {"type": "go_to", "target": "trai_lam_tac"})
	check(_qs(g, 2) == "active" and not LamTac.cubs_visible(_state_of(g)), "the camp alone is not enough: the ranger comes first")
	await _say(g, {"type": "talk", "target": "kiem_lam"})
	check(not CayCon.station_talk_open(_state_of(g)), "the station talk is used")
	check(not LamTac.cubs_visible(_state_of(g)), "the cubs are hidden until the child has reached the camp")
	await _say(g, {"type": "go_to", "target": "trai_lam_tac"})
	check(LamTac.cubs_visible(_state_of(g)), "the cubs show once the child heads for the den")
	await _say(g, {"type": "go_to", "target": "hang_soi_con"})
	_skip_all(r) # the cubs are found (on_done)
	check(_qs(g, 2) == "done" and _step(g) == 3 and _qs(g, 3) == "active", "step 3: the loggers (step %d)" % _step(g))
	check(LamTac.loggers_wanted(_state_of(g)) == 3, "three loggers are wanted")
	# a pickpocket in the city does not count as a logger in step 2, but a thief now does
	await _say(g, {"type": "subdue", "kind": "dog"})
	check(_qs(g, 3) == "active" and LamTac.loggers_wanted(_state_of(g)) == 3, "a dog is not a logger")
	# a city pickpocket (the tracker's plain subdue event) is not one of the camp's loggers
	for k in 3:
		await _say(g, {"type": "subdue", "kind": "thief"})
	check(_qs(g, 3) == "active" and LamTac.loggers_wanted(_state_of(g)) == 3, "three pickpockets arrested in the city do not count")
	await _say(g, LamTac.logger_event(1))
	check(LamTac.loggers_wanted(_state_of(g)) == 2, "one logger arrested, two to go")
	await _say(g, LamTac.logger_event(2))
	check(LamTac.loggers_wanted(_state_of(g)) == 1 and _qs(g, 3) == "active", "two arrested, one to go")
	await _say(g, {"type": "subdue", "kind": "thief"}) # the plain event of the same arrest
	check(LamTac.loggers_wanted(_state_of(g)) == 1, "the plain event beside them changes nothing")
	await _say(g, LamTac.logger_event(3))
	check(_qs(g, 3) == "done", "the third is arrested")
	check(r.cutscene != null and r.cutscene.is_playing(), "the alpha shields her cubs in a cutscene")
	check(LamTac.alpha_mode(_state_of(g)) == "guard", "the alpha stands in front of the den for it")
	_skip_all(r)
	check(_step(g) == 4 and _qs(g, 4) == "active", "step 4: planting (step %d)" % _step(g))
	check(g.inventory.coins == 0, "nothing paid yet")
	var pl := CayCon.planting(_state_of(g))
	check(bool(pl.ranger_talk), "the ranger comes first")
	await _say(g, {"type": "talk", "target": "o_cay_1"})
	check(_qs(g, 4) == "active" and int(CayCon.planting(_state_of(g)).planted) == 0, "a plot before the ranger plants nothing")
	await _say(g, {"type": "talk", "target": "kiem_lam_nui"})
	for k in 5:
		pl = CayCon.planting(_state_of(g))
		check(int(pl.planted) == k and int(pl.next) == k, "%d trees stand, plot %d is next" % [k, k + 1])
		if k < 4:
			await _say(g, {"type": "talk", "target": "o_cay_%d" % (k + 2)}) # the wrong plot does nothing
			check(int(CayCon.planting(_state_of(g)).planted) == k, "the wrong plot does not count (%d)" % k)
		await _say(g, {"type": "talk", "target": "o_cay_%d" % (k + 1)})
	check(_qs(g, 4) == "done", "five trees are in")
	check(r.cutscene != null and r.cutscene.is_playing(), "the finale is a cutscene")
	check(LamTac.alpha_mode(_state_of(g)) == "ridge", "the alpha is on the hill for it")
	_skip_all(r)
	check(bool(g.core.get_at("story/%s/done" % ID, false)), "the story is done")
	var xu: int = g.inventory.coins
	check(xu >= 50, "xu paid (got %d)" % xu)
	check(int(g.core.get_at("season/stamps", 0)) >= 1, "an album stamp")
	check(WolfPack.friendly_from(g.core.get_at("profile/unlocks", [])), "the alpha is our friend: %s" % str(g.core.get_at("profile/unlocks", [])))
	check(int(CayCon.planting(_state_of(g)).planted) == 5 and bool(CayCon.planting(_state_of(g)).grown), "the trees stay")
	# once only
	var again = await g.service.request("story_step", {"id": ID})
	check(not bool(again.get("ok", false)), "no second payment")
	r.kick()
	check(g.inventory.coins == xu, "the coins are the same after another look")
	check(not r.ui_busy(), "no UI left")
	# the friend is in the saved state: it survives a save and a load
	var back := CoreState.new()
	back.data = JSON.parse_string(JSON.stringify(g.core.data))
	check(WolfPack.friendly_from(back.get_at("profile/unlocks", [])), "still friends after a load")
	StoryRules.reload()
	g.free()


func test_the_quests_are_not_night_only_where_the_loggers_are() -> void:
	var defs := StoryRules.quest_defs(false)
	check(bool(defs.get("story_%s_1" % ID, {}).get("night_only", false)), "the howl quest shows its compass at night only")
	for i in [2, 3, 4]:
		check(not bool(defs.get("story_%s_%d" % [ID, i], {}).get("night_only", true)), "quest %d shows it all day" % i)

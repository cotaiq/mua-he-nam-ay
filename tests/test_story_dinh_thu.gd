extends "res://tests/TestCase.gd"
# Plan 6, Task S7: the third village legend, "Ánh đèn trong dinh thự hoang"
# (assets/data/stories/dinh_thu.json) and its scene rules (game/story/props/Gieng.gd,
# GiaPha.gd, the hooks in Manor.gd, Enemies.gd and Boss.gd). The data checks are the whole
# legend; the scripted run walks its steps through LocalService + QuestTracker + StoryRunner
# fakes (no frames); the boss hook uses a real Boss on a minimal fake game.

const StoryRules = preload("res://game/core/StoryRules.gd")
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
const Gieng = preload("res://game/story/props/Gieng.gd")
const GiaPha = preload("res://game/story/props/GiaPha.gd")
const ManorScript = preload("res://game/life/village/Manor.gd")
const BossScript = preload("res://game/Boss.gd")
const EnemyScript = preload("res://game/Enemy.gd")

const ID := "dinh_thu"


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
	check(not def.is_empty(), "assets/data/stories/dinh_thu.json is loaded")
	if def.is_empty():
		return
	check(StoryRules.validate(def).is_empty(), "StoryRules.validate: %s" % str(StoryRules.validate(def)))
	var all := {}
	for n in DataStore.names():
		if n.begins_with("stories/"):
			all[n] = DataStore.table(n)
	check(DataStore.story_problems_in(all).is_empty(), "DataStore story checks: %s" % str(DataStore.story_problems_in(all)))
	StoryRules.reload()
	check(StoryRules.stories(false).has(ID), "a real story (not test-only), so the runner can start it")
	check(not bool(def.get("test_only", false)), "not test_only")


func test_it_follows_the_kapok_legend_and_has_the_five_phases() -> void:
	var def := _def()
	var req: Dictionary = def.get("requires", {})
	check(req.get("done_quests", []) == ["nm_4"], "requires the end of the intro (nm_4)")
	check(req.get("stories_done", []) == ["cay_gao"], "comes after the first legend")
	check(int(def.chapter) == 2, "chapter 2")
	var steps := StoryRules.steps_of(def)
	var ids: Array = []
	for s in steps:
		ids.append(str(s.id))
	check(ids == Gieng.STEP_IDS, "the step ids are the ones Gieng.gd counts on: %s" % str(ids))
	check(str(steps[0].kind) == "bedtime", "Bà kể first")
	check(bool(steps[Gieng.S_TO_MO].get("night_only", false)) and bool(steps[Gieng.S_TO_MO].get("party", false)), "Tò mò: at night, with the friends")
	check(str(steps[Gieng.S_DOI_MAT].id) == "doi_mat", "Đối mặt is the fight")
	check(str(steps[Gieng.S_DUNG_MO].kind) == "cutscene", "the village rebuilds the grave in a cutscene")
	for i in steps.size() - 1:
		check(not steps[i].has("rewards") or (steps[i].rewards as Array).is_empty(), "no rewards before the last step (%d)" % i)
	var paid: Array = []
	for r in steps[steps.size() - 1].rewards:
		paid.append(str(r.kind))
	check("page" in paid and "stamp" in paid and "xp" in paid and "xu" in paid, "the last step pays a page, a stamp, xp and xu: %s" % str(paid))
	# the investigation is by day
	for i in [Gieng.S_GIA_PHA, Gieng.S_CU_GIA, Gieng.S_GIENG]:
		check(not bool(steps[i].get("night_only", false)), "step %d is by day" % i)
	for i in [1, 2, 3, 4, 5, 6]:
		check(steps[i].has("hint"), "step %d has a friends' hint" % i)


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
	check(def.get("cast", {}).has("chi_sen"), "the cast has Chị Sen")
	# every dialogue the steps and the props name exists
	for st in StoryRules.steps_of(def):
		for hook in ["on_start", "on_done"]:
			if st.get(hook) != null:
				check(def.dialogues.has(str(st[hook])) or def.scenes.has(str(st[hook])), "%s names an existing dialogue or scene" % str(st[hook]))
	for d in ["d_gieng_nhin", "d_gieng_tha", "d_gieng_sau", "d_so_cu"]:
		check(def.dialogues.has(d), "the props' dialogue %s exists" % d)


func _place_ids() -> Dictionary:
	var out := {}
	for k in Places._load().get("points", {}):
		out[str(k)] = true
	for e in DataStore.table("givers").get("givers", []):
		if e is Dictionary:
			out[str(e.get("id", ""))] = true
	return out


func test_every_target_is_a_place_or_a_giver_and_every_item_exists() -> void:
	var known := _place_ids()
	for st in _quest_steps(_def()):
		var type := str(st.get("type", ""))
		if type in ["talk", "go_to", "deliver", "win"] or str(st.get("target", "")) != "":
			check(known.has(str(st.get("target", ""))), "step %s: target '%s' is a place or a giver" % [type, str(st.get("target", ""))])
		if type in ["collect", "deliver"]:
			check(Items.has(str(st.item)), "item %s exists" % str(st.item))
	for p in ["dinh_thu", "gieng", "gia_pha", "oan_hon", "hon_sen", "mo_sen"]:
		check(Places._load().get("points", {}).has(p), "places.json has %s" % p)


func test_the_two_quest_items_are_unsellable_and_single() -> void:
	for id in ["ngoc_gieng", "gia_pha_cu"]:
		check(Items.has(id), "%s exists" % id)
		var d: Dictionary = Items.DATA.get(id, {})
		check(str(d.get("kind", "")) == "quest" and d.get("sellable", true) == false, "%s: a quest item that cannot be sold" % id)
		check(int(d.get("stack", 0)) == 1, "%s: one of them" % id)


func test_the_words_are_gentle_and_the_narrator_closes_on_honesty() -> void:
	var def := _def()
	var banned := ["máu", "xác", "chết", "giết", "súng", "bom", "đạn", "đảng", "chính trị", "treo cổ", "tự tử"]
	var text := JSON.stringify(def).to_lower()
	for w in banned:
		check(not ((" " + w + " ") in text.replace(",", " ").replace(".", " ").replace("\"", " ")), "no '%s' in the words" % w)
	var last: Dictionary = def.scenes.cs_dung_mo
	var shots: Array = last.shots
	var final: Dictionary = shots[shots.size() - 1]
	check(str(final.who) == "narrator" and "thật thà" in str(final.text), "the grown-up narrator ends on the word 'thật thà'")
	check(str(def.scenes.sb_ba_ke.narrator_end) != "", "the bedtime story has a narrator's line at its end")
	check(text.contains("cậu ấm"), "the real thief was the young master")


func test_the_place_ids_sit_in_the_manor_yard_and_room() -> void:
	var gieng := Places.point("gieng")
	var hon := Places.point("hon_sen")
	var mo := Places.point("mo_sen")
	var book := Places.point("gia_pha")
	var gate := Places.point("dinh_thu")
	for p in [gieng, hon, mo]:
		check(p.x > 45.0 and p.x < 52.0 and p.z > -96.0 and p.z < -82.0, "(%.1f, %.1f) is in the yard in front of the manor" % [p.x, p.z])
	check(book.x > 52.3 and book.x < 66.0 and book.z > -95.7 and book.z < -82.3, "the family book is inside the manor's ground floor")
	check(gate.x < 47.0, "the gate is outside the yard wall")
	check(Vector2(gieng.x - hon.x, gieng.z - hon.z).length() > 2.0 and Vector2(mo.x - hon.x, mo.z - hon.z).length() > 2.0, "the spirit stands apart from the well and the grave")


func test_cutscene_cameras_stay_near_the_manor_yard() -> void:
	var gate := Places.point("dinh_thu")
	var def := _def()
	for sn in def.get("scenes", {}):
		var sc: Dictionary = def.scenes[sn]
		for shot in sc.get("shots", []):
			var cam := Vector3(float(shot.cam[0]), float(shot.cam[1]), float(shot.cam[2]))
			var d := Vector2(cam.x - gate.x, cam.z - gate.z).length()
			check(d < 30.0, "scene %s: a camera %.0f m from the gate" % [sn, d])
			check(cam.y > 0.3 and cam.y < 15.0, "scene %s: camera height %.1f" % [sn, cam.y])


func test_the_elder_has_a_line_for_the_investigation() -> void:
	var h := DataStore.table("hints")
	var tiers: Array = h.get("topics", h).get("truyen_thuyet", {}).get("tiers", [])
	var found := false
	for t in tiers:
		if str(t.get("when", {}).get("quest_active", "")) == "story_dinh_thu_3":
			found = true
	check(found, "the elder's 'Kể chuyện xưa' answers while the eldest is being asked")


# ------------------------------------------------------------ the scene rules

func _s(step: int, quests := {}, done := false) -> Dictionary:
	return {"story": {ID: {"step": step, "done": done}}, "quests": quests}


func _none() -> Dictionary:
	return {"story": {}, "quests": {}}


func test_the_boss_stays_away_until_the_fight_step() -> void:
	check(Gieng.boss_gate(_none()).allowed, "no legend yet: the boss is the old boss")
	check(not Gieng.boss_gate(_none()).rematch, "and no rematch")
	for step in [0, 1, 2, 3, 4]:
		check(not Gieng.boss_gate(_s(step)).allowed, "step %d: the manor is calm" % step)
	var fight := _s(Gieng.S_DOI_MAT, {Gieng.quest_id(Gieng.S_DOI_MAT): {"s": "active", "step": 0}})
	check(Gieng.boss_gate(fight).allowed and Gieng.boss_gate(fight).rematch, "the fight step: the boss is there, even if freed before")
	var after := _s(Gieng.S_DOI_MAT, {Gieng.quest_id(Gieng.S_DOI_MAT): {"s": "done", "step": 2}})
	check(Gieng.boss_gate(after).allowed and not Gieng.boss_gate(after).rematch, "beaten: no second rematch")
	check(Gieng.boss_gate(_s(Gieng.S_MINH_OAN)).allowed, "later steps: allowed")
	check(Gieng.boss_gate(_s(8, {}, true)).allowed and not Gieng.boss_gate(_s(8, {}, true)).rematch, "the legend is over")


func test_what_shows_when() -> void:
	check(not Gieng.lamp_lit(_none()) and not Gieng.lamp_lit(_s(0)), "no lamp before the night of the dare")
	check(Gieng.lamp_lit(_s(1)) and Gieng.lamp_lit(_s(Gieng.S_GIENG)), "the lamp burns from the dare until the jade")
	check(not Gieng.lamp_lit(_s(Gieng.S_DOI_MAT)) and not Gieng.lamp_lit(_s(8, {}, true)), "and goes out")
	check(Gieng.glint_shown(_s(2)) and not Gieng.glint_shown(_s(Gieng.S_DOI_MAT)), "the glint in the well: while the legend hides the jade")
	var q5 := Gieng.quest_id(Gieng.S_DOI_MAT)
	check(not Gieng.spirit_shown(_s(Gieng.S_DOI_MAT, {q5: {"s": "active"}})), "no spirit during the fight")
	check(Gieng.spirit_shown(_s(Gieng.S_DOI_MAT, {q5: {"s": "done"}})), "the spirit appears when the fight is won")
	check(not Gieng.spirit_shown(_s(Gieng.S_MINH_OAN, {q5: {"s": "done"}})), "and is gone when the story moves on")
	var q6 := Gieng.quest_id(Gieng.S_MINH_OAN)
	check(not Gieng.grave_shown(_s(Gieng.S_MINH_OAN, {q6: {"s": "active"}})), "no grave stone before the name is cleared")
	check(Gieng.grave_shown(_s(Gieng.S_MINH_OAN, {q6: {"s": "done"}})), "the stone stands once the name is cleared")
	check(Gieng.grave_shown(_s(8, {}, true)), "and stays for good")


func test_the_well_steps() -> void:
	var q4 := Gieng.quest_id(Gieng.S_GIENG)
	var on := _s(Gieng.S_GIENG, {q4: {"s": "active", "step": 0}})
	check(Gieng.well_mode(on, false, 0) == "look", "first the child looks down")
	check(Gieng.well_mode(on, false, 1) == "lower", "then lets the rope down")
	check(Gieng.well_mode(on, false, 2) == "pull" and Gieng.well_mode(on, false, 4) == "pull", "then pulls")
	check(Gieng.well_mode(on, true, 2) == "idle", "with the jade in the bag: nothing more to do")
	check(Gieng.well_mode(_s(2), false, 0) == "idle", "before the step: just a well")
	check(Gieng.well_mode(_none(), false, 0) == "idle", "no legend: just a well")
	check(Gieng.PULLS == 3, "three pulls")


func test_the_family_book_is_on_the_table_until_it_is_taken() -> void:
	check(GiaPha.book_on_table(_none(), false), "before the legend: an old book on a table")
	check(GiaPha.book_on_table(_s(Gieng.S_GIA_PHA), false), "on its step: there")
	check(not GiaPha.book_on_table(_s(Gieng.S_GIA_PHA), true), "in the bag: gone from the table")
	check(not GiaPha.book_on_table(_s(Gieng.S_CU_GIA), true), "later steps, book in the bag: not on the table")
	check(GiaPha.book_on_table(_s(Gieng.S_CU_GIA), false), "but it is put back if the bag lost it while the story still needs it")
	check(not GiaPha.book_on_table(_s(Gieng.S_DUNG_MO), false) and not GiaPha.book_on_table(_s(8, {}, true), false), "and gone once handed over")


func test_lost_items_can_be_got_again() -> void:
	var q4 := Gieng.quest_id(Gieng.S_GIENG)
	var q6 := Gieng.quest_id(Gieng.S_MINH_OAN)
	check(Gieng.jade_needed(_s(Gieng.S_GIENG, {q4: {"s": "active", "step": 0}})), "the jade is owed at the well step")
	check(Gieng.jade_needed(_s(Gieng.S_DOI_MAT)), "and still after the well")
	check(Gieng.jade_needed(_s(Gieng.S_MINH_OAN, {q6: {"s": "active", "step": 0}})), "until the elder has it")
	check(not Gieng.jade_needed(_s(Gieng.S_MINH_OAN, {q6: {"s": "active", "step": 1}})), "handed over: no longer owed")
	check(not Gieng.jade_needed(_s(2)) and not Gieng.jade_needed(_none()) and not Gieng.jade_needed(_s(8, {}, true)), "not before, not after")
	check(Gieng.well_mode(_s(Gieng.S_DOI_MAT), false, 0) == "look", "the well can be fished again after the well step when the jade is lost")
	check(Gieng.well_mode(_s(Gieng.S_DOI_MAT), true, 0) == "idle", "not with the jade in the bag")
	check(Gieng.book_needed(_s(Gieng.S_CU_GIA)) and Gieng.book_needed(_s(Gieng.S_GIENG)), "the book is owed after the book step")
	check(Gieng.book_needed(_s(Gieng.S_MINH_OAN, {q6: {"s": "active", "step": 1}})), "until the second hand-over")
	check(not Gieng.book_needed(_s(Gieng.S_MINH_OAN, {q6: {"s": "active", "step": 2}})) and not Gieng.book_needed(_s(Gieng.S_DUNG_MO)), "then not")


func test_the_quest_items_are_keep_items_and_deliver_still_spends_them() -> void:
	for id in ["ngoc_gieng", "gia_pha_cu"]:
		check(Items.keeps(id), "%s cannot be thrown away from the bag" % id)
	StoryRules.reload()
	var g := ManorGame.new()
	var inv := Inventory.new()
	g.service = LocalService.new().setup(CoreState.new(), inv)
	g.service.today = func() -> int: return 10
	g.service.level = func() -> int: return 1
	QuestActions.register(g.service)
	inv.add("ngoc_gieng", 1)
	inv.add("gia_pha_cu", 1)
	g.service.state.set_at("story/%s" % ID, {"step": Gieng.S_MINH_OAN, "done": false})
	g.service.state.set_at("quests/%s" % Gieng.quest_id(Gieng.S_MINH_OAN), {"s": "active", "step": 0, "n": 0, "day": 1})
	var r1 = await g.service.request("quest_event", {"type": "talk", "target": "truong_thon"})
	check(bool(r1.get("ok", false)) and inv.count("ngoc_gieng") == 0 and inv.count("gia_pha_cu") == 1, "the jade is spent by the deliver step although it is a keep item")
	var r2 = await g.service.request("quest_event", {"type": "talk", "target": "truong_thon"})
	check(bool(r2.get("ok", false)) and inv.count("gia_pha_cu") == 0, "then the book")
	check(str(g.service.state.get_at("quests/%s/s" % Gieng.quest_id(Gieng.S_MINH_OAN), "")) == "done", "and the quest is done")
	g.free()


func test_the_go_to_radius_covers_the_boss_spawn_distance() -> void:
	# Enemies spawns the manor boss within 22 m of the manor; the go_to must be satisfied before that
	var st = StoryRules.steps_of(_def())[Gieng.S_DOI_MAT].quest.steps[0]
	check(str(st.type) == "go_to" and float(st.radius) >= 24.0, "go_to oan_hon radius %s >= 24 m" % str(st.radius))


# ------------------------------------------------------------ the hooks

class FakeEnemies:
	extends RefCounted
	var boss_defeated := true


class ManorGame:
	extends Node
	var service = null
	var enemies = FakeEnemies.new()


func test_the_manor_lets_the_boss_come_back_only_for_the_legends_fight() -> void:
	StoryRules.reload()
	var g := ManorGame.new()
	g.service = LocalService.new().setup(CoreState.new(), Inventory.new())
	var m = ManorScript.new()
	m.game = g
	check(m.boss_allowed(), "no legend: allowed")
	g.service.state.set_at("story/%s" % ID, {"step": 2, "done": false})
	check(not m.boss_allowed(), "step 2: the manor is calm")
	m._story_sync(1.1)
	check(g.enemies.boss_defeated, "no rematch yet")
	g.service.state.set_at("story/%s" % ID, {"step": Gieng.S_DOI_MAT, "done": false})
	g.service.state.set_at("quests/%s" % Gieng.quest_id(Gieng.S_DOI_MAT), {"s": "active", "step": 0})
	check(m.boss_allowed(), "the fight step: allowed")
	m._story_sync(0.3)
	check(g.enemies.boss_defeated, "the sync waits for its second")
	m._story_sync(0.8)
	check(not g.enemies.boss_defeated, "the boss can be fought again for the legend")
	g.service.state.set_at("quests/%s" % Gieng.quest_id(Gieng.S_DOI_MAT), {"s": "active", "step": 1})
	m._story_sync(1.1) # first look on the win sub-step: the boss is alive, nothing to do, the arm is spent
	g.enemies.boss_defeated = true # freed: the win event is still on its way to the quest book
	m._story_sync(1.1)
	check(g.enemies.boss_defeated, "it does not come back a second time in the same fight")
	g.service.state.set_at("quests/%s" % Gieng.quest_id(Gieng.S_DOI_MAT), {"s": "done", "step": 2})
	m._story_sync(1.1)
	g.service.state.set_at("quests/%s" % Gieng.quest_id(Gieng.S_DOI_MAT), {"s": "active", "step": 1})
	g.enemies.boss_defeated = true
	m._story_sync(1.1)
	check(not g.enemies.boss_defeated, "armed again once the story left the fight and came back (a reloaded game)")
	m.free()
	g.free()


func test_freeing_the_boss_during_the_go_to_substep_does_not_lock_the_fight() -> void:
	StoryRules.reload()
	var g := ManorGame.new()
	var inv := Inventory.new()
	g.service = LocalService.new().setup(CoreState.new(), inv)
	g.service.today = func() -> int: return 10
	g.service.level = func() -> int: return 1
	QuestActions.register(g.service)
	var q5 := "quests/%s" % Gieng.quest_id(Gieng.S_DOI_MAT)
	g.service.state.set_at("story/%s" % ID, {"step": Gieng.S_DOI_MAT, "done": false})
	g.service.state.set_at(q5, {"s": "active", "step": 0, "n": 0, "day": 1})
	var m = ManorScript.new()
	m.game = g
	g.enemies.boss_defeated = true # freed some time ago
	m._story_sync(1.1)
	check(not g.enemies.boss_defeated, "the boss is back for the fight")
	# the exact sequence: the boss is freed while the quest is still on go_to (fought from 14-22 m)
	g.enemies.boss_defeated = true # Enemies._on_killed
	var r = await g.service.request("quest_event", {"type": "win", "target": "oan_hon"})
	check(int(g.service.state.get_at(q5 + "/step", -1)) == 0 and str(g.service.state.get_at(q5 + "/s", "")) == "active", "the win is dropped on the go_to sub-step (still step 0)")
	m._story_sync(1.1)
	check(not g.enemies.boss_defeated, "so the boss comes back and can be freed again")
	# the narrow variant: the go_to completes before the sync brings it back
	g.enemies.boss_defeated = true
	await g.service.request("quest_event", {"type": "go_to", "target": "oan_hon"})
	check(int(g.service.state.get_at(q5 + "/step", -1)) == 1, "now on the win sub-step")
	m._story_sync(1.1)
	check(not g.enemies.boss_defeated, "a boss freed before that is brought back too")
	# the real freeing on the win sub-step: not brought back again
	g.enemies.boss_defeated = true
	m._story_sync(1.1)
	check(g.enemies.boss_defeated, "freed on the win sub-step: it stays freed while its win event is on the way")
	await g.service.request("quest_event", {"type": "win", "target": "oan_hon"})
	check(str(g.service.state.get_at(q5 + "/s", "")) == "done", "and the quest can be finished")
	m.free()
	g.free()


class BossTracker:
	extends Node
	var events: Array = []

	func notify(e: Dictionary) -> void:
		events.append(e)


class BossStats:
	extends RefCounted
	var dead := false

	func enemy_hp(v: float) -> float:
		return v


class BossCombat:
	extends Node
	signal enemy_killed(e)
	var hittables: Array = []

	func register(h) -> void:
		if not h in hittables:
			hittables.append(h)

	func unregister(h) -> void:
		hittables.erase(h)

	func _float_text(_pos: Vector3, _text: String, _c: Color) -> Label3D:
		return null


class BossPlayer:
	extends RefCounted
	var global_position := Vector3(0, 0, 30)


class BossGame:
	extends Node
	var stats := BossStats.new()
	var scene_root: Node3D
	var realism = null
	var audio = null
	var player = BossPlayer.new()
	var world_terrain = null
	var inventory = null
	var quest_tracker = BossTracker.new()

	func give_item(_id: String, n: int, _toast := true) -> int:
		return n

	func _toast(_text: String, _big := false) -> void:
		pass

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.0


func test_freeing_the_boss_sends_the_win_event_through_the_quest_tracker() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var root := Node3D.new()
	tree.root.add_child(root)
	var g := BossGame.new()
	g.scene_root = root
	root.add_child(g)
	var combat := BossCombat.new()
	root.add_child(combat)
	var boss = BossScript.new()
	boss.setup(g, combat, "boss", Vector3(0, 0, 0)) # adds itself under the scene root
	check(boss.outcome == "free", "the Oan hồn is freed, not beaten")
	boss.take_hit(99999.0, Vector3.ZERO, {})
	check(not boss.is_alive(), "its Lì ran out")
	check(boss.state == EnemyScript.State.DEAD, "it left as a light")
	var wins := 0
	for e in g.quest_tracker.events:
		if str(e.get("type", "")) == "win" and str(e.get("target", "")) == "oan_hon":
			wins += 1
	check(wins == 1, "one quest event {win, oan_hon} (got %d of %d events)" % [wins, g.quest_tracker.events.size()])
	var lights := boss.find_children("", "OmniLight3D", true, false)
	check(lights.size() >= 1, "the boss has its red lights (%d)" % lights.size())
	var lit := 0
	for l in lights:
		if (l as OmniLight3D).visible:
			lit += 1
	check(lit == 0, "and they are out once it is freed (%d still lit)" % lit)
	tree.root.remove_child(root)
	root.free()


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


func _bag(g, id: String) -> void:
	g.inventory.add(id, 1)
	g.quest_tracker.tick(1.0)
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


func test_a_full_scripted_run_of_the_legend() -> void:
	var g := _game()
	var r = StoryRunner.new()
	g.add_child(r)
	r.setup(g)
	r.kick()
	check(_st(g, "step") == -1, "nothing starts before the intro is over")
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	r.kick()
	check(_st(g, "step") == -1, "nor before the kapok legend is done")
	g.core.set_at("story/cay_gao", {"step": 5, "done": true})
	r.kick()
	check(_st(g) == 0, "then it starts on the bedtime story (step %d)" % _st(g))
	g.home.slept.emit()
	check(r.storybook != null and r.storybook.is_playing(), "Grandma tells it after the child sleeps")
	_skip_all(r)
	check(_st(g) == 1 and _qs(g, 1) == "active", "step 1: the night quest is active (step %d)" % _st(g))
	check(not Gieng.boss_gate(Gieng.states(g)).allowed, "the boss keeps away from the yard and the rooms")
	_skip_all(r) # the friends' dare (on_start)
	await _say(g, {"type": "win", "target": "oan_hon"})
	check(_qs(g, 1) == "active", "a win event out of turn does nothing")
	await _say(g, {"type": "go_to", "target": "dinh_thu"})
	_skip_all(r) # the lamp in the window (on_done)
	check(_qs(g, 1) == "done" and _st(g) == 2 and _qs(g, 2) == "active", "step 2: the family book (step %d)" % _st(g))
	await _bag(g, "gia_pha_cu")
	_skip_all(r) # the book is read (on_done)
	check(_qs(g, 2) == "done" and _st(g) == 3 and _qs(g, 3) == "active", "step 3: the eldest (step %d)" % _st(g))
	await _say(g, {"type": "talk", "target": "truong_thon"})
	_skip_all(r) # the elder tells (on_done)
	check(_qs(g, 3) == "done" and _st(g) == 4 and _qs(g, 4) == "active", "step 4: the well (step %d)" % _st(g))
	check(not Gieng.boss_gate(Gieng.states(g)).allowed, "still calm at the well")
	await _bag(g, "ngoc_gieng")
	_skip_all(r) # the jade (on_done)
	check(_qs(g, 4) == "done" and _st(g) == 5 and _qs(g, 5) == "active", "step 5: face the Oan hồn (step %d)" % _st(g))
	_skip_all(r) # on_start of the fight
	var gate := Gieng.boss_gate(Gieng.states(g))
	check(gate.allowed and gate.rematch, "the boss is there for the fight")
	await _say(g, {"type": "win", "target": "oan_hon"})
	check(_qs(g, 5) == "active", "the fight needs the child at the manor first (go_to)")
	await _say(g, {"type": "go_to", "target": "oan_hon"})
	check(_qs(g, 5) == "active", "the win step is next")
	await _say(g, {"type": "win", "target": "oan_hon"})
	check(_qs(g, 5) == "done", "freeing the Oan hồn wins the step")
	check(r.cutscene != null and r.cutscene.is_playing(), "the servant's spirit is a cutscene")
	_skip_all(r)
	check(_st(g) == 6 and _qs(g, 6) == "active", "step 6: clear her name (step %d)" % _st(g))
	check(g.inventory.count("ngoc_gieng") == 1 and g.inventory.count("gia_pha_cu") == 1, "both proofs are in the bag")
	check(g.inventory.coins == 0, "nothing paid yet")
	await _say(g, {"type": "talk", "target": "truong_thon"})
	check(g.inventory.count("ngoc_gieng") == 0 and g.inventory.count("gia_pha_cu") == 1, "the jade is handed over first")
	check(_qs(g, 6) == "active", "still the book to give")
	await _say(g, {"type": "talk", "target": "truong_thon"})
	check(g.inventory.count("gia_pha_cu") == 0, "then the book")
	_skip_all(r) # the elder speaks up (on_done)
	check(_qs(g, 6) == "done", "her name is cleared")
	if r.cutscene == null or not r.cutscene.is_playing():
		r.kick()
	_skip_all(r) # the village rebuilds the grave: the last step, its rewards
	check(bool(g.core.get_at("story/%s/done" % ID, false)), "the legend is done (step %d)" % _st(g))
	var xu: int = g.inventory.coins
	check(xu == 40, "xu paid once (got %d)" % xu)
	check(int(g.core.get_at("profile/pages/dinh_than", 0)) == 1, "one secret-book page")
	check(int(g.core.get_at("season/stamps", 0)) >= 1, "an album stamp")
	check("story_" + ID in g.core.get_at("profile/unlocks", []), "the legend is unlocked in the book")
	var again = await g.service.request("story_step", {"id": ID})
	check(not bool(again.get("ok", false)), "no second payment")
	r.kick()
	check(g.inventory.coins == xu, "the coins are the same after another look")
	check(Gieng.boss_gate(Gieng.states(g)).allowed and not Gieng.boss_gate(Gieng.states(g)).rematch, "the boss is the old boss again")
	check(not r.ui_busy(), "no UI left")
	StoryRules.reload()
	g.free()


func test_the_friends_walk_with_the_child_only_on_the_night_of_the_dare() -> void:
	var steps := StoryRules.steps_of(_def())
	check(bool(steps[Gieng.S_TO_MO].get("party", false)), "the three friends come along the night of the dare")
	for i in range(2, 7):
		check(not bool(steps[i].get("party", false)), "step %d: the child goes alone" % i)


func test_the_generated_quests_mark_night_only_on_the_dare() -> void:
	StoryRules.reload()
	var defs := StoryRules.quest_defs(false)
	check(bool(defs.get("story_%s_1" % ID, {}).get("night_only", false)), "the dare shows its compass at night only")
	for i in [2, 3, 4, 5, 6]:
		check(not bool(defs.get("story_%s_%d" % [ID, i], {}).get("night_only", true)), "quest %d shows it by day too" % i)

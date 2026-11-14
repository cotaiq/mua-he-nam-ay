extends "res://tests/TestCase.gd"
# Plan 6, Task S3: the Cutscene player, the Storybook (Grandma's bedtime story) and the
# StoryRunner that walks a story through the service. Driven without frames:
# tick() moves time, press() / skip() are what the keys call.

const Storybook = preload("res://game/story/Storybook.gd")
const Cutscene = preload("res://game/story/Cutscene.gd")
const StoryRunner = preload("res://game/story/StoryRunner.gd")
const StoryRules = preload("res://game/core/StoryRules.gd")
const QuestHud = preload("res://game/quest/QuestHud.gd")
const QuestTracker = preload("res://game/quest/QuestTracker.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const StoryActions = preload("res://game/core/actions/StoryActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


class FakeHome:
	extends Node
	signal slept


class FakeHud:
	extends CanvasLayer

	func _glass(radius: int, colour: Color, px: int, py: int) -> StyleBoxFlat:
		var st := StyleBoxFlat.new()
		st.bg_color = colour
		st.set_corner_radius_all(radius)
		st.content_margin_left = px
		st.content_margin_right = px
		st.content_margin_top = py
		st.content_margin_bottom = py
		return st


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


func _game(with_story := true) -> FakeGame:
	StoryRules.reload() # a test that edited the cached stories must not leak into this one
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return 10
	g.service.level = func() -> int: return 1
	g.service.set_meta("include_test", with_story)
	QuestActions.register(g.service)
	StoryActions.register(g.service)
	_root().add_child(g)
	g.camera = Camera3D.new()
	g.add_child(g.camera)
	g.camera.current = true
	g.quest_tracker = QuestTracker.new().setup(g)
	g.quest_tracker.place_override = {"me": Vector3(0.0, 0.0, 16.0)}
	g.add_child(g.quest_tracker)
	g.home = FakeHome.new()
	g.add_child(g.home)
	return g


# NOTE: run_tests.gd calls a test without awaiting it and the nodes made here are not
# in a running tree, so a test must not await a frame (what follows would never run) and
# Camera3D.make_current() is not applied. The camera hand-over is checked on screen
# by tools/CaptureStory.gd (cutscene cam current during, main cam current after).


func _shots() -> Array:
	return [
		{"cam": [0, 3, 8], "look": [0, 1, 0], "t": 3.0, "text": "Gió thổi qua sân.", "who": "narrator"},
		{"cam": [10, 4, 0], "look": [0, 1, 0], "t": 2.0},
	]


# ------------------------------------------------------------ Storybook

func _scene() -> Dictionary:
	return {"type": "storybook", "narrator_end": "Người lớn kể lại, chậm rãi.", "pages": [
		{"art": {"bg": "night", "shapes": [["tree", 0.3, 0.8, 1.0], ["moon", 0.7, 0.2, 1.0]]}, "text": "Ngày xưa, ở làng có một gốc cây to."},
		{"art": "thu_2", "text": "Bà kể tiếp."},
	]}


func test_storybook_walks_pages_then_the_narrator_end() -> void:
	var sb = Storybook.new()
	_root().add_child(sb)
	sb.call("play", _scene())
	check(sb.is_playing(), "playing after play()")
	check(sb.page_index() == 0 and not sb.ending(), "starts on page 0")
	check(sb.current_text() == "Ngày xưa, ở làng có một gốc cây to.", "page text")
	sb.press() # finish the typing
	check(sb.page_index() == 0, "first press only completes the text")
	sb.press()
	check(sb.page_index() == 1, "second press turns the page")
	sb.press()
	sb.press()
	check(sb.ending() and sb.current_text() == "Người lớn kể lại, chậm rãi.", "narrator_end after the last page")
	sb.press()
	check(sb.is_playing(), "typing of the last line completes first")
	sb.press()
	check(not sb.is_playing(), "ends after the narrator line")
	sb.free()


func test_storybook_types_slowly_25_chars_a_second() -> void:
	var sb = Storybook.new()
	_root().add_child(sb)
	sb.call("play", {"type": "storybook", "pages": [{"art": "x", "text": "a".repeat(100)}]})
	sb.tick(1.0)
	check(sb.shown_chars() == 25, "1 s shows 25 chars (got %d)" % sb.shown_chars())
	sb.tick(2.0)
	check(sb.shown_chars() == 75, "3 s shows 75 chars (got %d)" % sb.shown_chars())
	sb.skip()
	sb.free()


func test_storybook_escape_skips_all_and_the_lock_is_given_back() -> void:
	var g := _game(false)
	var sb = Storybook.new()
	g.add_child(sb)
	sb.setup(g)
	sb.call("play", _scene())
	check(g.movement_locked, "the child cannot walk while the story is told")
	sb.skip()
	check(not sb.is_playing(), "Esc ends the whole story")
	for i in 4:
		sb.tick(0.1)
	check(not g.movement_locked, "the lock is handed back")
	g.free()


func test_storybook_keeps_a_lock_someone_else_holds() -> void:
	var g := _game(false)
	g.movement_locked = true
	var sb = Storybook.new()
	g.add_child(sb)
	sb.setup(g)
	sb.call("play", _scene())
	sb.skip()
	for i in 4:
		sb.tick(0.1)
	check(g.movement_locked, "a lock the storybook did not take is not released by it")
	g.free()


func test_storybook_art_vocabulary_and_defaults() -> void:
	var want := ["tree", "cay_gao", "figure_white", "figure_child", "moon", "house", "lamp", "well", "wolf", "mountain", "water", "star"]
	for n in want:
		check(Storybook.VOCAB.has(n), "shape %s is in the vocabulary" % n)
	var a: Dictionary = Storybook.resolve_art({"bg": "night", "shapes": [["tree", 0.3, 0.8, 1.0], ["nope", 0.1, 0.1, 1.0], ["moon", 0.7, 0.2]]})
	check(a.shapes.size() == 2, "an unknown shape is dropped, a short row is kept with a default scale")
	check(str(a.bg) == "night", "bg kept")
	var b: Dictionary = Storybook.resolve_art("thu_1")
	check(not b.shapes.is_empty(), "a name without a picture file still gets a drawn scene")
	check(Storybook.resolve_art("thu_1") == b, "and the same one every time")
	var c: Dictionary = Storybook.resolve_art(null)
	check(not c.shapes.is_empty(), "no art at all: a default scene")


# ------------------------------------------------------------ Cutscene

func test_cutscene_pose_glides_between_shots() -> void:
	var s := _shots()
	var p0: Dictionary = Cutscene.pose_at(s, 0, 0.0)
	check(p0.pos.distance_to(Vector3(0, 3, 8)) < 0.01, "shot 0 starts at its cam")
	var end0: Dictionary = Cutscene.pose_at(s, 0, Cutscene.shot_length(s[0]))
	check(end0.pos.distance_to(Vector3(10, 4, 0)) < 0.01, "the end of shot 0 has glided onto shot 1's cam")
	var mid: Dictionary = Cutscene.pose_at(s, 0, Cutscene.shot_length(s[0]) - Cutscene.BLEND * 0.5)
	check(mid.pos.x > 0.5 and mid.pos.x < 9.5, "half way through the blend the camera is between")
	var last: Dictionary = Cutscene.pose_at(s, 1, 0.0)
	check(last.pos.distance_to(Vector3(10, 4, 0)) < 0.01, "shot 1 starts where the glide ended")
	s[1]["cut"] = true
	var cut: Dictionary = Cutscene.pose_at(s, 0, Cutscene.shot_length(s[0]) - 0.1)
	check(cut.pos.x < 1.0, "a cut shot is not glided into")


func test_cutscene_uses_its_own_camera_and_gives_the_main_one_back() -> void:
	var g := _game(false)
	var cs = Cutscene.new()
	g.add_child(cs)
	cs.setup(g)
	check(g.camera.current, "main camera is current before")
	cs.call("play", _shots())
	check(cs.is_playing(), "playing")
	check(cs.camera() != null, "the cutscene has its own camera during the shots")
	check(g.movement_locked, "the child cannot walk during a cutscene")
	for i in 120:
		cs.tick(0.1)
	check(not cs.is_playing(), "finished after the shots")
	check(cs.camera() == null, "and gives it back")
	check(cs.camera() == null, "the cutscene camera is gone")
	check(not g.movement_locked, "movement is free again")
	g.free()


func test_cutscene_escape_restores_the_camera_too() -> void:
	var g := _game(false)
	var cs = Cutscene.new()
	g.add_child(cs)
	cs.setup(g)
	cs.call("play", _shots())
	cs.tick(0.5)
	cs.skip()
	check(not cs.is_playing(), "Esc ends the cutscene")
	check(cs.camera() == null, "the cutscene camera is gone on Esc")
	check(not g.movement_locked, "lock released on Esc")
	g.free()


func test_cutscene_freed_mid_shot_restores_the_camera() -> void:
	var g := _game(false)
	var cs = Cutscene.new()
	g.add_child(cs)
	cs.setup(g)
	cs.call("play", _shots())
	cs.tick(0.5)
	cs.free()
	check(is_instance_valid(g.camera) and g.camera.get_parent() == g, "the gameplay camera is untouched when the cutscene is freed")
	check(not g.movement_locked, "lock released when freed")
	g.free()


func test_cutscene_shows_the_shot_text_through_the_dialogue() -> void:
	var g := _game(false)
	var cs = Cutscene.new()
	g.add_child(cs)
	cs.setup(g)
	cs.call("play", _shots())
	var d = cs.dialogue
	check(d != null and d.is_playing(), "shot 0's text is in the dialogue box")
	check(d.current_text() == "Gió thổi qua sân.", "text of the shot")
	check(d.is_narrator(), "narrator line")
	cs.tick(Cutscene.shot_length(_shots()[0]) + 0.1)
	check(cs.shot_index() == 1, "moved on to shot 1")
	check(not d.is_playing(), "the box closed with the shot")
	cs.skip()
	g.free()


func test_cutscene_lock_is_not_taken_from_someone_else() -> void:
	var g := _game(false)
	g.movement_locked = true
	var cs = Cutscene.new()
	g.add_child(cs)
	cs.setup(g)
	cs.call("play", _shots())
	cs.skip()
	check(g.movement_locked, "a lock that was already held stays held")
	g.free()


# ------------------------------------------------------------ StoryRunner

func _runner(g) -> Node:
	var r = StoryRunner.new()
	g.add_child(r)
	r.setup(g)
	return r


func _sst(g, key := "step") -> int:
	return int(g.core.get_at("story/test_story/" + key, -1))


func test_runner_walks_the_three_steps() -> void:
	var g := _game()
	var r = _runner(g)
	r.kick()
	check(str(g.core.get_at("story/test_story", {})) != "{}", "the first available story is started")
	check(_sst(g) == 0, "on step 0, the bedtime story")
	check(not r.ui_busy(), "no story UI while the child is awake")
	# the child goes to bed
	g.home.slept.emit()
	check(r.ui_busy() and r.storybook != null and r.storybook.is_playing(), "the storybook is told after sleeping")
	r.storybook.skip()
	check(_sst(g) == 1, "story_step moved to the quest step (got %d)" % _sst(g))
	check(str(g.core.get_at("quests/story_test_story_1/s", "")) == "active", "the quest 'Hỏi Mẹ' is active")
	g.quest_tracker.notify({"type": "talk", "target": "me"})
	await g.quest_tracker.flush()
	check(_sst(g) == 2, "the talk finished the quest and the runner moved on (got step %d)" % _sst(g))
	check(r.cutscene != null and r.cutscene.is_playing(), "the ending cutscene plays")
	check(r.cutscene.camera() != null, "the cutscene camera is up")
	r.cutscene.skip()
	check(bool(g.core.get_at("story/test_story/done", false)), "the story is done")
	check(g.inventory.coins == 5, "the last step paid 5 xu (got %d)" % g.inventory.coins)
	check(r.cutscene.camera() == null, "cutscene camera gone at the end")
	check(not r.ui_busy(), "no UI left")
	g.free()


func test_runner_waits_for_sleep_before_the_bedtime_step() -> void:
	var g := _game()
	var r = _runner(g)
	r.kick()
	r.kick()
	check(_sst(g) == 0 and (r.storybook == null or not r.storybook.is_playing()), "no storybook without sleeping")
	g.new_day.emit({})
	check(_sst(g) == 0, "a new day alone does not tell the bedtime story")
	g.free()


func test_runner_does_not_start_a_story_whose_requires_are_not_met() -> void:
	var g := _game(false) # test stories are hidden: nothing is available
	var r = _runner(g)
	r.kick()
	g.home.slept.emit()
	check(g.core.get_at("story", {}) == {} or g.core.get_at("story", {}).is_empty(), "nothing started")
	g.free()


func test_runner_waits_while_a_shop_is_open_then_retries() -> void:
	var g := _game()
	var r = _runner(g)
	r.kick()
	var panel := Control.new()
	g.add_child(panel)
	g.shop_panel = panel
	g.home.slept.emit()
	check(r.storybook == null or not r.storybook.is_playing(), "no storybook over an open shop")
	g.shop_panel = null
	r.tick(5.0)
	check(r.storybook != null and r.storybook.is_playing(), "the storybook comes when the shop is closed (the sleep is remembered)")
	r.storybook.skip()
	g.free()


func test_runner_sleep_does_not_carry_over_to_a_later_day() -> void:
	var g := _game()
	# slept BEFORE any story is available: the token dies with that pump
	g.service.set_meta("include_test", false)
	var r = _runner(g)
	g.home.slept.emit()
	g.service.set_meta("include_test", true)
	r.kick()
	check(_sst(g) == 0 and (r.storybook == null or not r.storybook.is_playing()), "an old sleep does not tell tonight's story")
	g.free()


func test_runner_never_runs_two_story_pieces_at_once() -> void:
	var g := _game()
	var r = _runner(g)
	r.kick()
	g.home.slept.emit()
	check(r.ui_busy(), "busy in the storybook")
	r.kick()
	r.kick()
	check(r.storybook.is_playing() and (r.cutscene == null or not r.cutscene.is_playing()), "still just the storybook")
	r.storybook.skip()
	g.free()


func test_runner_plays_hooks_and_dialogue_steps_in_order() -> void:
	var g := _game()
	var defs := StoryRules.stories(true)
	defs["hk"] = {
		"id": "hk", "title": "Móc", "chapter": 0, "requires": {},
		"steps": [{"id": "a", "kind": "dialogue", "dialogue": "d1", "on_start": "d0", "on_done": "cs", "rewards": [{"kind": "xu", "id": "", "n": 3}]}],
		"dialogues": {
			"d0": [{"who": "narrator", "text": "Mở đầu."}],
			"d1": [{"who": "me", "text": "Con ơi."}],
		},
		"scenes": {"cs": {"type": "cutscene", "shots": [{"cam": [0, 3, 8], "look": [0, 1, 0], "t": 2.0}]}},
	}
	var r = _runner(g)
	r.kick()
	check(r.dialogue != null and r.dialogue.is_playing() and r.dialogue.current_text() == "Mở đầu.", "on_start plays first")
	r.dialogue.skip()
	check(r.dialogue.is_playing() and r.dialogue.current_text() == "Con ơi.", "then the step's own dialogue")
	r.dialogue.skip()
	check(r.cutscene != null and r.cutscene.is_playing(), "then on_done, a cutscene")
	check(int(g.core.get_at("story/hk/step", -1)) == 0, "the story has not moved on before the scene ends")
	r.cutscene.skip()
	check(bool(g.core.get_at("story/hk/done", false)), "then story_step finishes the story")
	check(g.inventory.coins == 3, "and pays its reward (got %d)" % g.inventory.coins)
	StoryRules.reload()
	g.free()


func test_runner_lock_is_handed_back_after_a_passage() -> void:
	var g := _game()
	var r = _runner(g)
	r.kick()
	g.home.slept.emit()
	check(g.movement_locked, "the child cannot walk while the story is told")
	r.storybook.skip()
	for i in 6:
		r.tick(0.1)
	check(not g.movement_locked, "the lock is given back once the passage is over")
	g.free()


func test_runner_stands_down_while_the_tree_is_paused() -> void:
	var g := _game()
	var r = _runner(g)
	r.kick()
	var tree := Engine.get_main_loop() as SceneTree
	tree.paused = true # the journal, the chest, a lesson, the pause menu
	g.home.slept.emit()
	var blocked: bool = r.storybook == null or not r.storybook.is_playing()
	tree.paused = false
	check(blocked, "no storybook over a paused panel")
	r.tick(5.0)
	check(r.storybook != null and r.storybook.is_playing(), "it comes when the panel closes (the sleep is remembered)")
	r.storybook.skip()
	g.free()


func test_runner_a_refused_story_step_does_not_replay_the_scene() -> void:
	var g := _game()
	var defs := StoryRules.stories(true)
	defs["fs"] = {
		"id": "fs", "title": "Hỏng", "chapter": 0, "requires": {},
		"steps": [{"id": "a", "kind": "dialogue", "dialogue": "d1"}],
		"dialogues": {"d1": [{"who": "me", "text": "Con ơi."}]},
		"scenes": {},
	}
	var calls := [0]
	g.service.register("story_step", func(_s, _p) -> Dictionary:
		calls[0] += 1
		return {"ok": false, "error": "boom"})
	var r = _runner(g)
	r.kick()
	check(r.dialogue != null and r.dialogue.is_playing(), "the dialogue plays once")
	r.dialogue.skip()
	check(calls[0] == 1, "story_step was asked once (got %d)" % calls[0])
	for i in 20:
		r.tick(2.0)
	check(not r.dialogue.is_playing(), "the dialogue is not replayed while the step is refused")
	check(calls[0] >= 2 and calls[0] <= 8, "story_step is retried, with a back-off (got %d calls in 40 s)" % calls[0])
	StoryActions.register(g.service) # the service recovers
	for i in 40:
		r.tick(2.0)
	check(bool(g.core.get_at("story/fs/done", false)), "the retry finishes the story without playing it again")
	check(not r.dialogue.is_playing(), "still no replay")
	g.free()


func test_cutscene_softens_the_narrator_dim_and_puts_it_back() -> void:
	var g := _game(false)
	var cs = Cutscene.new()
	g.add_child(cs)
	cs.setup(g)
	cs.call("play", _shots())
	var d = cs.dialogue
	check(d.dim_alpha() < 0.2 and d.dim_alpha() > 0.0, "a film's narrator line dims only a little (got %s)" % str(d.dim_alpha()))
	check(is_equal_approx(d.narrator_dim, Cutscene.NARRATOR_DIM), "narrator_dim lowered for the film")
	cs.skip()
	check(is_equal_approx(d.narrator_dim, d.DIM_NARRATOR), "and restored afterwards")
	g.free()


func test_cutscene_hides_the_hud_and_shows_it_again() -> void:
	var g := _game(false)
	var h := FakeHud.new()
	g.add_child(h)
	g.hud = h
	var cs = Cutscene.new()
	g.add_child(cs)
	cs.setup(g)
	cs.call("play", _shots())
	check(not h.visible, "the HUD is hidden during the film")
	cs.skip()
	check(h.visible, "and back after")
	g.free()


# ------------------------------------------------------------ night marker

func test_night_only_marker_shows_between_19_and_05() -> void:
	var day := {"night_only": false}
	var night := {"night_only": true}
	check(QuestHud.marker_allowed(day, 12.0 * 60.0), "an ordinary quest always shows its marker")
	check(not QuestHud.marker_allowed(night, 12.0 * 60.0), "night_only: hidden at noon")
	check(not QuestHud.marker_allowed(night, 18.0 * 60.0 + 59.0), "hidden at 18:59")
	check(QuestHud.marker_allowed(night, 19.0 * 60.0), "shown at 19:00")
	check(QuestHud.marker_allowed(night, 23.0 * 60.0), "shown at 23:00")
	check(QuestHud.marker_allowed(night, 2.0 * 60.0), "shown at 02:00")
	check(QuestHud.marker_allowed(night, 4.0 * 60.0 + 59.0), "shown at 04:59")
	check(not QuestHud.marker_allowed(night, 5.0 * 60.0), "hidden at 05:00")
	check(QuestHud.marker_allowed({}, 12.0 * 60.0), "a def without the flag is ordinary")

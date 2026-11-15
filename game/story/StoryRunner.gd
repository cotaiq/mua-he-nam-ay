extends Node
# game/story/StoryRunner.gd (plan 6, S3): walks a village legend (StoryRules) step by
# step through the service. One Node on the scene: game.story_runner.
#
# What it does, whenever something may have changed (a service event, a new day,
# the child went to bed, every couple of seconds):
#   - no story running: starts the first available one (story_start);
#   - "bedtime" step: waits until the child SLEEPS at home (game.home.slept), then
#     Grandma tells the storybook scene, then story_step;
#   - "cutscene" / "dialogue" step: plays it at once, then story_step;
#   - "quest" step: nothing to do but wait; when its generated quest is done, the
#     step's on_done scene plays and story_step moves on. (night_only quests show
#     their compass marker only 19:00-05:00: QuestHud.marker_allowed.)
# A step's on_start hook (a dialogue or scene id) plays when the step begins. Only one
# story UI piece runs at a time (storybook, cutscene, dialogue); nothing starts while a
# shop or a puzzle panel is open, someone else holds movement_locked, or the child is
# down: the runner just tries again. The progress lives in the service state
# (story/<id>); this node keeps only what has been shown this session.
# The words are data (the story tables).

const StoryRules = preload("res://game/core/StoryRules.gd")
const Storybook = preload("res://game/story/Storybook.gd")
const Cutscene = preload("res://game/story/Cutscene.gd")
const Dialogue = preload("res://game/story/Dialogue.gd")

const POLL := 2.0 # s between looks when nothing announced a change
const MAX_LOOPS := 40

var game = null
var storybook = null
var cutscene = null
var dialogue = null

var _busy := false # a pump is running
var _again := false # something changed while it ran
var _ui := false # a story UI piece is playing
var _slept := false # the child went to bed and no bedtime step has used it yet
var _poll := 0.0
var _hooked := {} # "<story>|<step>|start|done" -> true: hooks already played
var _entered := {} # "<story>|<step>" -> true: steps this session moved into
var _home_hooked = null
var _owns_lock := false # the runner holds movement_locked across the pieces of one passage
var _release_wait := 0 # ticks before an owned lock is given back (the closing press must not reach the world)

const RELEASE_TICKS := 3
const RETRY_MAX := 60.0 # s: the longest wait before asking story_step again

var _clock := 0.0
var _fails := {} # "<story>|<step>" -> refusals so far
var _retry_at := {} # "<story>|<step>" -> _clock time of the next try


func setup(g) -> Node:
	game = g
	name = "StoryRunner"
	var svc = _svc()
	if svc != null and svc.has_signal("events_emitted"):
		svc.events_emitted.connect(_on_events)
	if g != null and g.has_signal("new_day"):
		g.new_day.connect(_on_new_day)
	_hook_home()
	return self


func ui_busy() -> bool:
	return _ui


# A side dialogue from a scene prop (a villager, a stele: lines from the story table) through the
# runner's one dialogue box. The story waits while it is up (ui_busy), and once it closed the runner
# looks again at once, so a quest the talk finished plays its scene without waiting for the poll.
# Skipped (returns false) when a story piece is already on the screen.
func say(lines: Array, cast: Dictionary = {}) -> bool:
	if _ui or lines.is_empty():
		return false
	_ui = true
	_ensure_dialogue()
	await dialogue.play(lines, cast)
	_ui = false
	if is_inside_tree():
		await get_tree().create_timer(0.15).timeout # the dialogue gives the movement lock back a couple of frames later
	kick()
	return true


# ------------------------------------------------------------ triggers

func _on_events(_events: Array) -> void:
	kick()


func _on_new_day(_season = {}) -> void:
	kick()


# The child slept (Home.slept): tonight's bedtime story may be told.
func on_slept() -> void:
	_slept = true
	kick()


func _process(delta: float) -> void:
	tick(delta)


func tick(delta: float) -> void:
	_clock += delta
	if _owns_lock and not _ui and _release_wait > 0:
		_release_wait -= 1
		if _release_wait == 0:
			_unlock()
	_poll += delta
	if _poll >= POLL:
		_poll = 0.0
		_hook_home()
		kick()


# Look again (never twice at once: a second call while one runs asks for another round).
func kick() -> void:
	if _busy:
		_again = true
		return
	pump()


func _hook_home() -> void:
	var h = game.get("home") if game != null and is_instance_valid(game) else null
	if h != null and h != _home_hooked and is_instance_valid(h) and h.has_signal("slept"):
		h.slept.connect(on_slept)
		_home_hooked = h


# ------------------------------------------------------------ the loop

func pump() -> void:
	if _busy:
		_again = true
		return
	_busy = true
	var loops := 0
	while loops < MAX_LOOPS:
		loops += 1
		_again = false
		var moved: bool = await _run_once()
		if moved or _again:
			continue
		break
	_busy = false
	# a sleep is for tonight only: unless a story UI was blocked, it is spent
	if not _blocked():
		_slept = false


func _svc():
	return game.get("service") if game != null and is_instance_valid(game) else null


func _include_test() -> bool:
	var svc = _svc()
	return svc != null and bool(svc.get_meta("include_test", false))


# May a story piece start now?
func _ui_free() -> bool:
	if _ui or game == null or not is_instance_valid(game):
		return false
	return not _blocked()


func _blocked() -> bool:
	if game == null or not is_instance_valid(game):
		return true
	var loop = Engine.get_main_loop()
	if loop is SceneTree and (loop as SceneTree).paused:
		return true # the journal, the chest, a lesson, the pause menu
	var shop = game.get("shop_panel")
	if shop != null and is_instance_valid(shop):
		return true
	var puzzle = game.get("puzzle_host")
	if puzzle != null and is_instance_valid(puzzle) and puzzle.has_method("is_open") and puzzle.is_open():
		return true
	var stats = game.get("stats")
	if stats != null and _flag(stats, "dead"):
		return true
	if _flag(game, "overview"):
		return true
	if _flag(game, "movement_locked") and not _owns_lock:
		return true # somebody else has the child (a dialogue, the sleeping fade ...)
	return _ui


func _flag(obj, prop: String) -> bool:
	var v = obj.get(prop)
	return v is bool and v


func _in_progress(defs: Dictionary, story_state: Dictionary) -> String:
	for id in defs:
		var st = story_state.get(str(id), {})
		if st is Dictionary and not (st as Dictionary).is_empty() and not bool(st.get("done", false)):
			return str(id)
	return ""


# One look at the state; true when it did something that needs another look.
func _run_once() -> bool:
	var svc = _svc()
	if svc == null:
		return false
	var defs := StoryRules.stories(_include_test())
	if defs.is_empty():
		return false
	var story_state = svc.state.get_at("story", {})
	if not (story_state is Dictionary):
		story_state = {}
	var quest_state = svc.state.get_at("quests", {})
	if not (quest_state is Dictionary):
		quest_state = {}
	var id := _in_progress(defs, story_state)
	if id == "":
		var avail := StoryRules.available(defs, story_state, quest_state)
		if avail.is_empty():
			return false
		var r = await svc.request("story_start", {"id": avail[0]})
		if not bool(r.get("ok", false)):
			return false
		_entered["%s|0" % avail[0]] = true
		return true
	var def: Dictionary = defs[id]
	var step := StoryRules.current_step(def, story_state[id])
	if step.is_empty():
		return false
	var i: int = int(step.index)
	var key := "%s|%d" % [id, i]
	var kind := str(step.get("kind", ""))
	match kind:
		"quest":
			return await _quest_step(svc, def, id, i, key, step)
		"bedtime", "cutscene", "dialogue":
			# the step's own scene plays once per session; a refused story_step
			# only retries the advance (with a back-off), never the scene
			if not _hooked.has(key + "|main"):
				if kind == "bedtime" and not _slept:
					return false
				if not _ui_free():
					return false
				if kind == "bedtime":
					_slept = false
				_hooked[key + "|main"] = true
				await _hook(def, key, step, "on_start")
				await _play_target(def, str(step.get("dialogue" if kind == "dialogue" else "scene", "")))
		_:
			return false
	await _hook(def, key, step, "on_done")
	return await _advance(svc, id, i, key)


func _quest_step(svc, def: Dictionary, id: String, i: int, key: String, step: Dictionary) -> bool:
	var qstate = svc.state.get_at("quests/" + StoryRules.quest_id(id, i), {})
	var done: bool = qstate is Dictionary and str(qstate.get("s", "")) == "done"
	if not done:
		# the quest was just handed out by this runner: its on_start scene plays once
		if _entered.has(key) and not _hooked.has(key + "|on_start") and _ui_free():
			return await _hook(def, key, step, "on_start")
		return false
	if not _ui_free():
		return false
	await _hook(def, key, step, "on_done")
	return await _advance(svc, id, i, key)


func _advance(svc, id: String, i: int, key: String) -> bool:
	if _clock < float(_retry_at.get(key, 0.0)):
		return false # story_step was refused a moment ago: wait
	var r = await svc.request("story_step", {"id": id, "step": i})
	if not bool(r.get("ok", false)):
		var n: int = int(_fails.get(key, 0)) + 1
		_fails[key] = n
		_retry_at[key] = _clock + minf(RETRY_MAX, pow(2.0, float(n)))
		return false
	_fails.erase(key)
	_retry_at.erase(key)
	_entered["%s|%d" % [id, i + 1]] = true
	_entered.erase(key)
	# W1.14: the story's last step is a diary line (spec §3.2 story_done).
	if svc.state.get_at("story/" + id + "/done", false) == true:
		var title := str(StoryRules.stories().get(id, {}).get("title", id))
		svc.request("diary_note", {"key": "story_done", "args": {"story": title}})
	return true


# Play a step's on_start / on_done scene or dialogue once. True when it played.
func _hook(def: Dictionary, key: String, step: Dictionary, which: String) -> bool:
	var flag := key + "|" + which
	if _hooked.has(flag):
		return false
	_hooked[flag] = true
	var target = step.get(which)
	if target == null or str(target) == "":
		return false
	await _play_target(def, str(target))
	return true


# A dialogue id (its lines) or a scene id (storybook / cutscene), from the story def.
func _play_target(def: Dictionary, target: String) -> void:
	if target == "":
		return
	var cast = def.get("cast", {})
	if not (cast is Dictionary):
		cast = {}
	var dialogues = def.get("dialogues", {})
	var scenes = def.get("scenes", {})
	_ui = true
	_lock()
	if dialogues is Dictionary and (dialogues as Dictionary).has(target):
		_ensure_dialogue()
		await dialogue.play((dialogues as Dictionary)[target], cast)
	elif scenes is Dictionary and (scenes as Dictionary).has(target):
		var sc: Dictionary = (scenes as Dictionary)[target]
		if str(sc.get("type", "")) == "storybook":
			_ensure_storybook()
			await storybook.play(sc, cast)
		else:
			_ensure_cutscene()
			await cutscene.play(sc.get("shots", []), cast)
	_ui = false
	_release_wait = RELEASE_TICKS


func _ensure_dialogue() -> void:
	if dialogue == null or not is_instance_valid(dialogue):
		dialogue = Dialogue.new()
		add_child(dialogue)
		dialogue.setup(game)


func _ensure_storybook() -> void:
	if storybook == null or not is_instance_valid(storybook):
		storybook = Storybook.new()
		add_child(storybook)
		storybook.setup(game)


func _ensure_cutscene() -> void:
	_ensure_dialogue()
	if cutscene == null or not is_instance_valid(cutscene):
		cutscene = Cutscene.new()
		add_child(cutscene)
		cutscene.setup(game)
		cutscene.dialogue = dialogue # the one Dialogue: never two at once


func _lock() -> void:
	_release_wait = 0
	if _owns_lock or game == null or not is_instance_valid(game) or not ("movement_locked" in game):
		return
	if not game.movement_locked:
		game.movement_locked = true
		_owns_lock = true


func _unlock() -> void:
	if _owns_lock and game != null and is_instance_valid(game):
		game.movement_locked = false
	_owns_lock = false


func _exit_tree() -> void:
	_unlock()

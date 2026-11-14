extends RefCounted
# game/core/actions/StoryActions.gd: starting a village legend and walking it
# step by step (plan 6) as GameService handlers. Rules: StoryRules. State:
# story/<id> = {"step": int, "done": bool}. Quest steps advance only from the
# quest's own state (quests/story_<id>_<i>/s == "done"); bedtime / cutscene /
# dialogue steps take the client's "I have seen it" (they pay nothing). Rewards
# are paid once, on the last step. Params carry only the intent: the story id
# (and optionally the step index the client believes it is on).

const Events = preload("res://game/core/Events.gd")
const StoryRules = preload("res://game/core/StoryRules.gd")
const QuestRules = preload("res://game/core/QuestRules.gd")
const PageRules = preload("res://game/core/PageRules.gd")


static func register(service) -> void:
	service.register("story_start", _start)
	service.register("story_step", _step)


static func _defs(svc) -> Dictionary:
	return StoryRules.stories(bool(svc.get_meta("include_test", false)))


static func _dict_at(svc, path: String) -> Dictionary:
	var v = svc.state.get_at(path, {})
	return v if v is Dictionary else {}


static func _have(svc) -> Callable:
	return func(item: String) -> int: return int(svc.inventory.count(item)) if svc.inventory != null else 0


# Events for arriving at step i: a quest step starts its quest (unless the
# player's state already has it).
static func _enter(svc, def: Dictionary, i: int) -> Array:
	var qd := StoryRules.quest_def(def, i)
	if qd.is_empty():
		return []
	var have: Dictionary = _dict_at(svc, "quests/" + str(qd.id))
	if not have.is_empty():
		return []
	var started := QuestRules.start(qd, svc.day(), _have(svc))
	return [Events.put("quests/" + str(qd.id), started.q), Events.toast("Nhận nhiệm vụ: %s" % str(qd.title))]


static func _start(svc, p: Dictionary) -> Dictionary:
	var id := str(p.get("id", ""))
	var defs := _defs(svc)
	if not defs.has(id):
		return {"ok": false, "error": "no_story"}
	var def: Dictionary = defs[id]
	var st := _dict_at(svc, "story/" + id)
	if not st.is_empty():
		return {"ok": false, "error": "done" if bool(st.get("done", false)) else "started"}
	if not StoryRules.requires_met(def, _dict_at(svc, "story"), _dict_at(svc, "quests")):
		return {"ok": false, "error": "locked"}
	var events: Array = [Events.put("story/" + id, {"step": 0, "done": false})]
	events.append_array(_enter(svc, def, 0))
	return {"ok": true, "events": events}


static func _step(svc, p: Dictionary) -> Dictionary:
	var id := str(p.get("id", ""))
	var defs := _defs(svc)
	if not defs.has(id):
		return {"ok": false, "error": "no_story"}
	var def: Dictionary = defs[id]
	var st := _dict_at(svc, "story/" + id)
	if st.is_empty():
		return {"ok": false, "error": "not_started"}
	if bool(st.get("done", false)):
		return {"ok": false, "error": "done"}
	var steps := StoryRules.steps_of(def)
	var i := int(st.get("step", 0))
	if i < 0 or i >= steps.size() or not (steps[i] is Dictionary):
		return {"ok": false, "error": "bad_state"}
	# an optional intent: the step the client believes it is on (stops a double call)
	if p.has("step") and int(p.get("step", -1)) != i:
		return {"ok": false, "error": "wrong_step"}
	var step: Dictionary = steps[i]
	if str(step.get("kind", "")) == "quest":
		var qstate := _dict_at(svc, "quests/" + StoryRules.quest_id(id, i))
		if str(qstate.get("s", "")) != "done":
			return {"ok": false, "error": "not_ready"}
	var events: Array = []
	if i + 1 < steps.size():
		events.append(Events.put("story/" + id, {"step": i + 1, "done": false}))
		events.append_array(_enter(svc, def, i + 1))
		return {"ok": true, "events": events}
	# the last step: done, the step's rewards, the unlock
	events.append(Events.put("story/" + id, {"step": steps.size(), "done": true}))
	var rewards = step.get("rewards", [])
	if rewards is Array:
		var tally := {} # pages held so far in this batch (PageRules)
		for r in rewards:
			if r is Dictionary and int(r.get("n", 0)) > 0 and str(r.get("kind", "")) != "":
				if str(r.kind) == "page":
					# a technique page goes through the same rule as a chest's: the page
					# that completes a technique also unlocks it (once)
					events.append_array(PageRules.grant_page(svc, str(r.get("id", "")), int(r.n), "story", tally))
				else:
					events.append(Events.grant(str(r.kind), str(r.get("id", "")), int(r.n), "story"))
	events.append(Events.unlock("story_" + id))
	events.append(Events.toast("Xong truyện: %s" % str(def.get("title", id))))
	return {"ok": true, "events": events}

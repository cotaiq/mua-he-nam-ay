extends RefCounted
# game/core/QuestRules.gd: the pure rules of the quest book (plan 3). Quests are
# data (assets/data/quests/<group>.json, {"version": 1, "quests": [...]}); the
# state of one quest is quests/<id> = {"s": "active"|"done", "step": int,
# "n": int, "day": int}. Nothing here writes state: QuestActions turns the
# results into events.
#
# step types: talk (target), go_to (target, radius), collect (item, n),
# deliver (item, n, target: talk to target with the items, which are spent),
# subdue (kind, n, optional tag), solve (target = puzzle id), win (target = activity id).
# A subdue step with a `tag` counts only the events that carry the same tag (a story's own
# enemies, e.g. "lam_tac"), and one without a tag counts only untagged events.

const Events = preload("res://game/core/Events.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const StoryRules = preload("res://game/core/StoryRules.gd")
const BoardJobs = preload("res://game/quest/BoardJobs.gd")
const EcologyRules = preload("res://game/core/EcologyRules.gd")

# "state" (systemic pass 2026-10-28): done when a value of the state holds, not
# when something is reported: {type: "state", path, op: ">=" | "<=" | "==" | "!=",
# value, fallback?, target? (a place or zone for the compass)}. It passes the moment
# it is reached if it is already true, and on any later event once it is.
const STEP_TYPES := ["talk", "go_to", "collect", "deliver", "subdue", "solve", "win", "state"]
const STATE_OPS := [">=", "<=", "==", "!="]
const REPEATS := ["once", "daily", "season"]
const MARKERS := ["exact", "coarse"]


# id -> def, from every table quests/* (tables with "test_only": true only when include_test).
# qstates (the quests/ state) adds the notice board's postings of the day: their defs
# are generated from the records (BoardJobs), so they exist only where the state is given.
static func defs(include_test := false, qstates := {}) -> Dictionary:
	var out: Dictionary = {}
	for name in DataStore.names():
		if not name.begins_with("quests/"):
			continue
		var t: Dictionary = DataStore.table(name)
		if bool(t.get("test_only", false)) and not include_test:
			continue
		var list = t.get("quests", [])
		if not (list is Array):
			continue
		for d in list:
			if d is Dictionary and str(d.get("id", "")) != "":
				out[str(d.id)] = d
	out.merge(StoryRules.quest_defs(include_test)) # the generated story_<id>_<i> quests (plan 6)
	if qstates is Dictionary and not (qstates as Dictionary).is_empty():
		out.merge(BoardJobs.defs_from_state(qstates)) # the generated job_<day>_<i> board postings (Q6)
		out.merge(EcologyRules.defs_from_state(qstates)) # the world's situations su_<zone> (an overrun pest zone)
	return out


static func steps_of(def: Dictionary) -> Array:
	var s = def.get("steps", [])
	return s if s is Array else []


# "" when the quest can be taken now, else the reason: "active", "done", "locked", "level",
# "expired" (a board posting from an earlier day).
static func can_accept(def: Dictionary, qstates: Dictionary, level: int, flags: Dictionary, day: int) -> String:
	var id := str(def.get("id", ""))
	var q = qstates.get(id, {})
	if not (q is Dictionary):
		q = {}
	var repeat := str(def.get("repeat", "once"))
	var s := str(q.get("s", ""))
	# a daily quest from an earlier day counts as not done (an unfinished one has expired)
	var stale: bool = repeat == "daily" and int(q.get("day", -1)) != day
	if s == "posted" and stale:
		return "expired" # yesterday's board posting
	if s == "active" and not stale:
		return "active"
	if s == "done" and not stale:
		return "done"
	var req = def.get("requires", {})
	if not (req is Dictionary):
		req = {}
	for other in req.get("done", []):
		var oq = qstates.get(str(other), {})
		if not (oq is Dictionary) or str(oq.get("s", "")) != "done":
			return "locked"
	var need_flags = req.get("flags", {})
	if need_flags is Dictionary:
		for f in need_flags:
			if not flags.has(f) or flags[f] != need_flags[f]:
				return "locked"
	if level < int(req.get("level", 1)):
		return "level"
	return ""


# Quest ids this giver has on offer now, in file order.
static func offers(giver: String, qstates: Dictionary, level: int, flags: Dictionary, day: int, include_test := false) -> Array[String]:
	var out: Array[String] = []
	var d := defs(include_test)
	for id in d:
		if str(d[id].get("giver", "")) == giver and not bool(d[id].get("auto", false)) and can_accept(d[id], qstates, level, flags, day) == "":
			out.append(str(id))
	return out


# Does this event fit the step the quest is on? A step may list alternatives in
# "any": [{type, target/kind/kinds/item, n?}, ...]: the step passes by any of
# them (a fox driven off by the fan, by arrows or by a blast all count; a job
# done by talking or by winning). Returns the matching step or alternative, or {}.
static func _match(step: Dictionary, event: Dictionary) -> Dictionary:
	if _matches_one(step, event):
		return step
	var alts = step.get("any", [])
	if alts is Array:
		for alt in alts:
			if alt is Dictionary and _matches_one(alt, event):
				return alt
	return {}


static func _matches(step: Dictionary, event: Dictionary) -> bool:
	return not _match(step, event).is_empty()


static func _matches_one(step: Dictionary, event: Dictionary) -> bool:
	var et := str(event.get("type", ""))
	match str(step.get("type", "")):
		"talk", "go_to", "solve", "win":
			return et == str(step.type) and str(event.get("target", "")) == str(step.get("target", ""))
		"subdue":
			return et == "subdue" and str(event.get("kind", "")) in subdue_kinds(step) and str(event.get("tag", "")) == str(step.get("tag", ""))
		"collect":
			return et == "collect" and str(event.get("item", "")) == str(step.get("item", ""))
		"deliver":
			return et == "talk" and str(event.get("target", "")) == str(step.get("target", ""))
	return false


# The kinds a subdue step counts: its "kind" and any of "kinds".
static func subdue_kinds(step: Dictionary) -> Array:
	var out: Array = []
	if str(step.get("kind", "")) != "":
		out.append(str(step.kind))
	var more = step.get("kinds", [])
	if more is Array:
		for k in more:
			out.append(str(k))
	return out


# Is a state step true now? ctx.call(path, fallback) reads the state.
static func state_holds(step: Dictionary, ctx: Callable) -> bool:
	if not ctx.is_valid() or str(step.get("path", "")) == "":
		return false
	var v = ctx.call(str(step.path), step.get("fallback", null))
	var want = step.get("value", null)
	match str(step.get("op", ">=")):
		">=":
			return v != null and float(v) >= float(want)
		"<=":
			return v != null and float(v) <= float(want)
		"==":
			return v == want or (v != null and want != null and str(v) == str(want))
		"!=":
			return not (v == want or (v != null and want != null and str(v) == str(want)))
	return false


# Deed counters the quest book keeps of what the player did, quest or not
# (QuestActions._event writes them), so a step can count what was done before
# it came up: daily/counters/<deed_key> (today) and world/deeds/<key> (ever).
static func deed_key(kind: String, tag := "") -> String:
	return "deed_subdue_%s%s" % [kind, ("__" + tag) if tag != "" else ""]


# How much of a subdue step was already done before it came up. "credit":
# "today" counts today's deeds (the default of a daily quest: the foxes driven
# off this morning count for the challenge taken at noon), "ever" all of them,
# "none" nothing (the default of a once quest; a tagged story step counts only
# its own tag).
static func prior_credit(def: Dictionary, step: Dictionary, ctx: Callable) -> int:
	if not ctx.is_valid() or str(step.get("type", "")) != "subdue":
		return 0
	var mode := str(step.get("credit", "today" if str(def.get("repeat", "once")) == "daily" else "none"))
	if mode == "none":
		return 0
	var n := 0
	for k in subdue_kinds(step):
		var key := deed_key(str(k), str(step.get("tag", "")))
		n += int(ctx.call(("daily/counters/" if mode == "today" else "world/deeds/") + key, 0))
	return n


# Moves an active quest along on one event (at most one step, then the steps
# already true pass: a collect step whose items are in the bag, a state step
# that holds, a subdue step already done today for a daily quest).
# Returns {"q": new state, "changed": bool, "done": bool, "spend": [{item, n}]}.
# have.call(item) -> how many of it the bag holds; ctx.call(path, fallback) ->
# a state value (state steps and deed credit; an invalid ctx leaves them out).
# A state step is checked on every event (type "check" exists only for that).
static func advance(def: Dictionary, q: Dictionary, event: Dictionary, have: Callable, ctx := Callable()) -> Dictionary:
	var out := {"q": q, "changed": false, "done": false, "spend": []}
	var steps := steps_of(def)
	var i := int(q.get("step", 0))
	if str(q.get("s", "")) != "active" or i < 0 or i >= steps.size():
		return out
	if not _valid_step(steps[i], def, i):
		return out
	var step: Dictionary = steps[i]
	var nq: Dictionary = q.duplicate(true)
	var spend: Array = []
	if str(step.get("type", "")) == "state":
		if not state_holds(step, ctx):
			var alt := _match(step, event) # a state step may still list event alternatives
			if alt.is_empty():
				return out
	else:
		var m := _match(step, event)
		if m.is_empty():
			return out
		match str(m.get("type", "")):
			"subdue":
				nq["n"] = int(q.get("n", 0)) + 1
				if int(nq.n) < int(m.get("n", step.get("n", 1))):
					out.q = nq
					out.changed = true
					return out
			"collect":
				if int(have.call(str(m.get("item", "")))) < int(m.get("n", 1)):
					return out
			"deliver":
				if int(have.call(str(m.get("item", "")))) < int(m.get("n", 1)):
					return out
				spend.append({"item": str(m.get("item", "")), "n": int(m.get("n", 1))})
	nq = _next_step(def, nq, have, ctx)
	out.q = nq
	out.changed = true
	out.done = str(nq.get("s", "")) == "done"
	out.spend = spend
	return out


# A step must be an object with a known type; collect and deliver also need an
# item, a state step a path and a known op. A bad one is reported once and never
# raises (DataStore lists them too).
static func _valid_step(step, def: Dictionary, i: int) -> bool:
	var ok: bool = step is Dictionary and str(step.get("type", "")) in STEP_TYPES
	if ok and str(step.type) in ["collect", "deliver"] and str(step.get("item", "")) == "":
		ok = false
	if ok and str(step.type) == "state" and (str(step.get("path", "")) == "" or not (str(step.get("op", ">=")) in STATE_OPS)):
		ok = false
	if not ok:
		push_warning("QuestRules: quest %s step %d is malformed" % [str(def.get("id", "?")), i])
	return ok


# Is this step already done as it comes up (bag, state, today's deeds)?
# Returns -1 when it is, else the n it starts at (a subdue step's prior credit).
static func _entry(def: Dictionary, st: Dictionary, have: Callable, ctx: Callable) -> int:
	match str(st.get("type", "")):
		"collect":
			if int(have.call(str(st.get("item", "")))) >= int(st.get("n", 1)):
				return -1
		"state":
			if state_holds(st, ctx):
				return -1
		"subdue":
			var c := prior_credit(def, st, ctx)
			if c >= int(st.get("n", 1)):
				return -1
			return c
	return 0


# Goes to the next step; steps already done as they come up pass on the spot
# (_entry), and a malformed step is skipped.
static func _next_step(def: Dictionary, q: Dictionary, have: Callable, ctx := Callable()) -> Dictionary:
	var steps := steps_of(def)
	var i := int(q.get("step", 0)) + 1
	q["n"] = 0
	while i < steps.size():
		if not _valid_step(steps[i], def, i):
			i += 1
			continue
		var e := _entry(def, steps[i], have, ctx)
		if e < 0:
			i += 1
			continue
		q["n"] = e
		break
	q["step"] = i
	if i >= steps.size():
		q["s"] = "done"
	return q


# A fresh state for a quest just accepted; first steps already done pass at once
# (the items in the bag, a state that holds, today's deeds for a daily quest). {"q", "done"}.
static func start(def: Dictionary, day: int, have: Callable, ctx := Callable()) -> Dictionary:
	var q := {"s": "active", "step": -1, "n": 0, "day": day}
	var steps := steps_of(def)
	var any_valid := false
	for st in steps:
		any_valid = any_valid or (st is Dictionary and str(st.get("type", "")) in STEP_TYPES)
	if not steps.is_empty() and not any_valid:
		q["step"] = 0 # nothing but junk (DataStore reports it): never finished, never paid
		return {"q": q, "done": false}
	q = _next_step(def, q, have, ctx)
	return {"q": q, "done": str(q.get("s", "")) == "done"}


# The rewards of a finished quest as grant events, then the toast.
static func reward_events(def: Dictionary) -> Array:
	var out: Array = []
	var rewards = def.get("rewards", [])
	if not (rewards is Array):
		push_warning("QuestRules: quest %s rewards is not an array" % str(def.get("id", "?")))
		rewards = []
	for r in rewards:
		if not (r is Dictionary):
			push_warning("QuestRules: quest %s has a reward that is not an object" % str(def.get("id", "?")))
			continue
		var n := int(r.get("n", 0))
		var kind := str(r.get("kind", ""))
		if n > 0 and kind != "":
			out.append(Events.grant(kind, str(r.get("id", "")), n, "Nhiệm vụ"))
	var text := "Xong nhiệm vụ: %s" % str(def.get("title", ""))
	if str(def.get("done_toast", "")) != "":
		text += "\n" + str(def.done_toast) # a line said by the giver, in the same toast
	out.append(Events.toast(text))
	return out


# The items and things a quest hands over when it is taken (def.on_accept, the same
# {kind, id, n} shape as rewards): the post office gives the letter it asks to carry.
static func accept_events(def: Dictionary) -> Array:
	var out: Array = []
	var list = def.get("on_accept", [])
	if not (list is Array):
		return out
	for r in list:
		if r is Dictionary and int(r.get("n", 0)) > 0 and str(r.get("kind", "")) != "":
			out.append(Events.grant(str(r.kind), str(r.get("id", "")), int(r.n), "quest"))
	return out

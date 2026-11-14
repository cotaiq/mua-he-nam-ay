extends RefCounted
# game/core/StoryRules.gd: the pure rules of the village legends (plan 6). A story
# is data (assets/data/stories/<id>.json, see validate for the format): a linear
# list of steps (bedtime storybook, quest, cutscene, dialogue). Progress lives
# in state at story/<id> = {"step": int, "done": bool}. Quest steps become
# generated quests `story_<id>_<i>` (giver "story", auto) that QuestRules.defs
# merges in. Nothing here writes state: StoryActions turns results into events.

const DataStore = preload("res://game/core/DataStore.gd")

const KINDS := ["bedtime", "quest", "cutscene", "dialogue"]
# speakers a line may have; any other id must be declared in the story's "cast"
# the friends a step's "hint" may name (cast.json: Cu Tí, Cái Hoa, Thằng Tèo)
const HINT_FRIENDS := ["ti", "hoa", "teo"]
const WHO := ["narrator", "player", "me", "ba", "ti", "hoa", "teo", "truong_thon"]
const SCENE_TYPES := ["storybook", "cutscene"]
const REWARD_KINDS := ["xu", "item", "material", "page", "stamp", "xp"]


static var _stories_cache: Dictionary = {} # include_test -> stories()
static var _quests_cache: Dictionary = {} # include_test -> quest_defs()


static func quest_id(story_id: String, step_index: int) -> String:
	return "story_%s_%d" % [story_id, step_index]


# id -> story def, from every table stories/* (tables with "test_only": true only
# when include_test), in file-name order.
static func stories(include_test := false) -> Dictionary:
	if _stories_cache.has(include_test):
		return _stories_cache[include_test]
	var out: Dictionary = {}
	_stories_cache[include_test] = out
	for name in DataStore.names():
		if not name.begins_with("stories/"):
			continue
		var t: Dictionary = DataStore.table(name)
		if bool(t.get("test_only", false)) and not include_test:
			continue
		if str(t.get("id", "")) == "":
			continue
		var bad := validate(t)
		if not bad.is_empty():
			push_warning("StoryRules: %s skipped: %s" % [name, bad[0]])
			continue
		out[str(t.id)] = t
	return out


# Forget the cached stories and their quests (DataStore.clear_cache calls it; tools that change the tables too).
static func reload() -> void:
	_stories_cache.clear()
	_quests_cache.clear()


static func steps_of(def: Dictionary) -> Array:
	var s = def.get("steps", [])
	return s if s is Array else []


static func _dict(v) -> Dictionary:
	return v if v is Dictionary else {}


static func _whole(v) -> bool:
	return v is int or (v is float and v == floorf(v))


static func _num(v) -> bool:
	return (v is int or v is float) and is_finite(float(v))


static func _vec3(v) -> bool:
	if not (v is Array) or (v as Array).size() != 3:
		return false
	for c in v:
		if not _num(c):
			return false
	return true


# ---------------------------------------------------------------- validation

# Problems in one story def (empty = fine). Format:
#   {"version": 1, "id", "title", "chapter": int >= 1,
#    "requires": {"done_quests": [quest ids], "stories_done": [story ids]},
#    "cast": {who id: {"name"}}   (optional; extra speakers)
#    "steps": [{"id", "kind": bedtime|quest|cutscene|dialogue,
#        bedtime / cutscene: "scene"; dialogue: "dialogue";
#        quest: "quest": {"title", "steps": [quest steps], "marker"?, "rewards": []},
#        "on_start"?, "on_done"?: a dialogue or scene id, "night_only"?: bool,
#        "party"?: bool (the three friends follow the player while this step is current),
#        "hint"?: what a friend says when talked to during the step: a string or an array of
#                 strings (Cái Hoa's), or an object {ti|hoa|teo: string or array of strings},
#        "rewards"?: [{"kind", "id", "n"}]  (last step only)}],
#    "dialogues": {id: [{"who", "text"}]},
#    "scenes": {id: {"type": "storybook", "pages": [{"art", "text"}], "narrator_end"?}
#              | {"type": "cutscene", "shots": [{"cam": [x,y,z], "look": [x,y,z], "t", "text", "who"}]}}}
static func validate(d: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var id := str(d.get("id", ""))
	if id == "" or id.contains("/") or id.contains("|") or id.contains(" "):
		out.append("bad or missing id '%s'" % id)
	if str(d.get("title", "")) == "":
		out.append("%s: needs a title" % id)
	if not _whole(d.get("chapter")) or int(d.get("chapter")) < 1:
		out.append("%s: chapter must be a whole number >= 1" % id)
	var req = d.get("requires", {})
	if not (req is Dictionary):
		out.append("%s: requires must be an object" % id)
	else:
		for key in ["done_quests", "stories_done"]:
			var list = req.get(key, [])
			if not (list is Array):
				out.append("%s: requires.%s must be an array" % [id, key])
				continue
			for x in list:
				if not (x is String) or str(x) == "":
					out.append("%s: requires.%s has a bad entry" % [id, key])
	var cast = d.get("cast", {})
	var speakers: Array = WHO.duplicate()
	if not (cast is Dictionary):
		out.append("%s: cast must be an object" % id)
	else:
		for c in cast:
			if not (cast[c] is Dictionary) or str(cast[c].get("name", "")) == "":
				out.append("%s: cast member %s needs a name" % [id, str(c)])
			speakers.append(str(c))
	var dialogues = d.get("dialogues", {})
	var scenes = d.get("scenes", {})
	if not (dialogues is Dictionary):
		out.append("%s: dialogues must be an object" % id)
		dialogues = {}
	if not (scenes is Dictionary):
		out.append("%s: scenes must be an object" % id)
		scenes = {}
	for dn in dialogues:
		var lines = dialogues[dn]
		if not (lines is Array) or (lines as Array).is_empty():
			out.append("%s: dialogue %s needs lines" % [id, str(dn)])
			continue
		for line in lines:
			if not (line is Dictionary) or str(line.get("text", "")) == "":
				out.append("%s: dialogue %s has a line without text" % [id, str(dn)])
			elif not (str(line.get("who", "")) in speakers):
				out.append("%s: dialogue %s has an unknown speaker '%s'" % [id, str(dn), str(line.get("who", ""))])
	for sn in scenes:
		out.append_array(_scene_problems(id, str(sn), scenes[sn], speakers))
	var steps = d.get("steps")
	if not (steps is Array) or (steps as Array).is_empty():
		out.append("%s: needs steps" % id)
		return out
	var seen := {}
	for i in (steps as Array).size():
		var st = steps[i]
		if not (st is Dictionary):
			out.append("%s: step %d is not an object" % [id, i])
			continue
		var sid := str(st.get("id", ""))
		if sid == "":
			out.append("%s: step %d needs an id" % [id, i])
		elif seen.has(sid):
			out.append("%s: duplicate step id %s" % [id, sid])
		seen[sid] = true
		var kind := str(st.get("kind", ""))
		if not (kind in KINDS):
			out.append("%s: step %s has an unknown kind '%s'" % [id, sid, kind])
			continue
		match kind:
			"bedtime", "cutscene":
				var sc = str(st.get("scene", ""))
				if not scenes.has(sc):
					out.append("%s: step %s names a missing scene '%s'" % [id, sid, sc])
				elif str(_dict(scenes[sc]).get("type", "")) != ("storybook" if kind == "bedtime" else "cutscene"):
					out.append("%s: step %s (%s) needs a %s scene" % [id, sid, kind, "storybook" if kind == "bedtime" else "cutscene"])
			"dialogue":
				if not dialogues.has(str(st.get("dialogue", ""))):
					out.append("%s: step %s names a missing dialogue '%s'" % [id, sid, str(st.get("dialogue", ""))])
			"quest":
				var q = st.get("quest")
				if not (q is Dictionary):
					out.append("%s: quest step %s needs a quest object" % [id, sid])
				else:
					if str(q.get("title", "")) == "":
						out.append("%s: quest step %s needs a title" % [id, sid])
					var qs = q.get("steps")
					if not (qs is Array) or (qs as Array).is_empty():
						out.append("%s: quest step %s needs quest steps" % [id, sid])
					var qr = q.get("rewards", [])
					if not (qr is Array) or not (qr as Array).is_empty():
						out.append("%s: quest step %s: put rewards on the story step (last step), not inside the quest" % [id, sid])
		for hook in ["on_start", "on_done"]:
			if st.has(hook) and st[hook] != null:
				var target := str(st[hook])
				if not dialogues.has(target) and not scenes.has(target):
					out.append("%s: step %s %s names a missing dialogue or scene '%s'" % [id, sid, hook, target])
		if st.has("party") and not (st.party is bool):
			out.append("%s: step %s party must be true or false" % [id, sid])
		if st.has("hint"):
			out.append_array(_hint_problems(id, sid, st.hint))
		if st.has("rewards"):
			var rw = st.rewards
			if not (rw is Array):
				out.append("%s: step %s rewards must be an array" % [id, sid])
			elif not (rw as Array).is_empty():
				if i != (steps as Array).size() - 1:
					out.append("%s: step %s has rewards but is not the last step (rewards only on the last step)" % [id, sid])
				for r in rw:
					if not (r is Dictionary) or not (str(r.get("kind", "")) in REWARD_KINDS):
						out.append("%s: step %s has a reward with an unknown kind" % [id, sid])
					elif not _whole(r.get("n")) or int(r.get("n")) < 1:
						out.append("%s: step %s reward amount must be a whole number >= 1" % [id, sid])
	return out


# A step's "hint": text, a list of texts, or {friend id: text or list of texts}.
static func _hint_problems(id: String, sid: String, hint) -> Array[String]:
	var out: Array[String] = []
	if hint is Dictionary:
		if (hint as Dictionary).is_empty():
			out.append("%s: step %s hint is empty" % [id, sid])
		for who in hint:
			if not (str(who) in HINT_FRIENDS):
				out.append("%s: step %s hint names '%s', which is not one of %s" % [id, sid, str(who), str(HINT_FRIENDS)])
			elif not _hint_text_ok(hint[who]):
				out.append("%s: step %s hint for %s must be a text or a list of texts" % [id, sid, str(who)])
	elif not _hint_text_ok(hint):
		out.append("%s: step %s hint must be a text, a list of texts or an object {friend: text}" % [id, sid])
	return out


static func _hint_text_ok(v) -> bool:
	if v is String:
		return str(v).strip_edges() != ""
	if v is Array and not (v as Array).is_empty():
		for t in v:
			if not (t is String) or str(t).strip_edges() == "":
				return false
		return true
	return false


static func _scene_problems(id: String, sn: String, sc, speakers: Array) -> Array[String]:
	var out: Array[String] = []
	if not (sc is Dictionary) or not (str(sc.get("type", "")) in SCENE_TYPES):
		out.append("%s: scene %s has an unknown type" % [id, sn])
		return out
	if str(sc.type) == "storybook":
		var pages = sc.get("pages")
		if not (pages is Array) or (pages as Array).is_empty():
			out.append("%s: scene %s needs pages" % [id, sn])
		else:
			for p in pages:
				if not (p is Dictionary) or str(p.get("text", "")) == "":
					out.append("%s: scene %s has a page without text" % [id, sn])
	else:
		var shots = sc.get("shots")
		if not (shots is Array) or (shots as Array).is_empty():
			out.append("%s: scene %s needs shots" % [id, sn])
		else:
			for s in shots:
				if not (s is Dictionary):
					out.append("%s: scene %s has a shot that is not an object" % [id, sn])
					continue
				if not _vec3(s.get("cam")):
					out.append("%s: scene %s has a shot whose cam is not [x, y, z]" % [id, sn])
				if not _vec3(s.get("look")):
					out.append("%s: scene %s has a shot whose look is not [x, y, z]" % [id, sn])
				if not _num(s.get("t")) or float(s.get("t")) <= 0.0:
					out.append("%s: scene %s has a shot whose t is not > 0" % [id, sn])
				if s.has("who") and not (str(s.who) in speakers):
					out.append("%s: scene %s has a shot with an unknown speaker '%s'" % [id, sn, str(s.who)])
	return out


# ------------------------------------------------------------ progress rules

# Are the story's requires met? Quests must be done, other stories finished.
static func requires_met(def: Dictionary, story_state: Dictionary, quest_state: Dictionary) -> bool:
	var req = def.get("requires", {})
	if not (req is Dictionary):
		return true
	for q in req.get("done_quests", []):
		var qs = quest_state.get(str(q), {})
		if not (qs is Dictionary) or str(qs.get("s", "")) != "done":
			return false
	for s in req.get("stories_done", []):
		var ss = story_state.get(str(s), {})
		if not (ss is Dictionary) or not bool(ss.get("done", false)):
			return false
	return true


# Story ids not started yet whose requires are met, by chapter then table order.
static func available(all_stories: Dictionary, story_state: Dictionary, quest_state: Dictionary) -> Array[String]:
	var rows: Array = [] # [chapter, order, id]
	var order := 0
	for id in all_stories:
		order += 1
		var def = all_stories[id]
		if not (def is Dictionary):
			continue
		var st = story_state.get(str(id), {})
		if st is Dictionary and not (st as Dictionary).is_empty():
			continue
		if not requires_met(def, story_state, quest_state):
			continue
		rows.append([int(def.get("chapter", 1)), order, str(id)])
	rows.sort_custom(func(a, b) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	var out: Array[String] = []
	for r in rows:
		out.append(r[2])
	return out


# The step the story is on, with its position as "index"; {} when the story is
# not started, done, or the position is out of range.
static func current_step(def: Dictionary, st: Dictionary) -> Dictionary:
	if st.is_empty() or bool(st.get("done", false)):
		return {}
	var i := int(st.get("step", 0))
	var steps := steps_of(def)
	if i < 0 or i >= steps.size() or not (steps[i] is Dictionary):
		return {}
	var out: Dictionary = (steps[i] as Dictionary).duplicate(true)
	out["index"] = i
	return out


# ------------------------------------------------------------ generated quests

# The full quest def for QuestRules of a quest step ({} for other steps). It
# carries no rewards of its own: the story pays on its last step.
static func quest_def(def: Dictionary, step_index: int) -> Dictionary:
	var steps := steps_of(def)
	if step_index < 0 or step_index >= steps.size() or not (steps[step_index] is Dictionary):
		return {}
	var st: Dictionary = steps[step_index]
	var q = st.get("quest")
	if str(st.get("kind", "")) != "quest" or not (q is Dictionary):
		return {}
	return {
		"id": quest_id(str(def.get("id", "")), step_index),
		"title": str(q.get("title", "")),
		"giver": "story",
		"repeat": "once",
		"requires": {},
		"auto": true,
		"marker": str(q.get("marker", "exact")),
		"steps": (q.get("steps") as Array).duplicate(true) if q.get("steps") is Array else [],
		"rewards": [],
		"story": str(def.get("id", "")),
		"night_only": bool(st.get("night_only", false)),
	}


# Every generated quest def of one story, in step order.
static func quest_defs_of(def: Dictionary) -> Array:
	var out: Array = []
	for i in steps_of(def).size():
		var qd := quest_def(def, i)
		if not qd.is_empty():
			out.append(qd)
	return out


# id -> quest def of every story (QuestRules.defs merges this).
static func quest_defs(include_test := false) -> Dictionary:
	if _quests_cache.has(include_test):
		return _quests_cache[include_test]
	var out: Dictionary = {}
	_quests_cache[include_test] = out
	var all := stories(include_test)
	for id in all:
		for qd in quest_defs_of(all[id]):
			out[str(qd.id)] = qd
	return out

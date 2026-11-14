extends "res://game/quest/HintProvider.gd"
# game/quest/ScriptedHints.gd (plan 3, Q5): the hints from assets/data/hints.json.
# The first tier of the topic whose `when` matches the state wins (see the
# file's note for the conditions); one of its lines is picked with
# SeededRng([topic, asked]) so the same question at the same count always
# gets the same answer, and asking again gets another line.

const SeededRng = preload("res://game/core/SeededRng.gd")

const UNKNOWN := "Chuyện ấy ông chưa nghe ai kể, cháu hỏi chuyện khác nhé."
const NO_BIKE := "quanh đây"


func ask(topic: String, state: Dictionary) -> String:
	return answer(topic, state)


# ------------------------------------------------------------ pure helpers

static func _tiers(topic: String) -> Array:
	var t = DataStore.table("hints").get("topics", {})
	if not (t is Dictionary) or not t.has(topic) or not (t[topic] is Dictionary):
		return []
	var tiers = t[topic].get("tiers", [])
	return tiers if tiers is Array else []


static func _flags(state: Dictionary) -> Dictionary:
	var f = state.get("flags", {})
	return f if f is Dictionary else {}


# How many times this topic was asked before (profile/flags/asked_<topic>).
static func asked(topic: String, state: Dictionary) -> int:
	var v = _flags(state).get("asked_" + topic, 0)
	return maxi(0, int(v)) if (v is int or v is float) else 0


static func _truthy(v) -> bool:
	if v is bool:
		return v
	if v is int or v is float:
		return v != 0
	if v is String:
		return v != ""
	return v != null


static func _quest_is(state: Dictionary, id: String, want: String) -> bool:
	var q = state.get("quests", {})
	if not (q is Dictionary):
		return false
	var d = q.get(id, {})
	return d is Dictionary and str(d.get("s", "")) == want


# Does every condition of `when` hold? `topic` is the topic asked (for asked_min).
static func matches(when: Dictionary, state: Dictionary, topic := "") -> bool:
	for k in when:
		var need = when[k]
		match str(k):
			"quest_active":
				if not _quest_is(state, str(need), "active"):
					return false
			"quest_done":
				if not _quest_is(state, str(need), "done"):
					return false
			"flag":
				var names: Array = need if need is Array else [need]
				var any := false
				for n in names:
					if _truthy(_flags(state).get(str(n), null)):
						any = true
				if not any:
					return false
			"level_min":
				if int(state.get("level", 1)) < int(need):
					return false
			"asked_min":
				if asked(topic, state) < int(need):
					return false
			"has_bike_hint":
				if (str(state.get("bike_hint", "")) != "") != bool(need):
					return false
			_:
				return false # a condition this provider does not know never matches
	return true


# The index of the tier that answers, -1 when the topic does not exist.
static func tier_index(topic: String, state: Dictionary) -> int:
	var tiers := _tiers(topic)
	for i in tiers.size():
		var tier = tiers[i]
		if not (tier is Dictionary):
			continue
		var when = tier.get("when", {})
		if matches(when if when is Dictionary else {}, state, topic):
			return i
	return -1


static func tier_lines(topic: String, state: Dictionary) -> Array:
	var i := tier_index(topic, state)
	if i < 0:
		return []
	var lines = _tiers(topic)[i].get("lines", [])
	return lines if lines is Array else []


static func answer(topic: String, state: Dictionary) -> String:
	var lines := tier_lines(topic, state)
	if lines.is_empty():
		return UNKNOWN
	var r := SeededRng.rng([topic, asked(topic, state)])
	var line := str(lines[r.randi() % lines.size()])
	var bike := str(state.get("bike_hint", ""))
	return line.replace("{bike_hint}", bike if bike != "" else NO_BIKE)

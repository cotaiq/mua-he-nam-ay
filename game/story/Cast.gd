extends RefCounted
# game/story/Cast.gd (plan 6, S5): the storytelling cast as data (assets/data/cast.json):
# Bà nội, the three friends (Cu Tí, Cái Hoa, Thằng Tèo) and the names/colours of the other
# fixed speakers (Mẹ, ông trưởng thôn). Dialogue reads the names and colours from here when
# a story passes no cast of its own; Friends and Grandma read their outfits, places and
# words. Also the one helper that finds "the step the running story is on".
#
# Static, no state of its own: the table is cached by DataStore.

const DataStore = preload("res://game/core/DataStore.gd")
const StoryRules = preload("res://game/core/StoryRules.gd")

const TABLE := "cast"
const FRIENDS := ["ti", "hoa", "teo"]
const PLACES := ["village", "school", "field", "house"]


static func data() -> Dictionary:
	return DataStore.table(TABLE)


# id -> entry, in the table's order.
static func all() -> Dictionary:
	var c = data().get("cast", {})
	return c if c is Dictionary else {}


static func ids() -> Array:
	return all().keys()


static func entry(id: String) -> Dictionary:
	var e = all().get(id, {})
	return e if e is Dictionary else {}


static func has(id: String) -> bool:
	return all().has(id)


# The short name a dialogue portrait shows ("Tí"); the long one a prompt uses ("Cu Tí").
static func name_of(id: String) -> String:
	return str(entry(id).get("name", ""))


static func full_name(id: String) -> String:
	var e := entry(id)
	return str(e.get("full_name", e.get("name", id)))


static func color_of(id: String) -> Color:
	var c := str(entry(id).get("color", ""))
	return Color(c) if Color.html_is_valid(c) else Color(0.6, 0.62, 0.66)


# {id: {"name", "color"}} for Dialogue.play (every entry of the table).
static func dialogue_cast() -> Dictionary:
	var out := {}
	for id in all():
		var e := entry(str(id))
		out[str(id)] = {"name": str(e.get("name", "")), "color": str(e.get("color", ""))}
	return out


static func _color_of(v) -> Color:
	return Color(str(v)) if Color.html_is_valid(str(v)) else Color.WHITE


# The outfit dictionary RealismCharacters.build takes: the entry's "outfit" with its
# colour strings turned into Colors (keys ending in "shirt", "pants", "shoe", "hair"
# and the accessory colours).
static func outfit(id: String) -> Dictionary:
	var src = entry(id).get("outfit", {})
	var out := {}
	if not (src is Dictionary):
		return out
	for k in src:
		var v = src[k]
		if str(k) in ["shirt", "pants", "shoe", "hair", "skin"]:
			out[str(k)] = _color_of(v)
		else:
			out[str(k)] = v
	return out


# The colour of an accessory of the entry ("cap", "headwrap"), or a fallback.
static func accessory_color(id: String, key: String, fallback := Color.WHITE) -> Color:
	var a = entry(id).get("accessories", {})
	if a is Dictionary and (a as Dictionary).has(key):
		return _color_of(a[key])
	return fallback


# A friend's standing point for a place ("village", "school", "field", "house") in world x, z.
static func spot(id: String, place: String) -> Vector2:
	var s = entry(id).get("spots", {}).get(place)
	if s is Array and (s as Array).size() >= 2:
		return Vector2(float(s[0]), float(s[1]))
	return Vector2.ZERO


static func lines(id: String, kind: String) -> Array:
	var l = entry(id).get(kind, [])
	return l if l is Array else []


# The schedule rows: [{"from", "to", "at", "school"?}] (minutes of the day).
static func schedule() -> Array:
	var s = data().get("schedule", [])
	return s if s is Array else []


# The source model's nón lá is not part of their outfit: hide what hangs on the Head bone
# (call before adding accessories of our own).
static func hide_hat(rig: Dictionary) -> void:
	var model: Node3D = rig.get("model")
	if model == null:
		return
	for sk in model.find_children("", "Skeleton3D", true, false):
		for holder in sk.find_children("", "BoneAttachment3D", false, false):
			if (holder as BoneAttachment3D).bone_name == "Head":
				for m in holder.find_children("", "MeshInstance3D", true, false):
					m.visible = false


# ------------------------------------------------------------ the running story's step

# The step of the story in progress ({} when none): the step dict plus "index" and
# "story" (the story's id). `defs` is StoryRules.stories(), `story_state` the
# state at "story" (id -> {"step", "done"}).
static func step_of(defs: Dictionary, story_state: Dictionary) -> Dictionary:
	for id in defs:
		var st = story_state.get(str(id), {})
		if not (st is Dictionary) or (st as Dictionary).is_empty() or bool(st.get("done", false)):
			continue
		var out := StoryRules.current_step(defs[id], st)
		if not out.is_empty():
			out["story"] = str(id)
			return out
	return {}


# The same for a running game: reads the service state the way StoryRunner does.
static func current_step(game) -> Dictionary:
	if game == null or not is_instance_valid(game):
		return {}
	var svc = game.get("service")
	if svc == null or svc.get("state") == null:
		return {}
	var defs: Dictionary = StoryRules.stories(bool(svc.get_meta("include_test", false)))
	var st = svc.state.get_at("story", {})
	return step_of(defs, st if st is Dictionary else {})


# ------------------------------------------------------------ checks

static func _valid_color(v) -> bool:
	return v is String and Color.html_is_valid(v)


# Problems in the table (empty = fine).
static func problems() -> Array[String]:
	var out: Array[String] = []
	var c = data().get("cast")
	if not (c is Dictionary) or (c as Dictionary).is_empty():
		out.append("cast: needs a non-empty cast object")
		return out
	for id in ["ba", "ti", "hoa", "teo"]:
		if not (c as Dictionary).has(id):
			out.append("cast: missing %s" % id)
	for id in c:
		var e = c[id]
		if not (e is Dictionary):
			out.append("cast: %s is not an object" % str(id))
			continue
		if str(e.get("name", "")) == "":
			out.append("cast: %s needs a name" % str(id))
		if not _valid_color(e.get("color")):
			out.append("cast: %s needs a colour" % str(id))
		var o = e.get("outfit")
		if o != null:
			if not (o is Dictionary):
				out.append("cast: %s outfit must be an object" % str(id))
			else:
				for k in ["shirt", "pants", "shoe", "hair"]:
					if o.has(k) and not _valid_color(o[k]):
						out.append("cast: %s outfit %s is not a colour" % [str(id), k])
		for k in ["lines_idle", "lines_party", "lines_visit", "lines_day", "lines_night", "lines_invite"]:
			if e.has(k):
				var l = e[k]
				if not (l is Array) or (l as Array).is_empty():
					out.append("cast: %s %s must be a non-empty array" % [str(id), k])
				else:
					for t in l:
						if not (t is String) or str(t).strip_edges() == "":
							out.append("cast: %s %s has an empty line" % [str(id), k])
		if str(id) in FRIENDS:
			if not bool(e.get("child", false)):
				out.append("cast: friend %s must be a child" % str(id))
			for k in ["lines_idle", "lines_party", "lines_visit", "full_name"]:
				if not e.has(k):
					out.append("cast: friend %s needs %s" % [str(id), k])
			var sp = e.get("spots")
			if not (sp is Dictionary):
				out.append("cast: friend %s needs spots" % str(id))
			else:
				for p in PLACES:
					var pt = sp.get(p)
					if not (pt is Array) or (pt as Array).size() != 2:
						out.append("cast: friend %s spot %s must be [x, z]" % [str(id), p])
	var sched = data().get("schedule")
	if not (sched is Array) or (sched as Array).is_empty():
		out.append("cast: needs a schedule")
	else:
		var t := 0.0
		for row in sched:
			if not (row is Dictionary) or not (str(row.get("at", "")) in PLACES):
				out.append("cast: a schedule row has an unknown place")
				continue
			if absf(float(row.get("from", -1.0)) - t) > 0.001:
				out.append("cast: the schedule has a gap or overlap at %s" % str(row.get("from")))
			t = float(row.get("to", 0.0))
		if absf(t - 1440.0) > 0.001:
			out.append("cast: the schedule must end at 1440")
	return out

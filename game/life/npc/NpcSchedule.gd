extends RefCounted
# game/life/NpcSchedule.gd — who is where, when (village life: NPC daily
# schedules). Pure rules for the headless tests: given a role, an NPC id, the
# day index and the minute of the day, the NPC's activity and where it goes.
#
# Every day differs a little (±20–40 min on the times, a different field,
# errand or friend to visit) but the variation is SEEDED by hash(id, day), so
# a saved game, a test or a capture sees the same village again.
#
# A day is a list of segments {start, act, dest}: from `start` (minutes after
# midnight) until the next segment's start the NPC goes to `dest` and does
# `act` there. Acts:
#   indoors  hidden inside at dest (home at night, a pupil in class, the
#            clerk's back room)
#   yard     chores round its own door          work   farm work in a field
#   market   at a shop front, browsing/chatting visit  at a friend's door
#   stroll   a walk along the roads             school play in the school yard
#   shop     the clerk at the counter           rest   squatting in the shade
#   garden   Mẹ in the vegetable plot           door   Mẹ by the door
#   ride     a cyclist riding to dest
# Destinations are NpcLife / VillageNav place keys: "home", "yard" (= round
# home), "field:N", "market:N", a house key, "school_yard", "class:ROOM",
# "school_gate_in", "counter", "back", "stroll", "garden", "door", "loop:N".

const ROLES := ["farmer", "villager", "pupil", "clerk", "mother", "walker", "cyclist_kid", "cyclist_adult"]
const SCHOOL_OPEN := 390.0 # 06:30 (SchoolDay.OPEN_MIN)
const SCHOOL_CLOSE := 1020.0 # 17:00 (SchoolDay.CLOSE_MIN)
const CLASS_SLOT := 45.0
const LOOP_KEYS := ["loop:0", "loop:1", "loop:2", "loop:3"]


# A seeded number in [0, 1) for (id, day, salt): the same inputs always give
# the same number (String.hash is deterministic, then mixed).
static func rand(id: String, day: int, salt: String) -> float:
	var h: int = ("%s|%d|%s" % [id, day, salt]).hash() & 0xFFFFFFFF
	# String.hash is a plain djb2: mix it (murmur3's finaliser) so ids and
	# salts that differ in one character don't give near-equal numbers
	h ^= h >> 16
	h = (h * 0x85ebca6b) & 0xFFFFFFFF
	h ^= h >> 13
	h = (h * 0xc2b2ae35) & 0xFFFFFFFF
	h ^= h >> 16
	return float(h & 0xFFFFFF) / 16777216.0


static func pick(id: String, day: int, salt: String, options: Array):
	if options.is_empty():
		return null
	return options[mini(int(rand(id, day, salt) * options.size()), options.size() - 1)]


# Minutes: a base time plus a seeded offset in [0, spread).
static func _t(id: String, day: int, salt: String, base: float, spread: float) -> float:
	return base + floorf(rand(id, day, salt) * spread)


static func _seg(start: float, act: String, dest: String) -> Dictionary:
	return {"start": start, "act": act, "dest": dest}


# The whole day for one NPC, sorted by start. `info`:
#   home: its house key; fields: [field keys] it works; houses: [house keys]
#   it may visit; markets: shop count; rooms: [classroom keys];
#   group: a pupil's walking group (pupils of a group leave together).
static func day_plan(role: String, id: String, day: int, info: Dictionary = {}) -> Array:
	var segs: Array = []
	match role:
		"pupil":
			var group := str(info.get("group", id))
			# the group sets off together; each child is ready within 2 min
			var leave := _t(group, day, "leave", 380.0, 36.0) + floorf(rand(id, day, "late") * 2.0)
			segs.append(_seg(0.0, "indoors", "home"))
			segs.append(_seg(leave, "school", "school_yard"))
			var rooms: Array = info.get("rooms", [])
			var room = pick(id, 0, "room", rooms) # a pupil's own class stays the same
			var slot := 0
			var t := 435.0 # 07:15: first lesson
			while t + CLASS_SLOT <= SCHOOL_CLOSE - 15.0:
				if room != null and rand(id, day, "class%d" % slot) < 0.55:
					segs.append(_seg(t, "indoors", "class:" + str(room)))
				else:
					segs.append(_seg(t, "school", "school_yard"))
				t += CLASS_SLOT
				slot += 1
			segs.append(_seg(SCHOOL_CLOSE - 15.0, "school", "school_yard"))
			var out := _t(group, day, "out", SCHOOL_CLOSE, 20.0) + floorf(rand(id, day, "out_late") * 3.0)
			segs.append(_seg(out, "yard", "yard"))
			segs.append(_seg(_t(id, day, "bed", 1110.0, 30.0), "indoors", "home"))
		"farmer":
			var fields: Array = info.get("fields", [])
			var f1 = pick(id, day, "field_am", fields)
			var f2 = f1 if rand(id, day, "same_field") < 0.7 else pick(id, day, "field_pm", fields)
			segs.append(_seg(0.0, "indoors", "home"))
			segs.append(_seg(_t(id, day, "leave", 330.0, 40.0), "work" if f1 != null else "yard", str(f1) if f1 != null else "yard"))
			var lunch := _t(id, day, "lunch", 660.0, 30.0)
			if rand(id, day, "lunch_home") < 0.5 or f1 == null:
				segs.append(_seg(lunch, "yard", "yard"))
			else:
				segs.append(_seg(lunch, "rest", str(f1)))
			segs.append(_seg(_t(id, day, "back", 790.0, 40.0), "work" if f2 != null else "yard", str(f2) if f2 != null else "yard"))
			segs.append(_seg(_t(id, day, "home", 1020.0, 40.0), "yard", "yard"))
			segs.append(_seg(_t(id, day, "bed", 1140.0, 40.0), "indoors", "home"))
		"villager", "walker":
			segs.append(_seg(0.0, "indoors", "home"))
			segs.append(_seg(_t(id, day, "up", 360.0, 50.0), "yard", "yard"))
			var t := _t(id, day, "am", 450.0, 40.0)
			var n_am := 2 if role == "villager" else 3
			for k in n_am:
				var e := _errand(role, id, day, "am%d" % k, info)
				segs.append(_seg(t, e[0], e[1]))
				t += 45.0 + floorf(rand(id, day, "am_len%d" % k) * 40.0)
			segs.append(_seg(maxf(t, _t(id, day, "lunch", 660.0, 30.0)), "yard", "yard"))
			t = _t(id, day, "pm", 810.0, 40.0)
			var n_pm := 2 if role == "villager" else 3
			for k in n_pm:
				var e := _errand(role, id, day, "pm%d" % k, info)
				segs.append(_seg(t, e[0], e[1]))
				t += 40.0 + floorf(rand(id, day, "pm_len%d" % k) * 40.0)
			segs.append(_seg(maxf(t, _t(id, day, "eve", 1050.0, 40.0)), "yard", "yard"))
			segs.append(_seg(_t(id, day, "bed", 1150.0, 45.0), "indoors", "home"))
		"clerk":
			segs.append(_seg(0.0, "indoors", "back"))
			segs.append(_seg(_t(id, day, "open", 355.0, 20.0), "shop", "counter"))
			segs.append(_seg(_t(id, day, "close", 1140.0, 30.0), "indoors", "back"))
		"mother":
			segs.append(_seg(0.0, "door", "door"))
			segs.append(_seg(_t(id, day, "up", 330.0, 20.0), "yard", "yard"))
			segs.append(_seg(_t(id, day, "g1", 470.0, 50.0), "garden", "garden"))
			segs.append(_seg(_t(id, day, "y2", 580.0, 40.0), "yard", "yard"))
			segs.append(_seg(_t(id, day, "d2", 690.0, 30.0), "door", "door"))
			segs.append(_seg(_t(id, day, "y3", 790.0, 40.0), "yard", "yard"))
			segs.append(_seg(_t(id, day, "g2", 900.0, 60.0), "garden", "garden"))
			segs.append(_seg(_t(id, day, "y4", 1020.0, 30.0), "yard", "yard"))
			segs.append(_seg(_t(id, day, "d3", 1140.0, 30.0), "door", "door"))
		"cyclist_kid":
			var group := str(info.get("group", id))
			segs.append(_seg(0.0, "indoors", "home"))
			segs.append(_seg(_t(group, day, "leave", 385.0, 30.0) + floorf(rand(id, day, "late") * 3.0), "indoors", "school_gate_in"))
			var out := _t(id, day, "out", SCHOOL_CLOSE, 15.0)
			segs.append(_seg(out, "ride", pick(id, day, "loop", LOOP_KEYS)))
			segs.append(_seg(out + 20.0 + floorf(rand(id, day, "ride_len") * 30.0), "indoors", "home"))
		"cyclist_adult":
			segs.append(_seg(0.0, "indoors", "home"))
			var t := _t(id, day, "leave", 380.0, 60.0)
			var k := 0
			while t < 1100.0:
				var e := _ride_errand(id, day, "e%d" % k, info)
				segs.append(_seg(t, "ride", e)) # riding about the village, then on to e
				t += 20.0 + floorf(rand(id, day, "ride%d" % k) * 20.0)
				segs.append(_seg(t, "indoors", e)) # inside the shop / the house / off in the field
				t += 10.0 + floorf(rand(id, day, "stay%d" % k) * 25.0)
				k += 1
			segs.append(_seg(t, "indoors", "home"))
		_:
			segs.append(_seg(0.0, "yard", "yard"))
	segs.sort_custom(func(a, b): return float(a.start) < float(b.start))
	return segs


# An errand for a villager / walker: [act, dest].
static func _errand(role: String, id: String, day: int, salt: String, info: Dictionary) -> Array:
	var r := rand(id, day, salt)
	var markets := int(info.get("markets", 3))
	var houses: Array = info.get("houses", [])
	var fields: Array = info.get("fields", [])
	if role == "villager" and not fields.is_empty() and r < 0.3:
		return ["work", str(pick(id, day, salt + "f", fields))]
	if r < 0.55 and markets > 0:
		return ["market", "market:%d" % mini(int(rand(id, day, salt + "m") * markets), markets - 1)]
	if r < 0.8 and not houses.is_empty():
		return ["visit", str(pick(id, day, salt + "h", houses))]
	return ["stroll", "stroll"]


static func _ride_errand(id: String, day: int, salt: String, info: Dictionary) -> String:
	var r := rand(id, day, salt)
	var markets := int(info.get("markets", 3))
	var houses: Array = info.get("houses", [])
	var fields: Array = info.get("fields", [])
	if r < 0.4 and markets > 0:
		return "market:%d" % mini(int(rand(id, day, salt + "m") * markets), markets - 1)
	if r < 0.7 and not houses.is_empty():
		return str(pick(id, day, salt + "h", houses))
	if not fields.is_empty():
		return str(pick(id, day, salt + "f", fields))
	return "home"


# The segment in force at `minute` (with its index and end), from a plan.
static func segment_at(plan: Array, minute: float) -> Dictionary:
	var idx := 0
	for i in plan.size():
		if float(plan[i].start) <= minute:
			idx = i
	var seg: Dictionary = plan[idx].duplicate()
	seg["index"] = idx
	seg["end"] = float(plan[idx + 1].start) if idx + 1 < plan.size() else 1440.0
	return seg


# Convenience: the segment for (role, id, day, minute).
static func plan_at(role: String, id: String, day: int, minute: float, info: Dictionary = {}) -> Dictionary:
	return segment_at(day_plan(role, id, day, info), minute)


# Is `act` spent hidden indoors?
static func is_indoors(act: String) -> bool:
	return act == "indoors"

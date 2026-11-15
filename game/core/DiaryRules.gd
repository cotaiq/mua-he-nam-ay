extends RefCounted
# game/core/DiaryRules.gd (W1.14): the diary's pure rules — the 9 templates of
# assets/data/diary.json, the day buffer's priority / merge choice (AC-08.1),
# the 30-line keep (AC-08.3) and the template rendering. No scene nodes, no
# state writes: the only place that names the profile/diary paths is
# game/core/actions/DiaryActions.gd.

const DataStore = preload("res://game/core/DataStore.gd")
const Items = preload("res://game/life/shops/Items.gd")
const SeasonRules = preload("res://game/core/SeasonRules.gd")

const MERGES := ["count", "count_max_kg"]
const ARG_TYPES := ["int", "float1", "item", "text"]
# {weather} is shared by every template and never declared in args.
const SHARED := ["weather"]


static func table() -> Dictionary:
	return DataStore.table("diary")


static func events() -> Dictionary:
	var e = table().get("events")
	return e if e is Dictionary else {}


static func has(key: String) -> bool:
	return events().has(key)


static func def(key: String) -> Dictionary:
	var d = events().get(key)
	return d if d is Dictionary else {}


static func priority(key: String) -> int:
	return int(def(key).get("priority", -1))


static func keep() -> int:
	return int(table().get("keep", 30))


# The buffer's next value after a new event arrives (AC-08.1): a new day or a
# higher priority replaces what is there, the same key merges, a lower
# priority loses (stored: false). Same priority: the earlier arrival wins.
# Returns {} when the event does not displace / merge anything.
static func merge(day: int, key: String, args: Dictionary, buffer) -> Dictionary:
	if not has(key):
		return {}
	if not (buffer is Dictionary) or int(buffer.get("day", -1)) != day or not (buffer.get("key") is String):
		return {"day": day, "key": key, "args": args.duplicate(true)}
	if str(buffer.get("key", "")) != key:
		return {} if priority(key) <= int(priority(str(buffer.key))) else {"day": day, "key": key, "args": args.duplicate(true)}
	var old_args: Dictionary = buffer.get("args", {}) if buffer.get("args") is Dictionary else {}
	var out := args.duplicate(true)
	var rule := str(def(key).get("merge", ""))
	match rule:
		"count":
			out["n"] = int(old_args.get("n", 0)) + int(args.get("n", 1))
		"count_max_kg":
			out["n"] = int(old_args.get("n", 0)) + int(args.get("n", 1))
			if float(args.get("kg", 0.0)) > float(old_args.get("kg", 0.0)):
				out["kg"] = args.get("kg", 0.0)
				out["fish"] = args.get("fish", "")
			else:
				out["kg"] = old_args.get("kg", 0.0)
				out["fish"] = old_args.get("fish", "")
		_:
			pass
	return {"day": day, "key": key, "args": out}


# The buffer as a diary line, or {} when the day has nothing worth a line.
static func line_of(buffer) -> Dictionary:
	if not (buffer is Dictionary) or int(buffer.get("day", -1)) < 0 or not (buffer.get("key") is String) or str(buffer.key) == "":
		return {}
	# A corrupt save can leave junk in args: close the line anyway with safe
	# args ({}), the same defensive read as merge() above. Dictionary args
	# keep their exact duplicate(true).
	var args: Dictionary = buffer.get("args", {}) if buffer.get("args") is Dictionary else {}
	return {"day": int(buffer.day), "key": str(buffer.key), "args": args.duplicate(true)}


# Append one line and keep only the newest `keep` of them (AC-08.3).
static func appended(lines, line: Dictionary) -> Array:
	var out: Array = []
	for l in lines:
		if l is Dictionary:
			out.append(l)
	out.append(line)
	while out.size() > keep():
		out.pop_front()
	return out


# nang|mua|nom|bao -> the Vietnamese a diary line starts with. "bao" can only
# come from a storm day.
static func weather_text(code: String) -> String:
	match code:
		"nang":
			return "nắng"
		"mua":
			return "mưa"
		"nom":
			return "gió nồm"
		"bao":
			return "gió bão"
	return code


# The weather of a core day, so a line rendered later still says what the day
# was like (deterministic from the calendar, spec §3.1: info() -> weather()).
static func weather_of(day: int) -> String:
	var info := SeasonRules.info(SeasonRules.load_config(), day)
	return weather_text(str(info.get("weather", "")))


# A value as its template placeholder renders it: int, one-decimal float,
# item (its Vietnamese name from the game data), or already-made text.
static func value_of(type: String, v) -> String:
	match type:
		"int":
			return str(int(v))
		"float1":
			return "%.1f" % float(v)
		"item":
			var id := str(v)
			if Items.has(id):
				return Items.name_of(id)
			if DataStore.table("materials").get("items", {}).has(id):
				return DataStore.material_name(id)
			if DataStore.table("pages").get("pages", {}).has(id):
				return str(DataStore.table("pages").pages[id].get("name", id))
			return id
	return str(v)


# The finished sentence of one diary line (AC-08.5's content check).
static func render(line: Dictionary) -> String:
	var key := str(line.get("key", ""))
	var d := def(key)
	if d.is_empty():
		return ""
	var text := str(d.get("text", ""))
	var args: Dictionary = line.get("args", {}) if line.get("args") is Dictionary else {}
	var types: Dictionary = d.get("args", {}) if d.get("args") is Dictionary else {}
	for ph in text.split("{", false):
		var name := ph.get_slice("}", 0)
		if name == "":
			continue
		var rendered := ""
		if SHARED.has(name):
			rendered = weather_of(int(line.get("day", 0)))
		else:
			rendered = value_of(str(types.get(name, "text")), args.get(name, ""))
		text = text.replace("{%s}" % name, rendered)
	return text


# Problems in diary.json (DataStore.problems() calls this): the 9 events of
# spec §3.2, a priority 0..100, a known merge, typed args, and every
# placeholder of the text declared (or the shared {weather}).
static func diary_problems_in(t: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if int(t.get("keep", 0)) != 30:
		out.append("diary: keep must be 30 (AC-08.3)")
	var ev = t.get("events")
	if not (ev is Dictionary) or (ev as Dictionary).is_empty():
		out.append("diary: events must be a non-empty object")
		return out
	var seen_prio := {}
	for key in ev:
		var d = ev[key]
		if not (d is Dictionary):
			out.append("diary: %s is not an object" % key)
			continue
		var p = d.get("priority")
		if not (p is int or p is float) or int(p) < 0 or int(p) > 100:
			out.append("diary: %s priority must be 0..100" % key)
		elif seen_prio.has(int(p)):
			out.append("diary: %s reuses priority %d (ties go to the earlier arrival; data should not need them)" % [key, int(p)])
		else:
			seen_prio[int(p)] = key
		if not MERGES.has(str(d.get("merge", ""))):
			out.append("diary: %s merge must be one of %s" % [key, str(MERGES)])
		var text := str(d.get("text", ""))
		if text == "":
			out.append("diary: %s needs a text" % key)
		var types = d.get("args")
		if not (types is Dictionary):
			out.append("diary: %s args must be an object" % key)
			continue
		for arg_name in types:
			if not ARG_TYPES.has(str(types[arg_name])):
				out.append("diary: %s arg %s has an unknown type" % [key, str(arg_name)])
		var i := text.find("{")
		while i >= 0:
			var name := text.substr(i + 1).get_slice("}", 0)
			if name == "" or not (types.has(name) or SHARED.has(name)):
				out.append("diary: %s text names the undeclared {%s}" % [key, name])
			i = text.find("{", i + 1)
		for arg_name in types:
			if not text.contains("{%s}" % arg_name):
				out.append("diary: %s declares the unused {%s}" % [key, str(arg_name)])
	return out

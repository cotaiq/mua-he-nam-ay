extends RefCounted
# game/core/CoreState.gd: the player's long-term and season state as plain
# JSON data (spec §2). Only the GameService (LocalService.apply) writes it;
# everything else reads. Older saves are upgraded on load. Layout: see
# game/core/CONTRACTS.md.

const VERSION := 1

var data: Dictionary = {}


func _init() -> void:
	data = default_data()


static func default_data() -> Dictionary:
	return {
		"version": VERSION,
		"profile": {
			"name": "",
			"gender": "",
			"seed": 0,
			"xu": 0, # only used when there is no Inventory (tests, server)
			"flags": {},
			"unlocks": [],
			"materials": {},
			"pages": {},
			"pity": {},
			"mailbox": {},
			"reputation": 0,
		},
		"season": {"id": "", "stamps": 0, "claimed": {}},
		"daily": {"day": -1, "counters": {}},
		"quests": {},
		"story": {},
		# the world's own memory (systemic pass): zones {id: {pop, wary, over}}
		# (EcologyRules), deeds {key: n} (QuestRules.deed_key), day = the last
		# core day world_new_day ran
		"world": {"day": -1, "zones": {}, "deeds": {}},
	}


func to_dict() -> Dictionary:
	return data.duplicate(true)


func from_dict(d: Dictionary) -> void:
	data = upgrade(d)
	# a seed that went through JSON is a float: back to an int
	data["profile"]["seed"] = int(data["profile"].get("seed", 0))


# Any older or partial dictionary -> the current layout: every key missing
# from default_data() is filled in; nothing the save already has is dropped.
static func upgrade(d: Dictionary) -> Dictionary:
	var out := default_data()
	_migrate(d, int(d.get("version", 0)))
	_merge(out, d)
	out["version"] = VERSION
	return out


# per-step layout changes go here, version by version (a no-op while VERSION is 1)
static func _migrate(_d: Dictionary, _from: int) -> void:
	pass


static func _merge(into: Dictionary, src: Dictionary) -> void:
	for k in src:
		var v = src[k]
		if into.has(k) and into[k] is Dictionary and v is Dictionary:
			_merge(into[k], v)
		elif into.has(k) and (into[k] is Dictionary or into[k] is Array) and typeof(v) != typeof(into[k]):
			pass # a wrong type in a damaged save: keep the default container
		elif v is Dictionary or v is Array:
			into[k] = v.duplicate(true)
		else:
			into[k] = v


# "profile/materials/tre" -> the value, or `fallback` when any key is missing.
func get_at(path: String, fallback = null):
	var cur = data
	for key in path.split("/", false):
		if not (cur is Dictionary) or not (cur as Dictionary).has(key):
			return fallback
		cur = cur[key]
	return cur


func set_at(path: String, value) -> void:
	var keys := path.split("/", false)
	var cur: Dictionary = data
	for i in keys.size() - 1:
		if not (cur.get(keys[i]) is Dictionary):
			cur[keys[i]] = {}
		cur = cur[keys[i]]
	cur[keys[keys.size() - 1]] = value


func add_int(path: String, delta: int) -> int:
	var v := int(get_at(path, 0)) + delta
	set_at(path, v)
	return v


# The player's own seed for everything random that is theirs (cave layout,
# chest puzzles). Set once, never changed.
func ensure_seed(seed := 0) -> int:
	var p: Dictionary = data["profile"]
	if int(p.get("seed", 0)) == 0:
		p["seed"] = seed if seed != 0 else (randi() | 1)
	return int(p["seed"])

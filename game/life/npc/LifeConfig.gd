extends RefCounted
# game/life/npc/LifeConfig.gd — the village's layout data (village life, R4d):
# who lives where and works which field, the extra pedestrians and cyclists,
# the road graph the villagers walk, the shops, the fields, the school, and
# the animals' behaviour parameters. These were const tables spread over
# NpcLife.gd, VillageNav.gd and AnimalBrain.gd; now moving a house door,
# reining in a wandering dog or adding a cyclist is a data edit in
# assets/village_life.json, not a code change. Loaded once, cached.
#
# NpcSchedule.rand(id, day, salt) is untouched: the seeded days still replay
# byte for byte, which is what the golden test (tests/test_life_config.gd)
# pins — the JSON must load out to exactly the tables that used to be code.

const PATH := "res://assets/village_life.json"


static var _data: Dictionary = {}


static func _load() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		var d = JSON.parse_string(f.get_as_text()) if f != null else null
		if d is Dictionary:
			_data = d
		else:
			push_warning("LifeConfig: cannot read " + PATH)
			_data = {"npc": {}, "nav": {}, "animals": {}}
	return _data


static func _f(v, fallback := 0.0) -> float:
	return float(v) if v != null else fallback


static func _v2(p, fallback := Vector2.INF) -> Vector2:
	if p is Array and (p as Array).size() >= 2:
		return Vector2(float(p[0]), float(p[1]))
	return fallback


static func _rect(p, fallback := Rect2()) -> Rect2:
	if p is Array and (p as Array).size() >= 4:
		return Rect2(float(p[0]), float(p[1]), float(p[2]), float(p[3]))
	return fallback


# --- the people (NpcLife) ---------------------------------------------------------------

static func homes() -> Dictionary:
	return _load().get("npc", {}).get("homes", {})


static func fields_of() -> Dictionary:
	return _load().get("npc", {}).get("fields_of", {})


static func rooms() -> Array:
	return _load().get("npc", {}).get("rooms", [])


static func extras() -> Array:
	return _load().get("npc", {}).get("extras", [])


static func cyclists() -> Array:
	return _load().get("npc", {}).get("cyclists", [])


# loop:N -> Vector2. Kept as points (not ids) like the old const table.
static func loop_places() -> Dictionary:
	var out := {}
	for k in _load().get("npc", {}).get("loop_places", {}):
		var table: Dictionary = _load().npc.loop_places
		out[k] = _v2(table[k])
	return out


# --- the roads and places (VillageNav) ---------------------------------------------------

# [name, half-width, [[x, z], ...]] — consecutive points are joined.
static func roads() -> Array:
	return _load().get("nav", {}).get("roads", [])


# [key, door x, door z, road x, road z] — in the old generation's order
# (the seeded fallback home pick hashes the array index).
static func houses() -> Array:
	return _load().get("nav", {}).get("houses", [])


# [half-width, [[x, z], ...]] — the motor corridors.
static func car_roads() -> Array:
	return _load().get("nav", {}).get("car_roads", [])


static func shop_x() -> Array:
	return _load().get("nav", {}).get("shop_x", [])


static func shop_front_z() -> float:
	return _f(_load().get("nav", {}).get("shop_front_z", 0.0))


static func shop_stand_z() -> Array:
	return _load().get("nav", {}).get("shop_stand_z", [])


# [key, Rect2(x, z, w, h), entry x, z]
static func fields() -> Array:
	var out: Array = []
	for f in _load().get("nav", {}).get("fields", []):
		if f is Array and (f as Array).size() >= 4:
			out.append([f[0], _rect(f[1]), f[2], f[3]])
	return out


static func school_gate_out() -> Vector2:
	return _v2(_load().get("nav", {}).get("school_gate_out", []))


static func school_gate_in() -> Vector2:
	return _v2(_load().get("nav", {}).get("school_gate_in", []))


static func school_yard() -> Rect2:
	return _rect(_load().get("nav", {}).get("school_yard", []))


static func class_doors() -> Dictionary:
	var out := {}
	var table: Dictionary = _load().get("nav", {}).get("class_doors", {})
	for k in table:
		out[k] = _v2(table[k])
	return out


static func shop_row() -> Rect2:
	return _rect(_load().get("nav", {}).get("shop_row", []))


# --- the animals (AnimalBrain) ------------------------------------------------------------

# kind -> {walk, run, home_r, min_step, sleep, graze_p, shy, ...}
static func animal_kinds() -> Dictionary:
	return _load().get("animals", {}).get("kinds", {})

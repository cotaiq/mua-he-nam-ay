extends RefCounted
# game/core/BaseRules.gd: the player's base camp and its 5 levels (US-11, R2-G1).
# Every price lives in assets/data/base.json, never in code: cost(n) reads the
# table, so the test can cross-check the two doors against each other
# (AC-11.6) and a re-balance never touches this file. State is written only by
# LocalService.apply: profile/base = {level: int, built_day: int} (AR1).

const DataStore = preload("res://game/core/DataStore.gd")

const PATH := "profile/base"
const MAX_LEVEL := 5 # the plan's range check (ADR-07: cấp 1..5); the table may not exceed it
const DISPLAY_MIN_LEVEL := 3 # AC-13.1: the shelf opens at level 3 (R2-G4)
const MAP_MIN_LEVEL := 4 # AC-14.2: the treasure map opens at level 4 (R2-G4)

# The whole level table, {} when the table is missing or broken.
static func levels() -> Dictionary:
	var t = DataStore.table("base").get("levels")
	return t if t is Dictionary else {}

# The cost of building level n: {xu: int, "materials": {id: n}}. {} when the
# table has no such level — BaseActions turns that into max_level.
static func cost(n: int) -> Dictionary:
	var d = levels().get(str(n))
	if not (d is Dictionary):
		return {}
	var mats = d.get("materials")
	var out := {"xu": int(d.get("xu", 0)), "materials": {}}
	if mats is Dictionary:
		for id in mats:
			out.materials[str(id)] = int(mats[id])
	return out

# The top level the table offers (its keys are whole numbers 1..MAX_LEVEL or
# problems() names them). JSON keys arrive as strings, so they are parsed.
static func max_level() -> int:
	var out := 0
	for k in levels():
		var s := str(k)
		if s.is_valid_int() and int(s) > out:
			out = int(s)
	return out

# The saved level read defensively (AC-11.5's shape, E2's tolerance): 0 = no
# base yet. A corrupted level above the plan's range clamps to the top, garbage
# anywhere reads as 0 — the next upgrade target is always state + 1.
static func level_of(base) -> int:
	if not (base is Dictionary):
		return 0
	var v = base.get("level", 0)
	if not (v is int or v is float):
		return 0
	return clampi(int(v), 0, MAX_LEVEL)


# --- the treasure map's pins (R2-G4, US-14) ----------------------------------
# The 3 spots live in base.json (TECH-PLAN-R2 §3-G4: no sixth data table);
# each row points at the mountain treasure chest it marks, so the map reads
# which chests are open straight from the treasure chain's own state.

# The spot table, [] when missing or broken (problems() names it).
static func treasure_spots() -> Array:
	var s = DataStore.table("base").get("treasure_spots")
	return s if s is Array else []


# AC-14.2/14.3: only the spots whose chest the state has NOT opened yet — an
# opened chest's pin disappears entirely (never muted, never crossed out),
# and the map can never carry more pins than the table holds (exactly 3,
# base_problems_in enforces). `opened` is the treasure chain's own
# profile/flags/treasure_opened array; a short or garbage array counts as
# all closed.
static func unopened_spots(spots: Array, opened: Array) -> Array:
	var out: Array = []
	for s in spots:
		if not (s is Dictionary):
			continue
		var i := int(s.get("chest", -1))
		if i >= 0 and i < opened.size() and opened[i] == true:
			continue
		out.append(s)
	return out

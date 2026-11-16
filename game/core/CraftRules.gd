extends RefCounted
# game/core/CraftRules.gd: the workshop's recipes (US-12, R2-G2). Every recipe
# lives in assets/data/crafts.json, never in code: the panel, the problems
# check and this file all read the same table, so a re-balance edits data
# only (the cross-check test AC-12.4 relies on that). State is written only
# by LocalService.apply: profile/crafts = {made: {recipe id: count}} - the
# "made" ledger AR2 adds; G4's display pointer will join the same object.

const DataStore = preload("res://game/core/DataStore.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")

const PATH := "profile/crafts"
const DEFAULT_WORKSHOP_LEVEL := 2 # AC-12.1: the workshop opens at base level 2

# The whole recipe table, {} when missing or broken.
static func recipes() -> Dictionary:
	var t = DataStore.table("crafts").get("recipes")
	return t if t is Dictionary else {}

# One recipe row, {} when the id is unknown (bad_recipe) - a forged id, a
# number, garbage: nothing is believed, E2's shape.
static func recipe(id) -> Dictionary:
	var d = recipes().get(str(id))
	return d if d is Dictionary else {}

# The base level the workshop opens at (AC-12.1); a broken value falls back
# to the plan's 2 so a data typo can never open it at level 0.
static func workshop_level() -> int:
	var v = DataStore.table("crafts").get("workshop_level", DEFAULT_WORKSHOP_LEVEL)
	if not (v is int or v is float):
		return DEFAULT_WORKSHOP_LEVEL
	return clampi(int(v), 1, BaseRules.MAX_LEVEL)

# A recipe's ingredient list, {material id: whole amount}. A broken list
# reads as empty and problems() names it (AC-12.5).
static func materials_of(d: Dictionary) -> Dictionary:
	var out := {}
	var mats = d.get("materials")
	if mats is Dictionary:
		for id in mats:
			out[str(id)] = int(mats[id])
	return out

# The base level the recipe needs (a recipe can never ask for less than the
# workshop's own door - crafts_problems_in enforces that in data).
static func min_base_of(d: Dictionary) -> int:
	var v = d.get("min_base", workshop_level())
	if not (v is int or v is float):
		return workshop_level()
	return clampi(int(v), workshop_level(), BaseRules.MAX_LEVEL)

# What the craft grants: an Items id and how many.
static func result_of(d: Dictionary) -> String:
	return str(d.get("result", ""))

static func yield_of(d: Dictionary) -> int:
	var v = d.get("n", 1)
	if not (v is int or v is float) or int(v) < 1:
		return 1
	return int(v)

# The single gate the service asks for (the PRD's sequence): "" when the
# craft may run, else the error - bad_recipe, locked (the base level is
# below the recipe's need, the workshop door included), no_materials.
# Materials live in CoreState, so affordability is readable from the state
# alone; the service still re-checks every spend before applying anything.
static func can_craft(state, id) -> String:
	var d := recipe(id)
	if d.is_empty():
		return "bad_recipe"
	var base := BaseRules.level_of(state.get_at(BaseRules.PATH, null))
	if base < min_base_of(d):
		return "locked"
	for mat in materials_of(d):
		if int(state.get_at("profile/materials/" + str(mat), 0)) < int(materials_of(d)[mat]):
			return "no_materials"
	return ""

# What the craft is short on, in the recipe's own order - the extra the
# refusal carries to the panel (AC-12.3's "thiếu" display).
static func missing_materials(state, d: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for mat in materials_of(d):
		if int(state.get_at("profile/materials/" + str(mat), 0)) < int(materials_of(d)[mat]):
			out.append(str(mat))
	return out

# How many times the recipe was made (0 when never - the ledger AR2 adds).
static func made_of(state, id: String) -> int:
	var crafts = state.get_at(PATH, null)
	if not (crafts is Dictionary):
		return 0
	var made = crafts.get("made")
	if not (made is Dictionary):
		return 0
	var v = made.get(id, 0)
	return int(v) if (v is int or v is float) else 0


# --- the shelf's display pointers (R2-G4, US-13) ------------------------------
# profile/crafts.display = {slot id ("1".."3"): album id} - pointers only,
# never a copy of the album's data (ADR-06/C, AR1); the names and the
# pictures are always read fresh through AlbumRules.

const DISPLAY_SLOTS := 3 # AR2's base_display slots


# The album id shown in slot n ("" when the spot is empty or the state broken).
static func display_of(state, slot: int) -> String:
	var crafts = state.get_at(PATH, null)
	if not (crafts is Dictionary):
		return ""
	var display = crafts.get("display")
	if not (display is Dictionary):
		return ""
	var v = display.get(str(slot), "")
	return str(v) if v is String else ""


# The next whole profile/crafts value after pointing slot n at an album id:
# read, merge, preserve "made" and every other key (after_craft's own law) -
# so a craft and a shelf pick never overwrite each other (AC-13.3's atomic
# refusal keeps the old item by simply not writing).
static func after_display(state, slot: int, album_id: String) -> Dictionary:
	var crafts = state.get_at(PATH, null)
	var out: Dictionary = (crafts as Dictionary).duplicate() if crafts is Dictionary else {}
	var display = out.get("display")
	display = (display as Dictionary).duplicate() if display is Dictionary else {}
	display[str(slot)] = album_id
	out["display"] = display
	return out

# The next whole profile/crafts value after one craft: read, increment,
# preserve every other key (G4's display pointer rides along untouched) -
# the handler only Events.put()s what this returns, so the ledger update
# itself is atomic with the spend and the grant.
static func after_craft(state, id: String) -> Dictionary:
	var crafts = state.get_at(PATH, null)
	var out: Dictionary = (crafts as Dictionary).duplicate() if crafts is Dictionary else {}
	var made = out.get("made")
	made = (made as Dictionary).duplicate() if made is Dictionary else {}
	made[id] = made_of(state, id) + 1
	out["made"] = made
	return out

extends "res://tests/TestCase.gd"
# T1 of US-12 (R2-G2): CraftRules against crafts.json — the material
# cross-check AC-12.4 demands (all 6 material ids of materials.json appear
# in at least one recipe, nothing is hardcoded here), the recipe table's
# own shape (AC-12.2's 6 món) and the gate's every answer, plus the made
# ledger CraftRules.after_craft builds.

const CoreState = preload("res://game/core/CoreState.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const CraftRules = preload("res://game/core/CraftRules.gd")
const Items = preload("res://game/life/shops/Items.gd")


# A state with the base at the level and every material stocked to the
# largest amount any recipe asks for (recipes share materials, so per-recipe
# stocking would overwrite each other); minus one material when short.
func _make(level := 5, short := false) -> CoreState:
	var s := CoreState.new()
	s.set_at("profile/base", {"level": level, "built_day": 1})
	for id in CraftRules.recipes():
		var mats: Dictionary = CraftRules.materials_of(CraftRules.recipes()[id])
		for mat in mats:
			var path := "profile/materials/" + str(mat)
			s.set_at(path, maxi(int(s.get_at(path, 0)), int(mats[mat])))
	if short:
		var first := str(CraftRules.recipes().keys()[0])
		var mats: Dictionary = CraftRules.materials_of(CraftRules.recipes()[first])
		s.set_at("profile/materials/" + str(mats.keys()[0]), 0)
	return s


# AC-12.4: không còn vật liệu chết — every material id materials.json
# defines is asked for by at least one recipe. Both sides are read from the
# tables; nothing is hardcoded.
func test_every_material_is_crafted_somewhere() -> void:
	var used := {}
	for id in CraftRules.recipes():
		for mat in CraftRules.materials_of(CraftRules.recipes()[id]):
			used[str(mat)] = true
	var items: Dictionary = DataStore.table("materials").get("items", {})
	check(not items.is_empty(), "materials.json holds the materials")
	check(not used.is_empty(), "crafts.json holds recipes")
	for id in items:
		check(used.has(str(id)), "material %s is used by at least one recipe (no dead material, AC-12.4)" % id)


# AC-12.2: the workshop offers the recipes from crafts.json — at least the
# 6 the PRD names — and every recipe is well formed on the Rules side: a
# name, a real Items result, whole material amounts > 0 and a min_base the
# workshop's own door can open (AC-12.5's other door is problems()).
func test_recipes_match_table() -> void:
	var rows: Dictionary = DataStore.table("crafts").get("recipes", {})
	check(CraftRules.recipes().size() == rows.size(), "CraftRules sees every recipe row")
	check(rows.size() >= 6, "the workshop offers at least 6 recipes (AC-12.2, got %d)" % rows.size())
	for id in rows:
		var d: Dictionary = CraftRules.recipe(id)
		check(not d.is_empty(), "recipe %s is readable" % id)
		check(str(d.get("name", "")) != "", "recipe %s has a name" % id)
		check(Items.has(CraftRules.result_of(d)), "recipe %s result %s is a real item" % [id, CraftRules.result_of(d)])
		check(CraftRules.yield_of(d) >= 1, "recipe %s yields at least 1" % id)
		var mats: Dictionary = CraftRules.materials_of(d)
		check(not mats.is_empty(), "recipe %s asks for at least one material" % id)
		for mat in mats:
			check(int(mats[mat]) > 0, "recipe %s material %s amount > 0" % [id, mat])
		check(CraftRules.min_base_of(d) >= CraftRules.workshop_level(), "recipe %s min_base is at least the workshop's own door" % id)
		check(CraftRules.min_base_of(d) <= 5, "recipe %s min_base is within the 5 levels" % id)


# AC-12.1: the workshop opens at base level 2 — below it every recipe is
# locked, from level 2 the min_base gate takes over.
func test_workshop_gate() -> void:
	check(CraftRules.workshop_level() == 2, "the workshop opens at base level 2 (AC-12.1)")
	for level in range(0, CraftRules.workshop_level()):
		var s := _make(level)
		for id in CraftRules.recipes():
			check(CraftRules.can_craft(s, id) == "locked", "level %d: recipe %s is locked (got %s)" % [level, id, CraftRules.can_craft(s, id)])
	for level in range(CraftRules.workshop_level(), 6):
		var s := _make(level)
		for id in CraftRules.recipes():
			var d: Dictionary = CraftRules.recipe(id)
			var want := "locked" if level < CraftRules.min_base_of(d) else ""
			check(CraftRules.can_craft(s, id) == want, "level %d: recipe %s gate is %s (got %s)" % [level, id, want, CraftRules.can_craft(s, id)])


# can_craft's every refusal: a forged id, a number, garbage — bad_recipe;
# short materials — no_materials, with missing_materials naming them in the
# recipe's own order.
func test_can_craft_errors() -> void:
	var s := _make(5)
	check(CraftRules.can_craft(s, "khong_co_mon_nay") == "bad_recipe", "an unknown recipe id is bad_recipe")
	check(CraftRules.can_craft(s, 99) == "bad_recipe", "a forged numeric id is bad_recipe")
	check(CraftRules.can_craft(s, "") == "bad_recipe", "an empty id is bad_recipe")
	var short := _make(5, true)
	var first := str(CraftRules.recipes().keys()[0])
	check(CraftRules.can_craft(short, first) == "no_materials", "a short material is no_materials")
	var mats: Dictionary = CraftRules.materials_of(CraftRules.recipes()[first])
	var missing: Array[String] = CraftRules.missing_materials(short, CraftRules.recipes()[first])
	check(missing.has(str(mats.keys()[0])), "missing_materials names the short material")
	check(CraftRules.can_craft(s, first) == "", "a stocked state crafts recipe %s" % first)


# The made ledger: after_craft increments and preserves every other key of
# profile/crafts (G4's display pointer rides along); a broken or missing
# crafts object reads as never-made.
func test_made_ledger() -> void:
	var s := CoreState.new()
	check(CraftRules.made_of(s, "can_cau") == 0, "a missing ledger reads as never-made")
	var after: Dictionary = CraftRules.after_craft(s, "can_cau")
	check(int(after.get("made", {}).get("can_cau", 0)) == 1, "the first craft counts 1")
	s.set_at("profile/crafts", {"display": {"slot": "a"}, "made": {}})
	after = CraftRules.after_craft(s, "can_cau")
	check(after.has("display"), "after_craft preserves the other keys of profile/crafts")
	after = CraftRules.after_craft(s, "can_cau")
	check(int(after.get("made", {}).get("can_cau", 0)) == 1, "after_craft reads the state it is given, not the object it just built")
	s.set_at("profile/crafts", {"made": {"can_cau": 2}})
	after = CraftRules.after_craft(s, "can_cau")
	check(int(after.get("made", {}).get("can_cau", 0)) == 3, "the ledger counts up from a saved value")
	s.set_at("profile/crafts", "rác")
	after = CraftRules.after_craft(s, "can_cau")
	check(int(after.get("made", {}).get("can_cau", 0)) == 1, "a garbage ledger restarts at 1")
	check(CraftRules.made_of(s, "can_cau") == 0, "a garbage ledger still reads as never-made")


# T1 determinism: the same state is answered the same twice.
func test_determinism() -> void:
	var a := _make(3)
	var b := _make(3)
	for id in CraftRules.recipes():
		check(CraftRules.can_craft(a, id) == CraftRules.can_craft(b, id), "state %d answers recipe %s identically on both services" % [3, id])

extends "res://tests/TestCase.gd"
# T1 of US-11 (R2-G1): BaseRules against base.json — the cost cross-check
# AC-11.6 demands (both doors read the same table, the test never hardcodes a
# price), the level boundaries and the garbage tolerance of E2.

const DataStore = preload("res://game/core/DataStore.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")


# AC-11.6: BaseRules.cost(n) khớp base.json, đủ 5 cấp. The prices are read
# from the table on both sides of the comparison — nothing is hardcoded here.
func test_cost_matches_table_per_level() -> void:
	var levels: Dictionary = DataStore.table("base").get("levels", {})
	check(BaseRules.max_level() == 5, "the table offers 5 levels (got %d)" % BaseRules.max_level())
	check(levels.size() == 5, "base.json holds 5 level rows (got %d)" % levels.size())
	for n in range(1, BaseRules.max_level() + 1):
		var d: Dictionary = levels.get(str(n), {})
		var c: Dictionary = BaseRules.cost(n)
		check(not c.is_empty(), "cost(%d) exists" % n)
		check(int(c.get("xu", -1)) == int(d.get("xu", -2)), "cost(%d).xu matches base.json" % n)
		# JSON numbers arrive as floats (10.0) and cost() hands ints to the
		# spend events, so amounts are compared as ints on both sides.
		var cm: Dictionary = c.get("materials", {})
		var dm: Dictionary = d.get("materials", {})
		check(cm.size() == dm.size(), "cost(%d) asks for as many materials as base.json" % n)
		for id in dm:
			check(int(cm.get(str(id), 0)) == int(dm[id]), "cost(%d).materials[%s] matches base.json" % [n, id])
			check(cm.has(str(id)), "cost(%d) asks for material %s" % [n, id])


# AC-11.2's shape: each level costs more than the one before it.
func test_prices_ascend() -> void:
	var last := 0
	for n in range(1, BaseRules.max_level() + 1):
		var xu := int(BaseRules.cost(n).get("xu", 0))
		check(xu > last, "level %d costs more than level %d" % [n, n - 1])
		last = xu


# Every material a level asks for exists and has a whole amount > 0 — the
# BaseRules side of AC-11.7 (DataStore.problems() is the other door).
func test_material_ids_exist() -> void:
	var items: Dictionary = DataStore.table("materials").get("items", {})
	for n in range(1, BaseRules.max_level() + 1):
		var mats: Dictionary = BaseRules.cost(n).get("materials", {})
		check(not mats.is_empty(), "level %d costs at least one material" % n)
		for id in mats:
			check(items.has(id), "level %d material %s exists in materials.json" % [n, id])
			check(int(mats[id]) > 0, "level %d material %s amount > 0" % [n, id])


# Boundaries and garbage: outside 1..5 there is no cost; a broken or missing
# save reads as level 0; a level above the range clamps to the top.
func test_boundaries_and_garbage() -> void:
	check(BaseRules.cost(0).is_empty(), "level 0 has no cost")
	check(BaseRules.cost(6).is_empty(), "level 6 has no cost")
	check(BaseRules.cost(-3).is_empty(), "a negative level has no cost")
	check(BaseRules.cost(99).is_empty(), "E2's 99 has no cost")
	check(BaseRules.level_of(null) == 0, "a missing base is level 0")
	check(BaseRules.level_of("x") == 0, "a garbage base is level 0")
	check(BaseRules.level_of({"level": "x"}) == 0, "a garbage level field reads as 0")
	check(BaseRules.level_of({}) == 0, "an empty base is level 0")
	check(BaseRules.level_of({"level": 3, "built_day": 5}) == 3, "a real base reads its level")
	check(BaseRules.level_of({"level": 99}) == 5, "a corrupted level clamps to the top")


# T1 determinism: the same table always prices the same.
func test_cost_deterministic() -> void:
	for n in range(1, BaseRules.max_level() + 1):
		var a := BaseRules.cost(n)
		var b := BaseRules.cost(n)
		check(str(a) == str(b), "cost(%d) is the same on every call" % n)

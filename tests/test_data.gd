extends "res://tests/TestCase.gd"
# ADR-07 / AC-11.7: every data table must pass DataStore.problems(), base.json
# included (R2-G1). This goes red the moment any table breaks a rule — the
# cheapest place to catch a data mistake is before the game boots.

const DataStore = preload("res://game/core/DataStore.gd")


func test_problems_empty() -> void:
	var problems: Array = DataStore.problems()
	check(problems.is_empty(), "DataStore problems: %s" % str(problems))


# The base check itself must catch every broken shape it promises to
# (AC-11.7): a bad price, a dangling material id, a gap in the levels, a
# level outside 1..5, an empty table — while the real base.json stays clean.
func test_base_problems_catch_broken_tables() -> void:
	var bad: Array = DataStore.base_problems_in({"levels": {"1": {"xu": 0, "materials": {"tre": 2}}}})
	check(not bad.is_empty(), "a price of 0 is a problem")
	bad = DataStore.base_problems_in({"levels": {"1": {"xu": 10, "materials": {"khong_co": 2}}}})
	check(not bad.is_empty(), "an unknown material id is a problem")
	bad = DataStore.base_problems_in({"levels": {"1": {"xu": 10, "materials": {"tre": 0}}}})
	check(not bad.is_empty(), "a material amount of 0 is a problem")
	bad = DataStore.base_problems_in({"levels": {"1": {"xu": 10, "materials": {}}, "3": {"xu": 10, "materials": {"tre": 1}}}})
	check(not bad.is_empty(), "a gap between levels is a problem")
	bad = DataStore.base_problems_in({"levels": {"6": {"xu": 10, "materials": {"tre": 1}}}})
	check(not bad.is_empty(), "a level outside 1..5 is a problem")
	bad = DataStore.base_problems_in({})
	bad = DataStore.base_problems_in({})
	check(not bad.is_empty(), "an empty table is a problem")
	check(DataStore.base_problems_in(DataStore.table("base")).is_empty(), "the real base.json is clean")


# AC-12.5 (R2-G2): a crafts recipe with a dangling reference must be caught
# here, in the data check - the panel skips a broken recipe, it never
# crashes on one. The real crafts.json stays clean.
func test_crafts_problems_catch_broken_tables() -> void:
	var wl := {"workshop_level": 2}
	var bad: Array = DataStore.crafts_problems_in({"workshop_level": 0, "recipes": {}})
	check(not bad.is_empty(), "a workshop_level outside 1..5 is a problem")
	bad = DataStore.crafts_problems_in(wl.duplicate())
	check(not bad.is_empty(), "an empty recipe table is a problem")
	bad = DataStore.crafts_problems_in({"workshop_level": 2, "recipes": {"x": {"name": "X", "result": "khong_co", "min_base": 2, "materials": {"tre": 1}}}})
	check(not bad.is_empty(), "a result item Items does not know is a problem")
	bad = DataStore.crafts_problems_in({"workshop_level": 2, "recipes": {"x": {"name": "X", "result": "can_cau", "min_base": 2, "materials": {"khong_co": 1}}}})
	check(not bad.is_empty(), "a dangling material id is a problem")
	bad = DataStore.crafts_problems_in({"workshop_level": 2, "recipes": {"x": {"name": "X", "result": "can_cau", "min_base": 2, "materials": {"tre": 0}}}})
	check(not bad.is_empty(), "a material amount of 0 is a problem")
	bad = DataStore.crafts_problems_in({"workshop_level": 2, "recipes": {"x": {"name": "X", "result": "can_cau", "min_base": 1, "materials": {"tre": 1}}}})
	check(not bad.is_empty(), "a min_base below the workshop's own door is a problem")
	bad = DataStore.crafts_problems_in({"workshop_level": 2, "recipes": {"x": {"name": "", "result": "can_cau", "min_base": 2, "materials": {"tre": 1}}}})
	check(not bad.is_empty(), "a recipe without a name is a problem")
	bad = DataStore.crafts_problems_in({"workshop_level": 2, "recipes": {"a/b": {"name": "X", "result": "can_cau", "min_base": 2, "materials": {"tre": 1}}}})
	check(not bad.is_empty(), "a recipe id with a slash is a problem")
	check(DataStore.crafts_problems_in(DataStore.table("crafts")).is_empty(), "the real crafts.json is clean")

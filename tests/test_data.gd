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
	check(not bad.is_empty(), "an empty table is a problem")
	check(DataStore.base_problems_in(DataStore.table("base")).is_empty(), "the real base.json is clean")

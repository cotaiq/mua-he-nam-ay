extends "res://tests/TestCase.gd"

const DailyRules = preload("res://game/core/DailyRules.gd")


func test_roll() -> void:
	var d := {"day": -1, "counters": {"x": 3}}
	check(DailyRules.roll(d, 10), "new day rolls")
	check(int(d.day) == 10 and d.counters.is_empty(), "counters reset")
	check(not DailyRules.roll(d, 10), "same day does not roll")


func test_cap() -> void:
	var d := {"day": -1, "counters": {}}
	for i in 3:
		check(DailyRules.try_consume(d, 5, "board", 3), "use %d of 3" % (i + 1))
	check(not DailyRules.try_consume(d, 5, "board", 3), "4th refused")
	check(DailyRules.used(d, "board") == 3, "used 3")
	check(DailyRules.remaining(d, 5, "board", 3) == 0, "none left")
	check(DailyRules.try_consume(d, 6, "board", 3), "next day allowed again")
	check(DailyRules.remaining(d, 6, "board", 3) == 2, "two left")


func test_bulk_and_keys_are_separate() -> void:
	var d := {"day": 1, "counters": {}}
	check(DailyRules.try_consume(d, 1, "bounty", 5, 4), "4 of 5")
	check(not DailyRules.try_consume(d, 1, "bounty", 5, 2), "4 + 2 > 5")
	check(DailyRules.try_consume(d, 1, "board", 3), "other key untouched")


func test_json_floats() -> void:
	var d: Dictionary = JSON.parse_string('{"day": 7, "counters": {"board": 2}}')
	check(not DailyRules.roll(d, 7), "7.0 == 7")
	check(DailyRules.used(d, "board") == 2, "float counter read as int")

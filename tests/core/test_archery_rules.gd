extends "res://tests/TestCase.gd"

const ArcheryRules = preload("res://game/core/ArcheryRules.gd")


func test_rings() -> void:
	check(ArcheryRules.ring_score(0.0, 1.0) == 10, "centre 10")
	check(ArcheryRules.ring_score(0.19, 1.0) == 10, "inner ring 10")
	check(ArcheryRules.ring_score(0.21, 1.0) == 8, "second ring 8")
	check(ArcheryRules.ring_score(0.99, 1.0) == 2, "outer ring 2")
	check(ArcheryRules.ring_score(1.01, 1.0) == 0, "miss 0")
	check(ArcheryRules.ring_score(0.3, 0.6) == 6, "scaled to the face")


func test_medals() -> void:
	check(ArcheryRules.medal("tinh", 59) == "", "below bronze")
	check(ArcheryRules.medal("tinh", 60) == "dong", "bronze")
	check(ArcheryRules.medal("tinh", 75) == "bac", "silver")
	check(ArcheryRules.medal("tinh", 90) == "vang", "gold")
	check(ArcheryRules.medal("nope", 99) == "", "unknown challenge")
	check(ArcheryRules.max_score("tinh") == 100, "tinh max")
	check(ArcheryRules.max_score("bong") == 53, "balloons max = 8 + 45 s")


func test_wind() -> void:
	check(ArcheryRules.wind_push(Vector3(2, 0, 0), 1.0).is_equal_approx(Vector3(0.7, 0, 0)), "wind drift")

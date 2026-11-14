extends "res://tests/TestCase.gd"

const R = preload("res://game/cave2/TrapRules.gd")


func test_trigger() -> void:
	var t := {"trigger": [10.0, 1.0, -5.0], "r": 1.5}
	check(R.triggered(t, Vector3(10.5, 1.2, -5.5)), "inside the radius")
	check(not R.triggered(t, Vector3(13.0, 1.0, -5.0)), "outside")
	check(not R.triggered(t, Vector3(10.0, 5.0, -5.0)), "on a ledge above")


func test_cooldowns() -> void:
	check(R.ready(-100.0, 0.0, "darts"), "never fired")
	check(not R.ready(10.0, 14.0, "darts") and R.ready(10.0, 16.1, "darts"), "6 s")
	check(not R.ready(0.0, 19.0, "boulder") and R.ready(0.0, 20.1, "boulder"), "20 s")


func test_boulder_path() -> void:
	var a := Vector3(0, 4, 0)
	var b := Vector3(0, 1, 18)
	check(R.boulder_pos(a, b, 0.0) == a, "starts at the top")
	check(R.boulder_pos(a, b, 10.0).distance_to(b) < 0.01, "stops at the end")
	var mid: Vector3 = R.boulder_pos(a, b, 1.5)
	check(absf(mid.distance_to(a) - 9.0) < 0.6, "6 m/s")
	check(R.boulder_hits(mid, mid + Vector3(1.0, 0, 0)) and not R.boulder_hits(mid, mid + Vector3(2.0, 0, 0)), "hit radius")


func test_net_and_darts() -> void:
	check(not R.net_escaped(7) and R.net_escaped(8), "8 presses")
	check(R.dart_times().size() == 3, "three darts")

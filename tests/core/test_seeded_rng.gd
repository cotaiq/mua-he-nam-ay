extends "res://tests/TestCase.gd"

const SeededRng = preload("res://game/core/SeededRng.gd")


func test_fnv1a_known_values() -> void:
	check(SeededRng.fnv1a("") == 2166136261, "empty")
	check(SeededRng.fnv1a("a") == 0xE40C292C, "a")
	check(SeededRng.fnv1a("foobar") == 0xBF9CF968, "foobar")


func test_seed_of_joins_parts() -> void:
	check(SeededRng.seed_of(["a"]) == SeededRng.fnv1a("a"), "single part")
	check(SeededRng.seed_of(["chest", 3, 7]) == SeededRng.fnv1a("chest|3|7"), "joined with |")


func test_rng_is_deterministic() -> void:
	var a := SeededRng.rng(["cave", 42, 1])
	var b := SeededRng.rng(["cave", 42, 1])
	var c := SeededRng.rng(["cave", 42, 2])
	var same := true
	var differs := false
	for i in 20:
		var x := a.randi()
		if x != b.randi():
			same = false
		if x != c.randi():
			differs = true
	check(same, "same parts -> same sequence")
	check(differs, "different parts -> different sequence")


func test_pick_weighted() -> void:
	var r := SeededRng.rng(["w"])
	check(SeededRng.pick_weighted(r, []) == -1, "empty -> -1")
	check(SeededRng.pick_weighted(r, [0, 0]) == -1, "all zero -> -1")
	for i in 20:
		check(SeededRng.pick_weighted(r, [0, 5, 0]) == 1, "only index 1 has weight")
	var hits := 0
	for i in 2000:
		if SeededRng.pick_weighted(r, [1, 3]) == 1:
			hits += 1
	check(hits > 1350 and hits < 1650, "about 3/4 (got %d)" % hits)


func test_seed_survives_json() -> void:
	var CoreState = preload("res://game/core/CoreState.gd")
	var core = CoreState.new()
	core.ensure_seed(1234567)
	var before: int = SeededRng.seed_of(["cave", core.get_at("profile/seed"), 3])
	var parsed = JSON.parse_string(JSON.stringify(core.to_dict()))
	var core2 = CoreState.new()
	core2.from_dict(parsed)
	var after: int = SeededRng.seed_of(["cave", core2.get_at("profile/seed"), 3])
	check(before == after, "same seed_of after a JSON round trip")
	check(core2.get_at("profile/seed") is int, "seed is an int again")
	check(SeededRng.seed_of([5.0]) == SeededRng.seed_of([5]), "whole float == int")

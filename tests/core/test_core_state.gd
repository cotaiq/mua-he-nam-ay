extends "res://tests/TestCase.gd"

const CoreState = preload("res://game/core/CoreState.gd")


func test_default_layout() -> void:
	var s = CoreState.new()
	check(int(s.data.version) == CoreState.VERSION, "version")
	for key in ["profile", "season", "daily", "quests", "story"]:
		check(s.data.has(key), "has " + key)
	check(s.data.profile.materials is Dictionary, "materials dict")
	check(int(s.data.daily.day) == -1, "daily day starts at -1")


func test_upgrade_fills_missing_and_keeps_values() -> void:
	var d := CoreState.upgrade({"profile": {"materials": {"tre": 3}}, "extra": 7})
	check(int(d.profile.materials.tre) == 3, "keeps materials")
	check(d.profile.has("flags"), "fills flags")
	check(int(d.extra) == 7, "keeps unknown keys")
	check(int(d.version) == CoreState.VERSION, "version bumped")
	var empty := CoreState.upgrade({})
	check(empty == CoreState.default_data(), "empty -> default")


func test_paths() -> void:
	var s = CoreState.new()
	check(s.get_at("profile/materials/tre", 0) == 0, "missing -> fallback")
	s.set_at("profile/materials/tre", 2)
	check(int(s.get_at("profile/materials/tre")) == 2, "set/get")
	s.set_at("a/b/c", "x")
	check(s.get_at("a/b/c") == "x", "creates nested dicts")
	check(s.add_int("profile/materials/tre", 5) == 7, "add_int returns new value")
	check(s.add_int("profile/pages/dinh_than", 1) == 1, "add_int from missing")


func test_to_dict_is_a_copy() -> void:
	var s = CoreState.new()
	var d: Dictionary = s.to_dict()
	d.profile.materials["tre"] = 99
	check(s.get_at("profile/materials/tre", 0) == 0, "deep copy")


func test_from_dict_round_trip() -> void:
	var a = CoreState.new()
	a.set_at("profile/flags/intro_done", true)
	var b = CoreState.new()
	b.from_dict(JSON.parse_string(JSON.stringify(a.to_dict())))
	check(b.get_at("profile/flags/intro_done") == true, "survives JSON")


func test_ensure_seed() -> void:
	var s = CoreState.new()
	var seed1: int = s.ensure_seed()
	check(seed1 != 0, "seed set")
	check(s.ensure_seed() == seed1, "seed stable")
	var t = CoreState.new()
	check(t.ensure_seed(12345) == 12345, "explicit seed")


func test_upgrade_heals_wrong_types() -> void:
	var u: Dictionary = CoreState.upgrade({"profile": "junk", "daily": []})
	check(u.profile is Dictionary and u.profile.has("materials"), "profile back to the default dictionary")
	check(u.daily is Dictionary and int(u.daily.day) == -1 and u.daily.counters is Dictionary, "daily back to the default")
	var v: Dictionary = CoreState.upgrade({"profile": {"unlocks": {"a": 1}, "flags": []}})
	check(v.profile.unlocks is Array and v.profile.flags is Dictionary, "nested containers healed")

extends "res://tests/TestCase.gd"

const DataStore = preload("res://game/core/DataStore.gd")


func test_rarity_table() -> void:
	DataStore.clear_cache()
	var t := DataStore.table("rarity")
	check(DataStore.tier_ids() == ["thuong", "tot", "hiem", "quy", "huyen_thoai"], "five tiers in order")
	check(int(t.pity.after) == 8 and str(t.pity.min_tier) == "hiem", "pity after 8, at least hiem (spec §4)")


func test_cache_returns_same_table() -> void:
	DataStore.clear_cache()
	var a := DataStore.table("rarity")
	a["_marker"] = true
	check(DataStore.table("rarity").has("_marker"), "cached")
	DataStore.clear_cache()
	check(not DataStore.table("rarity").has("_marker"), "cleared")


func test_missing_table_is_empty() -> void:
	check(DataStore.table("no_such_table_xyz").is_empty(), "missing -> {}")


func test_names_lists_files() -> void:
	check("rarity" in DataStore.names(), "rarity listed")


func test_no_data_problems() -> void:
	DataStore.clear_cache()
	var p := DataStore.problems()
	check(p.is_empty(), "data problems: %s" % str(p))


func test_puzzles_table() -> void:
	var kinds: Dictionary = DataStore.table("puzzles").get("kinds", {})
	for k in ["khoa_so", "canh_nhip", "chuong_da", "noi_ong"]:
		check(kinds.has(k) and kinds[k].tiers.has("thuong"), "puzzles: %s has tier thuong" % k)


func test_puzzle_problems_catch_bad_tables() -> void:
	var good := {"kinds": {"khoa_so": {"name": "x", "tiers": {
		"thuong": {"digits": 3, "false_clues": 0}, "tot": {"digits": 3, "false_clues": 0},
		"hiem": {"digits": 3, "false_clues": 0}, "quy": {"digits": 3, "false_clues": 0},
		"huyen_thoai": {"digits": 3, "false_clues": 0}}}}}
	check(DataStore.puzzle_problems_in(good).is_empty(), "good table: %s" % str(DataStore.puzzle_problems_in(good)))
	var missing := {"kinds": {"khoa_so": {"name": "x", "tiers": {"thuong": {"digits": 3}}}}}
	check(not DataStore.puzzle_problems_in(missing).is_empty(), "missing false_clues")
	var zero := {"kinds": {"canh_nhip": {"name": "x", "tiers": {"thuong": {"pins": 0, "speed": 1, "window": 0.1}}}}}
	check(not DataStore.puzzle_problems_in(zero).is_empty(), "pins 0")
	var no_window := {"kinds": {"canh_nhip": {"name": "x", "tiers": {"thuong": {"pins": 3, "speed": 1, "window": 0}}}}}
	check(not DataStore.puzzle_problems_in(no_window).is_empty(), "window 0")
	var many := {"kinds": {"khoa_so": {"name": "x", "tiers": {"thuong": {"digits": 8, "false_clues": 1}}}}}
	check(not DataStore.puzzle_problems_in(many).is_empty(), "more clues than wordings")
	var crowded := {"kinds": {"canh_nhip": {"name": "x", "tiers": {"thuong": {"pins": 6, "speed": 1, "window": 0.1}}}}}
	check(not DataStore.puzzle_problems_in(crowded).is_empty(), "marks do not fit")
	var no_thuong := {"kinds": {"khoa_so": {"name": "x", "tiers": {"tot": {"digits": 3, "false_clues": 0}}}}}
	check(not DataStore.puzzle_problems_in(no_thuong).is_empty(), "no tier thuong")


func test_chests_and_pages_tables() -> void:
	DataStore.clear_cache()
	check(DataStore.chest_problems_in(DataStore.table("chests"), DataStore.table("pages"), DataStore.table("puzzles"), DataStore.table("loot_tables")).is_empty(), "shipped tables are clean")
	var pages := {"pages": {"a": {"name": "A", "need": 2, "unlock": "u"}}}
	var puzzles := {"kinds": {"noi_ong": {}}}
	var good := {"lock_seconds": 60, "chests": {"c1": {"puzzle": "noi_ong", "tier": "thuong"}}}
	check(DataStore.chest_problems_in(good, pages, puzzles, {}).is_empty(), "small good table")
	var bad_puzzle := {"lock_seconds": 60, "chests": {"c1": {"puzzle": "nope", "tier": "thuong"}}}
	check(not DataStore.chest_problems_in(bad_puzzle, pages, puzzles, {}).is_empty(), "unknown puzzle kind")
	var bad_tier := {"lock_seconds": 60, "chests": {"c1": {"puzzle": "noi_ong", "tier": "rare"}}}
	check(not DataStore.chest_problems_in(bad_tier, pages, puzzles, {}).is_empty(), "unknown tier")
	var bad_lock := {"lock_seconds": 0, "chests": {"c1": {"puzzle": "noi_ong", "tier": "thuong"}}}
	check(not DataStore.chest_problems_in(bad_lock, pages, puzzles, {}).is_empty(), "lock_seconds 0")
	var bad_id := {"lock_seconds": 5, "chests": {"c/1": {"puzzle": "noi_ong", "tier": "thuong"}}}
	check(not DataStore.chest_problems_in(bad_id, pages, puzzles, {}).is_empty(), "id with a slash")
	var meta := {"anchors": {"chests": [{"id": "c1", "tier": "hiem"}, {"id": "c2", "tier": "tot"}]}}
	check(not DataStore.chest_problems_in(good, pages, puzzles, {}, meta).is_empty(), "meta: tier differs and c2 missing")
	var with_pages := {"lock_seconds": 60, "chests": {"c1": {"puzzle": "noi_ong", "tier": "thuong", "pages": {"a": 1}}}}
	check(DataStore.chest_problems_in(with_pages, pages, puzzles, {}).is_empty(), "a chest with a guaranteed page")
	var ghost_page := {"lock_seconds": 60, "chests": {"c1": {"puzzle": "noi_ong", "tier": "thuong", "pages": {"zz": 1}}}}
	check(not DataStore.chest_problems_in(ghost_page, pages, puzzles, {}).is_empty(), "a guaranteed page that does not exist")
	var zero_page := {"lock_seconds": 60, "chests": {"c1": {"puzzle": "noi_ong", "tier": "thuong", "pages": {"a": 0}}}}
	check(not DataStore.chest_problems_in(zero_page, pages, puzzles, {}).is_empty(), "a guaranteed page count of 0")
	var bad_pages := {"pages": {"a": {"name": "", "need": 0, "unlock": ""}}}
	check(DataStore.chest_problems_in(good, bad_pages, puzzles, {}).size() >= 3, "page needs name, need, unlock")
	var loot := {"tables": {"cave_chest": {"tiers": {"hiem": [{"kind": "page", "id": "ghost", "min": 1, "max": 1}]}}}}
	check(not DataStore.chest_problems_in(good, pages, puzzles, loot).is_empty(), "loot names an unknown page")

extends "res://tests/TestCase.gd"

const SaveGame = preload("res://game/SaveGame.gd")
const PATH := "user://test_save_v2.json"
const PlayerStats = preload("res://game/PlayerStats.gd")
const Skills = preload("res://game/Skills.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const Clock = preload("res://game/life/GameClock.gd")
const HomeScript = preload("res://game/life/village/Home.gd")

# A minimal stand-in for SceneRebuilder carrying just the fields
# SaveGame.collect()/apply() touch (Task 3), the same shortcut test_home.gd
# and test_shop_panel.gd take for their own controllers.
class FakeGame:
	extends Node
	var audio = null # AudioManager stub: absent by default, like a real Node before AudioManager.setup()
	var last_safe_pos := Vector3.ZERO
	var stats
	var skills
	var enemies = null
	var books_taken := 0
	var fruit_taken := 0
	var talk_count := 0
	var school_done := false
	var climb_done := false
	var books: Array = []
	var pick_fruits: Array = []
	var player: Node3D
	var minute := 435.0
	var night := false
	var inventory
	var chest
	var clock
	var home_id := "nha_em"
	var home
	var equipped := "tay_khong"
	func _refresh_quests() -> void:
		pass
	# A minimal stand-in for SceneRebuilder.equip() — SaveGame.apply() only
	# calls this if the game "has_method('equip')" (Task 1 fix round 1); the
	# fake doesn't validate ownership, it just round-trips the field.
	func equip(id: String, _toast := true) -> void:
		equipped = id


func _make_fake_game() -> FakeGame:
	var g := FakeGame.new()
	g.stats = PlayerStats.new()
	g.skills = Skills.new()
	g.player = Node3D.new()
	g.player.position = Vector3(1.0, 0.5, 2.0)
	g.last_safe_pos = g.player.position
	g.inventory = Inventory.new()
	g.chest = Inventory.new()
	g.chest.max_slots = 40
	g.chest.coins = 0
	g.clock = Clock.new()
	g.home = HomeScript.new()
	return g


func _free_fake_game(g: FakeGame) -> void:
	g.player.free()
	g.home.free()
	g.free()


func test_v2_collect_and_apply_round_trip_with_fake_game() -> void:
	var g1 := _make_fake_game()
	g1.inventory.coins = 77
	g1.inventory.add("xoai", 3)
	g1.chest.add("ca_ro", 2)
	g1.clock.set_mode("free")
	g1.clock.free_minute = 700.0
	g1.clock.free_day = 5
	g1.home.from_dict({"mother_last_day": 12})

	var data: Dictionary = SaveGame.collect(g1)
	check(SaveGame.write(data, PATH), "write ok")
	var loaded: Dictionary = SaveGame.read(PATH)

	var g2 := _make_fake_game()
	g2.clock.set_mode("free")
	SaveGame.apply(g2, loaded)

	check(g2.inventory.coins == 77, "coins round-trip")
	check(g2.inventory.count("xoai") == 3, "bag slots round-trip")
	check(g2.chest.count("ca_ro") == 2, "chest slots round-trip")
	check(is_equal_approx(g2.clock.free_minute, 700.0), "clock free_minute round-trips")
	check(g2.clock.free_day == 5, "clock free_day round-trips")
	check(int(g2.home.to_dict().get("mother_last_day", -1)) == 12, "home mother_last_day round-trips")

	_free_fake_game(g1)
	_free_fake_game(g2)


# Task 2: settings.cfg is the source of truth for clock mode — SaveGame.apply
# must restore free_minute/free_day from the save but leave the clock's
# current mode (already set from settings.cfg by the caller) alone.
func test_apply_does_not_override_clock_mode_from_save() -> void:
	var g1 := _make_fake_game()
	g1.clock.set_mode("free")
	g1.clock.free_minute = 640.0
	g1.clock.free_day = 9
	var data: Dictionary = SaveGame.collect(g1)

	var g2 := _make_fake_game()
	g2.clock.set_mode("system") # e.g. settings.cfg said "system"
	SaveGame.apply(g2, data)
	check(g2.clock.mode == "system", "apply() keeps the clock's existing mode, not the save's")
	check(is_equal_approx(g2.clock.free_minute, 640.0), "free_minute is still restored from the save")
	check(g2.clock.free_day == 9, "free_day is still restored from the save")

	_free_fake_game(g1)
	_free_fake_game(g2)


func test_v1_is_migrated() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": 1, "stats": {"level": 3}, "minute": 500.0}))
	f.close()
	var d: Dictionary = SaveGame.read(PATH)
	check(int(d.get("v", 0)) == SaveGame.VERSION, "upgraded to the current version (via v2)")
	check(int(d.get("stats", {}).get("level", 0)) == 3, "keeps v1 data")
	check(int(d.get("inventory", {}).get("coins", -1)) == 120, "default coins")
	check(str(d.get("clock", {}).get("mode", "")) == "system", "default clock mode")

func test_v2_round_trip() -> void:
	var data := {"v": 2, "inventory": {"coins": 42, "slots": [{"id": "xoai", "n": 2}]}, "chest": {"coins": 0, "slots": []}, "clock": {"mode": "free", "free_minute": 700.0}, "home_id": "nha_em"}
	SaveGame.write(data, PATH)
	var d: Dictionary = SaveGame.read(PATH)
	check(int(d.inventory.coins) == 42 and str(d.clock.mode) == "free", "v2 fields kept")


# Task 1 fix round 1: `equipped` round-trips through collect()/write()/read()/
# apply() like every other field.
func test_v2_collect_and_apply_round_trip_equipped() -> void:
	var g1 := _make_fake_game()
	g1.equip("cuoc")
	var data: Dictionary = SaveGame.collect(g1)
	check(str(data.get("equipped", "")) == "cuoc", "equipped is collected")

	check(SaveGame.write(data, PATH), "write ok")
	var loaded: Dictionary = SaveGame.read(PATH)

	var g2 := _make_fake_game()
	SaveGame.apply(g2, loaded)
	check(g2.equipped == "cuoc", "equipped round-trips through apply")

	_free_fake_game(g1)
	_free_fake_game(g2)


func test_v2_missing_equipped_defaults_to_tay_khong() -> void:
	var g := _make_fake_game()
	SaveGame.apply(g, {"v": 2})
	check(g.equipped == "tay_khong", "old/partial save defaults equipped to tay_khong")
	_free_fake_game(g)


# Plan 3, Q4: a save written before the daily objectives list went away still
# carries "quests" and "counters". It loads without errors, the counters stay
# and the books already picked stay hidden; the new saves no longer write "quests".
func test_old_save_with_quests_and_counters_loads() -> void:
	var g := _make_fake_game()
	for i in 3:
		var b := Node3D.new()
		g.books.append(b)
	var old := {"v": 4, "quests": {"schoolTask": 1, "lessonTask": 1, "bookTask": 2},
		"counters": {"books": 2, "fruit": 4, "talk": 3, "school": true, "climb": true}}
	SaveGame.apply(g, old)
	check(g.books_taken == 2 and g.fruit_taken == 4 and g.talk_count == 3, "counters restored")
	check(g.school_done and g.climb_done, "school / climb flags restored")
	check(not g.books[0].visible and not g.books[1].visible and g.books[2].visible, "the two picked books stay hidden")
	check(not SaveGame.collect(g).has("quests"), "the objectives list is no longer saved")
	check(SaveGame.collect(g).counters.books == 2, "the counters still are")
	for b in g.books:
		b.free()
	_free_fake_game(g)

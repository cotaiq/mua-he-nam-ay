extends "res://tests/TestCase.gd"

const SaveGame = preload("res://game/SaveGame.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const PATH := "user://test_save_v4.json"


func test_version_is_6() -> void:
	check(SaveGame.VERSION == 6, "save version 6 (R2-G6)")


func test_v3_gains_core() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": 3, "stats": {"level": 5}, "minute": 400.0, "world_state": {}}))
	f.close()
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "upgraded to v6")
	check(d.get("core") is Dictionary, "core added")
	check(int(d.core.version) == CoreState.VERSION, "core has version")
	check(int(d.stats.level) == 5, "keeps v3 data")


func test_v1_goes_all_the_way() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": 1, "stats": {"level": 2}}))
	f.close()
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6 and d.get("core") is Dictionary, "v1 -> v6")


func test_v4_core_round_trip_through_apply() -> void:
	var g := _StubGame.new()
	g.core.set_at("profile/materials/tre", 4)
	var data := {"v": 4, "core": g.core.to_dict()}
	var g2 := _StubGame.new()
	SaveGame._apply_core(g2, data)
	check(int(g2.core.get_at("profile/materials/tre")) == 4, "core restored")
	check(int(g2.core.get_at("profile/seed")) != 0, "seed ensured")


class _StubGame:
	var core = preload("res://game/core/CoreState.gd").new()


func test_unreadable_save_is_kept_as_bak() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"v": 999}))
	f.close()
	check(SaveGame.read(PATH).is_empty(), "version 999 rejected")
	check(FileAccess.file_exists(PATH + ".bak"), "copied to .bak")
	var g := FileAccess.open(PATH, FileAccess.WRITE)
	g.store_string("not json {")
	g.close()
	check(SaveGame.read(PATH).is_empty(), "bad json rejected")
	check(FileAccess.file_exists(PATH + ".bak"), ".bak still there")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH + ".bak"))


func test_old_treasure_block_migrates_into_core() -> void:
	var g := _StubGame.new()
	SaveGame._apply_core(g, {"v": 4, "core": g.core.to_dict(), "treasure": {"opened": [true, true, false]}})
	check(g.core.get_at("profile/flags/treasure_opened") == [true, true, false], "old opened array copied (%s)" % str(g.core.get_at("profile/flags/treasure_opened")))
	# core already has the state: the old block does not overwrite it
	var g2 := _StubGame.new()
	g2.core.set_at("profile/flags/treasure_opened", [true, false, false])
	SaveGame._apply_core(g2, {"v": 4, "core": g2.core.to_dict(), "treasure": {"opened": [true, true, true]}})
	check(g2.core.get_at("profile/flags/treasure_opened") == [true, false, false], "core wins")
	# no old block: nothing invented
	var g3 := _StubGame.new()
	SaveGame._apply_core(g3, {"v": 4, "core": g3.core.to_dict()})
	check(g3.core.get_at("profile/flags/treasure_opened", null) == null, "no block, no state")
	# a short or odd old array is padded to three
	var g4 := _StubGame.new()
	SaveGame._apply_core(g4, {"v": 4, "core": g4.core.to_dict(), "treasure": {"opened": [true]}})
	check(g4.core.get_at("profile/flags/treasure_opened") == [true, false, false], "padded")

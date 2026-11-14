extends "res://tests/TestCase.gd"

const SaveGame = preload("res://game/SaveGame.gd")
const PATH := "user://test_save_unit.json"

func test_write_read_round_trip() -> void:
	var data := {"v": SaveGame.VERSION, "stats": {"level": 7}, "minute": 500.0}
	check(SaveGame.write(data, PATH), "write ok")
	var back: Dictionary = SaveGame.read(PATH)
	check(int(back.get("stats", {}).get("level", 0)) == 7, "level back")

func test_missing_file_is_empty() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://nope.json"))
	check(SaveGame.read("user://nope.json").is_empty(), "missing -> {}")

func test_corrupt_or_old_file_is_empty() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string("{not json")
	f.close()
	check(SaveGame.read(PATH).is_empty(), "corrupt -> {}")
	SaveGame.write({"v": 999}, PATH)
	check(SaveGame.read(PATH).is_empty(), "wrong version -> {}")

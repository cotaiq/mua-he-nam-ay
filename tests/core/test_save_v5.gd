extends "res://tests/TestCase.gd"
# W1.15: SaveGame v5 — the album + diary version (AC-09.1→09.4). A v4 save
# migrates without losing xu / levels / items / quests / stories, a v4 core
# without the new keys gains nothing invented, a v5 save round-trips its
# album / diary / diary_day, and a corrupt save still keeps a .bak.

const SaveGame = preload("res://game/SaveGame.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const PATH := "user://test_save_v5.json"


func _write(data: Dictionary) -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()


# A v4 save with something in every block an afternoon of play fills.
func _full_v4() -> Dictionary:
	var core := CoreState.new()
	core.set_at("profile/xu", 250)
	core.set_at("profile/materials/tre", 4)
	core.set_at("profile/pages/dinh_than", 2)
	core.set_at("profile/reputation", 17)
	core.data["profile"]["unlocks"] = ["skill_dinh_than"]
	core.set_at("quests/q_intro", {"s": "done", "step": 2, "n": 1, "day": 3})
	core.set_at("story/cay_gao", {"step": 4, "done": true})
	core.set_at("profile/flags/treasure_opened", [true, false, false])
	core.ensure_seed(12345)
	return {
		"v": 4,
		"stats": {"level": 6, "hp": 42},
		"skills": {"skill_x": 3},
		"pos": [1.5, 0.3, -2.5],
		"minute": 700.0,
		"night": false,
		"inventory": {"coins": 99, "slots": [{"id": "ca_ro", "n": 3}]},
		"home_id": "nha_em",
		"farm": {"tiles": [{"kind": "bed", "state": "tilled"}]},
		"equipped": "can_cau",
		"core": core.to_dict(),
	}


func test_v4_migrates_and_loses_nothing() -> void:
	var before := _full_v4()
	_write(before)
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "v4 -> v6 (AC-09.1 kept, AC-16.1)")
	check(int(d.stats.level) == 6, "levels kept")
	check(int(d.inventory.coins) == 99 and str(d.inventory.slots[0].id) == "ca_ro", "the bag kept")
	check(int(d.core.profile.xu) == 250, "xu kept")
	check(int(d.core.profile.materials.tre) == 4, "materials kept")
	check(int(d.core.profile.pages.dinh_than) == 2, "pages kept")
	check(str(d.core.quests.q_intro.s) == "done", "quests kept")
	check(bool(d.core.story.cay_gao.done), "stories kept")
	check(int(d.core.profile.seed) == 12345, "the seed kept")
	check(d.core.profile.unlocks == ["skill_dinh_than"], "unlocks kept")
	check(int(d.core.profile.reputation) == 17, "reputation kept")
	# the new keys are not invented by the migration
	check(not (d.core.profile as Dictionary).has("album"), "no album invented")
	check(not (d.core.profile as Dictionary).has("diary"), "no diary invented")


func test_v4_without_the_new_keys_survives_apply() -> void:
	_write(_full_v4())
	var d := SaveGame.read(PATH)
	var game := _StubGame.new()
	SaveGame._apply_core(game, d)
	check(int(game.core.get_at("profile/xu")) == 250, "xu after apply")
	check(game.core.get_at("profile/album/ca/ca_ro", null) == null, "nothing collected yet")
	check(game.core.get_at("profile/diary", null) == null, "no diary lines yet")


func test_v5_round_trip() -> void:
	var core := CoreState.new()
	core.set_at("profile/album/ca/ca_ro", {"day": 812, "place": "ao làng"})
	core.set_at("profile/album/tem/tem_khai_so", {"day": 812, "place": ""})
	core.set_at("profile/diary", [{"day": 811, "key": "caught_fish", "args": {"n": 2, "fish": "ca_loc", "kg": 1.5}}])
	core.set_at("profile/diary_day", {"day": 812, "key": "harvested", "args": {"n": 3, "crop": "cai"}})
	_write({"v": 5, "core": core.to_dict(), "stats": {"level": 2}})
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "v5 -> v6 (no double migration)")
	var game := _StubGame.new()
	SaveGame._apply_core(game, d)
	var rec: Dictionary = game.core.get_at("profile/album/ca/ca_ro", {})
	check(int(rec.get("day", -1)) == 812 and str(rec.get("place", "")) == "ao làng", "album round trip")
	var stamp: Dictionary = game.core.get_at("profile/album/tem/tem_khai_so", {})
	check(int(stamp.get("day", -1)) == 812 and str(stamp.get("place", "")) == "", "stamp round trip")
	var diary: Array = game.core.get_at("profile/diary", [])
	check(diary.size() == 1 and int(diary[0].day) == 811 and str(diary[0].key) == "caught_fish", "diary round trip")
	var buf: Dictionary = game.core.get_at("profile/diary_day", {})
	check(int(buf.get("day", -1)) == 812 and str(buf.get("key", "")) == "harvested" and int(buf.get("args", {}).get("n", 0)) == 3, "day buffer round trip")


func test_v5_save_written_by_collect_is_v6() -> void:
	check(SaveGame.VERSION == 6, "SaveGame.VERSION is 6")
	var data := {"v": SaveGame.VERSION, "core": CoreState.new().to_dict()}
	_write(data)
	check(int(SaveGame.read(PATH).get("v", 0)) == 6, "the file reads back at v6")


func test_corrupt_save_is_rejected_and_kept() -> void:
	_write({"v": 999})
	check(SaveGame.read(PATH).is_empty(), "a newer version is refused")
	check(FileAccess.file_exists(PATH + ".bak"), "kept as .bak (AC-09.3)")
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string("not json {")
	f.close()
	check(SaveGame.read(PATH).is_empty(), "garbage is refused")
	check(FileAccess.file_exists(PATH + ".bak"), "still kept as .bak")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH + ".bak"))


class _StubGame:
	var core = preload("res://game/core/CoreState.gd").new()

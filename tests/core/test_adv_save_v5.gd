extends "res://tests/TestCase.gd"
# QA adversarial (W1.15): SaveGame v5 under hostile saves — a v4 save that
# already carries album / diary keys, v5 files with missing or junk-typed
# blocks, corrupt JSON of every shape, and the v2/v3 fallback chain of
# AC-09.1→09.4. A refused save must never be wiped: the file stays
# byte-identical and a .bak copy is kept (AC-09.3).

const SaveGame = preload("res://game/SaveGame.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const PATH := "user://test_adv_save_v5.json"


func _write_raw(text: String) -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _write_json(data) -> void:
	_write_raw(JSON.stringify(data))


func _cleanup() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH + ".bak"))


# A v4 save whose core already has the album / diary keys (written by an
# earlier branch) plus every block an afternoon of play fills.
func _full_v4_with_album_and_diary() -> Dictionary:
	var core := CoreState.new()
	core.set_at("profile/xu", 250)
	core.set_at("profile/album/ca/ca_ro", {"day": 800, "place": "ao làng"})
	core.set_at("profile/album/tem/tem_khai_so", {"day": 800, "place": ""})
	core.set_at("profile/diary", [{"day": 799, "key": "caught_fish", "args": {"n": 2, "fish": "ca_loc", "kg": 1.5}}])
	core.set_at("profile/diary_day", {"day": 800, "key": "harvested", "args": {"n": 3, "crop": "cai"}})
	core.set_at("quests/q_intro", {"s": "done", "step": 2, "n": 1, "day": 3})
	core.ensure_seed(12345)
	return {
		"v": 4,
		"stats": {"level": 6, "hp": 42},
		"inventory": {"coins": 99, "slots": [{"id": "ca_ro", "n": 3}]},
		"pos": [1.5, 0.3, -2.5],
		"core": core.to_dict(),
		"treasure": {"opened": [true, false, false]},
	}


func test_v4_carrying_album_and_diary_migrates_without_loss() -> void:
	_write_json(_full_v4_with_album_and_diary())
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "v4 -> v6 (AC-09.1 + AC-16.1)")
	check(int(d.core.profile.xu) == 250, "xu kept")
	check(int(d.core.profile.album.ca.ca_ro.day) == 800, "an album record that predates v5 is kept")
	check((d.core.profile.diary as Array).size() == 1, "the diary history is kept")
	check(str(d.core.profile.diary_day.key) == "harvested", "the day buffer is kept")
	var game := _StubGame.new()
	SaveGame._apply_core(game, d)
	var rec: Dictionary = game.core.get_at("profile/album/ca/ca_ro", {})
	check(int(rec.get("day", -1)) == 800, "the album survives apply")
	check((game.core.get_at("profile/diary", []) as Array).size() == 1, "the diary survives apply")
	check(game.core.get_at("profile/flags/treasure_opened", null) == [true, false, false], "the old treasure block lands in core (AC-09.4)")
	# reading the migrated save again changes nothing (no double migration)
	_write_json(d)
	var d2 := SaveGame.read(PATH)
	check(int(d2.get("v", 0)) == 6 and int(d2.core.profile.xu) == 250, "the migration is idempotent")
	_cleanup()


func test_v5_missing_or_junk_blocks_load_without_crash() -> void:
	var cases: Array = [
		{"v": 5},
		{"v": 5, "core": []},
		{"v": 5, "core": {"profile": "junk"}},
		{"v": 5, "core": {"profile": {"seed": "x", "xu": "250"}}},
		{"v": 5, "core": {"profile": {"album": "junk", "diary": "junk", "diary_day": [1, 2]}}},
	]
	for data in cases:
		_write_json(data)
		var d := SaveGame.read(PATH)
		check(int(d.get("v", 0)) == 6, "a v5 save with odd blocks still reads (%s)" % str(data))
		var game := _StubGame.new()
		SaveGame._apply_core(game, d)
		check(int(game.core.get_at("profile/seed", 0)) != 0, "a seed is ensured even from junk (%s)" % str(data))
		check(str(game.core.get_at("profile/name", "x")) == "", "junk never takes over the profile defaults")
		check(game.core.to_dict() is Dictionary, "the state stays serializable")
	_cleanup()


func test_corrupt_saves_refused_kept_and_never_wiped() -> void:
	var variants: Array = [
		"", "   ", "not json {", "{\"v\":5,\"core\":{", "[1, 2, 3]", "\"hello\"",
		"null", "{}", "{\"v\": 0}", "{\"v\": -3}", "{\"other\": 1}", "{\"v\": 999}",
		"{\"v\": \"x\"}",
	]
	for raw in variants:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH + ".bak"))
		_write_raw(raw)
		var d := SaveGame.read(PATH)
		var shown: String = raw if raw.length() <= 24 else raw.substr(0, 24) + "…"
		check(d.is_empty(), "refused without a crash: [%s]" % shown)
		check(FileAccess.get_file_as_string(PATH) == raw, "the save file is untouched (no wipe): [%s]" % shown)
		check(FileAccess.file_exists(PATH + ".bak"), "kept as .bak (AC-09.3): [%s]" % shown)
		check(FileAccess.get_file_as_string(PATH + ".bak") == raw, "the .bak holds the original bytes: [%s]" % shown)
	_cleanup()


# Odd "v" types: int() coercion is tolerant, never a crash, and the file
# loads (documented behaviour — a hand-edited save with "v": "5" is taken).
func test_odd_version_types_do_not_crash() -> void:
	_write_json({"v": "5", "stats": {"level": 3}})
	var d := SaveGame.read(PATH)
	check(not d.is_empty() and int(d.get("v", 0)) == 6, "a string version is tolerated, not a crash")
	_write_json({"v": 5.9, "stats": {"level": 3}})
	d = SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "a float version floors to 5, then migrates to v6")
	_cleanup()


func test_v2_and_v3_chain_reaches_v5_safely() -> void:
	_write_json({"v": 2, "inventory": {"coins": 42, "slots": []}, "clock": {"mode": "free"}, "home_id": "nha_em", "world_state": "junk"})
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "v2 -> v6 through the whole chain (AC-09.1→09.4, AC-16.1)")
	check(int(d.inventory.coins) == 42, "coins kept through the whole chain")
	check(d.get("world_state") is Dictionary, "a junk world_state is replaced by {}")
	check(d.get("core") is Dictionary, "core added by the chain")
	_write_json({"v": 3, "stats": {"level": 4}, "core": {"profile": {"xu": 7}}})
	d = SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6 and int(d.core.profile.xu) == 7, "a v3 save keeps its own core")
	_cleanup()


class _StubGame:
	var core = preload("res://game/core/CoreState.gd").new()

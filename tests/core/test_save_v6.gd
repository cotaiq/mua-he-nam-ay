extends "res://tests/TestCase.gd"
# R2-G6: the save v6 shape itself (PRD-R2 §6): matrix M4 (a round-trip
# changes nothing, semantically byte for byte), M5 (a v6 file missing the
# camp keys - or carrying junk where they should be - is healed with the
# defaults and still applies without a crash, AC-16.2), M6 (a wrongly-typed
# key gets its default, the rest of the save survives), K7 (the previous
# save is kept as .bak before every real overwrite) and the version gate
# itself (AC-16.1). The road-comparisons M1/M2/M3/M7 live in
# test_save_migration.gd.

const SaveGame = preload("res://game/SaveGame.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")
const CraftRules = preload("res://game/core/CraftRules.gd")
const PATH := "user://test_save_v6.json"


func _write(data: Dictionary) -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func _cleanup() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH + ".bak"))


# Key-by-key comparison, so a round-trip difference names where (same
# helper as test_save_migration.gd - each suite stays self-contained).
func _diff(a, b, at: String) -> Array:
	var out: Array = []
	if typeof(a) == TYPE_DICTIONARY and typeof(b) == TYPE_DICTIONARY:
		var da: Dictionary = a
		var db: Dictionary = b
		for k in da:
			if not db.has(k):
				out.append("%s%s: only before" % [at, str(k)])
			else:
				out += _diff(da[k], db[k], "%s%s/" % [at, str(k)])
		for k in db:
			if not da.has(k):
				out.append("%s%s: only after" % [at, str(k)])
	elif typeof(a) == TYPE_ARRAY and typeof(b) == TYPE_ARRAY:
		var aa: Array = a
		var ab: Array = b
		if aa.size() != ab.size():
			out.append("%s: %d items vs %d" % [at, aa.size(), ab.size()])
		for i in mini(aa.size(), ab.size()):
			out += _diff(aa[i], ab[i], "%s[%d]/" % [at, i])
	else:
		if not (a == b):
			out.append("%s: %s vs %s" % [at, str(a), str(b)])
	return out


# A full v6 save: every camp key in place, plus the blocks a real
# afternoon fills around them.
func _full_v6() -> Dictionary:
	var core := CoreState.new()
	core.set_at("profile/xu", 250)
	core.set_at("profile/base", {"level": 2, "built_day": 88})
	core.set_at("profile/crafts", {"made": {"can_cau": 3, "kiem_go": 1}})
	core.set_at("profile/album/ca/ca_ro", {"day": 800, "place": "ao làng"})
	core.set_at("profile/diary", [{"day": 799, "key": "caught_fish"}])
	core.ensure_seed(12345)
	return {
		"v": 6,
		"stats": {"level": 6, "hp": 42},
		"inventory": {"coins": 99, "slots": [{"id": "ca_ro", "n": 3}]},
		"core": core.to_dict(),
	}


class _StubGame:
	var core = preload("res://game/core/CoreState.gd").new()


func test_version_is_6() -> void:
	check(SaveGame.VERSION == 6, "save version 6 (AC-16.1)")


func test_m4_round_trip_changes_nothing() -> void:
	var one := _full_v6()
	SaveGame.write(one, PATH)
	var two := SaveGame.read(PATH)
	SaveGame.write(two, PATH)
	var three := SaveGame.read(PATH)
	var d1 := _diff(one, two, "")
	var d2 := _diff(two, three, "")
	check(d1.is_empty(), "M4: write -> read is lossless (%s)" % str(d1.slice(0, 5)))
	check(d2.is_empty(), "M4: read -> write -> read is stable (%s)" % str(d2.slice(0, 5)))
	# and the bytes agree too: the second cycle reproduces the first file
	check(JSON.stringify(two, "\t") == JSON.stringify(three, "\t"), "M4: the same bytes both times")
	_cleanup()


func test_m5_missing_keys_get_the_defaults() -> void:
	var core := CoreState.new()
	core.set_at("profile/xu", 250)
	_write({"v": 6, "core": core.to_dict(), "stats": {"level": 3}})
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "M5: loads without a crash")
	check(d.core.profile.base == {"level": 0, "built_day": 0}, "M5: base default filled")
	check(d.core.profile.crafts == {"made": {}}, "M5: crafts default filled")
	check(int(d.core.profile.xu) == 250, "M5: the rest of the save kept")
	# and it applies: no base yet, nothing made (AC-16.2)
	var game := _StubGame.new()
	SaveGame._apply_core(game, d)
	check(BaseRules.level_of(game.core.get_at(BaseRules.PATH, null)) == 0, "M5: level 0 after apply")
	check(CraftRules.made_of(game.core, "can_cau") == 0, "M5: nothing made after apply")
	_cleanup()


# Hostile shapes around the fill: a v6 file with no core at all, an array
# where core belongs, a junk profile. The fill skips what it cannot use and
# _apply_core's own defaults heal the save (M5's "không crash" edge).
func test_m5_hostile_shapes_still_read_and_apply() -> void:
	for data in [{"v": 6}, {"v": 6, "core": []}, {"v": 6, "core": {"profile": "junk"}}]:
		_write(data)
		var d := SaveGame.read(PATH)
		check(int(d.get("v", 0)) == 6, "M5: a hostile v6 file still reads (%s)" % str(data))
		var game := _StubGame.new()
		SaveGame._apply_core(game, d)
		check(int(game.core.get_at("profile/seed", 0)) != 0, "M5: apply heals it (%s)" % str(data))
		check(int(game.core.get_at("profile/xu", 0)) == 0, "M5: nothing invented (%s)" % str(data))
	_cleanup()


func test_m6_wrong_types_get_defaults_the_rest_survives() -> void:
	_write({
		"v": 6,
		"stats": {"level": 3},
		"core": {
			"profile": {
				"xu": 250,
				"base": "junk",
				"crafts": {"made": "junk", "note": "keep me"},
			},
		},
	})
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "M6: loads without a crash")
	check(d.core.profile.base == {"level": 0, "built_day": 0}, "M6: a mistyped base is replaced by the default")
	check(d.core.profile.crafts.made == {}, "M6: a mistyped made is replaced by {}")
	check(str(d.core.profile.crafts.note) == "keep me", "M6: the rest of crafts survives")
	check(int(d.core.profile.xu) == 250, "M6: the rest of the profile survives")
	check(int(d.stats.level) == 3, "M6: the rest of the save survives")
	_cleanup()


func test_k7_the_previous_save_is_kept_before_overwrite() -> void:
	check(not FileAccess.file_exists(PATH), "K7: clean slate")
	var first := {"v": SaveGame.VERSION, "stats": {"level": 1}, "core": CoreState.new().to_dict()}
	check(SaveGame.write(first, PATH), "K7: the first write")
	check(not FileAccess.file_exists(PATH + ".bak"), "K7: no .bak before there was a save")
	first.stats.level = 2
	check(SaveGame.write(first, PATH), "K7: the second write")
	check(FileAccess.file_exists(PATH + ".bak"), "K7: the previous save kept as .bak")
	var json := JSON.new()
	json.parse(FileAccess.get_file_as_string(PATH + ".bak"))
	check(int((json.data as Dictionary).stats.level) == 1, "K7: the .bak is the previous save, not the new one")
	_cleanup()


func test_v6_reread_is_idempotent() -> void:
	SaveGame.write(_full_v6(), PATH)
	var first := SaveGame.read(PATH)
	SaveGame.write(first, PATH)
	var second := SaveGame.read(PATH)
	var diff := _diff(first, second, "")
	check(diff.is_empty(), "re-reading a v6 save changes nothing (%s)" % str(diff.slice(0, 5)))
	check(int(second.core.profile.base.level) == 2, "the camp is not touched twice")
	check(int(second.core.profile.crafts.made.can_cau) == 3, "the made counts are not doubled")
	_cleanup()

extends "res://tests/TestCase.gd"
# R2-G6: the save migration matrix, part one (PRD-R2 §6, ADR-05). The v4/v5
# suites keep their own content checks; this file owns the matrix rows that
# compare whole roads: M1 the persisted chain v4 -> (v5) -> v6, M2 the direct
# v4 -> v6 read (equal to M1 key by key), M3 a v5 save — with and without
# the G1/G2 keys already inside it — reaching v6 without loss, and M7 a
# corrupt file that starts a fresh save while the .bak keeps the old bytes.
# M4/M5/M6 live in test_save_v6.gd (the shape of one v6 save), M2/M1 here.

const SaveGame = preload("res://game/SaveGame.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const PATH := "user://test_save_migration.json"


func _write(data: Dictionary) -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func _cleanup() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH + ".bak"))


# Key-by-key comparison (M2's "so sánh từng khoá"): every missing or unequal
# key is collected as "path: what differs", so a mismatch names where.
func _diff(a, b, at: String) -> Array:
	var out: Array = []
	if typeof(a) == TYPE_DICTIONARY and typeof(b) == TYPE_DICTIONARY:
		var da: Dictionary = a
		var db: Dictionary = b
		for k in da:
			if not db.has(k):
				out.append("%s%s: only in the chained result" % [at, str(k)])
			else:
				out += _diff(da[k], db[k], "%s%s/" % [at, str(k)])
		for k in db:
			if not da.has(k):
				out.append("%s%s: only in the direct result" % [at, str(k)])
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


# A v4 save with something in every block an afternoon of play fills (the
# same shape test_save_v5 migrates, so the two files stay comparable).
func _full_v4() -> Dictionary:
	var core := CoreState.new()
	core.set_at("profile/xu", 250)
	core.set_at("profile/materials/tre", 4)
	core.set_at("profile/pages/dinh_than", 2)
	core.set_at("profile/reputation", 17)
	core.data["profile"]["unlocks"] = ["skill_dinh_than"]
	core.set_at("quests/q_intro", {"s": "done", "step": 2, "n": 1, "day": 3})
	core.set_at("story/cay_gao", {"step": 4, "done": true})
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
		"treasure": {"opened": [true, false, false]},
	}


# What the v5 game did with a v4 file (W1.15's own read(): the file says v4,
# so only its last step, _migrate_v4, runs): parse, migrate to v5, save. This
# is the road a real player walked between the two releases — the
# intermediate file existed on disk.
func _as_the_v5_game_saved_it() -> void:
	var json := JSON.new()
	json.parse(FileAccess.get_file_as_string(PATH))
	var parsed = json.data
	SaveGame._migrate_v4(parsed)
	_write(parsed)


func test_m1_v4_through_v5_reaches_v6() -> void:
	_write(_full_v4())
	_as_the_v5_game_saved_it()
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "M1: v4 -> (v5) -> v6 lands at v6")
	check(int(d.core.profile.xu) == 250, "M1: xu kept through both hops")
	check(int(d.core.profile.materials.tre) == 4, "M1: materials kept")
	check(str(d.core.quests.q_intro.s) == "done", "M1: quests kept")
	check(int(d.core.profile.seed) == 12345, "M1: the seed kept")
	check(d.core.profile.base == {"level": 0, "built_day": 0}, "M1: base default filled on the way")
	check(d.core.profile.crafts == {"made": {}}, "M1: crafts default filled on the way")
	_cleanup()


func test_m2_direct_v4_to_v6_equals_the_chain_key_by_key() -> void:
	_write(_full_v4())
	var direct := SaveGame.read(PATH)
	_write(_full_v4())
	_as_the_v5_game_saved_it()
	var chained := SaveGame.read(PATH)
	check(int(direct.get("v", 0)) == 6 and int(chained.get("v", 0)) == 6, "M2: both roads reach v6")
	var diff := _diff(chained, direct, "")
	check(diff.is_empty(), "M2: identical key by key (%s)" % str(diff.slice(0, 5)))
	_cleanup()


func test_m3_v5_album_and_diary_survive_v6() -> void:
	var core := CoreState.new()
	core.set_at("profile/xu", 250)
	core.set_at("profile/album/ca/ca_ro", {"day": 800, "place": "ao làng"})
	core.set_at("profile/album/tem/tem_khai_so", {"day": 800, "place": ""})
	core.set_at("profile/diary", [{"day": 799, "key": "caught_fish", "args": {"n": 2, "fish": "ca_loc", "kg": 1.5}}])
	core.set_at("profile/diary_day", {"day": 800, "key": "harvested", "args": {"n": 3, "crop": "cai"}})
	_write({"v": 5, "core": core.to_dict(), "stats": {"level": 2}})
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "M3: v5 -> v6")
	check(int(d.core.profile.album.ca.ca_ro.day) == 800, "M3: the album kept")
	check(int(d.core.profile.album.tem.tem_khai_so.day) == 800, "M3: the stamps kept")
	check((d.core.profile.diary as Array).size() == 1, "M3: the diary kept")
	check(str(d.core.profile.diary_day.key) == "harvested", "M3: the day buffer kept")
	check(int(d.core.profile.xu) == 250, "M3: xu kept")
	check(d.core.profile.base == {"level": 0, "built_day": 0}, "M3: base default filled")
	check(d.core.profile.crafts == {"made": {}}, "M3: crafts default filled")
	_cleanup()


# A save from a build between G1/G2 and this bump: the camp keys already
# exist inside a v5 file. The fill must not touch them (AC-16.3: a real
# player's level and ledger survive the update).
func test_m3_v5_already_carrying_base_and_crafts_keeps_them() -> void:
	var core := CoreState.new()
	core.set_at("profile/xu", 250)
	core.set_at("profile/base", {"level": 3, "built_day": 88})
	core.set_at("profile/crafts", {"made": {"can_cau": 4, "kiem_go": 1}})
	_write({"v": 5, "core": core.to_dict()})
	var d := SaveGame.read(PATH)
	check(int(d.get("v", 0)) == 6, "M3: v5 -> v6")
	check(int(d.core.profile.base.level) == 3 and int(d.core.profile.base.built_day) == 88, "M3: the camp kept")
	check(int(d.core.profile.crafts.made.can_cau) == 4 and int(d.core.profile.crafts.made.kiem_go) == 1, "M3: the ledger kept")
	check(int(d.core.profile.xu) == 250, "M3: xu kept")
	_cleanup()


func test_m7_corrupt_file_starts_fresh_and_keeps_the_old_bytes() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string("not json {")
	f.close()
	var d := SaveGame.read(PATH)
	check(d.is_empty(), "M7: refused without a crash")
	check(FileAccess.get_file_as_string(PATH + ".bak") == "not json {", "M7: the .bak holds the old bytes")
	var fresh := {"v": SaveGame.VERSION, "stats": {"level": 1}, "core": CoreState.new().to_dict()}
	check(SaveGame.write(fresh, PATH), "M7: a new save is written over it")
	var d2 := SaveGame.read(PATH)
	check(int(d2.get("v", 0)) == 6 and int(d2.stats.level) == 1, "M7: the fresh save loads")
	_cleanup()

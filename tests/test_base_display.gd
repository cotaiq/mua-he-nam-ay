extends "res://tests/TestCase.gd"
# tests/test_base_display.gd — R2-G4 (US-13): the base_display handler
# through a real LocalService. The shelf stores ONLY an id pointer in
# profile/crafts.display (AR1) — the album's own data is never copied
# (ADR-06/C). Every refusal keeps the old item (AC-13.3, E4) and writes
# nothing; the map's spot filter (US-14) is locked here too (AC-14.2/14.3).

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")
const CraftRules = preload("res://game/core/CraftRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")

# One album id per hook tab, so tests never depend on one tab only.
const SEEN_ID := "ca_ro"


# A service with the base at the given level and one album item met.
func _make(level := 3, seen := true) -> Dictionary:
	var core := CoreState.new()
	var svc = LocalService.new().setup(core, null)
	core.set_at("profile/base", {"level": level, "built_day": 1})
	if seen:
		core.set_at("profile/album/ca/" + SEEN_ID, {"day": 2, "place": "suoi lang"})
	return {"svc": svc, "core": core}


func test_registered_on_every_local_service() -> void:
	var s = LocalService.new().setup(CoreState.new(), null)
	check(s.has_action("base_display"), "LocalService.setup() registers base_display (R2-G4)")


# AC-13.2's service half: the pointer lands in profile/crafts.display and the
# object keeps every key it already had (AR1: one object, two ledgers).
func test_happy_path_stores_pointer_and_preserves_made() -> void:
	var t := _make()
	t.core.set_at("profile/crafts", {"made": {"chiec_banh": 2}})
	var r: Dictionary = t.svc.request_now("base_display", {"slot": 1, "album_id": SEEN_ID})
	check(r.ok, "a met item lands on the shelf: %s" % r.error)
	var crafts = t.core.get_at(CraftRules.PATH, null)
	check(crafts is Dictionary, "profile/crafts was written")
	check(str(crafts.get("display", {}).get("1", "")) == SEEN_ID, "display slot 1 holds the album id pointer only")
	check(int(crafts.get("made", {}).get("chiec_banh", 0)) == 2, "the made ledger survived the shelf pick")
	check(crafts.has("display") and crafts.display.size() == 1, "one slot written, the others untouched")
	# a second slot does not clobber the first
	var r2: Dictionary = t.svc.request_now("base_display", {"slot": 2, "album_id": SEEN_ID})
	check(r2.ok, "a second slot takes the same item: %s" % r2.error)
	check(str(t.core.get_at(CraftRules.PATH, {}).get("display", {}).get("1", "")) == SEEN_ID, "slot 1 kept its pointer")


func test_bad_slot() -> void:
	var t := _make()
	for bad in [{"slot": 0, "album_id": SEEN_ID}, {"slot": 4, "album_id": SEEN_ID},
			{"slot": "1", "album_id": SEEN_ID}, {"slot": 1.5, "album_id": SEEN_ID},
			{"album_id": SEEN_ID}]:
		var r: Dictionary = t.svc.request_now("base_display", bad)
		check(not r.ok and str(r.error) == "bad_slot", "a forged %s is bad_slot (got %s)" % [str(bad.get("slot", null)), str(r.error)])
	check(t.core.get_at(CraftRules.PATH, null) == null, "bad_slot wrote nothing")


# AC-13.3: an unmet album id, a forged id and a non-string are bad_album —
# and the shelf keeps whatever it already showed.
func test_bad_album_keeps_the_old_item() -> void:
	var t := _make()
	t.svc.request_now("base_display", {"slot": 1, "album_id": SEEN_ID})
	for bad in [{"slot": 1, "album_id": "ca_chep"}, # a real album.json item, never met
			{"slot": 1, "album_id": "khong_co_mon_nay"}, # forged
			{"slot": 1, "album_id": 99}, # not even a string
			{"slot": 1}]: # missing id
		var r: Dictionary = t.svc.request_now("base_display", bad)
		check(not r.ok and str(r.error) == "bad_album", "%s is bad_album (got %s)" % [str(bad.get("album_id", null)), str(r.error)])
	check(str(t.core.get_at(CraftRules.PATH, {}).get("display", {}).get("1", "")) == SEEN_ID, "the shelf kept the old item (AC-13.3)")


# E4: the record a season (or anything) wiped reads as unmet — the old item
# stays, nothing crashes.
func test_e4_wiped_record_keeps_the_old_item() -> void:
	var t := _make()
	t.svc.request_now("base_display", {"slot": 1, "album_id": SEEN_ID})
	t.core.set_at("profile/album/ca/" + SEEN_ID, null) # the record is gone
	var r: Dictionary = t.svc.request_now("base_display", {"slot": 2, "album_id": SEEN_ID})
	check(not r.ok and str(r.error) == "bad_album", "a wiped record is bad_album (got %s)" % str(r.error))
	check(str(t.core.get_at(CraftRules.PATH, {}).get("display", {}).get("1", "")) == SEEN_ID, "E4: the shelf keeps the old item")
	check(t.core.get_at(CraftRules.PATH, {}).get("display", {}).get("2", null) == null, "E4: slot 2 was not written")


# AR2's same: pointing a slot at what it already shows is a refusal, and the
# whole crafts object is byte-identical afterwards.
func test_same_changes_nothing() -> void:
	var t := _make()
	t.svc.request_now("base_display", {"slot": 1, "album_id": SEEN_ID})
	var before: Dictionary = (t.core.get_at(CraftRules.PATH, null) as Dictionary).duplicate()
	var r: Dictionary = t.svc.request_now("base_display", {"slot": 1, "album_id": SEEN_ID})
	check(not r.ok and str(r.error) == "same", "the same pick is 'same' (got %s)" % str(r.error))
	check(str(t.core.get_at(CraftRules.PATH, null)) == str(before), "same wrote nothing at all")


# AC-13.1's service half: below level 3 the shelf is locked — nothing is
# spent, written or revealed about the id.
func test_locked_below_level_3() -> void:
	var t := _make(2)
	var r: Dictionary = t.svc.request_now("base_display", {"slot": 1, "album_id": SEEN_ID})
	check(not r.ok and str(r.error) == "locked", "level 2: the shelf is locked (got %s)" % str(r.error))
	check(t.core.get_at(CraftRules.PATH, null) == null, "locked wrote nothing")


# T-determinism: two identical services shelf identically.
func test_determinism() -> void:
	var a := _make()
	var b := _make()
	var ra: Dictionary = a.svc.request_now("base_display", {"slot": 3, "album_id": SEEN_ID})
	var rb: Dictionary = b.svc.request_now("base_display", {"slot": 3, "album_id": SEEN_ID})
	check(ra.ok == rb.ok and str(ra.events) == str(rb.events), "identical states shelf identically")


# --- US-14: the treasure map's spots (data + the unopened filter) -------------

# AC-14.2/14.3: base.json carries exactly 3 spots (problems() enforces), the
# filter hides a chest the state opened — entirely — and can never return
# more pins than the table holds.
func test_treasure_spots_data_and_filter() -> void:
	var probs: Array = DataStore.problems()
	check(probs.is_empty(), "base.json with treasure_spots has no data problems (got %s)" % str(probs))
	var spots: Array = BaseRules.treasure_spots()
	check(spots.size() == 3, "base.json carries exactly 3 treasure spots (AC-14.3)")
	check(BaseRules.unopened_spots(spots, []).size() == 3, "nothing opened: all 3 pins")
	check(BaseRules.unopened_spots(spots, [true, false, false]).size() == 2, "chest 0 opened: its pin is gone")
	for s in BaseRules.unopened_spots(spots, [true, false, false]):
		check(int(s.get("chest", -1)) != 0, "the opened chest's spot never leaks (AC-14.3)")
	check(BaseRules.unopened_spots(spots, [true, true, true]).is_empty(), "all opened: no pins at all")
	check(BaseRules.unopened_spots(spots, [null, null]).size() == 3, "a garbage opened array counts as all closed")
	var ids := {}
	for s in spots:
		ids[s.get("chest")] = true
	check(ids.size() == 3, "each spot marks its own chest")

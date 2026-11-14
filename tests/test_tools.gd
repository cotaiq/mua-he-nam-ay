extends "res://tests/TestCase.gd"

const Tools = preload("res://game/life/Tools.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


func test_available_filters_by_ownership() -> void:
	var inv := Inventory.new()
	check(Tools.available(inv, false) == ["tay_khong"], "bare hands only with nothing else")
	check(Tools.available(inv, true) == ["tay_khong", "gay"], "stick adds gay")
	inv.add("can_cau", 1)
	inv.add("binh_tuoi", 1)
	check(Tools.available(inv, true) == ["tay_khong", "gay", "can_cau", "binh_tuoi"], "bag tools filtered by ownership")
	check(Tools.available(null, false) == ["tay_khong"], "null inventory is safe")


func test_next_wraps_and_skips_missing_tools() -> void:
	var available := ["tay_khong", "cuoc"]
	check(Tools.next("tay_khong", available) == "cuoc", "skips gay/can_cau/cung, not owned")
	check(Tools.next("cuoc", available) == "tay_khong", "wraps back to the start")
	check(Tools.next("tay_khong", ["tay_khong"]) == "tay_khong", "nothing else available: stays put")
	check(Tools.next("khong_co", ["tay_khong", "gay"]) == "gay", "unknown current treated as tay_khong, so next is gay")


func test_prev_wraps_and_skips_missing_tools() -> void:
	var available := ["tay_khong", "cuoc"]
	check(Tools.prev("tay_khong", available) == "cuoc", "wraps to the end")
	check(Tools.prev("cuoc", available) == "tay_khong", "steps back to tay_khong")


func test_name_of() -> void:
	check(Tools.name_of("can_cau") == "Cần câu", "known id")
	check(Tools.name_of("khong_co") == "khong_co", "unknown id falls back to the id itself")


# Fix round 1: a tool sold/dropped/consumed out of the bag while equipped
# must fall back to tay_khong — SceneRebuilder calls Tools.validate() to
# decide this, both reactively (inventory.changed) and on save load.
func test_validate_falls_back_when_no_longer_owned() -> void:
	check(Tools.validate("cuoc", ["tay_khong", "cuoc"]) == "cuoc", "still owned: unchanged")
	check(Tools.validate("cuoc", ["tay_khong", "gay"]) == "tay_khong", "sold/dropped: falls back to tay_khong")
	check(Tools.validate("gay", ["tay_khong"]) == "tay_khong", "stick no longer held also falls back")
	check(Tools.validate("tay_khong", ["tay_khong"]) == "tay_khong", "already bare-handed: unchanged")


# The dedicated stow key (X): put the held tool away instantly, remember it,
# and bring it straight back on the next press — separate from the tool_next/
# tool_prev 1/2 cycle (SceneRebuilder._toggle_stow(), grip/carry fix wave).
func test_toggle_stow_puts_tool_away_and_back() -> void:
	var available := ["tay_khong", "can_cau"]
	var r := Tools.toggle_stow("can_cau", "", available)
	check(r.equipped == "tay_khong" and r.stowed == "can_cau", "stows the rod, remembers it")
	r = Tools.toggle_stow(r.equipped, r.stowed, available)
	check(r.equipped == "can_cau" and r.stowed == "", "second press brings it back, clears the memory")


func test_toggle_stow_noop_when_nothing_to_do() -> void:
	var r := Tools.toggle_stow("tay_khong", "", ["tay_khong"])
	check(r.equipped == "tay_khong" and r.stowed == "", "already bare-handed, nothing remembered: no-op")


func test_toggle_stow_skips_a_remembered_tool_no_longer_owned() -> void:
	# the rod was sold/dropped while stowed: pressing X again must not try to
	# re-equip something Tools.available() no longer lists
	var r := Tools.toggle_stow("tay_khong", "can_cau", ["tay_khong"])
	check(r.equipped == "tay_khong" and r.stowed == "can_cau", "stays bare-handed; the memory is left alone, not lost")


func test_toggle_stow_restows_a_different_tool() -> void:
	var available := ["tay_khong", "can_cau", "cuoc"]
	var r := Tools.toggle_stow("cuoc", "can_cau", available)
	check(r.equipped == "tay_khong" and r.stowed == "cuoc", "stowing a new tool overwrites the old memory")

extends "res://tests/TestCase.gd"

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const ChestActions = preload("res://game/core/actions/ChestActions.gd")
const PuzzleRules = preload("res://game/core/PuzzleRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const Items = preload("res://game/life/shops/Items.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")

const SEED := 4242
var fake_time := 1000000


func _svc(with_inv := true):
	var inv = Inventory.new() if with_inv else null
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.state.set_at("profile/seed", SEED)
	s.today = func() -> int: return 7
	s.now = func() -> int: return fake_time
	ChestActions.register(s)
	return s


# The private answer of a generated puzzle (the tests read it the way the
# server would: by generating it again from the same seed parts).
func _answer(p: Dictionary):
	for k in ["_solution", "_targets", "_sequence"]:
		if p.has(k):
			return p[k]
	return null


func _puzzle_for(id: String, attempt: int) -> Dictionary:
	var def: Dictionary = DataStore.table("chests").chests[id]
	return PuzzleRules.generate(str(def.puzzle), str(def.tier), [SEED, id, attempt])


# Puts a key straight into the bag (chia_van_nang belongs to plan 4b M5's
# Items.gd entry; slots_data does not care whether the item table has it yet).
func _give_key(s, n := 1) -> void:
	s.inventory.slots_data.append({"id": "chia_van_nang", "n": n})


func _toasts(events: Array) -> Array:
	var out: Array = []
	for e in events:
		if str(e.get("type", "")) == "toast":
			out.append(str(e.text))
	return out


func test_data_files() -> void:
	DataStore.clear_cache()
	var c := DataStore.table("chests")
	check(int(c.lock_seconds) == 60 and c.chests.size() == 5, "chests.json: 60 s lock, 5 chests")
	check(str(c.chests.c5.tier) == "hiem" and str(c.chests.c1.puzzle) == "chuong_da", "chests.json rows")
	var pg: Dictionary = DataStore.table("pages").pages
	check(int(pg.dinh_than.need) == 3 and str(pg.dinh_than.unlock) == "skill_dinh_than", "pages.json dinh_than")
	check(int(pg.quat_ba_tieu.need) == 1, "pages.json quat_ba_tieu")


func test_puzzle_same_twice_and_stripped() -> void:
	var s = _svc()
	var a: Dictionary = s.request_now("chest_puzzle", {"id": "c2"})
	var b: Dictionary = s.request_now("chest_puzzle", {"id": "c2"})
	check(a.ok and b.ok and a.puzzle == b.puzzle, "same puzzle twice")
	check(a.events.is_empty(), "no events")
	for k in a.puzzle:
		check(not str(k).begins_with("_"), "private key %s stripped" % k)
	check(str(a.puzzle.kind) == "khoa_so" and str(a.puzzle.tier) == "tot", "kind and tier of c2")
	var full := _puzzle_for("c2", 0)
	check(a.puzzle.size() < full.size(), "the private keys were there to strip")
	for k in a.puzzle:
		check(a.puzzle[k] == full[k], "public part equals the generated puzzle (%s)" % k)
	check(s.request_now("chest_puzzle", {"id": "c1"}).puzzle != a.puzzle, "another chest, another puzzle")


func test_bad_chest() -> void:
	var s = _svc()
	for bad in ["", "nope", "c9", "c1/x", null, 3, ["c1"]]:
		check(s.request_now("chest_puzzle", {"id": bad}).error == "bad_chest", "puzzle bad id %s" % str(bad))
		check(s.request_now("chest_try", {"id": bad, "answer": []}).error == "bad_chest", "try bad id %s" % str(bad))
		check(s.request_now("chest_key", {"id": bad}).error == "bad_chest", "key bad id %s" % str(bad))
	check(s.request_now("chest_puzzle", {}).error == "bad_chest", "no id")


func test_right_answer_opens_once() -> void:
	var s = _svc()
	var ans = _answer(_puzzle_for("c1", 0))
	var r: Dictionary = s.request_now("chest_try", {"id": "c1", "answer": ans})
	check(r.ok, "opened (%s)" % r.error)
	var st: Dictionary = s.state.get_at("profile/flags/chests/c1", {})
	check(bool(st.get("opened")) and int(st.get("attempt", -1)) == 0 and int(st.get("locked_until", -1)) == 0, "state opened %s" % str(st))
	check(int(s.state.get_at("profile/pity/cave_chest_rolls", 0)) == 1, "one loot roll")
	var got_loot := false
	for e in r.events:
		if e.type == "grant":
			got_loot = true
	check(got_loot, "loot granted")
	check(not _toasts(r.events).is_empty(), "toasts")
	var again: Dictionary = s.request_now("chest_try", {"id": "c1", "answer": ans})
	check(not again.ok and again.error == "opened", "second try: opened")
	check(s.request_now("chest_puzzle", {"id": "c1"}).error == "opened", "puzzle of an open chest: opened")
	check(int(s.state.get_at("profile/pity/cave_chest_rolls", 0)) == 1, "no second roll")


func test_all_five_chests_open_with_their_own_puzzle() -> void:
	var s = _svc()
	for id in ["c1", "c2", "c3", "c4", "c5"]:
		var r: Dictionary = s.request_now("chest_try", {"id": id, "answer": _answer(_puzzle_for(id, 0))})
		check(r.ok, "%s opens (%s)" % [id, r.error])


func test_loot_uses_the_chest_tier() -> void:
	var tiers: Dictionary = DataStore.table("loot_tables").tables.cave_chest.tiers
	var s = _svc()
	var r: Dictionary = s.request_now("chest_try", {"id": "c1", "answer": _answer(_puzzle_for("c1", 0))})
	var mats := {}
	var xu := 0
	for e in r.events:
		if e.type == "grant" and e.kind == "material":
			mats[e.id] = int(e.n)
		if e.type == "grant" and e.kind == "xu":
			xu = int(e.n)
	# W1.11: sat_vun joined da_mau in the thuong table (R1-ALBUM-DIARY-SPEC
	# §1.10) — a thuong chest still gives only thuong things, never a page or
	# ngoc_hang.
	check(mats.has("da_mau") and mats.has("sat_vun") and mats.size() == 2, "thuong chest gives da_mau + sat_vun only (%s)" % str(mats))
	check(xu >= int(tiers.thuong[0].min) and xu <= int(tiers.thuong[0].max), "thuong xu %d" % xu)
	var s5 = _svc()
	var r5: Dictionary = s5.request_now("chest_try", {"id": "c5", "answer": _answer(_puzzle_for("c5", 0))})
	var page := 0
	for e in r5.events:
		if e.type == "grant" and e.kind == "page" and e.id == "dinh_than":
			page += int(e.n)
	# the chest's guaranteed page, plus the roll's own when the roll gave one
	check(page >= 1 and int(s5.state.get_at("profile/pages/dinh_than", 0)) == page, "hiem chest gives a dinh_than page")


func test_toast_names() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("chest_try", {"id": "c1", "answer": _answer(_puzzle_for("c1", 0))})
	var t := _toasts(r.events)
	var joined := " | ".join(t)
	check(joined.contains("Đá màu"), "material name in a toast (%s)" % joined)
	check(joined.contains("xu"), "xu in a toast (%s)" % joined)
	check(joined.contains("Nhận: "), "Nhận prefix (%s)" % joined)
	var s2 = _svc()
	var r2: Dictionary = s2.request_now("chest_try", {"id": "c2", "answer": _answer(_puzzle_for("c2", 0))})
	check(" | ".join(_toasts(r2.events)).contains("Kẹo lạc") or " | ".join(_toasts(r2.events)).contains("Dây thừng"), "tot chest: item or material named (%s)" % " | ".join(_toasts(r2.events)))


func test_wrong_locks_and_changes_the_puzzle() -> void:
	var s = _svc()
	var first: Dictionary = s.request_now("chest_puzzle", {"id": "c1"})
	var right = _answer(_puzzle_for("c1", 0))
	var r: Dictionary = s.request_now("chest_try", {"id": "c1", "answer": []})
	check(not r.ok and r.error == "wrong", "wrong (%s)" % r.error)
	var st: Dictionary = s.state.get_at("profile/flags/chests/c1", {})
	check(not bool(st.get("opened", true)) and int(st.get("attempt", -1)) == 1 and int(st.get("locked_until", 0)) == fake_time + 60, "wrong state %s" % str(st))
	check(int(r.get("wait", 0)) == 60, "wrong says how long to wait")
	var p: Dictionary = s.request_now("chest_puzzle", {"id": "c1"})
	check(not p.ok and p.error == "locked" and int(p.wait) > 0 and int(p.wait) <= 60, "locked with a wait (%s)" % str(p))
	fake_time += 20
	check(int(s.request_now("chest_puzzle", {"id": "c1"}).wait) == 40, "wait counts down")
	check(s.request_now("chest_try", {"id": "c1", "answer": right}).error == "locked", "cannot try while locked, even with the right answer")
	fake_time += 41
	var later: Dictionary = s.request_now("chest_puzzle", {"id": "c1"})
	check(later.ok and later.puzzle != first.puzzle, "a new puzzle after the lock")
	check(later.puzzle == (func() -> Dictionary:
		var d := _puzzle_for("c1", 1)
		for k in d.keys():
			if str(k).begins_with("_"):
				d.erase(k)
		return d).call(), "attempt 1's puzzle")
	# the old answer no longer opens it
	var old: Dictionary = s.request_now("chest_try", {"id": "c1", "answer": right})
	check(not old.ok and old.error == "wrong", "the old answer is wrong now")
	check(int(s.state.get_at("profile/flags/chests/c1/attempt")) == 2, "attempt 2")
	fake_time += 100
	var r2: Dictionary = s.request_now("chest_try", {"id": "c1", "answer": _answer(_puzzle_for("c1", 2))})
	check(r2.ok, "attempt 2's answer opens (%s)" % r2.error)
	check(bool(s.state.get_at("profile/flags/chests/c1/opened")) and int(s.state.get_at("profile/flags/chests/c1/attempt")) == 2, "opened at attempt 2")


func test_wrong_answer_shapes_do_not_crash() -> void:
	var s = _svc()
	for c in ["c1", "c2", "c3", "c4", "c5"]:
		for junk in [null, "abc", 5, {}, [null], [[]], "1234"]:
			var r: Dictionary = s.request_now("chest_try", {"id": c, "answer": junk})
			check(r.error == "wrong" or r.error == "locked", "%s junk %s: %s" % [c, str(junk), r.error])
			fake_time += 100
	check(s.request_now("chest_try", {"id": "c1"}).error in ["wrong", "locked"], "no answer at all")


func test_forged_params_are_ignored() -> void:
	var s = _svc()
	var full := _puzzle_for("c2", 0)
	var r: Dictionary = s.request_now("chest_try", {"id": "c2", "answer": [0, 0, 0, 0], "solution": full._solution, "_solution": full._solution,
		"opened": true, "attempt": 99, "tier": "huyen_thoai", "puzzle": full, "locked_until": 0})
	check(not r.ok and r.error == "wrong", "forged solution ignored (%s)" % r.error)
	var st: Dictionary = s.state.get_at("profile/flags/chests/c2", {})
	check(int(st.attempt) == 1 and not bool(st.opened), "state moved by one attempt only")
	var s2 = _svc()
	# a forged "opened" in params does not stop a real open
	check(s2.request_now("chest_try", {"id": "c1", "answer": _answer(_puzzle_for("c1", 0)), "opened": true, "attempt": 5}).ok, "real answer still opens")
	check(int(s2.state.get_at("profile/flags/chests/c1/attempt")) == 0, "attempt from state, not params")


func test_state_written_by_a_hostile_client_is_not_possible_but_bad_state_is_survived() -> void:
	var s = _svc()
	s.state.set_at("profile/flags/chests/c1", "garbage")
	var r: Dictionary = s.request_now("chest_puzzle", {"id": "c1"})
	check(r.ok, "a non-dictionary chest state counts as fresh")
	s.state.set_at("profile/flags/chests/c1", {"attempt": "x", "locked_until": "y"})
	check(s.request_now("chest_puzzle", {"id": "c1"}).ok, "junk fields count as 0")


func test_key_on_a_high_tier_chest() -> void:
	var s = _svc()
	_give_key(s)
	var r: Dictionary = s.request_now("chest_key", {"id": "c5"})
	check(not r.ok and r.error == "key_too_weak", "hiem chest: key_too_weak (%s)" % r.error)
	check(s.inventory.count("chia_van_nang") == 1, "key kept")
	check(s.state.get_at("profile/flags/chests/c5", null) == null, "chest untouched")


func test_key_needs_a_key() -> void:
	var s = _svc()
	check(s.request_now("chest_key", {"id": "c2"}).error == "no_key", "no key in the bag")
	var s2 = _svc(false)
	check(s2.request_now("chest_key", {"id": "c2"}).error == "no_key", "no inventory at all")


# chia_van_nang is added to Items.gd by task M5. Until then the service refuses
# the spend (bad_id), so the full flow is only checked once the item exists;
# the handler's own events are checked either way.
func test_key_opens_a_good_chest() -> void:
	var s = _svc()
	_give_key(s)
	var direct: Dictionary = (s._handlers["chest_key"] as Callable).call(s, {"id": "c2"})
	check(direct.ok, "handler accepts a tot chest (%s)" % direct.get("error", ""))
	var spends: Array = direct.events.filter(func(e): return e.type == "spend")
	check(spends.size() == 1 and spends[0].id == "chia_van_nang" and int(spends[0].n) == 1 and spends[0].kind == "item", "spends one key")
	var puts: Array = direct.events.filter(func(e): return e.type == "set" and e.path == "profile/flags/chests/c2")
	check(puts.size() == 1 and puts[0].value.opened == true, "opens the chest")
	if not Items.has("chia_van_nang"):
		return
	var r: Dictionary = s.request_now("chest_key", {"id": "c2"})
	check(r.ok, "key opens c2 (%s)" % r.error)
	check(s.inventory.count("chia_van_nang") == 0, "key spent")
	check(bool(s.state.get_at("profile/flags/chests/c2/opened")), "chest open")
	check(s.request_now("chest_key", {"id": "c2"}).error in ["opened", "no_key"], "not twice")
	var s1 = _svc()
	_give_key(s1)
	check(s1.request_now("chest_key", {"id": "c1"}).ok, "key opens a thuong chest")
	check(s1.request_now("chest_key", {"id": "c1"}).error == "opened", "second use refused")


func test_key_on_an_open_chest_is_refused_and_kept() -> void:
	var s = _svc()
	s.request_now("chest_try", {"id": "c1", "answer": _answer(_puzzle_for("c1", 0))})
	_give_key(s)
	var r: Dictionary = s.request_now("chest_key", {"id": "c1"})
	check(not r.ok and r.error == "opened", "open chest: opened (%s)" % r.error)
	check(s.inventory.count("chia_van_nang") == 1, "key kept")


func test_pages_count_and_unlock() -> void:
	var s = _svc()
	s.state.set_at("profile/pages/dinh_than", 2)
	var r: Dictionary = s.request_now("chest_try", {"id": "c5", "answer": _answer(_puzzle_for("c5", 0))})
	check(r.ok, "c5 opens")
	check(int(s.state.get_at("profile/pages/dinh_than")) >= 3, "third page")
	check((s.state.get_at("profile/unlocks") as Array).has("skill_dinh_than"), "skill_dinh_than unlocked")
	var t := " | ".join(_toasts(r.events))
	check(t.contains("Nhặt được một trang Định thân pháp (3/3)"), "page toast (%s)" % t)
	check(t.contains("Lĩnh hội Định thân pháp!"), "unlock toast (%s)" % t)
	var unlocks: Array = r.events.filter(func(e): return e.type == "unlock" and e.id == "skill_dinh_than")
	check(unlocks.size() == 1, "the unlock comes once even when the roll and the chest both give a page")


func test_pages_below_need_do_not_unlock() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("chest_try", {"id": "c5", "answer": _answer(_puzzle_for("c5", 0))})
	var t := " | ".join(_toasts(r.events))
	check(t.contains("Nhặt được một trang Định thân pháp (1/3)"), "1/3 toast (%s)" % t)
	check(not (s.state.get_at("profile/unlocks") as Array).has("skill_dinh_than"), "not yet")
	check(not t.contains("Lĩnh hội Định thân pháp"), "no unlock toast for the skill")


# ---- plan 4b final fix C1: the techniques can be earned on floor 1

func _open_chests(s, seed_value: int, order: Array) -> Array:
	s.state.set_at("profile/seed", seed_value)
	var all_events: Array = []
	for id in order:
		var def: Dictionary = DataStore.table("chests").chests[id]
		var full := PuzzleRules.generate(str(def.puzzle), str(def.tier), [seed_value, id, 0])
		var r: Dictionary = s.request_now("chest_try", {"id": id, "answer": _answer(full)})
		check(r.ok, "seed %d: %s opens (%s)" % [seed_value, id, r.get("error", "")])
		all_events.append_array(r.get("events", []))
	return all_events


func test_all_five_chests_unlock_both_techniques() -> void:
	for sd in [SEED, 1, 2, 3, 7, 11, 29, 57, 123, 999]:
		var s = _svc()
		var ev := _open_chests(s, sd, ["c1", "c2", "c3", "c4", "c5"])
		check(int(s.state.get_at("profile/pages/dinh_than", 0)) >= 3, "seed %d: 3/3 Định thân pháp pages (%d)" % [sd, int(s.state.get_at("profile/pages/dinh_than", 0))])
		check(int(s.state.get_at("profile/pages/quat_ba_tieu", 0)) >= 1, "seed %d: the fan page" % sd)
		var unlocks: Array = s.state.get_at("profile/unlocks")
		check(unlocks.has("skill_dinh_than") and unlocks.has("weapon_quat_ba_tieu"), "seed %d: both unlocked (%s)" % [sd, str(unlocks)])
		check(s.inventory.count("quat_ba_tieu") == 1, "seed %d: the fan is in the bag" % sd)
		var n_skill := ev.filter(func(e): return e.type == "unlock" and e.id == "skill_dinh_than").size()
		var n_fan := ev.filter(func(e): return e.type == "unlock" and e.id == "weapon_quat_ba_tieu").size()
		check(n_skill == 1 and n_fan == 1, "seed %d: each unlock once (%d, %d)" % [sd, n_skill, n_fan])


func test_the_techniques_do_not_depend_on_the_order_of_opening() -> void:
	for order in [["c5", "c3", "c2", "c4", "c1"], ["c2", "c1", "c5", "c4", "c3"]]:
		var s = _svc()
		_open_chests(s, SEED, order)
		var unlocks: Array = s.state.get_at("profile/unlocks")
		check(unlocks.has("skill_dinh_than") and unlocks.has("weapon_quat_ba_tieu"), "%s: both unlocked" % str(order))
		check(s.inventory.count("quat_ba_tieu") == 1, "%s: one fan" % str(order))


func test_a_chest_gives_its_pages_once() -> void:
	var s = _svc()
	_open_chests(s, SEED, ["c2"])
	check(int(s.state.get_at("profile/pages/dinh_than", 0)) == 1, "c2 gives one page")
	var again: Dictionary = s.request_now("chest_try", {"id": "c2", "answer": _answer(_puzzle_for("c2", 0))})
	check(not again.ok and again.error == "opened", "no second open")
	check(int(s.state.get_at("profile/pages/dinh_than", 0)) == 1, "still one page")
	_give_key(s)
	check(s.request_now("chest_key", {"id": "c2"}).error == "opened", "the key does not pay it twice either")
	var s2 = _svc()
	_give_key(s2)
	check(s2.request_now("chest_key", {"id": "c3"}).ok, "the key opens c3")
	check(int(s2.state.get_at("profile/pages/dinh_than", 0)) == 1, "a key-opened chest gives its page too")


# ---- plan 4b final fix I3: the fan is given back through the service

func test_a_lost_fan_is_given_back() -> void:
	var s = _svc()
	check(s.request_now("technique_items", {}).ok, "nothing to give back at the start")
	check(s.inventory.count("quat_ba_tieu") == 0, "no fan without the unlock")
	s.state.data["profile"]["unlocks"].append("weapon_quat_ba_tieu")
	s.state.data["profile"]["unlocks"].append("skill_dinh_than")
	var r: Dictionary = s.request_now("technique_items", {})
	check(r.ok and s.inventory.count("quat_ba_tieu") == 1, "unlocked and missing: the fan is back")
	check(s.request_now("technique_items", {}).ok and s.inventory.count("quat_ba_tieu") == 1, "and not given twice")
	# a fan waiting in the mailbox counts as kept
	var s2 = _svc()
	s2.state.data["profile"]["unlocks"].append("weapon_quat_ba_tieu")
	s2.state.set_at("profile/mailbox/quat_ba_tieu", 1)
	s2.request_now("technique_items", {})
	check(s2.inventory.count("quat_ba_tieu") == 0, "the mailbox already holds it")
	# no inventory: nothing happens, no error
	var s3 = _svc(false)
	s3.state.data["profile"]["unlocks"].append("weapon_quat_ba_tieu")
	check(s3.request_now("technique_items", {}).ok, "no bag, no problem")


func test_the_fan_cannot_be_dropped() -> void:
	check(Items.keeps("quat_ba_tieu"), "the fan is kept")
	check(not Items.keeps("chia_van_nang") and not Items.keeps("nope"), "others can be dropped")
	check(not bool(Items.DATA.quat_ba_tieu.get("sellable", true)), "and cannot be sold")


func test_pity_still_raises_the_tier() -> void:
	var s = _svc()
	s.state.set_at("profile/pity/cave_chest", 8)
	var r: Dictionary = s.request_now("chest_try", {"id": "c1", "answer": _answer(_puzzle_for("c1", 0))})
	check(r.ok, "opens")
	var got_hiem_loot := false
	for e in r.events:
		if e.type == "grant" and (e.kind == "page" or e.id == "ngoc_hang"):
			got_hiem_loot = true
	check(got_hiem_loot, "pity lifted a thuong chest to hiem loot")
	check(int(s.state.get_at("profile/pity/cave_chest", -1)) == 0, "pity reset")


func test_request_validates_our_events() -> void:
	# every event a chest returns passes the service's own checks (no bad_id, bad_path)
	var s = _svc()
	for id in ["c1", "c2", "c3", "c4", "c5"]:
		var r: Dictionary = s.request_now("chest_try", {"id": id, "answer": _answer(_puzzle_for(id, 0))})
		check(r.ok, "%s ok" % id)
	var s2 = _svc()
	var w: Dictionary = s2.request_now("chest_try", {"id": "c3", "answer": []})
	check(w.error == "wrong", "wrong keeps its own error and not bad_path (%s)" % w.error)

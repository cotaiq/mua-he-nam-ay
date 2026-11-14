extends "res://tests/TestCase.gd"

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const HomeActions = preload("res://game/core/actions/HomeActions.gd")
const TreasureActions = preload("res://game/core/actions/TreasureActions.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


func _svc():
	var inv = Inventory.new()
	inv.coins = 0
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 3
	HomeActions.register(s)
	TreasureActions.register(s)
	return s


func test_pocket_money_once_per_day() -> void:
	var s = _svc()
	check((await s.request("pocket_money")).ok and s.inventory.coins == 10, "10 xu")
	check((await s.request("pocket_money")).error == "already_today", "once")
	s.today = func() -> int: return 4
	check((await s.request("pocket_money")).ok and s.inventory.coins == 20, "next day")


func test_mailbox_claim() -> void:
	var s = _svc()
	s.state.set_at("profile/mailbox/ca_chep", 15)
	s.inventory.max_slots = 1
	var r: Dictionary = await s.request("mailbox_claim")
	check(r.ok and s.inventory.count("ca_chep") == 10, "fills the bag")
	check(int(s.state.get_at("profile/mailbox/ca_chep")) == 5, "rest stays")
	s.state.set_at("profile/mailbox/ca_chep", 0)
	check((await s.request("mailbox_claim")).error == "empty", "nothing waiting")


func test_mailbox_two_ids_lose_nothing() -> void:
	var s = _svc()
	s.state.set_at("profile/mailbox/ca_chep", 15)
	s.state.set_at("profile/mailbox/ca_loc", 15)
	s.inventory.max_slots = 1
	var r: Dictionary = await s.request("mailbox_claim")
	check(r.ok, "claimed")
	var chep: int = s.inventory.count("ca_chep") + int(s.state.get_at("profile/mailbox/ca_chep"))
	var loc: int = s.inventory.count("ca_loc") + int(s.state.get_at("profile/mailbox/ca_loc"))
	check(chep == 15 and loc == 15, "bag + mailbox keep every fish (%d, %d)" % [chep, loc])
	check(s.inventory.count("ca_chep") + s.inventory.count("ca_loc") == 10, "one slot is filled")
	s.inventory.max_slots = 4
	check((await s.request("mailbox_claim")).ok, "claimed again with room")
	chep = s.inventory.count("ca_chep") + int(s.state.get_at("profile/mailbox/ca_chep"))
	loc = s.inventory.count("ca_loc") + int(s.state.get_at("profile/mailbox/ca_loc"))
	check(chep == 15 and loc == 15, "still nothing lost (%d, %d)" % [chep, loc])
	check(int(s.state.get_at("profile/mailbox/ca_chep")) == 0 and int(s.state.get_at("profile/mailbox/ca_loc")) == 0, "both mailboxes empty")


func test_treasure() -> void:
	var s = _svc()
	check((await s.request("treasure_open", {"i": 1, "opened": [false, false, false]})).error == "locked", "in order")
	var r: Dictionary = await s.request("treasure_open", {"i": 0, "opened": [false, false, false]})
	check(r.ok and s.inventory.coins == 60, "chest 1 pays 60")
	var custom: Array = r.events.filter(func(e): return e.type == "treasure_opened")
	check(custom.size() == 1 and int(custom[0].i) == 0, "tells the scene")
	check((await s.request("treasure_open", {"i": 0, "opened": [true, false, false]})).error == "locked", "no double pay")


func test_treasure_uses_up_the_fragment() -> void:
	var s = _svc()
	s.inventory.add("manh_ban_do", 1)
	var r: Dictionary = await s.request("treasure_open", {"i": 0, "opened": [false, false, false]})
	check(r.ok and s.inventory.count("manh_ban_do") == 1, "the used fragment is swapped for the next one")


func test_forged_opened_param_cannot_reopen_a_chest() -> void:
	var s = _svc()
	check((await s.request("treasure_open", {"i": 0})).ok and s.inventory.coins == 60, "chest 1 through the service")
	var r: Dictionary = await s.request("treasure_open", {"i": 0, "opened": [false, false, false]})
	check(not r.ok and r.error == "locked", "a forged fresh opened array does not unlock it (%s)" % str(r.get("error")))
	check(s.inventory.coins == 60, "no second payout")
	# and a forged "opened" cannot skip the chain either
	var s2 = _svc()
	check((await s2.request("treasure_open", {"i": 1, "opened": [true, false, false]})).error == "locked", "chest 2 stays locked without chest 1")


func test_opened_state_lives_in_core() -> void:
	var s = _svc()
	check(s.state.get_at("profile/flags/treasure_opened", null) == null, "nothing before the first open")
	await s.request("treasure_open", {"i": 0})
	check(s.state.get_at("profile/flags/treasure_opened") == [true, false, false], "chest 1 recorded (%s)" % str(s.state.get_at("profile/flags/treasure_opened")))
	await s.request("treasure_open", {"i": 1})
	check(s.state.get_at("profile/flags/treasure_opened") == [true, true, false], "chest 2 recorded")
	# a wrong type in the state counts as all closed
	var s2 = _svc()
	s2.state.set_at("profile/flags/treasure_opened", "junk")
	check((await s2.request("treasure_open", {"i": 0})).ok, "junk state: opens chest 1")


func test_bad_chest_index() -> void:
	var s = _svc()
	for bad in ["0", 1.5, 3, -1, null, [0]]:
		var r: Dictionary = await s.request("treasure_open", {"i": bad})
		check(not r.ok and r.error == "bad_chest", "index %s -> bad_chest (%s)" % [str(bad), str(r.get("error"))])
	check((await s.request("treasure_open", {})).error == "bad_chest", "missing index")
	check(s.inventory.coins == 0, "nothing paid")


func test_mailbox_put_precedes_the_grant() -> void:
	var s = _svc()
	s.state.set_at("profile/mailbox/ca_chep", 5)
	var order := [""]
	s.events_emitted.connect(func(evs: Array) -> void:
		for e in evs:
			if e.type == "set" or e.type == "grant":
				order[0] += str(e.type) + ",")
	await s.request("mailbox_claim")
	check(order[0] == "set,grant,", "put first, then grant (%s)" % order[0])

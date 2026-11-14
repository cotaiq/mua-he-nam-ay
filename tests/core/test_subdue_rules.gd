extends "res://tests/TestCase.gd"

const SubdueRules = preload("res://game/core/SubdueRules.gd")
const CombatActions = preload("res://game/core/actions/CombatActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


func _svc(coins := 100):
	var inv = Inventory.new()
	inv.coins = coins
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 1
	CombatActions.register(s)
	return s


func test_outcomes() -> void:
	check(SubdueRules.outcome("thief") == "arrest", "thief arrested")
	check(SubdueRules.outcome("dog") == "scare" and SubdueRules.outcome("wolf_alpha") == "scare", "animals scared")
	check(SubdueRules.outcome("crab") == "catch" and SubdueRules.outcome("wisp") == "release", "crab caught, wisp released")
	check(SubdueRules.outcome("ghost") == "unmask" and SubdueRules.outcome("ghost_crook") == "arrest", "ghost unmasked")


func test_faint_drop() -> void:
	check(SubdueRules.faint_drop(0) == 0, "nothing to drop")
	check(SubdueRules.faint_drop(3) == 3, "all of a tiny purse")
	check(SubdueRules.faint_drop(100) == 10, "10 %")
	check(SubdueRules.faint_drop(1000) == 30, "at most 30")
	check(SubdueRules.faint_drop(20) == 5, "at least 5")


func test_words() -> void:
	check(SubdueRules.word({"stick": true}, 3) in ["BỤP!", "BỐP!", "CHÁT!"], "stick word")
	check(SubdueRules.word({"energy": true}, 3) in ["ÙM!", "XOẸT!"], "energy word")
	check(SubdueRules.word({"stick": true}, 3) == SubdueRules.word({"stick": true}, 3), "seeded")


func test_arrest_reward_and_cap() -> void:
	var s = _svc(0)
	var r: Dictionary = await s.request("arrest_reward", {"type": "thief", "stolen": 12})
	check(r.ok and s.inventory.coins == 25 + 12, "bounty + the stolen coins back")
	for i in 4:
		await s.request("arrest_reward", {"type": "thief", "stolen": 0})
	var before: int = s.inventory.coins
	await s.request("arrest_reward", {"type": "thief", "stolen": 7})
	check(s.inventory.coins - before == 7, "6th of the day: only the stolen coins")
	check((await s.request("arrest_reward", {"type": "khong_co", "stolen": 0})).error == "bad_type", "unknown type")


func test_pouch() -> void:
	var s = _svc(100)
	var r: Dictionary = await s.request("faint_drop", {"pos": [1.0, 2.0, 3.0]})
	check(r.ok and s.inventory.coins == 90, "10 dropped")
	var pouch = s.state.get_at("profile/flags/pouch")
	check(int(pouch.n) == 10, "pouch remembered")
	check((await s.request("pouch_pickup")).ok and s.inventory.coins == 100, "picked up again")
	check((await s.request("pouch_pickup")).error == "no_pouch", "only once")


func test_stolen_is_clamped() -> void:
	var s = _svc(0)
	await s.request("arrest_reward", {"type": "thief", "stolen": 1000000})
	check(s.inventory.coins == 25 + 30, "a thief can give back at most 30")
	var s2 = _svc(0)
	await s2.request("arrest_reward", {"type": "ghost_crook", "stolen": 500})
	check(s2.inventory.coins == 30, "ghost_crook steals nothing, only the bounty")


func test_two_faints_keep_both_pouches() -> void:
	var s = _svc(100)
	await s.request("faint_drop", {"pos": [1.0, 2.0, 3.0]})
	await s.request("faint_drop", {"pos": [4.0, 5.0, 6.0]})
	var pouch = s.state.get_at("profile/flags/pouch")
	check(int(pouch.n) == 19 and pouch.pos == [4.0, 5.0, 6.0], "10 + 9 lie at the new spot")
	check((await s.request("pouch_pickup")).ok and s.inventory.coins == 100, "both amounts come back")


func test_bad_pouch_position() -> void:
	var s = _svc(100)
	await s.request("faint_drop", {"pos": "x"})
	check(s.state.get_at("profile/flags/pouch").pos == [0.0, 0.0, 0.0], "bad pos becomes the origin")

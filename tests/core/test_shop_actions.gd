extends "res://tests/TestCase.gd"

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const ShopActions = preload("res://game/core/actions/ShopActions.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const Shops = preload("res://game/life/shops/Shops.gd")


func _svc(coins := 500):
	var inv = Inventory.new()
	inv.coins = coins
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 7
	ShopActions.register(s)
	return s


func test_buy() -> void:
	var s = _svc()
	var price := PriceRules.buy("moi_giun", 7)
	var r: Dictionary = await s.request("shop_buy", {"shop": "tap_hoa", "id": "moi_giun", "n": 3, "discount": 1.0})
	check(r.ok, "bought")
	check(s.inventory.count("moi_giun") == 3 and s.inventory.coins == 500 - price * 3, "paid %d" % (price * 3))


func test_buy_refusals() -> void:
	var s = _svc(0)
	check((await s.request("shop_buy", {"shop": "tap_hoa", "id": "cung", "n": 1})).error == "cannot_afford", "no money")
	var s2 = _svc()
	check((await s2.request("shop_buy", {"shop": "tap_hoa", "id": "lua", "n": 1})).error == "not_sold_here", "not in sells")
	check((await s2.request("shop_buy", {"shop": "nope", "id": "lua", "n": 1})).error == "no_shop", "unknown shop")
	check((await s2.request("shop_buy", {"shop": "tap_hoa", "id": "moi_giun", "n": 0})).error == "bad_qty", "zero qty")
	s2.inventory.add("can_cau", 1)
	check((await s2.request("shop_buy", {"shop": "tap_hoa", "id": "can_cau", "n": 1})).error == "owned", "tool owned")
	var s3 = _svc()
	s3.inventory.max_slots = 0
	check((await s3.request("shop_buy", {"shop": "tap_hoa", "id": "moi_giun", "n": 1})).error == "bag_full", "bag full")
	check(s3.inventory.coins == 500, "nothing paid")


func test_sell_saturates_through_the_day() -> void:
	var s = _svc(0)
	s.inventory.add("ca_chep", 5)
	var r1: Dictionary = await s.request("shop_sell", {"shop": "tap_hoa", "id": "ca_chep", "n": 2})
	check(r1.ok and s.inventory.coins == PriceRules.sell_total("ca_chep", 7, 0, 2), "first two")
	var before: int = s.inventory.coins
	await s.request("shop_sell", {"shop": "tap_hoa", "id": "ca_chep", "n": 1})
	check(s.inventory.coins - before == PriceRules.sell_unit("ca_chep", 7, 2), "third at the lower price")
	s.today = func() -> int: return 8
	before = s.inventory.coins
	await s.request("shop_sell", {"shop": "tap_hoa", "id": "ca_chep", "n": 1})
	check(s.inventory.coins - before == PriceRules.sell_unit("ca_chep", 8, 0), "new day resets")


func test_sell_refusals() -> void:
	var s = _svc()
	s.inventory.add("lua", 2)
	check((await s.request("shop_sell", {"shop": "tap_hoa", "id": "lua", "n": 1})).error == "not_bought_here", "tap hoa does not buy rice")
	check((await s.request("shop_sell", {"shop": "nong_san", "id": "lua", "n": 3})).error == "not_enough", "only 2 held")


func test_discount_floor_never_beats_the_sell_price() -> void:
	# a shop that both sells and buys an item must not pay out more than it charges
	for def in Shops.DEFS + Shops.WORLD:
		for id in def.sells:
			if not Shops.buys_item(def, id):
				continue
			for d in 30:
				var buy := PriceRules.buy(id, d, 0.9)
				var sell := PriceRules.sell_unit(id, d, 0)
				check(buy >= sell, "%s/%s day %d: buy at the floor %d >= sell %d" % [def.id, id, d, buy, sell])


func test_forged_discount_is_clamped_to_the_floor() -> void:
	var s = _svc()
	var r: Dictionary = await s.request("shop_buy", {"shop": "tap_hoa", "id": "can_cau", "n": 1, "discount": 0.1})
	check(r.ok, "bought")
	check(s.inventory.coins == 500 - PriceRules.buy("can_cau", 7, 0.9), "charged the 0.9 price (paid %d)" % (500 - s.inventory.coins))
	var s2 = _svc()
	await s2.request("shop_buy", {"shop": "tap_hoa", "id": "can_cau", "n": 1, "discount": 5.0})
	check(s2.inventory.coins == 500 - PriceRules.buy("can_cau", 7, 1.0), "a discount above 1 pays full price")


func test_a_tool_is_bought_one_at_a_time() -> void:
	var s = _svc()
	var r: Dictionary = await s.request("shop_buy", {"shop": "tap_hoa", "id": "can_cau", "n": 2})
	check(not r.ok and r.error == "bad_qty", "two tools in one request refused (%s)" % str(r.get("error")))
	check(s.inventory.count("can_cau") == 0 and s.inventory.coins == 500, "nothing bought, nothing paid")
	check((await s.request("shop_buy", {"shop": "tap_hoa", "id": "can_cau", "n": 1})).ok, "one is fine")

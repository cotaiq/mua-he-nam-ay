extends "res://tests/TestCase.gd"
# ShopPanel.buy()/sell() trade logic (spec A3), exercised without a scene
# tree — the same two methods the panel's own buttons call.

const ShopPanelScript = preload("res://game/life/shops/ShopPanel.gd")
const Shops = preload("res://game/life/shops/Shops.gd")
const Prices = preload("res://game/life/shops/Prices.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const Clock = preload("res://game/life/GameClock.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const ShopActions = preload("res://game/core/actions/ShopActions.gd")

class FakeGame:
	extends Node
	var audio = null # AudioManager stub: absent by default, like a real Node before AudioManager.setup()
	var inventory
	var clock
	var dragging := true # open() must clear this, like GameHUD.open_menu() does
	var toasts: Array = []
	var core = CoreState.new()
	var service
	func _toast(msg: String, priority: bool = false) -> void:
		toasts.append(msg)


func _make_game() -> FakeGame:
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.clock = Clock.new()
	g.clock.set_mode("free")
	g.clock.free_day = 5
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return 5
	ShopActions.register(g.service)
	g.service.events_emitted.connect(func(ev: Array) -> void:
		for e in ev:
			if e.type == "toast":
				g._toast(e.text))
	return g


func test_buy_deducts_coins_and_adds_item() -> void:
	var g := _make_game()
	var panel := ShopPanelScript.new()
	panel.open(g, Shops.DEFS[2]) # Tạp hóa Cô Lan
	check(not g.dragging, "open() clears game.dragging, like GameHUD.open_menu()")
	var price: int = Prices.buy("moi_giun", 5)
	var coins0: int = g.inventory.coins
	check(await panel.buy("moi_giun", 3), "buy succeeds")
	check(g.inventory.count("moi_giun") == 3, "item added")
	check(g.inventory.coins == coins0 - price * 3, "coins deducted at Prices.buy")
	check(not g.toasts.is_empty(), "toast shown on purchase")
	panel.free()
	g.free()


func test_buy_fails_without_enough_coins() -> void:
	var g := _make_game()
	g.inventory.coins = 0
	var panel := ShopPanelScript.new()
	panel.open(g, Shops.DEFS[2])
	check(not await panel.buy("cung", 1), "buy refused: not enough coins")
	check(g.inventory.count("cung") == 0, "nothing added")
	panel.free()
	g.free()


func test_buy_fails_when_bag_full() -> void:
	var g := _make_game()
	g.inventory.max_slots = 1
	g.inventory.add("cuoc", 1) # fills the only slot with an unrelated tool
	var panel := ShopPanelScript.new()
	panel.open(g, Shops.DEFS[2])
	var coins0: int = g.inventory.coins
	check(not await panel.buy("can_cau", 1), "buy refused: bag full")
	check(g.inventory.coins == coins0, "coins untouched on failed buy")
	panel.free()
	g.free()


func test_sell_only_items_the_shop_buys() -> void:
	var g := _make_game()
	g.inventory.add("ca_ro", 4)
	g.inventory.add("lua", 4)
	var panel := ShopPanelScript.new()
	panel.open(g, Shops.DEFS[2]) # Tạp hóa buys fish + feathers, not crops
	check(not await panel.sell("lua", 1), "shop refuses a crop it doesn't buy")
	var price: int = PriceRules.sell_total("ca_ro", 5, 0, 2)
	var coins0: int = g.inventory.coins
	check(await panel.sell("ca_ro", 2), "sells fish it does buy")
	check(g.inventory.count("ca_ro") == 2, "two fish removed")
	check(g.inventory.coins == coins0 + price, "coins credited at PriceRules.sell_total")
	panel.free()
	g.free()


func test_sell_refuses_more_than_held() -> void:
	var g := _make_game()
	g.inventory.add("ca_ro", 1)
	var panel := ShopPanelScript.new()
	panel.open(g, Shops.DEFS[2])
	check(not await panel.sell("ca_ro", 5), "cannot sell more than held")
	check(g.inventory.count("ca_ro") == 1, "held count unchanged")
	panel.free()
	g.free()


func test_buy_rejects_an_id_the_shop_does_not_sell() -> void:
	var g := _make_game()
	g.inventory.coins = 1000
	var panel := ShopPanelScript.new()
	panel.open(g, Shops.DEFS[2]) # Tạp hóa sells tools/ammo, not crops
	check(not await panel.buy("lua", 1), "buy refused: not in this shop's sells list")
	check(g.inventory.count("lua") == 0, "nothing added")
	check(g.inventory.coins == 1000, "coins untouched")
	panel.free()
	g.free()


func test_shops_defs_map_to_positions_in_order() -> void:
	# Sanity check for SceneRebuilder._nearest_shop_index(): DEFS[i] must line
	# up with gameplay.shops[i] (both ordered Nông sản, Quán nước, Tạp hóa).
	check(Shops.DEFS[0].name == "Nông sản quê", "shop 0 is Nông sản quê")
	check(Shops.DEFS[1].name == "Quán nước Bến Lúa", "shop 1 is Quán nước")
	check(Shops.DEFS[2].name == "Tạp hóa Cô Lan", "shop 2 is Tạp hóa")

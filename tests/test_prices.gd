extends "res://tests/TestCase.gd"

const Prices = preload("res://game/life/shops/Prices.gd")
const Shops = preload("res://game/life/shops/Shops.gd")

func test_factor_range_and_determinism() -> void:
	for d in 30:
		var f: float = Prices.daily_factor("ca_chep", d)
		check(f >= 0.9 and f <= 1.1, "factor in range day %d" % d)
		check(is_equal_approx(f, Prices.daily_factor("ca_chep", d)), "deterministic")

func test_buy_sell_ratio() -> void:
	var b: int = Prices.buy("can_cau", 3)
	var s: int = Prices.sell("can_cau", 3)
	check(b >= 40 and b <= 50, "buy near base 45")
	check(abs(s - round(b * 0.6)) <= 1, "sell is 60% of buy")
	check(Prices.buy("moi_giun", 0) >= 1 and Prices.sell("moi_giun", 0) >= 1, "at least 1 xu")
	check(Prices.buy("cung", 5, 0.9) < Prices.buy("cung", 5), "discount lowers price")
	check(Prices.buy("khong_co", 0) == 0 and Prices.sell("khong_co", 0) == 0, "unknown items return 0")

func test_shop_defs() -> void:
	check(Shops.DEFS.size() == 3, "three shops")
	check("hat_lua" in Shops.DEFS[0].sells and Shops.buys_item(Shops.DEFS[0], "lua"), "Nông sản quê")
	check("banh_mi" in Shops.DEFS[1].sells, "Quán nước sells food")
	check("cung" in Shops.DEFS[2].sells and Shops.buys_item(Shops.DEFS[2], "ca_ro") and Shops.buys_item(Shops.DEFS[2], "long_chim"), "Tạp hóa")
	check(not Shops.buys_item(Shops.DEFS[1], "ca_ro"), "Quán nước does not buy fish")

extends "res://tests/TestCase.gd"

const PriceRules = preload("res://game/core/PriceRules.gd")
const Items = preload("res://game/life/shops/Items.gd")


func test_daily_factor_band_and_stable() -> void:
	for d in 30:
		var f := PriceRules.daily_factor("ca_chep", d)
		check(f >= 0.9 and f <= 1.1, "band (day %d: %s)" % [d, f])
		check(f == PriceRules.daily_factor("ca_chep", d), "stable")
	var differs := false
	for d in 10:
		if PriceRules.daily_factor("ca_chep", d) != PriceRules.daily_factor("ca_chep", d + 1):
			differs = true
	check(differs, "changes from day to day")


func test_buy_and_sell_unit() -> void:
	var b := PriceRules.buy("can_cau", 3)
	check(b >= 40 and b <= 50, "buy near 45 (%d)" % b)
	check(PriceRules.buy("cung", 5, 0.9) < PriceRules.buy("cung", 5), "discount")
	var s := PriceRules.sell_unit("ca_chep", 3, 0)
	check(absi(s - int(round(PriceRules.buy("ca_chep", 3) * 0.6))) <= 1, "sell = 60%% of buy (%d)" % s)
	check(PriceRules.buy("khong_co", 1) == 0 and PriceRules.sell_unit("khong_co", 1, 0) == 0, "unknown -> 0")


func test_saturation() -> void:
	var first := PriceRules.sell_unit("ca_chep", 3, 0)
	var fifth := PriceRules.sell_unit("ca_chep", 3, 4)
	check(fifth < first, "falls with each sold")
	var deep := PriceRules.sell_unit("ca_chep", 3, 50)
	check(deep >= int(floor(first * 0.4)) - 1 and deep <= int(ceil(first * 0.4)) + 1, "floor 40%% (%d vs %d)" % [deep, first])
	check(PriceRules.sell_total("ca_chep", 3, 0, 3) == first + PriceRules.sell_unit("ca_chep", 3, 1) + PriceRules.sell_unit("ca_chep", 3, 2), "total = sum of units")
	check(PriceRules.sell_unit("moi_giun", 3, 20) >= 1, "never below 1")


func test_rarity_lookup() -> void:
	check(PriceRules.rarity("linh_chi") == "hiem", "listed")
	check(PriceRules.rarity("ca_ro") == "thuong", "default thuong")


func test_wolf_prices_lowered() -> void:
	check(int(Items.DATA.nanh_soi.price) == 60 and int(Items.DATA.da_soi.price) == 90, "spec §4: wolf items repriced")


func test_rarity_prefers_the_materials_table() -> void:
	check(PriceRules.rarity("ngoc_hang") == "hiem", "ngoc_hang comes from materials.json")
	check(PriceRules.rarity("tre") == "thuong", "tre is thuong in materials.json")
	check(PriceRules.rarity("day_thung") == "tot", "day_thung is tot in materials.json")


func test_cap_reads_the_economy_file() -> void:
	check(PriceRules.cap("bounty", 99) == 5 and PriceRules.cap("pocket", 99) == 1 and PriceRules.cap("board", 99) == 3, "caps from economy.json")
	check(PriceRules.cap("nope", 7) == 7, "fallback for an unknown key")

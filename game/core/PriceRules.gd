extends RefCounted
# game/core/PriceRules.gd: shop prices (spec §4). Buy = base price x a daily
# factor (±daily_band, seeded per item and day, the same on every machine)
# x the clerk discount. Sell = sell_ratio of that, falling saturation_step for
# every unit of the same item already sold today, never under
# saturation_floor of the first unit, never under 1 xu. Numbers live in
# assets/data/economy.json.

const DataStore = preload("res://game/core/DataStore.gd")
const SeededRng = preload("res://game/core/SeededRng.gd")
const Items = preload("res://game/life/shops/Items.gd")


static func cfg() -> Dictionary:
	return DataStore.table("economy")


static func daily_factor(id: String, day: int) -> float:
	var band := float(cfg().get("daily_band", 0.1))
	return 1.0 - band + SeededRng.rng(["price", id, day]).randf() * band * 2.0


static func _base(id: String) -> float:
	return float(Items.DATA[id].price) if Items.has(id) else 0.0


static func buy(id: String, day: int, discount := 1.0) -> int:
	if not Items.has(id):
		return 0
	return maxi(1, int(round(_base(id) * daily_factor(id, day) * discount)))


static func sell_unit(id: String, day: int, sold_before: int) -> int:
	if not Items.has(id):
		return 0
	var c := cfg()
	var first := _base(id) * daily_factor(id, day) * float(c.get("sell_ratio", 0.6))
	var k := maxf(float(c.get("saturation_floor", 0.4)), 1.0 - float(c.get("saturation_step", 0.1)) * float(maxi(sold_before, 0)))
	return maxi(1, int(round(first * k)))


static func sell_total(id: String, day: int, sold_before: int, n: int) -> int:
	var total := 0
	for i in maxi(n, 0):
		total += sell_unit(id, day, sold_before + i)
	return total


# A daily cap from economy.json "caps" (board, pocket, bounty).
static func cap(key: String, fallback: int) -> int:
	return int(cfg().get("caps", {}).get(key, fallback))


# materials.json is the source for a material's rarity; economy.json lists the
# rest (fish, herbs, drops); anything unknown is "thuong".
static func rarity(id: String) -> String:
	var mats: Dictionary = DataStore.table("materials").get("items", {})
	if mats.has(id):
		return str(mats[id].get("rarity", "thuong"))
	return str(cfg().get("rarity", {}).get(id, "thuong"))

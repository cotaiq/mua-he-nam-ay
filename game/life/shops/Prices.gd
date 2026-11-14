extends RefCounted
# Shop prices (spec A3, now game/core/PriceRules.gd): kept for the callers
# that only need today's first-unit prices.

const PriceRules = preload("res://game/core/PriceRules.gd")
const SELL_RATIO := 0.6


static func daily_factor(id: String, day: int) -> float:
	return PriceRules.daily_factor(id, day)


static func buy(id: String, day: int, discount := 1.0) -> int:
	return PriceRules.buy(id, day, discount)


static func sell(id: String, day: int) -> int:
	return PriceRules.sell_unit(id, day, 0)

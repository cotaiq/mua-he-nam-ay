extends RefCounted
# game/core/actions/ShopActions.gd: buying and selling at the village counters
# and the city stalls (spec §4) as GameService handlers. Prices: PriceRules;
# every unit of the same item sold today pays a little less
# (daily/counters/sold_<id>).

const Events = preload("res://game/core/Events.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const Shops = preload("res://game/life/shops/Shops.gd")
const Items = preload("res://game/life/shops/Items.gd")


static func register(service) -> void:
	service.register("shop_buy", _buy)
	service.register("shop_sell", _sell)


static func shop(id: String) -> Dictionary:
	for d in Shops.DEFS + Shops.WORLD:
		if str(d.id) == id:
			return d
	return {}


# Units of this item sold today (flat counter daily/counters/sold_<id>).
static func sold_today(svc, id: String) -> int:
	var daily: Dictionary = svc.state.data["daily"]
	if int(daily.get("day", -1)) != svc.day():
		return 0 # the counters are from an earlier day; the service rolls them on the next request
	return DailyRules.used(daily, "sold_" + id)


static func _fits(inv, id: String, n: int) -> bool:
	if inv == null:
		return true
	var room := 0
	var stack := int(Items.DATA[id].stack)
	for s in inv.slots():
		if s.id == id:
			room += stack - int(s.n)
	room += (int(inv.max_slots) - inv.slots().size()) * stack
	return room >= n


static func _buy(svc, p: Dictionary) -> Dictionary:
	var def := shop(str(p.get("shop", "")))
	var id := str(p.get("id", ""))
	var n := int(p.get("n", 0))
	if def.is_empty():
		return {"ok": false, "error": "no_shop"}
	if n <= 0:
		return {"ok": false, "error": "bad_qty"}
	if not Items.has(id) or not (id in def.sells):
		return {"ok": false, "error": "not_sold_here"}
	if str(Items.DATA[id].kind) == "tool":
		if n > 1:
			return {"ok": false, "error": "bad_qty"} # a tool is bought one at a time
		if svc.inventory != null and svc.inventory.count(id) > 0:
			return {"ok": false, "error": "owned"}
	if not _fits(svc.inventory, id, n):
		return {"ok": false, "error": "bag_full"}
	# the caller's discount is only a claim: never below the floor, so a shop that
	# also buys the item can't be farmed (buy at the floor >= sell)
	var discount := clampf(float(p.get("discount", 1.0)), float(PriceRules.cfg().get("min_discount", 0.9)), 1.0)
	var total := PriceRules.buy(id, svc.day(), discount) * n
	return {"ok": true, "events": [Events.spend("xu", "", total), Events.grant("item", id, n),
		Events.toast("Đã mua %d %s  −%d xu" % [n, Items.name_of(id), total])]}


static func _sell(svc, p: Dictionary) -> Dictionary:
	var def := shop(str(p.get("shop", "")))
	var id := str(p.get("id", ""))
	var n := int(p.get("n", 0))
	if def.is_empty():
		return {"ok": false, "error": "no_shop"}
	if n <= 0:
		return {"ok": false, "error": "bad_qty"}
	if not Shops.buys_item(def, id):
		return {"ok": false, "error": "not_bought_here"}
	if svc.inventory == null or svc.inventory.count(id) < n:
		return {"ok": false, "error": "not_enough"}
	var sold := sold_today(svc, id)
	var total := PriceRules.sell_total(id, svc.day(), sold, n)
	return {"ok": true, "events": [Events.spend("item", id, n), Events.grant("xu", "", total),
		Events.add("daily/counters/sold_" + id, n),
		Events.toast("Đã bán %d %s  +%d xu" % [n, Items.name_of(id), total])]}

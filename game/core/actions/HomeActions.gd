extends RefCounted
# game/core/actions/HomeActions.gd: Mẹ's pocket money (once per 6:00 day,
# spec §4) and the home mailbox (what a full bag sent home).

const Events = preload("res://game/core/Events.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const Items = preload("res://game/life/shops/Items.gd")


static func register(service) -> void:
	service.register("pocket_money", _pocket)
	service.register("mailbox_claim", _mailbox)


static func _pocket(svc, _p: Dictionary) -> Dictionary:
	var c := PriceRules.cfg()
	var cap := PriceRules.cap("pocket", 1)
	if DailyRules.used(svc.state.data["daily"], "pocket") >= cap:
		return {"ok": false, "error": "already_today"}
	return {"ok": true, "events": [Events.grant("xu", "", int(c.get("pocket_money", 10))), Events.add("daily/counters/pocket", 1)]}


static func _mailbox(svc, _p: Dictionary) -> Dictionary:
	var box: Dictionary = svc.state.get_at("profile/mailbox", {})
	var events: Array = []
	var inv = svc.inventory
	# free slots still unclaimed by an earlier id of this same claim
	var free: int = (int(inv.max_slots) - inv.slots().size()) if inv != null else 0
	for id in box:
		var n := int(box[id])
		if n <= 0 or not Items.has(id) or inv == null:
			continue
		var stack: int = int(Items.DATA[id].stack)
		var partial := 0
		for s in inv.slots():
			if s.id == id:
				partial += stack - int(s.n)
		var from_partial: int = mini(n, partial)
		var new_slots: int = mini(free, ceili(float(n - from_partial) / stack))
		var take: int = from_partial + mini(n - from_partial, new_slots * stack)
		if take > 0:
			free -= ceili(float(take - from_partial) / stack)
			events.append(Events.put("profile/mailbox/" + id, n - take))
			events.append(Events.grant("item", id, take))
	if events.is_empty():
		return {"ok": false, "error": "empty"}
	return {"ok": true, "events": events}

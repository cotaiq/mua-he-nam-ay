extends RefCounted
# game/core/actions/TreasureActions.gd: opening the three treasure chests
# (game/mountain/Treasure.gd) through the GameService. The chain order and the
# loot stay in TreasureRules; the scene animates on the "treasure_opened" event.

const Events = preload("res://game/core/Events.gd")
const TreasureRules = preload("res://game/life/shops/TreasureRules.gd")


static func register(service) -> void:
	service.register("treasure_open", _open)


const STATE_PATH := "profile/flags/treasure_opened"


# Which chests are open, read from the state (never from params); a missing or
# wrong-typed value counts as all closed.
static func opened_from_state(svc) -> Array:
	var v = svc.state.get_at(STATE_PATH, null)
	var out: Array = TreasureRules.fresh()
	if v is Array:
		for k in mini((v as Array).size(), out.size()):
			out[k] = bool(v[k])
	return out


static func _open(svc, p: Dictionary) -> Dictionary:
	var raw = p.get("i", null)
	if not (raw is int) or int(raw) < 0 or int(raw) >= TreasureRules.count():
		return {"ok": false, "error": "bad_chest"}
	var i: int = raw
	var opened := opened_from_state(svc)
	var reward := TreasureRules.open(opened, i) # marks chest i in `opened`
	if reward.is_empty():
		return {"ok": false, "error": "locked"}
	var events: Array = [Events.put(STATE_PATH, opened)]
	# the fragment that led to this chest is used up
	if svc.inventory != null and svc.inventory.has("manh_ban_do"):
		events.append(Events.spend("item", "manh_ban_do", 1))
	events.append(Events.grant("xu", "", int(reward.coins)))
	for id in reward.get("items", {}):
		events.append(Events.grant("item", str(id), int(reward.items[id])))
	events.append(Events.grant("xp", "", 30 + 20 * i, "Tìm thấy rương báu"))
	events.append(Events.custom("treasure_opened", {"i": i, "hint": str(reward.get("hint", "")), "last": bool(reward.get("last", false))}))
	return {"ok": true, "events": events}

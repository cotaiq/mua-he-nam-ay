extends RefCounted
# game/core/actions/CombatActions.gd: service handlers for playful combat:
# arrest_reward (bounty for tying up a thief), faint_drop (coins spilled from
# the pouch when the player faints) and pouch_pickup (getting them back).
# Handlers are pure: they read the state and return events.

const Events = preload("res://game/core/Events.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const SubdueRules = preload("res://game/core/SubdueRules.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const EnemyTypes = preload("res://game/EnemyTypes.gd")

const XP_ARREST := 45
const REPUTATION_ARREST := 2


static func register(service) -> void:
	var script = load("res://game/core/actions/CombatActions.gd")
	for action: String in ["arrest_reward", "faint_drop", "pouch_pickup"]:
		service.register(action, Callable(script, "_" + action))


static func _arrest_reward(svc, params: Dictionary) -> Dictionary:
	var type_id := str(params.get("type", ""))
	if not EnemyTypes.DATA.has(type_id):
		return {"ok": false, "error": "bad_type"}
	# what a pickpocket can have taken is bounded by its own steal range
	var steal_max := int((EnemyTypes.DATA[type_id].get("steal", [0, 0]) as Array)[1])
	var stolen := clampi(int(params.get("stolen", 0)), 0, steal_max)
	var events: Array = []
	var toast: String
	if DailyRules.used(svc.state.data["daily"], "bounty") < PriceRules.cap("bounty", SubdueRules.BOUNTY_CAP):
		var b := SubdueRules.bounty(type_id)
		events.append(Events.grant("xu", "xu", b, "bounty"))
		events.append(Events.add("daily/counters/bounty", 1))
		events.append(Events.add("profile/reputation", REPUTATION_ARREST))
		toast = "Công an thưởng %d xu. Cháu dũng cảm lắm!" % b
	else:
		toast = "Cảm ơn cháu! (Hôm nay chú đã thưởng đủ rồi)"
	if stolen > 0:
		events.append(Events.grant("xu", "xu", stolen, "stolen_back"))
	events.append(Events.grant("xp", "xp", XP_ARREST, "Bắt kẻ gian"))
	events.append(Events.toast(toast))
	return {"ok": true, "events": events}


static func _faint_drop(svc, params: Dictionary) -> Dictionary:
	var coins: int = int(svc.inventory.coins) if svc.inventory != null else int(svc.state.get_at("profile/xu", 0))
	var n := SubdueRules.faint_drop(coins)
	if n <= 0:
		return {"ok": true, "events": []}
	var pos: Array = [0.0, 0.0, 0.0]
	var given = params.get("pos", null)
	if given is Array and given.size() == 3 and (given[0] is float or given[0] is int) and (given[1] is float or given[1] is int) and (given[2] is float or given[2] is int):
		pos = [float(given[0]), float(given[1]), float(given[2])]
	# fainting again before picking the pouch up keeps the coins already lying there
	var old = svc.state.get_at("profile/flags/pouch", {})
	var total: int = n + (maxi(0, int(old.get("n", 0))) if old is Dictionary else 0)
	return {"ok": true, "events": [
		Events.spend("xu", "xu", n),
		Events.put("profile/flags/pouch", {"n": total, "pos": pos}),
	]}


static func _pouch_pickup(svc, _params: Dictionary) -> Dictionary:
	var pouch = svc.state.get_at("profile/flags/pouch", {})
	var n: int = int(pouch.get("n", 0)) if pouch is Dictionary else 0
	if n <= 0:
		return {"ok": false, "error": "no_pouch"}
	return {"ok": true, "events": [
		Events.grant("xu", "xu", n, "pouch"),
		Events.put("profile/flags/pouch", {}),
		Events.toast("Nhặt lại túi xu: +%d xu" % n),
	]}

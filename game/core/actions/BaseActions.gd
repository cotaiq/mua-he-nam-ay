extends RefCounted
# game/core/actions/BaseActions.gd: building the base camp up its 5 levels
# (US-11, R2-G1). base_upgrade takes no params (AR2): the target level is
# always the saved level + 1 and the price is read from base.json through
# BaseRules, so nothing a client could forge (a "level" param, a price) is
# ever believed — E2's level:99 is refused and changes nothing. The handler
# checks affordability itself so the refusal can name what is missing; the
# service's atomic apply does the rest (a refusal writes nothing, AC-11.3).
# State: profile/base = {level, built_day} (AR1), a LocalService WRITABLE_EXACT path.

const Events = preload("res://game/core/Events.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")


static func register(service) -> void:
	service.register("base_upgrade", _upgrade)


# What the cost needs that the player lacks: "xu" and/or material ids, in the
# cost's own order (xu first). Empty when everything is payable.
static func missing_for(svc, cost: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if int(cost.get("xu", 0)) > 0 and not svc.can_afford("xu", "", int(cost.xu)):
		out.append("xu")
	var mats: Dictionary = cost.get("materials", {})
	for id in mats:
		if int(mats[id]) > 0 and not svc.can_afford("material", str(id), int(mats[id])):
			out.append(str(id))
	return out


static func _upgrade(svc, p: Dictionary) -> Dictionary:
	var next := BaseRules.level_of(svc.state.get_at(BaseRules.PATH, null)) + 1
	var cost := BaseRules.cost(next)
	if cost.is_empty():
		return {"ok": false, "error": "max_level"}
	# The command takes no params (AR2: base_upgrade {}). A "level" key is only
	# tolerated when it repeats the state's own next level; anything else —
	# E2's 99, a string, a half — is refused before anything is priced.
	var wanted = p.get("level", null)
	if wanted != null:
		if not (wanted is int or (wanted is float and wanted == floorf(wanted))) or int(wanted) != next:
			return {"ok": false, "error": "bad_level"}
	var missing := missing_for(svc, cost)
	if not missing.is_empty():
		return {"ok": false, "error": "cannot_afford", "missing": missing}
	var events: Array = [Events.spend("xu", "", int(cost.xu))]
	var mats: Dictionary = cost.get("materials", {})
	for id in mats:
		events.append(Events.spend("material", str(id), int(mats[id])))
	events.append(Events.put(BaseRules.PATH, {"level": next, "built_day": svc.day()}))
	events.append(Events.toast("Căn cứ đã lên cấp %d!" % next))
	return {"ok": true, "events": events}

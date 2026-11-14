extends RefCounted
# game/core/actions/PaintballActions.gd: paintball_gear (lend / take back the
# marker) and paintball_result {mode, won, hits} —
# the paintball field reports a finished match. The hits are clamped
# (paintball.json hits_max); a win pays the rewards at most daily_cap times a
# day (daily/counters/paintball) and the record profile/flags/paintball/<mode>
# = {wins, best_hits} is kept. Handlers are pure: they return events.

const Events = preload("res://game/core/Events.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const PaintballRules = preload("res://game/core/PaintballRules.gd")


static func register(service) -> void:
	var script = load("res://game/core/actions/PaintballActions.gd")
	service.register("paintball_result", Callable(script, "_paintball_result"))
	service.register("paintball_gear", Callable(script, "_paintball_gear"))


# paintball_gear {give: bool}: the referee lends the marker (sung_son) for a
# match and takes it back after.
static func _paintball_gear(svc, params: Dictionary) -> Dictionary:
	var has: bool = svc.inventory != null and svc.inventory.has("sung_son")
	if bool(params.get("give", false)):
		return {"ok": true, "events": [] if has else [Events.grant("item", "sung_son", 1, "Súng sơn")]}
	return {"ok": true, "events": [Events.spend("item", "sung_son", 1)] if has else []}


static func record(svc, mode: String) -> Dictionary:
	var r = svc.state.get_at("profile/flags/paintball/" + mode, {})
	return r if r is Dictionary else {}


static func _paintball_result(svc, params: Dictionary) -> Dictionary:
	var mode := str(params.get("mode", ""))
	if not (mode in PaintballRules.MODES):
		return {"ok": false, "error": "bad_mode"}
	var t := PaintballRules.table()
	var won := bool(params.get("won", false))
	var hits := clampi(int(params.get("hits", 0)), 0, int(t.get("hits_max", 20)))
	var old := record(svc, mode)
	var events: Array = [Events.put("profile/flags/paintball/" + mode, {
		"wins": int(old.get("wins", 0)) + (1 if won else 0),
		"best_hits": maxi(hits, int(old.get("best_hits", 0))),
	})]
	var name_ := str(t.get("modes", {}).get(mode, {}).get("name", mode))
	if won and DailyRules.used(svc.state.data["daily"], "paintball") < int(t.get("daily_cap", 3)):
		var rw: Dictionary = t.get("rewards", {})
		events.append(Events.grant("xu", "xu", int(rw.get("xu", 20)), "paintball"))
		events.append(Events.grant("xp", "xp", int(rw.get("xp", 30)), "Súng sơn"))
		events.append(Events.add("daily/counters/paintball", 1))
		events.append(Events.toast("%s: đội Đỏ thắng! Bạn bắn trúng %d phát." % [name_, hits]))
	elif won:
		events.append(Events.toast("%s: đội Đỏ thắng! (Hôm nay chú trọng tài đã thưởng đủ rồi)" % name_))
	else:
		events.append(Events.toast("%s: lần này chưa thắng. Bạn bắn trúng %d phát." % [name_, hits]))
	return {"ok": true, "events": events}

extends RefCounted
# game/core/actions/ArcheryActions.gd: archery_result — the archery range
# (game/life/activities/ArcheryRange.gd) reports a finished challenge. The
# score is clamped to what that challenge can give, the record kept in
# profile/flags/archery/<challenge> = {best, medal}, each medal's reward paid
# the first time it is reached, and gold in all four unlocks the horn bow
# (cung_sung, item granted once). Handlers are pure: they return events.

const Events = preload("res://game/core/Events.gd")
const ArcheryRules = preload("res://game/core/ArcheryRules.gd")

const ORDER := ["dong", "bac", "vang"]
const MEDAL_NAMES := {"dong": "Đồng", "bac": "Bạc", "vang": "Vàng"}
const HORN_BOW := "cung_sung"


static func register(service) -> void:
	service.register("archery_result", Callable(load("res://game/core/actions/ArcheryActions.gd"), "_archery_result"))


static func best(svc, id: String) -> Dictionary:
	var r = svc.state.get_at("profile/flags/archery/" + id, {})
	return r if r is Dictionary else {}


static func _archery_result(svc, params: Dictionary) -> Dictionary:
	var c := str(params.get("challenge", ""))
	if not (c in ArcheryRules.CHALLENGES):
		return {"ok": false, "error": "bad_challenge"}
	var score := clampi(int(params.get("score", 0)), 0, ArcheryRules.max_score(c))
	var old := best(svc, c)
	var old_medal := str(old.get("medal", ""))
	var medal := ArcheryRules.medal(c, score)
	var t: Dictionary = ArcheryRules.table()
	var events: Array = []
	var from := ORDER.find(old_medal) + 1
	var to := ORDER.find(medal)
	for i in range(from, to + 1):
		var m: String = ORDER[i]
		events.append(Events.grant("xu", "xu", int(t.rewards[m]), "archery"))
		events.append(Events.grant("xp", "xp", int(t.xp[m]), "Bắn cung"))
	var new_medal := medal if to > ORDER.find(old_medal) else old_medal
	var new_best := maxi(score, int(old.get("best", 0)))
	events.append(Events.put("profile/flags/archery/" + c, {"best": new_best, "medal": new_medal}))
	if new_medal == "vang" and old_medal != "vang":
		var golds := 1
		for o: String in ArcheryRules.CHALLENGES:
			if o != c and str(best(svc, o).get("medal", "")) == "vang":
				golds += 1
		var unlocks = svc.state.get_at("profile/unlocks", [])
		if golds == ArcheryRules.CHALLENGES.size() and not (HORN_BOW in unlocks):
			events.append(Events.unlock(HORN_BOW))
			events.append(Events.grant("item", HORN_BOW, 1, "Cung sừng"))
			events.append(Events.toast("Vàng cả bốn bài! Thầy tặng con Cung sừng."))
	var line := "%s: %d điểm" % [str(ArcheryRules.challenge(c).get("name", c)), score]
	if medal != "":
		line += " · Huy chương " + MEDAL_NAMES[medal]
	if score > int(old.get("best", 0)) and not old.is_empty():
		line += " · Kỷ lục mới!"
	events.append(Events.toast(line))
	return {"ok": true, "events": events, "medal": medal, "best": new_best, "new_record": score > int(old.get("best", 0))}

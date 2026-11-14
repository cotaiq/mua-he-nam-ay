extends RefCounted
# game/core/actions/WorldActions.gd: the world's own consequences as service
# handlers (systemic pass 2026-10-28). Rules in EcologyRules; state under
# world/ (CONTRACTS.md). Handlers are pure: they read the state and return events.
#   world_subdue {zone, kind}   an animal of that zone was subdued or driven off
#   world_new_day {}            once per core day: zones regrow, situations rise
#   witness {deed, seen}        villagers saw a deed: the child's name changes

const Events = preload("res://game/core/Events.gd")
const EcologyRules = preload("res://game/core/EcologyRules.gd")
const QuestRules = preload("res://game/core/QuestRules.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const SeededRng = preload("res://game/core/SeededRng.gd")

const REPUTATION_MIN := -20
const REPUTATION_MAX := 100
const INTRO_DONE := "nm_4" # situations wait for the end of the intro
const SITUATION_GAP := 3 # days before the same zone may raise a situation again
# deed -> [reputation change, daily cap key, daily cap]
const DEEDS := {
	"rescue": [1, "rep_rescue", 3], # a crook caught where villagers saw it
	"pest": [1, "rep_pest", 2], # a pest driven off near people
	"vandal": [-1, "rep_vandal", 3], # someone's jar or basket smashed in front of them
}


static func register(service) -> void:
	service.register("world_subdue", _subdue)
	service.register("world_new_day", _new_day)
	service.register("witness", _witness)


static func _world(svc) -> Dictionary:
	var w = svc.state.get_at("world", {})
	return w if w is Dictionary else {}


static func _subdue(svc, p: Dictionary) -> Dictionary:
	var zone_id := str(p.get("zone", ""))
	var zd := EcologyRules.zone_def(zone_id)
	if zd.is_empty():
		return {"ok": false, "error": "no_zone"}
	if str(p.get("kind", "")) != str(zd.get("type", "")):
		return {"ok": false, "error": "wrong_kind"} # only the zone's own animals count for it
	var z := EcologyRules.after_subdue(EcologyRules.state_of(_world(svc), zone_id), _count(zd))
	var path := "world/zones/" + zone_id
	var events: Array = [Events.put(path, z)]
	events.append_array(QuestActions.recheck(svc, {path: z})) # a situation may be settled by it
	return {"ok": true, "events": events, "zone": z}


# The authored number of animals of a zone (count per point for fixed points).
static func _count(zd: Dictionary) -> int:
	var n := int(zd.get("count", 1))
	if zd.get("points") is Array:
		n *= maxi(1, (zd.points as Array).size())
	return n


# Once per core day: every zone regrows (EcologyRules.after_day; the kinds the
# active quests need are kept up), then at most one overrun pest zone raises
# a situation (quests/su_<zone>, picked with SeededRng from the day and the
# player's seed). A second call on the same day changes nothing.
static func _new_day(svc, _p: Dictionary) -> Dictionary:
	var day: int = svc.day()
	var w := _world(svc)
	if int(w.get("day", -1)) == day:
		return {"ok": true, "events": []}
	var last := int(w.get("day", -1))
	var days := 1 if last < 0 else clampi(day - last, 1, 7)
	var qstates = svc.state.get_at("quests", {})
	if not (qstates is Dictionary):
		qstates = {}
	var defs := QuestRules.defs(bool(svc.get_meta("include_test", false)), qstates)
	var demand := EcologyRules.demanded_kinds(qstates, defs)
	var events: Array = [Events.put("world/day", day)]
	var overrun: Array = []
	var overlay := {}
	for zd in EcologyRules.zones():
		var id := str(zd.id)
		var z := EcologyRules.state_of(w, id)
		for i in days:
			z = EcologyRules.after_day(z, demand.has(str(zd.get("type", ""))))
		events.append(Events.put("world/zones/" + id, z))
		overlay["world/zones/" + id] = z
		if int(z.over) >= EcologyRules.OVERRUN_DAYS and EcologyRules.PESTS.has(str(zd.get("type", ""))):
			var sid := EcologyRules.situation_id(id)
			var rec = qstates.get(sid, {})
			var busy: bool = rec is Dictionary and str(rec.get("s", "")) == "active"
			var recent: bool = rec is Dictionary and not (rec as Dictionary).is_empty() and day - int(rec.get("day", -99)) < SITUATION_GAP
			if not busy and not recent:
				overrun.append(id)
	# the village only asks a child who already helps out (the intro's last quest done)
	var intro_done: bool = qstates.get(INTRO_DONE, {}) is Dictionary and str(qstates.get(INTRO_DONE, {}).get("s", "")) == "done"
	if not overrun.is_empty() and intro_done:
		overrun.sort()
		var r := SeededRng.rng(["situation", int(svc.state.get_at("profile/seed", 0)), day])
		var pick: String = overrun[r.randi() % overrun.size()]
		var sid := EcologyRules.situation_id(pick)
		var kind := str(EcologyRules.zone_def(pick).get("type", ""))
		var q := {"s": "active", "step": 0, "n": 0, "day": day, "zone": pick, "kind": kind}
		events.append(Events.put("quests/" + sid, q))
		var title := str(EcologyRules.situation_def(sid, q).title)
		events.append(Events.toast("Bà con đang kêu: %s. (Sổ tay)" % title))
	events.append_array(QuestActions.recheck(svc, overlay))
	return {"ok": true, "events": events}


# witness {deed, seen}: `seen` villagers (the scene counts the ones with a clear
# line to it, Witness.gd) saw a deed of DEEDS. Moves profile/reputation by the
# deed's step once per deed, within its daily cap and the bounds. Nothing for
# an unknown deed or nobody watching.
static func _witness(svc, p: Dictionary) -> Dictionary:
	var deed := str(p.get("deed", ""))
	if not DEEDS.has(deed):
		return {"ok": false, "error": "bad_deed"}
	if int(p.get("seen", 0)) <= 0:
		return {"ok": true, "events": []}
	var row: Array = DEEDS[deed]
	if DailyRules.used(svc.state.data["daily"], str(row[1])) >= int(row[2]):
		return {"ok": true, "events": []}
	var rep := int(svc.state.get_at("profile/reputation", 0))
	var step := int(row[0])
	var to := clampi(rep + step, REPUTATION_MIN, REPUTATION_MAX)
	var events: Array = [Events.add("daily/counters/" + str(row[1]), 1)]
	if to != rep:
		events.append(Events.add("profile/reputation", to - rep))
	return {"ok": true, "events": events}

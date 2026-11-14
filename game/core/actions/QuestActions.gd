extends RefCounted
# game/core/actions/QuestActions.gd: accepting, progressing and dropping quests
# (plan 3) as GameService handlers. Rules: QuestRules. Progress comes only from
# state and the bag, never from params: quest_event carries just what happened.

const Events = preload("res://game/core/Events.gd")
const QuestRules = preload("res://game/core/QuestRules.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const BoardJobs = preload("res://game/quest/BoardJobs.gd")
const EcologyRules = preload("res://game/core/EcologyRules.gd")
const EnemyTypes = preload("res://game/EnemyTypes.gd")

const PIN_PATH := "profile/flags/pinned_quest"
const NHAN_VIEC := "nhan_viec" # win target: the player took a job from the notice board
const XONG_VIEC := "xong_viec_bang_tin" # win target: a notice-board job is done


static func register(service) -> void:
	service.register("quest_accept", _accept)
	service.register("quest_event", _event)
	service.register("quest_abandon", _abandon)
	service.register("quest_pin", _pin)
	service.register("hint_asked", _hint_asked)
	service.register("board_post", _board_post)
	service.register("quest_auto", _auto_action)
	service.register("cave2_enter", _cave2_enter)
	service.register("bike_recall", _bike_recall)
	service.register("quest_repair", _repair)


static func _defs(svc) -> Dictionary:
	return QuestRules.defs(bool(svc.get_meta("include_test", false)), _qstates(svc))


static func _qstates(svc) -> Dictionary:
	var q = svc.state.get_at("quests", {})
	return q if q is Dictionary else {}


static func _level(svc) -> int:
	return int(svc.level.call()) if svc.level.is_valid() else 1


static func _flags(svc) -> Dictionary:
	var f = svc.state.get_at("profile/flags", {})
	return f if f is Dictionary else {}


static func _have(svc) -> Callable:
	return func(item: String) -> int: return int(svc.inventory.count(item)) if svc.inventory != null else 0


# The state as the quest rules read it (state steps, deed credit); `overlay`
# holds values this same request is about to write ({path: value}), so a step
# sees the world as it will be (WorldActions passes the zone it just changed).
static func _ctx(svc, overlay := {}) -> Callable:
	return func(path: String, fallback = null):
		if overlay.has(path):
			return overlay[path]
		for k in overlay: # a whole record written at a parent path (world/zones/<id> = {pop, ...})
			var ks := str(k)
			if path.begins_with(ks + "/") and overlay[k] is Dictionary:
				return (overlay[k] as Dictionary).get(path.substr(ks.length() + 1), fallback)
		return svc.state.get_at(path, fallback)


static func _accept(svc, p: Dictionary) -> Dictionary:
	var id := str(p.get("id", ""))
	var defs := _defs(svc)
	if not defs.has(id):
		return {"ok": false, "error": "no_quest"}
	var def: Dictionary = defs[id]
	# auto quests (the stories, the intro) are started only by their owner, never taken by hand
	if bool(def.get("auto", false)) or str(def.get("giver", "")) == "story":
		return {"ok": false, "error": "auto"}
	var states := _qstates(svc)
	var why := QuestRules.can_accept(def, states, _level(svc), _flags(svc), svc.day())
	if why != "":
		return {"ok": false, "error": why}
	var board := str(def.get("giver", "")) == BoardJobs.GIVER
	if board and bool(def.get("board", false)): # a generated posting: today's sheet only
		var rec = states.get(id, {})
		if not (rec is Dictionary) or int(rec.get("day", -1)) != svc.day():
			return {"ok": false, "error": "expired"}
	if board and DailyRules.used(svc.state.data["daily"], "board") >= PriceRules.cap("board", 3):
		return {"ok": false, "error": "board_full"}
	var started := QuestRules.start(def, svc.day(), _have(svc), _ctx(svc))
	var q: Dictionary = started.q
	var old = states.get(id, {})
	if board and old is Dictionary and old.get("job") is Dictionary:
		q["job"] = (old.job as Dictionary).duplicate(true) # the posting keeps its job: the def is made from it
	var events: Array = [Events.put("quests/" + id, q)]
	if board:
		events.append(Events.add("daily/counters/board", 1))
	events.append(Events.toast("Nhận nhiệm vụ: %s" % str(def.get("title", id))))
	events.append_array(QuestRules.accept_events(def))
	var sim := states.duplicate()
	sim[id] = q
	var spent := {}
	if started.done:
		events.append_array(QuestRules.reward_events(def))
	_settle(svc, defs, sim, spent, events)
	return {"ok": true, "events": events}


static func _event(svc, p: Dictionary) -> Dictionary:
	var event := {"type": str(p.get("type", "")), "target": str(p.get("target", "")),
		"kind": str(p.get("kind", "")), "item": str(p.get("item", "")), "tag": str(p.get("tag", ""))}
	var defs := _defs(svc)
	var sim := _qstates(svc).duplicate()
	var events: Array = []
	var spent := {} # item -> n already spent by another quest on this same event
	var overlay := {}
	# the deed ledger: what the player subdued, counted whether a quest wanted it
	# or not, so a step that comes up later can count it (QuestRules.prior_credit)
	if event.type == "subdue" and EnemyTypes.DATA.has(event.kind) and _clean_tag(event.tag):
		var key := QuestRules.deed_key(event.kind, event.tag)
		events.append(Events.add("daily/counters/" + key, 1))
		events.append(Events.add("world/deeds/" + key, 1))
		overlay["daily/counters/" + key] = int(svc.state.get_at("daily/counters/" + key, 0)) + 1
		overlay["world/deeds/" + key] = int(svc.state.get_at("world/deeds/" + key, 0)) + 1
	_run(svc, defs, sim, event, spent, events, overlay)
	_settle(svc, defs, sim, spent, events)
	return {"ok": true, "events": events}


# A tag is part of a flat counter key: letters, digits and _ only.
static func _clean_tag(tag: String) -> bool:
	for i in tag.length():
		var c := tag.unicode_at(i)
		if not ((c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95):
			return false
	return tag.length() <= 24


# The quests' state steps re-read against `overlay` (values a request is about to
# write): the events that move them on, for the handler that changes the world
# (WorldActions) to return with its own. Pure.
static func recheck(svc, overlay: Dictionary) -> Array:
	var defs := _defs(svc)
	var sim := _qstates(svc).duplicate()
	var events: Array = []
	_run(svc, defs, sim, {"type": "check", "target": "", "kind": "", "item": ""}, {}, events, overlay)
	_settle(svc, defs, sim, {}, events)
	return events


# Moves every active quest along on one event (each at most one step); appends
# the put / spend / reward events and updates `sim` (the states as they will be).
# Returns the ids that finished.
static func _run(svc, defs: Dictionary, sim: Dictionary, event: Dictionary, spent: Dictionary, events: Array, overlay := {}) -> Array:
	var done: Array = []
	var day: int = svc.day()
	var ctx := _ctx(svc, overlay)
	var have_now := _have(svc)
	var have := func(item: String) -> int: return maxi(0, int(have_now.call(item)) - int(spent.get(item, 0)))
	for id in sim.keys():
		var q = sim[id]
		if not (q is Dictionary) or str(q.get("s", "")) != "active" or not defs.has(id):
			continue
		var def: Dictionary = defs[id]
		if str(def.get("repeat", "once")) == "daily" and int(q.get("day", -1)) != day:
			continue # an earlier day's board job has expired
		var r := QuestRules.advance(def, q, event, have, ctx)
		if not r.changed:
			continue
		if r.done and EcologyRules.is_situation_id(str(id)):
			r.q["done_day"] = day # _settle: settled today counts as a village job
		sim[id] = r.q
		events.append(Events.put("quests/" + str(id), r.q))
		for s in r.spend:
			events.append(Events.spend("item", str(s.item), int(s.n)))
			spent[str(s.item)] = int(spent.get(str(s.item), 0)) + int(s.n)
		if r.done:
			events.append_array(QuestRules.reward_events(def))
			done.append(str(id))
			if _pinned(svc) == str(id):
				events.append(Events.put(PIN_PATH, "")) # a finished quest is no longer pinned
	return done


# Board jobs are the intro business: taking one passes a "win nhan_viec" step,
# finishing one a "win xong_viec_bang_tin" step (also when it was done before the
# step came up). Then the auto quests whose turn it is start. Repeats until nothing moves.
static func _settle(svc, defs: Dictionary, sim: Dictionary, spent: Dictionary, events: Array, first_start := false) -> void:
	var day: int = svc.day()
	var titles: Array[String] = []
	for _i in 8:
		var before := events.size()
		var taken := false
		var finished := false
		for id in sim:
			var q = sim[id]
			if BoardJobs.is_id(str(id)) and q is Dictionary and int(q.get("day", -1)) == day:
				var s := str(q.get("s", ""))
				taken = taken or s == "active" or s == "done"
				finished = finished or s == "done"
			# a situation the village raised (EcologyRules) is a village job too once the
			# player has settled it today: another way through the intro's job steps
			elif EcologyRules.is_situation_id(str(id)) and q is Dictionary and str(q.get("s", "")) == "done" and int(q.get("done_day", -1)) == day:
				taken = true
				finished = true
		if taken:
			_run(svc, defs, sim, {"type": "win", "target": NHAN_VIEC, "kind": "", "item": ""}, spent, events)
		if finished:
			_run(svc, defs, sim, {"type": "win", "target": XONG_VIEC, "kind": "", "item": ""}, spent, events)
		_auto(svc, defs, sim, events, titles, first_start)
		if events.size() == before:
			break
	# a new intro quest is told about unless a "Xong nhiệm vụ" toast already speaks
	var has_toast := false
	for e in events:
		if e is Dictionary and str(e.get("type", "")) == "toast":
			has_toast = true
	if not titles.is_empty() and not has_toast:
		events.append(Events.toast("Nhiệm vụ mới: %s" % titles[0]))


# Starts the auto quests (not the stories) whose requirements are met (first_start:
# also the ones with no requirements, the head of a chain).
static func _auto(svc, defs: Dictionary, sim: Dictionary, events: Array, titles: Array[String], first_start := false) -> void:
	var day: int = svc.day()
	var level := _level(svc)
	var flags := _flags(svc)
	for id in defs:
		var d: Dictionary = defs[id]
		if not bool(d.get("auto", false)) or str(d.get("giver", "")) == "story":
			continue
		# only quest_auto begins a chain (a quest with nothing to wait for); a finished quest
		# just moves the chain on to the quests that were waiting for it
		var waits: Array = d.get("requires", {}).get("done", []) if d.get("requires", {}) is Dictionary else []
		if waits.is_empty() and not first_start:
			continue
		if QuestRules.can_accept(d, sim, level, flags, day) != "":
			continue
		var started := QuestRules.start(d, day, _have(svc), _ctx(svc))
		sim[id] = started.q
		events.append(Events.put("quests/" + str(id), started.q))
		titles.append(str(d.get("title", id)))
		if started.done:
			events.append_array(QuestRules.reward_events(d))


# quest_auto: starts whatever auto quest is due (the intro at the first start, and
# on a later load when a quest file gained one). No params.
static func _auto_action(svc, _p: Dictionary) -> Dictionary:
	var defs := _defs(svc)
	var sim := _qstates(svc).duplicate()
	var events: Array = []
	_settle(svc, defs, sim, {}, events, true)
	return {"ok": true, "events": events}


static func _abandon(svc, p: Dictionary) -> Dictionary:
	var id := str(p.get("id", ""))
	var defs := _defs(svc)
	var q = _qstates(svc).get(id, {})
	if not (q is Dictionary) or str(q.get("s", "")) != "active":
		return {"ok": false, "error": "not_active"}
	if defs.has(id) and bool(defs[id].get("auto", false)):
		return {"ok": false, "error": "auto"}
	var events: Array = [Events.put("quests/" + id, {})]
	if _pinned(svc) == id:
		events.append(Events.put(PIN_PATH, "")) # the pinned line goes with it
	return {"ok": true, "events": events}


# board_post {day, villagers, names}: the morning of the notice board. Writes up to
# 3 postings as quests/job_<day>_<i> (BoardJobs, dealt by JobRules from the day and
# the villagers the scene lists; the names are only words on the sheet) and clears
# the ones of earlier days. Once a day: a second call changes nothing. `day` must be
# today core day.
static func _board_post(svc, p: Dictionary) -> Dictionary:
	var day: int = svc.day()
	if int(p.get("day", day)) != day:
		return {"ok": false, "error": "wrong_day"}
	var events: Array = []
	var posted_today := false
	var states := _qstates(svc)
	for id in states:
		var rec = states[id]
		if not BoardJobs.is_id(str(id)) or not (rec is Dictionary) or (rec as Dictionary).is_empty():
			continue
		if int(rec.get("day", -1)) == day:
			posted_today = true
		else:
			events.append(Events.put("quests/" + str(id), {})) # the old sheet comes down
	if not posted_today:
		var cast := BoardJobs.clean_cast(p.get("villagers", []), p.get("names", {}))
		for d in BoardJobs.deal(day, cast[0], cast[1]):
			events.append(Events.put("quests/" + str(d.id), d.rec))
	return {"ok": true, "events": events}


# cave2_enter: the player is inside the secret cave for the first time; sets
# profile/flags/cave2_entered once (hints.json reads it). No params.
static func _cave2_enter(svc, _p: Dictionary) -> Dictionary:
	if bool(_flags(svc).get("cave2_entered", false)):
		return {"ok": true, "events": []}
	return {"ok": true, "events": [Events.put("profile/flags/cave2_entered", true)]}


# The quest whose line the HUD shows ("" = none: the first active one shows).
# id "" unpins; anything else must be an active quest.
static func _pin(svc, p: Dictionary) -> Dictionary:
	var id := str(p.get("id", ""))
	if id == "":
		return {"ok": true, "events": [Events.put(PIN_PATH, "")]}
	if not _defs(svc).has(id):
		return {"ok": false, "error": "no_quest"}
	var q = _qstates(svc).get(id, {})
	if not (q is Dictionary) or str(q.get("s", "")) != "active":
		return {"ok": false, "error": "not_active"}
	return {"ok": true, "events": [Events.put(PIN_PATH, id)]}


# The player asked ông trưởng thôn about a topic of hints.json: profile/flags/
# asked_<topic> goes up by one (ScriptedHints reads it to make the answer
# clearer from the third ask). The topic must be one hints.json lists; the
# count is never taken from params.
const HINT_COUNT_CAP := 99


static func _hint_asked(svc, p: Dictionary) -> Dictionary:
	var topic := str(p.get("topic", ""))
	var topics = DataStore.table("hints").get("topics", {})
	if topic == "" or not (topics is Dictionary) or not topics.has(topic):
		return {"ok": false, "error": "no_topic"}
	var path := "profile/flags/asked_" + topic
	if int(svc.state.get_at(path, 0)) >= HINT_COUNT_CAP:
		return {"ok": true, "events": []}
	return {"ok": true, "events": [Events.add(path, 1)]}


# bike_recall: the player pays BIKE_RECALL_COST xu at the village bus stop to have the
# bicycle brought home now. The service refuses (cannot_afford) when the purse is short;
# the scene then calls Bicycle.bring_home(). No params.
const BIKE_RECALL_COST := 10


static func _bike_recall(_svc, _p: Dictionary) -> Dictionary:
	return {"ok": true, "events": [Events.spend("xu", "", BIKE_RECALL_COST),
		Events.toast("Đã nhờ người mang xe đạp về sân nhà (%d xu)." % BIKE_RECALL_COST)]}


static func _pinned(svc) -> String:
	return str(_flags(svc).get("pinned_quest", ""))


# quest_repair: no params; sent at each new_day and after a load. Nothing an
# active quest waits for may have become impossible:
#   * a quest whose def is gone (a data file changed under an old save) is dropped;
#   * a step index past the end (steps removed) finishes the quest, without rewards;
#   * a deliver step whose item was handed over by the quest (on_accept) and has
#     since been lost (dropped, sold, eaten) gets it back once, with a toast;
#   * a step already done by the state or the bag passes (a check event).
static func _repair(svc, _p: Dictionary) -> Dictionary:
	var defs := _defs(svc)
	var states := _qstates(svc)
	var events: Array = []
	var have := _have(svc)
	for id in states:
		var q = states[id]
		if not (q is Dictionary) or str(q.get("s", "")) != "active":
			continue
		if not defs.has(id):
			events.append(Events.put("quests/" + str(id), {}))
			continue
		var def: Dictionary = defs[id]
		var steps := QuestRules.steps_of(def)
		var i := int(q.get("step", 0))
		if i >= steps.size():
			var nq: Dictionary = (q as Dictionary).duplicate(true)
			nq["s"] = "done"
			events.append(Events.put("quests/" + str(id), nq))
			continue
		var st = steps[i] if i >= 0 else {}
		if st is Dictionary and str(st.get("type", "")) == "deliver":
			var item := str(st.get("item", ""))
			var need := int(st.get("n", 1))
			var gave := 0
			for r in def.get("on_accept", []):
				if r is Dictionary and str(r.get("id", "")) == item:
					gave += int(r.get("n", 0))
			if gave > 0 and int(have.call(item)) < need:
				events.append(Events.grant("item", item, mini(gave, need - int(have.call(item))), "quest_repair"))
				events.append(Events.toast("Có người nhặt được đồ của cháu, gửi lại đây này."))
	events.append_array(recheck(svc, {}))
	return {"ok": true, "events": events}

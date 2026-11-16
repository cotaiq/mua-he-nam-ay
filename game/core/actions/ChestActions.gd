extends RefCounted
# game/core/actions/ChestActions.gd: the secret cave's puzzle chests (plan 4b).
# chest_puzzle hands out a chest's puzzle (private "_" keys stripped),
# chest_try checks an answer, chest_key opens a common / good chest with a
# Chìa vạn năng. The puzzle is never taken from params or stored: it is made
# again from [profile/seed, chest id, attempt] each time, so the same state
# always gives the same puzzle and a wrong answer (attempt + 1) gives a new one.
# Chest state: profile/flags/chests/<id> = {opened, attempt, locked_until}.
# Data: assets/data/chests.json, pages.json, loot_tables.json (cave_chest).

const Events = preload("res://game/core/Events.gd")
const PuzzleRules = preload("res://game/core/PuzzleRules.gd")
const LootRules = preload("res://game/core/LootRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const Items = preload("res://game/life/shops/Items.gd")
const PageRules = preload("res://game/core/PageRules.gd")

const LOOT_TABLE := "cave_chest"
const KEY_ITEM := "chia_van_nang"
const KEY_TIERS := ["thuong", "tot"]
const PATH := "profile/flags/chests/"


static func register(service) -> void:
	service.register("chest_puzzle", _puzzle)
	service.register("chest_try", _try)
	service.register("chest_key", _key)
	service.register("technique_items", _technique_items)


# The chest's row of chests.json for a params id; {} for anything else
# (a non-string id, an unknown id).
static func _def(p: Dictionary) -> Dictionary:
	var id = p.get("id", null)
	if not (id is String) or id == "":
		return {}
	var d = DataStore.table("chests").get("chests", {}).get(id)
	if not (d is Dictionary):
		return {}
	return d


static func _lock_seconds() -> int:
	return maxi(int(DataStore.table("chests").get("lock_seconds", 60)), 1)


# The chest's saved state, read defensively: {opened: bool, attempt: int >= 0,
# locked_until: int}. Missing or wrong-typed fields count as fresh.
static func chest_state(svc, id: String) -> Dictionary:
	var v = svc.state.get_at(PATH + id, null)
	var d: Dictionary = v if v is Dictionary else {}
	return {
		"opened": d.get("opened", false) == true,
		"attempt": maxi(int(d.get("attempt", 0)) if (d.get("attempt") is int or d.get("attempt") is float) else 0, 0),
		"locked_until": int(d.get("locked_until", 0)) if (d.get("locked_until") is int or d.get("locked_until") is float) else 0,
	}


static func _write(id: String, opened: bool, attempt: int, locked_until: int) -> Dictionary:
	return Events.put(PATH + id, {"opened": opened, "attempt": attempt, "locked_until": locked_until})


# The full puzzle (with the private keys) for the chest in its current state.
static func _full_puzzle(svc, id: String, def: Dictionary, attempt: int) -> Dictionary:
	return PuzzleRules.generate(str(def.get("puzzle", "")), str(def.get("tier", "")), [svc.state.get_at("profile/seed", 0), id, attempt])


# ADR-08/E8: a chest whose tier puzzles.json does not give its kind is a
# visible "no_tier" refusal - never a silently easier puzzle.
static func _no_tier(def: Dictionary) -> bool:
	var kind := str(def.get("puzzle", ""))
	var tiers = DataStore.table("puzzles").get("kinds", {}).get(kind, {}).get("tiers")
	return tiers is Dictionary and not (tiers.get(str(def.get("tier", ""))) is Dictionary)


static func public_puzzle(full: Dictionary) -> Dictionary:
	var out := {}
	for k in full:
		if not str(k).begins_with("_"):
			out[k] = full[k]
	return out


# "" when the chest can be tried now, else opened / locked (wait_out = seconds left).
static func _blocked(svc, st: Dictionary, wait_out: Array) -> String:
	if st.opened:
		return "opened"
	var wait: int = int(st.locked_until) - int(svc.now.call())
	if wait > 0:
		wait_out.append(mini(wait, _lock_seconds()))
		return "locked"
	return ""


static func _refusal(error: String, wait_out: Array) -> Dictionary:
	var r := {"ok": false, "error": error}
	if not wait_out.is_empty():
		r["wait"] = int(wait_out[0])
	return r


static func _puzzle(svc, p: Dictionary) -> Dictionary:
	var def := _def(p)
	if def.is_empty():
		return {"ok": false, "error": "bad_chest"}
	var id: String = p.id
	var st := chest_state(svc, id)
	var wait: Array = []
	var why := _blocked(svc, st, wait)
	if why != "":
		return _refusal(why, wait)
	if _no_tier(def):
		return {"ok": false, "error": "no_tier"}
	var full := _full_puzzle(svc, id, def, int(st.attempt))
	if full.is_empty():
		return {"ok": false, "error": "bad_puzzle"}
	return {"ok": true, "events": [], "puzzle": public_puzzle(full)}


static func _try(svc, p: Dictionary) -> Dictionary:
	var def := _def(p)
	if def.is_empty():
		return {"ok": false, "error": "bad_chest"}
	var id: String = p.id
	var st := chest_state(svc, id)
	var wait: Array = []
	var why := _blocked(svc, st, wait)
	if why != "":
		return _refusal(why, wait)
	if _no_tier(def):
		return {"ok": false, "error": "no_tier"}
	var full := _full_puzzle(svc, id, def, int(st.attempt))
	if full.is_empty():
		return {"ok": false, "error": "bad_puzzle"}
	if PuzzleRules.verify(full, p.get("answer", null)):
		return {"ok": true, "events": _open_events(svc, id, def, int(st.attempt))}
	# wrong: an error, but the lock and the new attempt still have to be written
	var lock := _lock_seconds()
	return {"ok": false, "error": "wrong", "apply": true, "wait": lock,
		"events": [_write(id, false, int(st.attempt) + 1, int(svc.now.call()) + lock)]}


static func _key(svc, p: Dictionary) -> Dictionary:
	var def := _def(p)
	if def.is_empty():
		return {"ok": false, "error": "bad_chest"}
	var id: String = p.id
	var st := chest_state(svc, id)
	if st.opened:
		return {"ok": false, "error": "opened"}
	if not (str(def.get("tier", "")) in KEY_TIERS):
		return {"ok": false, "error": "key_too_weak"}
	if svc.inventory == null or not svc.inventory.has(KEY_ITEM):
		return {"ok": false, "error": "no_key"}
	# a lock from a wrong answer does not stop a key: it opens the chest at once
	var events: Array = [Events.spend("item", KEY_ITEM, 1)]
	events.append_array(_open_events(svc, id, def, int(st.attempt)))
	return {"ok": true, "events": events}


# What a completed technique gives (PageRules.unlock_events, kept here for the
# callers that already use it).
static func unlock_events(unlock_id: String, pname: String) -> Array:
	return PageRules.unlock_events(unlock_id, pname)


# A technique's item that is missing (thrown away by an old build, lost with a
# bag that was replaced): every "weapon_<item>" unlock whose item is neither in
# the bag nor in the mailbox is granted again. Asked for at every new_day (game
# start and each 6:00); nothing happens when nothing is missing. The same ask
# repairs a technique whose pages are complete but whose unlock is missing (a
# page from a story used to skip the unlock): PageRules.repair_events.
static func _technique_items(svc, _p: Dictionary) -> Dictionary:
	var events: Array = PageRules.repair_events(svc)
	if svc.inventory == null:
		return {"ok": true, "events": events}
	var unlocks = svc.state.get_at("profile/unlocks", [])
	if not (unlocks is Array):
		return {"ok": true, "events": events}
	for u in unlocks:
		var uid := str(u)
		if not uid.begins_with("weapon_"):
			continue
		var item := uid.substr(7)
		if not Items.has(item) or svc.inventory.has(item):
			continue
		if int(svc.state.get_at("profile/mailbox/" + item, 0)) > 0:
			continue
		events.append(Events.grant("item", item, 1, "technique"))
		# a full bag sends it home and the grant says so itself ("Túi đầy: ...
		# gửi về nhà"); only claim it is in the bag when there is room
		var room: bool = svc.inventory.slots_data.size() < int(svc.inventory.max_slots) if "slots_data" in svc.inventory else true
		if room:
			events.append(Events.toast("Quạt Ba Tiêu đã về lại trong túi." if item == "quat_ba_tieu" else "%s đã về lại trong túi." % Items.name_of(item)))
	return {"ok": true, "events": events}


# Opening the chest: the state, the loot of the chest's own tier (pity may lift
# it), the chest's guaranteed pages (chests.json "pages": {page id: n}, granted
# on top of the roll so the techniques can be earned on floor 1), a toast per
# thing received, and the unlock when a technique's pages are complete after
# this grant. A running tally per page keeps the "crossing the need line" check
# right when the roll and the guaranteed grant hand out the same page.
static func _open_events(svc, id: String, def: Dictionary, attempt: int) -> Array:
	var events: Array = [_write(id, true, attempt, 0)]
	var loot := LootRules.roll_for(svc, LOOT_TABLE, id, str(def.get("tier", "")))
	events.append_array(loot.events)
	var tally := {} # page id -> pages held after the grants so far
	for g in loot.result.get("grants", []):
		var n := int(g.n)
		if n <= 0:
			continue
		var gid := str(g.id)
		match str(g.kind):
			"xu":
				events.append(Events.toast("Nhận: %d xu" % n))
			"item":
				events.append(Events.toast("Nhận: %d × %s" % [n, Items.name_of(gid)]))
			"material":
				events.append(Events.toast("Nhận: %d × %s" % [n, DataStore.material_name(gid)]))
			"page":
				events.append_array(_page_toasts(svc, gid, n, tally))
			_:
				events.append(Events.toast("Nhận: %d × %s" % [n, gid]))
	var fixed = def.get("pages", {})
	if fixed is Dictionary:
		for pid in fixed:
			var n := int(fixed[pid])
			if n > 0:
				events.append(Events.grant("page", str(pid), n, "chest"))
				events.append_array(_page_toasts(svc, str(pid), n, tally))
	return events


# The toast for n pages of page id (and the technique's unlock events when this
# is the grant that completes it): PageRules, shared with the stories.
static func _page_toasts(svc, gid: String, n: int, tally: Dictionary) -> Array:
	return PageRules.page_toasts(svc, gid, n, tally)

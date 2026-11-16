extends "res://game/core/GameService.gd"
# game/core/LocalService.gd: the offline GameService. Actions are registered
# by the systems that own them (quests, chests, shops ...): a handler reads
# the state and returns the events it wants; this checks every spend is
# affordable (all of them together), applies the events to CoreState and the
# Inventory, and emits them for the UI. Handlers never write state themselves.

const Events = preload("res://game/core/Events.gd")
const Items = preload("res://game/life/shops/Items.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")

# State paths a handler may write with Events.add / Events.put (prefixes),
# plus the exact paths profile/reputation, profile/name and profile/gender
# (profile_set: the character creation).
const WRITABLE := ["quests/", "story/", "daily/counters/", "profile/pity/", "season/claimed/", "profile/flags/", "profile/mailbox/", "world/", "profile/album/"]
# Exact paths a handler may write besides the prefixes: the character fields
# (profile_set), the diary's two whole-state paths (W1.14: they are exactly
# as long as a prefix would be, so they cannot ride the prefix rule), the
# base camp's whole state (R2-G1: base_upgrade puts {level, built_day}) and
# the workshop ledger (R2-G2: base_craft puts {made: {recipe id: count}};
# G4's display pointer will join the same object).
const WRITABLE_EXACT := ["profile/reputation", "profile/name", "profile/gender", "profile/diary", "profile/diary_day", "profile/base", "profile/crafts"]

var _handlers: Dictionary = {} # action -> Callable(service, params) -> Dictionary
var history: Array = [] # the last 50 requests: [action, ok, error]


func setup(core_state, inv = null):
	state = core_state
	inventory = inv
	# R2-G1: the base camp ships with every LocalService (TECH-PLAN-R2 §3-G1
	# registers it here, not in the scene wiring) — it needs no scene, so the
	# game and every test reach base_upgrade without extra wiring.
	preload("res://game/core/actions/BaseActions.gd").register(self)
	return self


func register(action: String, handler: Callable) -> void:
	_handlers[action] = handler


func has_action(action: String) -> bool:
	return _handlers.has(action)


func request_now(action: String, params := {}) -> Dictionary:
	if not _handlers.has(action):
		return _done(action, result(false, [], "unknown_action"))
	# the day rolls here, so handlers only read the counters and return "add" events
	DailyRules.roll(state.data["daily"], day())
	var r = (_handlers[action] as Callable).call(self, params)
	if not (r is Dictionary):
		return _done(action, result(false, [], "bad_handler_result"))
	# {ok: false, error, events, apply: true}: a refusal that still writes state
	# (e.g. a wrong chest answer locks the chest); the caller still sees ok == false
	var ok := bool(r.get("ok", false))
	if not ok and not bool(r.get("apply", false)):
		return _done(action, _with_extras(result(false, [], str(r.get("error", "refused"))), r))
	var events: Array = r.get("events", [])
	var bad := _validate(events)
	if bad != "":
		return _done(action, result(false, [], bad))
	if not _affordable(events):
		return _done(action, result(false, [], "cannot_afford"))
	var applied := apply(events)
	if not applied.is_empty():
		events_emitted.emit(applied)
	return _done(action, _with_extras(result(ok, applied, "" if ok else str(r.get("error", "refused"))), r))


# Handler result fields beyond ok / error / events / apply (a puzzle, a wait in
# seconds ...) are handed to the caller as they are.
func _with_extras(out: Dictionary, r: Dictionary) -> Dictionary:
	for k in r:
		if not (k in ["ok", "error", "events", "apply"]):
			out[k] = r[k]
	return out


func _done(action: String, r: Dictionary) -> Dictionary:
	history.append([action, r.ok, r.error])
	if history.size() > 50:
		history.pop_front()
	return r


# "" when every event is well formed, else the error to refuse the whole
# request with: bad_amount, bad_id or bad_path.
func _validate(events: Array) -> String:
	for e in events:
		if not (e is Dictionary):
			continue
		match str(e.get("type", "")):
			"grant", "spend":
				var n = e.get("n", 0)
				if not (n is int or (n is float and n == floorf(n))) or int(n) <= 0:
					return "bad_amount"
				if not _valid_id(str(e.get("kind", "")), str(e.get("id", ""))):
					return "bad_id"
			"add", "set":
				if not _valid_path(str(e.get("path", ""))):
					return "bad_path"
				if str(e.type) == "add":
					var n = e.get("n", 0)
					if not (n is int or (n is float and n == floorf(n))):
						return "bad_amount"
					if str(e.path).begins_with("daily/counters/") and int(n) <= 0:
						return "bad_amount"
	return ""


func _valid_id(kind: String, id: String) -> bool:
	if kind == "xu" or kind == "stamp" or kind == "xp":
		return true
	if id == "" or id.contains("/") or id.contains("|"):
		return false
	if kind == "item":
		return Items.has(id)
	return true


func _valid_path(path: String) -> bool:
	if path == "" or path.begins_with("/") or path.ends_with("/") or path.contains("//"):
		return false
	if WRITABLE_EXACT.has(path):
		return true
	for prefix: String in WRITABLE:
		if path.begins_with(prefix) and path.length() > prefix.length():
			return true
	return false


# Every spend in the list, summed per thing, must be payable at once.
func _affordable(events: Array) -> bool:
	var need := {} # kind -> {id -> n}
	for e in events:
		if str(e.get("type", "")) == "spend":
			var kind := str(e.kind)
			if not need.has(kind):
				need[kind] = {}
			need[kind][str(e.id)] = int(need[kind].get(str(e.id), 0)) + int(e.n)
	for kind: String in need:
		for id: String in need[kind]:
			if not can_afford(kind, id, int(need[kind][id])):
				return false
	return true


func can_afford(kind: String, id: String, n: int) -> bool:
	match kind:
		"xu":
			return (int(inventory.coins) if inventory != null else int(state.get_at("profile/xu", 0))) >= n
		"item":
			return inventory != null and int(inventory.count(id)) >= n
		"material":
			return int(state.get_at("profile/materials/" + id, 0)) >= n
		"page":
			return int(state.get_at("profile/pages/" + id, 0)) >= n
		"stamp":
			return int(state.get_at("season/stamps", 0)) >= n
	return false


# Applies events in order; returns what the UI should see (a full bag adds
# a toast). Unknown types (toast, custom) pass straight through.
func apply(events: Array) -> Array:
	var out: Array = []
	for e in events:
		match str(e.get("type", "")):
			"grant":
				out.append_array(_grant(e))
			"spend":
				if not _spend(e):
					push_error("LocalService: spend failed after the check: %s" % e)
				out.append(e)
			"add":
				state.add_int(str(e.path), int(e.get("n", 0)))
				out.append(e)
			"set":
				state.set_at(str(e.path), e.value)
				out.append(e)
			"unlock":
				var u: Array = state.data["profile"]["unlocks"]
				if not u.has(e.id):
					u.append(e.id)
					out.append(e)
			"flag":
				state.data["profile"]["flags"][e.id] = e.value
				out.append(e)
			_:
				out.append(e)
	return out


func _grant(e: Dictionary) -> Array:
	var n := int(e.n)
	match str(e.kind):
		"xu":
			if inventory != null:
				inventory.add_coins(n)
			else:
				state.add_int("profile/xu", n)
		"item":
			var added := int(inventory.add(e.id, n)) if inventory != null else 0
			var left := n - added
			if left > 0:
				state.add_int("profile/mailbox/" + str(e.id), left)
				var name := str(Items.DATA.get(e.id, {}).get("name", e.id))
				return [e, Events.toast("Túi đầy: %d %s gửi về nhà" % [left, name])]
		"material":
			state.add_int("profile/materials/" + str(e.id), n)
		"page":
			state.add_int("profile/pages/" + str(e.id), n)
		"stamp":
			state.add_int("season/stamps", n)
		"xp":
			if on_xp.is_valid():
				on_xp.call(n, str(e.get("reason", "")))
	return [e]


func _spend(e: Dictionary) -> bool:
	var n := int(e.n)
	match str(e.kind):
		"xu":
			if inventory != null:
				return bool(inventory.spend_coins(n))
			state.add_int("profile/xu", -n)
		"item":
			if inventory == null:
				return false
			return bool(inventory.remove(e.id, n))
		"material":
			state.add_int("profile/materials/" + str(e.id), -n)
		"page":
			state.add_int("profile/pages/" + str(e.id), -n)
		"stamp":
			state.add_int("season/stamps", -n)
		_:
			return false
	return true

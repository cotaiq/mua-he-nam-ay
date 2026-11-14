extends Node
# game/quest/QuestTracker.gd (plan 3, Q2): turns what happens in the scene into
# quest_event requests. Sends: subdue (combat.enemy_killed), collect (a scan of
# the open collect steps after inventory.changed, at most 4 times a second),
# go_to (the player inside the radius of an open go_to step, checked every
# 0.5 s). Other systems call notify({"type": "talk"|"solve"|"win", "target": id}).
# The service decides what an event means; nothing here touches quest state.
# Requests are queued and sent in order, one at a time, fire and forget from
# _process; tests drive tick() and await flush() themselves.

const QuestRules = preload("res://game/core/QuestRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const Places = preload("res://game/Places.gd")
const BoardJobs = preload("res://game/quest/BoardJobs.gd")
const QuestHud = preload("res://game/quest/QuestHud.gd")
const EcologyRules = preload("res://game/core/EcologyRules.gd")

const COLLECT_GAP := 0.25 # s: at most 4 collect scans a second
const GOTO_EVERY := 0.5 # s between go_to checks
const DEFAULT_RADIUS := 6.0

var game
var place_override: Dictionary = {} # id -> Vector3, ahead of givers.json (tests)

var _defs_cache: Dictionary = {} # include_test (bool) -> {id: def}; loaded once
var _board_sig: Dictionary = {} # include_test -> the signature of the board postings the cache was made with
var _pending: Array = [] # events waiting to be sent, in order
var _busy := false
var _collect_dirty := false
var _collect_cd := 0.0
var _goto_t := 0.0


func setup(g) -> Node:
	game = g
	name = "QuestTracker"
	var c = g.get("combat")
	if c != null and c.has_signal("enemy_killed"):
		c.enemy_killed.connect(_on_enemy_killed)
	var inv = g.get("inventory")
	if inv != null and inv.has_signal("changed"):
		inv.changed.connect(_on_inventory_changed)
	return self


# The quest defs, loaded once per include_test setting (QuestRules.defs scans
# the data directory every call) and made again only when the notice board's
# postings change (BoardJobs makes their defs from the quest state).
# refresh_defs() drops the cache (tests, tools).
func defs() -> Dictionary:
	var svc = game.get("service") if game != null else null
	var inc: bool = svc != null and bool(svc.get_meta("include_test", false))
	var qs = svc.state.get_at("quests", {}) if svc != null else {}
	if not (qs is Dictionary):
		qs = {}
	var sig := BoardJobs.signature(qs) + "|" + EcologyRules.signature(qs) # the situations come from the state too
	if not _defs_cache.has(inc) or str(_board_sig.get(inc, "")) != sig:
		_defs_cache[inc] = QuestRules.defs(inc, qs)
		_board_sig[inc] = sig
	return _defs_cache[inc]


func refresh_defs() -> void:
	_defs_cache.clear()
	_board_sig.clear()


# Queue an event for the service. Identical events (other than kills, which
# each count) that are still waiting are merged into one.
func notify(event: Dictionary) -> void:
	if str(event.get("type", "")) != "subdue" and _pending.has(event):
		return
	_pending.append(event)


func _on_enemy_killed(enemy) -> void:
	var kind = enemy.get("kind") if enemy != null else null
	if kind != null and str(kind) != "":
		notify({"type": "subdue", "kind": str(kind)})


func _on_inventory_changed() -> void:
	_collect_dirty = true


func _process(delta: float) -> void:
	tick(delta)
	if not _pending.is_empty() and not _busy:
		flush() # fire and forget: it waits for the service


# The timers: collect scan after a bag change, go_to distance checks.
func tick(delta: float) -> void:
	_collect_cd = maxf(0.0, _collect_cd - delta)
	if _collect_dirty and _collect_cd <= 0.0:
		_collect_dirty = false
		_collect_cd = COLLECT_GAP
		_scan_collect()
	_goto_t += delta
	if _goto_t >= GOTO_EVERY:
		_goto_t = 0.0
		_scan_go_to()


# Sends the queued events in order, one request at a time.
func flush() -> void:
	if _busy:
		return
	_busy = true
	while not _pending.is_empty():
		var e: Dictionary = _pending.pop_front()
		var svc = game.get("service") if game != null else null
		if svc == null:
			continue
		await svc.request("quest_event", e)
	_busy = false


func _scan_collect() -> void:
	for s in active_steps():
		var st: Dictionary = s.get("_step", {})
		if str(st.get("type", "")) == "collect" and str(st.get("item", "")) != "" and not _night_blocked(str(s.get("id", ""))):
			notify({"type": "collect", "item": str(st.item)})


# A night_only quest (a story step, plan 6) can only be finished by what the
# tracker sees (arriving, collecting) while the night rule allows it, the same
# window as its compass marker (QuestHud.marker_allowed); by day it waits. Steps
# finished by a prop's own notify() (a talk sent by the White Lady) are not
# gated here: their prop decides. No clock (tests, tools) means no gate.
func _night_blocked(qid: String) -> bool:
	var def = defs().get(qid, {})
	if not (def is Dictionary) or not bool(def.get("night_only", false)):
		return false
	var clock = game.get("clock") if game != null else null
	if clock == null:
		return false
	return not QuestHud.marker_allowed(def, float(clock.minute()))


func _scan_go_to() -> void:
	var p = _player_pos()
	if p == null:
		return
	for s in active_steps():
		var st: Dictionary = s.get("_step", {})
		if str(st.get("type", "")) != "go_to":
			continue
		if _night_blocked(str(s.get("id", ""))):
			continue
		var pos: Vector3 = s.pos
		if not is_finite(pos.x):
			continue
		var r := float(st.get("radius", DEFAULT_RADIUS))
		if Vector2(p.x - pos.x, p.z - pos.z).length() <= r:
			notify({"type": "go_to", "target": str(st.get("target", ""))})


func _player_pos():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


# The steps the player is on now, one per active quest:
# [{id, title, step, text, target, marker, pos, _step}]. pos is Vector3.INF
# when the place of the target is not known. `_step` is the raw step dictionary.
func active_steps() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var svc = game.get("service") if game != null else null
	if svc == null:
		return out
	var book := defs()
	var states = svc.state.get_at("quests", {})
	if not (states is Dictionary):
		return out
	var day: int = svc.day()
	for id in states:
		var q = states[id]
		if not (q is Dictionary) or str(q.get("s", "")) != "active" or not book.has(id):
			continue
		var def: Dictionary = book[id]
		if str(def.get("repeat", "once")) == "daily" and int(q.get("day", -1)) != day:
			continue # yesterday's board job has expired
		var steps := QuestRules.steps_of(def)
		var i := int(q.get("step", 0))
		if i < 0 or i >= steps.size() or not (steps[i] is Dictionary):
			continue
		var st: Dictionary = steps[i]
		var kind := str(st.get("type", ""))
		var target := str(st.get("target", ""))
		var pos := Vector3.INF
		if (kind in ["talk", "deliver", "go_to"] or (kind == "collect" and str(st.get("target", "")) != "")) and target != "":
			pos = place_pos(target) # a collect step may name the place where the things lie
		elif kind == "win" and bool(def.get("board", false)):
			pos = _win_pos(str(id))
		elif kind == "state" and target != "":
			pos = zone_pos(target) # a situation: the zone it is about (coarse marker)
			if not pos.is_finite():
				pos = place_pos(target)
		# spec §5: a known giver (the station, the post office, the elder) is always an
		# exact marker, even in a quest whose other steps are coarse
		var marker := str(def.get("marker", "exact"))
		if kind in ["talk", "deliver"] and target != "" and is_giver(target):
			marker = "exact"
		out.append({"id": str(id), "title": str(def.get("title", "")), "step": i,
			"text": str(st.get("text", "")), "target": target if target != "" else str(st.get("item", st.get("kind", ""))),
			"marker": marker, "pos": pos, "_step": st})
	return out


# Is `id` a person or place of givers.json?
func is_giver(id: String) -> bool:
	var t := DataStore.table("givers")
	var g = t.get("givers", t)
	if g is Array:
		for e in g:
			if e is Dictionary and str(e.get("id", "")) == id:
				return true
	return false


# Where the buffalo / hen of a board job are (VillageJobs.guide_pos).
func _win_pos(qid: String) -> Vector3:
	var vj = game.get("village_jobs") if game != null else null
	if vj != null and vj.has_method("guide_pos"):
		return vj.guide_pos(qid)
	return Vector3.INF


# Where a giver / place id is: the test override, then givers.json (Q3), then
# assets/places.json. Vector3.INF when it is nowhere.
func place_pos(id: String) -> Vector3:
	if place_override.has(id):
		return place_override[id]
	var name := id
	var t := DataStore.table("givers")
	var g = t.get("givers", t)
	var entry = null
	if g is Dictionary:
		entry = g.get(id)
	elif g is Array:
		for e in g:
			if e is Dictionary and str(e.get("id", "")) == id:
				entry = e
				break
	if entry is Dictionary and str(entry.get("place", "")) != "":
		name = str(entry.place)
	elif entry is Dictionary and entry.get("pos") is Array and entry.pos.size() >= 3:
		# a giver stands where givers.json puts it (Q3); a place wins when both exist.
		# y 0 in the file means "on the ground", as in Givers.pos_of.
		var gx := float(entry.pos[0])
		var gz := float(entry.pos[2])
		var gy := float(entry.pos[1])
		if gy == 0.0 and game != null and game.has_method("_ground_height"):
			gy = game._ground_height(gx, gz)
		return Vector3(gx, gy, gz)
	if not Places._load().get("points", {}).has(name):
		return _villager_pos(id) # a board job's recipient or giver: the person in the village
	return Places.point(name, Vector3.INF)


# The centre of an enemy zone (Enemies.zone_centre), Vector3.INF if there is no such zone.
func zone_pos(zone_id: String) -> Vector3:
	var en = game.get("enemies") if game != null else null
	if en == null or not en.has_method("zone_centre"):
		return Vector3.INF
	for z in en.get("zones"):
		if z is Dictionary and str(z.get("id", "")) == zone_id:
			var c: Vector2 = en.zone_centre(z)
			if not c.is_finite():
				return Vector3.INF
			var y: float = game._ground_height(c.x, c.y) if game.has_method("_ground_height") else 0.0
			return Vector3(c.x, y, c.y)
	return Vector3.INF


# Where a villager is now (VillageJobs.node_of), Vector3.INF when there is none.
func _villager_pos(id: String) -> Vector3:
	var vj = game.get("village_jobs") if game != null else null
	if vj == null or not vj.has_method("node_of"):
		return Vector3.INF
	var n = vj.node_of(id)
	if n == null or not (n is Node3D):
		return Vector3.INF
	return n.global_position if n.is_inside_tree() else n.position

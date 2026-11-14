extends RefCounted
# game/core/EcologyRules.gd: the wild side of the world remembers what the
# player does to it (systemic pass 2026-10-28). Each enemy zone of
# assets/world/enemy_zones.json has a population and a wariness, kept in
# CoreState at world/zones/<zone id> = {pop, wary, over} (pop in permille of the
# zone's count; FULL = as authored), changed only through WorldActions:
#   * every animal subdued or driven off there lowers pop and raises wary;
#   * each new day pop grows back toward GROW_TO (left alone a zone overfills:
#     more animals than authored), wary halves;
#   * an active quest that needs a kind keeps its zones at DEMAND_FLOOR at least,
#     so hunting can never make an objective impossible;
#   * a pest zone overfilled for OVERRUN_DAYS days puts up a "situation": a
#     quest made from the state (quests/su_<zone>), done when the zone is back
#     under CALM_AT however that happens (blows, a fan, arrows, a blast that
#     routs them, the friends helping), even if the player started before.
# The spawner (game/Enemies.gd) spawns allowed(count, pop) of a zone's slots,
# respawns faster where the population is high, and hands `wary` to its
# animals (they notice sooner and bolt sooner: game/core/EnemyMind.gd).
# Pure: state in, numbers or events out.

const Events = preload("res://game/core/Events.gd")

const ZONES_PATH := "res://assets/world/enemy_zones.json"
const FULL := 1000
const GROW_TO := 1300 # a zone nobody hunts fills to 1.3x its authored count
const FLOOR := 250 # never fewer than this: a zone is never wiped out
const DEMAND_FLOOR := 600
const HIT := 800 # permille of one animal's share lost per animal subdued
const WARY_HIT := 220
const REGROW := 0.35 # share of the gap to GROW_TO regained each day
const REGROW_MIN := 60
const OVERRUN_AT := 1200
const OVERRUN_DAYS := 2
const CALM_AT := 800
const SITUATION_PREFIX := "su_"

# The pest kinds that make a situation, and its words.
const PESTS := {
	"field_rat": {"title": "Chuột phá lúa", "text": "Đuổi bớt chuột đồng ở %s", "toast": "Ruộng yên rồi, bà con đỡ lo mất lúa!", "xu": 25, "xp": 40},
	"snake": {"title": "Rắn nước ra ruộng", "text": "Làm rắn ở %s bớt quấy", "toast": "Bà con lại yên tâm lội ruộng rồi.", "xu": 25, "xp": 45},
	"fox": {"title": "Cáo về bắt gà", "text": "Xua đàn cáo ở %s", "toast": "Chuồng gà đầu xóm yên ổn rồi!", "xu": 30, "xp": 45},
	"stray": {"title": "Chó hoang quấy phố", "text": "Dẹp bớt chó hoang ở %s", "toast": "Phố xá yên hơn hẳn, cảm ơn cháu!", "xu": 30, "xp": 45},
	"dog": {"title": "Chó dữ sủa đêm", "text": "Làm đàn chó dữ ở %s bớt hung", "toast": "Đêm nay cả xóm ngủ ngon rồi.", "xu": 25, "xp": 40},
}

static var _zones_cache: Array = []


# The authored zones (id, type, count, points/anchor), read once.
static func zones() -> Array:
	if not _zones_cache.is_empty():
		return _zones_cache
	if not FileAccess.file_exists(ZONES_PATH):
		return []
	var d = JSON.parse_string(FileAccess.get_file_as_string(ZONES_PATH))
	if d is Dictionary and d.get("zones") is Array:
		for z in d.zones:
			if z is Dictionary and str(z.get("id", "")) != "":
				_zones_cache.append(z)
	return _zones_cache


static func zone_def(id: String) -> Dictionary:
	for z in zones():
		if str(z.id) == id:
			return z
	return {}


# A zone's state, filled in: {pop, wary, over} (over = days in a row at or
# above OVERRUN_AT).
static func state_of(world: Dictionary, id: String) -> Dictionary:
	var z = world.get("zones", {}).get(id, {}) if world.get("zones") is Dictionary else {}
	if not (z is Dictionary):
		z = {}
	return {"pop": int(z.get("pop", FULL)), "wary": int(z.get("wary", 0)), "over": int(z.get("over", 0))}


# How many of a zone's `count` authored animals may be out at this population
# (at least one while the zone has any, at most the slots the spawner made).
static func allowed(count: int, pop: int) -> int:
	if count <= 0:
		return 0
	return maxi(1, ceili(float(count) * float(pop) / float(FULL)))


# The slots the spawner makes for a zone: room for an overfilled one.
static func capacity(count: int) -> int:
	return ceili(float(count) * float(GROW_TO) / float(FULL))


# Respawn wait for a slot: quicker in a crowded zone, slower in a thinned one.
static func respawn_minutes(base: float, pop: int) -> float:
	return base * clampf(1.6 - 0.8 * float(pop) / float(FULL), 0.5, 1.6)


static func after_subdue(z: Dictionary, count: int) -> Dictionary:
	var out := z.duplicate()
	var share := float(FULL) / float(maxi(1, count))
	out.pop = maxi(FLOOR, int(out.pop) - int(round(share * float(HIT) / 1000.0)))
	out.wary = mini(1000, int(out.wary) + WARY_HIT)
	return out


# One day passes over a zone. demand: an active quest needs this zone's kind.
static func after_day(z: Dictionary, demand: bool) -> Dictionary:
	var out := z.duplicate()
	var p := int(out.pop)
	p += maxi(REGROW_MIN, int(round(float(GROW_TO - p) * REGROW)))
	p = clampi(p, FLOOR, GROW_TO)
	if demand:
		p = maxi(p, DEMAND_FLOOR)
	out.pop = p
	out.wary = int(out.wary) / 2
	out.over = int(out.get("over", 0)) + 1 if p >= OVERRUN_AT else 0
	return out


static func situation_id(zone_id: String) -> String:
	return SITUATION_PREFIX + zone_id


static func is_situation_id(id: String) -> bool:
	return id.begins_with(SITUATION_PREFIX)


# Where the zone is, in words for the quest line (its id's tail, made readable
# by the place names the zones are named after).
static func place_words(zone_id: String) -> String:
	var z := zone_def(zone_id)
	var t := str(z.get("type", ""))
	match t:
		"field_rat", "snake":
			return "ngoài đồng lúa"
		"stray":
			return "các ngõ phố"
		"dog":
			return "đầu xóm"
		"fox":
			return "bãi cỏ ven đồi"
	return "quanh làng"


# The quest def of a situation record quests/su_<zone> = {s, day, zone, kind}.
static func situation_def(id: String, rec: Dictionary) -> Dictionary:
	var zone_id := str(rec.get("zone", id.substr(SITUATION_PREFIX.length())))
	var kind := str(rec.get("kind", zone_def(zone_id).get("type", "")))
	var w: Dictionary = PESTS.get(kind, {"title": "Thú quấy làng", "text": "Làm thú ở %s bớt quấy", "toast": "Làng yên rồi!", "xu": 20, "xp": 30})
	return {
		"id": id, "title": str(w.title), "giver": "bang_tin", "repeat": "once", "auto": false,
		"marker": "coarse", "situation": true, "zone": zone_id, "requires": {},
		"steps": [{"type": "state", "target": zone_id, "path": "world/zones/%s/pop" % zone_id, "op": "<=",
			"value": CALM_AT, "fallback": FULL, "text": str(w.text) % place_words(zone_id)}],
		"rewards": [{"kind": "xu", "id": "xu", "n": int(w.xu)}, {"kind": "xp", "id": "xp", "n": int(w.xp)}],
		"done_toast": str(w.toast),
	}


# Defs of every situation record in the quest state (merged by QuestRules.defs).
static func defs_from_state(qstates: Dictionary) -> Dictionary:
	var out := {}
	for id in qstates:
		var rec = qstates[id]
		if is_situation_id(str(id)) and rec is Dictionary and not (rec as Dictionary).is_empty():
			out[str(id)] = situation_def(str(id), rec)
	return out


# What the situation records of the quest state are (for a cache of defs).
static func signature(qstates: Dictionary) -> String:
	var ids: Array = []
	for id in qstates:
		if is_situation_id(str(id)) and qstates[id] is Dictionary and not (qstates[id] as Dictionary).is_empty():
			ids.append("%s:%s" % [str(id), str(qstates[id].get("zone", ""))])
	ids.sort()
	return ",".join(ids)


# The kinds the active quests still need (subdue steps, situation zones), so
# their zones keep animals in them.
static func demanded_kinds(qstates: Dictionary, defs: Dictionary) -> Dictionary:
	var out := {}
	for id in qstates:
		var q = qstates[id]
		if not (q is Dictionary) or str(q.get("s", "")) != "active" or not defs.has(id):
			continue
		var steps: Array = defs[id].get("steps", [])
		var i := int(q.get("step", 0))
		if i < 0 or i >= steps.size() or not (steps[i] is Dictionary):
			continue
		var st: Dictionary = steps[i]
		for k in kinds_of(st):
			out[k] = true
		if str(st.get("type", "")) == "state" and str(st.get("target", "")) != "":
			out[str(zone_def(str(st.target)).get("type", ""))] = true
	return out


# The subdue kinds a step accepts (its kind, its kinds, its any[] alternatives).
static func kinds_of(step: Dictionary) -> Array:
	var out: Array = []
	if str(step.get("type", "")) == "subdue":
		if str(step.get("kind", "")) != "":
			out.append(str(step.kind))
		for k in step.get("kinds", []):
			out.append(str(k))
	for alt in step.get("any", []):
		if alt is Dictionary:
			for k in kinds_of(alt):
				if not k in out:
					out.append(k)
	return out

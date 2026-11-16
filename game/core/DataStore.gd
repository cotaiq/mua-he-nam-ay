extends RefCounted
# game/core/DataStore.gd: the game's content as data (spec §2): JSON tables
# under res://assets/data/ ("quests/intro" -> assets/data/quests/intro.json),
# loaded once and cached. Each later system validates its own tables in its
# own tests; problems() checks what every table must satisfy plus rarity.

const ROOT := "res://assets/data/"
const TIERS := ["thuong", "tot", "hiem", "quy", "huyen_thoai"]

const Items = preload("res://game/life/shops/Items.gd")

static var _cache: Dictionary = {}


static func table(name: String) -> Dictionary:
	if _cache.has(name):
		return _cache[name]
	var path := ROOT + name + ".json"
	var out: Dictionary = {}
	if FileAccess.file_exists(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary:
			out = parsed
		else:
			push_error("DataStore: %s is not a JSON object" % path)
	_cache[name] = out
	return out


static func clear_cache() -> void:
	_cache.clear()
	load("res://game/core/StoryRules.gd").reload() # it caches the stories and their quests


static func names() -> Array[String]:
	var out: Array[String] = []
	_scan("", out)
	out.sort()
	return out


static func _scan(sub: String, out: Array[String]) -> void:
	var d := DirAccess.open(ROOT + sub)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".json"):
			out.append(sub + f.get_basename())
	for dir in d.get_directories():
		_scan(sub + dir + "/", out)


static func tier_ids() -> Array[String]:
	var out: Array[String] = []
	for t in table("rarity").get("tiers", []):
		out.append(str(t.get("id", "")))
	return out


static func material_name(id: String) -> String:
	return str(table("materials").get("items", {}).get(id, {}).get("name", id))


static func problems() -> Array[String]:
	var out: Array[String] = []
	for n in names():
		var path := ROOT + n + ".json"
		if not (JSON.parse_string(FileAccess.get_file_as_string(path)) is Dictionary):
			out.append("%s: not a JSON object" % path)
	if tier_ids() != TIERS:
		out.append("rarity: tiers must be %s" % str(TIERS))
	for t in table("rarity").get("tiers", []):
		if float(t.get("weight", 0)) <= 0.0:
			out.append("rarity: %s has no weight" % str(t.get("id")))
		if not Color.html_is_valid(str(t.get("color", ""))):
			out.append("rarity: %s colour %s" % [str(t.get("id")), str(t.get("color"))])
	var pity: Dictionary = table("rarity").get("pity", {})
	if int(pity.get("after", 0)) <= 0 or not (str(pity.get("min_tier", "")) in TIERS):
		out.append("rarity: pity needs after > 0 and a known min_tier")
	for id in table("materials").get("items", {}):
		var m: Dictionary = table("materials").items[id]
		if str(m.get("name", "")) == "" or not (str(m.get("rarity", "")) in TIERS):
			out.append("materials: %s needs a name and a known rarity" % id)
	out.append_array(_quest_problems())
	out.append_array(_story_problems())
	out.append_array(hint_problems_in(table("hints"), quest_ids()))
	out.append_array(_puzzle_problems())
	out.append_array(_chest_problems())
	out.append_array(_album_problems())
	out.append_array(_diary_problems())
	out.append_array(_base_problems())
	out.append_array(_crafts_problems())
	return out


# The keys each puzzle kind needs in every tier (PuzzleRules has no defaults).
# Numbers > 0, except false_clues >= 0.
const PUZZLE_KEYS := {
	"khoa_so": ["digits", "false_clues"],
	"canh_nhip": ["pins", "speed", "window"],
	"chuong_da": ["bells", "length"],
	"noi_ong": ["size"],
}
const PuzzleKhoaSo = preload("res://game/core/puzzles/KhoaSo.gd")


# Problems in a puzzles table (see puzzles.json): every kind has a name, a tier
# thuong, known tiers, and per tier the keys of PUZZLE_KEYS as numbers (whole
# for counts). khoa_so: digits + false_clues <= the number of clue wordings;
# canh_nhip: the pins' marks fit in 0.15..0.85 at 2 windows apart.
static func puzzle_problems_in(t: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var kinds = t.get("kinds")
	if not (kinds is Dictionary) or (kinds as Dictionary).is_empty():
		out.append("puzzles: kinds must be a non-empty object")
		return out
	for k in kinds:
		var d = kinds[k]
		if not (d is Dictionary) or str(d.get("name", "")) == "":
			out.append("puzzles: %s needs a name" % k)
			continue
		var tiers = d.get("tiers")
		if not (tiers is Dictionary) or not (tiers.get("thuong") is Dictionary):
			out.append("puzzles: %s needs a tier thuong" % k)
			continue
		# AR3 (G7): every kind declares all five tiers, so a chest tier can
		# never be missing silently (AC-17.4)
		for tier in TIERS:
			if tier != "thuong" and not (tiers.get(tier) is Dictionary):
				out.append("puzzles: %s needs a tier %s" % [k, tier])
		for tier in tiers:
			if not (tier in TIERS) or not (tiers[tier] is Dictionary):
				out.append("puzzles: %s has a bad tier %s" % [k, str(tier)])
				continue
			var e: Dictionary = tiers[tier]
			var before := out.size()
			for key in PUZZLE_KEYS.get(k, e.keys()):
				var v = e.get(key)
				var ok: bool = (v is int or v is float) and is_finite(float(v))
				if ok and key == "false_clues":
					ok = float(v) >= 0.0
				elif ok:
					ok = float(v) > 0.0
				if ok and key != "speed" and key != "window":
					ok = _is_whole(v)
				if not ok:
					out.append("puzzles: %s/%s/%s must be a %s" % [k, str(tier), str(key), "whole number >= 0" if key == "false_clues" else ("number > 0" if key == "speed" or key == "window" else "whole number > 0")])
			if k == "khoa_so" and out.size() == before:
				if int(e.digits) + int(e.false_clues) > PuzzleKhoaSo.TEMPLATES.size():
					out.append("puzzles: khoa_so/%s needs more clue wordings than exist (%d)" % [str(tier), PuzzleKhoaSo.TEMPLATES.size()])
			if k == "canh_nhip" and out.size() == before:
				if (int(e.pins) - 1) * 2.0 * float(e.window) > 0.70 + 0.000001:
					out.append("puzzles: canh_nhip/%s: %d marks do not fit 2 windows apart" % [str(tier), int(e.pins)])
	return out


# AR3 (G7): every kind a chest row references must have Rules
# (PuzzleRules.KINDS). The kinds declared ahead for G8/G9 have none yet and
# are harmless: no chest references them, and chest_puzzle never reaches them.
static func puzzle_rules_problems_in(t: Dictionary, chests: Dictionary, rules_kinds: Array) -> Array[String]:
	var out: Array[String] = []
	var kinds = t.get("kinds", {})
	var rows = chests.get("chests", {})
	if not (rows is Dictionary):
		return out
	for id in rows:
		var d = rows[id]
		if not (d is Dictionary):
			continue
		var k := str(d.get("puzzle", ""))
		if k != "" and kinds.has(k) and not (k in rules_kinds):
			out.append("puzzles: chest %s references kind '%s' without rules" % [str(id), k])
	return out


static func _puzzle_problems() -> Array[String]:
	var out := puzzle_problems_in(table("puzzles"))
	var rules = load("res://game/core/PuzzleRules.gd")
	out.append_array(puzzle_rules_problems_in(table("puzzles"), table("chests"), rules.kinds()))
	return out


const CAVE_META := "res://assets/cave2/floor1_meta.json"


# The id universe of the album's four item tabs (AC-06.4): Items.DATA ∪
# materials ∪ pages ∪ every id the loot tables grant.
static func _album_known_ids() -> Dictionary:
	var out := {}
	for id in Items.DATA:
		out[id] = true
	for id in table("materials").get("items", {}):
		out[id] = true
	for id in table("pages").get("pages", {}):
		out[id] = true
	var tables = table("loot_tables").get("tables", {})
	for tid in tables:
		for tier in tables[tid].get("tiers", {}):
			for e in tables[tid].tiers[tier]:
				if str(e.get("kind", "")) in ["item", "material", "page"]:
					out[str(e.get("id", ""))] = true
	return out


# Problems in album.json: A1-A9 of R1-ALBUM-DIARY-SPEC §1.9. AlbumRules is
# loaded on use (it preloads this script, like StoryRules does).
static func _album_problems() -> Array[String]:
	var rules = load("res://game/core/AlbumRules.gd")
	return rules.album_problems_in(table("album"), _album_known_ids())


# Problems in diary.json: DiaryRules.diary_problems_in (loaded on use for
# the same cyclic-preload reason).
static func _diary_problems() -> Array[String]:
	var rules = load("res://game/core/DiaryRules.gd")
	return rules.diary_problems_in(table("diary"))


# Problems in base.json (US-11, ADR-07, R2-G1): the levels are whole numbers
# 1..5 with no gap from 1, each level a whole xu price > 0 and at least one
# material that exists in materials.json with a whole amount > 0 — no dangling
# id, no doubled id (an object's keys are unique; the check stays so a schema
# change to a list cannot lose it). R2-G4 adds the treasure_spots check
# below (exactly one spot per mountain chest).
static func base_problems_in(t: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var levels = t.get("levels")
	if not (levels is Dictionary) or (levels as Dictionary).is_empty():
		out.append("base: levels must be a non-empty object")
		return out
	var top := 0
	for k in levels:
		var ks := str(k) # JSON keys arrive as strings
		if not ks.is_valid_int() or int(ks) < 1 or int(ks) > 5:
			out.append("base: level %s must be a whole number in 1..5" % ks)
			continue
		top = maxi(top, int(ks))
		var d = levels[k]
		if not (d is Dictionary):
			out.append("base: level %s must be an object" % ks)
			continue
		if not _is_whole(d.get("xu")) or int(d.get("xu", 0)) <= 0:
			out.append("base: level %s needs a whole xu price > 0" % ks)
		var mats = d.get("materials")
		if not (mats is Dictionary) or (mats as Dictionary).is_empty():
			out.append("base: level %s needs at least one material" % ks)
		else:
			for id in mats:
				if not (str(id) in table("materials").get("items", {})):
					out.append("base: level %s material %s is not in materials.json" % [ks, str(id)])
				if not _is_whole(mats[id]) or int(mats[id]) <= 0:
					out.append("base: level %s material %s needs a whole amount > 0" % [ks, str(id)])
	for n in range(1, top + 1):
		if not levels.has(str(n)) and not levels.has(n):
			out.append("base: level %d is missing - no gaps from level 1" % n)
	out.append_array(_treasure_spot_problems_in(t))
	return out


# Problems in base.json's treasure_spots (R2-G4, AC-14.2/14.3): exactly one
# spot per mountain treasure chest (the count TreasureRules owns), each a
# plain unique id with an area name and finite map coordinates - the map can
# never carry more than 3 pins and never two pins on one chest.
static func _treasure_spot_problems_in(t: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var spots = t.get("treasure_spots")
	var n := 3
	var rules = load("res://game/life/shops/TreasureRules.gd")
	if rules != null:
		n = int(rules.count())
	if not (spots is Array) or (spots as Array).size() != n:
		out.append("base: treasure_spots must be an array of exactly %d spots" % n)
		return out
	var ids := {}
	var chests := {}
	for s in spots:
		if not (s is Dictionary):
			out.append("base: a treasure spot must be an object")
			continue
		var id := str(s.get("id", ""))
		if not _plain_id(id):
			out.append("base: treasure spot id '%s' is not a plain id" % id)
		if ids.has(id):
			out.append("base: treasure spot id '%s' is doubled" % id)
		ids[id] = true
		if str(s.get("area", "")) == "":
			out.append("base: treasure spot '%s' needs an area name" % id)
		for k in ["x", "z"]:
			var v = s.get(k)
			if not ((v is int or v is float) and is_finite(float(v))):
				out.append("base: treasure spot '%s' needs a finite %s" % [id, k])
		var ch = s.get("chest")
		if not _is_whole(ch) or int(ch) < 0 or int(ch) >= n:
			out.append("base: treasure spot '%s' chest must be a whole number 0..%d" % [id, n - 1])
		elif chests.has(int(ch)):
			out.append("base: treasure spot '%s' reuses chest %d" % [id, int(ch)])
		chests[int(ch)] = true
	return out


static func _base_problems() -> Array[String]:
	return base_problems_in(table("base"))


# Problems in a crafts table (see crafts.json - R2-G2): workshop_level a
# whole number in 1..5, every recipe a plain id with a name, a result item
# Items knows, a whole yield >= 1, a min_base the workshop's own door can
# actually open (>= workshop_level) and a non-empty material list of real
# materials.json ids with whole amounts > 0 — no dangling reference survives
# to runtime (AC-12.5: the panel skips a broken recipe instead of crashing).
static func crafts_problems_in(t: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var wl = t.get("workshop_level")
	if not _is_whole(wl) or int(wl) < 1 or int(wl) > 5:
		out.append("crafts: workshop_level must be a whole number in 1..5")
	var wl_int := clampi(int(wl), 1, 5) if _is_whole(wl) else 1
	var rows = t.get("recipes")
	if not (rows is Dictionary) or (rows as Dictionary).is_empty():
		out.append("crafts: recipes must be a non-empty object")
		return out
	for id in rows:
		if not _plain_id(str(id)):
			out.append("crafts: recipe id %s is not a plain id" % str(id))
			continue
		var d = rows[id]
		if not (d is Dictionary):
			out.append("crafts: recipe %s must be an object" % str(id))
			continue
		if str(d.get("name", "")) == "":
			out.append("crafts: recipe %s needs a name" % str(id))
		if not Items.has(str(d.get("result", ""))):
			out.append("crafts: recipe %s result %s is not a known item" % [str(id), str(d.get("result", ""))])
		if d.has("n") and (not _is_whole(d.get("n")) or int(d.get("n", 0)) < 1):
			out.append("crafts: recipe %s needs a whole yield >= 1" % str(id))
		if not _is_whole(d.get("min_base")) or int(d.get("min_base", 0)) < wl_int or int(d.get("min_base", 0)) > 5:
			out.append("crafts: recipe %s min_base must be a whole number in %d..5 (the workshop's own door included)" % [str(id), wl_int])
		var mats = d.get("materials")
		if not (mats is Dictionary) or (mats as Dictionary).is_empty():
			out.append("crafts: recipe %s needs at least one material" % str(id))
		else:
			for mid in mats:
				if not (str(mid) in table("materials").get("items", {})):
					out.append("crafts: recipe %s material %s is not in materials.json" % [str(id), str(mid)])
				if not _is_whole(mats[mid]) or int(mats[mid]) <= 0:
					out.append("crafts: recipe %s material %s needs a whole amount > 0" % [str(id), str(mid)])
	return out


static func _crafts_problems() -> Array[String]:
	return crafts_problems_in(table("crafts"))


static func _chest_problems() -> Array[String]:
	var meta := {}
	if FileAccess.file_exists(CAVE_META):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(CAVE_META))
		if parsed is Dictionary:
			meta = parsed
	return chest_problems_in(table("chests"), table("pages"), table("puzzles"), table("loot_tables"), meta)


static func _plain_id(id: String) -> bool:
	return id != "" and not id.contains("/") and not id.contains("|") and not id.begins_with("_")


# Problems in chests.json + pages.json: lock_seconds a whole number > 0; each
# chest has a plain id, a puzzle kind that puzzles.json has, a known tier, and
# (when the cave meta is given) the same id and tier as an anchors.chests row
# of it, every meta chest present; each page has a name, a whole need >= 1 and
# an unlock id; every page the loot tables grant exists.
static func chest_problems_in(chests: Dictionary, pages: Dictionary, puzzles: Dictionary, loot: Dictionary, meta := {}) -> Array[String]:
	var out: Array[String] = []
	var lock = chests.get("lock_seconds")
	if not (lock is int or lock is float) or not _is_whole(lock) or int(lock) <= 0:
		out.append("chests: lock_seconds must be a whole number > 0")
	var rows = chests.get("chests")
	if not (rows is Dictionary) or (rows as Dictionary).is_empty():
		out.append("chests: chests must be a non-empty object")
		rows = {}
	var kinds = puzzles.get("kinds", {})
	for id in rows:
		var d = rows[id]
		if not _plain_id(str(id)):
			out.append("chests: bad chest id '%s'" % str(id))
		if not (d is Dictionary):
			out.append("chests: %s is not an object" % str(id))
			continue
		if not (kinds is Dictionary and kinds.has(str(d.get("puzzle", "")))):
			out.append("chests: %s has an unknown puzzle '%s'" % [str(id), str(d.get("puzzle", ""))])
		if not (str(d.get("tier", "")) in TIERS):
			out.append("chests: %s has an unknown tier '%s'" % [str(id), str(d.get("tier", ""))])
		var fixed = d.get("pages", {})
		if not (fixed is Dictionary):
			out.append("chests: %s pages must be an object" % str(id))
		else:
			for pid in fixed:
				if not (pages.get("pages", {}) is Dictionary and pages.get("pages", {}).has(str(pid))):
					out.append("chests: %s grants an unknown page '%s'" % [str(id), str(pid)])
				elif not _is_whole(fixed[pid]) or int(fixed[pid]) < 1:
					out.append("chests: %s page %s needs a whole count >= 1" % [str(id), str(pid)])
	var anchors = meta.get("anchors", {}).get("chests") if meta.get("anchors") is Dictionary else null
	if anchors is Array:
		var seen := {}
		for a in anchors:
			if not (a is Dictionary):
				continue
			var aid := str(a.get("id", ""))
			seen[aid] = true
			if not rows.has(aid):
				out.append("chests: the cave meta has chest %s but chests.json does not" % aid)
			elif rows[aid] is Dictionary and str(rows[aid].get("tier", "")) != str(a.get("tier", "")):
				out.append("chests: %s tier %s differs from the cave meta (%s)" % [aid, str(rows[aid].get("tier", "")), str(a.get("tier", ""))])
		for id in rows:
			if not seen.has(str(id)):
				out.append("chests: %s is not a chest of the cave meta" % str(id))
	var plist = pages.get("pages", {})
	if not (plist is Dictionary):
		out.append("pages: pages must be an object")
		plist = {}
	for id in plist:
		var p = plist[id]
		if not _plain_id(str(id)):
			out.append("pages: bad page id '%s'" % str(id))
		if not (p is Dictionary):
			out.append("pages: %s is not an object" % str(id))
			continue
		if str(p.get("name", "")) == "":
			out.append("pages: %s needs a name" % str(id))
		if not _is_whole(p.get("need")) or int(p.get("need")) < 1:
			out.append("pages: %s needs a whole need >= 1" % str(id))
		if not _plain_id(str(p.get("unlock", ""))):
			out.append("pages: %s needs an unlock id" % str(id))
	for tid in loot.get("tables", {}):
		for tier in loot.tables[tid].get("tiers", {}):
			for e in loot.tables[tid].tiers[tier]:
				if str(e.get("kind", "")) == "page" and not plist.has(str(e.get("id", ""))):
					out.append("loot_tables: %s/%s grants an unknown page '%s'" % [tid, tier, str(e.get("id", ""))])
	return out


const _QUEST_STEP_TYPES := ["talk", "go_to", "collect", "deliver", "subdue", "solve", "win"]
const _QUEST_REPEATS := ["once", "daily", "season"]
const _REWARD_KINDS := ["xu", "item", "material", "page", "stamp", "xp"]


# Every table quests/*: see quest_problems_in.
static func _quest_problems() -> Array[String]:
	var tables := {}
	for n in names():
		if n.begins_with("quests/"):
			tables[n] = table(n)
	return quest_problems_in(tables)


static func _is_whole(v) -> bool:
	return v is int or (v is float and v == floorf(v))


# Problems in quest tables ({table name: table}): ids unique across all of them,
# each quest has a title, giver, valid steps and rewards, and requires.done
# points at real quests. Rewards: known kind, existing item / material id,
# whole amount >= 1. collect / deliver: an existing item and a whole n >= 1;
# deliver, talk and go_to need a target.
static func quest_problems_in(tables: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var seen := {} # id -> table name
	var quests: Array = [] # [table, quest]
	for n in tables:
		var list = tables[n].get("quests")
		if not (list is Array):
			out.append("%s: quests must be an array" % n)
			continue
		for d in list:
			if not (d is Dictionary):
				out.append("%s: a quest is not an object" % n)
				continue
			var id := str(d.get("id", ""))
			if id == "" or id.contains("/") or id.contains("|"):
				out.append("%s: quest with a bad id '%s'" % [n, id])
				continue
			if seen.has(id):
				out.append("%s: duplicate quest id %s (also in %s)" % [n, id, seen[id]])
				continue
			seen[id] = n
			quests.append([n, d])
	var materials = table("materials").get("items", {})
	for pair in quests:
		var n: String = pair[0]
		var d: Dictionary = pair[1]
		var id := str(d.id)
		if str(d.get("title", "")) == "" or str(d.get("giver", "")) == "":
			out.append("%s: %s needs a title and a giver" % [n, id])
		if not (str(d.get("repeat", "once")) in _QUEST_REPEATS):
			out.append("%s: %s has an unknown repeat" % [n, id])
		var steps = d.get("steps")
		if not (steps is Array) or (steps as Array).is_empty():
			out.append("%s: %s needs steps" % [n, id])
		else:
			for st in steps:
				if not (st is Dictionary) or not (str(st.get("type", "")) in _QUEST_STEP_TYPES):
					out.append("%s: %s has a step with an unknown type" % [n, id])
					continue
				var type := str(st.get("type"))
				if type == "collect" or type == "deliver":
					var item := str(st.get("item", ""))
					if not Items.has(item):
						out.append("%s: %s %s step names an unknown item '%s'" % [n, id, type, item])
					if not _is_whole(st.get("n")) or int(st.get("n")) < 1:
						out.append("%s: %s %s step needs a whole n >= 1" % [n, id, type])
				if st.has("tag") and (type != "subdue" or not (st.tag is String) or str(st.tag) == ""):
					out.append("%s: %s %s step: tag is a text on a subdue step only" % [n, id, type])
				if type in ["deliver", "talk", "go_to"] and str(st.get("target", "")) == "":
					out.append("%s: %s %s step needs a target" % [n, id, type])
		var rewards = d.get("rewards")
		if not (rewards is Array):
			out.append("%s: %s rewards must be an array" % [n, id])
		else:
			_reward_problems(n, id, "reward", rewards, materials, out)
		if d.has("on_accept"): # what the quest hands over when it is taken: same shape as rewards
			if not (d.on_accept is Array):
				out.append("%s: %s on_accept must be an array" % [n, id])
			else:
				_reward_problems(n, id, "on_accept", d.on_accept, materials, out)
		var req = d.get("requires", {})
		if req is Dictionary:
			for other in req.get("done", []):
				if not seen.has(str(other)):
					out.append("%s: %s requires unknown quest %s" % [n, id, str(other)])
	return out


# The {kind, id, n} lists of a quest (rewards, on_accept): known kind, an existing
# item / material, a whole n >= 1.
static func _reward_problems(table_name: String, id: String, label: String, list: Array, materials, out: Array[String]) -> void:
	for r in list:
		if not (r is Dictionary):
			out.append("%s: %s has a %s that is not an object" % [table_name, id, label])
			continue
		var kind := str(r.get("kind", ""))
		if not (kind in _REWARD_KINDS):
			out.append("%s: %s has a %s of unknown kind '%s'" % [table_name, id, label, kind])
		elif kind == "item" and not Items.has(str(r.get("id", ""))):
			out.append("%s: %s %s names an unknown item '%s'" % [table_name, id, label, str(r.get("id", ""))])
		elif kind == "material" and not (materials is Dictionary and materials.has(str(r.get("id", "")))):
			out.append("%s: %s %s names an unknown material '%s'" % [table_name, id, label, str(r.get("id", ""))])
		if not _is_whole(r.get("n")) or int(r.get("n")) < 1:
			out.append("%s: %s %s amount must be a whole number >= 1" % [table_name, id, label])


# Every quest id the game can have: the quests/* tables (test-only ones only when
# asked) and the quests generated from the stories.
static func quest_ids(include_test := false) -> Dictionary:
	var out := {}
	for n in names():
		if n.begins_with("quests/"):
			if bool(table(n).get("test_only", false)) and not include_test:
				continue
			for q in table(n).get("quests", []):
				if q is Dictionary and str(q.get("id", "")) != "":
					out[str(q.id)] = true
	var rules = load("res://game/core/StoryRules.gd")
	for id in rules.quest_defs(include_test):
		out[str(id)] = true
	return out


# Problems in the hints table: every quest id a tier's `when` names (quest_active,
# quest_done) is a real quest.
static func hint_problems_in(hints: Dictionary, known_quests: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var topics = hints.get("topics", {})
	if not (topics is Dictionary):
		return out
	for tid in topics:
		var tiers = topics[tid].get("tiers", []) if topics[tid] is Dictionary else []
		if not (tiers is Array):
			continue
		for t in tiers:
			var when = t.get("when", {}) if t is Dictionary else {}
			if not (when is Dictionary):
				continue
			for key in ["quest_active", "quest_done"]:
				if when.has(key) and not known_quests.has(str(when[key])):
					out.append("hints: %s has a tier with %s '%s', which is not a quest" % [str(tid), key, str(when[key])])
	return out


# Every table stories/*: see story_problems_in. StoryRules is loaded on use:
# it preloads this script.
static func _story_problems() -> Array[String]:
	var tables := {}
	for n in names():
		if n.begins_with("stories/"):
			tables[n] = table(n)
	return story_problems_in(tables)


# Problems in story tables ({table name: table}): the format (StoryRules.validate),
# the id matching the file name, the generated quests passing the quest checks,
# the last step's rewards naming real items / materials, and requires pointing
# at real quests and stories.
static func story_problems_in(tables: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var rules = load("res://game/core/StoryRules.gd")
	var quest_ids := {}
	var test_ids := {} # quests and stories that exist only for tests
	for n in names():
		if n.begins_with("quests/"):
			for q in table(n).get("quests", []):
				if q is Dictionary:
					quest_ids[str(q.get("id", ""))] = true
					if bool(table(n).get("test_only", false)):
						test_ids[str(q.get("id", ""))] = true
	var story_ids := {}
	var generated := {} # table name -> {"quests": [...]}
	for n in tables:
		var t: Dictionary = tables[n]
		story_ids[str(t.get("id", ""))] = true
		var quests: Array = rules.quest_defs_of(t)
		generated[n] = {"quests": quests}
		if bool(t.get("test_only", false)):
			test_ids[str(t.get("id", ""))] = true
		for q in quests:
			quest_ids[str(q.id)] = true
			if bool(t.get("test_only", false)):
				test_ids[str(q.id)] = true
	for n in tables:
		var t: Dictionary = tables[n]
		var base: String = n.get_slice("/", n.get_slice_count("/") - 1)
		for p in rules.validate(t):
			out.append("%s: %s" % [n, p])
		if str(t.get("id", "")) != base:
			out.append("%s: id '%s' must match the file name" % [n, str(t.get("id", ""))])
		for p in quest_problems_in({n: generated[n]}):
			out.append(p)
		# the last step's rewards go through the same reward checks as a quest's
		var steps = t.get("steps", [])
		if steps is Array and not (steps as Array).is_empty() and steps[-1] is Dictionary and steps[-1].get("rewards") is Array:
			var fake := {"id": "story_rewards", "title": "x", "giver": "story", "steps": [{"type": "talk", "target": "me"}], "rewards": steps[-1].rewards}
			for p in quest_problems_in({n: {"quests": [fake]}}):
				out.append(p)
		var req = t.get("requires", {})
		if req is Dictionary:
			var real: bool = not bool(t.get("test_only", false))
			for q in req.get("done_quests", []):
				if not quest_ids.has(str(q)):
					out.append("%s: requires unknown quest %s" % [n, str(q)])
				elif real and test_ids.has(str(q)):
					out.append("%s: requires the test-only quest %s" % [n, str(q)])
			for s in req.get("stories_done", []):
				if not story_ids.has(str(s)):
					out.append("%s: requires unknown story %s" % [n, str(s)])
				elif real and test_ids.has(str(s)):
					out.append("%s: requires the test-only story %s" % [n, str(s)])
	return out

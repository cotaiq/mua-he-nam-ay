extends RefCounted
# game/core/PuzzleRules.gd: the cave chests' mini-games as pure rules (plan 4b).
# Same params + seed parts give the same puzzle (SeededRng only). A puzzle keeps
# its solution under keys starting with "_"; the handler strips those before the
# puzzle goes to the UI. Difficulty per rarity tier lives in assets/data/puzzles.json.

const DataStore = preload("res://game/core/DataStore.gd")
const SeededRng = preload("res://game/core/SeededRng.gd")

const KINDS := {
	"khoa_so": preload("res://game/core/puzzles/KhoaSo.gd"),
	"canh_nhip": preload("res://game/core/puzzles/CanhNhip.gd"),
	"chuong_da": preload("res://game/core/puzzles/ChuongDa.gd"),
	"noi_ong": preload("res://game/core/puzzles/NoiOng.gd"),
}
const TIER_ORDER := ["thuong", "tot", "hiem", "quy", "huyen_thoai"]


static func kinds() -> Array:
	return KINDS.keys()


# The tier a request resolves to: the tier itself, else the lowest tier the
# kind has. "" for an unknown kind.
static func resolved_tier(kind: String, tier: String) -> String:
	var tiers = DataStore.table("puzzles").get("kinds", {}).get(kind, {}).get("tiers")
	if not (tiers is Dictionary):
		return ""
	if tiers.get(tier) is Dictionary:
		return tier
	for t in TIER_ORDER:
		if tiers.get(t) is Dictionary:
			return t
	return ""


# The tier's table entry (a copy); {} for an unknown kind. No defaults here:
# DataStore.problems() requires the keys each kind needs.
static func params(kind: String, tier: String) -> Dictionary:
	var t := resolved_tier(kind, tier)
	if t == "":
		return {}
	return (DataStore.table("puzzles").kinds[kind].tiers[t] as Dictionary).duplicate(true)


# {} for an unknown kind or a table entry missing a key (push_error). "kind" and
# "tier" (the resolved one) are added; "_" keys are kept.
static func generate(kind: String, tier: String, seed_parts: Array) -> Dictionary:
	if not KINDS.has(kind):
		return {}
	var p := params(kind, tier)
	for key in DataStore.PUZZLE_KEYS.get(kind, []):
		if not p.has(key):
			push_error("PuzzleRules: puzzles.json %s/%s lacks '%s'" % [kind, tier, key])
			return {}
	if p.is_empty():
		return {}
	var rng := SeededRng.rng(seed_parts)
	var out: Dictionary = KINDS[kind].generate(p, rng)
	if out.is_empty():
		return {}
	out["kind"] = kind
	out["tier"] = resolved_tier(kind, tier)
	return out


static func verify(puzzle: Dictionary, answer) -> bool:
	var kind := str(puzzle.get("kind", ""))
	if not KINDS.has(kind):
		return false
	return KINDS[kind].verify(puzzle, answer)

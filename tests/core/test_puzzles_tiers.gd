extends "res://tests/TestCase.gd"
# G7 (AR3, ADR-08): five tiers for all twelve kinds, resolved_tier without a
# fallback, chests that refuse a missing tier with no_tier, and the old three
# tiers still generating exactly as before (AC-17.4/17.5, E8).

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const ChestActions = preload("res://game/core/actions/ChestActions.gd")
const PuzzleRules = preload("res://game/core/PuzzleRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")

const NEW_KINDS := ["ghep_tranh", "me_cung_bi", "can_dia_da", "ghep_chu",
	"guong_dan_sang", "thap_ha_noi", "o_an_quan", "sokoban"]
const SEED := 4242


func _svc():
	var s = LocalService.new().setup(CoreState.new(), Inventory.new())
	s.state.set_at("profile/seed", SEED)
	ChestActions.register(s)
	return s


func _answer(p: Dictionary):
	for k in ["_solution", "_targets", "_sequence"]:
		if p.has(k):
			return p[k]
	return null


# A five-tier kind with valid keys, to craft tables with (khoa_so).
func _full_khoa_so() -> Dictionary:
	return {"name": "x", "tiers": {
		"thuong": {"digits": 3, "false_clues": 0}, "tot": {"digits": 3, "false_clues": 0},
		"hiem": {"digits": 3, "false_clues": 0}, "quy": {"digits": 3, "false_clues": 0},
		"huyen_thoai": {"digits": 3, "false_clues": 0}}}


func test_all_kinds_declare_five_tiers() -> void:
	DataStore.clear_cache()
	var kinds: Dictionary = DataStore.table("puzzles").kinds
	check(kinds.size() == 12, "twelve kinds declared (got %d)" % kinds.size())
	for k in kinds:
		for tier in DataStore.TIERS:
			check(kinds[k].tiers.get(tier) is Dictionary, "%s has tier %s" % [k, tier])
	check(DataStore.problems().is_empty(), "shipped tables have no problems")
	var g := _full_khoa_so()
	g.tiers.erase("quy")
	var missing := {"kinds": {"khoa_so": g}}
	check(not DataStore.puzzle_problems_in(missing).is_empty(), "a kind without quy is a problem")


func test_new_kinds_wait_for_their_rules() -> void:
	for k in NEW_KINDS:
		check(not (k in PuzzleRules.kinds()), "%s has no rules yet" % k)
		check(PuzzleRules.generate(k, "tot", [1, "g7", 0]).is_empty(), "%s does not generate" % k)
		check(PuzzleRules.params(k, "quy").is_empty(), "%s quy params stay empty" % k)
	var puzzles := {"kinds": {"ghep_tranh": _full_khoa_so()}}
	var chests := {"lock_seconds": 60, "chests": {"c9": {"puzzle": "ghep_tranh", "tier": "tot"}}}
	check(not DataStore.puzzle_rules_problems_in(puzzles, chests, PuzzleRules.kinds()).is_empty(),
		"a chest on a kind without rules is a problem")
	DataStore.clear_cache()
	check(DataStore.puzzle_rules_problems_in(DataStore.table("puzzles"), DataStore.table("chests"), PuzzleRules.kinds()).is_empty(),
		"the shipped chests all reference kinds with rules")


func test_resolved_tier_is_exact() -> void:
	check(PuzzleRules.resolved_tier("khoa_so", "quy") == "quy", "quy resolves to quy (AC-17.5)")
	check(PuzzleRules.resolved_tier("noi_ong", "huyen_thoai") == "huyen_thoai", "huyen_thoai resolves")
	check(PuzzleRules.resolved_tier("ghep_chu", "quy") == "quy", "a new kind's tier resolves")
	check(PuzzleRules.resolved_tier("khoa_so", "khong_co") == "", "a missing tier is never lowered")
	check(PuzzleRules.resolved_tier("khong_co_kind", "tot") == "", "an unknown kind is empty")


# Puts a tier on chest c1 for one test, on a private table copy of the cache.
func _c1_tier(tier: String) -> void:
	DataStore.clear_cache()
	(DataStore.table("chests").chests["c1"] as Dictionary)["tier"] = tier


func test_chest_refuses_a_missing_tier() -> void:
	_c1_tier("khong_co_bac")
	var s = _svc()
	var r: Dictionary = s.request_now("chest_puzzle", {"id": "c1"})
	check(not r.ok and str(r.get("error", "")) == "no_tier", "chest_puzzle: no_tier, not a lower puzzle (E8)")
	var t: Dictionary = s.request_now("chest_try", {"id": "c1", "answer": [0, 0, 0, 0]})
	check(not t.ok and str(t.get("error", "")) == "no_tier", "chest_try: no_tier too")
	check(t.get("apply", false) != true, "no state is written")
	check(s.state.get_at("profile/flags/chests/c1", null) == null, "the chest stays untouched")
	DataStore.clear_cache()


func test_chest_quy_serves_the_quy_puzzle() -> void:
	_c1_tier("quy")
	var s = _svc()
	var r: Dictionary = s.request_now("chest_puzzle", {"id": "c1"})
	check(r.ok, "a quy chest opens its puzzle")
	check(str(r.puzzle.get("tier", "")) == "quy", "the puzzle's tier is quy, read from the service reply")
	check(int(r.puzzle.length) == int(PuzzleRules.params("chuong_da", "quy").length), "the quy row drives the puzzle")
	DataStore.clear_cache()


func test_old_tiers_stay_deterministic() -> void:
	for kind in PuzzleRules.kinds():
		for tier in ["thuong", "tot", "hiem"]:
			var a := PuzzleRules.generate(kind, tier, [SEED, "g7", 0])
			var b := PuzzleRules.generate(kind, tier, [SEED, "g7", 0])
			var c := PuzzleRules.generate(kind, tier, [SEED, "g7", 1])
			check(not a.is_empty() and a == b, "%s/%s: same seed, same puzzle" % [kind, tier])
			check(a != c, "%s/%s: a new attempt is a new puzzle" % [kind, tier])
			check(str(a.get("tier", "")) == tier, "%s/%s: the tier is exact" % [kind, tier])
			check(PuzzleRules.verify(a, _answer(a)), "%s/%s: the stored answer still verifies" % [kind, tier])

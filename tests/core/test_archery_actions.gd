extends "res://tests/TestCase.gd"

const ArcheryActions = preload("res://game/core/actions/ArcheryActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


func _svc():
	var inv = Inventory.new()
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 1
	ArcheryActions.register(s)
	return s


func _xu(r: Dictionary) -> int:
	var n := 0
	for e in r.events:
		if e.type == "grant" and e.kind == "xu":
			n += int(e.n)
	return n


func test_clamp_and_record() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("archery_result", {"challenge": "tinh", "score": 999})
	check(r.ok, "accepted")
	check(int(ArcheryActions.best(s, "tinh").best) == 100, "score clamped to the max")
	r = s.request_now("archery_result", {"challenge": "tinh", "score": 50})
	check(int(ArcheryActions.best(s, "tinh").best) == 100, "record never drops")
	check(str(ArcheryActions.best(s, "tinh").medal) == "vang", "medal kept")
	check(not s.request_now("archery_result", {"challenge": "xx", "score": 1}).ok, "unknown challenge refused")


func test_medal_rewards_once() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("archery_result", {"challenge": "tinh", "score": 76})
	check(_xu(r) == 30, "bronze + silver paid together the first time (10 + 20)")
	r = s.request_now("archery_result", {"challenge": "tinh", "score": 80})
	check(_xu(r) == 0, "silver again pays nothing")
	r = s.request_now("archery_result", {"challenge": "tinh", "score": 95})
	check(_xu(r) == 40, "gold pays its own 40")


func test_horn_bow_after_four_golds() -> void:
	var s = _svc()
	for c in ["tinh", "lac", "gio"]:
		s.request_now("archery_result", {"challenge": c, "score": 100})
	check(not ("cung_sung" in s.state.get_at("profile/unlocks", [])), "not yet")
	s.request_now("archery_result", {"challenge": "bong", "score": 53})
	check("cung_sung" in s.state.get_at("profile/unlocks", []), "four golds unlock the horn bow")
	check(s.inventory.has("cung_sung"), "the bow is in the bag")
	var r: Dictionary = s.request_now("archery_result", {"challenge": "bong", "score": 53})
	var again := false
	for e in r.events:
		if e.type == "unlock":
			again = true
	check(not again, "unlocked only once")

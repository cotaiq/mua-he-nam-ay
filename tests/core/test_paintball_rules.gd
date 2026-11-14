extends "res://tests/TestCase.gd"

const PaintballRules = preload("res://game/core/PaintballRules.gd")
const PaintballActions = preload("res://game/core/actions/PaintballActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


func _m(mode: String) -> Dictionary:
	return PaintballRules.new_match(mode, ["p", "ti", "hoa", "teo"], ["b1", "b2", "b3", "b4"])


func test_elimination() -> void:
	var m := _m("loai")
	for id in ["b1", "b2", "b3"]:
		PaintballRules.hit(m, id, "p")
	check(PaintballRules.winner(m) == -1, "still one blue left")
	PaintballRules.hit(m, "b4", "ti")
	check(PaintballRules.winner(m) == 0 and bool(m.over), "red wins when blue is out")
	check(int(m.hits.p) == 3, "hits counted for the shooter")
	m = _m("loai")
	PaintballRules.hit(m, "p", "b1")
	PaintballRules.tick(m, 999.0)
	check(PaintballRules.winner(m) == 1, "at the bell the bigger team wins")
	m = _m("loai")
	PaintballRules.tick(m, 999.0)
	check(PaintballRules.winner(m) == 2, "even teams at the bell: a draw")


func test_flag() -> void:
	var m := _m("co")
	check(PaintballRules.flag_pick(m, "b2"), "blue picks the flag")
	check(not PaintballRules.flag_pick(m, "p"), "one carrier at a time")
	PaintballRules.hit(m, "b2", "p")
	check(str(m.flag.holder) == "", "a hit carrier drops it")
	check(PaintballRules.flag_pick(m, "p"), "red picks it up")
	check(PaintballRules.flag_score(m, "p") and PaintballRules.winner(m) == 0, "carried to the other base: red wins")


func test_hill() -> void:
	var m := _m("doi")
	PaintballRules.hill_tick(m, {"p": true, "b1": true}, 10.0)
	check(PaintballRules.hill_points(m, 0) == 0 and PaintballRules.hill_points(m, 1) == 0, "contested ring scores nobody")
	PaintballRules.hill_tick(m, {"p": true, "ti": true}, 30.0)
	check(PaintballRules.hill_points(m, 0) == 30, "red alone scores")
	PaintballRules.hit(m, "p", "b1")
	check(not bool(m.alive.p), "hit: out")
	var back := PaintballRules.tick(m, 5.1)
	check(back.has("p") and bool(m.alive.p), "back in after the respawn time")
	PaintballRules.hill_tick(m, {"ti": true}, 30.0)
	check(PaintballRules.winner(m) == 0, "60 points wins")


func test_result_action() -> void:
	var s = LocalService.new().setup(CoreState.new(), Inventory.new())
	s.today = func() -> int: return 1
	PaintballActions.register(s)
	var xu := func(r: Dictionary) -> int:
		var n := 0
		for e in r.events:
			if e.type == "grant" and e.kind == "xu":
				n += int(e.n)
		return n
	check(not s.request_now("paintball_result", {"mode": "x"}).ok, "unknown mode refused")
	for i in 3:
		check(xu.call(s.request_now("paintball_result", {"mode": "loai", "won": true, "hits": 99})) == 20, "win %d paid" % i)
	check(xu.call(s.request_now("paintball_result", {"mode": "loai", "won": true, "hits": 1})) == 0, "fourth win today pays nothing")
	check(xu.call(s.request_now("paintball_result", {"mode": "co", "won": false, "hits": 2})) == 0, "a loss pays nothing")
	var rec := PaintballActions.record(s, "loai")
	check(int(rec.wins) == 4 and int(rec.best_hits) == 20, "record: wins counted, hits clamped to hits_max")


func test_gear_lent_and_taken_back() -> void:
	var s = LocalService.new().setup(CoreState.new(), Inventory.new())
	s.today = func() -> int: return 1
	PaintballActions.register(s)
	s.request_now("paintball_gear", {"give": true})
	s.request_now("paintball_gear", {"give": true})
	check(s.inventory.count("sung_son") == 1, "lent once")
	s.request_now("paintball_gear", {"give": false})
	check(not s.inventory.has("sung_son"), "taken back")
	check(s.request_now("paintball_gear", {"give": false}).ok, "taking back nothing is fine")

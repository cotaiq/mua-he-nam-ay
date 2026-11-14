extends "res://tests/TestCase.gd"
# F1/F2/F4: the service validates amounts, ids and state paths before it
# applies anything, and the whole request is atomic.

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Events = preload("res://game/core/Events.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


func _svc(inv = null):
	var s = LocalService.new().setup(CoreState.new(), inv)
	s.today = func() -> int: return 5
	s.register("noop", func(_svc, _p: Dictionary) -> Dictionary: return {"ok": true, "events": []})
	s.request_now("noop") # rolls the daily block to day 5 so later comparisons are stable
	return s


func _reg(s, events: Array) -> void:
	s.register("t", func(_svc, _p: Dictionary) -> Dictionary: return {"ok": true, "events": events})


func test_negative_spend_no_inventory() -> void:
	var s = _svc()
	s.state.set_at("profile/xu", 100)
	s.state.set_at("profile/materials/tre", 4)
	_reg(s, [Events.spend("xu", "", -500)])
	var r: Dictionary = s.request_now("t")
	check(not r.ok and r.error == "bad_amount", "negative xu spend refused (%s)" % r.error)
	check(int(s.state.get_at("profile/xu")) == 100, "xu unchanged")
	_reg(s, [Events.spend("material", "tre", -500)])
	r = s.request_now("t")
	check(not r.ok and r.error == "bad_amount", "negative material spend refused")
	check(int(s.state.get_at("profile/materials/tre")) == 4, "material unchanged")


func test_mixed_signs_with_inventory() -> void:
	var inv = Inventory.new()
	inv.coins = 200
	var s = _svc(inv)
	_reg(s, [Events.spend("xu", "", 100), Events.spend("xu", "", -100), Events.grant("item", "banh_mi", 1)])
	var r: Dictionary = s.request_now("t")
	check(not r.ok and r.error == "bad_amount", "mixed signs refused")
	check(inv.coins == 200 and inv.count("banh_mi") == 0, "nothing changed, no item")


func test_zero_grant_refused() -> void:
	var s = _svc()
	_reg(s, [Events.grant("material", "tre", 0)])
	var r: Dictionary = s.request_now("t")
	check(not r.ok and r.error == "bad_amount", "zero grant refused")
	_reg(s, [Events.grant("material", "tre", -3)])
	check(s.request_now("t").error == "bad_amount", "negative grant refused")
	check(s.state.get_at("profile/materials/tre") == null, "state unchanged")


func test_bad_ids() -> void:
	var s = _svc()
	var before: Dictionary = s.state.to_dict()
	for id in ["tre/x", "a|b", ""]:
		_reg(s, [Events.grant("material", id, 1)])
		var r: Dictionary = s.request_now("t")
		check(not r.ok and r.error == "bad_id", "material id [%s] refused" % id)
	_reg(s, [Events.grant("item", "khong_co", 1)])
	var r2: Dictionary = s.request_now("t")
	check(not r2.ok and r2.error == "bad_id", "unknown item refused")
	_reg(s, [Events.spend("page", "a/b", 1)])
	check(s.request_now("t").error == "bad_id", "page id with slash refused")
	check(s.state.to_dict() == before, "state unchanged")


func test_xu_stamp_xp_ignore_id() -> void:
	var s = _svc()
	_reg(s, [Events.grant("xu", "", 5), Events.grant("stamp", "", 2), Events.grant("xp", "", 3)])
	check(s.request_now("t").ok, "empty ids fine for xu/stamp/xp")


func test_add_and_set_allowed_prefixes() -> void:
	var s = _svc()
	_reg(s, [Events.add("daily/counters/board", 1), Events.add("quests/q1/progress", 2), Events.put("story/s1/step", 3),
		Events.put("profile/flags/seen", true), Events.add("profile/pity/gacha", 4), Events.put("season/claimed/r1", true),
		Events.put("profile/reputation", 7)])
	var r: Dictionary = s.request_now("t")
	check(r.ok, "allowed paths ok (%s)" % r.error)
	check(int(s.state.get_at("daily/counters/board")) == 1, "add daily")
	check(int(s.state.get_at("quests/q1/progress")) == 2, "add quest")
	check(int(s.state.get_at("story/s1/step")) == 3, "set story")
	check(s.state.get_at("profile/flags/seen") == true, "set flag")
	check(int(s.state.get_at("profile/pity/gacha")) == 4, "add pity")
	check(s.state.get_at("season/claimed/r1") == true, "set claimed")
	check(int(s.state.get_at("profile/reputation")) == 7, "set reputation")
	check(r.events.size() == 7, "events emitted (%d)" % r.events.size())


func test_bad_paths() -> void:
	var s = _svc()
	var before: Dictionary = s.state.to_dict()
	for p in ["profile/xu", "version", "profile/reputation/x", "quests//a", "quests/a/", "profile/materials/tre", ""]:
		_reg(s, [Events.put(p, 5)])
		var r: Dictionary = s.request_now("t")
		check(not r.ok and r.error == "bad_path", "path [%s] refused (%s)" % [p, r.error])
	_reg(s, [Events.add("profile/xu", 5)])
	check(s.request_now("t").error == "bad_path", "add profile/xu refused")
	check(s.state.to_dict() == before, "state unchanged")


func test_daily_add_must_be_positive() -> void:
	var s = _svc()
	_reg(s, [Events.add("daily/counters/board", -1)])
	var r: Dictionary = s.request_now("t")
	check(not r.ok and r.error == "bad_amount", "negative daily add refused")
	_reg(s, [Events.add("daily/counters/board", 0)])
	check(s.request_now("t").error == "bad_amount", "zero daily add refused")


func test_atomic_cap_and_afford() -> void:
	var s = _svc()
	s.today = func() -> int: return 5
	s.register("job", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.add("daily/counters/board", 1), Events.spend("xu", "", 999)]})
	var r: Dictionary = s.request_now("job")
	check(not r.ok and r.error == "cannot_afford", "unaffordable")
	check(DailyRules.used(s.state.data["daily"], "board") == 0, "cap not consumed")


func test_service_rolls_the_day_first() -> void:
	var s = _svc()
	s.today = func() -> int: return 5
	s.state.data["daily"] = {"day": 4, "counters": {"board": 3}}
	var seen := [-1]
	s.register("peek", func(svc, _p: Dictionary) -> Dictionary:
		seen[0] = DailyRules.used(svc.state.data["daily"], "board")
		return {"ok": true, "events": [Events.add("daily/counters/board", 1)]})
	var r: Dictionary = s.request_now("peek")
	check(r.ok, "ok")
	check(seen[0] == 0, "handler sees the fresh day (%d)" % seen[0])
	check(int(s.state.data["daily"]["day"]) == 5, "day rolled")
	check(DailyRules.used(s.state.data["daily"], "board") == 1, "only the new add counts")


func test_day_rolls_even_on_refusal() -> void:
	var s = _svc()
	s.today = func() -> int: return 5
	s.state.data["daily"] = {"day": 4, "counters": {"board": 3}}
	s.register("no", func(_svc, _p: Dictionary) -> Dictionary: return {"ok": false, "error": "locked"})
	s.request_now("no")
	check(int(s.state.data["daily"]["day"]) == 5 and (s.state.data["daily"]["counters"] as Dictionary).is_empty(), "rolled")


func test_try_consume_rejects_non_positive() -> void:
	var d := {"day": 1, "counters": {"k": 1}}
	check(not DailyRules.try_consume(d, 1, "k", 3, 0), "n = 0 refused")
	check(not DailyRules.try_consume(d, 1, "k", 3, -2), "n < 0 refused")
	check(DailyRules.used(d, "k") == 1, "counter unchanged")

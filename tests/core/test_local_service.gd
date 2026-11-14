extends "res://tests/TestCase.gd"

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Events = preload("res://game/core/Events.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


func _svc(inv = null):
	return LocalService.new().setup(CoreState.new(), inv)


func test_unknown_action() -> void:
	var s = _svc()
	var r: Dictionary = s.request_now("nope", {})
	check(not r.ok and r.error == "unknown_action", "unknown action refused")


func test_grant_xu_and_item_into_inventory() -> void:
	var inv = Inventory.new()
	var start: int = inv.coins
	var s = _svc(inv)
	var got: Array = []
	s.events_emitted.connect(func(ev: Array) -> void: got.append_array(ev))
	s.register("reward", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.grant("xu", "", 40), Events.grant("item", "xoai", 2)]})
	var r: Dictionary = s.request_now("reward", {})
	check(r.ok, "ok")
	check(inv.coins == start + 40, "coins added")
	check(inv.count("xoai") == 2, "item added")
	check(got.size() == 2, "events emitted (%d)" % got.size())


func test_material_page_stamp_unlock_flag() -> void:
	var s = _svc()
	s.register("r", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.grant("material", "tre", 3), Events.grant("page", "dinh_than", 1),
			Events.grant("stamp", "", 5), Events.unlock("can_dau_van"), Events.unlock("can_dau_van"), Events.flag("met_elder", true)]})
	s.request_now("r")
	check(int(s.state.get_at("profile/materials/tre")) == 3, "material")
	check(int(s.state.get_at("profile/pages/dinh_than")) == 1, "page")
	check(int(s.state.get_at("season/stamps")) == 5, "stamps")
	check((s.state.get_at("profile/unlocks") as Array).count("can_dau_van") == 1, "unlock once")
	check(s.state.get_at("profile/flags/met_elder") == true, "flag")


func test_spend_must_be_affordable() -> void:
	var inv = Inventory.new()
	inv.coins = 10
	var s = _svc(inv)
	s.state.set_at("profile/materials/tre", 2)
	s.register("buy", func(_svc, p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.spend("xu", "", int(p.xu)), Events.spend("material", "tre", int(p.tre)), Events.grant("item", "banh_mi", 1)]})
	var bad: Dictionary = s.request_now("buy", {"xu": 50, "tre": 1})
	check(not bad.ok and bad.error == "cannot_afford", "too dear")
	check(inv.coins == 10 and inv.count("banh_mi") == 0, "nothing changed")
	var bad2: Dictionary = s.request_now("buy", {"xu": 5, "tre": 3})
	check(not bad2.ok, "not enough material")
	var good: Dictionary = s.request_now("buy", {"xu": 5, "tre": 2})
	check(good.ok, "affordable")
	check(inv.coins == 5 and int(s.state.get_at("profile/materials/tre")) == 0 and inv.count("banh_mi") == 1, "applied")


func test_two_spends_of_same_thing_add_up() -> void:
	var inv = Inventory.new()
	inv.coins = 10
	var s = _svc(inv)
	s.register("double", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.spend("xu", "", 6), Events.spend("xu", "", 6)]})
	check(not s.request_now("double").ok, "6 + 6 > 10")
	check(inv.coins == 10, "unchanged")


func test_handler_refusal() -> void:
	var s = _svc()
	s.register("no", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": false, "error": "locked"})
	var r: Dictionary = s.request_now("no")
	check(not r.ok and r.error == "locked", "handler error passed on")


func test_full_bag_goes_to_mailbox() -> void:
	var inv = Inventory.new()
	inv.max_slots = 1
	var s = _svc(inv)
	s.register("fish", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.grant("item", "ca_chep", 15)]}) # stack 10
	var r: Dictionary = s.request_now("fish")
	check(inv.count("ca_chep") == 10, "bag holds 10")
	check(int(s.state.get_at("profile/mailbox/ca_chep")) == 5, "5 to the mailbox")
	var toasts := 0
	for e in r.events:
		if e.type == "toast":
			toasts += 1
	check(toasts == 1, "player is told")


func test_xp_goes_to_callback() -> void:
	var s = _svc()
	var total := [0]
	s.on_xp = func(n: int, _reason: String) -> void: total[0] += n
	s.register("xp", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.grant("xp", "", 30)]})
	s.request_now("xp")
	check(total[0] == 30, "xp callback")


func test_without_inventory_xu_lives_in_state() -> void:
	var s = _svc()
	s.register("x", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [Events.grant("xu", "", 7)]})
	s.request_now("x")
	check(int(s.state.get_at("profile/xu")) == 7, "state xu")
	check(s.can_afford("xu", "", 7) and not s.can_afford("xu", "", 8), "can_afford reads state")


func test_request_matches_request_now() -> void:
	var s = _svc()
	s.register("ping", func(_svc, _p: Dictionary) -> Dictionary: return {"ok": true, "events": []})
	var r: Dictionary = s.request("ping")
	check(r.ok and r.events.is_empty(), "request() returns the same shape")


func test_apply_true_refusal_still_applies_events() -> void:
	var s = _svc()
	var got: Array = []
	s.events_emitted.connect(func(ev: Array) -> void: got.append_array(ev))
	s.register("wrong_guess", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": false, "error": "wrong", "apply": true, "wait": 60, "events": [Events.put("profile/flags/lock", 5), Events.toast("Sai rồi")]})
	var r: Dictionary = s.request_now("wrong_guess", {})
	check(not r.ok and r.error == "wrong", "still a refusal to the caller")
	check(int(s.state.get_at("profile/flags/lock", 0)) == 5, "but the events were applied")
	check(int(r.get("wait", 0)) == 60, "extra fields of the handler pass through")
	check(r.events.size() == 2 and got.size() == 2, "applied events reported and emitted")
	check(s.history.back()[1] == false and s.history.back()[2] == "wrong", "history says refused")


func test_refusal_without_apply_changes_nothing() -> void:
	var s = _svc()
	s.register("no", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": false, "error": "nope", "events": [Events.put("profile/flags/lock", 5)]})
	var r: Dictionary = s.request_now("no", {})
	check(not r.ok and r.error == "nope" and r.events.is_empty(), "plain refusal")
	check(s.state.get_at("profile/flags/lock", null) == null, "events dropped")
	s.register("no2", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": false, "error": "nope", "apply": false, "events": [Events.put("profile/flags/lock", 5)]})
	s.request_now("no2", {})
	check(s.state.get_at("profile/flags/lock", null) == null, "apply false: dropped")


func test_apply_true_events_are_validated_too() -> void:
	var s = _svc()
	s.register("bad", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": false, "error": "wrong", "apply": true, "events": [Events.put("profile/xu", 999999)]})
	var r: Dictionary = s.request_now("bad", {})
	check(not r.ok and r.error == "bad_path", "a forbidden path is refused (%s)" % r.error)
	check(int(s.state.get_at("profile/xu", 0)) == 0, "nothing written")
	s.register("broke", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": false, "error": "wrong", "apply": true, "events": [Events.put("profile/flags/a", 1), Events.spend("xu", "", 50)]})
	var r2: Dictionary = s.request_now("broke", {})
	check(r2.error == "cannot_afford" and s.state.get_at("profile/flags/a", null) == null, "unaffordable spend: all or nothing")


func test_ok_result_passes_extra_fields() -> void:
	var s = _svc()
	s.register("info", func(_svc, _p: Dictionary) -> Dictionary:
		return {"ok": true, "events": [], "puzzle": {"kind": "x"}})
	var r: Dictionary = s.request_now("info", {})
	check(r.ok and r.puzzle == {"kind": "x"}, "extra fields on success")


func test_service_has_a_clock() -> void:
	var s = _svc()
	var t: int = s.now.call()
	check(absi(t - int(Time.get_unix_time_from_system())) <= 2, "now defaults to unix time")
	s.now = func() -> int: return 123
	check(int(s.now.call()) == 123, "now can be faked")

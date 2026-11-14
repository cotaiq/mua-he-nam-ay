extends "res://tests/TestCase.gd"
# Plan 6 final review I1: a night_only story step that the QuestTracker finishes
# by itself (a go_to) cannot be finished by day. The tracker skips the step unless
# QuestHud.marker_allowed lets it show its marker (19:00-05:00). A generic
# night_only test quest (t_night) and the two real "Tò mò" steps (Dinh thự and
# Sói đầu đàn) are checked at 12:00 and at 21:00. Cây gạo's step is a talk sent by
# the White Lady prop, which the tracker does not gate.

const QuestTracker = preload("res://game/quest/QuestTracker.gd")
const QuestActions = preload("res://game/core/actions/QuestActions.gd")
const StoryActions = preload("res://game/core/actions/StoryActions.gd")
const StoryRules = preload("res://game/core/StoryRules.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")

const NOON := 12.0 * 60.0
const NIGHT := 21.0 * 60.0


class FakeClock:
	extends RefCounted
	var m := 720.0

	func minute() -> float:
		return m


class FakeGame:
	extends Node
	var inventory
	var player: Node3D
	var core = CoreState.new()
	var service
	var clock = FakeClock.new()


func _make(include_test := false) -> Array:
	StoryRules.reload()
	var g := FakeGame.new()
	g.inventory = Inventory.new()
	g.inventory.coins = 0
	g.player = Node3D.new()
	g.service = LocalService.new().setup(g.core, g.inventory)
	g.service.today = func() -> int: return 10
	g.service.level = func() -> int: return 1
	g.service.set_meta("include_test", include_test)
	QuestActions.register(g.service)
	StoryActions.register(g.service)
	var t = QuestTracker.new().setup(g)
	return [t, g]


func _tick(t, g, minute: float, pos: Vector3) -> void:
	g.clock.m = minute
	g.player.position = pos
	t.tick(0.6)
	await t.flush()


func _q(g, id: String) -> String:
	return str(g.core.get_at("quests/%s/s" % id, ""))


func test_a_generic_night_only_go_to_waits_for_the_night() -> void:
	var m := _make(true)
	var t = m[0]
	var g = m[1]
	t.place_override = {"cho": Vector3(100.0, 0.0, 50.0)}
	g.core.data["profile"]["flags"]["t_night_open"] = true # the fixture quest is hidden from every offer list until this flag
	await g.service.request("quest_accept", {"id": "t_night"})
	check(_q(g, "t_night") == "active", "the night quest is taken")
	await _tick(t, g, NOON, Vector3(100.0, 0.0, 50.0))
	check(_q(g, "t_night") == "active", "standing at the place at 12:00 does not finish it")
	await _tick(t, g, 18.0 * 60.0 + 59.0, Vector3(100.0, 0.0, 50.0))
	check(_q(g, "t_night") == "active", "nor at 18:59")
	await _tick(t, g, NIGHT, Vector3(100.0, 0.0, 50.0))
	check(_q(g, "t_night") == "done", "at 21:00 the same visit finishes it")
	t.free()
	g.free()


func test_an_ordinary_go_to_is_not_gated_by_the_hour() -> void:
	var m := _make(true)
	var t = m[0]
	var g = m[1]
	t.place_override = {"cho": Vector3(100.0, 0.0, 50.0)}
	await g.service.request("quest_accept", {"id": "t_daily"})
	await _tick(t, g, NOON, Vector3(100.0, 0.0, 50.0))
	check(_q(g, "t_daily") == "done", "a quest that is not night_only finishes at noon")
	t.free()
	g.free()


func test_no_clock_means_no_gate() -> void:
	var m := _make(true)
	var t = m[0]
	var g = m[1]
	g.clock = null
	t.place_override = {"cho": Vector3(100.0, 0.0, 50.0)}
	g.core.data["profile"]["flags"]["t_night_open"] = true # the fixture quest is hidden from every offer list until this flag
	await g.service.request("quest_accept", {"id": "t_night"})
	g.player.position = Vector3(100.0, 0.0, 50.0)
	t.tick(0.6)
	await t.flush()
	check(_q(g, "t_night") == "done", "tools and tests without a clock are not gated")
	t.free()
	g.free()


# Starts the story at its first quest step (step 1): the intro and the earlier
# legends are marked done by hand, the bedtime step is "seen".
func _at_the_night_step(g, id: String, before: Array) -> void:
	g.core.set_at("quests/nm_4", {"s": "done", "step": 2, "n": 0, "day": 1})
	for b in before:
		g.core.set_at("story/%s" % str(b), {"step": 9, "done": true})
	var r: Dictionary = await g.service.request("story_start", {"id": id})
	check(bool(r.get("ok", false)), "%s starts (%s)" % [id, str(r.get("error", ""))])
	r = await g.service.request("story_step", {"id": id})
	check(bool(r.get("ok", false)), "%s: the bedtime step is passed" % id)


func _check_night_step(id: String, before: Array, target: String) -> void:
	var m := _make()
	var t = m[0]
	var g = m[1]
	await _at_the_night_step(g, id, before)
	var qid := "story_%s_1" % id
	check(_q(g, qid) == "active", "%s: the night quest is active" % id)
	var pos: Vector3 = t.place_pos(target)
	check(is_finite(pos.x), "%s: the place %s is known" % [id, target])
	await _tick(t, g, NOON, pos)
	check(_q(g, qid) == "active", "%s: at 12:00 the step cannot be finished" % id)
	await _tick(t, g, NIGHT, pos)
	check(_q(g, qid) == "done", "%s: at 21:00 it is finished" % id)
	t.free()
	g.free()


func test_dinh_thu_to_mo_cannot_be_done_by_day() -> void:
	await _check_night_step("dinh_thu", ["cay_gao"], "dinh_thu")


func test_soi_dau_dan_tieng_hu_cannot_be_done_by_day() -> void:
	await _check_night_step("soi_dau_dan", ["cay_gao", "dinh_thu"], "dau_chan")

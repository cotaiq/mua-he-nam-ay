extends "res://tests/TestCase.gd"
# The rest camp of Hang Bí Mật (Camp.gd): the service action that remembers
# the visit, the prompt near the lantern, and E healing the child and saving.

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Camp = preload("res://game/cave2/Camp.gd")


class FakeStats:
	var hp := 10.0
	var stamina := 5.0
	var chi := 1.0
	var dead := false
	func max_hp() -> float:
		return 100.0
	func max_stamina() -> float:
		return 90.0
	func max_chi() -> float:
		return 50.0


class FakePlayer:
	var global_position := Vector3.ZERO


class FakeGame:
	var player := FakePlayer.new()
	var stats := FakeStats.new()
	var service = null
	var saved := 0
	var toasts: Array = []
	func save_now() -> void:
		saved += 1
	func _toast(text: String, _priority := false) -> void:
		toasts.append(text)


func test_camp_action_sets_the_flag() -> void:
	var s = LocalService.new().setup(CoreState.new(), null)
	Camp.register(s)
	var r: Dictionary = await s.request("cave2_camp")
	check(r.ok, "ok")
	check(s.state.get_at("profile/flags/cave2_camp") == true, "camp remembered")


func test_prompt_only_near_the_lantern() -> void:
	var g := FakeGame.new()
	var camp = Camp.new()
	camp.game = g
	camp.lantern = Vector3(45.5, 1.0, -229.5)
	g.player.global_position = camp.lantern + Vector3(2.0, 0.0, 0.0)
	check(camp.prompt() == "E · Nghỉ ở trại", "prompt within 2.5 m (%s)" % camp.prompt())
	g.player.global_position = camp.lantern + Vector3(3.0, 0.0, 0.0)
	check(camp.prompt() == "", "no prompt at 3 m")
	check(not camp.interact(), "interact refuses far from the lantern")
	camp.free()


func test_interact_heals_saves_and_remembers() -> void:
	var g := FakeGame.new()
	var s = LocalService.new().setup(CoreState.new(), null)
	Camp.register(s)
	g.service = s
	var camp = Camp.new()
	camp.game = g
	camp.lantern = Vector3(45.5, 1.0, -229.5)
	g.player.global_position = camp.lantern
	var ok: bool = camp.interact() # synchronous: no await
	check(ok, "interact returns true")
	check(g.stats.hp == 100.0 and g.stats.stamina == 90.0, "healed (hp %s, stamina %s)" % [g.stats.hp, g.stats.stamina])
	check(g.saved == 1, "saved once")
	check(s.state.get_at("profile/flags/cave2_camp") == true, "flag set through the service")
	camp.free()


func _camp_at(g, s) -> Object:
	g.service = s
	var camp = Camp.new()
	camp.game = g
	camp.lantern = Vector3(45.5, 1.0, -229.5)
	camp.camp = Vector3(43.0, 1.0, -232.0)
	camp._fake_now = 1000.0
	g.player.global_position = camp.lantern
	return camp


func test_second_rest_within_120_s_is_refused_with_a_toast() -> void:
	var g := FakeGame.new()
	var s = LocalService.new().setup(CoreState.new(), null)
	Camp.register(s)
	var camp = _camp_at(g, s)
	check(camp.interact(), "first rest")
	check(g.saved == 1, "first rest saved")
	g.stats.hp = 10.0
	camp._fake_now = 1060.0
	check(camp.interact(), "the press is still taken")
	check(g.stats.hp == 10.0 and g.saved == 1, "no second heal / save at 60 s")
	check(g.toasts.size() == 1 and "60 giây" in g.toasts[0], "toast says how long to wait (%s)" % [g.toasts])
	camp._fake_now = 1121.0
	check(camp.interact() and g.stats.hp == 100.0 and g.saved == 2, "rests again after 120 s")
	camp.free()


func test_interact_is_synchronous_not_a_coroutine() -> void:
	var g := FakeGame.new()
	var s = LocalService.new().setup(CoreState.new(), null)
	Camp.register(s)
	var camp = _camp_at(g, s)
	var r = camp.interact()
	check(typeof(r) == TYPE_BOOL and r, "returns a bool at once (%s)" % [typeof(r)])
	camp.free()


func test_wake_point_is_within_reach() -> void:
	var g := FakeGame.new()
	var camp = _camp_at(g, null)
	g.player.global_position = camp.camp + Vector3(0.0, 0.3, 0.0)
	check(camp.prompt() == "E · Nghỉ ở trại", "prompt where a fainted child wakes")
	camp.free()


func test_camp_without_anchors_does_nothing() -> void:
	var g := FakeGame.new()
	var camp = Camp.new()
	camp.game = g
	g.player.global_position = Vector3.ZERO
	check(not camp.has_anchors(), "no anchors")
	check(camp.prompt() == "", "no prompt at the village origin")
	check(not camp.interact(), "no interact")
	check(g.saved == 0 and g.toasts.is_empty(), "nothing happened")
	camp.free()

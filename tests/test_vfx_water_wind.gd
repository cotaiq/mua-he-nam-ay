extends "res://tests/TestCase.gd"
# VFX wave (WATER): Cau Nuoc (game/vfx/WaterJet.gd) and Loc Gio Dong Que
# (game/vfx/Whirlwind.gd): the pure geometry/timeline, and that the effects
# land where the gameplay lands and follow the player.

const WaterJet = preload("res://game/vfx/WaterJet.gd")
const Whirlwind = preload("res://game/vfx/Whirlwind.gd")


class _FakeGame extends RefCounted:
	var scene_root := Node3D.new()
	var ground := 0.25
	var realism = null

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return ground


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func _host(g: _FakeGame) -> void:
	_tree().root.add_child(g.scene_root)


func test_plan_lands_on_the_ground_under_the_end() -> void:
	var o := Vector3(10.0, 1.0, 5.0)
	var p := WaterJet.plan(o, Vector3(1.0, 0.0, 0.0), 10.0, 1.0, 0.0)
	near(p.reach, 10.0, "full reach")
	near((p.end as Vector3).x, 20.0, "ends one reach ahead")
	near((p.end as Vector3).z, 5.0, "same lane")
	near((p.end as Vector3).y, 0.0, "on the ground")
	near(p.drop, 0.83, "drops from the hands to just above the ground")
	# the arc in the shader's own formula arrives at the ground at u = 1 and starts at the hands
	near(WaterJet.arc_y(0.0, p.drop, p.arch), 0.0, "starts at the hands")
	near(WaterJet.arc_y(1.0, p.drop, p.arch), -0.83, "ends just above the ground")
	check(WaterJet.arc_y(0.5, p.drop, p.arch) > -0.5, "the arc lifts a little over the chord")


func test_plan_ignores_vertical_aim_and_clamps_the_drop() -> void:
	var p := WaterJet.plan(Vector3(0, 1, 0), Vector3(0.0, 0.7, -0.7), 9.0, 1.0, -40.0)
	near((p.dir as Vector3).y, 0.0, "horizontal")
	near(p.drop, 3.0, "a deep drop is clamped")
	var q := WaterJet.plan(Vector3(0, 1, 0), Vector3.ZERO, 9.0, 1.0, 5.0)
	near(q.drop, -1.5, "a high bank is clamped")
	check((q.dir as Vector3).length() > 0.99, "a zero aim still gives a direction")


func test_near_water_is_visibly_stronger() -> void:
	var a := WaterJet.plan(Vector3(0, 1, 0), Vector3(1, 0, 0), 10.0, 1.0, 0.0)
	var b := WaterJet.plan(Vector3(0, 1, 0), Vector3(1, 0, 0), 10.0, 1.3, 0.0)
	check(not a.strong and b.strong, "strong flag follows the power")
	check(b.thick > a.thick * 1.25, "thicker stream near water")
	check(b.shed > a.shed and b.crown > a.crown, "more spray near water")
	check(b.crown_up > a.crown_up and b.mist_peak > a.mist_peak, "higher crown, denser mist near water")


func test_a_wall_stops_the_jet() -> void:
	var p := WaterJet.plan(Vector3(0, 1, 0), Vector3(1, 0, 0), 10.0, 1.0, 0.0, 4.0)
	near(p.reach, 4.0, "stops at the wall")
	check(p.stopped, "flagged as stopped")
	near((p.end as Vector3).x, 4.0, "the splash is at the wall")
	var q := WaterJet.plan(Vector3(0, 1, 0), Vector3(1, 0, 0), 10.0, 1.0, 0.0, 14.0)
	near(q.reach, 10.0, "a wall behind the reach changes nothing")
	check(not q.stopped, "not stopped")


func test_timeline() -> void:
	near(WaterJet.head_at(0.0), 0.0, "front starts at the hands")
	check(WaterJet.head_at(WaterJet.HEAD_T) >= 1.0, "front reaches the end in HEAD_T")
	check(WaterJet.head_at(0.05) < WaterJet.head_at(0.1), "front keeps moving")
	near(WaterJet.tail_at(WaterJet.HOLD_T - 0.01), 0.0, "rear stays on the hands while held")
	check(WaterJet.tail_at(WaterJet.HOLD_T + 0.2) > 0.1, "rear detaches after the hold")
	near(WaterJet.dissolve_at(0.2), 0.0, "no breakup while held")
	check(WaterJet.dissolve_at(WaterJet.HOLD_T + WaterJet.BREAK_T) > 0.9, "torn into foam at the end")
	check(WaterJet.stream_alive(0.3) and not WaterJet.stream_alive(1.2), "the stream is short-lived")
	check(WaterJet.TOTAL <= 2.0, "the whole effect is short")


func test_beam_hits_matches_combat_hit_beam() -> void:
	var origin := Vector3(0, 1, 0)
	var dir := Vector3(1, 0, 0)
	var targets := [
		[Vector3(4.0, 0.0, 0.2), 0.5], # in the beam
		[Vector3(4.0, 0.0, 3.0), 0.5], # beside it
		[Vector3(12.0, 0.0, 0.0), 0.5], # beyond the reach
		[Vector3(-3.0, 0.0, 0.0), 0.5], # behind
		[Vector3(7.0, 0.0, -0.8), 0.5], # inside width/2 + radius
	]
	var hits := WaterJet.beam_hits(targets, origin, dir, 10.0, 1.6)
	check(hits.size() == 2, "two targets hit, got %d" % hits.size())
	check((hits[0] as Vector3).y > 0.5, "the splash is at chest height")
	check(WaterJet.beam_hits(targets, origin, dir, 10.0, 1.6, 1).size() == 1, "limit respected")


func test_cast_reuses_one_node_and_lands_at_the_ground() -> void:
	var g := _FakeGame.new()
	_host(g)
	await _tree().process_frame
	var origin := Vector3(3.0, 1.2, 3.0)
	var a = WaterJet.cast(g, origin, Vector3(1.0, 0.0, 0.0), 9.0, 1.0, [])
	check(a != null, "a jet node")
	near((a.last_plan.end as Vector3).y, 0.25, "splash on the ground under the end (fake ground 0.25)")
	near((a.last_plan.end as Vector3).x, 12.0, "one reach ahead")
	near(a.last_plan.drop, 0.78, "drops from the hands to just above that ground")
	var b = WaterJet.cast(g, origin, Vector3(0.0, 0.0, 1.0), 9.0, 1.3, [Vector3(3.0, 1.0, 8.0)])
	check(a == b, "the same pooled node is reused")
	check(b.last_plan.strong, "second cast is the near-water one")
	near((b.last_plan.end as Vector3).z, 12.0, "aim follows the second cast")
	check(b.visible and b.age == 0.0, "restarted")
	# the whole thing ends and hides itself
	for i in 300:
		b._process(0.02)
	check(not b.visible, "hidden once finished")
	g.scene_root.queue_free()


func test_whirl_curves() -> void:
	near(Whirlwind.build_at(0.0), 0.0, "starts flat")
	near(Whirlwind.build_at(Whirlwind.BUILD_T), 1.0, "standing after BUILD_T")
	check(Whirlwind.build_at(0.3) < Whirlwind.build_at(0.6), "grows")
	check(Whirlwind.power_at(0.0, 2.5) < Whirlwind.power_at(1.2, 2.5), "strengthens")
	near(Whirlwind.power_at(3.0, 2.5), 1.0, "capped at 1")
	check(Whirlwind.funnel_radius(3.5) >= 1.2 and Whirlwind.funnel_radius(4.6) <= 1.7, "funnel radius clamped")
	check(Whirlwind.funnel_radius(4.6) > Whirlwind.funnel_radius(3.5), "bigger rank, wider funnel")


func test_whirl_follows_the_player_and_bursts() -> void:
	var g := _FakeGame.new()
	_host(g)
	await _tree().process_frame # the host root is in the tree only after a frame
	var player := Node3D.new()
	g.scene_root.add_child(player)
	player.global_position = Vector3(5.0, 0.0, 5.0)
	var w = Whirlwind.start(g, player, 3.5, 2.5)
	check(w != null and w.active, "started")
	near(w.global_position.x, 5.0, "starts on the player")
	player.global_position = Vector3(9.0, 0.5, -3.0)
	w._process(0.016)
	near(w.global_position.x, 9.0, "follows x")
	near(w.global_position.y, 0.5, "follows y")
	near(w.global_position.z, -3.0, "follows z")
	check(w.burst_t < 0.0, "no burst yet")
	w.burst()
	check(w.burst_t >= 0.0, "burst begins")
	near(w.freeze_age, w.age, "debris freezes where it was")
	var again = Whirlwind.start(g, player, 4.0, 3.0)
	check(again == w, "pooled: the same node")
	check(w.burst_t < 0.0 and w.age == 0.0, "a new cast restarts it")
	w.burst()
	for i in 200:
		w._process(0.02)
	check(not w.active and not w.visible, "released after the burst")
	# fainting cuts it short
	var third = Whirlwind.start(g, player, 3.5, 2.5)
	third.stop()
	for i in 40:
		third._process(0.02)
	check(not third.active, "stop() ends it within a moment")
	g.scene_root.queue_free()

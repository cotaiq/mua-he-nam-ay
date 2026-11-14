extends "res://tests/TestCase.gd"

const RatRules = preload("res://game/life/activities/RatRules.gd")


func test_scare_radius_grows_with_speed() -> void:
	near(RatRules.scare_radius(0.0), 1.5, "standing still: 1.5 m")
	near(RatRules.scare_radius(1.4), 1.5, "creeping: 1.5 m")
	near(RatRules.scare_radius(3.8), 3.5, "walking: 3.5 m")
	near(RatRules.scare_radius(6.2), 5.0, "running: 5 m")
	near(RatRules.scare_radius(6.2, true), 1.5, "the sneak flag wins")


func test_is_scared() -> void:
	var rat := Vector2(0.0, 0.0)
	check(RatRules.is_scared(rat, Vector2(4.5, 0.0), 6.2), "a runner 4.5 m away scares the rat")
	check(not RatRules.is_scared(rat, Vector2(4.5, 0.0), 3.8), "a walker 4.5 m away doesn't")
	check(RatRules.is_scared(rat, Vector2(3.0, 0.0), 3.8), "a walker 3 m away does")
	check(not RatRules.is_scared(rat, Vector2(1.6, 0.0), 1.4), "a creeper 1.6 m away doesn't")
	check(RatRules.is_scared(rat, Vector2(1.2, 0.0), 1.4), "a creeper 1.2 m away does")


func test_flee_dir_runs_away() -> void:
	var free := func(_p: Vector2) -> bool: return false
	var d := RatRules.flee_dir(Vector2(0.0, 0.0), Vector2(-2.0, 0.0), free)
	check(d.distance_to(Vector2(1.0, 0.0)) < 0.01, "open ground: straight away (%s)" % d)


func test_flee_dir_side_probes_round_a_wall() -> void:
	# a wall at x > 0.5: straight away (+x) is blocked, a side probe is taken
	var wall := func(p: Vector2) -> bool: return p.x > 0.5
	var d := RatRules.flee_dir(Vector2(0.0, 0.0), Vector2(-2.0, 0.0), wall)
	check(d.length() > 0.99, "a direction is found")
	check(d.x <= 0.5 / RatRules.PROBE + 0.01, "it does not run into the wall (%s)" % d)
	check(d.dot(Vector2(1.0, 0.0)) > -0.6, "it still runs roughly away, not back at the player (%s)" % d)
	var cornered := func(_p: Vector2) -> bool: return true
	check(RatRules.flee_dir(Vector2.ZERO, Vector2(-1.0, 0.0), cornered) == Vector2.ZERO, "every probe blocked: no direction")


func test_pick_burrow_avoids_the_player() -> void:
	var burrows := [Vector2(-3.0, 0.0), Vector2(5.0, 0.0)]
	# the player stands between the rat and the near burrow
	var b := RatRules.pick_burrow(Vector2(0.0, 0.0), Vector2(-1.5, 0.0), burrows)
	check(b == Vector2(5.0, 0.0), "the rat runs to the far burrow, away from the player (%s)" % b)
	b = RatRules.pick_burrow(Vector2(0.0, 0.0), Vector2(3.0, 0.0), burrows)
	check(b == Vector2(-3.0, 0.0), "...and to the near one when that's away (%s)" % b)


func test_catch_cone() -> void:
	var p := Vector2.ZERO
	var h := 0.0 # facing +z
	check(RatRules.in_catch_cone(p, h, Vector2(0.0, 1.0)), "1 m straight ahead")
	check(RatRules.in_catch_cone(p, h, Vector2(0.0, 1.75)), "1.75 m ahead (reach 1.2 + 0.6)")
	check(not RatRules.in_catch_cone(p, h, Vector2(0.0, 1.9)), "1.9 m ahead is out of reach")
	check(RatRules.in_catch_cone(p, h, Vector2(sin(deg_to_rad(30.0)), cos(deg_to_rad(30.0)))), "30° off the facing")
	check(not RatRules.in_catch_cone(p, h, Vector2(sin(deg_to_rad(45.0)), cos(deg_to_rad(45.0)))), "45° off is outside ±35°")
	check(not RatRules.in_catch_cone(p, h, Vector2(0.0, -1.0)), "behind the player")
	check(RatRules.in_catch_cone(p, PI / 2.0, Vector2(1.2, 0.1)), "facing +x, rat at +x")


func test_run_rate_and_facing() -> void:
	near(RatRules.run_rate(RatRules.RUN_CLIP_REF), 1.0, "reference speed plays at 1")
	check(RatRules.run_rate(3.2) > RatRules.run_rate(2.5), "faster rat, faster clip")
	near(RatRules.facing_error_deg(0.0, Vector2(0.0, 1.0)), 0.0, "facing +z moving +z")
	near(RatRules.facing_error_deg(0.0, Vector2(1.0, 0.0)), 90.0, "facing +z moving +x")
	near(RatRules.yaw_of(Vector2(1.0, 0.0), 0.0), PI / 2.0, "yaw of +x")

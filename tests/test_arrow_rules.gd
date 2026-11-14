extends "res://tests/TestCase.gd"

const ArrowRules = preload("res://game/life/activities/ArrowRules.gd")


func test_speed_for_covers_18_to_42() -> void:
	near(ArrowRules.speed_for(0.0), 18.0, "no draw = 18 m/s")
	near(ArrowRules.speed_for(1.0), 42.0, "full draw = 42 m/s")
	near(ArrowRules.speed_for(0.5), 30.0, "half draw = 30 m/s")
	near(ArrowRules.speed_for(-1.0), 18.0, "draw is clamped low")
	near(ArrowRules.speed_for(3.0), 42.0, "draw is clamped high")
	var last := 0.0
	for i in 11:
		var s := ArrowRules.speed_for(float(i) / 10.0)
		check(s >= last, "speed grows with draw")
		last = s


func test_draw_after() -> void:
	near(ArrowRules.draw_after(0.0), 0.0, "no hold, no draw")
	near(ArrowRules.draw_after(0.4), 0.5, "0.4 s = half draw")
	near(ArrowRules.draw_after(0.8), 1.0, "0.8 s = full draw")
	near(ArrowRules.draw_after(5.0), 1.0, "draw saturates at 1")


func test_ballistic_step_conserves_horizontal_and_drops_4_9() -> void:
	for steps in [1, 10, 60, 144]:
		var pos := Vector3.ZERO
		var vel := Vector3(30.0, 0.0, -12.0)
		var dt := 1.0 / float(steps)
		for i in steps:
			var r: Array = ArrowRules.step(pos, vel, dt)
			pos = r[0]
			vel = r[1]
			near(vel.x, 30.0, "vx unchanged (%d steps)" % steps, 1e-4)
			near(vel.z, -12.0, "vz unchanged (%d steps)" % steps, 1e-4)
		near(pos.x, 30.0, "x after 1 s (%d steps)" % steps, 1e-3)
		near(pos.z, -12.0, "z after 1 s (%d steps)" % steps, 1e-3)
		near(pos.y, -4.9, "drop over 1 s ≈ 4.9 m (%d steps)" % steps, 1e-3)
		near(vel.y, -9.8, "vy after 1 s (%d steps)" % steps, 1e-3)


func test_hits_sphere() -> void:
	var c := Vector3(0.0, 5.0, 0.0)
	# crossing straight through the centre
	check(ArrowRules.hits_sphere(Vector3(-2.0, 5.0, 0.0), Vector3(2.0, 5.0, 0.0), c, 0.45), "crossing segment hits")
	# grazing: passes at exactly r (and just inside)
	check(ArrowRules.hits_sphere(Vector3(-2.0, 5.45, 0.0), Vector3(2.0, 5.45, 0.0), c, 0.45), "grazing at r hits")
	check(ArrowRules.hits_sphere(Vector3(-2.0, 5.44, 0.0), Vector3(2.0, 5.44, 0.0), c, 0.45), "just inside hits")
	# missing: passes just outside
	check(not ArrowRules.hits_sphere(Vector3(-2.0, 5.46, 0.0), Vector3(2.0, 5.46, 0.0), c, 0.45), "just outside misses")
	check(not ArrowRules.hits_sphere(Vector3(-2.0, 0.0, 0.0), Vector3(2.0, 0.0, 0.0), c, 0.45), "far segment misses")
	# segment that stops short of the sphere (the line would hit, the segment doesn't)
	check(not ArrowRules.hits_sphere(Vector3(-3.0, 5.0, 0.0), Vector3(-1.0, 5.0, 0.0), c, 0.45), "short segment misses")
	# segment ending inside the sphere
	check(ArrowRules.hits_sphere(Vector3(-3.0, 5.0, 0.0), Vector3(-0.3, 5.0, 0.0), c, 0.45), "segment ending inside hits")
	# degenerate segment (a point)
	check(ArrowRules.hits_sphere(c + Vector3(0.2, 0.0, 0.0), c + Vector3(0.2, 0.0, 0.0), c, 0.45), "point inside hits")


func test_flee_velocity_goes_away_and_up() -> void:
	var v := ArrowRules.flee_velocity(Vector3(0.0, 10.0, 5.0), Vector3(-10.0, 10.0, 0.0), Vector3(10.0, 10.0, 0.0))
	check(v.z > 0.0, "flees away from the path (+z)")
	check(v.y > 0.0, "flees upward")
	near(v.x, 0.0, "no sideways component along the path", 1e-4)


func test_clock_minutes() -> void:
	near(ArrowRules.clock_minutes(60.0, "system"), 1.0, "system: one real minute")
	near(ArrowRules.clock_minutes(1.0, "free"), 0.55, "free: FREE_RATE minutes a second")
	# 5 in-game minutes: 300 real seconds in system mode
	near(ArrowRules.clock_minutes(300.0, "system"), ArrowRules.RESPAWN_MINUTES, "5 real minutes in system mode")


func test_feathers_1_to_3() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var seen := {}
	for i in 200:
		var n := ArrowRules.feathers(rng)
		check(n >= 1 and n <= 3, "feathers in 1..3 (got %d)" % n)
		seen[n] = true
	check(seen.size() == 3, "all of 1, 2, 3 occur")


func test_aim_for_lands_on_target() -> void:
	var from := Vector3(0.0, 1.2, 0.0)
	for target in [Vector3(20.0, 8.0, 5.0), Vector3(-30.0, 1.0, 12.0), Vector3(3.0, 0.0, -40.0)]:
		var speed := 42.0
		var vel: Vector3 = ArrowRules.aim_for(from, target, speed) * speed
		var pos := from
		var best := 1e9
		for i in 400:
			var r: Array = ArrowRules.step(pos, vel, 1.0 / 120.0)
			best = minf(best, ArrowRules.segment_distance(target, pos, r[0]))
			pos = r[0]
			vel = r[1]
		check(best < 0.05, "aimed arrow passes through %s (closest %.3f m)" % [target, best])


# --- arrows into enemies ------------------------------------------------------

func test_capsule_hit_through_the_body() -> void:
	# a fox 10 m ahead, the arrow flying level at chest height straight at it
	var base := Vector3(0, 0, 10)
	var t := ArrowRules.capsule_hit_t(Vector3(0, 0.5, 0), Vector3(0, 0.5, 20), base, 0.7, 0.5)
	check(t > 0.0 and t < 0.5, "struck on the near side of the body (t %.3f)" % t)
	near(Vector3(0, 0.5, 0).lerp(Vector3(0, 0.5, 20), t).z, 9.5, "at the capsule's skin, 0.5 m before its axis", 0.01)


func test_capsule_misses_wide_and_high() -> void:
	var base := Vector3(0, 0, 10)
	check(ArrowRules.capsule_hit_t(Vector3(1.2, 0.5, 0), Vector3(1.2, 0.5, 20), base, 0.7, 0.5) < 0.0, "1.2 m to the side: a miss")
	check(ArrowRules.capsule_hit_t(Vector3(0, 2.0, 0), Vector3(0, 2.0, 20), base, 0.7, 0.5) < 0.0, "1.3 m over its back: a miss")
	check(ArrowRules.capsule_hit_t(Vector3(0, 0.5, 0), Vector3(0, 0.5, 5), base, 0.7, 0.5) < 0.0, "falls short: a miss")


func test_a_short_step_inside_one_frame_still_hits() -> void:
	# one physics step of a 42 m/s arrow is 0.7 m: the step that ends inside the body counts
	var base := Vector3(0, 0, 10)
	var t := ArrowRules.capsule_hit_t(Vector3(0, 0.5, 9.4), Vector3(0, 0.5, 10.1), base, 0.7, 0.5)
	check(t >= 0.0 and t <= 1.0, "a step ending inside the capsule hits (t %.3f)" % t)


func test_damage_and_head_shots() -> void:
	near(ArrowRules.damage(0.0), ArrowRules.DMG_MIN, "a flick does the least")
	near(ArrowRules.damage(1.0), ArrowRules.DMG_FULL, "a full draw does the most")
	check(ArrowRules.damage(1.0) * 2.0 >= 38.0, "two full arrows take a fox (38 Lì)")
	check(ArrowRules.damage(1.0) * 3.0 >= 95.0, "three take a stag (95 Lì)")
	check(ArrowRules.is_head_shot(1.0, 0.0, 1.2) and not ArrowRules.is_head_shot(0.5, 0.0, 1.2), "the top of the body is the head")

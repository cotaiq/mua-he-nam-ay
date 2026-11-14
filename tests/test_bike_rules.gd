extends "res://tests/TestCase.gd"
# BikeRules (wave 4 Task 1): speed caps, slopes, brakes, the lean formula and
# the crank cadence; plus BikePose's pedal circle staying inside a child's
# leg reach from the saddle.

const BikeRules = preload("res://game/life/vehicles/BikeRules.gd")
const BikePose = preload("res://game/life/vehicles/BikePose.gd")
const DT := 1.0 / 60.0


func _ride(v: float, seconds: float, throttle: float, brake: float, hard: bool, sprint: bool, slope_sin: float) -> float:
	for i in int(seconds / DT):
		v = BikeRules.step_speed(v, throttle, brake, hard, sprint, slope_sin, DT)
	return v


func test_speed_caps_on_the_flat() -> void:
	var v := _ride(0.0, 30.0, 1.0, 0.0, false, false, 0.0)
	near(v, 7.0, "pedalling on the flat tops out at 7 m/s", 0.05)
	var s := _ride(0.0, 40.0, 1.0, 0.0, false, true, 0.0)
	near(s, 11.0, "sprinting tops out at 11 m/s", 0.05)
	check(_ride(0.0, 2.0, 1.0, 0.0, false, false, 0.0) > 2.5, "a standing start gets going within 2 s")
	check(_ride(0.0, 2.0, 1.0, 0.0, false, false, 0.0) < 5.0, "but not instantly")


func test_coasting_slows_down_by_rolling_resistance() -> void:
	var v := _ride(6.0, 5.0, 0.0, 0.0, false, false, 0.0)
	check(v < 6.0 and v > 3.0, "coasting on the flat loses speed slowly (%.2f)" % v)
	check(_ride(2.0, 60.0, 0.0, 0.0, false, false, 0.0) == 0.0, "and eventually stops")


func test_slope_accelerates_and_slows() -> void:
	var down := sin(deg_to_rad(8.0))
	var v := _ride(3.0, 3.0, 0.0, 0.0, false, false, -down)
	check(v > 6.0, "an 8 degree downhill accelerates a coasting bike (%.2f)" % v)
	var long_down := _ride(3.0, 60.0, 0.0, 0.0, false, false, -down)
	near(long_down, 16.0, "the downhill is capped at 16 m/s", 0.01)
	var up := _ride(0.0, 30.0, 1.0, 0.0, false, false, sin(deg_to_rad(6.0)))
	check(up > 1.0 and up < 5.0, "pedalling up a 6 degree hill is slow (%.2f)" % up)
	check(_ride(2.0, 10.0, 0.0, 0.0, false, false, sin(deg_to_rad(6.0))) == 0.0, "coasting uphill stops and never rolls backward")


func test_braking() -> void:
	var v := _ride(7.0, 1.0, 0.0, 1.0, false, false, 0.0)
	check(v < 3.5, "S brakes from 7 m/s to under 3.5 in a second (%.2f)" % v)
	var h := _ride(7.0, 1.0, 0.0, 0.0, true, false, 0.0)
	check(h == 0.0, "Space brakes hard to a stop within a second")
	var down := _ride(14.0, 2.0, 0.0, 1.0, false, false, -sin(deg_to_rad(8.0)))
	check(down < 14.0, "S still slows the bike on an 8 degree downhill (%.2f)" % down)


func test_lean_formula() -> void:
	var k := 0.1
	near(BikeRules.lean(5.0, k), atan(25.0 * k / 9.8), "lean = atan(v² κ / g)", 0.0001)
	near(BikeRules.lean(5.0, -k), -atan(25.0 * k / 9.8), "leans the other way for a right turn", 0.0001)
	near(BikeRules.lean(15.0, 1.0), deg_to_rad(30.0), "clamped at 30 degrees", 0.0001)
	near(BikeRules.lean(0.0, 1.0), 0.0, "no lean standing still", 0.0001)


func test_steering_falls_with_speed() -> void:
	var last := 10.0
	for v in [0.5, 2.0, 4.0, 7.0, 11.0, 16.0]:
		var s := BikeRules.max_steer(v)
		check(s <= last, "max steer falls with speed (%.3f at %.1f)" % [s, v])
		last = s
	# at full steer the turn never asks more than 30 degrees of lean past walking pace
	for v in [4.0, 7.0, 11.0]:
		var lean := BikeRules.lean(v, BikeRules.curvature(BikeRules.max_steer(v)))
		check(lean < deg_to_rad(30.0), "full steer at %.0f m/s leans %.1f degrees" % [v, rad_to_deg(lean)])
	near(BikeRules.yaw_rate(4.0, 0.2), 4.0 * tan(0.2) / BikeRules.WHEELBASE, "yaw rate = v tan(steer) / wheelbase", 0.0001)


func test_crank_cadence() -> void:
	var v := 5.0
	var want := v / (TAU * BikeRules.WHEEL_R) * 60.0 / BikeRules.GEAR
	near(BikeRules.crank_rpm(v, 1.0), want, "crank rpm = wheel rpm / gear", 0.01)
	check(BikeRules.crank_rpm(v, 0.0) == 0.0, "coasting: the crank stops")
	check(BikeRules.crank_rpm(15.0, 1.0) == 0.0, "above the cadence limit the crank stops even with W held")
	check(BikeRules.crank_rpm(11.0, 1.0) > 0.0, "a sprint at 11 m/s is still pedalled")
	near(BikeRules.wheel_rate(2.8), 10.0, "wheels spin at v / r", 0.001)


# The pedal circle is always inside the child's leg reach from the saddle,
# with the knee still bent at the bottom of the stroke.
func test_pedals_within_leg_reach() -> void:
	var hip: Vector3 = BikePose.HIP_SEAT
	var legs := BikePose.THIGH_M + BikePose.CALF_M
	var worst_far := 0.0
	var worst_near := 10.0
	for i in 36:
		var a := float(i) / 36.0 * TAU
		for side in [1.0, -1.0]:
			var ball: Vector3 = BikePose.pedal_point(a, side) + Vector3(0.0, BikePose.SOLE, 0.0)
			var ankle: Vector3 = ball - BikePose.foot_dir(a, side) * BikePose.FOOT_M
			var d := Vector2(ankle.y - hip.y, ankle.z - hip.z).length()
			worst_far = maxf(worst_far, d)
			worst_near = minf(worst_near, d)
	check(worst_far < legs * 0.97, "bottom of the stroke: knee still bent (%.3f of %.3f)" % [worst_far, legs])
	check(worst_near > absf(BikePose.THIGH_M - BikePose.CALF_M) + 0.08, "top of the stroke is reachable (%.3f)" % worst_near)


# Walking the bike back (S from a stop): its own rule, so step_speed above
# still never rolls backward.
func test_walking_the_bike_back() -> void:
	var v := 0.0
	for i in int(0.5 / DT):
		v = BikeRules.step_reverse(v, true, DT)
	check(v < -0.5 and v > -1.0, "holding S from a stop walks the bike back (%.2f m/s after 0.5 s)" % v)
	for i in int(3.0 / DT):
		v = BikeRules.step_reverse(v, true, DT)
	near(v, -BikeRules.REVERSE_MAX, "backward at no more than a walk (1 m/s)", 0.0001)
	var s := v
	for i in int(0.5 / DT):
		s = BikeRules.step_reverse(s, false, DT)
	check(s == 0.0, "letting go of S stops it within half a second")
	var f := 0.2
	f = BikeRules.step_reverse(f, true, DT)
	check(f >= 0.0 and f < 0.2, "still rolling forward: S brakes to a stop first (%.3f)" % f)
	for i in int(1.0 / DT):
		f = BikeRules.step_reverse(f, true, DT)
	check(f < 0.0, "...and then walks it back")
	check(BikeRules.step_speed(-0.6, 0.0, 0.0, false, false, 0.0, DT) == 0.0, "step_speed never carries a backward speed on")

extends "res://tests/TestCase.gd"
# Dinh thự hoang (game/life/Manor.gd): the stair ramps against the drawn
# steps, the landings they meet, the climb from the ground floor to the roof
# by the analytic ground alone, the rooms and the roof; the door creak.

const Manor = preload("res://game/life/village/Manor.gd")


func test_ramp_slope_is_walkable() -> void:
	var deg := rad_to_deg(atan(Manor.SLOPE))
	near(deg, 17.7, "a flight rises 0.3 m per 0.94 m step", 0.1)
	check(deg < 50.0, "under the player's floor_max_angle (50)")


func test_ramps_run_through_the_middle_of_every_step() -> void:
	var worst := 0.0
	for b in Manor.WEST_BASES:
		var z := Manor.FLIGHT_S + 0.01
		while z < Manor.FLIGHT_N:
			worst = maxf(worst, absf(Manor.west_ramp(z, b) - Manor.tread_top(z, b, true)))
			z += 0.02
	for b in Manor.EAST_BASES:
		var z := Manor.FLIGHT_S + 0.01
		while z < Manor.FLIGHT_N:
			worst = maxf(worst, absf(Manor.east_ramp(z, b) - Manor.tread_top(z, b, false)))
			z += 0.02
	check(worst <= 0.151, "the drawn tread is never more than half a riser off the ramp (worst %.3f m)" % worst)


func test_ramps_meet_their_landings() -> void:
	for b in Manor.WEST_BASES:
		near(Manor.west_ramp(Manor.FLIGHT_S - Manor.LEAD, b), b, "west flight starts on its south landing", 0.001)
		near(Manor.west_ramp(Manor.FLIGHT_N, b), b + 3.0, "and ends level with the north landing", 0.001)
		near(Manor.tread_top(Manor.FLIGHT_N - 0.01, b, true), b + 3.0, "whose top step is the landing height")
	for b in Manor.EAST_BASES:
		near(Manor.east_ramp(Manor.FLIGHT_N + Manor.LEAD, b), b, "east flight starts on its north landing", 0.001)
		near(Manor.east_ramp(Manor.FLIGHT_S, b), b + 3.0, "and ends level with the south landing", 0.001)
		near(Manor.tread_top(Manor.FLIGHT_S + 0.01, b, false), b + 3.0, "whose top step is the landing height")


# Walks the switchback from the ground floor to the roof on ground() alone,
# 2 cm at a time: never a jump of more than a ramp's rise per 2 cm.
func test_climb_to_the_roof_is_continuous() -> void:
	var h := 0.0
	var worst := 0.0
	var path: Array = [] # [x, z] waypoints
	path.append([70.8, -95.2])
	for i in 5:
		var west := i % 2 == 0
		var x := 70.8 if west else 72.8
		path.append([x, -84.3 if west else -95.2])
		if i < 4:
			path.append([72.8 if west else 70.8, -84.3 if west else -95.2])
	var pos := Vector2(70.8, -95.2)
	h = Manor.ground(pos.x, pos.y, h)
	for wp in path:
		var target := Vector2(wp[0], wp[1])
		while pos.distance_to(target) > 0.01:
			pos = pos.move_toward(target, 0.02)
			var g := Manor.ground(pos.x, pos.y, h)
			worst = maxf(worst, absf(g - h))
			h = g
	near(h, 15.0, "the switchback ends on the roof")
	check(worst <= 0.02 * Manor.SLOPE + 0.001, "no step on the way up (worst %.3f m per 2 cm)" % worst)


func test_rooms_and_roof() -> void:
	near(Manor.ground(56.6, -92.4, 7.0), 6.0, "a room on storey 2 from just above it")
	near(Manor.ground(56.6, -92.4, 0.2), 0.0, "the ground floor from the ground floor")
	near(Manor.ground(65.3, -85.8, 15.3), 15.0, "the roof over the east strip")
	near(Manor.ground(56.6, -85.8, 15.3), 12.0, "the collapsed north-west quarter falls to storey 4")
	check(Manor.ground(40.0, -89.0, 0.0) == -INF, "outside the manor: none")
	check(Manor.ground(71.9, -90.0, 3.0) == -INF, "in the wall between the stair lanes: none")
	check(Manor.storey(0.0) == 0 and Manor.storey(3.05) == 1 and Manor.storey(14.4) == 4 and Manor.storey(15.2) == 5, "storeys by height")


func test_creak_is_a_short_sound() -> void:
	var w := Manor.make_creak(0.95, false)
	var n := w.data.size() / 2
	near(float(n) / float(w.mix_rate), 0.95, "the creak lasts its length", 0.01)
	var loud := 0
	for i in range(0, n, 50):
		if absi(w.data.decode_s16(i * 2)) > 3000:
			loud += 1
	check(loud > n / 50 / 10, "and is audible, not silence (%d loud samples)" % loud)

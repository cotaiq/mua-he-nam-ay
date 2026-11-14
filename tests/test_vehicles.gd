extends "res://tests/TestCase.gd"
# VehicleRules (vehicles fix, 2026-09-27): right-hand lanes from road
# corners, filleted corners and U-turns, arc-length sampling, the look-ahead
# gap, braking to a stop short of an obstacle and pulling away again, curve
# speed limits, wheel spin, start spacing, the horn timer, footprints and the
# lane swerve offsets; plus VehicleMeshes building outward-facing meshes of
# modest size and the generated horn.

const VR = preload("res://game/life/vehicles/VehicleRules.gd")
const VM = preload("res://game/life/vehicles/VehicleMeshes.gd")
const DT := 1.0 / 60.0


func _square(size: float) -> Array:
	# clockwise in the (x, z) plane seen from above = right turns in this game's frame
	return [Vector2(0.0, 0.0), Vector2(size, 0.0), Vector2(size, size), Vector2(0.0, size)]


func test_lane_is_on_the_right() -> void:
	var lane: Array = VR.offset_corners([Vector2(0.0, 0.0), Vector2(50.0, 0.0)], 1.5, false)
	# heading +x: right = right_of((1, 0)) = (0, 1)
	check((lane[0] as Vector2).is_equal_approx(Vector2(0.0, 1.5)) and (lane[1] as Vector2).is_equal_approx(Vector2(50.0, 1.5)), "a lane heading +x sits 1.5 m toward +z (%s)" % [lane])
	var back: Array = VR.offset_corners([Vector2(50.0, 0.0), Vector2(0.0, 0.0)], 1.5, false)
	check(absf((back[0] as Vector2).y + 1.5) < 0.001, "the opposite direction keeps to its own right (%s)" % [back])
	var f := Vector2(0.0, 1.0)
	check(VR.right_of(f).is_equal_approx(Vector2(-1.0, 0.0)), "heading +z the right hand is -x (Godot: forward x up)")


func test_route_samples_evenly_and_closes() -> void:
	var path: PackedVector2Array = VR.build_route(_square(40.0), 1.5, 6.0, true)
	var cum: PackedFloat32Array = VR.cumulative(path, true)
	var total := VR.length_of(cum)
	check(total > 120.0 and total < 160.0, "a 40 m square lane is ~130-150 m round (%.1f)" % total)
	var worst := 0.0
	for i in path.size():
		worst = maxf(worst, path[i].distance_to(path[(i + 1) % path.size()]))
	check(worst <= 1.05, "samples are at most ~1 m apart, including the closing edge (%.3f)" % worst)
	check(VR.point_at(path, cum, 10.0).distance_to(VR.point_at(path, cum, 10.0 + total)) < 0.001, "arc length wraps round the loop")
	var p := VR.point_at(path, cum, 37.3)
	near(VR.nearest_s(path, cum, p), 37.3, "nearest_s finds a point's arc length", 0.6)


func test_right_turns_are_tighter_than_left() -> void:
	var sq := _square(40.0)
	var right: PackedVector2Array = VR.build_route(sq, 0.0, 8.0, true, 3.0)
	var rev := sq.duplicate()
	rev.reverse()
	var left: PackedVector2Array = VR.build_route(rev, 0.0, 8.0, true, 3.0)
	var d_right := INF
	var d_left := INF
	for q in right:
		d_right = minf(d_right, q.distance_to(Vector2(40.0, 0.0)))
	for q in left:
		d_left = minf(d_left, q.distance_to(Vector2(40.0, 0.0)))
	near(d_right, 3.0 * (sqrt(2.0) - 1.0), "a right turn cuts the corner with the tight radius", 0.2)
	near(d_left, 8.0 * (sqrt(2.0) - 1.0), "a left turn swings wide", 0.3)


func test_u_turn_is_a_half_circle() -> void:
	var path: PackedVector2Array = VR.build_route([Vector2(0.0, 30.0), Vector2(0.0, -40.0)], 2.0, 5.0, true)
	var far := INF
	var xs := []
	for q in path:
		far = minf(far, q.y)
		if absf(q.y) < 0.5:
			xs.append(q.x)
	check(far < -40.0 - 1.5 and far > -40.0 - 2.3, "the doubling-back end rounds about the lane width past the corner (%.2f)" % far)
	var both := false
	for x in xs:
		for y in xs:
			if absf(float(x) - float(y) - 4.0) < 0.2:
				both = true
	check(both, "the two directions run 4 m apart (2 m lanes either side) (%s)" % [xs])


func test_pose_steers_into_corners() -> void:
	var path: PackedVector2Array = VR.build_route([Vector2(0.0, 0.0), Vector2(60.0, 0.0), Vector2(60.0, 60.0), Vector2(0.0, 60.0)], 0.0, 8.0, true)
	var cum: PackedFloat32Array = VR.cumulative(path, true)
	var straight: Dictionary = VR.pose(path, cum, 25.0, 2.8)
	near(float(straight.yaw), atan2(1.0, 0.0), "on the first straight the body points +x", 0.01)
	near(float(straight.steer), 0.0, "and the wheels are straight", 0.01)
	var s_corner := VR.nearest_s(path, cum, Vector2(58.0, 2.0))
	var corner: Dictionary = VR.pose(path, cum, s_corner, 2.8)
	check(absf(float(corner.steer)) > 0.1, "in the corner the front wheels are turned (%.2f)" % float(corner.steer))


func test_gap_ahead_sees_only_the_lane() -> void:
	var path: PackedVector2Array = VR.resample([Vector2(0.0, 0.0), Vector2(0.0, 100.0), Vector2(-20.0, 100.0), Vector2(-20.0, 0.0)], true)
	var cum: PackedFloat32Array = VR.cumulative(path, true)
	var ahead := VR.gap_ahead(path, cum, 10.0, 2.0, 0.9, [Vector3(0.0, 20.0, 0.4)])
	near(ahead, 20.0 - 10.0 - 2.0 - 0.4 - sqrt(pow(0.9 + 0.4 + VR.SIDE_MARGIN, 2.0)), "a person 10 m ahead leaves ~6 m (%.2f)" % ahead, 0.6)
	check(VR.gap_ahead(path, cum, 10.0, 2.0, 0.9, [Vector3(3.5, 18.0, 0.4)]) == INF, "someone 3.5 m to the side of the lane is not in the way")
	check(VR.gap_ahead(path, cum, 10.0, 2.0, 0.9, [Vector3(0.0, 4.0, 0.4)]) == INF, "someone behind is not in the way")
	check(VR.gap_ahead(path, cum, 10.0, 2.0, 0.9, [Vector3(0.0, 40.0, 0.4)]) == INF, "someone beyond the look-ahead is not (yet) in the way")
	check(VR.gap_ahead(path, cum, 10.0, 2.0, 0.9, [Vector3(0.5, 11.0, 0.4)]) < 0.0, "someone already beside the bonnet gives a negative gap")


func test_brakes_to_a_stop_and_pulls_away() -> void:
	var path: PackedVector2Array = VR.resample([Vector2(0.0, 0.0), Vector2(0.0, 400.0), Vector2(-30.0, 400.0), Vector2(-30.0, 0.0)], true)
	var cum: PackedFloat32Array = VR.cumulative(path, true)
	var s := 10.0
	var v := 8.0
	var obstacle := [Vector3(0.0, 45.0, 0.45)]
	var min_free := INF
	for i in 60 * 10:
		var free := VR.gap_ahead(path, cum, s, 2.2, 0.9, obstacle)
		min_free = minf(min_free, free)
		v = VR.step_speed(v, VR.target_speed(free, 8.0), DT)
		s += v * DT
	check(v < 0.05, "a car at 8 m/s comes to a stop for someone in its lane (v %.2f)" % v)
	check(min_free > 0.8, "it stops short, never touching (closest %.2f m)" % min_free)
	near(min_free, VR.STOP_GAP, "about STOP_GAP from them", 0.8)
	var stopped_s := s
	for i in 60 * 6:
		var free := VR.gap_ahead(path, cum, s, 2.2, 0.9, [])
		v = VR.step_speed(v, VR.target_speed(free, 8.0), DT)
		s += v * DT
	check(s > stopped_s + 20.0 and v > 7.0, "with the lane clear it pulls away again (%.1f m, %.1f m/s)" % [s - stopped_s, v])
	check(VR.step_speed(0.0, 8.0, 1.0) <= VR.ACCEL + 0.001, "pulling away is gradual")


func test_curve_limits_slow_before_corners() -> void:
	var path: PackedVector2Array = VR.build_route([Vector2(0.0, 0.0), Vector2(100.0, 0.0), Vector2(100.0, 100.0), Vector2(0.0, 100.0)], 0.0, 6.0, true)
	var cum: PackedFloat32Array = VR.cumulative(path, true)
	var lim := VR.curve_limits(path, 12.0)
	var mid := VR.limit_at(lim, cum, VR.nearest_s(path, cum, Vector2(50.0, 0.0)))
	var corner := VR.limit_at(lim, cum, VR.nearest_s(path, cum, Vector2(98.3, 1.7)))
	var before := VR.limit_at(lim, cum, VR.nearest_s(path, cum, Vector2(88.0, 0.0)))
	near(mid, 12.0, "mid-straight the limit is the top speed")
	check(corner < 5.0 and corner > 2.5, "a 6 m corner is taken at walking-bike pace (%.2f m/s)" % corner)
	check(before > corner and before < 12.0, "and the car is already slowing before it (%.2f)" % before)


func test_wheel_spin_spacing_and_horn_timer() -> void:
	near(VR.wheel_spin(0.3, TAU * 0.34, 0.34), 0.3, "one wheel circumference is one full turn", 0.001)
	check(VR.wheel_spin(0.0, 0.1, 0.34) > 0.0, "rolling forward spins the wheel forward")
	near(VR.spacing(300.0, 3, 1), 100.0, "three vehicles on a 300 m lane start 100 m apart")
	near(VR.spacing(300.0, 3, 2, 250.0), 150.0, "an offset wraps round", 0.001)
	check(not VR.honk_due(1.0, -1.0), "no horn in the first 1.5 s of waiting")
	check(VR.honk_due(1.6, -1.0), "the horn after 1.5 s")
	check(not VR.honk_due(3.0, 1.6), "not again straight away")
	check(VR.honk_due(5.7, 1.6), "again after 4 s more")
	check(not VR.honk_due(13.7, 9.7, VR.HONK_MAX), "after three horns in a row it gives the horn a rest")
	check(VR.honk_due(30.0, 9.7, VR.HONK_MAX), "and tries again after a long pause")


func test_footprints() -> void:
	check(VR.in_footprint(Vector2(0.5, 1.5), Vector2.ZERO, 0.0, 0.9, 2.3, 0.0), "a point on the bonnet is inside")
	check(not VR.in_footprint(Vector2(1.5, 0.0), Vector2.ZERO, 0.0, 0.9, 2.3, 0.0), "a point beside the door is outside")
	check(VR.in_footprint(Vector2(1.5, 0.0), Vector2.ZERO, 0.0, 0.9, 2.3, 0.7), "unless grown by a body radius")
	check(VR.in_footprint(Vector2(1.8, 0.2), Vector2.ZERO, PI * 0.5, 0.9, 2.3, 0.0), "the footprint turns with the yaw")
	check(VR.footprints_overlap(Vector2.ZERO, 0.0, 0.9, 2.3, Vector2(0.0, 4.0), 0.0, 0.9, 2.3), "nose to tail 4 m apart overlaps (4.6 m long cars)")
	check(not VR.footprints_overlap(Vector2.ZERO, 0.0, 0.9, 2.3, Vector2(3.2, 0.0), PI, 0.9, 2.3), "passing in opposite lanes 3.2 m apart does not")
	check(VR.footprints_overlap(Vector2.ZERO, 0.0, 0.9, 2.3, Vector2(1.5, 2.0), PI * 0.5, 0.9, 2.3), "a car across the bonnet does")


func test_swerve_offsets_ease_round_a_post() -> void:
	var raw := PackedFloat32Array()
	raw.resize(60)
	raw[30] = 0.75
	var out := VR.smooth_offsets(raw, false)
	near(out[30], 0.75, "the full offset is kept at the post")
	check(out[28] > 0.7 and out[32] > 0.7, "and held a few metres either side")
	check(out[22] > 0.0 and out[22] < out[27], "eased in before it")
	near(out[10], 0.0, "and none far away")
	var path := PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.0, 1.0), Vector2(0.0, 2.0)])
	var shifted := VR.shift_path(path, PackedFloat32Array([0.0, 1.0, 0.0]))
	check(shifted[1].x > 0.9, "a positive offset moves the lane left of travel (toward the road's centre) (%s)" % shifted[1])


func test_meshes_face_outward_and_stay_modest() -> void:
	var mats := {}
	var k = VM.new({})
	k.rbox("paint", Vector3(1.0, 2.0, 3.0), Vector3(1.8, 0.6, 4.0), 0.12)
	var mesh: ArrayMesh = k.commit(mats)
	var arr := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var outward := 0
	for i in verts.size():
		if norms[i].dot(verts[i] - Vector3(1.0, 2.0, 3.0)) > 0.0:
			outward += 1
	check(outward == verts.size(), "every rounded-box normal faces out (%d/%d): clockwise front faces" % [outward, verts.size()])
	var k2 = VM.new({})
	k2.extrude("paint", VM.arch_profile([Vector2(2.3, 0.9), Vector2(-2.3, 0.9)], -2.3, 2.3, 0.36, [[-1.4, 0.43, 0.34], [1.4, 0.43, 0.34]]), 0.9, 0.07)
	var em: ArrayMesh = k2.commit(mats)
	check(em.get_surface_count() == 1 and em.surface_get_array_len(0) > 100, "an arched side profile extrudes into a closed body")
	var builds := {"sedan": VM.sedan(mats), "jeep": VM.jeep(mats), "truck": VM.truck(mats), "bus": VM.bus(mats), "moto": VM.moto(mats)}
	for kind in builds:
		var d: Dictionary = builds[kind]
		var m: ArrayMesh = d.mesh
		var tris := 0
		for si in m.get_surface_count():
			var n := m.surface_get_array_index_len(si)
			tris += (n if n > 0 else m.surface_get_array_len(si)) / 3
		check(tris > 400 and tris < 30000, "%s: a detailed but modest body (%d triangles)" % [kind, tris])
		check(d.wheels.size() >= 2 and not d.hull.is_empty() and d.half_w > 0.2, "%s: wheels, a hull and a footprint" % kind)
	var w: ArrayMesh = VM.wheel(mats, 0.34, 0.19, 0.62, "cap")
	check(w.get_surface_count() >= 2, "a wheel has a tyre and a rim")


func test_horn_is_a_short_double_beep() -> void:
	var s: AudioStreamWAV = preload("res://game/life/vehicles/Vehicles.gd").make_horn(410.0, 500.0, [[0.16, 0.09], [0.32, 0.0]])
	near(float(s.data.size()) / 2.0 / float(s.mix_rate), 0.57, "bíp bíp lasts ~0.57 s", 0.01)
	var loud := 0
	for i in range(0, s.data.size(), 2):
		var v := s.data[i] | (s.data[i + 1] << 8)
		if v > 32767:
			v -= 65536
		if absi(v) > 3000:
			loud += 1
	check(loud > 2000, "and is actually audible (%d loud samples)" % loud)

extends "res://tests/TestCase.gd"
# Plan 5b V1: RoadPath (nearest road + a route along it) and the Minsk
# motorbike that drives such a route (build, drive, arrived, footprint).

const RoadPath = preload("res://game/combat_fx/RoadPath.gd")
const Minsk = preload("res://game/combat_fx/Minsk.gd")


class FakeTransit:
	var data := {
		"pave": [{"name": "straight", "pts": [[0.0, 0.0], [200.0, 0.0]]}],
		"village_loops": {"loop": [[500.0, 500.0], [560.0, 500.0], [560.0, 540.0], [500.0, 540.0]]},
	}


class FakeTerrain:
	var ok := true
	var meta := {"roads": [{"name": "w", "kind": "asphalt", "width": 7.0, "pts": [[-300.0, 300.0], [-300.0, 400.0], [-300.0, 500.0]]}]}


class FakeTraffic:
	var puts := 0
	var last_id := -1
	var last_sys := ""
	var last_pos := Vector2.ZERO
	var live := {}

	func put(id: int, sys: String, pos2: Vector2, _yaw: float, _hw: float, _hl: float) -> void:
		puts += 1
		last_id = id
		last_sys = sys
		last_pos = pos2
		live[id] = true

	func drop(id: int) -> void:
		live.erase(id)


class FakeGame:
	var transit = FakeTransit.new()
	var world_terrain = null
	var traffic = FakeTraffic.new()

	func _ground_height(x: float, _z: float, _ref := 0.0) -> float:
		return x * 0.01


func _road(with_world := false) -> RoadPath:
	var g := FakeGame.new()
	if with_world:
		g.world_terrain = FakeTerrain.new()
	var r := RoadPath.new()
	r.setup(g)
	return r


func test_nearest_road_finds_the_road_within_range() -> void:
	var r := _road()
	var hit := r.nearest_road(Vector3(50.0, 5.0, 30.0))
	check(not hit.is_empty(), "a road 30 m away is found")
	if hit.is_empty():
		return
	near(hit.point.x, 50.0, "the point is the foot of the perpendicular", 0.01)
	near(hit.point.z, 0.0, "the point is on the road line", 0.01)
	near(hit.point.y, 0.5, "the point stands on the ground (0.01 * x)", 0.01)
	near(hit.dir.length(), 1.0, "dir is a unit vector", 0.001)
	near(absf(hit.dir.x), 1.0, "dir runs along the road", 0.001)
	near(hit.dir.y, 0.0, "dir is horizontal", 0.001)


func test_nearest_road_is_empty_when_far() -> void:
	var r := _road()
	check(r.nearest_road(Vector3(50.0, 0.0, 61.0)).is_empty(), "more than 60 m from any road: nothing")
	check(not r.nearest_road(Vector3(50.0, 0.0, 61.0), 80.0).is_empty(), "a larger reach finds it")
	check(r.nearest_road(Vector3(-900.0, 0.0, 900.0)).is_empty(), "the middle of nowhere: nothing")


func test_nearest_road_uses_village_loops_and_world_roads() -> void:
	var r := _road(true)
	var loop := r.nearest_road(Vector3(530.0, 0.0, 495.0))
	check(not loop.is_empty(), "a village loop counts")
	if not loop.is_empty():
		near(loop.point.z, 500.0, "on the loop's south side", 0.01)
	var world := r.nearest_road(Vector3(-290.0, 0.0, 420.0))
	check(not world.is_empty(), "a world road counts")
	if not world.is_empty():
		near(world.point.x, -300.0, "on the world road", 0.01)
	var without := _road(false)
	check(without.nearest_road(Vector3(-290.0, 0.0, 420.0)).is_empty(), "without the terrain there is no world road")


func test_route_to_ends_at_the_target_with_short_steps() -> void:
	var r := _road()
	var pts := r.route_to(Vector3(150.0, 0.0, 2.0))
	check(pts.size() > 10, "a route of many points (%d)" % pts.size())
	if pts.size() < 2:
		return
	var last := pts[pts.size() - 1]
	check(Vector2(last.x, last.z).distance_to(Vector2(150.0, 2.0)) < 4.0, "ends within 4 m of the target (%s)" % last)
	var worst := 0.0
	for i in pts.size() - 1:
		worst = maxf(worst, pts[i].distance_to(pts[i + 1]))
	check(worst <= 4.0, "every step is at most 4 m (%.2f)" % worst)
	near(Vector2(pts[0].x, pts[0].z).distance_to(Vector2(150.0, 0.0)), 120.0, "starts 120 m back along the road", 1.0)
	near(pts[0].y, pts[0].x * 0.01, "y follows the ground", 0.01)


func test_route_runs_in_the_right_hand_lane() -> void:
	var r := _road()
	# the road runs along +x; driving east the right-hand side is +z (Transit: centre + (-t.y, t.x) * lane)
	var east := r.route_to(Vector3(150.0, 0.0, 0.0))
	check(east.size() > 10, "an east-going route")
	for p in east:
		near(p.z, 1.6, "east-going points are 1.6 m right of the centreline", 0.01)
	var worst := 0.0
	for i in east.size() - 1:
		worst = maxf(worst, east[i].distance_to(east[i + 1]))
	check(worst <= 4.0, "steps still at most 4 m with the offset (%.2f)" % worst)
	# the run-up from the far end drives west: the right-hand side is -z
	var west := r.route_to(Vector3(40.0, 0.0, 0.0))
	check(west.size() > 10, "a west-going route")
	for p in west:
		near(p.z, -1.6, "west-going points are 1.6 m right of the centreline (the other side)", 0.01)
	# the same holds in Transit's own convention
	var t := Vector2(1.0, 0.0)
	near((Vector2(-t.y, t.x) * 1.6).y, 1.6, "Transit's right vector for eastward travel is +z", 0.001)


func test_route_lane_is_kept_round_a_bend() -> void:
	var r := _road()
	var pts := r.route_to(Vector3(560.0, 0.0, 520.0), 90.0) # the loop's east side, from round the corner
	check(pts.size() > 10, "a route round the loop's corner")
	var worst := 0.0
	for i in pts.size() - 1:
		worst = maxf(worst, pts[i].distance_to(pts[i + 1]))
	check(worst <= 4.0, "steps at most 4 m round the corner (%.2f)" % worst)
	# the loop runs 500,500 -> 560,500 -> 560,540 (turning toward +z); the end of the route is on
	# the east side heading +z, whose right-hand side is -x
	var last := pts[pts.size() - 1]
	near(last.x, 560.0 - 1.6, "on the east side the lane is 1.6 m inside (west)", 0.05)


func test_route_turns_round_when_there_is_no_road_behind() -> void:
	var r := _road()
	var pts := r.route_to(Vector3(40.0, 0.0, 0.0))
	check(pts.size() > 10, "still a full route")
	if pts.size() < 2:
		return
	near(Vector2(pts[0].x, pts[0].z).distance_to(Vector2(40.0, 0.0)), 120.0, "the run-up comes from the other end", 1.0)
	near(pts[0].x, 160.0, "so it starts on the far side", 1.0)


func test_route_on_a_closed_loop_wraps() -> void:
	var r := _road()
	# the loop is 200 m round; the target is on its south side at x = 510
	var pts := r.route_to(Vector3(510.0, 0.0, 500.0), 60.0)
	check(pts.size() > 5, "a route on the loop")
	if pts.is_empty():
		return
	var last := pts[pts.size() - 1]
	check(Vector2(last.x, last.z).distance_to(Vector2(510.0, 500.0)) < 4.0, "ends at the target")
	near(Vector2(pts[0].x, pts[0].z).distance_to(Vector2(510.0, 500.0)), 60.0, "starts 60 m back (round the corner)", 25.0)


func test_road_lists_are_read_late_when_the_sources_were_not_ready() -> void:
	var g := FakeGame.new()
	g.transit = null
	var r := RoadPath.new()
	r.setup(g)
	check(r.nearest_road(Vector3(50.0, 0.0, 5.0)).is_empty(), "no transit yet: nothing")
	g.transit = FakeTransit.new()
	check(not r.nearest_road(Vector3(50.0, 0.0, 5.0)).is_empty(), "the road appears once transit is loaded")
	g.world_terrain = FakeTerrain.new()
	check(not r.nearest_road(Vector3(-290.0, 0.0, 420.0)).is_empty(), "and the world road once world_terrain is ok")


func test_route_is_empty_off_the_roads() -> void:
	var r := _road()
	check(r.route_to(Vector3(-900.0, 0.0, 900.0)).is_empty(), "no road near the target: no route")


func test_minsk_has_rider_and_pillion_markers() -> void:
	var m := Minsk.new()
	var node := m.build()
	check(node != null, "build returns a node")
	var markers := node.find_children("*", "Marker3D", true, false)
	check(markers.size() == 2, "two markers (%d)" % markers.size())
	check(node.find_child("Rider", true, false) is Marker3D, "a Rider marker")
	check(node.find_child("Pillion", true, false) is Marker3D, "a Pillion marker")
	var rider := node.find_child("Rider", true, false) as Marker3D
	var pillion := node.find_child("Pillion", true, false) as Marker3D
	if rider != null and pillion != null:
		check(rider.position.y > 0.6 and rider.position.y < 1.1, "the rider sits at seat height (%.2f)" % rider.position.y)
		check(pillion.position.z < rider.position.z, "the pillion sits behind the rider")
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	check(meshes.size() >= 3, "a body and its wheels (%d meshes)" % meshes.size())
	var fw := node.find_child("FrontWheel", true, false) as Node3D
	var rw := node.find_child("RearWheel", true, false) as Node3D
	check(fw != null and rw != null, "two wheels")
	if fw != null and rw != null and rider != null:
		check(fw.position.z > rider.position.z and rw.position.z < rider.position.z, "the seat is between the wheels")
	# a solid body the child cannot walk through
	var hull := node.find_child("Hull", true, false) as CollisionObject3D
	check(hull != null and hull.get_child_count() >= 1 and hull.collision_layer != 0, "the bike has a solid hull")
	m.free()


func _straight(n: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var x := 0.0
	while x <= n:
		pts.append(Vector3(x, 0.0, 0.0))
		x += 2.0
	return pts


func test_minsk_drives_a_path_and_arrives() -> void:
	var g := FakeGame.new()
	var m := Minsk.new()
	m.setup(g)
	m.build()
	var got := [0]
	m.arrived.connect(func(): got[0] += 1)
	check(not m.is_driving(), "not driving before drive()")
	m.drive(_straight(60.0), 9.0)
	check(m.is_driving(), "driving after drive()")
	var t := 0.0
	var top := 0.0
	var prev := m.position
	while m.is_driving() and t < 60.0:
		m._process(1.0 / 30.0)
		t += 1.0 / 30.0
		top = maxf(top, m.position.distance_to(prev) * 30.0)
		prev = m.position
	check(not m.is_driving(), "it arrives within a minute (t=%.1f)" % t)
	check(got[0] == 1, "arrived fires once (%d)" % got[0])
	check(m.position.distance_to(Vector3(60.0, 0.0, 0.0)) < 1.5, "it stops at the end of the path (%s)" % m.position)
	check(top <= 9.6, "never faster than the cruise speed (%.2f)" % top)
	check(top > 6.0, "but it does get up to speed (%.2f)" % top)
	check(g.traffic.puts > 20, "the footprint was registered every tick (%d)" % g.traffic.puts)
	check(g.traffic.last_sys == "minsk", "as system minsk")
	check(g.traffic.live.is_empty(), "and dropped on arrival")
	m.free()


func test_minsk_drops_its_footprint_when_freed_mid_ride() -> void:
	var g := FakeGame.new()
	var parent := Node3D.new()
	var m := Minsk.new()
	m.setup(g)
	parent.add_child(m)
	m.build()
	m.drive(_straight(100.0), 9.0)
	for i in 30:
		m._process(1.0 / 30.0)
	check(not g.traffic.live.is_empty(), "footprint live while driving")
	check(g.traffic.last_id >= 1800 and g.traffic.last_id < 4000, "its id is below Traffic.RAIL_IDS (%d)" % g.traffic.last_id)
	# the scene is freed without arriving: _exit_tree must drop the footprint.
	# (The runner's SceneTree is still in _initialize, so nothing can really be
	# added to it; _exit_tree is called by hand.)
	m._exit_tree()
	check(g.traffic.live.is_empty(), "leaving the tree removes the footprint")
	m.free()
	parent.free()
	var m2 := Minsk.new()
	m2.setup(g)
	m2.build()
	m2.drive(_straight(100.0), 9.0)
	for i in 10:
		m2._process(1.0 / 30.0)
	check(not g.traffic.live.is_empty(), "footprint live again")
	m2.stop()
	check(g.traffic.live.is_empty(), "stop() removes the footprint")
	check(not m2.is_driving(), "and stops driving")
	m2.free()


func test_minsk_with_no_path_still_answers_arrived() -> void:
	var m := Minsk.new()
	m.setup(FakeGame.new())
	m.build()
	var got := [0]
	m.arrived.connect(func(): got[0] += 1)
	m.drive(PackedVector3Array(), 9.0)
	check(got[0] == 1, "an empty path fires arrived (out of the tree: at once) (%d)" % got[0])
	check(not m.is_driving(), "and does not drive")
	m.free()
	var m2 := Minsk.new()
	m2.setup(FakeGame.new())
	m2.build()
	check(not m2.is_processing(), "idle: _process is off after build()")
	m2.drive(_straight(20.0), 9.0)
	check(m2.is_processing(), "driving: _process is on")
	m2.stop()
	check(not m2.is_processing(), "stopped: _process is off again")
	m2.free()


func test_minsk_faces_along_the_path_and_leans_in_a_turn() -> void:
	var g := FakeGame.new()
	var m := Minsk.new()
	m.setup(g)
	m.build()
	# an arc of radius 15 m, turning from +x toward -z
	var pts := PackedVector3Array()
	for i in 40:
		pts.append(Vector3(0.0, 0.0, 0.0) + Vector3(cos(-PI * 0.5 + i * 0.02 * PI) * 15.0, 0.0, 15.0 + sin(-PI * 0.5 + i * 0.02 * PI) * 15.0) * Vector3(1, 1, -1))
	m.drive(pts, 8.0)
	var max_lean := 0.0
	for i in 600:
		m._process(1.0 / 30.0)
		max_lean = maxf(max_lean, absf(m.lean_angle()))
		if not m.is_driving():
			break
	check(max_lean > 0.05, "it leans in the bend (%.3f rad)" % max_lean)
	check(max_lean < 0.6, "but not past the limit (%.3f rad)" % max_lean)
	m.free()


func test_park_mode_keeps_the_footprint_until_released() -> void:
	var g := FakeGame.new()
	var m := Minsk.new()
	m.setup(g)
	m.build()
	m.hold_footprint = true
	m.drive(_straight(40.0), 9.0)
	for i in 400:
		if not m.is_driving():
			break
		m._process(1.0 / 30.0)
	check(not m.is_driving(), "it arrived")
	check(g.traffic.live.size() == 1, "parked, its footprint stays registered (%d)" % g.traffic.live.size())
	near(g.traffic.last_pos.x, 40.0, "at the parked pose", 1.5)
	m.stop()
	check(g.traffic.live.size() == 1, "stop() in park mode keeps it too")
	m.drive(_straight(40.0), 9.0)
	m._process(1.0 / 30.0)
	check(g.traffic.live.size() == 1, "driving again reuses the same entry")
	m.release_footprint()
	check(g.traffic.live.is_empty(), "release_footprint() drops it")
	m.free()
	var m2 := Minsk.new()
	m2.setup(g)
	m2.build()
	m2.park()
	check(g.traffic.live.size() == 1, "park() on a bike that never drove registers it where it stands")
	m2.release_footprint()
	m2.free()

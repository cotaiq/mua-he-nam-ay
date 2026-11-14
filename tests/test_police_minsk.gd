extends "res://tests/TestCase.gd"
# Plan 5b V2: the police officer rides a Minsk to the tied crook when a road
# is near (ride_in -> walk_in -> talk -> return -> ride_out -> fade), and
# still walks in from behind when there is no road (cave, summit, forest).
# The suite runs before the SceneTree is up, so nothing is in a tree: the
# Police helpers fall back to local transforms, and the bike is stepped by hand.

const Police = preload("res://game/life/village/Police.gd")


class FakeTransit:
	var data := {"pave": [{"name": "straight", "pts": [[0.0, 0.0], [400.0, 0.0]]}], "village_loops": {}}


class FakeTraffic:
	var live := {}
	var last_pos := Vector2.ZERO

	func put(id: int, _sys: String, pos2: Vector2, _yaw: float, _hw: float, _hl: float) -> void:
		live[id] = true
		last_pos = pos2

	func drop(id: int) -> void:
		live.erase(id)


class FakeService:
	var paid := []

	func request(action: String, params: Dictionary) -> void:
		paid.append([action, params])


class FakeEnemy extends Node3D:
	var kind := "thief"
	var stolen := 7
	var rig = null
	var released := 0

	func release_arrested() -> void:
		released += 1


class FakeWater:
	var rect := Rect2(0.0, 0.0, 0.0, 0.0)

	func is_water(x: float, z: float) -> bool:
		return rect.has_point(Vector2(x, z))


class FakeGame:
	var valley_dressing = null
	var transit = FakeTransit.new()
	var world_terrain = null
	var traffic = FakeTraffic.new()
	var service = FakeService.new()
	var scene_root := Node3D.new()
	var camera = null
	var cave = null
	var realism = null
	var player = null
	var toasts := 0

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.0

	func _toast(_t: String) -> void:
		toasts += 1


func _police(g: FakeGame) -> Police:
	var p := Police.new()
	p.setup(g)
	return p


func _enemy(x: float, z: float) -> FakeEnemy:
	var e := FakeEnemy.new()
	e.position = Vector3(x, 0.0, z)
	return e


func _cleanup(p: Police, g: FakeGame, e: Node) -> void:
	for job in p._jobs.duplicate():
		p._end(job)
	e.free()
	g.scene_root.free()
	p.free()


func test_a_road_nearby_starts_with_the_ride() -> void:
	var g := FakeGame.new()
	var p := _police(g)
	var e := _enemy(150.0, 25.0)
	p.dispatch(e)
	check(p._jobs.size() == 1, "one job")
	if p._jobs.size() == 1:
		check(p.stage_name(p._jobs[0]) == "ride_in", "first stage is ride_in (%s)" % p.stage_name(p._jobs[0]))
		check(p._jobs[0].bike != null, "a bike is built")
		var bike: Node3D = p._jobs[0].bike
		check(bike.get_parent() == g.scene_root, "the bike is in the world")
		check(bike.is_driving(), "and driving")
		var rider := bike.find_child("Rider", true, false)
		check(p._jobs[0].cop.get_parent() != null, "the officer is in the world")
		check(rider != null, "the bike has a Rider seat")
	_cleanup(p, g, e)


func test_no_road_keeps_the_walk_in() -> void:
	var g := FakeGame.new()
	var p := _police(g)
	var e := _enemy(150.0, 200.0) # 200 m from the road
	p.dispatch(e)
	check(p._jobs.size() == 1, "one job")
	if p._jobs.size() == 1:
		check(p.stage_name(p._jobs[0]) == "walk_in", "first stage is walk_in (%s)" % p.stage_name(p._jobs[0]))
		check(p._jobs[0].get("bike") == null, "no bike")
		check(int(p._jobs[0].stage) == Police.Stage.ARRIVE, "the old ARRIVE stage")
	_cleanup(p, g, e)


func test_a_cave_keeps_the_walk_in_even_beside_a_road() -> void:
	var g := FakeGame.new()
	g.cave = FakeCave.new()
	var p := _police(g)
	var e := _enemy(150.0, 10.0) # right next to the road, but inside the cave
	p.dispatch(e)
	check(p._jobs.size() == 1 and p.stage_name(p._jobs[0]) == "walk_in", "in a cave the officer walks in")
	_cleanup(p, g, e)


class FakeCave:
	func inside(_p: Vector3) -> bool:
		return true


# Steps police and bike together like the engine does (bike first, the
# police have the later process priority).
func _run(p: Police, dt: float, seconds: float, seen: Array) -> void:
	var t := 0.0
	while t < seconds and not p._jobs.is_empty():
		for job in p._jobs:
			if job.get("bike") != null and job.bike.is_driving():
				job.bike._process(dt)
		var stage_now := ""
		if not p._jobs.is_empty():
			stage_now = p.stage_name(p._jobs[0])
		if seen.is_empty() or seen[seen.size() - 1] != stage_now:
			seen.append(stage_now)
		p._process(dt)
		t += dt


func test_the_whole_ride_pays_once() -> void:
	var g := FakeGame.new()
	var p := _police(g)
	var e := _enemy(150.0, 25.0)
	p.dispatch(e)
	var seen := []
	_run(p, 1.0 / 30.0, 240.0, seen)
	check(p._jobs.is_empty(), "the job ends (stages seen: %s)" % str(seen))
	for s in ["ride_in", "walk_in", "talk", "return", "ride_out", "fade"]:
		check(s in seen, "went through %s (%s)" % [s, str(seen)])
	check(g.service.paid.size() == 1, "the bounty is paid exactly once (%d)" % g.service.paid.size())
	if g.service.paid.size() == 1:
		check(g.service.paid[0][0] == "arrest_reward", "as arrest_reward")
		check(int(g.service.paid[0][1].stolen) == 7, "with what was stolen")
	check(e.released == 1, "the crook is released once (%d)" % e.released)
	check(g.traffic.live.is_empty(), "no footprint is left")
	# nothing more happens afterwards
	p._process(1.0)
	check(g.service.paid.size() == 1, "still once")
	e.free()
	g.scene_root.free()
	p.free()


func test_stuck_on_the_way_puts_the_bike_next_to_the_crook() -> void:
	var g := FakeGame.new()
	var p := _police(g)
	var e := _enemy(150.0, 25.0)
	p.dispatch(e)
	# the bike is never stepped: it cannot arrive, so GIVE_UP (25 s) puts it beside the crook
	var t := 0.0
	while t < Police.GIVE_UP + 2.0 and p.stage_name(p._jobs[0]) == "ride_in":
		p._process(0.5)
		t += 0.5
	check(p.stage_name(p._jobs[0]) != "ride_in", "after GIVE_UP the ride is over (%s)" % p.stage_name(p._jobs[0]))
	check(t >= Police.GIVE_UP - 0.6, "but not before it (%.1f s)" % t)
	var bike: Node3D = p._jobs[0].bike
	check(not bike.is_driving(), "the bike stopped")
	# plan 5b fix: on the road point nearest the crook (the road is z = 0, its lane 1.6 m off), not beside it
	check(absf(bike.position.x - 150.0) < 12.0 and absf(bike.position.z) < 4.0, "on the road by the crook (%s)" % bike.position)
	_cleanup(p, g, e)


func test_stuck_bike_is_never_put_in_water() -> void:
	var g := FakeGame.new()
	var w := FakeWater.new()
	w.rect = Rect2(120.0, -6.0, 60.0, 60.0) # a flooded stretch: the road near the crook and the crook are wet
	g.valley_dressing = w
	var p := _police(g)
	var e := _enemy(150.0, 25.0)
	p.dispatch(e)
	var t := 0.0
	while t < Police.GIVE_UP + 2.0 and p.stage_name(p._jobs[0]) == "ride_in":
		p._process(0.5)
		t += 0.5
	var bike: Node3D = p._jobs[0].bike
	check(not w.is_water(bike.position.x, bike.position.z), "the bike stands on dry ground (%s)" % bike.position)
	check(absf(bike.position.z) < 4.0, "still on the road (%s)" % bike.position)
	_cleanup(p, g, e)


func test_officer_stops_at_the_bank_and_the_crook_is_led_out() -> void:
	var g := FakeGame.new()
	var w := FakeWater.new()
	w.rect = Rect2(140.0, 10.0, 40.0, 40.0) # a pond; the crook sits 1.5 m inside its western edge
	g.valley_dressing = w
	var p := _police(g)
	var e := _enemy(141.5, 25.0)
	var cop_from := Vector3(120.0, 0.0, 25.0)
	var built := p._build_cop()
	g.scene_root.add_child(built.cop)
	built.cop.position = cop_from
	p._jobs.append({"enemy": e, "cop": built.cop, "rig": built.rig, "stage": Police.Stage.ARRIVE, "t": 0.0,
			"from": cop_from, "dir": Vector3.ZERO, "crook_from": e.position, "ref_y": 1.0, "prev": cop_from})
	var wet_frames := 0
	var t := 0.0
	var bank_seen := false
	var talk_x := INF
	var crook_out := false
	while t < 40.0 and not p._jobs.is_empty():
		p._process(1.0 / 30.0)
		t += 1.0 / 30.0
		if p._jobs.is_empty():
			break
		var job: Dictionary = p._jobs[0]
		var cp: Vector3 = job.cop.position
		if w.is_water(cp.x, cp.z):
			wet_frames += 1
		if p.stage_name(job) == "talk" and talk_x == INF:
			talk_x = cp.x
		if job.get("bank") != null:
			bank_seen = true
		if bank_seen and not w.is_water(e.position.x, e.position.z):
			crook_out = true
			break
	check(talk_x < 140.0 and talk_x > 135.0, "the officer talked from the bank (x=%s)" % talk_x)
	check(wet_frames == 0, "the officer never stood in the water (%d frames)" % wet_frames)
	check(bank_seen, "the crook is led to the bank first")
	check(crook_out, "and it did come out of the water")
	for job in p._jobs.duplicate():
		p._end(job)
	e.free()
	g.scene_root.free()
	p.free()


func test_the_bike_parks_on_the_right_hand_edge() -> void:
	var g := FakeGame.new()
	var p := _police(g)
	var e := _enemy(150.0, 25.0)
	p.dispatch(e)
	var bike: Node3D = p._jobs[0].bike
	for i in 900:
		if not bike.is_driving():
			break
		bike._process(1.0 / 30.0)
		p._process(1.0 / 30.0)
	# the road runs along +x, the bike drives east: the right-hand side is +z, lane 1.6 m plus 1 m
	check(not bike.is_driving(), "it arrived")
	check(bike.position.z > 2.2 and bike.position.z < 3.0, "parked ~2.6 m right of the centreline (z=%.2f)" % bike.position.z)
	check(absf(bike.position.x - 150.0) < 6.0, "at the crook's nearest road point (x=%.1f)" % bike.position.x)
	near(sin(bike.rotation.y), 1.0, "facing east, the travel direction", 0.2)
	check(p.stage_name(p._jobs[0]) == "walk_in", "the officer got off and walks in")
	_cleanup(p, g, e)


func test_the_parked_bike_keeps_a_traffic_footprint() -> void:
	var g := FakeGame.new()
	var p := _police(g)
	var e := _enemy(150.0, 25.0)
	p.dispatch(e)
	var seen := {}
	var t := 0.0
	while t < 240.0 and not p._jobs.is_empty():
		var job = p._jobs[0]
		if job.bike.is_driving():
			job.bike._process(1.0 / 30.0)
		var st: String = p.stage_name(job)
		if st in ["walk_in", "talk", "return"]:
			var n: int = g.traffic.live.size()
			var pos := Vector2(job.bike.position.x, job.bike.position.z)
			seen[st] = n == 1 and g.traffic.last_pos.distance_to(pos) < 0.05
		p._process(1.0 / 30.0)
		t += 1.0 / 30.0
	for st in ["walk_in", "talk", "return"]:
		check(seen.get(st, false), "while %s the parked bike has exactly one footprint at its own pose" % st)
	check(g.traffic.live.is_empty(), "and it is gone when the job ends")
	e.free()
	g.scene_root.free()
	p.free()


func test_a_dead_end_turns_the_bike_round_on_the_road() -> void:
	var g := FakeGame.new()
	var p := _police(g)
	var e := _enemy(392.0, 25.0) # the road ends at x = 400
	p.dispatch(e)
	var max_x := -1.0e9
	var min_x := 1.0e9
	var max_z := 0.0
	var t := 0.0
	var out_pos := []
	while t < 240.0 and not p._jobs.is_empty():
		var job = p._jobs[0]
		if job.bike.is_driving():
			job.bike._process(1.0 / 30.0)
		if p.stage_name(job) == "ride_out":
			out_pos.append(job.bike.position)
			max_x = maxf(max_x, job.bike.position.x)
			min_x = minf(min_x, job.bike.position.x)
			max_z = maxf(max_z, absf(job.bike.position.z))
		p._process(1.0 / 30.0)
		t += 1.0 / 30.0
	check(out_pos.size() > 30, "it rode out (%d frames)" % out_pos.size())
	check(max_x < 402.5, "never past the end of the road (x=%.1f)" % max_x)
	check(max_z < 5.0, "never off the carriageway sideways (z=%.1f)" % max_z)
	check(min_x < 330.0, "it turned round and rode back along the road (min x=%.1f)" % min_x)
	if not out_pos.is_empty():
		var last: Vector3 = out_pos[out_pos.size() - 1]
		check(last.z < 0.0, "riding back in the other lane (z=%.2f)" % last.z)
	check(g.service.paid.size() == 1, "still paid once")
	e.free()
	g.scene_root.free()
	p.free()


func test_two_bikes_near_one_road_point_park_apart() -> void:
	var g := FakeGame.new()
	var p := _police(g)
	var e1 := _enemy(150.0, 25.0)
	var e2 := _enemy(151.0, 26.0)
	p.dispatch(e1)
	p.dispatch(e2)
	var a: Vector3 = p._jobs[0].park
	var b: Vector3 = p._jobs[1].park
	check(Vector2(a.x - b.x, a.z - b.z).length() >= 3.0, "parking spots at least 3 m apart (%.2f)" % Vector2(a.x - b.x, a.z - b.z).length())
	check(absf(b.z - a.z) < 0.6, "on the same edge of the road")
	for job in p._jobs.duplicate():
		p._end(job)
	e1.free()
	e2.free()
	g.scene_root.free()
	p.free()


func test_seat_markers_are_cached_per_job() -> void:
	var g := FakeGame.new()
	var p := _police(g)
	var e := _enemy(150.0, 25.0)
	p.dispatch(e)
	var job = p._jobs[0]
	check(job.rider_seat is Marker3D and job.pillion_seat is Marker3D, "rider and pillion markers cached")
	check(str(job.cop_clip) != "", "the officer's clip is chosen once")
	_cleanup(p, g, e)

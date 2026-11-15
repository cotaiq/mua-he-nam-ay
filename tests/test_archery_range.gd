extends "res://tests/TestCase.gd"

const ArcheryRange = preload("res://game/life/activities/ArcheryRange.gd")
const ArcheryActions = preload("res://game/core/actions/ArcheryActions.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")


class FakeGame extends Node:
	var player: Node3D
	var service
	func _ground_height(_x: float, _z: float) -> float:
		return 0.0


func _make() -> Array:
	var g := FakeGame.new()
	var root: Node = Engine.get_main_loop().root
	root.add_child(g)
	await (Engine.get_main_loop() as SceneTree).process_frame # the root is in the tree only after a frame
	g.player = Node3D.new()
	g.add_child(g.player)
	var s = LocalService.new().setup(CoreState.new(), Inventory.new())
	s.today = func() -> int: return 1
	ArcheryActions.register(s)
	g.service = s
	var r = ArcheryRange.new()
	g.add_child(r)
	r.game = g
	r.setup_at(Vector3(0, 0, 0), Vector3(0, 0, -30)) # shoots toward -z
	return [g, r]


func test_frame_and_zones() -> void:
	var m: Array = await _make()
	var r = m[1]
	check(r.local(Vector3(0, 0, -20)).is_equal_approx(Vector2(20, 0)), "20 m down range")
	check(r.local(Vector3(3, 0, 0)).y > 2.9, "+x is the shooter's right")
	check(r.in_zone(Vector3(0, 0, 0)) and not r.in_zone(Vector3(0, 0, -10)), "shooting box")
	check(r.inside(Vector3(0, 0, -25)) and not r.inside(Vector3(30, 0, 0)), "range area")
	m[0].free()


func test_arrow_scores_on_the_face() -> void:
	var m: Array = await _make()
	var r = m[1]
	var t: Node3D = r.targets[1].node # 20 m
	var c: Vector3 = t.global_position + Vector3(0, r.FACE_Y, 0)
	var hit: Dictionary = r.arrow_hit(c + Vector3(0, 0, 1.0), c + Vector3(0, 0, -1.0))
	check(not hit.is_empty() and int(hit.score) == 10 and int(hit.lane) == 1, "dead centre = 10")
	hit = r.arrow_hit(c + Vector3(0.5, 0, 1.0), c + Vector3(0.5, 0, -1.0))
	check(int(hit.get("score", -1)) == 2, "near the rim = 2")
	hit = r.arrow_hit(c + Vector3(1.5, 0, 1.0), c + Vector3(1.5, 0, -1.0))
	check(hit.is_empty(), "wide of the target")
	hit = r.arrow_hit(c + Vector3(0, 0, -1.0), c + Vector3(0, 0, -2.0))
	check(hit.is_empty(), "behind the face does not count")
	m[0].free()


func test_challenge_scoring_and_result() -> void:
	var m: Array = await _make()
	var g = m[0]
	var r = m[1]
	check(r.start("tinh"), "starts")
	check(not r.start("gio"), "one at a time")
	var c: Vector3 = (r.targets[1].node as Node3D).global_position + Vector3(0, r.FACE_Y, 0)
	for i in 10:
		r.on_shot(Vector3.ZERO)
		var hit: Dictionary = r.arrow_hit(c + Vector3(0, 0, 1.0), c + Vector3(0, 0, -1.0))
		r.on_hit(hit, null, 20.0)
	var other: Dictionary = r.arrow_hit(Vector3(-3.2, r.FACE_Y, -9.0), Vector3(-3.2, r.FACE_Y, -11.0))
	r.on_hit(other, null, 10.0)
	check(r.score == 100, "ten golds on the challenge target; the 10 m target does not count (%d)" % r.score)
	check(r.shots_left == 0, "shots counted")
	await r._finish()
	check(r.running() == "", "finished")
	check(str(ArcheryActions.best(g.service, "tinh").get("medal", "")) == "vang", "gold recorded through the service")
	g.free()


func test_balloons_and_wind() -> void:
	var m: Array = await _make()
	var r = m[1]
	# A random layout can drop a balloon right in front of the 20 m face
	# (s in (19.86, 20.86), within FACE_R + 0.04 of the centre): the -z segment
	# below then crosses the face before the balloon and arrow_hit answers
	# "target" — right for the game, red here (~0.4% of runs). Pin the layout:
	# seed 2 keeps every balloon well clear of all three faces (>= 2.5 m) and
	# no two within 1 m of each other, so every shot pops its balloon.
	r.rng.seed = 2
	check(r.start("bong"), "balloons start")
	check(r.balloons.size() == 8, "eight balloons")
	for i in r.balloons.size():
		var p: Vector3 = (r.balloons[i].node as Node3D).global_position
		var hit: Dictionary = r.arrow_hit(p + Vector3(0, 0, 1.0), p + Vector3(0, 0, -1.0))
		check(str(hit.get("kind", "")) == "balloon", "balloon %d hit" % i)
		r.on_hit(hit, null, 15.0)
	r.time_left = 20.4
	check(r.final_score() == 8 + 20, "all popped: balloons + whole seconds left")
	r.cancel()
	check(r.start("gio"), "wind starts")
	var w: Vector3 = r.wind_at(Vector3(0, 1, -10))
	check(absf(w.z) < 0.001 and absf(w.x) <= r.WIND_MAX, "a crosswind (across the range, at most WIND_MAX)")
	check(r.wind_at(Vector3(50, 1, 0)) == Vector3.ZERO, "no wind outside the range")
	m[0].free()

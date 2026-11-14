extends "res://tests/TestCase.gd"

const ArcheryAim = preload("res://game/life/activities/ArcheryAim.gd")
const ArrowRules = preload("res://game/life/activities/ArrowRules.gd")


func test_aim_for_lands_on_the_target() -> void:
	var from := Vector3(0.0, 1.4, 0.0)
	var target := Vector3(0.0, 1.2, 30.0)
	var speed := 42.0
	var p := from
	var v := ArrowRules.aim_for(from, target, speed) * speed
	var best := INF
	for i in 400:
		var r: Array = ArrowRules.step(p, v, 0.005)
		p = r[0]
		v = r[1]
		best = minf(best, p.distance_to(target))
	check(best < 0.15, "the compensated shot passes within 15 cm of the aim point (%.3f)" % best)


func test_predict_without_world_follows_the_arc() -> void:
	var pts := ArcheryAim.predict(Vector3(0, 1.5, 0), Vector3(0, 0, 30), null, [], 10, 0.05)
	check(pts.size() == 10, "all dots when nothing is hit")
	check(absf(pts[9].z - 15.0) < 0.01, "flies 30 m/s for 0.5 s")
	check(absf(pts[9].y - (1.5 - 0.5 * 9.8 * 0.25)) < 0.01, "drops under gravity")

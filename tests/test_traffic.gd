extends "res://tests/TestCase.gd"
# The shared vehicle registry (game/world/Traffic.gd) and the baked transit
# circuits / railway data (traffic + railway pass, 2026-09-29).

const Traffic = preload("res://game/world/Traffic.gd")
const VehicleRules = preload("res://game/life/vehicles/VehicleRules.gd")


func _lane(from: Vector2, dir: Vector2, reach: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var d := 0.0
	while d <= reach:
		out.append(from + dir * d)
		d += VehicleRules.GAP_STEP
	return out


func test_gap_sees_a_vehicle_of_another_system_ahead() -> void:
	var t := Traffic.new()
	t.put(1, "village", Vector2(0, 0), 0.0, 0.9, 2.2)
	t.put(2, "transit", Vector2(0, 12), 0.0, 1.25, 5.6) # a bus 12 m ahead, same lane
	var g: float = t.gap(1, _lane(Vector2(0, 0), Vector2(0, 1), 20.0), 2.2, 0.9)
	check(g < 6.0 and g > 2.0, "the car sees the bus's tail about 4 m past its bumper (%.1f)" % g)
	check(t.gap(1, _lane(Vector2(0, 0), Vector2(0, 1), 20.0), 2.2, 0.9, "transit") == INF, "a system can leave its own vehicles to itself")
	t.put(3, "city", Vector2(4.5, 8), 0.0, 0.9, 2.2) # in the next lane
	t.drop(2)
	check(t.gap(1, _lane(Vector2(0, 0), Vector2(0, 1), 20.0), 2.2, 0.9) == INF, "the next lane over is clear")


func test_overlap_is_a_hard_rule() -> void:
	var t := Traffic.new()
	t.put(1, "village", Vector2(0, 0), 0.0, 0.9, 2.2)
	t.put(2, "transit", Vector2(0, 3.5), 0.0, 0.9, 2.2)
	check(t.overlaps(1, Vector2(0, 1.5), 0.0, 0.9, 2.2), "stepping into it is refused")
	check(not t.overlaps(1, Vector2(0, -1.5), 0.0, 0.9, 2.2), "backing off is fine")
	t.waiting_on[2] = 1 # even the one let through at a junction may not overlap
	check(t.overlaps(1, Vector2(0, 1.5), 0.0, 0.9, 2.2), "no exception for the lower id")


func test_junction_deadlock_lets_one_through() -> void:
	var t := Traffic.new()
	t.put(1, "village", Vector2(0, -2), 0.0, 0.9, 2.2) # heading north, nose into the crossing
	t.put(2, "transit", Vector2(-3, 0), PI * 0.5, 0.9, 2.2) # heading east, nose into the same crossing
	var l1 := _lane(Vector2(0, -2), Vector2(0, 1), 12.0)
	var l2 := _lane(Vector2(-3, 0), Vector2(1, 0), 12.0)
	var g2: float = t.gap(2, l2, 2.2, 0.9)
	var g1: float = t.gap(1, l1, 2.2, 0.9)
	check(g2 < INF, "the higher id waits for the lower")
	check(g1 == INF, "the lower id, waited for, goes (%.1f)" % g1)


func _json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var d = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}


func test_transit_routes_are_closed_circuits() -> void:
	var d := _json("res://assets/world/transit.json")
	check(int(d.get("version", 0)) >= 2, "transit.json v2 (run tools/gen_transit.py)")
	for r in d.get("routes", []):
		var pts: Array = r.pts
		check(pts.size() > 50, "%s has a line" % r.id)
		var a := Vector2(float(pts[0][0]), float(pts[0][1]))
		var b := Vector2(float(pts[pts.size() - 1][0]), float(pts[pts.size() - 1][1]))
		check(a.distance_to(b) < 6.0, "%s closes on itself (%.1f m)" % [r.id, a.distance_to(b)])
		var sharp := 0
		for k in range(1, pts.size() - 1):
			var p0 := Vector2(float(pts[k - 1][0]), float(pts[k - 1][1]))
			var p1 := Vector2(float(pts[k][0]), float(pts[k][1]))
			var p2 := Vector2(float(pts[k + 1][0]), float(pts[k + 1][1]))
			if (p1 - p0).normalized().dot((p2 - p1).normalized()) < -0.2:
				sharp += 1
		check(sharp == 0, "%s never turns back on the spot (%d reversals)" % [r.id, sharp])
		var names := {}
		for st in r.stops:
			names[st.name] = true
		check(names.size() >= 3, "%s stops at the station, its far end and a railway station" % r.id)
	check(not (d.get("junctions", []) as Array).is_empty(), "junctions baked")


func test_railway_meta() -> void:
	var m := _json("res://assets/world/meta.json")
	var rail: Dictionary = m.get("rail", {})
	check(float(rail.get("length", 0.0)) > 2000.0, "a railway loop is baked (gen_world.py)")
	check((rail.get("stations", []) as Array).size() >= 4, "with stations")
	var pts: Array = rail.get("pts", [])
	var worst := 0.0
	for k in range(1, pts.size()):
		var run := Vector2(float(pts[k][0]), float(pts[k][1])).distance_to(Vector2(float(pts[k - 1][0]), float(pts[k - 1][1])))
		if run > 0.5:
			worst = maxf(worst, absf(float(pts[k][2]) - float(pts[k - 1][2])) / run)
	check(worst < 0.03, "the track stays under 3%% (%.3f)" % worst)
	check((m.get("turnarounds", []) as Array).size() >= 3, "bus turnaround circles baked")

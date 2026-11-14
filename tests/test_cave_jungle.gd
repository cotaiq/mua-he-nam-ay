extends "res://tests/TestCase.gd"
# The jungle round Hang Dơi (game/mountain/CaveJungle.gd): planned headless
# on the baked heightfield. Dense, but the side trail, the footpath and the
# apron stay walkable, and the vines leave the way into the mouth open.

const Cave = preload("res://game/mountain/Cave.gd")
const Mountains = preload("res://RealismMountains.gd")
const Jungle = preload("res://game/mountain/CaveJungle.gd")


func _jungle() -> Array:
	var m = Mountains.new(null)
	if not m.load_data():
		return []
	var c = Cave.new()
	if not c.plan(m):
		c.free()
		return []
	c.side_trail = c.find_side_trail()
	var j = Jungle.new()
	j.plan(c)
	return [c, j]


# Distance from (x, z) to a polyline of Vector3 points, in the ground plane.
func _dist_to(line: Array, x: float, z: float) -> float:
	var best := INF
	var p := Vector2(x, z)
	for i in line.size() - 1:
		var a := Vector2(line[i].x, line[i].z)
		var b := Vector2(line[i + 1].x, line[i + 1].z)
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
	return best


func test_jungle_is_dense_round_the_mouth() -> void:
	var cj := _jungle()
	check(cj.size() == 2 and cj[1].ok, "the jungle plans round the cave")
	if cj.size() < 2:
		return
	var c = cj[0]
	var j = cj[1]
	check(j.trees.size() >= 60, "a dense stand of canopy trees (%d)" % j.trees.size())
	var tall := 0
	var near_mouth := 0
	for t in j.trees:
		if t[3] <= 1:
			tall += 1
		if Vector2(t[0].x - c.mouth.x, t[0].z - c.mouth.z).length() < 16.0:
			near_mouth += 1
	check(tall >= 20, "tall broadleaf canopy trees among them (%d of 16-21 m)" % tall)
	check(near_mouth >= 5, "trees close round the mouth shade the approach (%d within 16 m)" % near_mouth)
	check(j.shrubs.size() >= 150 and j.ferns.size() >= 200 and j.ears.size() >= 40, "understory: %d shrubs, %d ferns, %d elephant ears" % [j.shrubs.size(), j.ferns.size(), j.ears.size()])
	check(j.bamboo.size() >= 4 and j.logs.size() >= 3, "bamboo clumps (%d) and fallen logs (%d)" % [j.bamboo.size(), j.logs.size()])
	check(j.cushions.size() >= 20, "moss cushions on the ledges round the mouth (%d)" % j.cushions.size())
	c.free()


func test_trails_and_apron_stay_clear() -> void:
	var cj := _jungle()
	if cj.size() < 2:
		return
	var c = cj[0]
	var j = cj[1]
	var worst_trunk := INF
	var bad_apron := 0
	var floating := 0
	for t in j.trees + j.bamboo:
		var p: Vector3 = t[0]
		worst_trunk = minf(worst_trunk, minf(_dist_to(c.side_trail, p.x, p.z), _dist_to(c.mtn.trail, p.x, p.z)))
		if j.on_apron(p.x, p.z, c.mtn.height(p.x, p.z)) or c._keep_clear(p.x, p.z, c.mtn.height(p.x, p.z)):
			bad_apron += 1
		if p.y > c.mtn.ground_min(p.x, p.z, 0.3) - 0.2:
			floating += 1
	for lg in j.logs:
		for k in 5:
			var q: Vector3 = lg[0].lerp(lg[1], float(k) / 4.0)
			worst_trunk = minf(worst_trunk, minf(_dist_to(c.side_trail, q.x, q.z), _dist_to(c.mtn.trail, q.x, q.z)))
	check(worst_trunk >= Jungle.TRUNK_TRAIL - 0.3, "no trunk, bamboo or log within %.1f m of the side trail or the footpath (closest %.2f m)" % [Jungle.TRUNK_TRAIL, worst_trunk])
	check(bad_apron == 0, "no trunk on the apron in front of the mouth (%d)" % bad_apron)
	check(floating == 0, "every trunk stands sunk into the ground (%d not)" % floating)
	var worst_plant := INF
	var on_apron := 0
	for list in [j.shrubs, j.ferns, j.ears]:
		for p in list:
			worst_plant = minf(worst_plant, _dist_to(c.side_trail, p[0].x, p[0].z))
			var q2: Vector2 = j.sl(p[0].x, p[0].z)
			if q2.x > -8.0 and q2.x < 4.5 and absf(q2.y) < 5.0 and c.mtn.height(p[0].x, p[0].z) < c.floor0 + 4.5:
				on_apron += 1
	check(worst_plant >= Jungle.PLANT_TRAIL - 0.3, "shrubs, ferns and elephant ears keep off the side trail (closest %.2f m)" % worst_plant)
	check(on_apron == 0, "no shrub, fern or elephant ear on the apron (%d)" % on_apron)
	c.free()


func test_vines_curtain_the_mouth_but_leave_the_way_in() -> void:
	var cj := _jungle()
	if cj.size() < 2:
		return
	var c = cj[0]
	var j = cj[1]
	var hanging := 0
	var creepers := 0
	var in_front := 0
	var low_in_walk := 0
	var pr: Vector2 = c.profile(0.0)
	for v in j.vines:
		if v.creeper:
			creepers += 1
			continue
		hanging += 1
		var covers := false
		for p in v.pts:
			var q: Vector2 = j.sl(p.x, p.z)
			if absf(q.y) < Jungle.WALK_HALF and q.x > -3.5 and q.x < 3.5 and p.y < c.floor0 + Jungle.WALK_CLEAR:
				low_in_walk += 1
			if absf(q.y) < pr.x and p.y > c.floor0 + 1.0 and p.y < c.floor0 + 3.2 and q.x < 1.5:
				covers = true
		if covers:
			in_front += 1
	check(hanging >= 50, "a curtain of hanging vines (%d)" % hanging)
	check(in_front >= 15, "vines hang across the opening itself (%d)" % in_front)
	check(low_in_walk == 0, "over the middle of the mouth no vine hangs below %.2f m (%d points)" % [Jungle.WALK_CLEAR, low_in_walk])
	check(creepers >= 6, "creepers climb the rock beside the mouth (%d)" % creepers)
	c.free()

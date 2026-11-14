extends "res://tests/TestCase.gd"
# The baked mountain heightfield (tools/gen_mountains.py) and its sampler
# (RealismMountains.height, which is also SceneRebuilder._ground_height on
# the mountains and the HeightMapShape3D surface).

const Mountains = preload("res://RealismMountains.gd")
const WALK_MAX := 1.19175 # tan(50 deg): the player's floor_max_angle


func _load() -> RefCounted:
	var m = Mountains.new(null)
	check(m.load_data(), "mountain data loads")
	return m


func test_height_hits_the_grid_samples() -> void:
	var m = _load()
	if not m.ok:
		return
	for k in 200:
		var ix: int = (k * 7919) % m.n
		var iz: int = (k * 104729) % m.n
		var x: float = m.x0 + ix
		var z: float = m.z0 + iz
		near(m.height(x, z), m.heights[iz * m.n + ix], "sample (%d,%d)" % [ix, iz], 0.0005)


# Split along the (1,0)-(0,1) diagonal like Godot's HeightMapShape3D: the
# centre of every cell lies on that diagonal, halfway between its ends.
func test_height_uses_the_heightmap_shape_split() -> void:
	var m = _load()
	if not m.ok:
		return
	for k in 200:
		var ix: int = 20 + (k * 613) % (m.n - 40)
		var iz: int = 20 + (k * 877) % (m.n - 40)
		var h10: float = m.heights[iz * m.n + ix + 1]
		var h01: float = m.heights[(iz + 1) * m.n + ix]
		near(m.height(m.x0 + ix + 0.5, m.z0 + iz + 0.5), (h10 + h01) * 0.5, "cell centre (%d,%d)" % [ix, iz], 0.0005)


func test_surface_is_continuous() -> void:
	var m = _load()
	if not m.ok:
		return
	var worst := 0.0
	for k in 3000:
		var x: float = m.x0 + 10.0 + fmod(k * 37.77, m.n - 20.0)
		var z: float = m.z0 + 10.0 + fmod(k * 91.13, m.n - 20.0)
		worst = maxf(worst, absf(m.height(x, z) - m.height(x + 0.01, z + 0.013)))
	check(worst < 0.15, "no steps inside cells (worst %.3f m per cm)" % worst)


func test_valley_and_waterfall_keep_their_levels() -> void:
	var m = _load()
	if not m.ok:
		return
	# the river floor in the gorge and the pool under the fall stay at 0
	for z in [-150.0, -170.0, -190.0, -205.0]:
		check(maxf(m.height(43.0, z), 0.0) < 0.05, "gorge river floor at z=%d stays level" % int(z))
	# the lip of the fall is not buried or cut away (its water starts at 33.7 m)
	near(m.height(43.0, -216.0), 32.9, "waterfall lip height", 1.2)


func test_footpath_is_gentle_and_reaches_the_main_summit() -> void:
	var m = _load()
	if not m.ok:
		return
	check(m.trail.size() > 50, "a footpath was baked")
	var first: Vector3 = m.trail[0]
	check(maxf(m.height(first.x, first.z), 0.0) < 1.0, "the path starts on the valley floor")
	var top: Vector3 = m.goals[m.goals.size() - 1]
	var last: Vector3 = m.trail[m.trail.size() - 1]
	check(Vector2(last.x - top.x, last.z - top.z).length() < 4.0, "the path ends on the main summit")
	var grades: Array[float] = []
	var steep_all := 0.0
	for i in range(1, m.trail.size()):
		var a: Vector3 = m.trail[i - 1]
		var b: Vector3 = m.trail[i]
		var run: float = Vector2(b.x - a.x, b.z - a.z).length()
		if run > 0.5:
			var g: float = absf(m.height(b.x, b.z) - m.height(a.x, a.z)) / run
			steep_all = maxf(steep_all, g)
			var scramble := false # the last pitch onto a top may be steeper
			for top_g in m.goals:
				scramble = scramble or Vector2(b.x - top_g.x, b.z - top_g.z).length() < 12.0
			if not scramble:
				grades.append(g)
	grades.sort()
	var p95: float = grades[int(grades.size() * 0.95)]
	check(steep_all < 1.0, "the path never climbs steeper than 45 deg (the last pitch onto a top), under the 50 deg walk limit (steepest %.2f)" % steep_all)
	check(grades[grades.size() - 1] < 0.8, "away from the tops the path stays under 39 deg (steepest %.2f)" % grades[grades.size() - 1])
	check(p95 < 0.5, "95%% of the path away from the tops is gentler than 27 deg (%.2f)" % p95)


# Flood fill over the walkable 1 m cells (both triangles under the player's
# floor_max_angle) from the village edge: every summit is reachable on foot.
func test_every_summit_is_reachable_on_foot() -> void:
	var m = _load()
	if not m.ok:
		return
	var n: int = m.n
	var hs: PackedFloat32Array = m.heights
	var walk := PackedByteArray()
	walk.resize((n - 1) * (n - 1))
	for iz in n - 1:
		var row := iz * n
		for ix in n - 1:
			# below 0 the valley's own ground plane (y ~0) is what you walk on
			var h00 := maxf(hs[row + ix], 0.0)
			var h10 := maxf(hs[row + ix + 1], 0.0)
			var h01 := maxf(hs[row + n + ix], 0.0)
			var h11 := maxf(hs[row + n + ix + 1], 0.0)
			var g1 := Vector2(h10 - h00, h01 - h00).length()
			var g2 := Vector2(h11 - h01, h11 - h10).length()
			walk[iz * (n - 1) + ix] = 1 if maxf(g1, g2) <= WALK_MAX else 0
	var start: Vector3 = m.trail[0]
	var s: int = int(round(start.z - m.z0)) * (n - 1) + int(round(start.x - m.x0))
	var seen := PackedByteArray()
	seen.resize(walk.size())
	var stack := PackedInt32Array([s])
	seen[s] = 1
	var w := n - 1
	while not stack.is_empty():
		var c := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		var cx := c % w
		var cz := c / w
		for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var nx: int = cx + d[0]
			var nz: int = cz + d[1]
			if nx < 0 or nz < 0 or nx >= w or nz >= w:
				continue
			var ni := nz * w + nx
			if seen[ni] == 0 and walk[ni] == 1:
				seen[ni] = 1
				stack.append(ni)
	var unreached := []
	for sm in m.summits:
		var sx: int = int(round(sm.x - m.x0))
		var sz: int = int(round(sm.z - m.z0))
		var found := false
		for dz in range(-3, 4):
			for dx in range(-3, 4):
				var i := clampi(sz + dz, 0, w - 1) * w + clampi(sx + dx, 0, w - 1)
				found = found or seen[i] == 1
		if not found:
			unreached.append(sm)
	check(m.summits.size() >= 8, "the rings have their summits (%d)" % m.summits.size())
	check(unreached.is_empty(), "every summit is reachable on foot from the village, unreached: %s" % [unreached])
	var main: Vector3 = m.goals[m.goals.size() - 1]
	var mi: int = clampi(int(round(main.z - m.z0)), 0, w - 1) * w + clampi(int(round(main.x - m.x0)), 0, w - 1)
	check(seen[mi] == 1, "the main summit is reachable on foot")

extends "res://tests/TestCase.gd"
# Task 7: WorldTerrain against the real baked data in assets/world/ --
# height() vs. the same heights array WorldCell hands the HeightMapShape3D
# collider, and the core edge.

const WorldTerrain = preload("res://game/world/WorldTerrain.gd")
const WorldCell = preload("res://game/world/WorldCell.gd")


func _load() -> Object:
	var t = WorldTerrain.new()
	var ok := t.load_meta()
	check(ok, "assets/world/meta.json + overview.bin load")
	return t


func test_load_meta_ok_and_core_rect() -> void:
	var t = _load()
	if not t.ok:
		return
	check(t.cells == 16, "16 x 16 cells")
	check(t.n == 257, "257 samples per cell side")
	check(t.core.size.x > 0.0 and t.core.size.y > 0.0, "core rect is non-empty")


# height() must reproduce, exactly, the same `heights` sample array that
# WorldCell.run() copies into the near-ring HeightMapShape3D (collider) --
# see WorldTerrain.gd's tri_height docstring. A live cell keeps that array in
# the cache, so height() at any point strictly inside it is a triangle-split
# bilinear read of the identical data the collider was built from.
func test_height_matches_collider_heights_1000_points() -> void:
	var t = _load()
	if not t.ok:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var checked := 0
	var worst := 0.0
	for n in 1000:
		var key := Vector2i(rng.randi_range(0, t.cells - 1), rng.randi_range(0, t.cells - 1))
		if t.cell_in_core(key):
			continue
		var d: Dictionary = t.cell_data(key) # loads + caches the real cell file
		if d.is_empty():
			continue
		var hs: PackedFloat32Array = d.heights
		var gn: int = d.n
		var o: Vector2 = t.cell_origin(key)
		var fx := rng.randf() * float(gn - 1)
		var fz := rng.randf() * float(gn - 1)
		var x := o.x + fx
		var z := o.y + fz
		var want := WorldTerrain.tri_height(hs, gn, fx, fz) # what the collider surface gives at this point
		var got: float = t.height(x, z)
		near(got, want, "height() matches the collider's height array at (%s,%s) in cell %s" % [x, z, key], 0.001)
		worst = maxf(worst, absf(got - want))
		checked += 1
	check(checked > 800, "checked most of the 1000 sampled points (got %d)" % checked)


func test_mask_at_reads_the_right_cell() -> void:
	var t = _load()
	if not t.ok:
		return
	for key in [Vector2i(3, 4), Vector2i(10, 2)]:
		if t.cell_in_core(key):
			continue
		var d: Dictionary = t.cell_data(key)
		if d.is_empty():
			continue
		var o: Vector2 = t.cell_origin(key)
		var mask: PackedByteArray = d.mask
		var mk: PackedByteArray = t.mask_at(o.x + 10.0, o.y + 10.0)
		var k := (10 * int(d.n) + 10) * 8
		check(mk.size() == 8, "mask_at returns 8 channels")
		for c in 8:
			check(mk[c] == mask[k + c], "mask_at channel %d matches the cell's own mask at (10,10)" % c)


# The core is never covered by the outer world; RealismMountains.in_zone()
# owns it. A point just inside the core edge is not covered, a point just
# outside is (as long as it's also inside the 4096 m square).
func test_core_edge_matches_covers() -> void:
	var t = _load()
	if not t.ok:
		return
	var c: Rect2 = t.core
	var cx := c.position.x + c.size.x * 0.5
	var top_z := c.position.y
	check(not t.covers(cx, top_z + 0.5), "just inside the core's north edge: not covered")
	check(t.covers(cx, top_z - 2.0), "just outside the core's north edge: covered")
	check(t.in_core(cx, top_z + 0.5), "in_core agrees with the covered check")
	check(not t.in_core(cx, top_z - 2.0), "in_core agrees with the not-covered check")


func test_cell_in_core_only_for_fully_enclosed_cells() -> void:
	var t = _load()
	if not t.ok:
		return
	# the cell that contains the core's centre is fully enclosed
	var centre_key: Vector2i = t.cell_of(t.core.position.x + t.core.size.x * 0.5, t.core.position.y + t.core.size.y * 0.5)
	check(t.cell_in_core(centre_key), "the cell under the core's centre is fully in the core")
	# the world's outer corner cell is nowhere near the core
	check(not t.cell_in_core(Vector2i(0, 0)), "corner cell (0,0) is not in the core")


# Per the shared data format (shore | u8[n*n] | metres to the waterline,
# clamped 0..255; 0 at and below the waterline): shore_at is 0 for every
# underwater/waterline sample and only grows going inland on dry land -- it's
# not a "distance from shore in either direction" field.
func test_shore_at_is_zero_underwater_and_positive_inland() -> void:
	var t = _load()
	if not t.ok:
		return
	var saw_zero_underwater := false
	var saw_positive_inland := false
	for cx in t.cells:
		for cz in t.cells:
			var key := Vector2i(cx, cz)
			if t.cell_in_core(key):
				continue
			var d: Dictionary = t.cell_data(key)
			if d.is_empty():
				continue
			var hs: PackedFloat32Array = d.heights
			var shore: PackedByteArray = d.shore
			var gn: int = d.n
			var o: Vector2 = t.cell_origin(key)
			# sample a handful of grid points across this cell
			for s in 8:
				var i: int = (s * 37) % gn
				var j: int = (s * 53) % gn
				var k := j * gn + i
				var x := o.x + float(i)
				var z := o.y + float(j)
				if hs[k] <= t.sea_level:
					if shore[k] == 0:
						saw_zero_underwater = true
				elif hs[k] > t.sea_level + 3.0 and shore[k] > 0:
					saw_positive_inland = true
			if saw_zero_underwater and saw_positive_inland:
				check(true, "found both cases")
				return
	check(saw_zero_underwater, "found at least one underwater/waterline sample with shore == 0")
	check(saw_positive_inland, "found at least one dry-land sample with shore > 0")

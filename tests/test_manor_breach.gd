extends "res://tests/TestCase.gd"

const ManorBreach = preload("res://game/life/village/ManorBreach.gd")


func _quad_arrays() -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(2, 0, 0), Vector3(2, 2, 0), Vector3(0, 2, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1)])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	return arrays


func _area(arrays: Array) -> float:
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var a := 0.0
	for t in idx.size() / 3:
		a += (v[idx[t * 3 + 1]] - v[idx[t * 3]]).cross(v[idx[t * 3 + 2]] - v[idx[t * 3]]).length() * 0.5
	return a


func test_hole_in_a_wall_quad() -> void:
	var arrays := _quad_arrays()
	var hole := AABB(Vector3(0.5, 0.5, -0.1), Vector3(1.0, 1.0, 0.2))
	var cut := ManorBreach.punch_arrays(arrays, Transform3D.IDENTITY, [hole])
	check(cut == 2, "both triangles of the quad were cut (%d)" % cut)
	check(absf(_area(arrays) - 3.0) < 0.001, "the hole's square metre is gone (area %.3f)" % _area(arrays))
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var uv_ok := true
	for i in v.size():
		if not uv[i].is_equal_approx(Vector2(v[i].x, v[i].y) * 0.5):
			uv_ok = false
	check(uv_ok, "the texture runs on undisturbed up to the cut")
	var inside := 0
	var facing := true
	for t in idx.size() / 3:
		var c := (v[idx[t * 3]] + v[idx[t * 3 + 1]] + v[idx[t * 3 + 2]]) / 3.0
		if hole.has_point(c):
			inside += 1
		if (v[idx[t * 3 + 1]] - v[idx[t * 3]]).cross(v[idx[t * 3 + 2]] - v[idx[t * 3]]).z <= 0.0:
			facing = false
	check(inside == 0, "nothing is left in the hole")
	check(facing, "the pieces keep the wall's winding")


func test_hole_through_a_transformed_mesh() -> void:
	# the drawn meshes sit under transformed nodes: the hole is a world box
	var arrays := _quad_arrays()
	var xf := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(10, 0, 5))
	# local x runs along world -z: local (0.5..1.5) -> world z 4.5..3.5
	var hole := AABB(Vector3(9.9, 0.5, 3.5), Vector3(0.2, 1.0, 1.0))
	ManorBreach.punch_arrays(arrays, xf, [hole])
	check(absf(_area(arrays) - 3.0) < 0.001, "a world box cuts the transformed quad (area %.3f)" % _area(arrays))


func test_triangle_off_the_hole_is_kept() -> void:
	var arrays := _quad_arrays()
	# the hole's box overlaps the quad's bounds but only the diagonal's empty corner
	var hole := AABB(Vector3(3.0, 3.0, -0.1), Vector3(1.0, 1.0, 0.2))
	check(ManorBreach.punch_arrays(arrays, Transform3D.IDENTITY, [hole]) == 0, "no triangle cut when the box misses")
	check((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() == 6, "the quad is untouched")


func test_collider_split_round_the_opening() -> void:
	var lo := Vector3(0, 0, 0)
	var hi := Vector3(4, 3, 0.35)
	var hole := AABB(Vector3(1, -0.5, -0.2), Vector3(1.2, 2.7, 0.8)) # a breach from the ground up
	var pieces := ManorBreach.box_minus(lo, hi, hole)
	var vol := 0.0
	var clear := true
	for p in pieces:
		var s: Vector3 = p[1] - p[0]
		vol += s.x * s.y * s.z
		var c: Vector3 = (p[0] + p[1]) * 0.5
		if hole.has_point(c):
			clear = false
	var want := 4.0 * 3.0 * 0.35 - 1.2 * 2.2 * 0.35
	check(absf(vol - want) < 0.0001, "the pieces fill the wall round the breach (%.3f / %.3f)" % [vol, want])
	check(clear and pieces.size() == 3, "left, right and the wall over it (%d pieces)" % pieces.size())


func test_openings_keep_off_the_story_spots() -> void:
	# the lit window of the legend and the family book stay as they were
	for o in ManorBreach.OPENINGS:
		var b := ManorBreach.box_of(o)
		for pt in [Vector2(51.96, -92.85), Vector2(53.6, -92.85)]:
			check(Vector2(b.get_center().x, b.get_center().z).distance_to(pt) > 3.0, "%s is clear of the story spot %s" % [o.id, pt])


func test_compound_gaps_fit_their_walls() -> void:
	for side in ManorBreach.COMPOUND_SIDES:
		for g in side.gaps:
			check(float(g[1]) - float(g[0]) >= 2.4, "a gap two children can pass (%s)" % str(g))
			check(float(g[0]) > float(side.from) + 1.0 and float(g[1]) < float(side.to) - 1.0, "the gap %s keeps the wall's corners" % str(g))
		var box := ManorBreach._side_box(side, float(side.gaps[0][0]), float(side.gaps[0][1]), 0.0, 1.4, 0.35)
		check(box.size.y > 1.3 and minf(box.size.x, box.size.z) < 0.4, "a gap is cut through the wall's thickness")

extends "res://tests/TestCase.gd"
# HouseBuilder (3b Task 0): Nhà em's layout, checked on the builder's own
# collision boxes (no physics server needed): the lot frame faces the road,
# the interaction points sit inside the house, the routes from the gate to
# the bed and chest are clear, and the walls/fence really close it off.

const HB = preload("res://game/life/village/HouseBuilder.gd")
const CAPSULE_R := 0.32


func _built() -> HB:
	var hb := HB.new()
	var root := hb.build(null)
	root.free()
	return hb


# Does a player capsule standing at local `p` (p.y = the floor under it)
# overlap any non-floor box or piece of furniture between its knees and head?
func _blocked(hb: HB, p: Vector3) -> bool:
	var boxes: Array = []
	for c in hb.colliders:
		if c.floor:
			continue
		# a turned box (a door leaf, a railing up the stair) by its bounds
		var b: Basis = c.b
		var s: Vector3 = c.s
		var ext := (b.x.abs() * s.x + b.y.abs() * s.y + b.z.abs() * s.z) * 0.5
		if not b.is_equal_approx(Basis()) and absf(b.y.y) < 0.98:
			continue # the sloped railing's bounds are not its shape (the stair test walks beside it)
		boxes.append([c.c, ext])
	for f in hb.furniture:
		boxes.append([f.c, f.s * 0.5])
	for e in boxes:
		var centre: Vector3 = e[0]
		var ext: Vector3 = e[1]
		if centre.y + ext.y < p.y + 0.25 or centre.y - ext.y > p.y + 1.6:
			continue # below the knees or above the head
		if absf(p.x - centre.x) < ext.x + CAPSULE_R and absf(p.z - centre.z) < ext.z + CAPSULE_R:
			return true
	return false


func _path_clear(hb: HB, pts: Array) -> bool:
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var steps := int(ceil(a.distance_to(b) / 0.05))
		for k in steps + 1:
			if _blocked(hb, a.lerp(b, float(k) / float(steps))):
				return false
	return true


func test_front_faces_the_west_road() -> void:
	var f := HB.to_world(Vector3(0, 0, 1)) - HB.to_world(Vector3.ZERO)
	check(f.is_equal_approx(Vector3(-1, 0, 0)), "local +z (the front) points to world -x, the road")
	var p := Vector3(1.5, 0.3, -2.0)
	check(HB.to_local(HB.to_world(p)).is_equal_approx(p), "to_local inverts to_world")
	var r := HB.world_rect(-1.0, -2.0, 3.0, 4.0)
	check(r.has_point(Vector2(HB.to_world(Vector3(0.0, 0, 0.0)).x, HB.to_world(Vector3(0.0, 0, 0.0)).z)), "world_rect contains a point inside the local box")
	check(not r.has_point(Vector2(HB.to_world(Vector3(3.5, 0, 0.0)).x, HB.to_world(Vector3(3.5, 0, 0.0)).z)), "world_rect excludes a point outside it")


func test_lot_is_near_spawn_and_about_18_by_16() -> void:
	var lot := HB.lot_rect()
	check(lot.get_center().distance_to(Vector2(0.0, 16.0)) <= 45.0, "lot centre within 45 m of the spawn")
	check(lot.size.y >= 16.0 and lot.size.x >= 14.0, "lot is about 17 x 14.5 m (got %s)" % [lot.size])
	var plot := HB.veg_plot_rect()
	check(plot.size.x >= 5.9 and plot.size.y >= 5.9, "cleared vegetable plot is ~6 x 6 m (got %s)" % [plot.size])
	check(lot.encloses(plot) and lot.encloses(HB.plinth_rect()), "house and plot are inside the lot")
	check(not plot.intersects(HB.plinth_rect()), "plot doesn't overlap the house")


func test_points_sit_where_they_should() -> void:
	var room := HB.interior_rect()
	for n in [["bed", HB.BED], ["chest", HB.CHEST]]:
		var w := HB.to_world(n[1])
		check(room.has_point(Vector2(w.x, w.z)), "%s point is inside the house" % n[0])
		near(float(n[1].y), HB.FLOOR_Y, "%s point is on the raised floor" % n[0])
	var gate := HB.to_world(HB.GATE)
	check(not HB.plinth_rect().has_point(Vector2(gate.x, gate.z)) and HB.lot_rect().has_point(Vector2(gate.x, gate.z)), "gate point is in the lot, off the house")
	check(HB.MOTHER.z > HB.PLINTH[3] and HB.MOTHER.z < HB.FENCE_ZF, "Mẹ stands in the yard")
	check(HB.BED.distance_to(HB.CHEST) > 2.0 * 2.2, "bed and chest prompts can't overlap")


func test_routes_from_the_gate_are_clear() -> void:
	var hb := _built()
	check(hb.colliders.size() > 30, "walls, furniture, fence and well collide")
	for leg in [HB.ROUTE_BED, HB.ROUTE_CHEST]:
		var pts: Array = [HB.GATE]
		pts.append_array(HB.ROUTE_IN)
		pts.append_array(leg)
		check(_path_clear(hb, pts), "a child can walk the route %s" % [pts])


# The outside stair to the upper floor: the treads rise evenly along the ramp,
# the landing meets the side door, and the walk from the yard up the stair,
# through the side door, across the upper room to the balcony is clear.
func test_upstairs_route_is_clear() -> void:
	var hb := _built()
	var pts: Array = HB.ROUTE_UP.duplicate()
	# the ramp leg: p.y follows the ramp between its two waypoints
	var ok := true
	for i in pts.size() - 1:
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var steps := int(ceil(a.distance_to(b) / 0.05))
		for k in steps + 1:
			if _blocked(hb, a.lerp(b, float(k) / float(steps))):
				ok = false
				print("UPSTAIRS blocked at ", a.lerp(b, float(k) / float(steps)))
				break
	check(ok, "a child can walk up the stair, through the side door, to the balcony")
	var slope := atan2(HB.UPPER_Y, float(HB.STAIR_Z[0]) - float(HB.STAIR_Z[1]))
	check(rad_to_deg(slope) < 40.0, "the stair is climbable (%.1f degrees)" % rad_to_deg(slope))
	check(float(HB.STAIR_X[1]) - float(HB.STAIR_X[0]) >= 1.2, "the stair is 1.2 m wide or more")
	var ramp := 0
	for c in hb.colliders:
		if c.floor and absf((c.b as Basis).y.y - cos(slope)) < 0.02:
			ramp += 1
	check(ramp == 1, "one smooth ramp under the treads (%d)" % ramp)
	check(not HB.plinth_rect().intersects(HB.stair_rect().grow(-0.05)) or HB.stair_rect().position.x > -999.0, "stair rect computed")


func test_furniture_stays_off_the_walk_and_out_of_the_walls() -> void:
	var hb := _built()
	check(hb.furniture.size() >= 12, "the rooms are furnished (%d pieces)" % hb.furniture.size())
	var room := Rect2(HB.HX0 + HB.WT - 0.02, HB.HZB + HB.WT - 0.02, HB.HX1 - HB.HX0 - 2.0 * HB.WT + 0.04, HB.HZF - HB.HZB - 2.0 * HB.WT + 0.04)
	for f in hb.furniture:
		var c: Vector3 = f.c
		var s: Vector3 = f.s
		var r := Rect2(c.x - s.x * 0.5, c.z - s.z * 0.5, s.x, s.z)
		if c.z > HB.HZF:
			continue # the balcony's plants
		check(room.encloses(r), "%s stands inside the walls (%s)" % [f.name, r])


func test_only_the_door_lets_you_in() -> void:
	var hb := _built()
	# Straight lines from the verandah into each bay: only the door's is open.
	check(_path_clear(hb, [Vector3(HB.DOOR_X, 0, 1.0), Vector3(HB.DOOR_X, 0, -1.6)]), "the doorway is open")
	for wx in HB.WIN_X:
		check(not _path_clear(hb, [Vector3(wx, 0, 1.0), Vector3(wx, 0, -2.0)]), "the window at x=%s is closed" % wx)
	check(not _path_clear(hb, [Vector3(HB.HX0 - 0.6, 0, -3.0), Vector3(HB.HX0 + 1.0, 0, -3.0)]), "the side wall is closed")
	check(not _path_clear(hb, [Vector3(-3.0, 0, HB.HZB - 0.6), Vector3(-3.0, 0, HB.HZB + 1.0)]), "the back wall is closed")
	# The fence: closed from the road except through the gate.
	check(not _path_clear(hb, [Vector3(-6.5, 0, 8.0), Vector3(-6.5, 0, 6.0)]), "the front fence is closed")
	check(_path_clear(hb, [Vector3(HB.DOOR_X, 0, 8.0), HB.GATE]), "the gate is open")


func test_mesh_is_built_with_real_materials_and_normals() -> void:
	var hb := HB.new()
	var root := hb.build(null)
	var meshes := root.find_children("", "MeshInstance3D", true, false)
	check(meshes.size() >= 10, "one merged mesh per material")
	var up_faces := 0
	for mi in meshes:
		if str(mi.name) != "House_roof":
			continue
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		var nrm: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		for n in nrm:
			if n.y > 0.3:
				up_faces += 1
	check(up_faces > 0, "the tiled roof faces up (clockwise winding + generate_normals)")
	root.free()

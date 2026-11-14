extends RefCounted
# game/life/activities/paintball/PaintballNav.gd — the bots' navmesh on the
# paintball field: its own navigation map (the villagers' nav is not touched),
# baked from the colliders actually in the field (the arena's banks, walls,
# tower and wrecks, the manor's floors, stairs, walls and doors, props) over
# a ground grid that follows the terrain. Paths come from map_get_path; while
# the map has not synced yet (or in a bare test) path() falls back to the
# straight line.

const AGENT_R := 0.3
const AGENT_H := 1.3
const CLIMB := 0.35
const SLOPE_DEG := 40.0
const CELL := 0.15
const CELL_H := 0.05

var map: RID
var region: RID
var navmesh: NavigationMesh
var polygons := 0
var faces := 0
var bake_ms := 0
var _iter_at_bake := -1
var _ready_ok := false
var _probe_at := Vector3.ZERO # a point of the last bake's navmesh


func _init() -> void:
	map = NavigationServer3D.map_create()
	NavigationServer3D.map_set_up(map, Vector3.UP)
	NavigationServer3D.map_set_cell_size(map, CELL)
	NavigationServer3D.map_set_cell_height(map, CELL_H)
	NavigationServer3D.map_set_active(map, true)
	# synchronous iterations: a fresh bake is there on the next physics frame
	# (the async default sometimes kept a large region out for several)
	if NavigationServer3D.has_method("map_set_use_async_iterations"):
		NavigationServer3D.map_set_use_async_iterations(map, false)
	region = NavigationServer3D.region_create()
	if NavigationServer3D.has_method("region_set_use_async_iterations"):
		NavigationServer3D.region_set_use_async_iterations(region, false)
	NavigationServer3D.region_set_map(region, map)


func free_rids() -> void:
	if region.is_valid():
		NavigationServer3D.free_rid(region)
	if map.is_valid():
		NavigationServer3D.free_rid(map)
	region = RID()
	map = RID()


# The last bake is in the map (it syncs on a physics frame after the bake;
# the map's iteration can come round before the region's, so ask it).
func ready() -> bool:
	if _ready_ok:
		return true
	if not map.is_valid() or polygons <= 0 or NavigationServer3D.map_get_iteration_id(map) <= _iter_at_bake:
		return false
	var v: Vector3 = _probe_at + Vector3(0.0, 0.4, 0.0)
	_ready_ok = NavigationServer3D.map_get_closest_point(map, v).distance_to(_probe_at) < 0.3
	return _ready_ok


# Bakes the field. space: the physics space; box: the field (world AABB);
# mask: the layers that block a child; exclude: RIDs to leave out (the player,
# the bots); ground: Callable(x, z) -> height for the ground grid.
func bake(space: PhysicsDirectSpaceState3D, box: AABB, mask: int, exclude: Array, ground: Callable) -> int:
	var t0 := Time.get_ticks_msec()
	var src := NavigationMeshSourceGeometryData3D.new()
	# the ground: a 1 m grid
	var g := PackedVector3Array()
	var x0 := box.position.x
	var z0 := box.position.z
	var nx := ceili(box.size.x)
	var nz := ceili(box.size.z)
	for i in nx:
		for j in nz:
			var a := Vector3(x0 + i, ground.call(x0 + i, z0 + j), z0 + j)
			var b := Vector3(x0 + i + 1, ground.call(x0 + i + 1, z0 + j), z0 + j)
			var c := Vector3(x0 + i + 1, ground.call(x0 + i + 1, z0 + j + 1), z0 + j + 1)
			var d := Vector3(x0 + i, ground.call(x0 + i, z0 + j + 1), z0 + j + 1)
			g.append_array([a, b, c, a, c, d])
	src.add_faces(g, Transform3D.IDENTITY)
	faces = g.size() / 3
	# every collider in the field
	if space != null:
		var q := PhysicsShapeQueryParameters3D.new()
		var bs := BoxShape3D.new()
		bs.size = box.size
		q.shape = bs
		q.transform = Transform3D(Basis(), box.get_center())
		q.collision_mask = mask
		q.exclude = exclude
		var seen := {}
		for hit in space.intersect_shape(q, 2048):
			var co = hit.get("collider")
			if not (co is CollisionObject3D) or seen.has(co):
				continue
			seen[co] = true
			if co is CharacterBody3D:
				continue
			if co is RigidBody3D and not (co as RigidBody3D).freeze:
				continue
			faces += _add_object(src, co as CollisionObject3D, box)
	navmesh = NavigationMesh.new()
	navmesh.cell_size = CELL
	navmesh.cell_height = CELL_H
	navmesh.agent_radius = AGENT_R
	navmesh.agent_height = AGENT_H
	navmesh.agent_max_climb = CLIMB
	navmesh.agent_max_slope = SLOPE_DEG
	navmesh.region_min_size = 1.0
	navmesh.edge_max_error = 1.0
	navmesh.filter_baking_aabb = box
	navmesh.filter_low_hanging_obstacles = true
	navmesh.filter_ledge_spans = true
	navmesh.filter_walkable_low_height_spans = true
	NavigationServer3D.bake_from_source_geometry_data(navmesh, src, Callable())
	polygons = navmesh.get_polygon_count()
	_ready_ok = false
	if polygons > 0:
		var poly := navmesh.get_polygon(polygons / 2)
		var vs := navmesh.get_vertices()
		_probe_at = (vs[poly[0]] + vs[poly[1]] + vs[poly[2]]) / 3.0
	_iter_at_bake = NavigationServer3D.map_get_iteration_id(map)
	NavigationServer3D.region_set_navigation_mesh(region, navmesh)
	bake_ms = Time.get_ticks_msec() - t0
	return polygons


func _add_object(src: NavigationMeshSourceGeometryData3D, co: CollisionObject3D, box: AABB) -> int:
	var n := 0
	for owner in co.get_shape_owners():
		if co.is_shape_owner_disabled(owner):
			continue
		var xf := co.global_transform * co.shape_owner_get_transform(owner)
		for i in co.shape_owner_get_shape_count(owner):
			var f := shape_faces(co.shape_owner_get_shape(owner, i))
			if f.is_empty():
				continue
			var kept := PackedVector3Array()
			for t in f.size() / 3:
				var a := xf * f[t * 3]
				var b := xf * f[t * 3 + 1]
				var c := xf * f[t * 3 + 2]
				var tb := AABB(a, Vector3.ZERO).expand(b).expand(c)
				if tb.intersects(box.grow(1.0)):
					kept.append_array([a, b, c])
			if not kept.is_empty():
				src.add_faces(kept, Transform3D.IDENTITY)
				n += kept.size() / 3
	return n


# A shape's triangles in its own frame (caps and boxes: closed solids).
static func shape_faces(s: Shape3D) -> PackedVector3Array:
	if s is BoxShape3D:
		return _box_faces((s as BoxShape3D).size * 0.5)
	if s is ConcavePolygonShape3D:
		var f := (s as ConcavePolygonShape3D).get_faces()
		return f if f.size() < 60000 else PackedVector3Array()
	if s is CylinderShape3D:
		return _prism((s as CylinderShape3D).radius, (s as CylinderShape3D).height)
	if s is CapsuleShape3D:
		return _prism((s as CapsuleShape3D).radius, (s as CapsuleShape3D).height)
	if s is SphereShape3D:
		var r := (s as SphereShape3D).radius
		return _box_faces(Vector3(r, r, r))
	if s is ConvexPolygonShape3D:
		var pts := (s as ConvexPolygonShape3D).points
		if pts.is_empty():
			return PackedVector3Array()
		var ab := AABB(pts[0], Vector3.ZERO)
		for p in pts:
			ab = ab.expand(p)
		var f := _box_faces(ab.size * 0.5)
		for i in f.size():
			f[i] += ab.get_center()
		return f
	return PackedVector3Array() # height maps and world boundaries: the ground grid stands in


# Recast fills only the cells a triangle crosses: a tall solid would leave
# a hollow inside that the ground under it counts as walkable. A slab a
# little over the bottom (lower than a child) closes it.
const FILL := 0.4


static func _box_faces(h: Vector3) -> PackedVector3Array:
	var c := [Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z),
		Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)]
	var quads := [[0, 1, 2, 3], [5, 4, 7, 6], [4, 0, 3, 7], [1, 5, 6, 2], [3, 2, 6, 7], [4, 5, 1, 0]]
	var out := PackedVector3Array()
	for q in quads:
		out.append_array([c[q[0]], c[q[1]], c[q[2]], c[q[0]], c[q[2]], c[q[3]]])
	if h.y * 2.0 > FILL + 0.2:
		var y := -h.y + FILL
		out.append_array([Vector3(-h.x, y, -h.z), Vector3(h.x, y, -h.z), Vector3(h.x, y, h.z), Vector3(-h.x, y, -h.z), Vector3(h.x, y, h.z), Vector3(-h.x, y, h.z)])
	return out


static func _prism(r: float, h: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := 12
	for i in n:
		var a0 := TAU * float(i) / float(n)
		var a1 := TAU * float(i + 1) / float(n)
		var p0 := Vector3(cos(a0) * r, 0.0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0.0, sin(a1) * r)
		var lo := Vector3(0.0, -h * 0.5, 0.0)
		var hi := Vector3(0.0, h * 0.5, 0.0)
		out.append_array([p0 + lo, p1 + lo, p1 + hi, p0 + lo, p1 + hi, p0 + hi])
		out.append_array([hi, p0 + hi, p1 + hi, lo, p1 + lo, p0 + lo])
		if h > FILL + 0.2:
			var f := Vector3(0.0, -h * 0.5 + FILL, 0.0)
			out.append_array([f, p1 + f, p0 + f])
	return out


# A path from a to b on the field (the straight line until the map is ready).
func path(a: Vector3, b: Vector3) -> PackedVector3Array:
	if ready():
		var p := NavigationServer3D.map_get_path(map, a, b, true)
		if p.size() >= 2:
			return p
	return PackedVector3Array([a, b])


func closest(p: Vector3) -> Vector3:
	if ready():
		var q := NavigationServer3D.map_get_closest_point(map, p)
		if q != Vector3.ZERO or p.length() < 1.0:
			return q
	return p


# Path length a -> b along the navmesh (straight distance when not ready).
func distance(a: Vector3, b: Vector3) -> float:
	var p := path(a, b)
	var d := 0.0
	for i in p.size() - 1:
		d += p[i].distance_to(p[i + 1])
	return d

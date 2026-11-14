extends SceneTree
# tools/paintball/ProbeNav.gd — bakes the bare paintball field's navmesh and
# prints paths between named points (debugging the bots' routes).

const PaintballArena = preload("res://game/life/activities/paintball/PaintballArena.gd")


class FakeGame extends Node3D:
	var player: CharacterBody3D
	var cam_yaw := 0.0
	var heading_angle := 0.0
	var movement_locked := false
	func _ground_height(_x: float, _z: float) -> float:
		return 0.0
	func _ready() -> void:
		var floor_body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		cs.shape = WorldBoundaryShape3D.new()
		floor_body.add_child(cs)
		add_child(floor_body)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var g := FakeGame.new()
	root.add_child(g)
	await process_frame
	g.player = CharacterBody3D.new()
	g.add_child(g.player)
	g.player.global_position = Vector3(40, 0, -60)
	var a = PaintballArena.new()
	g.add_child(a)
	a.game = g
	a.include_player = false
	a.setup_at(Vector3(89, 0, -87), Vector3(65.3, 0, -85.8))
	await physics_frame
	await physics_frame
	a.start("loai", "vua")
	a.step(0.05)
	for k in 12:
		await physics_frame
		print("NAV frame %d iter %d closest %s has_region_iter %s" % [k, NavigationServer3D.map_get_iteration_id(a.nav.map), NavigationServer3D.map_get_closest_point(a.nav.map, a.base_point(0)), NavigationServer3D.has_method("region_get_iteration_id")])
	print("NAV ready=%s iter=%d regions=%d raw=%d" % [a.nav.ready(), NavigationServer3D.map_get_iteration_id(a.nav.map), NavigationServer3D.map_get_regions(a.nav.map).size(), NavigationServer3D.map_get_path(a.nav.map, a.base_point(0), a.base_point(1), true).size()])
	print("NAV cell map=%.2f mesh=%.2f h map=%.2f mesh=%.2f" % [NavigationServer3D.map_get_cell_size(a.nav.map), a.nav.navmesh.cell_size, NavigationServer3D.map_get_cell_height(a.nav.map), a.nav.navmesh.cell_height])
	for q in [a.base_point(0), a.base_point(1), Vector3(89, 1.1, -87), Vector3(95, 0, -100)]:
		print("NAV closest %s -> %s" % [q, NavigationServer3D.map_get_closest_point(a.nav.map, q)])
	var verts: PackedVector3Array = a.nav.navmesh.get_vertices()
	var ab := AABB(verts[0], Vector3.ZERO)
	for v in verts:
		ab = ab.expand(v)
	print("NAV verts %d aabb %s" % [verts.size(), ab])
	for i in 3:
		var poly: PackedInt32Array = a.nav.navmesh.get_polygon(i)
		var vv := []
		for j in poly:
			vv.append(a.nav.navmesh.get_vertices()[j])
		print("NAV poly %d %s %s" % [i, poly, vv])
	ResourceSaver.save(a.nav.navmesh, "user://pb_nav.res")
	print("NAV region iter %d owner %s" % [NavigationServer3D.region_get_iteration_id(a.nav.region), NavigationServer3D.map_get_closest_point_owner(a.nav.map, a.base_point(0))])
	var m2 := NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(m2, 0.15)
	NavigationServer3D.map_set_cell_height(m2, 0.05)
	NavigationServer3D.map_set_active(m2, true)
	var r2 := NavigationServer3D.region_create()
	NavigationServer3D.region_set_map(r2, m2)
	NavigationServer3D.region_set_navigation_mesh(r2, a.nav.navmesh)
	for k in 4:
		await physics_frame
	print("NAV fresh map closest %s path %d" % [NavigationServer3D.map_get_closest_point(m2, a.base_point(0)), NavigationServer3D.map_get_path(m2, a.base_point(0), a.base_point(1), true).size()])
	for q in [Vector3(97.0, 0.5, -81.6), Vector3(70.6, 0.5, -72.0), Vector3(83.6, 0.5, -102.6), Vector3(98.9, 0.6, -92.4)]:
		print("NAV at obstacle %s -> %s" % [q, NavigationServer3D.map_get_closest_point(a.nav.map, q)])
	var sq := PhysicsShapeQueryParameters3D.new()
	var bs := BoxShape3D.new()
	bs.size = a.field_box().size
	sq.shape = bs
	sq.transform = Transform3D(Basis(), a.field_box().get_center())
	sq.collision_mask = 1
	var kinds := {}
	for hit in a.get_world_3d().direct_space_state.intersect_shape(sq, 2048):
		var co = hit.collider
		for o in co.get_shape_owners():
			for i in co.shape_owner_get_shape_count(o):
				var k: String = co.shape_owner_get_shape(o, i).get_class()
				kinds[k] = kinds.get(k, 0) + 1
	print("NAV colliders ", kinds)
	print("NAV top of hay ", NavigationServer3D.map_get_closest_point(a.nav.map, Vector3(97.0, 3.2, -81.6)))
	for hit in a.get_world_3d().direct_space_state.intersect_shape(sq, 2048):
		var co = hit.collider
		for o in co.get_shape_owners():
			for i in co.shape_owner_get_shape_count(o):
				var sh = co.shape_owner_get_shape(o, i)
				if sh is CylinderShape3D:
					var xf: Transform3D = co.global_transform * co.shape_owner_get_transform(o)
					print("NAV cyl r=%.2f h=%.2f at %s faces %d" % [sh.radius, sh.height, xf.origin, preload("res://game/life/activities/paintball/PaintballNav.gd").shape_faces(sh).size() / 3])
	var pts := {"red": a.base_point(0), "blue": a.base_point(1)}
	for sp in a.spots:
		pts[sp.id] = sp.hold
	for pair in [["red", "r_tower_1"], ["red", "h_west"], ["red", "r_trench_e"], ["red", "r_fence_4"], ["blue", "h_east"], ["blue", "b_trench_w"], ["red", "blue"]]:
		var p: PackedVector3Array = a.nav_path(pts[pair[0]], pts[pair[1]])
		var s := ""
		for q in p:
			s += " (%.1f,%.1f,%.1f)" % [q.x, q.y, q.z]
		print("PATH %s -> %s %s:%s" % [pair[0], pair[1], str(pts[pair[1]]), s])
	for sp in a.spots:
		var c: Vector3 = a.nav_closest(sp.p)
		if c.distance_to(sp.p) > 0.3:
			print("SPOT off-mesh %s p=%s closest=%s" % [sp.id, sp.p, c])
	quit()

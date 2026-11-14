extends "res://tools/CaptureWorld.gd"
# Which solid props can the player walk through? The village's meshes are
# split into connected pieces (triangles sharing a vertex) so a bench inside
# a merged mesh is found too. Every piece that looks like an object
# (0.25-2.6 m tall, standing on the ground, 0.15-14 m wide) is tested with a
# box of 60% of its size against the bodies the player collides with; those
# nothing touches are listed.
# With --bake it writes assets/prop_colliders.json instead (game/life/PropColliders.gd
# adds those boxes at start): the solid pieces (0.45 m tall and up) as their own
# boxes, and the table-height slabs (bench tops, counters) as boxes down to the ground.
# Usage: godot --headless --path . --script res://tools/AuditCollision.gd -- --fresh [--bake]

const SKIP := ["Home_House", "mesh_489", "Book", "LifeRoot", "Lily", "SummerRoot", "mesh_473", "mesh_320", "Person", "Player", "Bird", "Cloud", "Fish", "Bee", "Collision", "Mountain", "Kite", "Wild_", "Rat_", "Dog", "Buffalo", "Bicycle", "Transit", "Power", "Railway", "Field", "GroundCover", "Label", "Sign", "Summit", "Races", "Lop3A", "Tán cây", "Grass", "Bụi"]


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(120)
	var lo := Vector2(-140.0, -175.0) # the village (default)
	var hi := Vector2(140.0, 75.0)
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("at="):
			# an area of the outer world: go there, let the cells stream in
			var xy := a.substr(3).split(",")
			var at := Vector2(float(xy[0]), float(xy[1]))
			await _settle_at(scene, at.x, at.y, 60000)
			await _frames(60)
			lo = at - Vector2(80.0, 80.0)
			hi = at + Vector2(80.0, 80.0)
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var mask: int = scene.player.collision_mask
	var bad: Array = []
	var boxes: Array = []
	var bake: bool = "--bake" in OS.get_cmdline_user_args()
	var total := 0
	var pieces_seen := 0
	for mi in scene.find_children("", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not (m.mesh is ArrayMesh) or not m.is_visible_in_tree():
			continue
		var path := str(m.get_path())
		var skip := false
		for s: String in SKIP:
			if s in path:
				skip = true
				break
		if skip:
			continue
		var mab: AABB = m.global_transform * m.get_aabb()
		var mc := mab.get_center()
		if mab.end.x < lo.x or mab.position.x > hi.x or mab.end.z < lo.y or mab.position.z > hi.y or mab.size.length() > 400.0:
			continue
		var xf := m.global_transform
		var am: ArrayMesh = m.mesh
		for si in am.get_surface_count():
			var arr := am.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx = arr[Mesh.ARRAY_INDEX]
			var n: int = idx.size() if idx != null else v.size()
			if n < 3 or n > 600000:
				continue
			# union-find over welded vertices
			var key_of := {}
			var parent: Array = []
			var vid := PackedInt32Array()
			vid.resize(v.size())
			for i in v.size():
				var w := xf * v[i]
				var k := Vector3i(roundi(w.x * 50.0), roundi(w.y * 50.0), roundi(w.z * 50.0))
				if not key_of.has(k):
					key_of[k] = parent.size()
					parent.append(parent.size())
				vid[i] = key_of[k]
			var find := func(a: int) -> int:
				while parent[a] != a:
					parent[a] = parent[parent[a]]
					a = parent[a]
				return a
			for t in range(0, n, 3):
				var a0: int = vid[idx[t] if idx != null else t]
				for k2 in [1, 2]:
					var b0: int = vid[idx[t + k2] if idx != null else t + k2]
					var ra: int = find.call(a0)
					var rb: int = find.call(b0)
					if ra != rb:
						parent[ra] = rb
			var pieces := {}
			for i in v.size():
				var r: int = find.call(vid[i])
				var w2 := xf * v[i]
				if pieces.has(r):
					pieces[r] = (pieces[r] as AABB).expand(w2)
				else:
					pieces[r] = AABB(w2, Vector3.ZERO)
			for r in pieces:
				var ab: AABB = pieces[r]
				pieces_seen += 1
				var slab := false
				if ab.size.y >= 0.08 and ab.size.y <= 0.6 and minf(ab.size.x, ab.size.z) >= 0.35 and minf(ab.size.x, ab.size.z) <= 1.0 and maxf(ab.size.x, ab.size.z) <= 3.0:
					var gs: float = scene._ground_height(ab.get_center().x, ab.get_center().z)
					slab = ab.position.y >= gs + 0.2 and ab.end.y <= gs + 1.4
				if slab:
					var gs2: float = scene._ground_height(ab.get_center().x, ab.get_center().z)
					var full := AABB(Vector3(ab.position.x, gs2, ab.position.z), Vector3(ab.size.x, ab.end.y - gs2, ab.size.z))
					var qs := PhysicsShapeQueryParameters3D.new()
					var bs := BoxShape3D.new()
					bs.size = full.size * 0.6
					qs.shape = bs
					qs.transform = Transform3D(Basis.IDENTITY, full.get_center())
					qs.collision_mask = mask
					if space.intersect_shape(qs, 1).is_empty():
						boxes.append(full)
						bad.append([path, ab.get_center(), ab.size, si])
					continue
				if ab.size.y < 0.25 or ab.size.y > 2.6 or maxf(ab.size.x, ab.size.z) > 14.0 or maxf(ab.size.x, ab.size.z) < 0.15:
					continue
				var c := ab.get_center()
				var ground: float = scene._ground_height(c.x, c.z)
				if ab.position.y > ground + 0.7 or ab.end.y < ground + 0.3:
					continue
				total += 1
				var q := PhysicsShapeQueryParameters3D.new()
				var box := BoxShape3D.new()
				box.size = ab.size * 0.6
				q.shape = box
				q.transform = Transform3D(Basis.IDENTITY, c)
				q.collision_mask = mask
				if space.intersect_shape(q, 1).is_empty():
					bad.append([path, c, ab.size, si])
					if ab.size.y >= 0.45:
						var bb := ab
						var grow := Vector3(maxf(0.0, 0.3 - ab.size.x) * 0.5, 0.0, maxf(0.0, 0.3 - ab.size.z) * 0.5)
						boxes.append(AABB(bb.position - grow, bb.size + grow * 2.0))
	print("AUDIT pieces %d, object-like %d, without collision %d, boxes to add %d" % [pieces_seen, total, bad.size(), boxes.size()])
	if bake:
		var out: Array = []
		for b: AABB in boxes:
			var c2 := b.get_center()
			out.append([snappedf(c2.x, 0.01), snappedf(c2.y, 0.01), snappedf(c2.z, 0.01), snappedf(b.size.x, 0.01), snappedf(b.size.y, 0.01), snappedf(b.size.z, 0.01)])
		var f := FileAccess.open("res://assets/prop_colliders.json", FileAccess.WRITE)
		f.store_string(JSON.stringify({"version": 1, "note": "Boxes for solid props the imported village never got colliders for (tools/AuditCollision.gd --bake); game/life/PropColliders.gd adds them.", "boxes": out}))
		f.close()
		print("AUDIT wrote assets/prop_colliders.json: %d boxes" % out.size())
	bad.sort_custom(func(a, b): return (a[1] as Vector3).z < (b[1] as Vector3).z)
	for b in bad:
		print("AUDIT %-48s at (%6.1f, %4.1f, %6.1f) size (%.2f, %.2f, %.2f)" % [str(b[0]).get_slice("/", 4) + "/" + str(b[0]).get_file(), b[1].x, b[1].y, b[1].z, b[2].x, b[2].y, b[2].z])
	quit()

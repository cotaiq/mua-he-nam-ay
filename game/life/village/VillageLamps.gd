extends RefCounted
# The village's street lamps all came out of the scene export with their arm
# pointing the same way (+x): the ones standing east of their road lean over
# the house yards instead of the street ("đèn đường ... quay vào hướng nhà
# mà ko phải quay ra mặt đường"). The lamp heads are separate meshes; the
# poles, arms and hoods are merged into a few village-wide meshes. fix()
# finds each head, the road nearest its pole (VillageNav.ROADS), and where
# the road is on the other side mirrors the arm, hood and head across the
# pole (vertices in the merged meshes, the head's transform) and moves the
# lamp's light with it.

const VillageNav = preload("res://game/life/npc/VillageNav.gd")
const HEAD_SIZE := Vector3(0.492, 0.26, 0.394)
const POLE_BACK := 0.4 # pole axis this far -x of the head's near edge
const ARM_MIN_Y := 4.45 # only the arm/hood/head above this height are mirrored
const POLE_R := 0.12 # vertices this close to the pole axis stay put


static func fix(game) -> int:
	if game == null or game.scene_root == null:
		return 0
	var heads: Array = []
	var meshes: Array = []
	for mi in game.find_children("", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var ab: AABB = mi.global_transform * mi.get_aabb()
		if (ab.size - HEAD_SIZE).length() < 0.03 and absf(ab.position.y - 4.75) < 0.1:
			heads.append(mi)
		elif mi.mesh is ArrayMesh and ab.end.y > ARM_MIN_Y and ab.position.y < ARM_MIN_Y + 1.0:
			meshes.append(mi)
	var flips: Array = [] # [pole x, pole z]
	for h: MeshInstance3D in heads:
		var ab: AABB = h.global_transform * h.get_aabb()
		var pole := Vector2(ab.position.x - POLE_BACK, ab.get_center().z)
		var road := _nearest_road(pole)
		if road.x < pole.x - 0.5:
			flips.append(pole)
			var m := Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)), Vector3(2.0 * pole.x, 0, 0))
			h.global_transform = m * h.global_transform
			for l in game.find_children("", "OmniLight3D", true, false):
				var lp: Vector3 = (l as Node3D).global_position
				if Vector2(lp.x - ab.get_center().x, lp.z - ab.get_center().z).length() < 1.2 and lp.y > 3.5:
					(l as Node3D).global_position = Vector3(2.0 * pole.x - lp.x, lp.y, lp.z)
	if flips.is_empty():
		return 0
	for mi: MeshInstance3D in meshes:
		_mirror_mesh(mi, flips)
	return flips.size()


static func _nearest_road(p: Vector2) -> Vector2:
	var best := Vector2(INF, INF)
	var bd := INF
	for road: Array in VillageNav.ROADS:
		if float(road[1]) < 2.5:
			continue # paths and lanes don't get lamps
		var pts: Array = road[2]
		for i in pts.size() - 1:
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var q := Geometry2D.get_closest_point_to_segment(p, a, b)
			var d := q.distance_to(p)
			if d < bd:
				bd = d
				best = q
	return best


static func _mirror_mesh(mi: MeshInstance3D, flips: Array) -> void:
	var am: ArrayMesh = mi.mesh
	var xf := mi.global_transform
	var inv := xf.affine_inverse()
	var out := ArrayMesh.new()
	var changed := false
	for si in am.get_surface_count():
		var arr := am.surface_get_arrays(si)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nrm = arr[Mesh.ARRAY_NORMAL]
		var moved := PackedByteArray()
		moved.resize(v.size())
		for i in v.size():
			var w: Vector3 = xf * v[i]
			if w.y < ARM_MIN_Y:
				continue
			for f: Vector2 in flips:
				if absf(w.z - f.y) < 0.5 and w.x > f.x + POLE_R and w.x < f.x + 1.3:
					v[i] = inv * Vector3(2.0 * f.x - w.x, w.y, w.z)
					if nrm is PackedVector3Array:
						var n: Vector3 = xf.basis * (nrm as PackedVector3Array)[i]
						(nrm as PackedVector3Array)[i] = (inv.basis * Vector3(-n.x, n.y, n.z)).normalized()
					moved[i] = 1
					changed = true
					break
		arr[Mesh.ARRAY_VERTEX] = v
		if nrm is PackedVector3Array:
			arr[Mesh.ARRAY_NORMAL] = nrm
		# a mirrored triangle winds the other way: swap two corners
		var idx = arr[Mesh.ARRAY_INDEX]
		if idx is PackedInt32Array:
			var ii: PackedInt32Array = idx
			for t in range(0, ii.size(), 3):
				if moved[ii[t]] == 1 and moved[ii[t + 1]] == 1 and moved[ii[t + 2]] == 1:
					var tmp := ii[t + 1]
					ii[t + 1] = ii[t + 2]
					ii[t + 2] = tmp
			arr[Mesh.ARRAY_INDEX] = ii
		arr[Mesh.ARRAY_TANGENT] = null
		out.add_surface_from_arrays(am.surface_get_primitive_type(si), arr)
		out.surface_set_material(si, am.surface_get_material(si))
	if changed:
		var overrides: Array = []
		for si in am.get_surface_count():
			overrides.append(mi.get_surface_override_material(si))
		mi.mesh = out
		for si in overrides.size():
			if overrides[si] != null:
				mi.set_surface_override_material(si, overrides[si])

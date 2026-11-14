extends RefCounted
# game/life/village/ManorBreach.gd — the openings in the abandoned manor's
# outer walls, so the house can be the blue team's fort on the paintball field
# (Chiến khu dinh thự). The export drew each outer wall as one quad 15.6 m tall
# and gave it one box collider, and its windows were blind (a frame and boards
# over a solid wall). Manor.setup calls apply() after _cut_drawn():
#   - every drawn triangle (mesh_617..651, the manor's own wall meshes) is
#     clipped against each opening box: the part inside goes, the parts round
#     it stay with their UVs, normals and colours re-interpolated (punch_arrays);
#   - the wall colliders under scene_root/Collision are split round the box;
#   - reveals line the cut through the wall, a lintel beam and a stone
#     threshold go in the breach, a frame round the new landing window.
# Openings: a walk-in breach in the east wall at the stair's north landing
# (lines up with the landing's doorway into the north-east room), a window
# above it on storey 1, and the four blind windows of the north and south
# faces on storeys 0 and 1 opened (their drawn frames stay).

const FIRST_MESH := 617
const LAST_MESH := 651
# lo / hi: world box of the opening; axis: the wall's normal axis (0 x, 2 z);
# wall: [inner face, outer face] along that axis.
const OPENINGS := [
	{"id": "e0", "kind": "breach", "lo": [73.35, 0.06, -84.45], "hi": [74.5, 2.2, -82.65], "axis": 0, "wall": [73.65, 74.0]},
	{"id": "e1", "kind": "window", "lo": [73.35, 4.03, -84.08], "hi": [74.5, 5.28, -83.03], "axis": 0, "wall": [73.65, 74.0], "frame": true},
	{"id": "n0a", "kind": "window", "lo": [57.5, 1.05, -82.6], "hi": [58.5, 2.26, -81.6], "axis": 2, "wall": [-82.345, -81.995]},
	{"id": "n0b", "kind": "window", "lo": [65.5, 1.05, -82.6], "hi": [66.5, 2.26, -81.6], "axis": 2, "wall": [-82.345, -81.995]},
	{"id": "n1a", "kind": "window", "lo": [57.5, 4.05, -82.6], "hi": [58.5, 5.26, -81.6], "axis": 2, "wall": [-82.345, -81.995]},
	{"id": "n1b", "kind": "window", "lo": [65.5, 4.05, -82.6], "hi": [66.5, 5.26, -81.6], "axis": 2, "wall": [-82.345, -81.995]},
	{"id": "s0a", "kind": "window", "lo": [56.5, 1.05, -96.4], "hi": [57.5, 2.26, -95.4], "axis": 2, "wall": [-95.645, -95.995]},
	{"id": "s0b", "kind": "window", "lo": [62.5, 1.05, -96.4], "hi": [63.5, 2.26, -95.4], "axis": 2, "wall": [-95.645, -95.995]},
	{"id": "s1a", "kind": "window", "lo": [56.5, 4.05, -96.4], "hi": [57.5, 5.26, -95.4], "axis": 2, "wall": [-95.645, -95.995]},
	{"id": "s1b", "kind": "window", "lo": [62.5, 4.05, -96.4], "hi": [63.5, 5.26, -95.4], "axis": 2, "wall": [-95.645, -95.995]},
]


# The compound wall round the manor's yard (mesh_652, 1.4 m): the export gave
# only its west and east sides a collider, so its north and south sides were
# walls you walked through. Those get colliders, and every side but the west
# (the story yard's gate is there) gets two gaps, broken through for the
# paintball field: [axis of the wall line (0 x / 2 z), line, from, to].
const COMPOUND_MESH := "mesh_652"
const COMPOUND_H := 1.4
const COMPOUND_T := 0.35
const COMPOUND_SIDES := [
	{"axis": 2, "line": -77.17, "from": 44.0, "to": 78.0, "gaps": [[62.0, 64.6], [71.0, 73.6]], "collide": true}, # north
	{"axis": 2, "line": -101.17, "from": 44.0, "to": 78.0, "gaps": [[62.0, 64.6], [71.0, 73.6]], "collide": true}, # south
	{"axis": 0, "line": 77.83, "from": -101.3, "to": -77.0, "gaps": [[-84.8, -82.2], [-95.4, -92.8]], "collide": false}, # east (has its box)
]


static func box_of(o: Dictionary) -> AABB:
	var lo := Vector3(o.lo[0], o.lo[1], o.lo[2])
	var hi := Vector3(o.hi[0], o.hi[1], o.hi[2])
	return AABB(lo, hi - lo)


# The openings' boxes (world), for the tests and the paintball field.
static func boxes() -> Array:
	return OPENINGS.map(func(o): return box_of(o))


static func apply(manor) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var holes: Array = boxes()
	var meshes: Array = []
	for i in range(FIRST_MESH, LAST_MESH + 1):
		var mi: MeshInstance3D = manor._drawn("mesh_%d" % i)
		if mi != null and not (mi in meshes):
			meshes.append(mi)
	# the manor's own wall dressing (brick patches, grime) lies on the same faces
	for c in manor.get_children():
		if c is MeshInstance3D and str(c.name) in ["WallBrick", "WallGrime"]:
			meshes.append(c)
	var cut := 0
	for mi in meshes:
		cut += punch_mesh(mi, holes)
	var split := _split_colliders(manor, holes)
	_dress(manor)
	cut += _compound(manor)
	var out := {"triangles": cut, "colliders": split, "ms": Time.get_ticks_msec() - t0}
	print("MANOR BREACH: %d openings, %d triangles cut, %d wall colliders split, in %d ms" % [OPENINGS.size(), cut, split, out.ms])
	return out


# Cuts every hole out of one mesh instance (world boxes). Returns the number of
# triangles that were cut.
static func punch_mesh(mi: MeshInstance3D, holes: Array) -> int:
	if mi == null or not (mi.mesh is ArrayMesh):
		return 0
	var xf := mi.global_transform
	var wab: AABB = xf * mi.get_aabb()
	var mine: Array = []
	for h in holes:
		if wab.intersects(h):
			mine.append(h)
	if mine.is_empty():
		return 0
	var mesh := mi.mesh as ArrayMesh
	var out := ArrayMesh.new()
	var total := 0
	for sfc in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(sfc)
		if mesh.surface_get_primitive_type(sfc) == Mesh.PRIMITIVE_TRIANGLES:
			total += punch_arrays(arrays, xf, mine)
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(sfc), arrays)
		out.surface_set_material(sfc, mesh.surface_get_material(sfc))
	if total > 0:
		mi.mesh = out
	return total


# In place on one surface's arrays: each triangle touching a hole (world box,
# the mesh's world transform xf) is replaced by the convex pieces of it that
# lie outside every hole; all vertex attributes are interpolated along the
# clipped edges, so the texture runs on undisturbed up to the cut. Returns how
# many triangles were cut.
static func punch_arrays(arrays: Array, xf: Transform3D, holes: Array) -> int:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx = arrays[Mesh.ARRAY_INDEX]
	if idx == null or (idx is PackedInt32Array and idx.is_empty()):
		idx = PackedInt32Array(range(verts.size()))
	idx = PackedInt32Array(idx)
	var inv := xf.affine_inverse()
	# the holes' faces as local planes, normal pointing out of the box
	var hole_planes: Array = []
	var hole_world: Array = []
	for h in holes:
		var hb: AABB = h
		var lo := hb.position
		var hi := hb.end
		var world_planes := [Plane(Vector3(-1, 0, 0), -lo.x), Plane(Vector3(1, 0, 0), hi.x),
			Plane(Vector3(0, -1, 0), -lo.y), Plane(Vector3(0, 1, 0), hi.y),
			Plane(Vector3(0, 0, -1), -lo.z), Plane(Vector3(0, 0, 1), hi.z)]
		hole_planes.append(world_planes.map(func(p): return inv * (p as Plane)))
		hole_world.append(hb)
	var normals = arrays[Mesh.ARRAY_NORMAL]
	var tangents = arrays[Mesh.ARRAY_TANGENT]
	var colors = arrays[Mesh.ARRAY_COLOR]
	var uvs = arrays[Mesh.ARRAY_TEX_UV]
	var uv2s = arrays[Mesh.ARRAY_TEX_UV2]
	var keep := PackedInt32Array()
	var cut := 0
	for t in idx.size() / 3:
		var tri := [idx[t * 3], idx[t * 3 + 1], idx[t * 3 + 2]]
		var w0: Vector3 = xf * verts[tri[0]]
		var tab := AABB(w0, Vector3.ZERO).expand(xf * verts[tri[1]]).expand(xf * verts[tri[2]])
		var touching: Array = []
		for k in hole_world.size():
			if _overlaps(tab, hole_world[k]):
				touching.append(k)
		if touching.is_empty():
			keep.append_array(PackedInt32Array(tri))
			continue
		# the triangle as a polygon of attribute records
		var polys: Array = [[_vrec(verts, normals, tangents, colors, uvs, uv2s, tri[0]),
			_vrec(verts, normals, tangents, colors, uvs, uv2s, tri[1]),
			_vrec(verts, normals, tangents, colors, uvs, uv2s, tri[2])]]
		for k in touching:
			var next: Array = []
			for poly in polys:
				next.append_array(subtract_box(poly, hole_planes[k]))
			polys = next
		if polys.size() == 1 and (polys[0] as Array).size() == 3 and _same(polys[0], verts, tri):
			keep.append_array(PackedInt32Array(tri)) # touched the box's bounds only
			continue
		cut += 1
		for poly in polys:
			var base := verts.size()
			for rec in poly:
				verts.append(rec[0])
				if normals != null:
					normals.append(rec[1])
				if tangents != null:
					var tg: Plane = rec[2]
					tangents.append_array(PackedFloat32Array([tg.normal.x, tg.normal.y, tg.normal.z, tg.d]))
				if colors != null:
					colors.append(rec[3])
				if uvs != null:
					uvs.append(rec[4])
				if uv2s != null:
					uv2s.append(rec[5])
			for j in range(1, poly.size() - 1):
				keep.append_array(PackedInt32Array([base, base + j, base + j + 1]))
	arrays[Mesh.ARRAY_VERTEX] = verts
	if normals != null:
		arrays[Mesh.ARRAY_NORMAL] = normals
	if tangents != null:
		arrays[Mesh.ARRAY_TANGENT] = tangents
	if colors != null:
		arrays[Mesh.ARRAY_COLOR] = colors
	if uvs != null:
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	if uv2s != null:
		arrays[Mesh.ARRAY_TEX_UV2] = uv2s
	arrays[Mesh.ARRAY_INDEX] = keep
	return cut


static func _overlaps(a: AABB, b: AABB) -> bool:
	return a.position.x < b.end.x and a.end.x > b.position.x and a.position.y < b.end.y and a.end.y > b.position.y and a.position.z < b.end.z and a.end.z > b.position.z


static func _same(poly: Array, verts: PackedVector3Array, tri: Array) -> bool:
	for j in 3:
		if not (poly[j][0] as Vector3).is_equal_approx(verts[tri[j]]):
			return false
	return true


static func _vrec(verts, normals, tangents, colors, uvs, uv2s, i: int) -> Array:
	var tg := Plane(1, 0, 0, 1)
	if tangents != null:
		tg = Plane(tangents[i * 4], tangents[i * 4 + 1], tangents[i * 4 + 2], tangents[i * 4 + 3])
	return [verts[i], normals[i] if normals != null else Vector3.UP, tg,
		colors[i] if colors != null else Color.WHITE, uvs[i] if uvs != null else Vector2.ZERO,
		uv2s[i] if uv2s != null else Vector2.ZERO]


static func _lerp_rec(a: Array, b: Array, t: float) -> Array:
	var ta: Plane = a[2]
	var tb: Plane = b[2]
	return [(a[0] as Vector3).lerp(b[0], t), (a[1] as Vector3).lerp(b[1], t).normalized(),
		Plane(ta.normal.lerp(tb.normal, t).normalized(), ta.d), (a[3] as Color).lerp(b[3], t),
		(a[4] as Vector2).lerp(b[4], t), (a[5] as Vector2).lerp(b[5], t)]


# The convex pieces of `poly` (attribute records, position first) outside the
# box given by its six outward planes: peel off the part beyond each face in
# turn, keep clipping the rest; whatever is left at the end is inside.
static func subtract_box(poly: Array, planes: Array) -> Array:
	var out: Array = []
	var rest := poly
	for pl in planes:
		var outside := clip(rest, pl, true)
		if outside.size() >= 3:
			out.append(outside)
		rest = clip(rest, pl, false)
		if rest.size() < 3:
			return out if not out.is_empty() else [poly]
	return out


# Sutherland-Hodgman against one plane: the part on its front (front = true)
# or back side.
static func clip(poly: Array, pl: Plane, front: bool) -> Array:
	var out: Array = []
	var n := poly.size()
	if n == 0:
		return out
	var sgn := 1.0 if front else -1.0
	for i in n:
		var a: Array = poly[i]
		var b: Array = poly[(i + 1) % n]
		var da := pl.distance_to(a[0]) * sgn
		var db := pl.distance_to(b[0]) * sgn
		if da >= 0.0:
			out.append(a)
		if (da >= 0.0) != (db >= 0.0):
			var t := da / (da - db)
			if t > 1e-6 and t < 1.0 - 1e-6:
				out.append(_lerp_rec(a, b, t))
	return out


# The box (lo, hi) minus `hole`: up to six boxes [lo, hi].
static func box_minus(lo: Vector3, hi: Vector3, hole: AABB) -> Array:
	var hl := hole.position
	var hh := hole.end
	if not (lo.x < hh.x and hi.x > hl.x and lo.y < hh.y and hi.y > hl.y and lo.z < hh.z and hi.z > hl.z):
		return [[lo, hi]]
	var out: Array = []
	var a := lo
	var b := hi
	for axis in 3:
		if a[axis] < hl[axis]:
			var top := b
			top[axis] = hl[axis]
			out.append([a, top])
			a[axis] = hl[axis]
		if b[axis] > hh[axis]:
			var bot := a
			bot[axis] = hh[axis]
			out.append([bot, b])
			b[axis] = hh[axis]
	return out.filter(func(p): return (p[1] - p[0]).x > 0.005 and (p[1] - p[0]).y > 0.005 and (p[1] - p[0]).z > 0.005)


# The scene's box colliders that run through an opening are replaced by the
# pieces round it (on the manor's own body). Returns how many were split.
static func _split_colliders(manor, holes: Array) -> int:
	var col: Node = manor.game.scene_root.get_node_or_null("Collision") if manor.game != null and manor.game.get("scene_root") != null else null
	if col == null:
		return 0
	var split := 0
	for b in col.get_children():
		if not (b is StaticBody3D):
			continue
		var sb := b as StaticBody3D
		var shapes := sb.find_children("", "CollisionShape3D", false, false)
		if shapes.size() != 1 or not ((shapes[0] as CollisionShape3D).shape is BoxShape3D):
			continue
		var cs := shapes[0] as CollisionShape3D
		var gx := cs.global_transform
		if not gx.basis.orthonormalized().is_equal_approx(Basis.IDENTITY):
			continue
		var size: Vector3 = (cs.shape as BoxShape3D).size * gx.basis.get_scale()
		var lo := gx.origin - size * 0.5
		var hi := gx.origin + size * 0.5
		var pieces: Array = [[lo, hi]]
		var hit := false
		for h in holes:
			var hb: AABB = h
			# a breach runs down to the ground: its collider cut starts there
			if hb.position.y < 0.1:
				hb = AABB(Vector3(hb.position.x, -0.5, hb.position.z), hb.size + Vector3(0.0, hb.position.y + 0.5, 0.0))
			var next: Array = []
			for p in pieces:
				var r := box_minus(p[0], p[1], hb)
				if r.size() != 1 or not (r[0][0] as Vector3).is_equal_approx(p[0]) or not (r[0][1] as Vector3).is_equal_approx(p[1]):
					hit = true
				next.append_array(r)
			pieces = next
		if not hit:
			continue
		col.remove_child(sb)
		sb.queue_free()
		for p in pieces:
			manor._box(manor.body, p[0], p[1])
		split += 1
	return split


# Reveals through the wall, the breach's lintel and threshold, a frame round
# the new landing window, broken brick at the breach.
static func _dress(manor) -> void:
	var plaster: Material = manor._wood_mat("wall_patch")
	var brick: Material = manor._wood_mat("brick")
	var wood: Material = manor._wood_mat("wood_old")
	var frame_mat: Material = manor._drawn_material("mesh_639")
	var root := Node3D.new()
	root.name = "Breaches"
	manor.add_child(root)
	for o in OPENINGS:
		var hb := box_of(o)
		var ax: int = o.axis
		var other := 2 if ax == 0 else 0
		var w0 := minf(o.wall[0], o.wall[1]) - 0.01
		var w1 := maxf(o.wall[0], o.wall[1]) + 0.01
		var lo := hb.position
		var hi := hb.end
		lo[ax] = w0
		hi[ax] = w1
		var t := 0.03
		var pieces: Array = []
		# jambs (the two sides along the wall), head, sill
		var a := lo
		var b := hi
		b[other] = lo[other] + t
		pieces.append([a, b])
		a = lo
		a[other] = hi[other] - t
		pieces.append([a, hi])
		a = lo
		a.y = hi.y - t
		pieces.append([a, hi])
		if o.kind == "window":
			b = hi
			b.y = lo.y + t
			pieces.append([lo, b])
		for p in pieces:
			_slab(root, p[0], p[1], plaster)
		var out_sign := signf(float(o.wall[1]) - float(o.wall[0]))
		if o.kind == "breach":
			# a timber lintel over the cut and a stone step in it
			var la := lo
			var lb := hi
			la.y = hi.y
			lb.y = hi.y + 0.18
			la[other] -= 0.25
			lb[other] += 0.25
			_slab(root, la, lb, wood)
			var ta := lo
			var tb := hi
			ta.y = 0.0
			tb.y = hb.position.y
			_slab(root, ta, tb, manor._wood_mat("stone_old"))
			# rubble: broken brick both sides of the wall
			var rng := RandomNumberGenerator.new()
			rng.seed = 7311
			for k in 18:
				var side := 1.0 if k % 2 == 0 else -1.0
				var c := hb.get_center()
				c.y = 0.06
				c[ax] = (w1 + 0.35 if side > 0.0 else w0 - 0.35) + rng.randf_range(-0.25, 0.25) * out_sign
				c[other] = rng.randf_range(lo[other] - 0.4, hi[other] + 0.4)
				var sz := Vector3(rng.randf_range(0.12, 0.24), rng.randf_range(0.05, 0.1), rng.randf_range(0.08, 0.14))
				var mi := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = sz
				mi.mesh = bm
				mi.material_override = brick
				root.add_child(mi)
				mi.transform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU).rotated(Vector3(1, 0, 0), rng.randf_range(-0.3, 0.3)), c)
		elif bool(o.get("frame", false)):
			# the same frame the other windows have, proud of the outer face
			var face := maxf(o.wall[0], o.wall[1]) if out_sign > 0.0 else minf(o.wall[0], o.wall[1])
			var f0 := face if out_sign > 0.0 else face - 0.09
			var f1 := face + 0.09 if out_sign > 0.0 else face
			var fw := 0.15
			for side in 4:
				var fa := hb.position
				var fb := hb.end
				fa[ax] = f0
				fb[ax] = f1
				match side:
					0:
						fb[other] = fa[other]
						fa[other] -= fw
						fa.y -= fw
						fb.y += fw
					1:
						fa[other] = fb[other]
						fb[other] += fw
						fa.y -= fw
						fb.y += fw
					2:
						fb.y = fa.y
						fa.y -= fw
					3:
						fa.y = fb.y
						fb.y += fw
				_slab(root, fa, fb, frame_mat)


static func _slab(root: Node3D, lo: Vector3, hi: Vector3, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = (hi - lo).abs()
	mi.mesh = bm
	mi.material_override = m
	root.add_child(mi)
	mi.position = (lo + hi) * 0.5


# The compound wall's gaps (drawn and collided), end caps on the broken ends,
# and the colliders its north and south sides never had. Returns the
# triangles cut.
static func _compound(manor) -> int:
	var mi: MeshInstance3D = manor._drawn(COMPOUND_MESH)
	if mi == null:
		return 0
	var holes: Array = []
	for side in COMPOUND_SIDES:
		for g in side.gaps:
			holes.append(_side_box(side, float(g[0]), float(g[1]), -0.2, COMPOUND_H + 0.2, 0.6))
	var cut := punch_mesh(mi, holes)
	_split_colliders(manor, holes)
	var mat: Material = mi.get_active_material(0)
	var root := Node3D.new()
	root.name = "CompoundGaps"
	manor.add_child(root)
	for side in COMPOUND_SIDES:
		# the pieces of wall between the gaps
		var cuts: Array = [float(side.from)]
		for g in side.gaps:
			cuts.append(float(g[0]))
			cuts.append(float(g[1]))
		cuts.append(float(side.to))
		for k in range(0, cuts.size(), 2):
			var a: float = cuts[k]
			var b: float = cuts[k + 1]
			if b - a < 0.05:
				continue
			if bool(side.collide):
				var bx := _side_box(side, a, b, 0.0, COMPOUND_H, COMPOUND_T)
				manor._box(manor.body, bx.position, bx.end)
		# caps on the broken ends, a little rubble at their feet
		for g in side.gaps:
			for e in [float(g[0]), float(g[1])]:
				var cap := _side_box(side, e - 0.03, e + 0.03, 0.0, COMPOUND_H - 0.05, COMPOUND_T)
				_slab(root, cap.position, cap.end, mat)
	return cut


static func _side_box(side: Dictionary, a: float, b: float, y0: float, y1: float, thick: float) -> AABB:
	var line := float(side.line)
	var lo := Vector3.ZERO
	var hi := Vector3.ZERO
	if int(side.axis) == 2: # runs along x at z = line
		lo = Vector3(a, y0, line - thick * 0.5)
		hi = Vector3(b, y1, line + thick * 0.5)
	else: # runs along z at x = line
		lo = Vector3(line - thick * 0.5, y0, a)
		hi = Vector3(line + thick * 0.5, y1, b)
	return AABB(lo, hi - lo)

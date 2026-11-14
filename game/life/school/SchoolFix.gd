extends RefCounted
# Repairs to the imported school (game/life/SchoolDay.gd calls these):
#
#  * gables(): every classroom's roof is a gable roof whose yard-side end
#    triangle was never modelled, so from the yard you looked straight
#    through into the dark attic ("mái trường lỗi"). A plaster gable wall is
#    built in each triangle, flush behind the class sign.
#  * open_doorway(): the 3A door swings open onto the verandah, but the
#    1 m wainscot band (mesh_488) was one continuous box running across the
#    doorway, so the opening had a half-height wall in it. The band is cut
#    to leave the doorway free to the floor, and the open leaf gets a
#    collider.

const SIGN_SIZE := Vector3(2.65, 0.48, 0.06) # the class sign plates (mesh_491, mesh_499 ... 509)
const SCHOOL_YARD := Vector2(-20.0, -78.0)
const GABLE_BASE := 3.45 # a hair under the top of the ring beam (3.5)
const GABLE_APEX := 4.70 # the roof's underside at the ridge
const SLOPE := 0.31 # rise per metre of the rafters
const FRONT := 0.08 # the gable wall's front face, this far behind the sign's centre plane
const THICK := 0.10

# The wainscot box across lớp 3A's doorway, and the doorway itself.
const WAINSCOT_BOX := AABB(Vector3(-37.95, 0.0, -95.05), Vector3(0.2, 1.2, 12.1))
const DOOR_Z := Vector2(-89.995, -87.995)
const LEAF_CENTRE := Vector3(-36.92, 1.43, -89.89) # the swung-open leaf
const LEAF_SIZE := Vector3(1.78, 2.56, 0.13)


static func gables(game) -> int:
	var wall_mat: Material = null
	var wall := _mesh(game, "mesh_484")
	var wall_col := Color.WHITE
	if wall != null:
		wall_mat = wall.get_active_material(0)
		var cols = (wall.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		if cols is PackedColorArray and not (cols as PackedColorArray).is_empty():
			wall_col = (cols as PackedColorArray)[0] # the plaster's own vertex colour
	var n := 0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for mi in game.scene_root.find_children("mesh_*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var ab: AABB = m.global_transform * m.get_aabb()
		var sz := ab.size
		var thin_z := absf(sz.z - SIGN_SIZE.z) < 0.03 and absf(sz.x - SIGN_SIZE.x) < 0.05
		var thin_x := absf(sz.x - SIGN_SIZE.z) < 0.03 and absf(sz.z - SIGN_SIZE.x) < 0.05
		if not (thin_z or thin_x) or absf(sz.y - SIGN_SIZE.y) > 0.05:
			continue
		var c := ab.get_center()
		var out := Vector3.ZERO
		var along := Vector3.ZERO
		if thin_z:
			out = Vector3(0.0, 0.0, signf(SCHOOL_YARD.y - c.z))
			along = Vector3.RIGHT
		else:
			out = Vector3(signf(SCHOOL_YARD.x - c.x), 0.0, 0.0)
			along = Vector3.BACK
		_gable(st, c, out, along, wall_col)
		n += 1
	if n == 0:
		return 0
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "School gables"
	mi.mesh = st.commit()
	if wall_mat != null:
		mi.material_override = wall_mat
	game.scene_root.add_child(mi)
	return n


# One gable wall: a thin triangular slab centred on `c` (the sign's centre),
# facing `out`, its long side along `along`.
static func _gable(st: SurfaceTool, c: Vector3, out: Vector3, along: Vector3, col: Color) -> void:
	var hw := (GABLE_APEX - GABLE_BASE) / SLOPE
	var f := c - out * FRONT
	var b := c - out * (FRONT + THICK)
	var pts_f := [Vector3(f.x, GABLE_BASE, f.z) - along * hw, Vector3(f.x, GABLE_BASE, f.z) + along * hw, Vector3(f.x, GABLE_APEX, f.z)]
	var pts_b := [Vector3(b.x, GABLE_BASE, b.z) - along * hw, Vector3(b.x, GABLE_BASE, b.z) + along * hw, Vector3(b.x, GABLE_APEX, b.z)]
	st.set_color(col)
	_tri(st, pts_f[0], pts_f[1], pts_f[2], out)
	_tri(st, pts_b[0], pts_b[1], pts_b[2], -out)
	# the underside (seen from the verandah at a steep angle) and the rakes
	_tri(st, pts_f[0], pts_f[1], pts_b[1], Vector3.DOWN)
	_tri(st, pts_f[0], pts_b[1], pts_b[0], Vector3.DOWN)
	for s in 2:
		var i0: int = 0 if s == 0 else 1
		_tri(st, pts_f[i0], pts_f[2], pts_b[2], (pts_f[i0] - pts_f[1 - i0]).normalized() + Vector3.UP)
		_tri(st, pts_f[i0], pts_b[2], pts_b[i0], (pts_f[i0] - pts_f[1 - i0]).normalized() + Vector3.UP)


# One triangle wound so its front face looks along `out`.
static func _tri(st: SurfaceTool, p: Vector3, q: Vector3, r: Vector3, out: Vector3) -> void:
	if (r - p).cross(q - p).dot(out) < 0.0:
		var t := q
		q = r
		r = t
	st.add_vertex(p)
	st.add_vertex(q)
	st.add_vertex(r)


# ------------------------------------------------------------ the 3A doorway

# The MeshInstance3D called `name` (its parent node carries the same name).
static func _mesh(game, name: String) -> MeshInstance3D:
	for mi in game.scene_root.find_children(name, "MeshInstance3D", true, false):
		return mi as MeshInstance3D
	return null


static var _dropped_colour := Color.WHITE


static func open_doorway(game) -> void:
	var band := _mesh(game, "mesh_488")
	if band != null and band.mesh is ArrayMesh:
		var mat: Material = band.get_active_material(0)
		_dropped_colour = Color.WHITE
		if _drop_triangles(band, WAINSCOT_BOX):
			# the two pieces either side of the doorway, the band's own size
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			st.set_color(_dropped_colour) # the removed band's own colour
			_box(st, Vector3(-37.89, 0.059, -94.994), Vector3(-37.85, 1.061, DOOR_Z.x))
			_box(st, Vector3(-37.89, 0.059, DOOR_Z.y), Vector3(-37.85, 1.061, -82.997))
			st.generate_normals()
			var mi := MeshInstance3D.new()
			mi.name = "Lop3A wainscot"
			mi.mesh = st.commit()
			mi.material_override = mat
			game.scene_root.add_child(mi)
	# the open leaf stands on the verandah: solid, like a door
	var body := StaticBody3D.new()
	body.name = "Lop3A door leaf"
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = LEAF_SIZE
	cs.shape = box
	body.add_child(cs)
	body.position = LEAF_CENTRE
	game.scene_root.add_child(body)


# Removes the triangles of `mi` that lie wholly inside `region` (world
# space). Returns whether anything was removed.
static func _drop_triangles(mi: MeshInstance3D, region: AABB) -> bool:
	var mesh := mi.mesh as ArrayMesh
	var xf := mi.global_transform
	var out := ArrayMesh.new()
	var changed := false
	for sfc in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(sfc)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx = arrays[Mesh.ARRAY_INDEX]
		var n: int = idx.size() if idx != null else verts.size()
		var keep := PackedInt32Array()
		for t in range(0, n, 3):
			var ids: Array = []
			for k in 3:
				ids.append(idx[t + k] if idx != null else t + k)
			var inside := true
			for i: int in ids:
				if not region.has_point(xf * verts[i]):
					inside = false
					break
			if inside:
				changed = true
				var cols = arrays[Mesh.ARRAY_COLOR]
				if cols is PackedColorArray and not (cols as PackedColorArray).is_empty():
					_dropped_colour = (cols as PackedColorArray)[ids[0]]
			else:
				keep.append_array(PackedInt32Array(ids))
		if idx == null:
			# unindexed: rebuild the vertex arrays from the kept corners
			var nv := PackedVector3Array()
			for i in keep:
				nv.append(verts[i])
			arrays[Mesh.ARRAY_VERTEX] = nv
			for key in [Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_COLOR]:
				var a = arrays[key]
				if a is PackedVector3Array:
					var nn := PackedVector3Array()
					for i in keep:
						nn.append(a[i])
					arrays[key] = nn
				elif a is PackedVector2Array:
					var nu := PackedVector2Array()
					for i in keep:
						nu.append(a[i])
					arrays[key] = nu
				elif a is PackedColorArray:
					var nc := PackedColorArray()
					for i in keep:
						nc.append(a[i])
					arrays[key] = nc
			arrays[Mesh.ARRAY_TANGENT] = null
		else:
			arrays[Mesh.ARRAY_INDEX] = keep
		if keep.size() >= 3:
			out.add_surface_from_arrays(mesh.surface_get_primitive_type(sfc), arrays)
			out.surface_set_material(sfc, mesh.surface_get_material(sfc))
	if not changed:
		return false
	mi.mesh = out
	return true


# An axis-aligned box between two corners, faces outward.
static func _box(st: SurfaceTool, lo: Vector3, hi: Vector3) -> void:
	var c := (lo + hi) * 0.5
	var h := (hi - lo) * 0.5
	for axis in 3:
		for s: float in [-1.0, 1.0]:
			var n := Vector3.ZERO
			n[axis] = s
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := Vector3.ZERO
			v[(axis + 2) % 3] = 1.0
			var o := c + n * h[axis]
			var du := u * h[(axis + 1) % 3]
			var dv := v * h[(axis + 2) % 3]
			_tri(st, o - du - dv, o + du - dv, o + du + dv, n)
			_tri(st, o - du - dv, o + du + dv, o - du + dv, n)

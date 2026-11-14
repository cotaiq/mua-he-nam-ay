extends RefCounted
# Held meshes for the bought weapons (weapons pass, 2026-09-28), built the
# same way as the other held tools: along +Y, the grip at the origin, so
# SceneRebuilder can hang them in hand_r with the stick's 80° tilt. Shaped
# geometry (a lathed grip, a tapered blade with a ridge, a jointed bamboo
# tube, a forked slingshot), not boxes.


static func _lit(hex: String, rough := 0.7, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(hex)
	m.roughness = rough
	m.metallic = metal
	return m


# A tube along a polyline (one radius per point), capped at both ends.
static func tube(points: PackedVector3Array, radii: PackedFloat32Array, sides: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for i in points.size():
		var t: Vector3
		if i == 0:
			t = (points[1] - points[0]).normalized()
		elif i == points.size() - 1:
			t = (points[i] - points[i - 1]).normalized()
		else:
			t = (points[i + 1] - points[i - 1]).normalized()
		var ref := Vector3.RIGHT if absf(t.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
		var u := t.cross(ref).normalized()
		var v := t.cross(u).normalized()
		var ring: Array = []
		for k in sides:
			var a := TAU * k / sides
			var n := (u * cos(a) + v * sin(a)).normalized()
			ring.append([points[i] + n * radii[i], n])
		rings.append(ring)
	for i in points.size() - 1:
		for k in sides:
			var k2 := (k + 1) % sides
			var q: Array = [rings[i][k], rings[i + 1][k], rings[i + 1][k2], rings[i][k2]]
			for idx: int in [0, 1, 2, 0, 2, 3]:
				st.set_normal(q[idx][1])
				st.add_vertex(q[idx][0])
	for end: int in [0, points.size() - 1]:
		var c := points[end]
		var dn := (points[1] - points[0]).normalized() * (-1.0 if end == 0 else 1.0)
		if end != 0:
			dn = (points[end] - points[end - 1]).normalized()
		for k in sides:
			var k2 := (k + 1) % sides
			var tri: Array = [c, rings[end][k][0], rings[end][k2][0]] if end != 0 else [c, rings[end][k2][0], rings[end][k][0]]
			for pnt: Vector3 in tri:
				st.set_normal(dn)
				st.add_vertex(pnt)
	return st.commit()


static func _mi(mesh: Mesh, mat: Material, name := "") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	if name != "":
		mi.name = name
	return mi


# Kiếm gỗ: a cord-wrapped grip, a round guard, and a tapered double-edged
# wooden blade with a raised central ridge.
static func wooden_sword() -> Node3D:
	var root := Node3D.new()
	root.name = "KiemGo"
	var wood := _lit("#a8784a", 0.55)
	var dark := _lit("#5a3a22", 0.8)
	var cord := _lit("#7e2a22", 0.9)
	root.add_child(_mi(tube(PackedVector3Array([Vector3(0, -0.13, 0), Vector3(0, -0.11, 0), Vector3(0, 0.08, 0)]), PackedFloat32Array([0.026, 0.02, 0.019]), 10), cord))
	root.add_child(_mi(tube(PackedVector3Array([Vector3(0, -0.15, 0), Vector3(0, -0.13, 0)]), PackedFloat32Array([0.028, 0.028]), 10), dark)) # pommel
	var guard := tube(PackedVector3Array([Vector3(0, 0.08, 0), Vector3(0, 0.1, 0)]), PackedFloat32Array([0.06, 0.055]), 16)
	root.add_child(_mi(guard, dark))
	# blade: a lens-shaped cross-section (width w, ridge thickness th) tapering to a point
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 12
	var prev: Array = []
	for i in n + 1:
		var t := float(i) / n
		var y := 0.1 + t * 0.62
		var w := 0.03 * (1.0 - pow(t, 3.0) * 0.85) if t < 0.92 else 0.03 * (1.0 - t) / 0.08 * 0.2
		var th := 0.009 * (1.0 - t * 0.6)
		var ring: Array = [Vector3(-w, y, 0), Vector3(0, y, th), Vector3(w, y, 0), Vector3(0, y, -th)]
		if not prev.is_empty():
			for k in 4:
				var k2 := (k + 1) % 4
				var a: Vector3 = prev[k]
				var b: Vector3 = ring[k]
				var c: Vector3 = ring[k2]
				var d: Vector3 = prev[k2]
				var nrm := (b - a).cross(d - a).normalized()
				for pnt: Vector3 in [a, b, c, a, c, d]:
					st.set_normal(nrm)
					st.add_vertex(pnt)
		prev = ring
	var tip := Vector3(0, 0.75, 0)
	for k in 4:
		var k2 := (k + 1) % 4
		var nrm2 := ((prev[k] as Vector3) - tip).cross((prev[k2] as Vector3) - tip).normalized()
		for pnt: Vector3 in [prev[k], tip, prev[k2]]:
			st.set_normal(-nrm2)
			st.add_vertex(pnt)
	root.add_child(_mi(st.commit(), wood, "Blade"))
	return root


# Gậy tầm vông: a 1.7 m bamboo staff, slightly bowed, with swollen nodes.
static func bamboo_staff() -> Node3D:
	var root := Node3D.new()
	root.name = "GayTamVong"
	var cane := _lit("#b9a25e", 0.45)
	var node_mat := _lit("#8a7440", 0.6)
	var pts := PackedVector3Array()
	var radii := PackedFloat32Array()
	for i in 13:
		var t := float(i) / 12.0
		pts.append(Vector3(sin(t * PI) * 0.02, -0.6 + t * 1.7, 0.0))
		radii.append(0.021 - t * 0.004)
	root.add_child(_mi(tube(pts, radii, 10), cane))
	for i in 7: # nodes every ~25 cm
		var t := 0.04 + float(i) / 6.0 * 0.92
		var y := -0.6 + t * 1.7
		var r := 0.021 - t * 0.004
		root.add_child(_mi(tube(PackedVector3Array([Vector3(sin(t * PI) * 0.02, y - 0.008, 0), Vector3(sin(t * PI) * 0.02, y + 0.008, 0)]), PackedFloat32Array([r * 1.22, r * 1.22]), 10), node_mat))
	return root


# Ná cao su: a forked guava-wood slingshot, two rubber bands and a leather pouch.
static func slingshot() -> Node3D:
	var root := Node3D.new()
	root.name = "NaCaoSu"
	var wood := _lit("#7a5230", 0.7)
	var rubber := _lit("#c8462c", 0.5)
	var leather := _lit("#5b3b24", 0.85)
	root.add_child(_mi(tube(PackedVector3Array([Vector3(0, -0.1, 0), Vector3(0, 0.02, 0), Vector3(0, 0.08, 0)]), PackedFloat32Array([0.017, 0.016, 0.018]), 8), wood))
	for side: float in [-1.0, 1.0]:
		root.add_child(_mi(tube(PackedVector3Array([Vector3(0, 0.07, 0), Vector3(0.035 * side, 0.12, 0), Vector3(0.055 * side, 0.18, 0), Vector3(0.058 * side, 0.21, 0)]), PackedFloat32Array([0.015, 0.013, 0.011, 0.01]), 8), wood))
		root.add_child(_mi(tube(PackedVector3Array([Vector3(0.058 * side, 0.2, 0), Vector3(0.03 * side, 0.19, -0.1), Vector3(0.012 * side, 0.18, -0.16)]), PackedFloat32Array([0.004, 0.004, 0.004]), 5), rubber))
	root.add_child(_mi(tube(PackedVector3Array([Vector3(-0.016, 0.18, -0.165), Vector3(0, 0.178, -0.17), Vector3(0.016, 0.18, -0.165)]), PackedFloat32Array([0.009, 0.012, 0.009]), 6), leather, "Pouch"))
	return root


# Quạt Ba Tiêu: a giant banana leaf on a woody stalk, a metre long. The blade is
# a two-sided sheet along +Y (grip at the origin): a stiff midrib, the lateral
# veins as gentle ripples, the edges drooping and torn into a few ragged splits
# the way a banana leaf tears in the wind. Vertex colour darkens the rim.
static func quat_ba_tieu() -> Node3D:
	var root := Node3D.new()
	root.name = "QuatBaTieu"
	var stalk := _lit("#7d9a3c", 0.6)
	var rib := _lit("#a6bf58", 0.55)
	root.add_child(_mi(tube(PackedVector3Array([Vector3(0, -0.16, 0), Vector3(0, 0.0, 0), Vector3(0, 0.2, 0)]), PackedFloat32Array([0.022, 0.018, 0.015]), 8), stalk, "Stalk"))
	var leaf := StandardMaterial3D.new()
	leaf.albedo_color = Color.WHITE
	leaf.vertex_color_use_as_albedo = true
	leaf.roughness = 0.85
	leaf.metallic_specular = 0.15
	leaf.cull_mode = BaseMaterial3D.CULL_DISABLED
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := 14
	var cols := 8 # per half: the blade is 2 * cols strips wide
	var y0 := 0.14
	var y1 := 1.0
	var grid: Array = []
	for i in rows + 1:
		var t := float(i) / rows
		var y := lerpf(y0, y1, t)
		var half := 0.30 * sin(clampf(t, 0.0, 1.0) * PI * 0.92 + 0.12) * (1.0 - 0.25 * t) # widest about 40%
		var line: Array = []
		for j in 2 * cols + 1:
			var u := float(j - cols) / cols # -1 .. 1 across
			var x := u * half
			# the leaf cups down towards the rim, ripples run along the veins, and the
			# tip is curled back a little
			var z := -0.09 * u * u * (0.4 + t) + 0.012 * sin(t * 22.0 + absf(u) * 3.0) * absf(u) - 0.05 * pow(t, 3.0)
			var shade := lerpf(1.0, 0.72, absf(u)) * lerpf(0.92, 1.0, t)
			var col := Color(0.20 * shade, 0.46 * shade, 0.10 * shade)
			line.append([Vector3(x, y, z), col, u])
		grid.append(line)
	# ragged splits: a few strips along the rim are left out over a stretch of rows
	var splits := [[3, 7, 1], [6, 10, 14], [8, 12, 0], [9, 13, 15]] # [row from, row to, column]
	for i in rows:
		for j in 2 * cols:
			var gap := false
			for sp: Array in splits:
				if i >= int(sp[0]) and i < int(sp[1]) and j == int(sp[2]):
					gap = true
			if gap:
				continue
			var a: Array = grid[i][j]
			var b: Array = grid[i + 1][j]
			var c: Array = grid[i + 1][j + 1]
			var d: Array = grid[i][j + 1]
			for v: Array in [a, c, b, a, d, c]: # wound so the smoothed normals face -Z, the shaded side of a leaf held up
				st.set_color(v[1])
				st.set_smooth_group(0) # one smooth sheet, not facets
				st.add_vertex(v[0])
	st.generate_normals()
	root.add_child(_mi(st.commit(), leaf, "Leaf"))
	# the midrib: a paler rod up the middle of the leaf, thinning to the tip
	var rp := PackedVector3Array()
	var rr := PackedFloat32Array()
	for i in 8:
		var t := float(i) / 7.0
		rp.append(Vector3(0, lerpf(0.14, 0.98, t), 0.006 - 0.05 * pow(t, 3.0)))
		rr.append(lerpf(0.014, 0.004, t))
	root.add_child(_mi(tube(rp, rr, 6), rib, "Midrib"))
	return root

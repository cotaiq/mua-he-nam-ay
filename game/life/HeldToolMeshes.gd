extends RefCounted
# Meshes for the hand-held tools (can_cau, cung, cuoc, binh_tuoi),
# extracted from SceneRebuilder. Materials are passed in so the caller can
# use SceneRebuilder's realism-aware _lit_material. tube_mesh is also used
# by Archery (the strung bow) and Herbs (orchid sprays).


static func metal_material(color_hex: String, metallic: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color_hex)
	m.metallic = metallic
	m.roughness = rough
	return m


# A tube mesh (a circular cross-section extruded along `points`, one radius
# per point) — used for the bow's curved limb and the watering can's handle,
# where a single tapered CylinderMesh can't bend. Godot's front face is the
# clockwise winding (Task brief note), so triangles are wound accordingly.
static func tube_mesh(points: PackedVector3Array, radii: PackedFloat32Array, sides: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	for i in points.size():
		var tangent: Vector3
		if i == 0:
			tangent = (points[1] - points[0]).normalized()
		elif i == points.size() - 1:
			tangent = (points[i] - points[i - 1]).normalized()
		else:
			tangent = (points[i + 1] - points[i - 1]).normalized()
		var up := Vector3.UP
		if absf(tangent.dot(up)) > 0.95:
			up = Vector3.RIGHT
		var right := tangent.cross(up).normalized()
		up = right.cross(tangent).normalized()
		var ring: Array = []
		var r: float = radii[i]
		for j in sides:
			var ang := TAU * float(j) / float(sides)
			ring.append(points[i] + (right * cos(ang) + up * sin(ang)) * r)
		rings.append(ring)
	for i in rings.size() - 1:
		for j in sides:
			var j2 := (j + 1) % sides
			var a: Vector3 = rings[i][j]
			var b: Vector3 = rings[i][j2]
			var c: Vector3 = rings[i + 1][j]
			var d: Vector3 = rings[i + 1][j2]
			st.add_vertex(a)
			st.add_vertex(b)
			st.add_vertex(c)
			st.add_vertex(b)
			st.add_vertex(d)
			st.add_vertex(c)
	st.generate_normals()
	return st.commit()


# Tapered bamboo fishing rod, 2.4 m — a fixed 0.6 m butt (0.3 m of grip
# below the hand attach point), then a chain of ROD_JOINTS "Bend<i>" joints
# up to a "Tip" marker, so Fishing.gd can really bend the rod (each joint
# rotates a share of the bend about its local X) and hang the line from its
# tip (3b Task 3).
const ROD_JOINTS := 7


static func rod(mat: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "CanCau"
	var butt := CylinderMesh.new()
	butt.top_radius = 0.0145
	butt.bottom_radius = 0.018
	butt.height = 0.6
	butt.radial_segments = 8
	var butt_mi := MeshInstance3D.new()
	butt_mi.mesh = butt
	butt_mi.material_override = mat
	butt_mi.position = Vector3(0.0, 0.0, 0.0)
	root.add_child(butt_mi)
	var seg_len := 1.8 / float(ROD_JOINTS)
	var parent: Node3D = root
	var y0 := 0.3
	for i in ROD_JOINTS:
		var joint := Node3D.new()
		joint.name = "Bend%d" % i
		joint.position = Vector3(0.0, y0 if i == 0 else seg_len, 0.0)
		parent.add_child(joint)
		var seg := CylinderMesh.new()
		seg.bottom_radius = lerpf(0.0145, 0.004, float(i) / float(ROD_JOINTS))
		seg.top_radius = lerpf(0.0145, 0.004, float(i + 1) / float(ROD_JOINTS))
		seg.height = seg_len + 0.01 # a hair of overlap hides the joint seam when bent
		seg.radial_segments = 8
		var mi := MeshInstance3D.new()
		mi.mesh = seg
		mi.material_override = mat
		mi.position = Vector3(0.0, seg_len * 0.5, 0.0)
		joint.add_child(mi)
		parent = joint
	var tip := Node3D.new()
	tip.name = "Tip"
	tip.position = Vector3(0.0, seg_len, 0.0)
	parent.add_child(tip)
	# rotation is driven every frame by HeldToolModifier (grip + carry pose,
	# 2026-09-27) once equipped: (65, 0, 10) while fishing/idle-in-hand
	# ("use"), tipped back over the shoulder ("carry") while just walking.
	return root


# Curved bamboo bow limb (a tube arcing away from a straight string) plus
# the taut string itself.
static func bow(limb_mat: Material, string_mat: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "CungTre"
	var n := 13
	var points := PackedVector3Array()
	var radii := PackedFloat32Array()
	for i in n:
		var t := (float(i) / float(n - 1)) * 2.0 - 1.0
		var y := t * 0.45
		var bend := (1.0 - t * t) * 0.1
		points.append(Vector3(0.0, y, -bend))
		radii.append(lerpf(0.006, 0.013, 1.0 - absf(t)))
	var limb := MeshInstance3D.new()
	limb.mesh = tube_mesh(points, radii, 7)
	limb.material_override = limb_mat
	root.add_child(limb)
	var string_mesh := CylinderMesh.new()
	string_mesh.top_radius = 0.0015
	string_mesh.bottom_radius = 0.0015
	string_mesh.height = points[0].distance_to(points[n - 1])
	var string_mi := MeshInstance3D.new()
	string_mi.mesh = string_mesh
	string_mi.material_override = string_mat
	root.add_child(string_mi)
	root.rotation_degrees = Vector3(8.0, 0.0, 0.0)
	return root


# A wooden handle and a flat iron blade, angled like a hoe head.
static func hoe(handle_mat: Material, blade_mat: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "Cuoc"
	var handle := CylinderMesh.new()
	handle.top_radius = 0.014
	handle.bottom_radius = 0.014
	handle.height = 0.85
	var handle_mi := MeshInstance3D.new()
	handle_mi.mesh = handle
	handle_mi.material_override = handle_mat
	root.add_child(handle_mi)
	var blade := BoxMesh.new()
	blade.size = Vector3(0.16, 0.012, 0.2)
	var blade_mi := MeshInstance3D.new()
	blade_mi.mesh = blade
	blade_mi.material_override = blade_mat
	blade_mi.position = Vector3(0.0, -handle.height / 2.0 - 0.06, 0.0)
	blade_mi.rotation_degrees = Vector3(75.0, 0.0, 0.0)
	root.add_child(blade_mi)
	# rotation is driven every frame by HeldToolModifier, same as the rod.
	return root


# A galvanised body, an angled spout with a rose, and a small loop handle
# (a tube arc) on top.
static func watering_can(can_material: Material, accent_mat: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "BinhTuoi"
	var body := CylinderMesh.new()
	body.top_radius = 0.085
	body.bottom_radius = 0.1
	body.height = 0.2
	var body_mi := MeshInstance3D.new()
	body_mi.mesh = body
	body_mi.material_override = can_material
	root.add_child(body_mi)
	var spout := CylinderMesh.new()
	spout.top_radius = 0.008
	spout.bottom_radius = 0.016
	spout.height = 0.26
	var spout_mi := MeshInstance3D.new()
	spout_mi.mesh = spout
	spout_mi.material_override = can_material
	spout_mi.position = Vector3(0.13, 0.06, 0.0)
	spout_mi.rotation_degrees = Vector3(0.0, 0.0, 55.0)
	root.add_child(spout_mi)
	var rose := CylinderMesh.new()
	rose.top_radius = 0.022
	rose.bottom_radius = 0.022
	rose.height = 0.012
	var rose_mi := MeshInstance3D.new()
	rose_mi.mesh = rose
	rose_mi.material_override = accent_mat
	rose_mi.position = spout_mi.position + Vector3(cos(deg_to_rad(35.0)), sin(deg_to_rad(35.0)), 0.0) * 0.13
	rose_mi.rotation_degrees = Vector3(0.0, 0.0, 55.0 + 90.0)
	root.add_child(rose_mi)
	var n := 9
	var points := PackedVector3Array()
	var radii := PackedFloat32Array()
	for i in n:
		var t := float(i) / float(n - 1)
		var ang := lerpf(deg_to_rad(20.0), deg_to_rad(160.0), t) # an arch over the top (200..340 sank it inside the body)
		points.append(Vector3(cos(ang) * 0.09, 0.1 + sin(ang) * 0.09, 0.0))
		radii.append(0.006)
	var handle_mi := MeshInstance3D.new()
	handle_mi.mesh = tube_mesh(points, radii, 6)
	handle_mi.material_override = accent_mat
	root.add_child(handle_mi)
	root.rotation_degrees = Vector3(15.0, 0.0, 70.0)
	return root

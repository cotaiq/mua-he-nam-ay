extends RefCounted
# Procedural resort props for WorldCoast.gd: bungalows (stilts + thatch roof
# + box collider), a tiled pool (reusing shaders/realism_water.gdshader), a
# wooden pier (planks + a box collider) and a swinging gate. All geometry is
# built from primitive meshes -- no external assets required, matching the
# style RealismMountains.gd uses for its own procedural scenery.

const WATER_SHADER := "res://shaders/realism_water.gdshader"
const WATER_NORMAL_TEX := "res://assets/textures/water_normal.png"

const ROOF_COLOR := Color(0.42, 0.32, 0.16)
const WALL_COLOR := Color(0.78, 0.68, 0.5)
const DECK_COLOR := Color(0.5, 0.36, 0.2)
const STILT_COLOR := Color(0.32, 0.24, 0.15)
const SAIL_COLORS := [Color(0.85, 0.22, 0.2), Color(0.95, 0.85, 0.3), Color(0.2, 0.5, 0.75)]
const LOUNGER_COLOR := Color(0.88, 0.82, 0.68)
const POST_COLOR := Color(0.55, 0.45, 0.3)

static var _water_shader: Shader
static var _water_normal: Texture2D


static func _pool_water_material() -> ShaderMaterial:
	if _water_shader == null and ResourceLoader.exists(WATER_SHADER):
		_water_shader = load(WATER_SHADER)
	if _water_normal == null and ResourceLoader.exists(WATER_NORMAL_TEX):
		_water_normal = load(WATER_NORMAL_TEX)
	var m := ShaderMaterial.new()
	m.shader = _water_shader
	if _water_normal != null:
		m.set_shader_parameter("water_normal", _water_normal)
	m.set_shader_parameter("shallow_color", Color(0.22, 0.55, 0.62))
	m.set_shader_parameter("deep_color", Color(0.04, 0.18, 0.24))
	m.set_shader_parameter("scatter_color", Color(0.05, 0.22, 0.28)) # clear pool water
	m.set_shader_parameter("absorb", Vector3(0.45, 0.09, 0.06))
	preload("res://game/world/WaterSystem.gd").register(m)
	return m


static func _mat(c: Color, rough: float = 0.75) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


# ------------------------------------------------------------ bungalow

# base: the pad's world position (lot.x, lot.y, lot.z); w/d: footprint in
# metres; yaw: facing (radians); floors: 1-2 (each ~2.6 m).
static func build_bungalow(parent: Node3D, base: Vector3, yaw: float, w: float, d: float, floors: int, ground_y: float) -> void:
	var root := Node3D.new()
	root.name = "Bungalow"
	root.position = base
	root.rotation.y = yaw
	parent.add_child(root)

	var floor_n: int = clampi(floors, 1, 2)
	var wall_h := 2.4 * float(floor_n)
	var stilt_h: float = maxf(0.4, base.y - ground_y)

	# stilts at the 4 corners, inset 0.5 m
	var corners: Array[Vector2] = [
		Vector2(w * 0.5 - 0.5, d * 0.5 - 0.5), Vector2(-(w * 0.5 - 0.5), d * 0.5 - 0.5),
		Vector2(w * 0.5 - 0.5, -(d * 0.5 - 0.5)), Vector2(-(w * 0.5 - 0.5), -(d * 0.5 - 0.5)),
	]
	var stilt_mat := _mat(STILT_COLOR, 0.9)
	for c: Vector2 in corners:
		var stilt := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.14
		cyl.bottom_radius = 0.17
		cyl.height = stilt_h
		stilt.mesh = cyl
		stilt.material_override = stilt_mat
		stilt.position = Vector3(c.x, -stilt_h * 0.5, c.y)
		root.add_child(stilt)

	# floor slab
	var slab := MeshInstance3D.new()
	var slab_box := BoxMesh.new()
	slab_box.size = Vector3(w, 0.18, d)
	slab.mesh = slab_box
	slab.material_override = _mat(DECK_COLOR, 0.85)
	slab.position = Vector3(0.0, 0.09, 0.0)
	root.add_child(slab)

	# walls (low, open-air bungalow look) + roof, one per floor
	var wall_mat := _mat(WALL_COLOR, 0.8)
	var roof_mat := _mat(ROOF_COLOR, 0.95)
	for fl in floor_n:
		var fy := 0.18 + float(fl) * 2.4
		var wall := MeshInstance3D.new()
		var wbox := BoxMesh.new()
		wbox.size = Vector3(w * 0.92, 2.0, d * 0.92)
		wall.mesh = wbox
		wall.material_override = wall_mat
		wall.position = Vector3(0.0, fy + 1.0, 0.0)
		root.add_child(wall)

	var roof_y := 0.18 + float(floor_n) * 2.4
	var roof := MeshInstance3D.new()
	roof.mesh = _pyramid_mesh(w * 0.62, d * 0.62, 1.6)
	roof.material_override = roof_mat
	roof.position = Vector3(0.0, roof_y, 0.0)
	root.add_child(roof)

	var body := StaticBody3D.new()
	body.name = "Bungalow collider"
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(w, wall_h + 0.2, d)
	cs.shape = box
	cs.position = Vector3(0.0, 0.18 + wall_h * 0.5, 0.0)
	body.add_child(cs)
	root.add_child(body)


static func _pyramid_mesh(w: float, d: float, h: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := w * 0.5
	var hd := d * 0.5
	var apex := Vector3(0.0, h, 0.0)
	var corners: Array[Vector3] = [
		Vector3(-hw, 0.0, -hd), Vector3(hw, 0.0, -hd), Vector3(hw, 0.0, hd), Vector3(-hw, 0.0, hd),
	]
	for i in 4:
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		var nrm := (b - a).cross(apex - a).normalized()
		st.set_normal(nrm)
		st.set_uv(Vector2(0.0, 0.0))
		st.add_vertex(a)
		st.set_normal(nrm)
		st.set_uv(Vector2(1.0, 0.0))
		st.add_vertex(b)
		st.set_normal(nrm)
		st.set_uv(Vector2(0.5, 1.0))
		st.add_vertex(apex)
	return st.commit()


# ------------------------------------------------------------ pool

static func build_pool(parent: Node3D, center: Vector3, yaw: float, size: Vector2 = Vector2(6.0, 4.0)) -> void:
	var root := Node3D.new()
	root.name = "Pool"
	root.position = center
	root.rotation.y = yaw
	parent.add_child(root)

	var deck := MeshInstance3D.new()
	var deck_box := BoxMesh.new()
	deck_box.size = Vector3(size.x + 1.2, 0.2, size.y + 1.2)
	deck.mesh = deck_box
	deck.material_override = _mat(Color(0.82, 0.79, 0.72), 0.6)
	deck.position = Vector3(0.0, -0.1, 0.0)
	root.add_child(deck)

	var basin := MeshInstance3D.new()
	var basin_box := BoxMesh.new()
	basin_box.size = Vector3(size.x, 1.0, size.y)
	basin.mesh = basin_box
	basin.material_override = _mat(Color(0.55, 0.58, 0.6), 0.7)
	basin.position = Vector3(0.0, -0.55, 0.0)
	root.add_child(basin)

	var water := MeshInstance3D.new()
	var water_plane := PlaneMesh.new()
	water_plane.size = size * 0.94
	water.mesh = water_plane
	water.material_override = _pool_water_material()
	water.position = Vector3(0.0, -0.12, 0.0)
	root.add_child(water)


# ------------------------------------------------------------ pier

# p0/p1: world XZ endpoints (meta.resorts[].pier, real data -- 2 points, the
# beach end and ~130 m out to sea); width: meta pier_width. The deck sits at
# a fixed freeboard above sea level; each post's length is sampled per-post
# against the real sea floor (terrain.height at that post's world XZ), so
# posts lengthen realistically as the pier goes out over deeper water,
# instead of a fixed nominal length.
static func build_pier(parent: Node3D, terrain, p0: Vector2, p1: Vector2, width: float) -> void:
	var length: float = p0.distance_to(p1)
	if length < 0.5:
		return
	var dir: Vector2 = (p1 - p0) / length
	var anchor_y: float = terrain.height(p0.x, p0.y)
	var root := Node3D.new()
	root.name = "Pier"
	root.position = Vector3(p0.x, anchor_y, p0.y)
	var yaw := atan2(dir.x, dir.y)
	root.rotation.y = yaw
	parent.add_child(root)

	var deck_y := 1.1
	var deck := MeshInstance3D.new()
	var deck_box := BoxMesh.new()
	deck_box.size = Vector3(width, 0.16, length)
	deck.mesh = deck_box
	deck.material_override = _mat(DECK_COLOR, 0.85)
	deck.position = Vector3(0.0, deck_y, length * 0.5)
	root.add_child(deck)

	var post_mat := _mat(POST_COLOR, 0.9)
	var seg := 4.0
	var n_segs: int = maxi(2, int(length / seg))
	for i in n_segs + 1:
		var t: float = float(i) / float(n_segs)
		var pz := t * length
		var world_xz: Vector2 = p0 + dir * pz
		var floor_h: float = terrain.height(world_xz.x, world_xz.y)
		# deck sits at anchor_y + deck_y (world space); the post spans from
		# there down to the real sea floor at this world XZ.
		var post_top_world: float = anchor_y + deck_y
		var post_len: float = maxf(0.4, post_top_world - floor_h)
		for side: float in [-1.0, 1.0]:
			var post := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.12
			cyl.bottom_radius = 0.14
			cyl.height = post_len
			post.mesh = cyl
			post.material_override = post_mat
			# local Y: the deck's local Y is deck_y; the post's local top
			# should meet the deck's underside, so centre it half its own
			# length below deck_y (root's own Y already equals anchor_y).
			post.position = Vector3(side * (width * 0.5 - 0.15), deck_y - post_len * 0.5, pz)
			root.add_child(post)

	var body := StaticBody3D.new()
	body.name = "Pier deck collider"
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(width, 0.3, length)
	cs.shape = box
	cs.position = Vector3(0.0, deck_y, length * 0.5)
	body.add_child(cs)
	root.add_child(body)


# ------------------------------------------------------------ beach furniture

static func build_umbrella(parent: Node3D, pos: Vector3, yaw: float, scale: float, seed_id: String) -> void:
	var root := Node3D.new()
	root.name = "Umbrella_" + seed_id
	root.position = pos
	root.rotation.y = yaw
	root.scale = Vector3.ONE * clampf(scale, 0.6, 1.6)
	parent.add_child(root)

	var pole := MeshInstance3D.new()
	var pole_cyl := CylinderMesh.new()
	pole_cyl.top_radius = 0.04
	pole_cyl.bottom_radius = 0.05
	pole_cyl.height = 2.2
	pole.mesh = pole_cyl
	pole.material_override = _mat(STILT_COLOR, 0.8)
	pole.position = Vector3(0.0, 1.1, 0.0)
	root.add_child(pole)

	var canopy := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.02
	cone.bottom_radius = 1.3
	cone.height = 0.7
	canopy.mesh = cone
	var col: Color = SAIL_COLORS[hash(seed_id) % SAIL_COLORS.size()]
	canopy.material_override = _mat(col, 0.6)
	canopy.position = Vector3(0.0, 2.1, 0.0)
	root.add_child(canopy)


static func build_lounger(parent: Node3D, pos: Vector3, yaw: float, scale: float, seed_id: String) -> void:
	var root := Node3D.new()
	root.name = "Lounger_" + seed_id
	root.position = pos
	root.rotation.y = yaw
	root.scale = Vector3.ONE * clampf(scale, 0.6, 1.6)
	parent.add_child(root)

	var mat := _mat(LOUNGER_COLOR, 0.7)
	var base := MeshInstance3D.new()
	var base_box := BoxMesh.new()
	base_box.size = Vector3(0.65, 0.1, 1.9)
	base.mesh = base_box
	base.material_override = mat
	base.position = Vector3(0.0, 0.25, -0.3)
	root.add_child(base)

	var back := MeshInstance3D.new()
	var back_box := BoxMesh.new()
	back_box.size = Vector3(0.65, 0.1, 0.7)
	back.mesh = back_box
	back.material_override = mat
	back.position = Vector3(0.0, 0.45, -1.35)
	back.rotation.x = deg_to_rad(-35.0)
	root.add_child(back)

	for lx: float in [-0.28, 0.28]:
		for lz: float in [-1.0, 0.5]:
			var leg := MeshInstance3D.new()
			var leg_box := BoxMesh.new()
			leg_box.size = Vector3(0.06, 0.25, 0.06)
			leg.mesh = leg_box
			leg.material_override = mat
			leg.position = Vector3(lx, 0.12, lz)
			root.add_child(leg)


# ------------------------------------------------------------ gate

# Returns {"area": Area3D, "leaf_l": Node3D, "leaf_r": Node3D} for the
# caller (WorldCoast.gd) to wire proximity toggling and to animate later.
static func build_gate(parent: Node3D, pos: Vector3, yaw: float, open: bool) -> Dictionary:
	var root := Node3D.new()
	root.name = "Gate"
	root.position = pos
	root.rotation.y = yaw
	parent.add_child(root)

	var post_mat := _mat(STILT_COLOR, 0.85)
	for side: float in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.09
		cyl.bottom_radius = 0.09
		cyl.height = 2.0
		post.mesh = cyl
		post.material_override = post_mat
		post.position = Vector3(side * 1.6, 1.0, 0.0)
		root.add_child(post)

	var leaves: Array[Node3D] = []
	var leaf_mat := _mat(Color(0.36, 0.27, 0.16), 0.8)
	for side: float in [-1.0, 1.0]:
		var hinge := Node3D.new()
		hinge.name = "Leaf_%s" % ("L" if side < 0.0 else "R")
		hinge.position = Vector3(side * 0.1, 0.0, 0.0)
		root.add_child(hinge)
		var leaf := MeshInstance3D.new()
		var leaf_box := BoxMesh.new()
		leaf_box.size = Vector3(1.4, 1.7, 0.06)
		leaf.mesh = leaf_box
		leaf.material_override = leaf_mat
		leaf.position = Vector3(side * 0.7, 1.0, 0.0)
		hinge.add_child(leaf)
		leaves.append(hinge)
		hinge.rotation.y = _gate_open_angle(side, open)

	var area := Area3D.new()
	area.name = "Trigger"
	area.collision_layer = 0
	area.collision_mask = 1 # the player CharacterBody3D uses the default layer (1)
	var acs := CollisionShape3D.new()
	var abox := BoxShape3D.new()
	abox.size = Vector3(5.0, 3.0, 5.0)
	acs.shape = abox
	area.add_child(acs)
	root.add_child(area)

	# A real blocking collider across the gate opening: disabled (passable)
	# while open, enabled (blocks) while closed. Spans between the two posts
	# rather than following each leaf, so there's nothing to keep in sync
	# between a leaf's swing angle and its own collider (the leaves stay
	# visual-only, as before).
	var blocker_body := StaticBody3D.new()
	blocker_body.name = "Gate blocker"
	var blocker_cs := CollisionShape3D.new()
	var blocker_box := BoxShape3D.new()
	blocker_box.size = Vector3(3.0, 2.0, 0.2)
	blocker_cs.shape = blocker_box
	blocker_cs.position = Vector3(0.0, 1.0, 0.0)
	blocker_cs.disabled = open
	blocker_body.add_child(blocker_cs)
	root.add_child(blocker_body)

	return {"area": area, "leaf_l": leaves[0], "leaf_r": leaves[1], "blocker": blocker_cs}


static func _gate_open_angle(side: float, open: bool) -> float:
	if not open:
		return 0.0
	return deg_to_rad(100.0) * (1.0 if side < 0.0 else -1.0)


static func set_gate_open(gate: Dictionary, open: bool) -> void:
	for key: String in ["leaf_l", "leaf_r"]:
		var hinge: Node3D = gate.get(key, null)
		if hinge == null or not is_instance_valid(hinge):
			continue
		var side := -1.0 if key == "leaf_l" else 1.0
		var target := _gate_open_angle(side, open)
		var tree := hinge.get_tree()
		if tree != null:
			var tw := tree.create_tween()
			tw.tween_property(hinge, "rotation:y", target, 0.6).set_trans(Tween.TRANS_SINE)
		else:
			hinge.rotation.y = target
	var blocker: CollisionShape3D = gate.get("blocker", null)
	if blocker != null and is_instance_valid(blocker):
		blocker.disabled = open

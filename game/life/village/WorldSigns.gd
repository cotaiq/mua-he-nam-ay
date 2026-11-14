extends RefCounted
# The village's shop, classroom and landmark names used to float over their
# buildings as billboards, turning with the camera and sinking into the roofs
# ("biển hiệu sao cứ phải xoay theo góc nhìn? lệch hết vào"). mount() makes
# each one a real signboard: a painted board with the name on it, fixed to
# the facade that faces the street (the shops, the manor) or the school yard
# (the classrooms). The facade is found with a ray from the street side at
# the sign's height; the board hangs just in front of what it hits.

const VillageNav = preload("res://game/life/npc/VillageNav.gd")
const SCHOOL_YARD := Vector2(-20.0, -78.0)
const PIXEL := 0.0042 # the letters are ~0.27 m tall at font size 64
const MARGIN := Vector2(0.22, 0.12)


# items: SceneRebuilder.world_labels ({node, range, kind}). Returns how many
# were mounted on a wall (the rest stand where they were, still fixed).
static func mount(game, items: Array) -> int:
	var space: PhysicsDirectSpaceState3D = game.get_viewport().world_3d.direct_space_state
	var boards := _board_meshes(game)
	var n := 0
	for item: Dictionary in items:
		var label: Label3D = item.node
		var kind := str(item.get("kind", ""))
		var p := label.global_position
		label.visible = true
		item["mounted"] = true
		if kind == "summit":
			# a name board on the flag pole, facing down to the valley,
			# lettered on both sides
			var o := Vector3(-p.x, 0.0, -p.z).normalized()
			var at := p - Vector3(0.0, 1.6, 0.0) + o * 0.09
			_board(game, label, at, o, true)
			n += 1
			continue
		var out := _facing(kind, Vector2(p.x, p.z))
		var o3 := Vector3(out.x, 0.0, out.y)
		var at := p
		var board := _board_near(boards, p, o3)
		if board.size != Vector3.ZERO:
			# an empty board already hangs there (the classrooms' door
			# boards): letter it
			at = board.get_center()
			at += o3 * (absf(o3.x) * board.size.x + absf(o3.z) * board.size.z) * 0.5
			_letter(label, at + o3 * 0.012, o3, board.size.y * 0.8, maxf(board.size.x, board.size.z) * 0.92)
			n += 1
			continue
		# rays over the whole board's face: it hangs in front of whatever
		# stands out furthest there (an eave, a gable, the wall)
		var font: Font = label.font if label.font != null else ThemeDB.fallback_font
		var half := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, -1, label.font_size) * PIXEL * 0.5 + MARGIN
		var side := Vector3(o3.z, 0.0, -o3.x)
		var near := INF
		for i in 5:
			for j in 3:
				var off := side * half.x * (float(i) - 2.0) * 0.5 + Vector3(0.0, half.y * (float(j) - 1.0), 0.0)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + off + o3 * 9.0, p + off - o3 * 4.0, 1))
				if not hit.is_empty():
					near = minf(near, ((p + off + o3 * 9.0) - (hit.position as Vector3)).length())
		if near < INF:
			at = p + o3 * (9.0 - near + 0.07)
			n += 1
		var hang := 0.0
		if kind == "shop":
			# the stalls' fronts are open under the eave: the board hangs
			# from the eave beam, just under it, over the counter
			hang = 0.2
			at.y = p.y - 0.15 - half.y
		_board(game, label, at, o3, false, hang)
	return n


# Small flat meshes (sign boards) in the village, as world AABBs.
static func _board_meshes(game) -> Array:
	var out: Array = []
	for mi in game.scene_root.find_children("", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null or not m.is_visible_in_tree():
			continue
		var ab: AABB = m.global_transform * m.get_aabb()
		var thin := minf(ab.size.x, ab.size.z)
		var wide := maxf(ab.size.x, ab.size.z)
		if thin < 0.2 and wide > 0.6 and wide < 3.0 and ab.size.y > 0.2 and ab.size.y < 1.0:
			out.append(ab)
	return out


static func _board_near(boards: Array, p: Vector3, o3: Vector3) -> AABB:
	var best := AABB()
	var bd := 1.3
	for ab: AABB in boards:
		var c := ab.get_center()
		var d := Vector2(c.x - p.x, c.z - p.z).length()
		# facing the right way: thin along `out`
		var thin_along := absf(o3.x) * ab.size.x + absf(o3.z) * ab.size.z
		if d < bd and absf(c.y - p.y) < 0.9 and thin_along < 0.2:
			bd = d
			best = ab
	return best


# The label fitted onto an existing board (height h, width w) at `at`.
static func _letter(label: Label3D, at: Vector3, out: Vector3, h: float, w: float) -> void:
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.shaded = true
	label.double_sided = false
	label.outline_size = 0
	label.no_depth_test = false
	label.modulate = Color(0.95, 0.9, 0.72)
	var font: Font = label.font if label.font != null else ThemeDB.fallback_font
	var size := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, -1, label.font_size)
	label.pixel_size = minf(h / maxf(size.y, 1.0), w / maxf(size.x, 1.0))
	label.global_transform = Transform3D(Basis(Vector3.UP, atan2(out.x, out.z)), at)
	label.visibility_range_end = 60.0


# The way a sign looks out: to the school yard for a classroom, else to the
# nearest village road; snapped to the village's axes (every building there
# is square to them).
static func _facing(kind: String, p: Vector2) -> Vector2:
	var d := SCHOOL_YARD - p if kind == "classroom" else _nearest_road(p) - p
	if absf(d.x) > absf(d.y):
		return Vector2(signf(d.x), 0.0)
	return Vector2(0.0, signf(d.y) if d.y != 0.0 else 1.0)


static func _nearest_road(p: Vector2) -> Vector2:
	var best := p + Vector2(0.0, 1.0)
	var bd := INF
	for road: Array in VillageNav.ROADS:
		var pts: Array = road[2]
		for i in pts.size() - 1:
			var a := Vector2(float(pts[i][0]), float(pts[i][1]))
			var b := Vector2(float(pts[i + 1][0]), float(pts[i + 1][1]))
			var c := Geometry2D.get_closest_point_to_segment(p, a, b)
			if c.distance_to(p) < bd:
				bd = c.distance_to(p)
				best = c
	return best


# The label, no longer a billboard, painted on a framed board facing `out`.
static func _board(game, label: Label3D, at: Vector3, out: Vector3, both_sides: bool, hang := 0.0) -> void:
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.pixel_size = PIXEL
	label.shaded = true
	label.double_sided = false
	label.outline_size = 0
	label.fixed_size = false
	label.no_depth_test = false
	var paint: Color = label.modulate
	label.modulate = Color(0.97, 0.93, 0.8) if paint.get_luminance() < 0.5 else Color(0.98, 0.95, 0.86)
	var font: Font = label.font if label.font != null else ThemeDB.fallback_font
	var size := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, -1, label.font_size) * PIXEL
	var w := size.x + MARGIN.x * 2.0
	var h := size.y + MARGIN.y * 2.0
	var yaw := atan2(out.x, out.z)
	var parent := label.get_parent() as Node3D
	var xf := Transform3D(Basis(Vector3.UP, yaw), at)
	label.global_transform = xf.translated_local(Vector3(0.0, 0.0, 0.035))
	label.visibility_range_end = 70.0
	# the board: a painted plank panel in the old label colour (darkened, so
	# the cream letters read), a wooden frame round it, two brackets back to
	# the wall
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var face := paint.darkened(0.45)
	face.s = minf(face.s * 1.1, 1.0)
	_box(st, Vector3(0.0, 0.0, 0.0), Vector3(w, h, 0.05), face)
	var wood := Color(0.36, 0.25, 0.16)
	_box(st, Vector3(0.0, h * 0.5 + 0.02, 0.01), Vector3(w + 0.08, 0.05, 0.08), wood)
	_box(st, Vector3(0.0, -h * 0.5 - 0.02, 0.01), Vector3(w + 0.08, 0.05, 0.08), wood)
	for sx: float in [-1.0, 1.0]:
		_box(st, Vector3(sx * (w * 0.5 + 0.02), 0.0, 0.01), Vector3(0.05, h + 0.08, 0.08), wood)
		if hang > 0.0:
			_box(st, Vector3(sx * w * 0.36, h * 0.5 + 0.04 + hang * 0.5, 0.0), Vector3(0.03, hang, 0.03), Color(0.2, 0.2, 0.2))
		_box(st, Vector3(sx * w * 0.35, 0.0, -0.06), Vector3(0.04, h * 0.7, 0.08), wood.darkened(0.3))
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.85
	var mi := MeshInstance3D.new()
	mi.name = "Sign " + label.text
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.visibility_range_end = 90.0
	(parent if parent != null else game.scene_root).add_child(mi)
	mi.global_transform = xf
	if both_sides:
		var back := label.duplicate() as Label3D
		(parent if parent != null else game.scene_root).add_child(back)
		back.global_transform = Transform3D(Basis(Vector3.UP, yaw + PI), at - out * 0.035)


# An axis box centred at c (board space: +z out of the wall).
static func _box(st: SurfaceTool, c: Vector3, s: Vector3, col: Color) -> void:
	var h := s * 0.5
	var faces := [
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
		[Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)],
		[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)],
		[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
		[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1)],
		[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)],
	]
	st.set_color(col)
	for f: Array in faces:
		var nrm: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var ctr := c + nrm * h
		var du := u * h
		var dv := v * h
		var a := ctr - du - dv
		var b := ctr + du - dv
		var cc := ctr + du + dv
		var d := ctr - du + dv
		# clockwise seen from outside (Godot's front face)
		for tri: Array in [[a, cc, b], [a, d, cc]]:
			for vtx: Vector3 in tri:
				st.add_vertex(vtx)

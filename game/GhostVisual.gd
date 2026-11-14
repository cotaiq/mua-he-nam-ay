extends RefCounted
# Procedural visuals of the combat ghosts (feedback 2026-09-27: the old
# cone-and-sphere ghost read as a primitive). build("ghost") is a Vietnamese
# folk "ma": a translucent glowing wraith in a long robe whose hem frays into
# wisps and waves like cloth, drooping sleeves with thin pale hands, a pale
# face with hollow eyes behind long black hair, trailing mist. build("wisp")
# is a Hồn ma will-o'-the-wisp: a glowing orb with a faint face and a
# trailing tail. build("boss") is the Oan hồn: a darker wraith with a red
# rim and red eyes (Boss.gd scales it up). Enemy logic is untouched: this is
# only the node under Enemy.visual. Robe / orb / tail use
# realism_ghost.gdshader (additive, wraith mode); face, hands and hair use
# ghost_wraith_mix.gdshader. Both take `flash` / `dissolve` (Enemy._set_ghost_fx).
#
# Mesh convention (SurfaceTool): front faces clockwise seen from outside
# (generate_normals then points them out), vertex COLOR r = body 1 ->
# frayed end 0, g = sway weight, UV = around / along the part.

const WRAITH_SHADER := preload("res://shaders/realism_ghost.gdshader")
const MIX_SHADER := preload("res://shaders/ghost_wraith_mix.gdshader")

const HEAD := Vector3(0.0, 1.53, 0.02)
const HEAD_R := Vector3(0.12, 0.155, 0.13)

static var _dot: Texture2D
static var _noise: Texture2D


# Loaded on first use, not with preload(): the CI parse gate runs on a
# checkout without assets/ (the 2 GB live in the asset repo) and must parse.
static func noise_tex() -> Texture2D:
	if _noise == null:
		_noise = load("res://assets/textures/noise_rgba.png")
	return _noise


# Soft round glow sprite for particles (a bare QuadMesh draws a hard square).
static func soft_dot() -> Texture2D:
	if _dot == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.3, Color(1, 1, 1, 0.6))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_dot = t
	return _dot


class Builder:
	var st := SurfaceTool.new()
	var n := 0

	func _init() -> void:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func v(p: Vector3, uv: Vector2, c: Color) -> int:
		st.set_color(c)
		st.set_uv(uv)
		st.add_vertex(p)
		n += 1
		return n - 1

	# generate_normals() gives -(b-a)x(c-a): order the corners so that points
	# along `out` (clockwise seen from outside).
	func tri(ia: int, ib: int, ic: int, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
		if (b - a).cross(c - a).dot(out) > 0.0:
			st.add_index(ia)
			st.add_index(ic)
			st.add_index(ib)
		else:
			st.add_index(ia)
			st.add_index(ib)
			st.add_index(ic)

	func _grid(ids: Array, ps: Array, pivots: Array) -> void:
		for i in ids.size() - 1:
			for j in ids[i].size() - 1:
				var a: Vector3 = ps[i][j]
				var b: Vector3 = ps[i][j + 1]
				var c: Vector3 = ps[i + 1][j + 1]
				var d: Vector3 = ps[i + 1][j]
				var mid := (a + b + c + d) * 0.25
				var out: Vector3 = mid - (pivots[i] + pivots[i + 1]) * 0.5
				tri(ids[i][j], ids[i][j + 1], ids[i + 1][j + 1], a, b, c, out)
				tri(ids[i][j], ids[i + 1][j + 1], ids[i + 1][j], a, c, d, out)

	# Surface of revolution about a vertical axis through `centre`.
	# rows: [y, radius, body, sway, z_offset]; pivot = centre at each row's
	# height unless `pivot_y` is given (a closed sphere-like shape).
	func lathe(rows: Array, segs: int, centre: Vector3, sx := 1.0, sz := 1.0, pivot_y := INF) -> void:
		var ids := []
		var ps := []
		var pivots := []
		for i in rows.size():
			var r: Array = rows[i]
			var row_ids := []
			var row_ps := []
			for j in segs + 1:
				var a := TAU * float(j) / float(segs)
				var zo: float = r[4] if r.size() > 4 else 0.0
				var p := centre + Vector3(sin(a) * float(r[1]) * sx, float(r[0]), cos(a) * float(r[1]) * sz + zo)
				row_ids.append(v(p, Vector2(float(j) / float(segs), float(i) / float(rows.size() - 1)), Color(float(r[2]), float(r[3]), 0.0, 1.0)))
				row_ps.append(p)
			ids.append(row_ids)
			ps.append(row_ps)
			var zo2: float = r[4] if r.size() > 4 else 0.0
			pivots.append(Vector3(centre.x, centre.y + (float(r[0]) if pivot_y == INF else pivot_y), centre.z + zo2))
		_grid(ids, ps, pivots)

	# Tube along a path (sleeves, fingers, the wisp's tail).
	func tube(path: Array, radii: Array, body: Array, sway: Array, segs: int) -> void:
		var ids := []
		var ps := []
		var pivots := []
		for i in path.size():
			var p0: Vector3 = path[maxi(i - 1, 0)]
			var p1: Vector3 = path[mini(i + 1, path.size() - 1)]
			var t := (p1 - p0).normalized()
			var side := t.cross(Vector3.UP)
			if side.length() < 0.1:
				side = t.cross(Vector3.RIGHT)
			side = side.normalized()
			var up := side.cross(t).normalized()
			var row_ids := []
			var row_ps := []
			for j in segs + 1:
				var a := TAU * float(j) / float(segs)
				var p: Vector3 = path[i] + (side * cos(a) + up * sin(a)) * float(radii[i])
				row_ids.append(v(p, Vector2(float(j) / float(segs), float(i) / float(path.size() - 1)), Color(float(body[i]), float(sway[i]), 0.0, 1.0)))
				row_ps.append(p)
			ids.append(row_ids)
			ps.append(row_ps)
			pivots.append(path[i])
		_grid(ids, ps, pivots)

	func mesh() -> ArrayMesh:
		st.generate_normals()
		return st.commit()


static func _wraith_mat(tint: Color, core_tint: Color, strength: float, core: float, phase: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = WRAITH_SHADER
	m.set_shader_parameter("noise_tex", noise_tex())
	m.set_shader_parameter("wraith", true)
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("core_tint", core_tint)
	m.set_shader_parameter("strength", strength)
	m.set_shader_parameter("core", core)
	m.set_shader_parameter("phase", phase)
	return m


static func _mix_mat(mode: int, albedo: Color, alpha: float, phase: float, priority: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = MIX_SHADER
	m.set_shader_parameter("noise_tex", noise_tex())
	m.set_shader_parameter("mode", mode)
	m.set_shader_parameter("albedo", albedo)
	m.set_shader_parameter("alpha", alpha)
	m.set_shader_parameter("phase", phase)
	m.render_priority = priority
	return m


static func _part(root: Node3D, name: String, mesh: Mesh, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	return mi


static func _mist(root: Node3D, at: Vector3, extents: Vector3, color: Color, amount: int, size: float, rise: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Mist"
	p.amount = amount
	p.lifetime = 1.8
	p.local_coords = false # it trails behind a moving ghost
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = extents
	p.position = at
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = rise * 0.3
	p.initial_velocity_max = rise
	p.gravity = Vector3(0.0, rise * 0.3, 0.0)
	p.damping_min = 0.3
	p.damping_max = 0.6
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.5))
	sc.add_point(Vector2(0.5, 1.0))
	sc.add_point(Vector2(1.0, 1.3))
	p.scale_amount_curve = sc
	var ramp := Gradient.new()
	ramp.set_color(0, Color(color.r, color.g, color.b, 0.0))
	ramp.set_color(1, Color(color.r, color.g, color.b, 0.0))
	ramp.add_point(0.25, color)
	p.color_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = soft_dot()
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(p)
	return p


static func build(kind: String) -> Node3D:
	if kind == "wisp":
		return _build_wisp()
	return _build_wraith(kind == "boss")


static func _build_wraith(boss: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Ma"
	var phase := randf() * 10.0
	var tint := Color(0.9, 0.3, 0.28) if boss else Color(0.62, 0.78, 1.0)
	var core_tint := Color(0.22, 0.12, 0.26) if boss else Color(0.3, 0.42, 0.62)
	# robe: narrow at the neck, falling wider and trailing back to a frayed hem
	var robe := Builder.new()
	robe.lathe([
		[1.40, 0.05, 1.0, 0.0, 0.0], [1.37, 0.12, 1.0, 0.0, 0.0], [1.31, 0.19, 1.0, 0.03, 0.0],
		[1.20, 0.215, 1.0, 0.08, 0.0], [1.00, 0.225, 1.0, 0.18, -0.01], [0.80, 0.25, 0.95, 0.32, -0.03],
		[0.60, 0.28, 0.85, 0.48, -0.06], [0.40, 0.31, 0.65, 0.68, -0.10], [0.22, 0.34, 0.42, 0.85, -0.15],
		[0.05, 0.37, 0.18, 1.0, -0.21], [-0.12, 0.39, 0.0, 1.0, -0.28]], 32, Vector3.ZERO, 1.0, 0.8)
	# drooping sleeves reaching forward
	for sgn in [-1.0, 1.0]:
		robe.tube([Vector3(0.18 * sgn, 1.29, 0.0), Vector3(0.22 * sgn, 1.14, 0.13), Vector3(0.2 * sgn, 1.03, 0.29), Vector3(0.17 * sgn, 0.95, 0.4), Vector3(0.16 * sgn, 0.86, 0.43)],
			[0.07, 0.075, 0.09, 0.11, 0.1], [1.0, 1.0, 0.85, 0.45, 0.0], [0.05, 0.2, 0.4, 0.65, 0.9], 12)
	var robe_mat := _wraith_mat(tint, core_tint, 0.8 if boss else 0.62, 0.22 if boss else 0.16, phase)
	robe_mat.render_priority = 0
	_part(root, "Áo", robe.mesh(), robe_mat)
	# face (ellipsoid) and the thin pale hands hanging from the sleeves
	var face := Builder.new()
	var rows := []
	for k in 13:
		var phi := PI * float(k) / 12.0
		rows.append([cos(phi) * HEAD_R.y, sin(phi), 1.0, 0.0, 0.0])
	face.lathe(rows, 24, HEAD, HEAD_R.x, HEAD_R.z, 0.0)
	for sgn in [-1.0, 1.0]:
		for f in 3:
			var fx: float = (0.14 + 0.025 * f) * sgn
			face.tube([Vector3(fx, 0.93, 0.4), Vector3(fx + 0.005 * sgn, 0.84, 0.44), Vector3(fx, 0.76, 0.43)], [0.016, 0.012, 0.004], [1.0, 1.0, 0.6], [0.4, 0.6, 0.8], 5)
	var face_mat := _mix_mat(0, Color(0.62, 0.55, 0.58) if boss else Color(0.8, 0.85, 0.9), 0.92, phase, 1)
	face_mat.set_shader_parameter("head_centre", HEAD)
	face_mat.set_shader_parameter("head_radius", HEAD_R)
	face_mat.set_shader_parameter("eye_glow", Color(1.0, 0.15, 0.1) if boss else Color(0.45, 0.75, 1.0))
	face_mat.set_shader_parameter("eye_glow_gain", 1.4 if boss else 0.6)
	_part(root, "Mặt", face.mesh(), face_mat)
	# long black hair: a cap over the crown falling past the shoulders
	var hair := Builder.new()
	var cy := HEAD.y
	hair.lathe([
		[cy + 0.175, 0.0, 1.0, 0.0], [cy + 0.165, 0.07, 1.0, 0.0], [cy + 0.13, 0.12, 1.0, 0.0],
		[cy + 0.07, 0.145, 1.0, 0.0], [cy, 0.152, 1.0, 0.02], [cy - 0.09, 0.155, 1.0, 0.06],
		[1.30, 0.2, 1.0, 0.15], [1.12, 0.235, 0.95, 0.3], [0.95, 0.245, 0.6, 0.5], [0.78, 0.24, 0.0, 0.7]],
		28, Vector3(0.0, 0.0, HEAD.z - 0.01), 1.0, 1.0)
	var hair_mat := _mix_mat(1, Color(0.025, 0.025, 0.035), 0.95, phase, 2)
	hair_mat.set_shader_parameter("head_centre", HEAD)
	hair_mat.set_shader_parameter("brow_y", cy + 0.06)
	_part(root, "Tóc", hair.mesh(), hair_mat)
	# mist trailing from the hem, a faint cold (red for the boss) glow
	_mist(root, Vector3(0.0, 0.2, -0.1), Vector3(0.28, 0.2, 0.22), Color(0.9, 0.35, 0.3, 0.22) if boss else Color(0.6, 0.78, 1.0, 0.2), 18, 0.55, 0.35)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.25, 0.2) if boss else Color(0.55, 0.75, 1.0)
	glow.light_energy = 0.5
	glow.omni_range = 3.0
	glow.shadow_enabled = false
	glow.position = Vector3(0.0, 1.1, 0.25)
	root.add_child(glow)
	return root


static func _build_wisp() -> Node3D:
	var root := Node3D.new()
	root.name = "Hồn ma"
	var phase := randf() * 10.0
	var c := Vector3(0.0, 0.35, 0.0)
	var orb := Builder.new()
	var rows := []
	for k in 11:
		var phi := PI * float(k) / 10.0
		rows.append([cos(phi) * 0.2, sin(phi) * 0.2, 1.0, 0.08, 0.0])
	orb.lathe(rows, 20, c, 1.0, 1.0, 0.0)
	# the tail streams back and down, thinning into nothing
	orb.tube([c + Vector3(0.0, 0.0, -0.08), c + Vector3(0.0, -0.04, -0.3), c + Vector3(0.04, -0.11, -0.55), c + Vector3(-0.02, -0.17, -0.78), c + Vector3(0.0, -0.2, -0.98)],
		[0.17, 0.13, 0.08, 0.04, 0.01], [1.0, 0.85, 0.55, 0.25, 0.0], [0.1, 0.35, 0.6, 0.85, 1.0], 12)
	var mat := _wraith_mat(Color(0.55, 1.0, 0.85), Color(0.3, 0.7, 0.65), 0.9, 0.45, phase)
	mat.set_shader_parameter("rim_power", 1.4)
	_part(root, "Quả cầu", orb.mesh(), mat)
	# a faint face inside the orb
	var face := Builder.new()
	var fr := Vector3(0.1, 0.12, 0.1)
	var frows := []
	for k in 11:
		var phi := PI * float(k) / 10.0
		frows.append([cos(phi) * fr.y, sin(phi), 1.0, 0.0, 0.0])
	var fc := c + Vector3(0.0, 0.0, 0.06)
	face.lathe(frows, 18, fc, fr.x, fr.z, 0.0)
	var face_mat := _mix_mat(0, Color(0.75, 0.95, 0.9), 0.4, phase, 1)
	face_mat.set_shader_parameter("head_centre", fc)
	face_mat.set_shader_parameter("head_radius", fr)
	face_mat.set_shader_parameter("eye_glow", Color(0.6, 1.0, 0.9))
	face_mat.set_shader_parameter("eye_glow_gain", 0.8)
	_part(root, "Mặt", face.mesh(), face_mat)
	_mist(root, c + Vector3(0.0, 0.0, -0.1), Vector3(0.1, 0.1, 0.1), Color(0.5, 1.0, 0.8, 0.3), 14, 0.22, 0.15)
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.5, 1.0, 0.8)
	glow.light_energy = 0.7
	glow.omni_range = 3.0
	glow.shadow_enabled = false
	glow.position = c
	root.add_child(glow)
	return root

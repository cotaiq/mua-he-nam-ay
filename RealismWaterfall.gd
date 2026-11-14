extends RefCounted
# Rebuilds the mountain waterfall: the source scene draws it as 14 thin
# water strips (LifeRoot_00/Node2 mesh_137/138), 75 splash spheres
# (mesh_139) and three meshes of egg-shaped boulders (mesh_477..479).
# They are replaced by a curved falling-water sheet with a flow shader,
# mist and spray particles, a foam ring on the pool, and rugged wet rock.

const Geo = preload("res://RealismGeo.gd")

var realism
var game


func _init(owner, scene) -> void:
	realism = owner
	game = scene


func apply(root: Node) -> void:
	var strips: Array[MeshInstance3D] = []
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var n := str(mi.name)
		if n.begins_with("mesh_137") or n.begins_with("mesh_138") or n.begins_with("mesh_139"):
			var path := str(mi.get_path())
			if "LifeRoot" in path:
				if n.begins_with("mesh_139"):
					mi.visible = false
				else:
					strips.append(mi)
	if strips.is_empty():
		return
	var box := AABB()
	var first := true
	for mi in strips:
		var b: AABB = mi.global_transform * mi.mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
		mi.visible = false
	var top := box.end.y
	var bottom := box.position.y
	var cx := box.get_center().x
	var z := box.get_center().z
	var width := maxf(box.size.x + 1.5, 5.0)
	_build_sheet(root, Vector3(cx, bottom, z), width, top - bottom)
	_build_mist(root, Vector3(cx, bottom, z + 1.0), width)
	_build_pool_foam(root, Vector3(cx, bottom + 0.05, z + 2.0), width)
	_roughen_boulders(root)
	_build_cliff(root, Vector3(cx, bottom, z - 1.6), maxf(width * 6.0, 44.0), top - bottom)
	print("REALISM waterfall rebuilt: ", strips.size(), " strips, ", snappedf(top - bottom, 0.1), " m at ", Vector3(cx, bottom, z).snappedf(0.1), " width ", snappedf(width, 0.1))


# Curved sheet: leaves the lip slightly forward, bows out, and lands in
# the pool. Two layers give depth; the back one is darker and slower.
func _build_sheet(root: Node, base: Vector3, width: float, height: float) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/realism_waterfall.gdshader")
	mat.set_shader_parameter("noise_tex", realism.noise_tex)
	mat.set_shader_parameter("height_m", height)
	mat.set_shader_parameter("width_m", width)
	for layer in 2:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rows := 40
		var cols := 12
		var push := 0.9 if layer == 0 else 0.3
		for r in rows:
			for c in cols:
				var quad := [[c, r], [c + 1, r], [c + 1, r + 1], [c, r], [c + 1, r + 1], [c, r + 1]]
				for q in quad:
					var u := float(q[0]) / cols
					var v := float(q[1]) / rows
					# bow outward, widen slightly toward the bottom
					var out := sin(v * PI * 0.9) * push * 1.6 + v * push
					var x := (u - 0.5) * width * (1.0 + 0.15 * v)
					var pos := Vector3(x, height * (1.0 - v), out)
					st.set_uv(Vector2(u, v))
					st.set_normal(Vector3(0, 0.15, 1).normalized())
					st.add_vertex(pos)
		var mi := MeshInstance3D.new()
		mi.name = "Waterfall sheet %d" % layer
		mi.mesh = st.commit()
		var m := mat if layer == 0 else mat.duplicate() as ShaderMaterial
		if layer == 1:
			m.set_shader_parameter("speed", 1.0)
			m.set_shader_parameter("water_color", Color(0.32, 0.4, 0.38))
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = base + Vector3(0, 0, -0.4 * layer)
		root.add_child(mi)


func _soft_material(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = colour
	m.albedo_texture = _puff_texture()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 1.5
	m.disable_receive_shadows = true
	return m


var _puff: Texture2D

func _puff_texture() -> Texture2D:
	if _puff == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 0.55))
		g.set_color(1, Color(1, 1, 1, 0.0))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5, 0.0)
		t.width = 64
		t.height = 64
		_puff = t
	return _puff


func _build_mist(root: Node, base: Vector3, width: float) -> void:
	# rolling mist cloud at the foot of the fall
	var mist := GPUParticles3D.new()
	mist.name = "Waterfall mist"
	mist.amount = 90
	mist.lifetime = 4.0
	mist.preprocess = 4.0
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(width * 0.5, 0.5, 1.0)
	pm.direction = Vector3(0, 0.6, 1)
	pm.spread = 50.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.8
	pm.gravity = Vector3(0, 0.25, 0)
	pm.damping_min = 0.3
	pm.damping_max = 0.6
	pm.scale_min = 2.5
	pm.scale_max = 5.0
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 1.4))
	var ct := CurveTexture.new()
	ct.curve = curve
	pm.scale_curve = ct
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0.0))
	ramp.add_point(0.2, Color(1, 1, 1, 0.55))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	mist.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	q.material = _soft_material(Color(0.9, 0.93, 0.95))
	mist.draw_pass_1 = q
	mist.visibility_aabb = AABB(Vector3(-width, -2, -4), Vector3(width * 2, 14, 14))
	mist.position = base
	mist.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mist)
	# fine spray thrown out of the plunge
	var spray := GPUParticles3D.new()
	spray.name = "Waterfall spray"
	spray.amount = 160
	spray.lifetime = 1.4
	spray.preprocess = 2.0
	var sm := ParticleProcessMaterial.new()
	sm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	sm.emission_box_extents = Vector3(width * 0.45, 0.2, 0.4)
	sm.direction = Vector3(0, 1, 0.6)
	sm.spread = 35.0
	sm.initial_velocity_min = 3.0
	sm.initial_velocity_max = 6.5
	sm.gravity = Vector3(0, -9.8, 0)
	sm.scale_min = 0.15
	sm.scale_max = 0.45
	sm.color_ramp = rt
	spray.process_material = sm
	var sq := QuadMesh.new()
	sq.size = Vector2(1, 1)
	sq.material = _soft_material(Color(0.95, 0.97, 1.0))
	spray.draw_pass_1 = sq
	spray.visibility_aabb = AABB(Vector3(-width, -2, -4), Vector3(width * 2, 10, 12))
	spray.position = base
	root.add_child(spray)


func _build_pool_foam(root: Node, centre: Vector3, width: float) -> void:
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	float ang = atan(d.y, d.x);
	float n = texture(noise_tex, vec2(ang * 0.6, r * 1.5 - TIME * 0.25)).r;
	float n2 = texture(noise_tex, UV * 3.0 + vec2(TIME * 0.02, -TIME * 0.05)).g;
	float foam = smoothstep(1.0, 0.2, r) * smoothstep(0.35, 0.75, n * 0.7 + n2 * 0.5);
	ALBEDO = vec3(0.92, 0.95, 0.95);
	ALPHA = foam * 0.85;
}
"""
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("noise_tex", realism.noise_tex)
	var q := PlaneMesh.new()
	q.size = Vector2(width * 1.8, width * 1.4)
	var mi := MeshInstance3D.new()
	mi.name = "Waterfall pool foam"
	mi.mesh = q
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = centre
	root.add_child(mi)


# The boulders are low-poly spheres: subdivide-free roughening by pushing
# each vertex along its normal with layered noise, flattening the base,
# then a wet, mossy rock material.
func _roughen_boulders(root: Node) -> void:
	var rock: Material = realism._surface({"base": Color(0.46, 0.39, 0.3), "top": realism.HEDGE, "side": realism.ROCK, "tint_top": 0.35, "tint_side": 0.35, "top_start": 0.7, "top_end": 0.9, "normal": 2.0, "tile": 3.0, "macro": 0.3, "wetness": 0.0})
	(rock as ShaderMaterial).set_shader_parameter("wetness", 0.45)
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 1.6
	noise.fractal_octaves = 3
	for mi in root.find_children("mesh_47*", "MeshInstance3D", true, false):
		var n := str(mi.name)
		if not (n == "mesh_477" or n == "mesh_478" or n == "mesh_479"):
			continue
		var mesh := mi.mesh as ArrayMesh
		var st := SurfaceTool.new()
		st.create_from(mesh, 0)
		st.deindex()
		var arr := st.commit_to_arrays()
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for v in verts.size():
			var p := verts[v]
			var d := noise.get_noise_3dv(p * 3.0) * 0.16 + noise.get_noise_3dv(p * 9.0) * 0.05
			verts[v] = p + nrm[v] * d
		arr[Mesh.ARRAY_VERTEX] = verts
		var out := SurfaceTool.new()
		out.create_from_arrays(arr)
		out.generate_normals() # flat facets read as fractured stone
		out.generate_tangents()
		var m2 := out.commit()
		var scan := _scanned_rock()
		m2.surface_set_material(0, scan if scan != null else rock)
		mi.mesh = m2
		mi.material_override = scan if scan != null else rock


# A rocky outcrop the fall pours from: a heightfield mound with a steep
# front face at the lip, sides and back sloping down to the ground so it
# blends in from every angle, a notch where the water runs, and moss on
# the flatter tops.
# A tileable scanned rock (ambientCG Rock062) projected triplanar in world
# space, a shade darker and glossier for the spray: reads as real, wet stone
# on the procedural outcrop and boulders (they have no UVs).
var _scan_rock: Material

func _scanned_rock() -> Material:
	if _scan_rock != null:
		return _scan_rock
	var dir := "res://assets/thirdparty/ambientcg/textures/Rock062/Rock062_2K-JPG_"
	if not ResourceLoader.exists(dir + "Color.jpg"):
		return null
	var sm := StandardMaterial3D.new()
	sm.albedo_texture = load(dir + "Color.jpg")
	sm.normal_enabled = true
	sm.normal_texture = load(dir + "NormalGL.jpg")
	sm.normal_scale = 1.3
	sm.roughness_texture = load(dir + "Roughness.jpg")
	sm.ao_enabled = true
	sm.ao_texture = load(dir + "AmbientOcclusion.jpg")
	sm.uv1_triplanar = true
	sm.uv1_world_triplanar = true
	sm.uv1_scale = Vector3(0.28, 0.28, 0.28)
	sm.uv1_triplanar_sharpness = 3.0
	sm.albedo_color = Color(0.66, 0.64, 0.6)
	sm.roughness = 0.75
	sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_scan_rock = sm
	return _scan_rock


func _build_cliff(root: Node, base: Vector3, width: float, height: float) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = 0.08
	noise.fractal_octaves = 4
	var depth := width * 0.7
	var cols := 56
	var rows := 40
	var grid := []
	for r in rows + 1:
		var row := []
		for c in cols + 1:
			var u := float(c) / cols * 2.0 - 1.0 # -1..1 across
			var w := float(r) / rows # 0 front .. 1 back
			var x := u * width * 0.5
			var zl := 1.5 - w * depth
			var across := pow(clampf(1.0 - absf(u), 0.0, 1.0), 0.75)
			var front := smoothstep(0.0, 0.1, w) # steep face at the lip
			var back := 1.0 - smoothstep(0.45, 1.0, w)
			var h := (height + 3.0) * across * front * lerpf(0.35, 1.0, back)
			h *= 1.0 - 0.12 * exp(-x * x / 6.0) * back # notch the water runs in
			h += noise.get_noise_2d(x, zl) * 2.4 * front + floorf(noise.get_noise_2d(x * 0.4, zl * 0.4) * 3.0) * 0.6 * front
			row.append(Vector3(x, maxf(h, -0.5), zl))
		grid.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in rows:
		for c in cols:
			var a: Vector3 = grid[r][c]
			var b: Vector3 = grid[r][c + 1]
			var cc: Vector3 = grid[r + 1][c + 1]
			var d: Vector3 = grid[r + 1][c]
			for p in [a, cc, b, a, d, cc]: # clockwise = front face in Godot
				st.add_vertex(p)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Waterfall outcrop"
	mi.mesh = st.commit()
	var rock: Material = realism._surface({"base": Color(0.44, 0.38, 0.3), "top": realism.GRASS, "side": realism.ROCK, "tint_top": 0.55, "tint_side": 0.3, "top_start": 0.55, "top_end": 0.78, "normal": 1.8, "tile": 5.0, "macro": 0.35})
	(rock as ShaderMaterial).set_shader_parameter("base_color", Color(0.44, 0.38, 0.3))
	var scan := _scanned_rock()
	mi.material_override = scan if scan != null else rock
	mi.position = base
	root.add_child(mi)

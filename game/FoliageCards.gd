extends RefCounted
# Leaf-card geometry for the village trees (extracted from SceneRebuilder):
# geo_new builds the vertex/colour/index arrays, grow fills a box-shaped
# crown with cards at random orientations, build_leaf_mesh commits them.
# shader_material is the shared realism_foliage material; read() loads the
# baked crown boxes from assets/foliage.json.

const LEAF_TINTS: Array[Color] = [Color(0.8, 0.92, 0.78), Color(1.0, 1.04, 0.92), Color(1.12, 1.12, 0.84), Color(0.9, 1.0, 0.84), Color(1.18, 1.14, 0.86)]


static func hash2(a: float, b: float) -> float:
	var n := sin(a * 127.1 + b * 311.7) * 43758.5453
	return n - floorf(n)


static func geo_new() -> Dictionary:
	return {"pos": PackedVector3Array(), "col": PackedColorArray(), "idx": PackedInt32Array(), "nrm": PackedVector3Array(), "uv": PackedVector2Array(), "uv2": PackedVector2Array(), "pick": -1.0}


static func card(g: Dictionary, p: Vector3, normal: Vector3, facing: Vector3, spin: float, size: float, cell: int, tint: Color, depth: float) -> void:
	var tangent := facing.cross(Vector3.UP)
	if tangent.length_squared() < 0.01:
		tangent = facing.cross(Vector3.RIGHT)
	tangent = tangent.normalized().rotated(facing, spin)
	var bitangent := tangent.cross(facing).normalized()
	var base: int = g.pos.size()
	var o := Vector2(float(cell % 2) * 0.5, float(cell / 2) * 0.5)
	var c := Color(tint.r, tint.g, tint.b, depth)
	for corner in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
		g.pos.append(p + (tangent * corner.x + bitangent * corner.y) * size)
		g.nrm.append(normal)
		g.col.append(c)
		g.uv.append(o + Vector2(corner.x + 0.5, 0.5 - corner.y) * 0.5)
		g.uv2.append(Vector2(g.get("pick", -1.0), 1.0) if float(g.get("pick", -1.0)) >= 0.0 else Vector2.ZERO)
	g.idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


# unit_crown: the box is a unit sphere that every MultiMesh instance scales
# to its own size, so card size and count are relative to the crown
# (cards cover the shell ~2x) instead of absolute metres.
static func grow(g: Dictionary, box: Dictionary, seed: float, detail: float = 1.0, leaf_scale: float = 1.0, unit_crown := false) -> void:
	var centre := Vector3(box.x, box.y, box.z)
	var half := Vector3(maxf(box.sx, 0.2), maxf(box.sy, 0.2), maxf(box.sz, 0.2))
	var shrub: bool = box.sy < 0.65 and box.y < 2.0 and not unit_crown
	var volume := half.x * half.y * half.z
	var count := int(clampf(volume * (60.0 if shrub else 38.0) * detail, 10.0, 220.0))
	var reach := pow(volume, 1.0 / 3.0)
	var base_size := (clampf(reach * 0.8, 0.4, 0.9) if shrub else clampf(reach * 0.7, 0.8, 2.0)) * leaf_scale / sqrt(maxf(detail, 0.3))
	var shell := 0.4
	if unit_crown:
		count = int(round(190.0 * detail))
		base_size = 0.68 * reach
		shell = 0.3
	# the crown's colour (shaders/foliage_palette.gdshaderinc): one pick per crown,
	# read from UV2 by meshes drawn without per-instance data
	g["pick"] = hash2(seed * 0.73 + centre.x * 0.11, centre.z * 0.13 + 4.1)
	var kind := hash2(seed, 1.7)
	var tree_cell := 0 if kind < 0.62 else (1 if kind < 0.82 else 3)
	for i in count:
		var fi := float(i)
		var theta := hash2(seed + fi, 3.1) * TAU
		var cos_phi := hash2(fi * 1.37, seed + 5.3) * 2.0 - 1.0
		var sin_phi := sqrt(1.0 - cos_phi * cos_phi)
		var r := pow(hash2(seed * 1.3 + fi, 9.7), shell)
		var local := Vector3(sin_phi * cos(theta), cos_phi, sin_phi * sin(theta)) * r
		var p := centre + local * half
		var normal := (local + Vector3(0.0, 0.25, 0.0)).normalized()
		var jitter := Vector3(hash2(fi, seed + 11.0) - 0.5, hash2(fi, seed + 13.0) - 0.5, hash2(fi, seed + 17.0) - 0.5) * 1.6
		var facing := (normal + jitter).normalized()
		var size := base_size * lerpf(0.75, 1.25, hash2(fi, seed + 19.0))
		var cell := 2 if shrub else (tree_cell if hash2(fi, seed + 23.0) < 0.85 else 3)
		var tint := LEAF_TINTS[int(hash2(fi, seed + 29.0) * 4.99)]
		card(g, p, normal, facing, hash2(fi, seed + 31.0) * TAU, size, cell, tint, clampf(r, 0.15, 1.0))


static func build_leaf_mesh(g: Dictionary) -> ArrayMesh:
	if g.idx.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = g.pos
	arrays[Mesh.ARRAY_NORMAL] = g.nrm
	arrays[Mesh.ARRAY_COLOR] = g.col
	arrays[Mesh.ARRAY_TEX_UV] = g.uv
	if g.has("uv2") and (g.uv2 as PackedVector2Array).size() == (g.uv as PackedVector2Array).size():
		arrays[Mesh.ARRAY_TEX_UV2] = g.uv2
	arrays[Mesh.ARRAY_INDEX] = g.idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func shader_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/realism_foliage.gdshader")
	mat.set_shader_parameter("leaf_atlas", load("res://assets/textures/leaf_atlas.png"))
	mat.set_shader_parameter("leaf_normal", load("res://assets/textures/leaf_atlas_n.png"))
	mat.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))
	return mat


static func xform_box(t: Transform3D, c: Vector3, h: Vector3) -> Dictionary:
	var b := t.basis
	return {"center": t * c, "half": Vector3(
		absf(b.x.x) * h.x + absf(b.y.x) * h.y + absf(b.z.x) * h.z,
		absf(b.x.y) * h.x + absf(b.y.y) * h.y + absf(b.z.y) * h.z,
		absf(b.x.z) * h.x + absf(b.y.z) * h.y + absf(b.z.z) * h.z)}


static func read() -> Dictionary:
	var file := FileAccess.open("res://assets/foliage.json", FileAccess.READ)
	if file == null:
		return {}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		push_warning("Unable to parse foliage.json")
		return {}
	return json.data as Dictionary

extends RefCounted
# The mesh and the material of a wind-blown cloth flag (shaders/cloth_flag.gdshader).
# The hoist is the local x = 0 edge of the mesh, at the node's origin: put the
# node on the pole and the shader turns the cloth downwind round it.

const SHADER := "res://shaders/cloth_flag.gdshader"


# A flat w x h grid, hoist at x = 0, top edge at y = 0, hanging down (-y);
# UV (0..1, 0..1) as the shader wants it.
static func mesh(w: float, h: float, cols := 36, rows := 22) -> ArrayMesh:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in rows + 1:
		for i in cols + 1:
			var u := float(i) / float(cols)
			var v := float(j) / float(rows)
			verts.append(Vector3(u * w, -v * h, 0.0))
			uvs.append(Vector2(u, v))
	for j in rows:
		for i in cols:
			var a := j * (cols + 1) + i
			var b := a + 1
			var c := a + cols + 1
			var d := c + 1
			idx.append_array([a, b, c, b, d, c])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3(0, 0, 1))
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# the shader moves the cloth about; the culling box has to cover where it goes
	m.custom_aabb = AABB(Vector3(-w, -w - h, -w), Vector3(w * 2.0, w * 2.0 + h, w * 2.0))
	return m


static func material(w: float, h: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(SHADER)
	m.set_shader_parameter("size", Vector2(w, h))
	return m


# A ready flag node: `w` m along the hoist-to-fly span, `h` m tall (3:2 for
# the national flag), top edge at the node's origin.
static func make(w: float, h: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Cloth flag"
	mi.mesh = mesh(w, h)
	mi.material_override = material(w, h)
	mi.extra_cull_margin = w * 1.5
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	return mi

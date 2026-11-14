extends RefCounted
# Automatic LODs for the game's procedural ArrayMeshes (vehicles, props):
# the same mesh up close, fewer triangles as it shrinks on screen. Godot only
# builds LODs for imported models; this runs the same simplifier
# (ImporterMesh.generate_lods) on meshes made in code.


# `m` with LOD index levels added; surface names and materials are kept.
static func with_lods(m: ArrayMesh) -> ArrayMesh:
	if m == null:
		return m
	var im := ImporterMesh.new()
	for si in m.get_surface_count():
		var st := SurfaceTool.new()
		st.create_from(m, si)
		st.index()
		im.add_surface(m.surface_get_primitive_type(si), st.commit_to_arrays(), [], {}, m.surface_get_material(si), m.surface_get_name(si))
	im.generate_lods(25.0, 60.0, [])
	var out := im.get_mesh()
	return out if out != null else m


# Several meshes baked into one, merged per material: parts is
# [[Mesh, Transform3D], ...]; `swap` maps a surface name to the material it
# should use instead (e.g. a tintable paint). Every surface of the result is
# named after the first surface merged into it.
static func merged(parts: Array, swap: Dictionary = {}) -> ArrayMesh:
	var groups := {} # Material -> [SurfaceTool, name]
	var order: Array = []
	for part: Array in parts:
		var mesh: Mesh = part[0]
		var xf: Transform3D = part[1]
		for si in mesh.get_surface_count():
			var nm: String = mesh.surface_get_name(si) if mesh is ArrayMesh else ""
			var mat: Material = swap.get(nm, mesh.surface_get_material(si))
			if not groups.has(mat):
				var st := SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[mat] = [st, nm]
				order.append(mat)
			var one := SurfaceTool.new()
			one.create_from(mesh, si)
			var arrays := one.commit_to_arrays()
			_append(groups[mat][0], arrays, xf)
	var out := ArrayMesh.new()
	for mat: Material in order:
		var st: SurfaceTool = groups[mat][0]
		st.index()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
		var si := out.get_surface_count() - 1
		out.surface_set_material(si, mat)
		out.surface_set_name(si, String(groups[mat][1]))
	return with_lods(out)


# Append triangle arrays (indexed or not) to `st` through `xf`, keeping
# normals, UVs and colours.
static func _append(st: SurfaceTool, arrays: Array, xf: Transform3D) -> void:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals = arrays[Mesh.ARRAY_NORMAL]
	var uvs = arrays[Mesh.ARRAY_TEX_UV]
	var colors = arrays[Mesh.ARRAY_COLOR]
	var idx = arrays[Mesh.ARRAY_INDEX]
	var nb := xf.basis.inverse().transposed()
	var order: PackedInt32Array = idx if idx != null and (idx as PackedInt32Array).size() > 0 else PackedInt32Array(range(verts.size()))
	for i: int in order:
		if colors != null and (colors as PackedColorArray).size() > i:
			st.set_color(colors[i])
		else:
			st.set_color(Color.WHITE)
		if uvs != null and (uvs as PackedVector2Array).size() > i:
			st.set_uv(uvs[i])
		else:
			st.set_uv(Vector2.ZERO)
		if normals != null and (normals as PackedVector3Array).size() > i:
			st.set_normal((nb * (normals[i] as Vector3)).normalized())
		st.add_vertex(xf * verts[i])

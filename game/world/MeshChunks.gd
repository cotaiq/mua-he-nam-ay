extends RefCounted
# game/world/MeshChunks.gd — splits a non-indexed triangle surface (Mesh
# arrays) into pieces of at most `max_verts` vertices, whole triangles each, so
# a huge surface (the market's goods, ~190k vertices) goes into the scene a
# piece per frame. An indexed or small surface comes back whole.


static func split(arrays: Array, max_verts: int) -> Array:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var n := verts.size()
	if n <= max_verts or arrays[Mesh.ARRAY_INDEX] != null:
		return [arrays]
	var step := maxi(3, max_verts - max_verts % 3)
	var out: Array = []
	var a := 0
	while a < n:
		var b := mini(n, a + step)
		var part: Array = []
		part.resize(Mesh.ARRAY_MAX)
		for t in Mesh.ARRAY_MAX:
			var src = arrays[t]
			if src == null:
				continue
			var per := _per_vertex(t, src, n)
			if per <= 0:
				part[t] = src
			else:
				part[t] = src.slice(a * per, b * per)
		out.append(part)
		a = b
	return out


# How many entries of the array go with one vertex (0: not per-vertex).
static func _per_vertex(t: int, src, n: int) -> int:
	if t == Mesh.ARRAY_INDEX:
		return 0
	var size: int = src.size()
	if size == 0 or size % n != 0:
		return 0
	return size / n

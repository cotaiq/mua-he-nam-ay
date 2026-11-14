extends "res://tests/TestCase.gd"
const MeshChunks = preload("res://game/world/MeshChunks.gd")


func test_split_keeps_whole_triangles_and_every_attribute() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 1000:
		st.set_color(Color(float(i) / 1000.0, 0, 0))
		st.set_uv(Vector2(i, 0))
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(i, 0, 0))
		st.add_vertex(Vector3(i, 0, 1))
		st.add_vertex(Vector3(i + 1, 0, 0))
	var arrays := st.commit_to_arrays()
	var parts := MeshChunks.split(arrays, 400)
	var total := 0
	for p: Array in parts:
		var v: PackedVector3Array = p[Mesh.ARRAY_VERTEX]
		check(v.size() <= 400 and v.size() % 3 == 0, "a piece holds whole triangles under the cap (%d)" % v.size())
		check((p[Mesh.ARRAY_NORMAL] as PackedVector3Array).size() == v.size(), "normals follow the vertices")
		check((p[Mesh.ARRAY_TEX_UV] as PackedVector2Array).size() == v.size(), "uvs follow the vertices")
		check((p[Mesh.ARRAY_COLOR] as PackedColorArray).size() == v.size(), "colours follow the vertices")
		total += v.size()
	check(total == 3000, "every vertex is kept (%d)" % total)
	check((parts[1][Mesh.ARRAY_VERTEX] as PackedVector3Array)[0] == (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)[399], "pieces follow on in order")
	var small := MeshChunks.split(arrays, 5000)
	check(small.size() == 1, "a small surface stays whole")

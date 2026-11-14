extends SceneTree
# tools/meshy/ProbeLods.gd [names] — the triangle count of each LOD that
# MeshLod.with_lods gives a fitted Meshy mesh (ImporterMesh.generate_lods with
# the same settings), per surface (headless).

const MeshyFit = preload("res://game/world/MeshyFit.gd")


func _init() -> void:
	var names: Array = Array(OS.get_cmdline_user_args())
	if names.is_empty():
		names = ["shop_2f_market", "tower_office"]
	for n in names:
		var f := MeshyFit.fitted(String(n))
		if f.is_empty():
			continue
		var m: ArrayMesh = f.mesh
		var im := ImporterMesh.new()
		for si in m.get_surface_count():
			var st := SurfaceTool.new()
			st.create_from(m, si)
			st.index()
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
		im.generate_lods(25.0, 60.0, [])
		for si in im.get_surface_count():
			var counts: Array = [(im.get_surface_arrays(si)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3]
			for l in im.get_surface_lod_count(si):
				counts.append(im.get_surface_lod_indices(si, l).size() / 3)
			print("%s surface %d verts %d tris per LOD %s" % [n, si, (im.get_surface_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), counts])
	quit(0)

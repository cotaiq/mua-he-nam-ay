extends SceneTree
# tools/meshy/SimplifyShapes.gd — the shape of each Meshy LOD, simplified by
# Godot's own meshoptimizer pass (ImporterMesh.generate_lods) on the welded
# positions only (no UVs, no normals: Meshy's atlas puts ~95 % of the vertices
# on a seam, and with them in the way the simplifier can take nothing). Writes
# <out_dir>/<name>_l<i>.glb, one per target share, for
# tools/meshy/blender_lods.py to give UVs, normals and a baked texture.
# Headless:
#   godot --headless --path D:/game --script res://tools/meshy/SimplifyShapes.gd -- <src.glb> <out_dir> <share> [<share> ...] [-- <src.glb> ...]


const MeshyFit = preload("res://game/world/MeshyFit.gd")


func _initialize() -> void:
	var jobs: Array = [[]]
	for a in OS.get_cmdline_user_args():
		if a == "--":
			jobs.append([])
		else:
			jobs[-1].append(a)
	for job: Array in jobs:
		if job.size() >= 3:
			_simplify(job[0], job[1], job.slice(2))
	quit(0)


func _simplify(src: String, out_dir: String, shares: Array) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(src, state) != OK:
		print("SIMPLIFY cannot read ", src)
		return
	var root := doc.generate_scene(state)
	# the cuts fit.json throws away (parts named "drop": the loco's strip of
	# track, the bicycle's stray bits) are left out of the LODs too
	var sp: Dictionary = MeshyFit.spec(src.get_file().get_basename())
	var cuts: Array = sp.get("cut", [])
	var parts: Array = sp.get("parts", [])
	# every surface welded into one: positions only, the transform applied
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tris := 0
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var xf := mi.global_transform if mi.is_inside_tree() else _xf_of(mi, root)
		var m := mi.mesh
		for si in m.get_surface_count():
			var arr := m.surface_get_arrays(si)
			var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var idx = arr[Mesh.ARRAY_INDEX]
			var ind: PackedInt32Array = idx if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0 else PackedInt32Array(range(v.size()))
			for t in range(0, ind.size() - 2, 3):
				var a := xf * v[ind[t]]
				var b := xf * v[ind[t + 1]]
				var c := xf * v[ind[t + 2]]
				var ci := MeshyFit._tri_cut(a, b, c, cuts) if not cuts.is_empty() else -1
				if ci >= 0 and ci < parts.size() and parts[ci] == "drop":
					continue
				st.add_vertex(a)
				st.add_vertex(b)
				st.add_vertex(c)
				tris += 1
	root.free()
	st.index()
	var arrays := st.commit_to_arrays()
	var im := ImporterMesh.new()
	im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# no normals given: every vertex is one (normal_merge 180, never split)
	im.generate_lods(180.0, 180.0, [])
	var base: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var levels: Array = [base]
	for li in im.get_surface_lod_count(0):
		levels.append(im.get_surface_lod_indices(0, li))
	var name := src.get_file().get_basename()
	DirAccess.make_dir_recursive_absolute(out_dir)
	for i in shares.size():
		var want := float(shares[i]) * tris
		# the level nearest the target (the simplifier halves per level) among
		# those that keep the outline: one that lost a rooftop or a pot (its
		# bounds shrink by more than 4 % on a side) would pop at the switch
		var pick: PackedInt32Array = levels[0]
		var full := _bounds(arrays[Mesh.ARRAY_VERTEX], levels[0])
		for lv: PackedInt32Array in levels:
			var b := _bounds(arrays[Mesh.ARRAY_VERTEX], lv)
			var slack := full.size * 0.04
			if ((b.position - full.position).abs() - slack).max(Vector3.ZERO) != Vector3.ZERO or ((b.end - full.end).abs() - slack).max(Vector3.ZERO) != Vector3.ZERO:
				continue
			if absf(log(lv.size() / 3.0 / want)) < absf(log(pick.size() / 3.0 / want)):
				pick = lv
		var out := arrays.duplicate()
		out[Mesh.ARRAY_INDEX] = pick
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
		var node := MeshInstance3D.new()
		node.name = name
		node.mesh = am
		var d2 := GLTFDocument.new()
		var s2 := GLTFState.new()
		d2.append_from_scene(node, s2)
		var path := out_dir.path_join("%s_l%d.glb" % [name, i + 1])
		d2.write_to_filesystem(s2, path)
		node.free()
		print("SIMPLIFY %s l%d %d -> %d tris (levels %s)" % [name, i + 1, tris, pick.size() / 3, ",".join(levels.map(func(l): return str(l.size() / 3)))])


func _bounds(verts: PackedVector3Array, ind: PackedInt32Array) -> AABB:
	var lo := Vector3(INF, INF, INF)
	var hi := -lo
	for k in ind:
		lo = lo.min(verts[k])
		hi = hi.max(verts[k])
	return AABB(lo, hi - lo)


func _xf_of(n: Node3D, root: Node) -> Transform3D:
	var xf := n.transform
	var p := n.get_parent()
	while p != null and p != root and p is Node3D:
		xf = (p as Node3D).transform * xf
		p = p.get_parent()
	if p == root and root is Node3D:
		xf = (root as Node3D).transform * xf
	return xf

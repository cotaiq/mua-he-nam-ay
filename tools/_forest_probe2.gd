extends SceneTree
# Diagnostic only: mouth geometry of snap_jaw and treant bind size.

func _init() -> void:
	var ps := load("res://assets/characters/monsters/snap_jaw.glb") as PackedScene
	var n: Node = ps.instantiate()
	var mi: MeshInstance3D = n.find_children("", "MeshInstance3D", true, false)[0]
	var arrays := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	# grid over y (0.0..0.95) and z (0.0..0.9): count and mean |x|
	var head := "y\\z   "
	for z in range(0, 10):
		head += " %4.1f" % (z * 0.09)
	print(head)
	for yi in range(0, 10):
		var y0 := yi * 0.095
		var line := "%.2f " % y0
		for zi in range(0, 10):
			var z0 := zi * 0.09
			var c := 0
			for v in verts:
				if v.y >= y0 and v.y < y0 + 0.095 and v.z >= z0 and v.z < z0 + 0.09:
					c += 1
			line += "%4d " % c
		print(line)
	# how far the maw opens: highest points and their z
	var best := Vector3.ZERO
	var besty := -INF
	for v in verts:
		if v.y > besty:
			besty = v.y
			best = v
	print("topmost ", best)
	n.free()

	var tp := load("res://assets/characters/npc/treant.glb") as PackedScene
	var t: Node = tp.instantiate()
	for m: MeshInstance3D in t.find_children("", "MeshInstance3D", true, false):
		var ab := m.get_aabb()
		print("treant mesh ", m.name, " aabb ", ab)
	var sk: Skeleton3D = t.find_children("", "Skeleton3D", true, false)[0]
	for b in ["root", "pelvis", "spine_03", "Head", "hand_r", "foot_l"]:
		var i := sk.find_bone(b)
		if i >= 0:
			print("treant bone ", b, " rest ", sk.get_bone_global_rest(i).origin)
	t.free()
	quit()

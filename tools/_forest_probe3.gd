extends SceneTree
# Diagnostic only: where the snap_jaw's upper and lower jaw halves split.

func _init() -> void:
	var ps := load("res://assets/characters/monsters/snap_jaw.glb") as PackedScene
	var n: Node = ps.instantiate()
	var mi: MeshInstance3D = n.find_children("", "MeshInstance3D", true, false)[0]
	var arrays := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	# height histogram of the upper half (y > 0)
	var bins := 20
	var counts := []
	counts.resize(bins)
	counts.fill(0)
	for v in verts:
		if v.y > -0.05:
			var b := clampi(int((v.y + 0.05) / 1.0 * bins), 0, bins - 1)
			counts[b] += 1
	for b in bins:
		var y := -0.05 + float(b) / bins
		print("y %.2f  %d" % [y, counts[b]])
	# x spread at the top of each half
	for y0 in [0.0, 0.2, 0.4, 0.6, 0.8]:
		var xl := INF
		var xh := -INF
		var zl := INF
		var zh := -INF
		for v in verts:
			if v.y >= y0 and v.y < y0 + 0.2:
				xl = minf(xl, v.x)
				xh = maxf(xh, v.x)
				zl = minf(zl, v.z)
				zh = maxf(zh, v.z)
		print("band y %.1f  x %.2f..%.2f  z %.2f..%.2f" % [y0, xl, xh, zl, zh])
	# the tallest points with their x
	var top := []
	for v in verts:
		if v.y > 0.75:
			top.append(v)
	print("verts above y=0.75: ", top.size())
	for i in mini(10, top.size()):
		print("   ", top[i])
	n.free()
	quit()

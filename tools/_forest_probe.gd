extends SceneTree
# Diagnostic only: forest GLB geometry/materials. Headless:
#   godot --headless --path D:/game --script res://tools/_forest_probe.gd

func _init() -> void:
	_probe("res://assets/characters/monsters/snap_jaw.glb", true)
	_probe("res://assets/characters/animals/Boar.glb", false)
	_bones("res://assets/characters/npc/treant.glb")
	quit()


func _probe(path: String, slabs: bool) -> void:
	print("\n=== ", path)
	var ps := load(path) as PackedScene
	if ps == null:
		print("LOAD FAILED")
		return
	var n: Node = ps.instantiate()
	var meshes := n.find_children("", "MeshInstance3D", true, false)
	for mi: MeshInstance3D in meshes:
		var mesh: Mesh = mi.mesh
		if mesh == null:
			print("  ", mi.name, " (no mesh)")
			continue
		var ab := mi.get_aabb()
		print("  ", mi.name, " aabb ", ab, " xf ", mi.transform)
		for s in mesh.get_surface_count():
			var m: Material = mesh.surface_get_material(s)
			var info := ""
			if m is BaseMaterial3D:
				var b := m as BaseMaterial3D
				info = " albedo=%s tex=%s vcol=%s metal=%.2f rough=%.2f" % [b.albedo_color, b.albedo_texture.resource_path if b.albedo_texture else "-", b.vertex_color_use_as_albedo, b.metallic, b.roughness]
			print("    surf", s, " mat=", m, info)
		var arrays := mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		print("    verts ", verts.size(), " indexed=", not (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).is_empty())
		if not slabs:
			continue
		var lo := Vector3(INF, INF, INF)
		var hi := -lo
		for v in verts:
			lo = lo.min(v)
			hi = hi.max(v)
		print("    local bounds ", lo, " .. ", hi)
		# per height band: z extent, so the mouth side shows
		var bands := 8
		for b in bands:
			var y0 := lo.y + (hi.y - lo.y) * float(b) / bands
			var y1 := lo.y + (hi.y - lo.y) * float(b + 1) / bands
			var zl := INF
			var zh := -INF
			var cnt := 0
			for v in verts:
				if v.y >= y0 and v.y < y1:
					zl = minf(zl, v.z)
					zh = maxf(zh, v.z)
					cnt += 1
			if cnt > 0:
				print("      y %.2f..%.2f  z %.2f..%.2f  n=%d" % [y0, y1, zl, zh, cnt])
	n.free()


func _bones(path: String) -> void:
	print("\n=== ", path)
	var ps := load(path) as PackedScene
	if ps == null:
		print("LOAD FAILED")
		return
	var n: Node = ps.instantiate()
	var sk: Skeleton3D = n.find_children("", "Skeleton3D", true, false)[0]
	var names: Array[String] = []
	for i in sk.get_bone_count():
		names.append(sk.get_bone_name(i))
	print("  bones ", names.size(), ": ", names)
	n.free()

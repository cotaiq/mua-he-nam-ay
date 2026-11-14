extends SceneTree
# tools/meshy/ExportKits.gd — the Meshy models as the game puts them together
# (MeshyFit: the body with its cut pieces, each piece at its pivot), written as
# GLBs for a look in Blender without opening a game window (headless):
#   artifacts/meshy_assets/kits/<name>.glb        pieces at rest
#   artifacts/meshy_assets/kits/<name>_spun.glb   every wheel turned 60 degrees
#                                                 round its axle (a lumpy or
#                                                 off-centre wheel shows)
#   godot --headless --path D:/game --script res://tools/meshy/ExportKits.gd -- bus truck ...

const MeshyFit = preload("res://game/world/MeshyFit.gd")
const OUT := "res://artifacts/meshy_assets/kits/"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for name in OS.get_cmdline_user_args():
		if name.begins_with("--") or not MeshyFit.has(name):
			continue
		for spun in [false, true]:
			_export(name, spun)
	quit(0)


func _export(name: String, spun: bool) -> void:
	var f := MeshyFit.fitted(name)
	var root := Node3D.new()
	root.name = name
	var body := MeshInstance3D.new()
	body.name = "Body"
	body.mesh = f.mesh
	root.add_child(body)
	var i := 0
	var parts: Array = MeshyFit.spec(name).get("parts", [])
	for pi in f.pieces.size():
		var pc = f.pieces[pi]
		if not (pc is Dictionary) or (pc as Dictionary).is_empty() or (pi < parts.size() and parts[pi] == "drop"):
			continue
		var mi := MeshInstance3D.new()
		mi.name = "Piece%d" % i
		mi.mesh = pc.mesh
		mi.position = pc.centre
		if spun:
			mi.rotation = Vector3(deg_to_rad(60.0), 0.0, 0.0) # wheels turn round their X axle
		root.add_child(mi)
		i += 1
	if not spun:
		_godot_lods(root, f.mesh)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	doc.append_from_scene(root, state)
	var path := OUT + name + ("_spun" if spun else "") + ".glb"
	doc.write_to_filesystem(state, ProjectSettings.globalize_path(path))
	var full := 0
	for si in f.mesh.get_surface_count():
		full += f.mesh.surface_get_array_index_len(si) / 3
	print("KIT %s body tris %d pieces %d -> %s" % [name, full, i, path])
	root.free()


# The LOD levels Godot's own simplifier (MeshLod.with_lods) gave the body, each
# its own node "GodotLod<i>" set off to the side by 1.2 body widths per level,
# with the edge length that switches it in.
func _godot_lods(root: Node3D, m: ArrayMesh) -> void:
	var w := m.get_aabb().size.x * 1.2
	var levels := {}
	for si in m.get_surface_count():
		var d: Dictionary = RenderingServer.mesh_get_surface(m.get_rid(), si)
		var lods: Array = d.get("lods", [])
		for li in lods.size():
			levels[li] = true
	for li in levels.keys():
		var out := ArrayMesh.new()
		var tris := 0
		var edge := 0.0
		for si in m.get_surface_count():
			var arr := m.surface_get_arrays(si)
			var d: Dictionary = RenderingServer.mesh_get_surface(m.get_rid(), si)
			var lods: Array = d.get("lods", [])
			if li >= lods.size():
				continue
			var bytes: PackedByteArray = lods[li]["index_data"]
			edge = float(lods[li]["edge_length"])
			var ind := PackedInt32Array()
			var big: bool = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() > 65535
			var n: int = bytes.size() / (4 if big else 2)
			ind.resize(n)
			for k in n:
				ind[k] = bytes.decode_u32(k * 4) if big else bytes.decode_u16(k * 2)
			arr[Mesh.ARRAY_INDEX] = ind
			tris += n / 3
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			out.surface_set_material(out.get_surface_count() - 1, m.surface_get_material(si))
		var mi := MeshInstance3D.new()
		mi.name = "GodotLod%d" % (li + 1)
		mi.mesh = out
		mi.position = Vector3(w * (li + 1), 0, 0)
		root.add_child(mi)
		print("  godot lod %d tris %d edge %.3f" % [li + 1, tris, edge])

extends SceneTree

func _initialize() -> void:
	var terrain = load("res://assets/terrain.glb").instantiate()
	for mi in terrain.find_children("", "MeshInstance3D", true, false):
		for surface in mi.mesh.get_surface_count():
			var material = mi.mesh.surface_get_material(surface)
			var arrays = mi.mesh.surface_get_arrays(surface)
			print(mi.name, " material=", material, " vertex=", material.vertex_color_use_as_albedo if material else false, " color=", arrays[Mesh.ARRAY_COLOR].slice(0, 2) if arrays[Mesh.ARRAY_COLOR] != null else "none")
	terrain.free()
	quit()

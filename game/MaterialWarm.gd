extends RefCounted
# game/MaterialWarm.gd — compiles a material's shader now. A BaseMaterial3D
# builds and compiles its shader the first time it is put on an instance
# (~150-200 ms on the main thread); creating it alone does not. Called at
# load for the materials the streamed world puts on new meshes in play.


static func warm(m: Material) -> void:
	if m == null:
		return
	var mi := MeshInstance3D.new()
	mi.material_override = m
	mi.free()

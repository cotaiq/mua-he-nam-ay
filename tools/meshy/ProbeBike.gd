extends SceneTree
# tools/meshy/ProbeBike.gd — prints the Meshy bicycle's fit (headless): the
# pieces cut from the body and their triangle counts, the measures Bicycle
# takes from them, and the parked collider boxes.
#   godot --headless --path D:/game --script res://tools/meshy/ProbeBike.gd

const Bicycle = preload("res://game/life/vehicles/Bicycle.gd")
const MeshyFit = preload("res://game/world/MeshyFit.gd")


func _init() -> void:
	var f := MeshyFit.fitted("bicycle")
	print("aabb ", f.aabb, " scale ", f.scale)
	var names: Array = MeshyFit.spec("bicycle").get("parts", [])
	for i in (f.pieces as Array).size():
		var pc: Dictionary = f.pieces[i]
		if pc.is_empty():
			print("piece ", names[i], " EMPTY")
			continue
		var tris := 0
		for si in (pc.mesh as Mesh).get_surface_count():
			tris += (pc.mesh as ArrayMesh).surface_get_array_index_len(si) / 3 if (pc.mesh as ArrayMesh).surface_get_array_index_len(si) > 0 else (pc.mesh as ArrayMesh).surface_get_array_len(si) / 3
		print("piece %s centre %s size %s tris %d" % [names[i], pc.centre, pc.size, tris])
	var b = Bicycle.new()
	b.setup(null)
	root.add_child(b)
	print("geo rear_z %.3f front_z %.3f wheel_r %.3f hip %s saddle %s bb %s" % [b.geo.rear_z, b.geo.front_z, b.geo.wheel_r, b.geo.hip_seat, b.geo.get("saddle_top"), b.geo.get("bb")])
	print("grip_l ", b.grip_l.position, " grip_r ", b.grip_r.position, " pedal_l ", b.pedal_l.global_position)
	for cs in b.body.get_children():
		print("  box ", cs.position, " ", (cs.shape as BoxShape3D).size)
	quit(0)

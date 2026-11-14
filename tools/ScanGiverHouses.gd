extends SceneTree
# Plan 3 Q3 helper (headless): footprints of the houses around each giver spot,
# found with horizontal rays at 1.2 m over the village colliders. Prints for each
# giver the wall hits along x and z lines so the door side can be read off.
# godot --headless --path . --script res://tools/ScanGiverHouses.gd


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(20)
	var space: PhysicsDirectSpaceState3D = root.world_3d.direct_space_state
	var gv = scene.givers
	for e in gv.entries:
		var id := str(e.id)
		if id == "me":
			continue
		var p: Vector3 = gv.pos_of(id)
		print("== ", id, " pos=", p)
		var hits := {}
		# plan view: ray from far +z / -z / +x / -x through a lattice, y = 1.2
		var y := p.y + 1.2
		var lines: Array = []
		for dx in range(-7, 8):
			var x := p.x + float(dx)
			var a := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, y, p.z + 9.0), Vector3(x, y, p.z - 9.0), 1))
			var b := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, y, p.z - 9.0), Vector3(x, y, p.z + 9.0), 1))
			lines.append("x=%.1f  from+z: %s  from-z: %s" % [x, ("z=%.2f" % a.position.z) if not a.is_empty() else "-", ("z=%.2f" % b.position.z) if not b.is_empty() else "-"])
		for l in lines:
			print(l)
		for dz in range(-7, 8):
			var z := p.z + float(dz)
			var a := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x + 9.0, y, z), Vector3(p.x - 9.0, y, z), 1))
			var b := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x - 9.0, y, z), Vector3(p.x + 9.0, y, z), 1))
			print("z=%.1f  from+x: %s  from-x: %s" % [z, ("x=%.2f" % a.position.x) if not a.is_empty() else "-", ("x=%.2f" % b.position.x) if not b.is_empty() else "-"])
	quit(0)

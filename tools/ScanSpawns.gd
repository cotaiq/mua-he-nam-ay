extends "res://tools/CaptureWorld.gd"
# Open ground for enemy and animal zones: flat, dry, clear of houses, roads and
# drawn ground, in three kinds: valley lawns, rice fields (flat ground with water
# near) and mountain slopes. Writes artifacts/m2mr/spawn_scan.json.
#   godot --headless --path D:/game --script res://tools/ScanSpawns.gd -- --fresh --no-opening


func _box_free(space: PhysicsDirectSpaceState3D, scene, x: float, z: float, g: float, half: float, h: float) -> bool:
	var box := BoxShape3D.new()
	box.size = Vector3(half * 2.0, h, half * 2.0)
	var sq := PhysicsShapeQueryParameters3D.new()
	sq.shape = box
	sq.transform = Transform3D(Basis.IDENTITY, Vector3(x, g + 0.6 + h * 0.5, z))
	sq.collision_mask = 1
	sq.exclude = [scene.player.get_rid()]
	return space.intersect_shape(sq, 1).is_empty()


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(200)
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var vd = scene.valley_dressing
	var mt = scene.mountains
	var tr = scene.transit
	var out := {"lawn": [], "rice": [], "mount": []}
	var home := Vector2(0, 16)
	var x := -150.0
	while x <= 150.0:
		var z := -200.0
		while z <= 90.0:
			var g: float = scene._ground_height(x, z)
			var flat := true
			for d in [Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
				if absf(scene._ground_height(x + d.x, z + d.y) - g) > 0.35:
					flat = false
					break
			if flat and not vd.water_near(x, z, 3.0) and (mt == null or not mt.in_zone(x, z)):
				var q := PhysicsRayQueryParameters3D.create(Vector3(x, g + 3, z), Vector3(x, g - 1, z), 1 << 18)
				if space.intersect_ray(q).is_empty() and _box_free(space, scene, x, z, g, 4.0, 2.0) and not (tr != null and tr.on_road(x, z, 3.0)):
					var near_water: bool = vd.water_near(x, z, 14.0)
					var far := Vector2(x, z).distance_to(home)
					if near_water and x > 15.0:
						out.rice.append([x, z, g, far])
					else:
						out.lawn.append([x, z, g, far])
			z += 6.0
		x += 6.0
	var a := 0.0
	while a < TAU:
		var r := 120.0
		while r <= 420.0:
			var px := cos(a) * r
			var pz := sin(a) * r - 120.0
			if mt != null and mt.in_zone(px, pz):
				var h: float = mt.height(px, pz)
				var g2: float = scene._ground_height(px, pz)
				var slope := absf(mt.height(px + 3.0, pz) - h) + absf(mt.height(px, pz + 3.0) - h)
				if h > 4.0 and slope < 1.6 and absf(g2 - h) < 0.6 and not vd.water_near(px, pz, 4.0) and not (tr != null and tr.on_road(px, pz, 8.0)):
					if Vector2(px, pz).distance_to(Vector2(68.1, -378.0)) > 30.0 and Vector2(px, pz).distance_to(Vector2(43.0, -213.0)) > 25.0:
						out.mount.append([px, pz, h, r])
			r += 14.0
		a += 0.07
	print("SCAN lawn=%d rice=%d mount=%d" % [out.lawn.size(), out.rice.size(), out.mount.size()])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/m2mr"))
	var f := FileAccess.open("res://artifacts/m2mr/spawn_scan.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out))
	f.close()
	quit()

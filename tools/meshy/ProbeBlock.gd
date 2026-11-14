extends SceneTree
# tools/meshy/ProbeBlock.gd -- at=x,z [r=0.6]: every collider in a box round a
# ground point of the real scene (headless), with its owner's path. Used to
# find what blocks a walk (VerifyGame's "stuck at" lines).

var scene


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var at := Vector2(20.0, -144.0)
	var r := 0.6
	for a in OS.get_cmdline_user_args():
		if a.begins_with("at="):
			var p := a.substr(3).split(",")
			at = Vector2(float(p[0]), float(p[1]))
		if a.begins_with("r="):
			r = float(a.substr(2))
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await _frames(30)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 120000:
		var gc = scene.get("ground_cover")
		if gc == null or gc.done:
			break
		await _frames(10)
	await _frames(60)
	await physics_frame
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var down := PhysicsRayQueryParameters3D.create(Vector3(at.x, 200, at.y), Vector3(at.x, -50, at.y))
	var hit := space.intersect_ray(down)
	var y: float = hit.position.y if hit else 0.0
	print("PROBE ground y %.2f under %s (%s)" % [y, at, hit.collider.get_path() if hit else "none"])
	for mask in [1, 1 << 18]:
		var dq := PhysicsRayQueryParameters3D.create(Vector3(at.x, 200, at.y), Vector3(at.x, -50, at.y), mask)
		var dh := space.intersect_ray(dq)
		print("PROBE mask %d: %s" % [mask, ("y %.3f %s" % [dh.position.y, dh.collider.get_path()]) if dh else "none"])
	var wb = scene.get("water_bed")
	if wb != null:
		for dz in [-1, 0, 1]:
			var row := ""
			for dx in [-1, 0, 1]:
				var k := Vector2i(floori(at.x) + dx, floori(at.y) + dz)
				row += " [%s floor %s bed %s]" % [k, ("%.2f" % wb.floor_y[k]) if wb.floor_y.has(k) else "-", ("%.2f" % wb.bed[k]) if wb.bed.has(k) else "-"]
			print("PROBE bed" + row)
	var vd = scene.get("valley_dressing")
	if vd != null:
		print("PROBE water: is_water %s" % [vd.is_water(at.x, at.y) if vd.has_method("is_water") else "?"])
	var box := BoxShape3D.new()
	box.size = Vector3(r * 2.0, 1.4, r * 2.0)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.collision_mask = 0xFFFFFFFF
	var hits := []
	var to := at
	for a in OS.get_cmdline_user_args():
		if a.begins_with("to="):
			var p2 := a.substr(3).split(",")
			to = Vector2(float(p2[0]), float(p2[1]))
	var n := maxi(1, int(at.distance_to(to) / 0.25))
	var seen := {}
	for i in n + 1:
		var c2 := at.lerp(to, float(i) / float(n))
		q.transform = Transform3D(Basis(), Vector3(c2.x, y + 0.95, c2.y))
		for h in space.intersect_shape(q, 64):
			var key := "%s#%d" % [h.collider.get_instance_id(), h.shape]
			if not seen.has(key):
				seen[key] = true
				print("PROBE at %s" % c2)
				hits.append(h)
	for h in hits:
		var c = h.collider
		print("PROBE hit %s layer %d shape %d" % [c.get_path() if c is Node else str(c), c.collision_layer if c is CollisionObject3D else -1, h.shape])
		if c is CollisionObject3D:
			var own: int = c.shape_find_owner(h.shape)
			var sh: Shape3D = c.shape_owner_get_shape(own, 0)
			var o = c.shape_owner_get_owner(own)
			print("PROBE   %s %s at %s name %s meta %s" % [sh.get_class(), sh.size if sh is BoxShape3D else "", (c.global_transform * c.shape_owner_get_transform(own)).origin, o.name if o is Node else "", o.get_meta_list() if o is Node else []])
	print("PROBE DONE")
	quit(0)

extends SceneTree
# tools/AuditVehicles.gd — every Meshy vehicle as the game builds it: its
# colliders (shapes, layer), its wheels (how many, and whether they turn while
# it moves), its distance LODs; the boats' colliders. Headless:
#   godot --headless --path D:/game --script res://tools/AuditVehicles.gd -- --fresh --no-opening
# Prints AUDIT lines and a summary.

const Minsk = preload("res://game/combat_fx/Minsk.gd")

var scene
var problems: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shapes(body: Node) -> int:
	if body == null:
		return 0
	var n := 0
	for c in body.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape != null and not (c as CollisionShape3D).disabled:
			n += 1
	return n


func _lods(parent: Node) -> int:
	var n := 0
	for c in parent.get_children():
		if c.name.begins_with("Lod"):
			n += 1
	return n


func _note(ok: bool, line: String) -> void:
	print(("AUDIT " if ok else "AUDIT FAIL ") + line)
	if not ok:
		problems.append(line)


func _run() -> void:
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await _frames(30)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 120000:
		var gc = scene.get("ground_cover")
		var town = scene.get("world_town")
		if (gc == null or gc.done) and (town == null or town.plan_ready):
			break
		await _frames(10)
	await _fleet()
	await _trains()
	await _minsk()
	_bike()
	# the city's traffic lives only round the player there
	scene._quick_travel(2)
	await _frames(400)
	await _city()
	scene._quick_travel(5)
	await _frames(300)
	_boats()
	scene._quick_travel(6)
	await _frames(300)
	_boats()
	print("AUDIT SUMMARY %d problem(s)" % problems.size())
	for p in problems:
		print("  - ", p)
	quit(0)


# The village/transit fleet: hull, wheels turning, LODs.
func _fleet() -> void:
	var veh = scene.vehicles
	if veh == null:
		_note(false, "no vehicles")
		return
	var before := {}
	for v: Dictionary in veh.fleet:
		before[v.i] = [float(v.get("spin", 0.0)), (v.wheels as Array).map(func(w): return (w.node as Node3D).rotation.x)]
	await _frames(120)
	var by_kind := {}
	for v: Dictionary in veh.fleet:
		var k: String = str(v.kind)
		var meshy: String = str(v.get("meshy", ""))
		var mesh_parent: Node = (v.mesh as Node).get_parent()
		var turned := false
		var rots: Array = before[v.i][1]
		for wi in (v.wheels as Array).size():
			if absf((v.wheels[wi].node as Node3D).rotation.x - float(rots[wi])) > 0.01:
				turned = true
		var moved: bool = absf(float(v.get("spin", 0.0)) - float(before[v.i][0])) > 0.01
		var key := "%s/%s" % [k, (v.mesh as MeshInstance3D).mesh.resource_name if meshy == "" else meshy]
		if not by_kind.has(key):
			by_kind[key] = {"n": 0, "shapes": _shapes(v.hull), "layer": (v.hull as CollisionObject3D).collision_layer, "wheels": (v.wheels as Array).size(), "turned": 0, "moving": 0, "lods": _lods(mesh_parent)}
		by_kind[key].n += 1
		if moved:
			by_kind[key].moving += 1
			if turned:
				by_kind[key].turned += 1
	for key in by_kind:
		var d: Dictionary = by_kind[key]
		_note(d.shapes > 0 and d.wheels > 0 and d.turned == d.moving, "fleet %s x%d: hull shapes %d (layer %d), wheels %d, turning on %d of %d moving, LODs %d" % [key, d.n, d.shapes, d.layer, d.wheels, d.turned, d.moving, d.lods])


func _trains() -> void:
	var rw = scene.railway
	if rw == null or rw.trains.is_empty():
		_note(false, "no trains")
		return
	for ti in rw.trains.size():
		var tr: Dictionary = rw.trains[ti]
		for car: Dictionary in tr.cars:
			var bog := 0
			for b: Dictionary in car.bogies:
				bog += (b.node as Node3D).get_child_count()
			_note(_shapes(car.hull) > 0 and bog > 0, "train %d %s: hull shapes %d (layer %d), bogie pieces %d, LODs %d" % [ti, (car.node as Node).name, _shapes(car.hull), (car.hull as CollisionObject3D).collision_layer, bog, _lods(car.node)])


# The police bike: built on its own, driven 30 m down a straight line.
func _minsk() -> void:
	var m = Minsk.new()
	m.setup(scene)
	scene.add_child(m)
	m.build()
	var p: Vector3 = scene.player.global_position + Vector3(4.0, 0.0, 0.0)
	m.global_position = p
	var path := PackedVector3Array([p, p + Vector3(0, 0, 30)])
	var r0: float = m._front_spin.rotation.x if m._front_spin != null else 0.0
	m.drive(path, 6.0)
	await _frames(60)
	var r1: float = m._front_spin.rotation.x if m._front_spin != null else 0.0
	var hull: Node = m.get_node_or_null("Hull")
	_note(_shapes(hull) > 0 and m._front_spin != null and absf(r1 - r0) > 0.01, "minsk: hull shapes %d, wheels %s, front wheel turned %.2f rad while driving" % [_shapes(hull), "2" if m._rear_spin != null else "missing", r1 - r0])
	m.queue_free()


func _bike() -> void:
	var b = scene.bike
	if b == null:
		_note(false, "no bicycle")
		return
	_note(b.rear_wheel != null and b.front_wheel != null and _shapes(b.body) > 0, "bicycle: parked body shapes %d, wheels %s (turned by wheel_angle while ridden)" % [_shapes(b.body), "2" if b.rear_wheel != null and b.front_wheel != null else "missing"])


func _city() -> void:
	var cl = scene.city_life
	if cl == null:
		_note(false, "no city life")
		return
	var rides: Array = cl.agents.filter(func(a): return a.get("kind") in ["moto", "car", "bus"] and a.get("built", false) and a.get("wheels") != null)
	var before: Array = []
	for a: Dictionary in rides:
		before.append([float(a.get("spin", 0.0)), (a.wheels as Array).map(func(w): return (w[0] as Node3D).rotation.x)])
	await _frames(120)
	var by_kind := {}
	for ai in rides.size():
		var a: Dictionary = rides[ai]
		if not is_instance_valid(a.get("body")):
			continue
		var turned := false
		var rots: Array = before[ai][1]
		for wi in (a.wheels as Array).size():
			if absf((a.wheels[wi][0] as Node3D).rotation.x - float(rots[wi])) > 0.01:
				turned = true
		var moved: bool = absf(float(a.get("spin", 0.0)) - float(before[ai][0])) > 0.01
		var k: String = a.kind
		if not by_kind.has(k):
			by_kind[k] = {"n": 0, "shapes": _shapes(a.hull), "wheels": (a.wheels as Array).size(), "turned": 0, "moving": 0, "lods": _lods(a.body)}
		by_kind[k].n += 1
		if moved:
			by_kind[k].moving += 1
			if turned:
				by_kind[k].turned += 1
	if by_kind.is_empty():
		_note(false, "city: no moving traffic built near the player")
	for k in by_kind:
		var d: Dictionary = by_kind[k]
		_note(d.shapes > 0 and d.wheels > 0 and d.turned == d.moving, "city %s x%d: hull shapes %d, wheels %d, turning on %d of %d moving, LODs %d" % [k, d.n, d.shapes, d.wheels, d.turned, d.moving, d.lods])


# Each Meshy boat near the player: a ray from above lands on the coast's
# collision (CoastCollision), not on the water or through it.
func _boats() -> void:
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var n := 0
	var solid := 0
	for mi: Node in scene.find_children("*", "MeshInstance3D", true, false):
		var nm := String(mi.name)
		if not (nm.begins_with("fishing_boat") or nm.begins_with("basket_boat")):
			continue
		var m3 := mi as MeshInstance3D
		if m3.global_position.distance_to(scene.player.global_position) > 400.0:
			continue
		n += 1
		# a little off the middle: the collider slabs meet there with a 4 cm gap
		var c: Vector3 = m3.global_transform * (m3.get_aabb().get_center() + Vector3(0.0, 0.0, 0.3))
		var q := PhysicsRayQueryParameters3D.create(c + Vector3(0, 20, 0), c - Vector3(0, 5, 0))
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and String((hit.collider as Node).name) == "CoastCollision":
			solid += 1
		else:
			print("AUDIT   %s at %s: ray from above hits %s" % [nm, str(c.snapped(Vector3.ONE * 0.1)), "nothing" if hit.is_empty() else "%s at y %.2f" % [(hit.collider as Node).name, (hit.position as Vector3).y]])
	_note(n == 0 or solid == n, "boats near %s: %d, standing on their own colliders %d" % [str(scene.player.global_position.snapped(Vector3.ONE)), n, solid])

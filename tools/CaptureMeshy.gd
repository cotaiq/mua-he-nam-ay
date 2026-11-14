extends "res://tools/CaptureWorld.gd"
# tools/CaptureMeshy.gd — the Meshy-made models in the game (tools/meshy_assets.py,
# game/world/MeshyFit.gd): the train held at a stop and shot from the front
# three-quarter, the side and above, plus whatever groups are asked for.
# PNGs in artifacts/world/meshy_<tag>_<shot>.png.
#   godot --position -4000,-4000 --resolution 1920x1080 --path D:/game --script res://tools/CaptureMeshy.gd -- --fresh --no-opening --no-clouds [--only=train] [--tag=x]

var tag := "x"
var only: Array = []


func _want(k: String) -> bool:
	return only.is_empty() or only.has(k)


func _pin(scene, hour: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": int(hour), "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.clock.free_minute = hour * 60.0


# Swings the camera round `look` (45-degree steps) until nothing but the
# subject stands between them: a wall or a tree in front spoiled shots.
func _open_view(scene, pos: Vector3, look: Vector3, subject: Node = null) -> Vector3:
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var off := pos - look
	for k in 8:
		var p := look + off.rotated(Vector3.UP, k * PI / 4.0)
		var q := PhysicsRayQueryParameters3D.create(p, look)
		var back := PhysicsRayQueryParameters3D.create(look + (p - look).normalized() * 1.0, p) # a camera inside a house: only the way out hits its wall
		var ex: Array[RID] = []
		if subject != null:
			for b in subject.find_children("*", "CollisionObject3D", true, false):
				ex.append((b as CollisionObject3D).get_rid())
			if subject is CollisionObject3D:
				ex.append((subject as CollisionObject3D).get_rid())
		q.exclude = ex
		back.exclude = ex
		var hit := space.intersect_ray(q)
		if (hit.is_empty() or (hit.position as Vector3).distance_to(look) < 1.0) and space.intersect_ray(back).is_empty():
			return p
	return pos


func _snap(scene, name: String, pos: Vector3, look: Vector3, settle := 20, subject: Node = null) -> void:
	pos = _open_view(scene, pos, look, subject)
	scene.free_cam = _safe_cam(scene, pos, look)
	# the camera is set here too: a paused tree doesn't run SceneRebuilder's follow
	scene.camera.global_position = scene.free_cam.pos
	scene.camera.look_at(look)
	await _frames(settle)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/world/meshy_%s_%s.png" % [tag, name]))
	print("SHOT ", name)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="):
			tag = a.substr(6)
		if a.begins_with("--only="):
			only = Array(a.substr(7).split(","))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/world"))
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(30)
	_pin(scene, 10.0)
	scene.combat.invulnerable_until = 1e9
	scene.realism.apply_quality(2)
	if _want("train"):
		await _train(scene)
	if _want("cars"):
		await _cars(scene)
	if _want("bike"):
		await _bike(scene)
	if _want("boats"):
		await _boats(scene)
	if _want("hamlet"):
		await _hamlet(scene)
	if _want("villa"):
		await _villa(scene)
	if _want("school"):
		await _school(scene)
	if _want("places"):
		await _places(scene)
	quit(0)


# Quick-travel stops seen at eye height and from 40 m up over 150 m of the
# streets (the town houses' LODs in the distance).
func _places(scene) -> void:
	for stop in [2, 3, 5, 0]:
		scene._quick_travel(stop)
		var t: Vector3 = scene.player.global_position
		await _settle_at(scene, t.x, t.z, 30000)
		await _frames(120)
		var p: Vector3 = scene.player.global_position
		var fwd: Vector3 = -(scene.camera as Camera3D).global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3.FORWARD
		var id: String = scene.QUICK_TRAVEL[stop][1]
		await _snap(scene, "place_%s_eye" % id, p - fwd * 4.0 + Vector3(0, 1.7, 0), p + fwd * 30.0 + Vector3(0, 1.5, 0), 30)
		await _snap(scene, "place_%s_high" % id, p - fwd * 20.0 + Vector3(0, 40.0, 0), p + fwd * 150.0, 30)


const HB = preload("res://game/life/village/HouseBuilder.gd")


# Walks the player's body along world points with real physics (like
# VerifyGame._walk); false when it gets stuck. Prints where it ended.
func _walk_route(scene, points: Array, label: String, max_ticks := 420) -> bool:
	for target in points:
		var t0 := Engine.get_physics_frames()
		while true:
			await physics_frame
			var p: Vector3 = scene.player.position
			var d := Vector2(target.x - p.x, target.z - p.z)
			if d.length() < 0.3:
				break
			if Engine.get_physics_frames() - t0 > max_ticks:
				print("WALK %s stuck at %s (local %s) heading for %s" % [label, p, HB.to_local(p), HB.to_local(target)])
				return false
			var v := d.normalized() * 2.4
			scene.player.velocity = Vector3(v.x, -0.5 if scene.player.is_on_floor() else scene.player.velocity.y - 0.3, v.y)
			scene.player.move_and_slide()
	print("WALK %s ok, ends at local %s" % [label, HB.to_local(scene.player.position)])
	return true


func _villa(scene) -> void:
	var c := HB.to_world(Vector3(-3.0, 0.0, -3.0))
	await _settle_at(scene, c.x, c.z, 20000)
	_pin(scene, 10.0)
	await _frames(30)
	var L := func(p: Vector3) -> Vector3: return HB.to_world(p)
	await _snap(scene, "villa_front", L.call(Vector3(5.5, 3.2, 12.5)), L.call(Vector3(-3.0, 3.6, -3.0)), 30, null)
	await _snap(scene, "villa_road", L.call(Vector3(-3.0, 1.7, 13.0)), L.call(Vector3(-3.0, 3.8, -2.0)), 10, null)
	await _snap(scene, "villa_stair", L.call(Vector3(7.0, 2.2, 1.5)), L.call(Vector3(2.6, 2.0, -2.2)), 10, null)
	await _snap(scene, "villa_balcony", L.call(Vector3(-0.5, 4.6, 1.0)), L.call(Vector3(-6.5, 3.9, 0.6)), 10, null)
	await _snap(scene, "villa_high", L.call(Vector3(9.0, 15.0, 13.0)), L.call(Vector3(-3.0, 3.0, -3.0)), 10, null)
	# inside: the camera is pinned (the player stands outside, out of shot)
	await _snap(scene, "villa_ground_in", L.call(Vector3(1.0, 1.75, -1.3)), L.call(Vector3(-6.0, 1.0, -5.4)), 20, null)
	await _snap(scene, "villa_ground_altar", L.call(Vector3(-3.0, 1.8, -1.2)), L.call(Vector3(-3.0, 1.3, -6.3)), 10, null)
	await _snap(scene, "villa_kitchen", L.call(Vector3(-2.2, 1.7, -1.4)), L.call(Vector3(1.2, 1.0, -4.0)), 10, null)
	await _snap(scene, "villa_upper_in", L.call(Vector3(1.0, HB.UPPER_Y + 1.7, -1.3)), L.call(Vector3(-6.0, HB.UPPER_Y + 0.9, -5.5)), 10, null)
	await _snap(scene, "villa_upper_study", L.call(Vector3(-2.0, HB.UPPER_Y + 1.7, -4.8)), L.call(Vector3(1.0, HB.UPPER_Y + 0.8, -1.5)), 10, null)
	# the colliders over the drawn house
	var house = scene.home.house if scene.home != null else null
	if house != null and house.body != null:
		_outline(scene, house.body)
		await _snap(scene, "villa_hull", L.call(Vector3(7.5, 6.0, 9.0)), L.call(Vector3(-2.0, 3.0, -3.0)), 6, null)
		_outline_clear()
	# real physics: the player walks up the stair to the balcony, and to the chest
	scene.free_cam = {}
	await _frames(3)
	var foot: Vector3 = L.call(Vector3(2.8, 0.0, 2.2))
	scene.player.position = foot + Vector3(0.0, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(10)
	var up := HB.route("up")
	var ok: bool = await _walk_route(scene, up, "up")
	print("VILLA upstairs walk %s, on the balcony at y %.2f (floor %.2f)" % ["ok" if ok else "STUCK", scene.player.position.y, HB.UPPER_Y])
	await _snap(scene, "villa_player_balcony", scene.player.global_position + L.call(Vector3(0.0, 0.0, 4.0)) - L.call(Vector3.ZERO) + Vector3(0, 1.2, 0), scene.player.global_position + Vector3(0, 1.0, 0), 10, null)
	scene.free_cam = {}
	scene.player.position = HB.to_world(HB.GATE) + Vector3(0.0, 0.3, 0.0)
	scene.notify_teleport()
	await _frames(10)
	var ok2: bool = await _walk_route(scene, HB.route("chest"), "chest")
	var ok3: bool = await _walk_route(scene, [HB.to_world(HB.ROUTE_IN[2])] + HB.route("bed").slice(HB.ROUTE_IN.size() + 1), "bed")
	print("VILLA chest walk %s, bed walk %s" % ["ok" if ok2 else "STUCK", "ok" if ok3 else "STUCK"])


func _school(scene) -> void:
	var sd = scene.school
	if sd == null:
		return
	var room: Rect2 = sd.ROOM
	var c := Vector3(room.get_center().x, 0.0, room.get_center().y)
	await _settle_at(scene, c.x + 8.0, c.z, 20000)
	_pin(scene, 9.0)
	await _frames(30)
	var f: float = sd.FLOOR_Y
	await _snap(scene, "school_3a_back", Vector3(c.x + 1.5, f + 2.1, room.end.y - 0.5), Vector3(c.x - 0.6, f + 1.0, room.position.y), 30, null)
	await _snap(scene, "school_3a_board", Vector3(c.x, f + 1.5, room.position.y + 4.5), Vector3(sd.BOARD.x, f + 1.4, sd.BOARD.z), 10, null)
	await _snap(scene, "school_3a_desks", Vector3(room.position.x + 0.5, f + 1.7, room.position.y + 1.4), Vector3(c.x + 0.6, f + 0.5, room.end.y - 2.0), 10, null)


# Two rural hamlets' Meshy houses: from the lane and from above.
func _hamlet(scene) -> void:
	var lots: Array = scene.world_terrain.meta.get("lots", [])
	var seen := {}
	var shot := 0
	for lot: Dictionary in lots:
		if String(lot.get("zone", "")) != "hamlet" or seen.has(int(lot.get("hamlet", -1))):
			continue
		seen[int(lot.get("hamlet", -1))] = true
		var c := Vector3(float(lot.x), 0.0, float(lot.z))
		await _settle_at(scene, c.x, c.z, 30000)
		await _frames(30)
		c.y = scene.world_terrain.height(c.x, c.z)
		var f: Vector3 = Basis(Vector3.UP, float(lot.yaw)) * Vector3(0, 0, -1) # the house's front
		await _snap(scene, "hamlet_%d_front" % shot, c + f * 13.0 + Vector3(f.z, 0, -f.x) * 5.0 + Vector3(0, 2.2, 0), c + Vector3(0, 2.5, 0), 20, null)
		await _snap(scene, "hamlet_%d_high" % shot, c + f * 30.0 + Vector3(0, 28.0, 0), c, 10, null)
		shot += 1
		if shot >= 2:
			return


# The child's bicycle: parked with its collider boxes outlined, then ridden
# (frozen mid-ride) from the side, the front three-quarter and close on the
# pedals; prints what the rider pose reached (BikePose foot / hand errors).
func _bike(scene) -> void:
	var bk = scene.bike
	if bk == null:
		return
	var p: Vector3 = bk.global_position
	await _settle_at(scene, p.x + 3.0, p.z, 20000)
	scene.player.global_position = p + Vector3(2.5, 0.5, 2.5)
	await _frames(20)
	p = bk.global_position
	var b: Basis = bk.global_transform.basis
	await _snap(scene, "bike_parked", p + b * Vector3(1.6, 0.9, 1.4), p + Vector3(0, 0.45, 0), 30, bk)
	await _snap(scene, "bike_parked_side", p + b * Vector3(2.2, 0.7, 0.0), p + Vector3(0, 0.45, 0), 10, bk)
	_outline(scene, bk.body)
	await _snap(scene, "bike_hull", p + b * Vector3(1.4, 1.3, 1.2), p + Vector3(0, 0.4, 0), 6, bk)
	_outline_clear()
	# ride: mount, pedal a few seconds, then freeze the whole tree
	bk.mount()
	await _frames(60)
	bk.input_override = {"throttle": 0.7, "steer": 0.0, "brake": 0.0, "hard": false, "sprint": false}
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2500:
		await process_frame
	paused = true
	await _frames(2)
	p = bk.global_position
	b = bk.global_transform.basis
	var mod = bk.modifier
	if mod != null:
		print("BIKE pose foot_error %.3f %.3f hand_error %.3f %.3f reach_gap %.3f leg_reach %.3f" % [mod.foot_error[0], mod.foot_error[1], mod.hand_error[0], mod.hand_error[1], mod.reach_gap, mod.leg_reach])
	await _snap(scene, "bike_ride_side", p + b * Vector3(2.4, 1.0, 0.2), p + Vector3(0, 0.75, 0), 6, bk)
	await _snap(scene, "bike_ride_front", p + b * Vector3(1.3, 1.4, 2.2), p + Vector3(0, 0.8, 0), 6, bk)
	await _snap(scene, "bike_ride_pedals", p + b * Vector3(1.0, 0.45, -0.1), p + b * Vector3(0, 0.3, -0.05), 6, bk)
	await _snap(scene, "bike_ride_back", p + b * Vector3(-1.2, 1.5, -2.0), p + Vector3(0, 0.8, 0), 6, bk)
	paused = false
	bk.input_override = {"throttle": 0.0, "steer": 0.0, "brake": 1.0, "hard": true, "sprint": false}
	await _frames(90)
	bk.input_override = {"throttle": 0.0, "steer": 0.0, "brake": 0.0, "hard": false, "sprint": false}
	await _frames(60)
	p = bk.global_position
	b = bk.global_transform.basis
	await _snap(scene, "bike_stop_footdown", p + b * Vector3(2.0, 1.0, 1.2), p + Vector3(0, 0.7, 0), 10, bk)
	bk.input_override = {}
	bk.dismount(true)
	await _frames(20)


# The Meshy boats on a resort beach: each placed one close up, then wide.
func _boats(scene) -> void:
	var meta: Dictionary = scene.world_terrain.meta if scene.world_terrain != null else {}
	var shot := 0
	for r: Dictionary in meta.get("resorts", []):
		await _settle_at(scene, float(r.x), float(r.z), 30000)
		await _frames(60)
		var found: Array = scene.find_children("fishing_boat", "MeshInstance3D", true, false) + scene.find_children("basket_boat", "MeshInstance3D", true, false)
		print("BOATS near %s: %d" % [r.get("name", "?"), found.size()])
		for mi: MeshInstance3D in found:
			var q := mi.global_position
			if Vector2(q.x - float(r.x), q.z - float(r.z)).length() > 260.0:
				continue
			var big: bool = mi.name.begins_with("fishing")
			var d := 9.0 if big else 3.6
			await _snap(scene, "boat_%d_%s" % [shot, mi.name], q + mi.global_transform.basis * Vector3(d * 0.8, d * 0.45, d * 0.7), q + Vector3(0, 0.6 if big else 0.3, 0), 20, null)
			shot += 1
			if shot >= 6:
				return


# The village traffic: every vehicle stopped where it is, one shot per kind
# (front three-quarter, its collider boxes outlined on the sedan), a bike rider close.
func _cars(scene) -> void:
	var vs = scene.vehicles
	var t0 := Time.get_ticks_msec()
	while (vs == null or vs.fleet.is_empty()) and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
		vs = scene.vehicles
	if vs == null:
		return
	var done := {}
	for v: Dictionary in vs.fleet:
		var name: String = vs.meshy_model(v.spec)
		if name == "" or done.has(name):
			continue
		done[name] = true
		var body: Node3D = v.body
		var p := body.global_position
		scene.player.global_position = p + body.global_transform.basis.x * 6.0 + Vector3(0, 1, 0)
		scene.notify_teleport()
		await _settle_at(scene, p.x, p.z, 20000)
		vs.set_physics_process(false)
		vs.set_process(false)
		await _frames(10)
		p = body.global_position
		var b := body.global_transform.basis
		var size: float = float(v.half_len) * 2.0
		await _snap(scene, "car_%s" % name, p + b * Vector3(size * 0.75, size * 0.35 + 0.6, size * 0.95), p + Vector3(0, size * 0.12, 0), 30, body)
		await _snap(scene, "car_%s_side" % name, p + b * Vector3(-size * 1.1, size * 0.25 + 0.5, -size * 0.1), p + Vector3(0, size * 0.1, 0), 10, body)
		await _snap(scene, "car_%s_top" % name, p + b * Vector3(size * 0.45, size * 1.0 + 1.5, size * 0.6), p + Vector3(0, size * 0.1, 0), 10, body)
		if v.has("rider"):
			await _snap(scene, "car_%s_rider" % name, p + b * Vector3(1.6, 1.3, 0.8), p + Vector3(0, 0.8, 0), 10, body)
		# the wheels up close (the cut pieces the game turns), then the whole
		# vehicle from 60 m and 150 m (its LOD 1 / LOD 2)
		var wheels: Array = v.get("wheels", [])
		for wi in mini(2, wheels.size()):
			var wn: Node3D = wheels[wi].node
			var wp := wn.global_position
			var out := b.x * signf((b.inverse() * (wp - p)).x if absf((b.inverse() * (wp - p)).x) > 0.05 else 1.0)
			await _snap(scene, "car_%s_wheel%d" % [name, wi], wp + out * 1.3 + Vector3(0, 0.35, 0) + b.z * 0.4, wp, 10, body)
		for far: float in [60.0, 150.0]:
			await _snap(scene, "car_%s_far%d" % [name, int(far)], p + b * Vector3(far * 0.8, far * 0.25, far * 0.55), p + Vector3(0, size * 0.1, 0), 15, body)
		if name in ["sedan", "truck"]:
			var hull: Node3D = v.hull
			_outline(scene, hull)
			# from high up: the street's walls never stand in the way
			await _snap(scene, "car_%s_hull" % name, p + b * Vector3(size * 0.55, size * 1.1 + 1.5, size * 0.45), p + Vector3(0, size * 0.1, 0), 6, body)
			_outline_clear()
		vs.set_physics_process(true)
		vs.set_process(true)


var _lines: MeshInstance3D


func _outline(scene, hull: Node3D) -> void:
	var lines := ImmediateMesh.new()
	_lines = MeshInstance3D.new()
	_lines.mesh = lines
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1, 0.1, 0.8)
	m.no_depth_test = true
	_lines.material_override = m
	scene.add_child(_lines)
	lines.surface_begin(Mesh.PRIMITIVE_LINES)
	for cs in hull.get_children():
		if cs is CollisionShape3D and cs.shape is BoxShape3D:
			var h: Vector3 = (cs.shape as BoxShape3D).size * 0.5
			var xf: Transform3D = hull.global_transform * cs.transform
			var corners: Array = []
			for k in 8:
				corners.append(xf * Vector3(h.x * (1 if k & 1 else -1), h.y * (1 if k & 2 else -1), h.z * (1 if k & 4 else -1)))
			for e in [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]:
				lines.surface_add_vertex(corners[e[0]])
				lines.surface_add_vertex(corners[e[1]])
	lines.surface_end()


func _outline_clear() -> void:
	if _lines != null:
		_lines.queue_free()
		_lines = null


func _train(scene) -> void:
	var rw = scene.railway
	var tr: Dictionary = rw.trains[0]
	tr.state = "dwell"
	tr.dwell = 1e9
	tr.speed = 0.0
	var loco: Node3D = tr.cars[0].node
	var p: Vector3 = loco.global_position
	scene.player.global_position = p + loco.global_transform.basis.x * 12.0 + Vector3(0, 2, 0)
	scene.notify_teleport()
	await _settle_at(scene, p.x, p.z, 30000)
	await _frames(30)
	var b: Basis = loco.global_transform.basis
	var c1: Node3D = tr.cars[1].node
	var c2: Node3D = tr.cars[2].node
	await _snap(scene, "loco_front", p + b * Vector3(7.0, 3.0, 14.0), p + Vector3(0, 2.0, 0), 40)
	await _snap(scene, "loco_side", p + b * Vector3(11.0, 2.0, 0.0), p + Vector3(0, 1.8, 0))
	await _snap(scene, "coach_side", c1.global_position + b * Vector3(10.0, 2.2, -4.0), c1.global_position + Vector3(0, 1.8, 0))
	await _snap(scene, "coaches", c2.global_position + b * Vector3(9.0, 4.0, 22.0), c2.global_position + Vector3(0, 1.5, 0))
	await _snap(scene, "bogie_close", c1.global_position + b * Vector3(4.0, 0.9, 7.5), c1.global_position + b * Vector3(0, 0.6, 6.6))
	await _snap(scene, "train_high", p + b * Vector3(25.0, 22.0, -10.0), c2.global_position)
	# the collider boxes against the drawn body: the hull's boxes outlined
	var lines := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = lines
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1, 0.1, 0.8)
	m.no_depth_test = true
	mi.material_override = m
	scene.add_child(mi)
	lines.surface_begin(Mesh.PRIMITIVE_LINES)
	for car: Dictionary in tr.cars.slice(0, 2):
		var hull: Node3D = car.hull
		for cs in hull.get_children():
			if cs is CollisionShape3D and cs.shape is BoxShape3D:
				var h: Vector3 = (cs.shape as BoxShape3D).size * 0.5
				var xf: Transform3D = hull.global_transform * cs.transform
				var corners: Array = []
				for k in 8:
					corners.append(xf * Vector3(h.x * (1 if k & 1 else -1), h.y * (1 if k & 2 else -1), h.z * (1 if k & 4 else -1)))
				for e in [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]:
					lines.surface_add_vertex(corners[e[0]])
					lines.surface_add_vertex(corners[e[1]])
	lines.surface_end()
	await _snap(scene, "hull_boxes", p + b * Vector3(9.0, 3.0, 4.0), p + b * Vector3(0, 1.8, -6.0))
	mi.queue_free()
	# riding: the coach the child sits in shows its inside
	rw._show_inside(rw._ride_car(tr), true)
	var rc: Node3D = rw._ride_car(tr).node
	await _snap(scene, "ride_inside", rc.global_position + rc.global_transform.basis * Vector3(0.5, 1.9, 6.0), rc.global_position + rc.global_transform.basis * Vector3(0, 1.4, -4.0))
	rw._show_inside(rw._ride_car(tr), false)

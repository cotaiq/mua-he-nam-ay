extends "res://tools/CaptureWorld.gd"
# Plan 5b V1, checked on screen: the Minsk motorbike standing on the west
# transit road (side, 3/4 front, rear, top, riders' seats), then driving a
# RoadPath route with the camera alongside. PNGs to artifacts/minsk/.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureMinsk.gd -- --fresh
# (never --headless; take D:/game/.superpowers/gpu.lock first)

const Minsk = preload("res://game/combat_fx/Minsk.gd")
const RoadPath = preload("res://game/combat_fx/RoadPath.gd")


func _snap(scene, name: String, cam_pos: Vector3, look: Vector3) -> void:
	scene.free_cam = {"pos": cam_pos, "look": look}
	await _frames(4)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var dir := DirAccess.open("res://artifacts")
	if dir != null and not dir.dir_exists("minsk"):
		dir.make_dir("minsk")
	var path := ProjectSettings.globalize_path("res://artifacts/minsk/%s.png" % name)
	print("CAPTURED ", path, " ok=", image.save_png(path) == OK)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("CaptureMinsk: needs a real window; exiting.")
		quit(1)
		return
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	for n in scene.find_children("", "CanvasLayer", true, false):
		n.visible = false

	var tr = scene.transit
	var road: Dictionary = tr.data.pave[0]
	var pts: Array = road.pts
	var m0: Array = pts[pts.size() / 2]
	await _settle_at(scene, float(m0[0]), float(m0[1]), 25000)

	var rp = RoadPath.new().setup(scene)
	var here := Vector3(float(m0[0]), 0.0, float(m0[1]))
	var near_road: Dictionary = rp.nearest_road(here + Vector3(0.0, 0.0, 12.0))
	print("ROADPATH nearest from 12 m off: ", near_road)
	print("ROADPATH far away: ", rp.nearest_road(Vector3(20000.0, 0.0, 20000.0)))
	var route: PackedVector3Array = rp.route_to(here, 120.0)
	var worst := 0.0
	for i in route.size() - 1:
		worst = maxf(worst, route[i].distance_to(route[i + 1]))
	print("ROADPATH route: %d pts, first %s last %s, longest step %.2f m" % [route.size(), route[0], route[route.size() - 1], worst])

	# parked on the road for the static views
	var pos: Vector3 = near_road.point
	var dir: Vector3 = near_road.dir
	var bike = Minsk.new().setup(scene)
	scene.add_child(bike)
	bike.build()
	var yaw := atan2(dir.x, dir.z)
	bike.transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	await _frames(6)
	var mid := pos + Vector3(0.0, 0.55, 0.0)
	await _snap(scene, "minsk_side", mid + Basis(Vector3.UP, yaw) * Vector3(3.2, 0.25, 0.0), mid)
	await _snap(scene, "minsk_side_right", mid + Basis(Vector3.UP, yaw) * Vector3(-3.2, 0.25, 0.0), mid)
	await _snap(scene, "minsk_front34", mid + Basis(Vector3.UP, yaw) * Vector3(2.0, 0.6, 2.4), mid)
	await _snap(scene, "minsk_rear34", mid + Basis(Vector3.UP, yaw) * Vector3(-2.0, 0.8, -2.6), mid)
	await _snap(scene, "minsk_front", mid + Basis(Vector3.UP, yaw) * Vector3(0.0, 0.3, 3.4), mid)
	await _snap(scene, "minsk_top", mid + Basis(Vector3.UP, yaw) * Vector3(0.7, 3.2, -0.4), mid)
	await _snap(scene, "minsk_close_cockpit", mid + Basis(Vector3.UP, yaw) * Vector3(1.4, 0.7, 0.4), mid + Basis(Vector3.UP, yaw) * Vector3(0.0, 0.3, 0.3))

	# driving: two markers show the rider and pillion seats
	bike.queue_free()
	await _frames(2)
	var m = Minsk.new().setup(scene)
	scene.add_child(m)
	m.build()
	m.drive(route, 9.0)
	var shots := {40: "minsk_drive_a", 90: "minsk_drive_b", 150: "minsk_drive_c"}
	var f := 0
	var t0 := Time.get_ticks_msec()
	while m.is_driving() and Time.get_ticks_msec() - t0 < 60000:
		var b := Basis(Vector3.UP, m.rotation.y)
		scene.free_cam = {"pos": m.position + b * Vector3(3.2, 1.2, 2.6), "look": m.position + Vector3(0.0, 0.6, 0.0)}
		await process_frame
		f += 1
		if shots.has(f):
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			var pth := ProjectSettings.globalize_path("res://artifacts/minsk/%s.png" % shots[f])
			print("CAPTURED ", pth, " ok=", img.save_png(pth) == OK, " speed=", m.current_speed(), " lean=", m.lean_angle())
	print("MINSK drive ended: driving=", m.is_driving(), " frames=", f, " at ", m.position, " last route point ", route[route.size() - 1])
	await _snap(scene, "minsk_arrived", m.position + Basis(Vector3.UP, m.rotation.y) * Vector3(3.0, 1.0, 3.0), m.position + Vector3(0.0, 0.6, 0.0))
	print("TRAFFIC entries after arrival: ", scene.traffic.entries.size())
	quit(0)

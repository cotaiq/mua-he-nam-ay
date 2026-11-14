extends "res://tools/CaptureWorld.gd"
# Transit (game/world/Transit.gd) captures to artifacts/world/transit_*.png
# and one scripted bus trip from the village station to the city market.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureTransit.gd


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	var tr = scene.transit
	print("TRANSIT ok=%s routes=%d stops=%d agents=%d bridges=%d" % [tr.ok, tr.routes.size(), tr.stops.size(), tr.agents.size(), tr.bridges.size()])
	for st: Dictionary in tr.stops:
		print("STOP ", st.name, " at ", st.pos)
	# the village station
	var sp: Vector3 = tr.stops[0].pos
	await _settle_at(scene, sp.x + 3.0, sp.z + 3.0, 20000)
	var yaw: float = tr.stops[0].yaw
	var b := Basis(Vector3.UP, yaw)
	await _shot(scene, "transit_station", sp + b * Vector3(-7.0, 2.6, -9.0), sp + Vector3(0.0, 1.2, 0.0))
	# along each link / pass: start, middle, pass
	for road: Dictionary in tr.data.pave:
		var pts: Array = road.pts
		var m: Array = pts[pts.size() / 2]
		var q: Array = pts[mini(pts.size() / 2 + 6, pts.size() - 1)]
		await _settle_at(scene, float(m[0]), float(m[1]), 20000)
		var y: float = scene._ground_height(float(m[0]), float(m[1]))
		var d := Vector3(float(q[0]) - float(m[0]), 0.0, float(q[1]) - float(m[1])).normalized()
		await _shot(scene, "transit_" + String(road.name), Vector3(float(m[0]), y, float(m[1])) - d * 14.0 + Vector3(0.0, 6.0, 0.0), Vector3(float(m[0]), y, float(m[1])) + d * 20.0)
	for i in tr.bridges.size():
		var br: Dictionary = tr.bridges[i]
		var mid: Vector2 = ((br.a as Vector2) + (br.b as Vector2)) * 0.5
		await _settle_at(scene, mid.x, mid.y, 20000)
		await _shot(scene, "transit_bridge_%d" % i, Vector3(mid.x + 12.0, float(br.y) + 7.0, mid.y + 12.0), Vector3(mid.x, float(br.y), mid.y))
	# a bus trip: station -> city
	scene.player.global_position = sp + b * Vector3(0.0, 0.5, -1.4)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(30)
	print("PROMPT at station: ", tr.prompt())
	var coins0: int = scene.inventory.coins
	var opts: Array = tr._options(0)
	print("OPTIONS ", opts)
	var city_opt: Array = []
	for o: Array in opts:
		if String(tr.routes[int(o[0])].id) == "city" and String(o[4]) == "bus":
			city_opt = o
	tr._buy(city_opt)
	print("BOUGHT coins %d -> %d, trip=%s" % [coins0, scene.inventory.coins, tr.trip])
	var t0 := Time.get_ticks_msec()
	while tr.trip == "wait" and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	print("BUS ARRIVED after %d ms, trip=%s" % [Time.get_ticks_msec() - t0, tr.trip])
	await _frames(20)
	scene.free_cam = {}
	var bus: Dictionary = tr.trip_bus
	if bus.get("node") != null:
		var bn: Node3D = bus.node
		await _shot(scene, "transit_boarding", bn.global_position + bn.global_transform.basis * Vector3(-8.0, 3.0, 6.0), bn.global_position + Vector3(0.0, 1.5, 0.0))
	scene.free_cam = {}
	var s0: float = float(bus.s)
	var t1 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t1 < 15000:
		await process_frame
	print("RIDING: %.0f m in 15 s, player at %s, prompt: %s" % [absf(float(bus.s) - s0), scene.player.global_position, tr.prompt()])
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/world/transit_riding.png"))
	tr._hurry()
	var t2 := Time.get_ticks_msec()
	while tr.trip == "ride" and Time.get_ticks_msec() - t2 < 90000:
		await process_frame
	print("ARRIVED trip='%s' player at %s (city stop %s)" % [tr.trip, scene.player.global_position, tr.stops[tr._dest_stop()].pos if tr.trip != "" else "-"])
	await _frames(60)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/world/transit_arrived.png"))
	quit()

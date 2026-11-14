extends "res://tools/CaptureWorld.gd"
# Aerial captures along the road from the village out over the passes, to
# artifacts/world/road_*.png: where the village lanes meet the pass roads and
# where the passes meet the ring road.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureRoads.gd


func _run() -> void:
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
	var meta: Dictionary = scene.world_terrain.meta
	for p: Dictionary in meta.get("passes", []):
		var pts: Array = p.pts
		var n := pts.size()
		for k: int in [0, n / 6, n / 3, n / 2, n * 5 / 6, n - 1]:
			var q: Array = pts[k]
			await _settle_at(scene, float(q[0]), float(q[1]), 20000)
			var y: float = scene._ground_height(float(q[0]), float(q[1]))
			await _shot(scene, "road_%s_%02d" % [p.name, k * 100 / n], Vector3(float(q[0]) + 25.0, y + 55.0, float(q[1]) + 25.0), Vector3(float(q[0]), y, float(q[1])))
	# the village's own roads around the pass heads
	await _settle_at(scene, -50.0, -40.0, 20000)
	await _shot(scene, "road_village_top", Vector3(-40.0, 190.0, 60.0), Vector3(-40.0, 0.0, -60.0))
	quit()

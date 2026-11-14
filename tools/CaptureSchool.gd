extends "res://tools/CaptureWorld.gd"
# The school: the 3A door, the gables, the roof, the benches by the tree.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureSchool.gd -- --fresh [--after]

func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(20)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 30, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	await _settle_at(scene, -30.0, -82.0)
	await _shot(scene, "flag_front", Vector3(-20.0, 5.5, -80.0), Vector3(-19.5, 7.5, -87.0))
	scene.wind.set_process(false)
	for st: float in [0.05, 0.3, 0.6, 0.95]:
		scene.wind.strength = st
		scene.wind._s = st
		scene.wind._push()
		await _frames(20)
		await _shot(scene, "flag_wind_%d" % int(st * 100.0), Vector3(-15.0, 6.5, -80.0), Vector3(-19.0, 7.5, -87.0))
	scene.wind.strength = 0.5
	scene.wind._push()
	await _shot(scene, "flag_base", Vector3(-18.0, 1.5, -83.0), Vector3(-20.0, 0.6, -87.0))
	await _shot(scene, "flag_back", Vector3(-24.0, 6.5, -92.0), Vector3(-19.5, 7.5, -87.0))
	await _settle_at(scene, -4.0, 6.0)
	await _shot(scene, "flag_entrance", Vector3(-5.5, 4.0, 8.0), Vector3(-3.2, 4.4, 0.1))
	quit()

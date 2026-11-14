extends "res://VerifyGame.gd"
# Plan 3 Q7: only the VerifyGame block "Bike recovery" (a lost bike comes home the next
# morning; bike_recall and the board at the bus stop), so it runs in a minute.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CheckBikeRecovery.gd -- --fresh


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	await _frames(12)
	scene.combat.invulnerable_until = 1e9
	await _frames(120)
	await _check_bike_recovery(scene)
	print("BIKE RECOVERY CHECK: ", "PASS" if failures.is_empty() else str(failures))
	_hb_stop()
	quit(0 if failures.is_empty() else 1)

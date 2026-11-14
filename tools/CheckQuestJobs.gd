extends "res://VerifyGame.gd"
# Plan 3 Q6: only the VerifyGame blocks that the notice-board conversion touches
# (village jobs, their save round-trip, the gift choice, the giver prompt, the
# midnight rollover, the Quests block, the HUD quest line), so they can be run in
# minutes instead of the whole 20-40 min suite.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CheckQuestJobs.gd -- --fresh [--quests-only]


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	await _frames(12)
	var hud = scene.get_node("HUD")
	scene.combat.invulnerable_until = 1e9
	await _frames(120)
	if not ("--quests-only" in OS.get_cmdline_user_args()):
		await _check_jobs(scene)
		_check_save_roundtrip_3c(scene)
		_check_gift_choice(scene)
		await _check_giver_prompt_agrees(scene)
		await _check_midnight(scene)
	await _check_quests(scene)
	if not ("--quests-only" in OS.get_cmdline_user_args()):
		await _check_hud(scene, hud)
	print("QUEST JOBS CHECK: ", "PASS" if failures.is_empty() else str(failures))
	_hb_stop()
	quit(0 if failures.is_empty() else 1)

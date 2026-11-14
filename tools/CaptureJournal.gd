extends "res://tools/CaptureWorld.gd"
# Plan 3 Q4, checked on screen: the HUD with a pinned quest (one line + compass
# under the time panel), and the open Sổ tay, all three tabs. PNGs to
# artifacts/journal/. The quests are the test fixture's (assets/data/quests/test_fixture.json).
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureJournal.gd -- --fresh


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _grab(name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var dir := DirAccess.open("res://artifacts")
	if dir != null and not dir.dir_exists("journal"):
		dir.make_dir("journal")
	var path := ProjectSettings.globalize_path("res://artifacts/journal/%s.png" % name)
	print("CAPTURED ", path, " ok=", image.save_png(path) == OK)


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	await _wait_s(3.0)
	var hud = scene.get_node("HUD")
	var day: int = scene.service.day()
	scene.service.set_meta("include_test", true)
	scene.quest_tracker.refresh_defs()
	# nothing yet: the corner is clear
	await _grab("hud_empty")
	scene.core.set_at("quests/t_a", {"s": "active", "step": 1, "n": 0, "day": day})
	scene.core.set_at("quests/t_daily", {"s": "active", "step": 0, "n": 0, "day": day})
	scene.core.set_at("quests/t_b", {"s": "done", "step": 1, "n": 2, "day": day - 1})
	scene.core.set_at("profile/flags/pinned_quest", "t_daily")
	scene.core.set_at("profile/materials/tre", 3)
	scene.core.set_at("profile/materials/ngoc_hang", 1)
	scene.jobs_force("hai_xoai", "me")
	hud.quest_hud.settle = 0.0
	hud.quest_hud.refresh()
	scene.player.position = Vector3(0.0, 1.0, 16.0)
	scene.notify_teleport()
	await _wait_s(1.5)
	print("HUD line=", hud.quest_hud.line_text(), " compass=", hud.quest_hud.compass_state(), " dot=", hud.book_dot.visible)
	await _grab("hud_pinned")
	# the pinned quest is the second one: Thử A (talk to Mẹ, exact) shows next
	scene.core.set_at("profile/flags/pinned_quest", "t_a")
	hud.quest_hud.refresh(true)
	await _wait_s(0.5)
	print("HUD line=", hud.quest_hud.line_text(), " compass=", hud.quest_hud.compass_state())
	await _grab("hud_pinned_a")
	hud.open_journal()
	await _wait_s(0.6)
	await _grab("journal_active")
	hud.journal.show_tab(1)
	await _wait_s(0.3)
	await _grab("journal_done")
	hud.journal.show_tab(2)
	await _wait_s(0.3)
	await _grab("journal_collection")
	hud.journal.close()
	await _frames(3)
	print("JOURNAL closed=", not hud.journal_open(), " paused=", scene.get_tree().paused)
	quit(0)

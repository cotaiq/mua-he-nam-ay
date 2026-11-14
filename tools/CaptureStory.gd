extends "res://tools/CaptureWorld.gd"
# Plan 6 S3, checked on screen: Grandma's storybook pages and a cutscene frame.
# Content: assets/data/stories/test_story.json (include_test) plus a page that uses
# the whole shape vocabulary. PNGs to artifacts/story/.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureStory.gd -- --fresh


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _snap(name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var dir := DirAccess.open("res://artifacts")
	if dir != null and not dir.dir_exists("story"):
		dir.make_dir("story")
	var path := ProjectSettings.globalize_path("res://artifacts/story/%s.png" % name)
	print("CAPTURED ", path, " ", image.get_size(), " ok=", image.save_png(path) == OK)


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 17, "minute": 30, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	await _wait_s(4.0)
	var StoryRules = load("res://game/core/StoryRules.gd")
	var def: Dictionary = StoryRules.stories(true).get("test_story", {})
	print("TEST STORY loaded: ", not def.is_empty())

	# --- Grandma's storybook: the test story's own scene, then every shape
	var Storybook = load("res://game/story/Storybook.gd")
	var sb = Storybook.new()
	scene.add_child(sb)
	sb.setup(scene)
	var own: Dictionary = def.get("scenes", {}).get("sb_thu", {})
	sb.call("play", own)
	await _wait_s(2.5)
	await _snap("page_test_story")
	sb.press() # completes the text
	sb.press() # -> narrator_end
	await _wait_s(0.5)
	sb.press()
	await _wait_s(0.4)
	await _snap("page_narrator_end")
	sb.skip()
	await _wait_s(0.3)
	var shapes := {
		"type": "storybook", "narrator_end": "Bà kể xong thì đèn cũng tắt.",
		"pages": [
			{"art": {"bg": "night", "shapes": [["moon", 0.75, 0.2, 1.0], ["star", 0.12, 0.12, 1.0], ["star", 0.3, 0.2, 0.7], ["cay_gao", 0.3, 0.84, 1.15], ["figure_white", 0.52, 0.86, 1.05], ["figure_child", 0.66, 0.86, 1.0]]},
				"text": "Ngày xưa, dưới gốc cây gạo đầu làng, có một cô gái áo trắng hay ngồi đợi trăng lên."},
			{"art": {"bg": "dusk", "shapes": [["mountain", 0.62, 0.76, 1.7], ["water", 0.3, 0.9, 1.0], ["house", 0.24, 0.8, 1.0], ["well", 0.5, 0.86, 1.0], ["tree", 0.85, 0.84, 1.0], ["wolf", 0.78, 0.86, 0.8], ["lamp", 0.5, 0.97, 0.5]]},
				"text": "Bà bảo: sợ thì cứ sợ, nhưng đừng bỏ chạy trước khi hỏi xem người ta cần gì."},
		],
	}
	sb.call("play", shapes)
	await _wait_s(4.5)
	await _snap("page_all_shapes_1")
	sb.press()
	sb.press()
	await _wait_s(4.5)
	await _snap("page_all_shapes_2")
	sb.skip()
	await _wait_s(0.3)

	# --- a cutscene frame: the test story's own shot over the village
	var Cutscene = load("res://game/story/Cutscene.gd")
	var cs = Cutscene.new()
	scene.add_child(cs)
	cs.setup(scene)
	var pp: Vector3 = scene.player.global_position
	var shots: Array = [
		{"cam": [pp.x + 6.0, pp.y + 2.4, pp.z + 9.0], "look": [pp.x, pp.y + 1.4, pp.z], "t": 4.0, "text": "Gió thổi qua sân, mùi khói rạ bay theo.", "who": "narrator"},
		{"cam": [pp.x - 7.0, pp.y + 3.0, pp.z + 4.0], "look": [pp.x, pp.y + 1.4, pp.z], "t": 3.0},
	]
	var test_shots: Array = def.get("scenes", {}).get("cs_thu", {}).get("shots", [])
	print("TEST cutscene shots: ", test_shots.size())
	cs.call("play", shots)
	await _wait_s(2.2)
	await _snap("cutscene_frame")
	print("CUTSCENE cam current: ", cs.camera() != null and cs.camera().current, " locked: ", scene.movement_locked)
	cs.skip()
	await _wait_s(0.6)
	print("MAIN cam current after: ", scene.camera.current, " locked: ", scene.movement_locked)
	quit()

extends SceneTree
# tools/CapturePlayer.gd — the player character on screen: idle from the
# front / three-quarter / side / back, a face close-up, and the walk, rod,
# kame-push and bow poses, game time frozen per shot. PNGs to
# artifacts/player/<tag>_<shot>.png and a contact sheet <tag>_sheet.jpg.
#   godot --path D:/game --position -4000,-4000 --script res://tools/CapturePlayer.gd -- --fresh [--tag=x] [--only=a,b]

# [name, clip ("" = idle as the game plays it), camera yaw off the facing (deg), distance, eye height, look height]
const SHOTS := [
	["front", "", 0.0, 2.6, 0.95, 0.72],
	["three_q", "", 40.0, 2.6, 0.95, 0.72],
	["side", "", 90.0, 2.6, 0.95, 0.72],
	["back", "", 180.0, 2.6, 0.95, 0.72],
	["face", "", 15.0, 0.85, 1.12, 1.08],
	["walk", "Walk", 60.0, 2.8, 1.0, 0.72],
	["rod", "Rod_Hold", 65.0, 2.8, 1.0, 0.75],
	["kame", "Kame_Push", 70.0, 3.0, 1.0, 0.75],
	["bow", "Bow_Hold", 60.0, 2.8, 1.0, 0.8],
]

var _main: Node
var _tag := "cap"
var _paths: Array = []


func _init() -> void:
	var only: Array = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="):
			_tag = a.get_slice("=", 1)
		elif a.begins_with("--only="):
			only = Array(a.get_slice("=", 1).split(","))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/player"))
	_main = load("res://Main.tscn").instantiate()
	root.add_child(_main)
	for i in 150:
		await process_frame
	_main.combat.invulnerable_until = 1e9
	var today: Dictionary = Time.get_date_dict_from_system()
	_main.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 30, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	_main.clock.preview = -1
	_main.clock.free_minute = 9.5 * 60.0
	for i in 60:
		await process_frame
	for s in SHOTS:
		if not only.is_empty() and not (s[0] in only):
			continue
		await _shoot(s)
	_sheet()
	quit(0)


func _game_wait(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		await process_frame
		t += _main.get_process_delta_time()


func _shoot(s: Array) -> void:
	var clip: String = s[1]
	if clip != "":
		_main.player_skills._play(clip, 999.0)
	else:
		_main.player_skills._anim_left = 0.0
	await _game_wait(0.6)
	var p: Vector3 = _main.player.global_position
	var h: float = _main.heading_angle + deg_to_rad(float(s[2]))
	var dir := Vector3(sin(h), 0.0, cos(h))
	var cam := p + dir * float(s[3]) + Vector3(0, float(s[4]), 0)
	var look := p + Vector3(0, float(s[5]), 0)
	Engine.time_scale = 0.001
	_main.free_cam = {"pos": cam, "look": look}
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var path := "res://artifacts/player/%s_%s.png" % [_tag, s[0]]
	var img := root.get_texture().get_image()
	# a portrait crop round the character (centre 40% of the width)
	var cw := int(img.get_width() * 0.42)
	var crop := img.get_region(Rect2i((img.get_width() - cw) / 2, 0, cw, img.get_height()))
	crop.save_png(ProjectSettings.globalize_path(path))
	_paths.append(path)
	Engine.time_scale = 1.0
	_main.free_cam = {}
	print("PLAYER shot %s clip=%s" % [s[0], clip])


func _sheet() -> void:
	if _paths.is_empty():
		return
	var w := 300
	var hh := 440
	var cols := mini(5, _paths.size())
	var rows := int(ceil(float(_paths.size()) / cols))
	var sheet := Image.create(w * cols, hh * rows, false, Image.FORMAT_RGB8)
	for i in _paths.size():
		var img := Image.load_from_file(ProjectSettings.globalize_path(_paths[i]))
		if img == null:
			continue
		img.convert(Image.FORMAT_RGB8)
		img.resize(w, hh, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(img, Rect2i(0, 0, w, hh), Vector2i((i % cols) * w, (i / cols) * hh))
	var out := "res://artifacts/player/%s_sheet.jpg" % _tag
	sheet.save_jpg(ProjectSettings.globalize_path(out), 0.9)
	print("SHEET ", out)

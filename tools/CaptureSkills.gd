extends SceneTree
# tools/CaptureSkills.gd — casts the skill-pack skills one after another and
# shoots each at a few moments, with game time frozen while the camera settles
# (so a 1 s water jet is caught where asked even at a low frame rate).
#   godot --path D:/game --position -4000,-4000 --script res://tools/CaptureSkills.gd -- --fresh [--only=a,b] [--hour=17.5] [--tag=x]
# Skills: kame shield fan water_bridge whirlwind heal_aura fireflies star_leap.
# Writes artifacts/skills/<tag>_<skill>_<i>.png and a contact sheet
# artifacts/skills/<tag>_sheet.jpg (one row per skill).

const TIMES := {
	"kame": [0.4, 1.4],
	"shield": [0.35, 1.5, 3.0],
	"fan": [0.12, 0.35, 0.7],
	"water_bridge": [0.15, 0.45, 0.9],
	"whirlwind": [0.4, 1.6, 3.2],
	"heal_aura": [0.3, 1.2, 2.6],
	"fireflies": [0.6, 2.0, 4.0],
	"star_leap": [0.3, 0.75, 1.25],
}
const ORDER := ["kame", "shield", "fan", "water_bridge", "whirlwind", "heal_aura", "fireflies", "star_leap"]

var _main: Node
var _tag := "cap"
var _shots: Array = [] # [skill, path]


func _init() -> void:
	var only: Array = []
	var hour := 17.5
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = Array(a.get_slice("=", 1).split(","))
		elif a.begins_with("--hour="):
			hour = float(a.get_slice("=", 1))
		elif a.begins_with("--tag="):
			_tag = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/skills"))
	_main = load("res://Main.tscn").instantiate()
	root.add_child(_main)
	for i in 150:
		await process_frame
	_set_hour(hour)
	if "combat" in _main and _main.combat != null:
		_main.combat.invulnerable_until = 1e9
	_main.skills.scrolls["shield"] = true
	for id in ["star_leap", "whirlwind", "water_bridge", "heal_aura", "fireflies", "shield"]:
		_main.skills.ranks[id] = 3
	for i in 60:
		await process_frame
	_set_hour(hour)
	var yaw: float = _main.cam_yaw
	var hold := func(): _main.cam_yaw = yaw
	process_frame.connect(hold)
	for skill in ORDER:
		if not only.is_empty() and not (skill in only):
			continue
		await _cast_and_shoot(skill)
	process_frame.disconnect(hold)
	_sheet()
	quit(0)


func _set_hour(h: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	_main.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": int(h), "minute": int(fmod(h, 1.0) * 60.0), "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	_main.clock.preview = -1
	_main.clock.free_minute = h * 60.0


func _game_wait(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		await process_frame
		t += _main.get_process_delta_time()


func _cast_and_shoot(skill: String) -> void:
	_main.stats.chi = _main.stats.max_chi()
	_main.stats.stamina = _main.stats.max_stamina()
	_main.stats.hp = _main.stats.max_hp() * 0.6
	_main.skills.cooldowns.clear()
	await _game_wait(0.3)
	var p: Vector3 = _main.player.global_position
	var h: float = _main.heading_angle
	var f := Vector3(sin(h), 0.0, cos(h))
	var r := f.cross(Vector3.UP)
	match skill:
		"kame":
			_main._fire_kame(110.0, 2.2)
		"fan":
			_main.player_skills.fan_swing()
		_:
			_main.player_skills.call("_" + skill)
	var t := 0.0
	var i := 0
	for when in TIMES[skill]:
		await _game_wait(float(when) - t)
		t = float(when)
		var q: Vector3 = _main.player.global_position
		var cam: Vector3
		var look: Vector3
		match skill:
			"kame", "water_bridge", "fan":
				cam = p - f * 1.0 + r * 3.2 + Vector3(0, 1.3, 0)
				look = p + f * 3.0 + Vector3(0, 0.8, 0)
			"star_leap":
				cam = p + f * 3.5 + r * 7.5 + Vector3(0, 2.2, 0)
				look = p + f * 4.0 + Vector3(0, 1.4, 0)
			_:
				cam = q + f * 2.8 + r * 2.4 + Vector3(0, 1.3, 0)
				look = q + Vector3(0, 0.8, 0)
		var path := "res://artifacts/skills/%s_%s_%d.png" % [_tag, skill, i]
		await _shot(cam, look, path)
		print("SKILL %s t=%.2f anim=%s" % [skill, when, str(_main.player_rig.get("realism", {}).get("current", "?"))])
		_shots.append([skill, path])
		i += 1
	await _game_wait(maxf(0.0, 4.5 - t))


# The camera snaps to the free cam; game time is all but stopped while the
# frames settle, so the effect is caught at the asked moment.
func _shot(pos: Vector3, look: Vector3, path: String) -> void:
	Engine.time_scale = 0.001
	_main.free_cam = {"pos": pos, "look": look}
	for k in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(path)
	Engine.time_scale = 1.0
	_main.free_cam = {}


func _sheet() -> void:
	if _shots.is_empty():
		return
	var rows: Array = []
	for s in _shots:
		if rows.is_empty() or rows[-1][0] != s[0]:
			rows.append([s[0], []])
		rows[-1][1].append(s[1])
	var w := 560
	var hh := 315
	var cols := 0
	for row in rows:
		cols = maxi(cols, row[1].size())
	var sheet := Image.create(w * cols, hh * rows.size(), false, Image.FORMAT_RGB8)
	for y in rows.size():
		var paths: Array = rows[y][1]
		for x in paths.size():
			var img := Image.load_from_file(ProjectSettings.globalize_path(paths[x]))
			if img == null:
				continue
			img.convert(Image.FORMAT_RGB8)
			img.resize(w, hh, Image.INTERPOLATE_BILINEAR)
			sheet.blit_rect(img, Rect2i(0, 0, w, hh), Vector2i(x * w, y * hh))
	var out := "res://artifacts/skills/%s_sheet.jpg" % _tag
	sheet.save_jpg(ProjectSettings.globalize_path(out), 0.85)
	print("SHEET ", out)

extends "res://tools/CaptureWorld.gd"
# VFX wave (STAR): Bước Nhảy Sao (J) and Hào Quang Hồi Phục (P) cast in the real game,
# frames over their life to artifacts/vfx_wave/<skill>/<tag>_<n>_<label>.png.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureStarHeal.gd -- --fresh [--tag=after] [--only=star|heal|wall] [--hour=10]
#   --only=star : leap across open ground, side camera
#   --only=wall : leap into a wall-ish short jump (the dist is cut to 40% by lowering the rank is not
#                 possible, so the player is placed 3 m from the village fence)
#   --only=heal : cast the aura, frames at 0.3 / 1 / 2.5 / 3.5 / 8 / 10.5 s


func _arg(name: String, default := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + name + "="):
			return a.substr(name.length() + 3)
	return default


func _snap(scene, skill: String, tag: String, n: int, label: String) -> void:
	await RenderingServer.frame_post_draw
	var dir := "res://artifacts/vfx_wave/%s" % skill
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var path := ProjectSettings.globalize_path("%s/%s_%02d_%s.png" % [dir, tag, n, label])
	var ok := root.get_texture().get_image().save_png(path)
	print("CAPTURED ", path, " ok=", ok == OK)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("CaptureStarHeal: needs a real window; exiting.")
		quit(1)
		return
	var tag := _arg("tag", "after")
	var only := _arg("only", "star")
	var hour := int(_arg("hour", "10"))
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(40)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": hour, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	for n in scene.find_children("", "CanvasLayer", true, false):
		n.visible = false
	scene.stats.level = 14
	for id in ["star_leap", "heal_aura"]:
		scene.skills.ranks[id] = 3
	await _frames(60)
	if only == "heal":
		await _heal(scene, tag)
	else:
		await _leap(scene, tag, only == "wall")
	quit(0)


func _reset(scene) -> void:
	scene.stats.chi = scene.stats.max_chi()
	scene.stats.stamina = scene.stats.max_stamina()
	scene.stats.hp = scene.stats.max_hp() * 0.4
	scene.skills.cooldowns.clear()


func _leap(scene, tag: String, wall: bool) -> void:
	var skill := "star_leap"
	var h := PI
	scene.heading_angle = h
	var f := Vector3(sin(h), 0.0, cos(h))
	var r := Vector3(f.z, 0.0, -f.x)
	var start: Vector3 = scene.player.global_position
	if wall:
		skill = "star_leap_short"
	_reset(scene)
	await _frames(10)
	var from: Vector3 = scene.player.global_position
	var center := from + f * 4.0 + Vector3(0.0, 1.2, 0.0)
	scene.free_cam = _safe_cam(scene, center + r * 6.5 + Vector3(0.0, 1.3, 0.0), center)
	await _frames(6)
	scene.player_skills.call("_star_leap")
	Engine.time_scale = 0.25
	var el := 0.0
	var marks := [0.06, 0.3, 0.55, 0.8, 1.0, 1.1, 1.2, 1.3, 1.45, 1.7, 2.2]
	var n := 0
	var landed := -1.0
	var was_air := false
	while n < marks.size() and el < 6.0:
		await process_frame
		el += scene.get_process_delta_time()
		if not scene.player.is_on_floor():
			was_air = true
		elif was_air and landed < 0.0:
			landed = el
			print("LANDED at ", el, " s pos=", scene.player.global_position)
		if el >= marks[n]:
			await _snap(scene, skill, tag, n, "t%03d" % int(el * 100))
			n += 1
	print("LEAP moved ", scene.player.global_position - from)
	Engine.time_scale = 1.0
	await _frames(60)
	Engine.time_scale = 0.25
	# a closer chase view of the landing
	var p: Vector3 = scene.player.global_position
	scene.free_cam = {"pos": p - f * 3.0 + r * 3.5 + Vector3(0.0, 2.0, 0.0), "look": p + Vector3(0.0, 0.8, 0.0)}
	_reset(scene)
	await _frames(10)
	scene.player_skills.call("_star_leap")
	el = 0.0
	var offs := [-0.12, 0.02, 0.07, 0.13, 0.2, 0.3, 0.45, 0.7]
	var k := 0
	var land_t := -1.0
	was_air = false
	while k < offs.size() and el < 5.0:
		await process_frame
		el += scene.get_process_delta_time()
		if not scene.player.is_on_floor():
			was_air = true
		elif was_air and land_t < 0.0:
			land_t = el
		scene.free_cam = {"pos": scene.player.global_position - f * 2.5 + r * 4.0 + Vector3(0.0, 2.2, 0.0), "look": scene.player.global_position + f * 2.0 + Vector3(0.0, 0.4, 0.0)}
		var rel := el - (land_t if land_t >= 0.0 else 1.12)
		if rel >= offs[k]:
			await _snap(scene, skill, tag, 20 + k, "chase_%+04d" % int(rel * 100))
			k += 1
	Engine.time_scale = 1.0


func _heal(scene, tag: String) -> void:
	var h := 1.5708
	scene.heading_angle = h
	var f := Vector3(sin(h), 0.0, cos(h))
	var r := Vector3(f.z, 0.0, -f.x)
	_reset(scene)
	await _frames(10)
	var p: Vector3 = scene.player.global_position
	scene.free_cam = {"pos": p + f * 2.9 + r * 0.8 + Vector3(0.0, 1.9, 0.0), "look": p + Vector3(0.0, 0.7, 0.0)}
	await _frames(6)
	scene.player_skills.call("_heal_aura")
	Engine.time_scale = 0.5
	var el := 0.0
	var marks := [0.25, 0.8, 1.6, 2.6, 3.4, 6.0, 9.0, 10.6]
	var n := 0
	while n < marks.size() and el < 14.0:
		await process_frame
		el += scene.get_process_delta_time()
		if el >= marks[n]:
			await _snap(scene, "heal_aura", tag, n, "t%03d" % int(el * 100))
			n += 1
	print("HEAL hp now ", scene.stats.hp, " / ", scene.stats.max_hp())

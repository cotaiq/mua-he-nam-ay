extends "res://tools/CaptureWorld.gd"
# Triệu Hồi Đom Đóm (M) on screen: casts the skill in the real game with a crook
# a few metres ahead and grabs the summon, the orbit, a dart in flight, the
# impact, the return and the dispersal, at night and by day.
# PNGs to artifacts/vfx_wave/fireflies/<tag>_*.png
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureFireflies.gd -- --fresh [--tag=after] [--only=night|day]

var _tag := "after"
var _only := ""
var _scene = null
var _hits := 0


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


func _grab(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var dir := DirAccess.open("res://artifacts")
	if dir != null and not dir.dir_exists("vfx_wave"):
		dir.make_dir("vfx_wave")
	dir = DirAccess.open("res://artifacts/vfx_wave")
	if not dir.dir_exists("fireflies"):
		dir.make_dir("fireflies")
	var path := ProjectSettings.globalize_path("res://artifacts/vfx_wave/fireflies/%s_%s.png" % [_tag, name])
	print("CAPTURED ", path, " ok=", image.save_png(path) == OK)


func _cam(scene, pos: Vector3, look: Vector3) -> void:
	scene.free_cam = _safe_cam(scene, pos, look)


# the camera keeps the child and the crook (which runs about) in frame
func _track(scene, foe, r: Vector3) -> void:
	var a: Vector3 = scene.player.global_position
	var b: Vector3 = foe.global_position
	var mid := (a + b) * 0.5
	var span := a.distance_to(b)
	var side := Vector3(-(b - a).z, 0.0, (b - a).x).normalized()
	if side.dot(r) < 0.0:
		side = -side
	_cam(scene, mid + side * (5.5 + span * 0.8) + Vector3(0.0, 4.2, 0.0), mid + Vector3(0.0, 1.0, 0.0))


func _set_hour(scene, hour: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": int(hour), "minute": int(fmod(hour, 1.0) * 60.0), "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.clock.free_minute = hour * 60.0


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="):
			_tag = a.substr(6)
		elif a.begins_with("--only="):
			_only = a.substr(7)
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_scene = scene
	await _frames(12)
	scene.combat.invulnerable_until = 1e9
	for n in scene.find_children("", "CanvasLayer", true, false):
		n.visible = false
	await _wait_s(5.0)
	scene.skills.ranks["fireflies"] = 3
	for hour_def in [["night", 22.0], ["day", 10.5]]:
		if _only != "" and _only != hour_def[0]:
			continue
		await _one(scene, hour_def[0], hour_def[1])
	quit(0)


func _one(scene, label: String, hour: float) -> void:
	_set_hour(scene, hour)
	await _wait_s(2.5)
	scene.clock.free_minute = hour * 60.0
	scene.skills.cooldowns.clear()
	scene.stats.chi = scene.stats.max_chi()
	var p: Vector3 = scene.player.global_position
	var h: float = scene.heading_angle
	var f := Vector3(sin(h), 0.0, cos(h))
	var r := Vector3(f.z, 0.0, -f.x)
	scene.enemies.set_process(false)
	var foe_at := p + f * 5.0 + r * 0.8
	foe_at.y = scene._ground_height(foe_at.x, foe_at.z)
	var foe = scene.enemies.spawn("thief", foe_at)
	foe.set_process(false) # it stands still for the shots
	foe.set_physics_process(false)
	await _frames(8)
	var wide_pos := p + f * 2.6 + r * 8.5 + Vector3(0.0, 4.2, 0.0)
	var wide_look := p + f * 2.6 + Vector3(0.0, 1.2, 0.0)
	var close_pos := p - f * 3.6 + r * 2.6 + Vector3(0.0, 2.0, 0.0)
	var close_look := p + Vector3(0.0, 1.3, 0.0)
	_cam(scene, wide_pos, wide_look)
	await _wait_s(1.2)
	await _grab(label + "_0_before")
	scene.player_skills._fireflies()
	scene.player_skills._fly_tick = 99.0 # the first dart is on my cue
	var sw = scene.player_skills._fly_fx
	_hits = 0
	sw.struck.connect(func(_t, _pt, lead): if lead: _hits += 1)
	await _wait_s(0.12)
	await _grab(label + "_1_summon")
	_cam(scene, close_pos, close_look)
	await _wait_s(1.6)
	await _grab(label + "_2_orbit_close")
	_cam(scene, wide_pos, wide_look)
	await _wait_s(0.6)
	await _grab(label + "_3_orbit_wide")
	# cue a dart and watch it
	scene.player_skills._fly_tick = 0.0
	var seen_out := false
	var near_shot := false
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 4000 and _hits == 0:
		await process_frame
		_track(scene, foe, r)
		var out_i := -1
		for i in sw.count:
			if sw.firefly_state(i) == 1:
				out_i = i
				break
		if out_i >= 0 and not seen_out:
			seen_out = true
			await _grab(label + "_4_dart_out")
		elif out_i >= 0 and not near_shot and sw.firefly_pos(out_i).distance_to(foe.global_position + Vector3(0, 0.9, 0)) < 2.2:
			near_shot = true
			await _grab(label + "_5_dart_near")
	_track(scene, foe, r)
	await _grab(label + "_6_impact")
	_track(scene, foe, r)
	await _wait_s(0.1)
	_track(scene, foe, r)
	await _grab(label + "_7_spark")
	await _wait_s(0.6)
	_track(scene, foe, r)
	await _grab(label + "_8_return")
	print("FIREFLIES ", label, " hits=", _hits, " foe alive=", foe.is_alive(), " busy=", sw.busy_count())
	_cam(scene, close_pos, close_look)
	await _wait_s(1.0)
	sw.finish()
	scene.player_skills._fly_left = 0.0
	await _wait_s(0.5)
	await _grab(label + "_9_end_a")
	await _wait_s(0.7)
	await _grab(label + "_9_end_b")
	await _wait_s(0.8)
	print("FIREFLIES ", label, " swarm freed=", not is_instance_valid(sw))
	scene.enemies.enemies.erase(foe)
	foe.despawn()

extends SceneTree
# Footage for the "new techniques and new props" trailer (video/, Remotion).
# Runs under Godot's Movie Maker at a fixed 30 fps, so game time is exact
# however slow the frame is:
#   godot --path D:/game --position -4000,-4000 --resolution 1920x1080 --fixed-fps 30 \
#         --write-movie D:/game/artifacts/film/raw.avi --script res://tools/FilmReel.gd -- --fresh --no-opening
# Each shot prints "SHOT <name> <first frame> <last frame>" (movie frames) for
# tools/film_cut.py, which cuts artifacts/film/raw.avi into video/public/clips/.
# The HUD is hidden; the camera is SceneRebuilder.free_cam, moved every frame.

var _main: Node
var _frame := 0
var _hold_hud := func(): pass
var _staged: Array = []


func _init() -> void:
	_run.call_deferred()


func _process(_d: float) -> bool:
	_frame += 1
	return false


func _run() -> void:
	_main = load("res://Main.tscn").instantiate()
	root.add_child(_main)
	await _wait(150)
	_set_hour(16.6)
	_main.combat.invulnerable_until = 1e9
	for id in ["star_leap", "whirlwind", "water_bridge", "heal_aura", "fireflies", "quake", "kame", "chi_ball"]:
		_main.skills.ranks[id] = 3
	_hold_hud = func():
		for c in _main.find_children("", "CanvasLayer", true, false):
			(c as CanvasLayer).visible = false
	process_frame.connect(_hold_hud)
	await _wait(240) # the yard props are placed, shaders warm, the streamer settles
	_set_hour(16.6)

	# 1. Nhà em's yard, the new props: a crane down over the fence from the road
	await _shot("intro_yard", 150, Vector3(-50.0, 9.0, 13.0), Vector3(-47.5, 4.2, 1.0), Vector3(-40.0, 0.5, 6.0), Vector3(-40.2, 0.6, 4.5),
		Vector3(-34.0, 0.0, 14.0))
	# 2. along the well corner: water jar, pickling jars, bucket, basket, carrying pole
	await _shot("props_well", 150, Vector3(-44.2, 1.25, 9.0), Vector3(-44.2, 1.35, 1.2), Vector3(-41.0, 0.5, 5.0), Vector3(-40.4, 0.45, -0.5),
		Vector3(-34.0, 0.0, 14.0))
	# 3. the porch from the vegetable plot: bamboo daybed, stools, stone mortar
	await _shot("props_porch", 150, Vector3(-43.6, 2.6, 10.2), Vector3(-42.6, 2.9, 11.0), Vector3(-40.2, 0.4, 7.0), Vector3(-39.7, 0.5, 6.4),
		Vector3(-34.0, 0.0, 14.0))
	# 4. haystacks behind the house
	await _orbit("haystacks", 150, Vector3(-26.75, 1.0, 3.8), 6.0, 2.6, 0.5, 1.5, Vector3(-34.0, 0.0, 14.0))

	# The action is staged on the open lawn by the pond at (8, 60); each shot's props are cleared after it.
	# 5. Quạt Ba Tiêu: a haystack sheds straw, the baskets and trays fly off
	var p5 := Vector3(2.0, 0.0, 62.0)
	await _place(p5, p5 + Vector3(0.0, 0.0, 1.0))
	_stage(p5, [["cay_rom", 0.0, 4.2], ["thung_tre", -1.0, 2.6], ["nia_tre", 1.1, 2.4], ["thung_tre", 0.6, 3.0], ["xo_nhom", -0.4, 2.2]])
	await _action("fan", 120, _cam(p5 + Vector3(0.0, 0.0, 2.4), 7.5, 2.2, 1.9), p5 + Vector3(0.0, 0.9, 2.4), {18: _fan, 62: _fan})

	# 6. Bước nhảy sao onto a group of jars
	var p6 := Vector3(14.0, 0.0, 58.0)
	await _place(p6, p6 + Vector3(0.0, 0.0, 1.0))
	_stage(p6, [["chum_nuoc", 0.0, 7.6], ["vai_sanh", 0.9, 7.0], ["vai_sanh", -0.9, 7.2], ["noi_dat", 0.5, 8.4], ["vai_sanh", -0.4, 8.5], ["ghe_dau", 1.4, 8.0]])
	await _action("star_leap", 120, _cam(p6 + Vector3(0.0, 0.0, 5.0), 9.0, 2.6, 1.7), p6 + Vector3(0.0, 1.2, 5.0), {15: _main.player_skills._star_leap})

	# 7. Chấn địa in a ring of stools, chairs, baskets and a daybed
	var p7 := Vector3(14.0, 0.0, 64.0)
	await _place(p7, p7 + Vector3(0.0, 0.0, 1.0))
	_stage(p7, [["ghe_dau", 2.0, 0.6], ["ghe_tre", -2.2, 0.8], ["thung_tre", 1.2, 2.0], ["vai_sanh", -1.4, 2.2], ["chong_tre", 0.0, 3.0], ["noi_dat", 2.4, -1.2], ["bo_cui", -2.4, -1.0], ["xo_nhom", 0.8, -2.2], ["long_ga", -1.0, -2.6]])
	await _action("quake", 120, _cam(p7, 8.0, 3.0, 2.3), p7 + Vector3(0.0, 0.6, 0.0), {30: _main.player_skills._quake})

	# 8. Cầu nước by the pond: jars burst, the jet splashes into the water
	var p8 := Vector3(8.0, 0.0, 60.0)
	var wdir := _water_dir(p8)
	await _place(p8, p8 + wdir)
	var side := Vector3(wdir.z, 0.0, -wdir.x)
	_stage_dir(p8, wdir, [["chum_nuoc", 0.0, 4.0], ["vai_sanh", 0.7, 5.2], ["vai_sanh", -0.6, 5.6], ["noi_dat", 0.2, 6.6]])
	await _action("water", 110, _cam_dir(p8 + wdir * 3.5, side, 7.0, 2.0), p8 + wdir * 4.0 + Vector3(0.0, 0.6, 0.0), {20: _main.player_skills._water_bridge})

	# 9. Kamehameha down a row of furniture
	var p9 := Vector3(2.0, 0.0, 56.0)
	await _place(p9, p9 + Vector3(0.0, 0.0, 1.0))
	_stage(p9, [["ghe_dau", 0.3, 3.5], ["thung_tre", -0.4, 5.0], ["chong_tre", 0.0, 7.0], ["vai_sanh", 0.5, 9.0], ["chum_nuoc", -0.3, 10.5], ["bo_cui", 0.2, 12.5], ["coi_da", -0.5, 14.5]])
	await _action("kame", 165, _cam(p9 + Vector3(0.0, 0.0, 6.0), 10.0, 2.4, 2.0), p9 + Vector3(0.0, 1.0, 6.0), {10: _kame_down, 75: _kame_up})

	# 10. Lốc gió đồng quê in a ring of props
	var p10 := Vector3(20.0, 0.0, 64.0)
	await _place(p10, p10 + Vector3(0.0, 0.0, 1.0))
	_stage(p10, [["thung_tre", 2.4, 0.0], ["nia_tre", -2.4, 0.4], ["ghe_tre", 0.0, 2.6], ["ghe_dau", 1.7, 1.8], ["vai_sanh", -1.8, 1.8], ["xo_nhom", 1.8, -1.8], ["bo_cui", -1.6, -2.0], ["quang_ganh", 0.0, -3.0], ["noi_dat", 3.0, -0.8]])
	await _orbit_action("whirlwind", 165, p10 + Vector3(0.0, 0.8, 0.0), 8.0, 3.6, 2.2, 3.4, {10: _main.player_skills._whirlwind})

	# 11. slow motion: a quake beside a cluster of jars, time at 0.25
	var p11 := Vector3(8.0, 0.0, 66.0)
	await _place(p11, p11 + Vector3(0.0, 0.0, 1.0))
	_stage(p11, [["chum_nuoc", 1.5, 1.0], ["vai_sanh", -1.3, 1.2], ["noi_dat", 0.4, 2.0], ["vai_sanh", 1.9, -0.6], ["ghe_dau", -1.6, -0.8], ["noi_dat", -0.4, -1.8]])
	await _action("slowmo", 150, _cam(p11, 5.5, 1.4, 2.0), p11 + Vector3(0.0, 0.6, 0.5), {12: _slow_quake, 140: _normal_time})
	Engine.time_scale = 1.0
	print("FILM done")
	process_frame.disconnect(_hold_hud)
	quit()


func _fan() -> void:
	_main.player_skills._fan_left = 0.0
	_main.player_skills.fan_swing()


func _kame_down() -> void:
	Input.action_press("act_kame")


func _kame_up() -> void:
	Input.action_release("act_kame")


func _slow_quake() -> void:
	Engine.time_scale = 0.25
	_main.player_skills._quake()


func _normal_time() -> void:
	Engine.time_scale = 1.0


# Props for a shot, set out round `at` in the child's frame (heading +z here):
# [kind, right, forward]. They are frozen until a blow wakes them.
func _stage(at: Vector3, list: Array) -> void:
	_stage_dir(at, Vector3(0.0, 0.0, 1.0), list)


func _stage_dir(at: Vector3, fwd: Vector3, list: Array) -> void:
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	for e in list:
		var p: Vector3 = at + right * float(e[1]) + fwd * float(e[2])
		var b = _main.yard_props._spawn(str(e[0]), p, randf() * TAU, false)
		if b != null:
			_staged.append(b)


# Off with a shot's props (and their pieces) so the next shot starts clean.
func _clear_stage() -> void:
	var lp = _main.loose_props
	for b in _staged:
		if is_instance_valid(b):
			lp.props = lp.props.filter(func(o): return o.body != b)
			b.queue_free()
	_staged.clear()
	for pc in lp._pieces:
		if is_instance_valid(pc.body):
			pc.body.queue_free()
	lp._pieces.clear()


# Direction from p to the nearest water within 20 m (flat), +z if none.
func _water_dir(p: Vector3) -> Vector3:
	var vd = _main.valley_dressing
	var best := Vector3(0.0, 0.0, 1.0)
	var bd := INF
	for a in 48:
		var d := Vector3(cos(TAU * a / 48.0), 0.0, sin(TAU * a / 48.0))
		for r in range(4, 21):
			if vd.is_water(p.x + d.x * r, p.z + d.z * r):
				if r < bd:
					bd = r
					best = d
				break
	return best


# A camera `dist` from `subject`, `h` up, starting at angle `a0` (0 = +x) and
# turning until its line of sight to the subject is clear.
func _cam(subject: Vector3, dist: float, h: float, a0: float) -> Vector3:
	return _cam_dir(subject, Vector3(cos(a0), 0.0, sin(a0)), dist, h)


func _cam_dir(subject: Vector3, d0: Vector3, dist: float, h: float) -> Vector3:
	var space: PhysicsDirectSpaceState3D = _main.get_world_3d().direct_space_state
	var a0 := atan2(d0.z, d0.x)
	for k in 24:
		var a := a0 + (0.26 * ((k + 1) / 2)) * (1.0 if k % 2 == 0 else -1.0)
		var c := subject + Vector3(cos(a) * dist, 0.0, sin(a) * dist)
		c.y = maxf(_main._ground_height(c.x, c.z), 0.0) + h
		var q := PhysicsRayQueryParameters3D.create(c, subject + Vector3(0.0, 1.0, 0.0), 1)
		q.exclude = [_main.player.get_rid()]
		var hit := space.intersect_ray(q)
		if hit.is_empty() or hit.get("collider") is RigidBody3D:
			return c
	return subject + Vector3(cos(a0) * dist, h, sin(a0) * dist)


func _set_hour(h: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	_main.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": int(h), "minute": int(fmod(h, 1.0) * 60.0), "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	_main.clock.preview = -1
	_main.clock.free_minute = h * 60.0


func _wait(n: int) -> void:
	for i in n:
		await process_frame


func _fill() -> void:
	_main.stats.chi = _main.stats.max_chi()
	_main.stats.stamina = _main.stats.max_stamina()
	_main.stats.hp = _main.stats.max_hp()
	_main.skills.cooldowns.clear()


# The child at `at`, facing `face`; a few frames to settle (not in any shot).
func _place(at: Vector3, face: Vector3) -> void:
	at.y = _main._ground_height(at.x, at.z) + 0.05
	_main.player.position = at
	_main.player.velocity = Vector3.ZERO
	_main.notify_teleport()
	var d := face - at
	_main.heading_angle = atan2(d.x, d.z)
	_main.free_cam = {"pos": at + Vector3(0.0, 2.0, -4.0), "look": at}
	_fill()
	await _wait(25)


func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


# A camera move from (p0, l0) to (p1, l1) over n frames; `park` = where the child waits off screen.
func _shot(name: String, n: int, p0: Vector3, p1: Vector3, l0: Vector3, l1: Vector3, park := Vector3.INF) -> void:
	if park != Vector3.INF:
		_main.player.position = park + Vector3(0.0, _main._ground_height(park.x, park.z) + 0.05, 0.0)
		_main.notify_teleport()
	_main.free_cam = {"pos": p0, "look": l0}
	await _wait(8)
	var f0 := _frame
	for i in n:
		var t := _ease(float(i) / float(n - 1))
		_main.free_cam = {"pos": p0.lerp(p1, t), "look": l0.lerp(l1, t)}
		await process_frame
	print("SHOT %s %d %d" % [name, f0, _frame])


func _orbit(name: String, n: int, c: Vector3, r: float, h: float, a0: float, a1: float, park := Vector3.INF) -> void:
	if park != Vector3.INF:
		_main.player.position = park + Vector3(0.0, _main._ground_height(park.x, park.z) + 0.05, 0.0)
		_main.notify_teleport()
	_main.free_cam = {"pos": c + Vector3(cos(a0) * r, h, sin(a0) * r), "look": c}
	await _wait(8)
	var f0 := _frame
	for i in n:
		var a := lerpf(a0, a1, _ease(float(i) / float(n - 1)))
		_main.free_cam = {"pos": c + Vector3(cos(a) * r, h, sin(a) * r), "look": c}
		await process_frame
	print("SHOT %s %d %d" % [name, f0, _frame])


# A fixed camera (drifting 4 % toward the subject) and actions at given frames.
func _action(name: String, n: int, cam: Vector3, look: Vector3, acts: Dictionary) -> void:
	await _action_run(name, n, cam, look, acts)
	_clear_stage()


func _action_run(name: String, n: int, cam: Vector3, look: Vector3, acts: Dictionary) -> void:
	_main.free_cam = {"pos": cam, "look": look}
	await _wait(4)
	var f0 := _frame
	for i in n:
		if acts.has(i):
			_fill()
			(acts[i] as Callable).call()
		_main.free_cam = {"pos": cam.lerp(look, 0.04 * float(i) / float(n)), "look": look}
		await process_frame
	print("SHOT %s %d %d" % [name, f0, _frame])


func _orbit_action(name: String, n: int, c: Vector3, r: float, h: float, a0: float, a1: float, acts: Dictionary) -> void:
	await _orbit_run(name, n, c, r, h, a0, a1, acts)
	_clear_stage()


func _orbit_run(name: String, n: int, c: Vector3, r: float, h: float, a0: float, a1: float, acts: Dictionary) -> void:
	_main.free_cam = {"pos": c + Vector3(cos(a0) * r, h, sin(a0) * r), "look": c}
	await _wait(4)
	var f0 := _frame
	for i in n:
		if acts.has(i):
			_fill()
			(acts[i] as Callable).call()
		var a := lerpf(a0, a1, float(i) / float(n - 1))
		_main.free_cam = {"pos": c + Vector3(cos(a) * r, h, sin(a) * r), "look": c}
		await process_frame
	print("SHOT %s %d %d" % [name, f0, _frame])

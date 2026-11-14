extends "res://tools/CaptureWorld.gd"
# Plan 6, S5: Bà nội in her house (day and night), the three friends in the village and
# following the player. PNGs to artifacts/friends/.
# Usage (GPU lock first, never --headless):
#   godot --position -4000,-4000 --path D:/game --script res://tools/CaptureFriends.gd -- --fresh [--map mapc=x,z maps=140] [--ba] [--kids] [--follow] [--stage]

const OUT := "res://artifacts/friends/"

var _map_args: Array = []


func _arg(prefix: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return ""


func _has(flag: String) -> bool:
	return flag in OS.get_cmdline_user_args()


func _snap(scene, name: String, cam_pos: Vector3, look: Vector3, fov := 0.0) -> void:
	scene.free_cam = _safe_cam(scene, cam_pos, look)
	if fov > 0.0:
		scene.camera.fov = fov
	await _frames(6)
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path(OUT + name + ".png")
	print("CAPTURED ", path, " ok=", image.save_png(path) == OK)


func _clock(scene, hour: float, day_offset := 0) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	var h := int(hour)
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": h, "minute": int((hour - h) * 60.0), "second": 0}) - Time.get_time_zone_from_system().bias * 60.0 + day_offset * 86400.0
	scene.clock.preview = -1


# An orthographic top view with a labelled grid every 10 m, to pick spots.
func _map(scene) -> void:
	var c: Vector2 = _map_args[0]
	var size: float = _map_args[1]
	var step := 10.0
	var x0 := floorf((c.x - size * 0.5) / step) * step
	var z0 := floorf((c.y - size * 0.5) / step) * step
	var gx := x0
	while gx <= c.x + size * 0.5:
		var gz := z0
		while gz <= c.y + size * 0.5:
			var mk := Label3D.new()
			mk.text = "%d,%d" % [int(gx), int(gz)]
			mk.font_size = 48
			mk.pixel_size = 0.03
			mk.billboard = BaseMaterial3D.BILLBOARD_DISABLED
			mk.rotation_degrees = Vector3(-90, 0, 0)
			mk.modulate = Color(1, 1, 0)
			mk.outline_size = 12
			mk.no_depth_test = true
			mk.shaded = false
			scene.add_child(mk)
			mk.global_position = Vector3(gx, 30.0, gz)
			var dot := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.5, 20.0, 0.5)
			dot.mesh = bm
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = Color(1, 0, 0)
			dot.material_override = mat
			scene.add_child(dot)
			dot.global_position = Vector3(gx, 10.0, gz)
			gz += step
		gx += step
	scene.camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	scene.camera.size = size
	scene.camera.far = 400.0
	await _snap(scene, "map_%d_%d" % [int(c.x), int(c.y)], Vector3(c.x, 120.0, c.y + 0.01), Vector3(c.x, 0.0, c.y))


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("CaptureFriends: needs a real window; exiting.")
		quit(1)
		return
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(20)
	_clock(scene, 10.0)
	scene.combat.invulnerable_until = 1e9
	if _has("--map"):
		for one in _arg("maps_list=").split(";"):
			var f := one.split(",")
			if f.size() < 3:
				continue
			await _settle_at(scene, float(f[0]), float(f[1]))
			await _frames(40)
			_map_args = [Vector2(float(f[0]), float(f[1])), float(f[2])]
			await _map(scene)
		quit()
		return
	var friends = scene.get("friends")
	var home = scene.home
	if _has("--ba"):
		await _ba(scene, home)
	if _has("--kids") and friends != null:
		await _kids(scene, friends)
	if _has("--follow") and friends != null:
		await _follow(scene, friends)
	quit()


func _ba(scene, home) -> void:
	var g = home.grandma
	if g == null:
		print("FRIENDS: no grandma")
		return
	# by day at the tea table (a house interior: the camera inside, the walls around it)
	_clock(scene, 15.0)
	await _settle_at(scene, -35.0, 5.0)
	await _frames(90)
	var p: Vector3 = g.position_now()
	print("FRIENDS ba day at ", p, " built=", g._built)
	await _snap(scene, "ba_day_front", p + Vector3(0.6, 1.3, 3.0), p + Vector3(0.0, 0.85, 0.0), 55.0)
	await _snap(scene, "ba_day_close", p + Vector3(0.4, 1.25, 1.9), p + Vector3(0.0, 1.0, 0.0), 45.0)
	await _snap(scene, "ba_day_side", p + Vector3(-2.2, 1.4, 0.2), p + Vector3(0.0, 0.9, 0.0), 55.0)
	# in the evening beside the bed with the oil lamp
	_clock(scene, 20.5)
	scene.combat.invulnerable_until = 1e9
	await _frames(400)
	p = g.position_now()
	print("FRIENDS ba night at ", p, " moving=", g._moving)
	await _snap(scene, "ba_night_side", p + Vector3(-2.4, 1.3, 0.3), p + Vector3(0.0, 0.8, 0.0), 55.0)
	await _snap(scene, "ba_night_front", p + Vector3(-0.2, 0.95, -1.6), p + Vector3(0.0, 0.85, 0.0), 55.0)
	await _snap(scene, "ba_night_room", p + Vector3(1.6, 1.8, 2.6), p + Vector3(-0.4, 0.7, -0.6), 65.0)


func _kids(scene, f) -> void:
	_clock(scene, 12.5)
	await _settle_at(scene, -6.0, 16.0)
	await _frames(240)
	for id in ["ti", "hoa", "teo"]:
		print("FRIENDS ", id, " at ", f.pos_of(id), " indoors=", f.is_indoors(id))
	var c: Vector3 = f.pos_of("hoa")
	await _snap(scene, "kids_village", Vector3(-4.5, 1.7, 17.0), Vector3(2.0, 1.0, 13.0), 60.0)
	await _snap(scene, "kids_village_wide", Vector3(-6.0, 3.0, 22.0), Vector3(2.0, 0.8, 12.0), 65.0)
	for id in ["ti", "hoa", "teo"]:
		var k: Dictionary = f.kid(id)
		var p: Vector3 = k.pos
		var fwd := Vector3(sin(k.yaw), 0.0, cos(k.yaw))
		await _snap(scene, "kid_%s_front" % id, p + fwd * 2.6 + Vector3(0, 1.0, 0), p + Vector3(0, 0.72, 0), 40.0)
		var side := Vector3(fwd.z, 0.0, -fwd.x)
		await _snap(scene, "kid_%s_side" % id, p + side * 2.6 + Vector3(0, 1.0, 0), p + Vector3(0, 0.72, 0), 40.0)
		await _snap(scene, "kid_%s_back" % id, p - fwd * 2.6 + Vector3(0, 1.0, 0), p + Vector3(0, 0.72, 0), 40.0)
	# the three with the player (the player is a pupil too)
	scene.player.position = Vector3(-1.0, scene._ground_height(-1.0, 12.0) + 1.0, 12.0)
	await _frames(30)
	await _snap(scene, "kids_with_player", Vector3(-1.0, 1.5, 19.0), Vector3(2.0, 0.9, 12.5), 55.0)


func _follow(scene, f) -> void:
	_clock(scene, 11.0)
	await _settle_at(scene, 2.0, 16.0)
	await _frames(60)
	f.step_override = {"id": "cap", "kind": "quest", "party": true}
	var pos: Vector3 = scene.player.position
	scene.movement_locked = true
	# the player walks 30 m north along the village road, the friends come after
	for i in 420:
		pos += Vector3(0.0, 0.0, -0.062)
		pos.y = scene._ground_height(pos.x, pos.z) + 0.95
		scene.player.position = pos
		scene.player.velocity = Vector3.ZERO
		await physics_frame
		if i % 70 == 69:
			var back := Vector3(0.0, 0.0, 1.0)
			var ds := PackedFloat32Array()
			for id in ["ti", "hoa", "teo"]:
				var q: Vector3 = f.pos_of(id)
				ds.append(Vector2(q.x - pos.x, q.z - pos.z).length())
			print("FRIENDS follow dist ", ds, " following=", f.following)
	await _snap(scene, "follow_behind", pos + Vector3(4.0, 1.8, -5.0), pos + Vector3(-0.5, 0.9, 3.0), 60.0)
	await _snap(scene, "follow_side", pos + Vector3(6.0, 1.5, 2.0), pos + Vector3(0.0, 0.9, 1.5), 60.0)
	scene.movement_locked = false
	f.step_override = {}

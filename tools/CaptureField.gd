extends "res://tools/CaptureWorld.gd"
# The football field behind the school (game/life/FootballField.gd).
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureField.gd -- --fresh [--play]

func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(20)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 16, "minute": 30, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	var f = scene.get("football")
	var c := Vector3(-20.0, 0.0, -120.0)
	if f != null and f.ok:
		c = f.centre
	await _settle_at(scene, c.x, c.z + 16.0)
	await _frames(120)
	if "--map" in OS.get_cmdline_user_args():
		# an orthographic map, 100 m tall, with markers every 20 m (red on x, blue on z)
		for gx in range(-60, 41, 20):
			for gz in range(-160, -79, 20):
				var mk := MeshInstance3D.new()
				var bm := BoxMesh.new()
				bm.size = Vector3(1.2, 6.0, 1.2)
				mk.mesh = bm
				var mat := StandardMaterial3D.new()
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mat.albedo_color = Color(1, 0, 0) if gx == -20 else (Color(0, 0.4, 1) if gz == -120 else Color(1, 1, 0))
				mk.material_override = mat
				scene.add_child(mk)
				mk.global_position = Vector3(gx, 1.0, gz)
		var mc := Vector2(-10.0, -120.0)
		var ms := 100.0
		for a: String in OS.get_cmdline_user_args():
			if a.begins_with("mapc="):
				var xy := a.substr(5).split(",")
				mc = Vector2(float(xy[0]), float(xy[1]))
			if a.begins_with("maps="):
				ms = float(a.substr(5))
		scene.camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		scene.camera.size = ms
		await _shot(scene, "field_map", Vector3(mc.x, 120.0, mc.y + 0.01), Vector3(mc.x, 0.0, mc.y))
		quit()
		return
	if "--signs" in OS.get_cmdline_user_args():
		await _settle_at(scene, -9.0, -46.0)
		await _shot(scene, "field_sign_gate", Vector3(-10.5, 1.7, -46.0), Vector3(-9.0, 2.2, -52.0))
		await _settle_at(scene, 4.5, -118.0)
		await _shot(scene, "field_sign_entry", Vector3(3.0, 1.7, -117.0), Vector3(4.5, 2.2, -124.0))
		quit()
		return
	await _shot(scene, "field_top", c + Vector3(0.0, 60.0, 0.5), c)
	var ax: Vector3 = f.axis if f != null and f.ok else Vector3(1, 0, 0)
	var side := Vector3(-ax.z, 0.0, ax.x)
	await _shot(scene, "field_main", c - ax * 24.0 + side * 3.0 + Vector3(0.0, 2.2, 0.0), c + ax * 12.0 + Vector3(0.0, 1.0, 0.0))
	await _frames(90)
	await _shot(scene, "field_side", c + side * 20.0 + Vector3(0.0, 3.0, 0.0), c)
	await _shot(scene, "field_goal", c + ax * 8.0 + side * 4.0 + Vector3(0.0, 1.5, 0.0), c + ax * 20.0 + Vector3(0.0, 1.0, 0.0))
	if f != null and f.ok:
		print("FIELD kids %d, ball at %s, goals %d" % [f.kids.size(), f.ball_pos, f.goals])
	quit()

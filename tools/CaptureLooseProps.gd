extends "res://tools/CaptureWorld.gd"
# The loose objects (game/world/LooseProps.gd): one shot of each kind (mesh +
# size), then a knock test (a quake next to a group) before / after.
#   godot --path D:/game --position -4000,-4000 --script res://tools/CaptureLooseProps.gd -- --fresh [--knock=x,z] [--kinds]
# PNGs in artifacts/loose/.

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/loose"))
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(60)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	await _frames(60)
	var lp = scene.loose_props
	print("LOOSE count ", lp.props.size())
	var args := OS.get_cmdline_user_args()
	if "--kinds" in args:
		var seen := {}
		var i := 0
		for o in lp.props:
			var key := str(o.src)
			if seen.has(key):
				continue
			seen[key] = true
			var p: Vector3 = o.body.global_position + Vector3(0.0, o.size.y * 0.5, 0.0)
			var dist := maxf(3.5, o.size.length() * 4.0)
			scene.player.position = p + Vector3(6.0, 0.0, 6.0)
			scene.notify_teleport()
			await _frames(3)
			scene.free_cam = {"pos": p + Vector3(dist * 0.7, dist * 0.55, dist * 0.7), "look": p}
			await _frames(4)
			await RenderingServer.frame_post_draw
			var img := root.get_texture().get_image()
			img.resize(480, 270)
			img.save_png(ProjectSettings.globalize_path("res://artifacts/loose/kind_%02d.png" % i))
			print("KIND %02d %s at %s size %s" % [i, o.src, str(o.body.global_position), str(o.size)])
			i += 1
	for a in args:
		if a.begins_with("--knock="):
			var xy := a.substr(8).split(",")
			var at := Vector3(float(xy[0]), 0.0, float(xy[1]))
			at.y = scene._ground_height(at.x, at.z)
			scene.player.position = at + Vector3(0.0, 0.1, 0.0)
			scene.notify_teleport()
			await _frames(30)
			var cam := {"pos": at + Vector3(7.0, 4.5, 7.0), "look": at}
			for b in args:
				if b.begins_with("--cam="):
					var c3 := b.substr(6).split(",")
					cam.pos = Vector3(float(c3[0]), float(c3[1]), float(c3[2]))
			scene.free_cam = cam
			await _frames(5)
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/loose/knock_0.png"))
			scene.combat.hit_sphere(at + Vector3(0.0, 0.3, 0.0), 4.5, 1.0, 9.0, {"stagger": true, "launch": true, "energy": true})
			for k in [0.25, 0.7, 2.0]:
				var t0 := Time.get_ticks_msec()
				while Time.get_ticks_msec() - t0 < int(k * 1000.0 / 1.0) - (0 if k == 0.25 else 0):
					await process_frame
				scene.free_cam = cam
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/loose/knock_%s.png" % str(k)))
				print("KNOCK shot ", k)
	quit()

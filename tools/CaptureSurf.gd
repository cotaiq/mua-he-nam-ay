extends "res://tools/CaptureWorld.gd"
# tools/CaptureSurf.gd — the surf on the two beaches from several sides: eye
# level on the sand, along the waterline, from 22 m up, from the sea looking
# in, standing in the shallows, and (east) at dusk; plus a burst of 4 frames
# 0.25 s apart from the sand to see a wave break. PNGs in
# artifacts/water/surf_<tag>_<beach>_<view>.png.
#   godot --position -4000,-4000 --resolution 1920x1080 --path D:/game --script res://tools/CaptureSurf.gd -- --fresh --no-opening --no-forest --no-clouds [--tag=x]

var tag := "x"


func _pin(scene, hour: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	var h := int(hour)
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": h, "minute": int((hour - h) * 60.0), "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.clock.free_minute = hour * 60.0


func _snap(scene, name: String, pos: Vector3, look: Vector3, settle := 30) -> void:
	scene.free_cam = {"pos": pos, "look": look}
	await _frames(settle)
	root.get_viewport().get_texture().get_image().save_png("res://artifacts/water/surf_%s_%s.png" % [tag, name])
	print("SHOT ", name)


func _ground(wt, p: Vector2) -> float:
	return maxf(float(wt.height(p.x, p.y)), 0.0)


func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--tag="):
			tag = a.substr(6)
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(30)
	_pin(scene, 10.0)
	scene.combat.invulnerable_until = 1e9
	scene.realism.apply_quality(2)
	var hud = scene.get_node_or_null("HUD")
	if hud != null:
		hud.visible = false
	var wt = scene.world_terrain
	var oc = scene.world_ocean
	var pts: Dictionary = wt.meta.get("spawn_points", {})
	for beach: String in ["beach_east", "beach_south"]:
		var sp: Array = pts.get(beach, [])
		if sp.size() < 2:
			continue
		var b := Vector2(float(sp[0]), float(sp[sp.size() - 1]))
		scene.player.global_position = Vector3(b.x, 5.0, b.y)
		scene.notify_teleport()
		await _settle_at(scene, b.x, b.y, 30000)
		var sea := b
		var found := false
		for r in range(10, 500, 10):
			for k in 32:
				var q := b + Vector2.from_angle(k * TAU / 32.0) * float(r)
				if float(wt.height(q.x, q.y)) < -4.0 and oc.is_sea(q.x, q.y):
					sea = q
					found = true
					break
			if found:
				break
		var d := (sea - b).normalized()
		var side := Vector2(-d.y, d.x)
		var wl := b
		for i in 400:
			var q2 := b + d * float(i) * 0.5
			if float(wt.height(q2.x, q2.y)) < 0.0:
				wl = q2
				break
		var bn: String = beach.substr(6)
		var e1 := wl - d * 8.0
		var look1 := Vector3(wl.x + d.x * 25.0, 0.2, wl.y + d.y * 25.0)
		await _snap(scene, bn + "_eye", Vector3(e1.x, _ground(wt, e1) + 1.6, e1.y), look1, 60)
		for f in 4:
			var t0 := Time.get_ticks_msec()
			while Time.get_ticks_msec() - t0 < 250:
				await process_frame
			root.get_viewport().get_texture().get_image().save_png("res://artifacts/water/surf_%s_%s_burst%d.png" % [tag, bn, f])
		var e2 := wl + side * 18.0 - d * 2.0
		await _snap(scene, bn + "_along", Vector3(e2.x, _ground(wt, e2) + 1.4, e2.y), Vector3(wl.x - side.x * 10.0 + d.x * 6.0, 0.0, wl.y - side.y * 10.0 + d.y * 6.0))
		var e3 := wl - d * 25.0 + side * 10.0
		await _snap(scene, bn + "_aerial", Vector3(e3.x, 22.0, e3.y), Vector3(wl.x + d.x * 20.0, 0.0, wl.y + d.y * 20.0))
		var e4 := wl + d * 35.0
		await _snap(scene, bn + "_from_sea", Vector3(e4.x, 1.2, e4.y), Vector3(wl.x, 0.5, wl.y))
		var e5 := wl + d * 5.0
		await _snap(scene, bn + "_wading", Vector3(e5.x, 1.0, e5.y), Vector3(e5.x + side.x * 14.0 + d.x * 3.0, 0.2, e5.y + side.y * 14.0 + d.y * 3.0))
		if beach == "beach_east":
			_pin(scene, 17.4)
			await _frames(90)
			await _snap(scene, bn + "_dusk", Vector3(e1.x, _ground(wt, e1) + 1.6, e1.y), look1)
			_pin(scene, 10.0)
			await _frames(30)
	quit(0)

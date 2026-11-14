extends "res://tools/CaptureWorld.gd"
# VFX wave (WATER): casts Cầu Nước (U) and Lốc Gió Đồng Quê (L) in the real game
# and grabs frames over each cast's life, at game-time marks (the clock is slowed
# with Engine.time_scale so the marks are reachable). PNGs go to
# artifacts/vfx_wave/<skill>/<tag>_<what>_<n>.png.
# Usage (GPU, off-screen, take the lock first):
#   godot --path . --position -4000,-4000 --script res://tools/CaptureWaterWind.gd -- --fresh
#       [--skill=water|wind|both] [--hour=10] [--near] [--tag=after] [--slow=0.2]
#   --near: stand on a pond/canal bank and shoot over the water (the 1.3x case)

var _scene = null
var _tag := "after"
var _slow := 0.2
var _hour := 10.0


func _arg(key: String, def: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + key + "="):
			return a.substr(key.length() + 3)
	return def


func _has(flag: String) -> bool:
	return OS.get_cmdline_user_args().has("--" + flag)


func _wait_s(seconds: float) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await process_frame


# Waits `seconds` of GAME time (Engine.time_scale applies) by counting real time / scale.
func _wait_gt(seconds: float) -> void:
	await _wait_s(seconds / maxf(Engine.time_scale, 0.01))


# Waits (frame by frame) until the effect node stored in the game's meta `key` has reached `mark` seconds of age.
func _wait_age(key: String, mark: float) -> float:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 20000:
		await process_frame
		if _scene.has_meta(key):
			var n = _scene.get_meta(key)
			if is_instance_valid(n) and float(n.age) >= mark:
				return float(n.age)
	return -1.0


func _grab(dirname: String, name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var d := ProjectSettings.globalize_path("res://artifacts/vfx_wave/%s" % dirname)
	DirAccess.make_dir_recursive_absolute(d)
	var path := "%s/%s_%s.png" % [d, _tag, name]
	print("CAPTURED ", path, " ok=", image.save_png(path) == OK)


func _gi_settle() -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 15000:
		var rl = _scene.realism
		if rl._gi_resume_frame < 0 and not rl._gi_settling:
			break
		await process_frame
	await _wait_s(2.0)


func _pin_clock(hour: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	var h := int(floor(hour))
	var m := int(round((hour - h) * 60.0))
	_scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": h, "minute": m, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	_scene.clock.preview = -1


# A bank spot: standing there the water starts within ~3 m along `dir`. Returns {pos, dir} or {}.
func _find_bank(p0: Vector3) -> Dictionary:
	var dr = _scene.valley_dressing
	var r := 3.0
	while r < 120.0:
		for i in 48:
			var a := TAU * float(i) / 48.0
			var w := p0 + Vector3(cos(a), 0.0, sin(a)) * r
			if not dr.is_water(w.x, w.z):
				continue
			for k in 16:
				var dd := Vector3(cos(TAU * k / 16.0), 0.0, sin(TAU * k / 16.0))
				var b := w
				var n := 0
				while dr.is_water(b.x, b.z) and n < 60:
					b -= dd * 0.5
					n += 1
				if n >= 60 or n < 1:
					continue
				# water must stretch on for ~8 m past the edge in this direction
				var far := b + dd * 8.0
				if not dr.is_water(far.x, far.z):
					continue
				var st := b - dd * 2.0
				if dr.is_water(st.x, st.z):
					continue
				return {"pos": st, "dir": dd}
		r += 3.0
	return {}


# An open spot: 13 m of clear space (no collider) along dir, nearly flat, no water, nobody near.
func _find_open(p0: Vector3, skip := 0) -> Dictionary:
	var found := 0
	var prev: Array = []
	var space: PhysicsDirectSpaceState3D = _scene.player.get_world_3d().direct_space_state
	var dr = _scene.valley_dressing
	var r := 4.0
	while r < 150.0:
		for i in 24:
			var a := TAU * float(i) / 24.0
			var c := p0 + Vector3(cos(a), 0.0, sin(a)) * r
			c.y = _scene._ground_height(c.x, c.z)
			if dr.is_water(c.x, c.z):
				continue
			for k in 8:
				var dd := Vector3(cos(TAU * k / 8.0), 0.0, sin(TAU * k / 8.0))
				var ok := true
				var maxdy := 0.0
				for m in range(0, 16):
					var w := c + dd * float(m) - dd * 4.0
					var gy: float = _scene._ground_height(w.x, w.z)
					maxdy = maxf(maxdy, absf(gy - c.y))
					if dr.is_water(w.x, w.z):
						ok = false
						break
				if not ok or maxdy > 0.5:
					continue
				var q := PhysicsRayQueryParameters3D.create(c + Vector3(0, 1.0, 0) - dd * 5.0, c + Vector3(0, 1.0, 0) + dd * 13.0, 0xFFFFFFFF & ~(1 << 18))
				q.exclude = [_scene.player.get_rid()]
				var hit := space.intersect_ray(q)
				if hit.is_empty():
					# sideways room for the camera too
					var perp := Vector3(-dd.z, 0.0, dd.x)
					var q2 := PhysicsRayQueryParameters3D.create(c + Vector3(0, 1.0, 0), c + Vector3(0, 1.0, 0) + perp * 7.5, 0xFFFFFFFF & ~(1 << 18))
					q2.exclude = [_scene.player.get_rid()]
					var q3 := PhysicsRayQueryParameters3D.create(c + Vector3(0, 1.0, 0), c + Vector3(0, 1.0, 0) - perp * 7.5, 0xFFFFFFFF & ~(1 << 18))
					q3.exclude = [_scene.player.get_rid()]
					if space.intersect_ray(q2).is_empty() and space.intersect_ray(q3).is_empty():
						var far := false
						for pp in prev:
							if (pp as Vector3).distance_to(c) < 25.0:
								far = true
						if far:
							continue
						if found >= skip:
							return {"pos": c, "dir": dd}
						found += 1
						prev.append(c)
		r += 4.0
	return {}


func _stand(pos: Vector3, dir: Vector3) -> void:
	var s = _scene
	pos.y = s._ground_height(pos.x, pos.z)
	s.player.position = pos + Vector3(0.0, 0.6, 0.0)
	s.player.velocity = Vector3.ZERO
	s.heading_angle = atan2(dir.x, dir.z)
	s.notify_teleport()
	if not _has("nostage"):
		# a plain dirt disc over whatever grows here, so the effect is judged on a clean ground
		var disc := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 22.0
		cyl.bottom_radius = 22.0
		cyl.height = 0.06
		disc.mesh = cyl
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.5, 0.42, 0.32)
		m.roughness = 1.0
		disc.material_override = m
		s.scene_root.add_child(disc)
		disc.global_position = Vector3(pos.x, pos.y + 0.02, pos.z)
	await _frames(25)


func _ready_skills() -> void:
	var s = _scene
	s.skills.scrolls["shield"] = true
	for id in ["star_leap", "whirlwind", "water_bridge", "heal_aura", "fireflies", "shield"]:
		s.skills.ranks[id] = 3
	s.stats.chi = s.stats.max_chi()
	s.stats.stamina = s.stats.max_stamina()
	s.stats.hp = s.stats.max_hp()
	s.skills.cooldowns.clear()


func _cam(pos: Vector3, look: Vector3) -> void:
	_scene.free_cam = _safe_cam(_scene, pos, look)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("CaptureWaterWind: needs a real window; exiting.")
		quit(1)
		return
	_tag = _arg("tag", "after")
	_slow = float(_arg("slow", "0.2"))
	_hour = float(_arg("hour", "10"))
	var which := _arg("skill", "both")
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	_scene = scene
	await _frames(12)
	_pin_clock(_hour)
	scene.combat.invulnerable_until = 1e9
	for n in scene.find_children("", "CanvasLayer", true, false):
		n.visible = false
	await _wait_s(4.0)
	var p0: Vector3 = scene.player.global_position
	var stand_pos := p0
	var dir := Vector3(1.0, 0.0, 0.0)
	if _has("near"):
		var bank := _find_bank(p0)
		if bank.is_empty():
			print("WATERWIND: no bank found near the spawn")
			quit(1)
			return
		stand_pos = bank.pos
		dir = bank.dir
		print("WATERWIND bank ", bank)
	if not _has("near") and not _has("here"):
		var open := _find_open(p0, int(_arg("spot", "0")))
		if not open.is_empty():
			stand_pos = open.pos
			dir = open.dir
			print("WATERWIND open spot ", open)
	await _stand(stand_pos, dir)
	_ready_skills()
	var enemies: Array = []
	if _has("enemy"):
		for k in 2:
			var ep: Vector3 = stand_pos + dir * (4.5 + 2.2 * k) + Vector3(-dir.z, 0.0, dir.x) * (0.3 - 0.5 * k)
			ep.y = scene._ground_height(ep.x, ep.z)
			var e = scene.enemies.spawn("thief", ep)
			enemies.append(e)
		await _frames(6)
	var perp := Vector3(-dir.z, 0.0, dir.x) * float(_arg("side", "1"))
	var base: Vector3 = scene.player.global_position
	var tag_dir := "near" if _has("near") else "dry"

	if which == "water" or which == "both":
		# side view and a 3/4 view from behind
		var endp := base + dir * 10.0
		var views := {
			"wide": [base + dir * 5.0 + perp * 7.0 + Vector3(0.0, 1.8, 0.0), base + dir * 5.0 + Vector3(0.0, 0.5, 0.0)],
			"close": [base + dir * 3.0 + perp * 2.6 + Vector3(0.0, 0.9, 0.0), base + dir * 4.8 + Vector3(0.0, 0.5, 0.0)],
			"impact": [endp - dir * 2.0 + perp * 3.4 + Vector3(0.0, 1.3, 0.0), endp + Vector3(0.0, 0.4, 0.0)],
			"back": [base - dir * 3.2 + perp * 1.6 + Vector3(0.0, 1.9, 0.0), base + dir * 6.0 + Vector3(0.0, 0.5, 0.0)],
		}
		for vname in views:
			_cam(views[vname][0], views[vname][1])
			await _frames(6)
			await _gi_settle()
			_ready_skills()
			scene.heading_angle = atan2(dir.x, dir.z)
			print("WATERWIND view ", vname, " player ", scene.player.global_position, " cam ", scene.camera.global_position, " free_cam ", scene.free_cam)
			await _grab("water", "%s_%s_0_before" % [tag_dir, vname])
			Engine.time_scale = _slow
			for e in enemies:
				if is_instance_valid(e):
					e.global_position = e.global_position
			scene.player_skills._water_bridge()
			var marks := [0.08, 0.2, 0.4, 0.56, 0.8, 1.2, 1.7]
			var k := 1
			for m in marks:
				var got := await _wait_age("water_jet", m)
				await _grab("water", "%s_%s_%d_t%03d" % [tag_dir, vname, k, int(got * 100)])
				k += 1
			Engine.time_scale = 1.0
			await _wait_s(1.0)

	if which == "wind" or which == "both":
		var views := {
			"side": [base + perp * 6.0 + Vector3(0.0, 2.0, 0.0), base + Vector3(0.0, 1.0, 0.0)],
			"low": [base - dir * 5.0 + perp * 2.0 + Vector3(0.0, 0.9, 0.0), base + Vector3(0.0, 1.3, 0.0)],
		}
		for vname in views:
			_cam(views[vname][0], views[vname][1])
			await _frames(6)
			await _gi_settle()
			_ready_skills()
			await _grab("wind", "%s_%s_0_before" % [tag_dir, vname])
			Engine.time_scale = _slow
			scene.player_skills._whirlwind()
			var marks := [0.2, 0.6, 1.2, 2.0, 2.8, 3.04, 3.25, 3.6, 4.0]
			var k := 1
			for m in marks:
				var got := await _wait_age("whirlwind_fx", m)
				if _has("walk") and k == 4:
					scene.player.position += dir * 2.5 # the funnel must come along
				await _grab("wind", "%s_%s_%d_t%03d" % [tag_dir, vname, k, int(got * 100)])
				k += 1
			Engine.time_scale = 1.0
			await _wait_s(1.0)
	print("WATERWIND done")
	quit(0)

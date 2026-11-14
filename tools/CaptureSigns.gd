extends "res://tools/CaptureWorld.gd"
# Village signs, the pond by the east road, the birds and the city market,
# for the signs / bridge / birds / sharpness pass. Shots: signs_*.png.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureSigns.gd -- --fresh [--aa]


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(20)
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	var args := OS.get_cmdline_user_args()
	if "--aa" in args:
		await _aa(scene)
		quit()
		return
	await _settle_at(scene, -26.0, 30.0)
	await _shot(scene, "signs_shops", Vector3(-26.0, 3.0, 34.0), Vector3(-26.0, 2.0, 21.0))
	await _shot(scene, "signs_shop_near", Vector3(-38.0, 2.2, 25.5), Vector3(-40.0, 2.6, 21.3))
	if "--quick" in args:
		await _shot(scene, "signs_village_lines", Vector3(-50.0, 1.7, 30.0), Vector3(-50.0, 5.0, -10.0))
		await _shot(scene, "signs_village_lines2", Vector3(-70.0, 1.7, 26.0), Vector3(-100.0, 4.0, 23.9))
		quit()
		return
	await _settle_at(scene, -20.0, -78.0)
	await _shot(scene, "signs_school", Vector3(-20.0, 3.0, -78.0), Vector3(-36.75, 2.5, -77.0))
	await _shot(scene, "signs_school_n", Vector3(-20.0, 3.0, -80.0), Vector3(-26.0, 2.5, -93.75))
	await _settle_at(scene, 12.0, 34.0)
	await _shot(scene, "signs_pond_top", Vector3(14.0, 55.0, 33.0), Vector3(14.0, 0.0, 32.9))
	await _shot(scene, "signs_pond_road", Vector3(-6.0, 4.0, 28.0), Vector3(12.0, 0.0, 38.0))
	await _shot(scene, "signs_pond_side", Vector3(20.0, 5.0, 18.0), Vector3(14.0, 0.0, 38.0))
	# a bird, from beside its path, twice: it must fly head first
	var bird: Node3D = scene.birds[3]
	for k in 2:
		var bp := bird.global_position
		print("BIRD at ", bp, " yaw ", bird.rotation.y)
		scene.free_cam = {"pos": bp + Vector3(0.0, 1.2, 5.0), "look": bp}
		await _frames(2)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/world/signs_bird_%d.png" % k))
		print("BIRD moved to ", bird.global_position, " dir ", (bird.global_position - bp).normalized(), " nose ", bird.global_transform.basis.z)
	# the power lines: a village pole, the culvert, a hamlet road, a city street
	await _settle_at(scene, -60.0, 20.0)
	var pl = scene.power_lines
	var best: Dictionary = {}
	var bd := INF
	for pole: Dictionary in pl.poles:
		var d := Vector2(pole.pos.x + 60.0, pole.pos.z - 20.0).length()
		if pole.kind == "village" and d < bd:
			bd = d
			best = pole
	if not best.is_empty():
		var pp: Vector3 = best.pos
		var ac: Vector3 = best.across
		await _shot(scene, "signs_power_village", pp + ac * 7.0 + Vector3(3.0, 2.0, 3.0), pp + Vector3(0.0, 5.0, 0.0))
	await _settle_at(scene, 4.0, 30.0)
	await _shot(scene, "signs_culvert", Vector3(4.0, 2.5, 28.0), Vector3(7.0, 0.3, 37.5))
	await _shot(scene, "signs_culvert_n", Vector3(9.0, 2.2, 47.0), Vector3(7.0, 0.3, 38.0))
	for kind: String in ["rural_lv", "rural", "city"]:
		best = {}
		bd = INF
		for pole: Dictionary in pl.poles:
			if pole.kind == kind and (kind != "city" or pole.tr):
				var d := Vector2(pole.pos.x, pole.pos.z).length()
				if kind == "city":
					d = Vector2(pole.pos.x + 20.0, pole.pos.z + 900.0).length()
				if d < bd:
					bd = d
					best = pole
		if best.is_empty():
			continue
		var pp: Vector3 = best.pos
		var ac: Vector3 = best.across
		var al: Vector3 = ac.cross(Vector3.UP)
		await _settle_at(scene, pp.x + ac.x * 5.0, pp.z + ac.z * 5.0)
		await _shot(scene, "signs_power_" + kind, pp + ac * 9.0 + al * 6.0 + Vector3(0.0, 2.2, 0.0), pp + Vector3(0.0, 6.5, 0.0) - al * 8.0)
	quit()


func _aa(scene) -> void:
	var c := Vector3(-3.69, 4.73, -959.32)
	await _settle_at(scene, c.x + 12.0, c.z)
	var vp: Viewport = root
	var eye := c + Vector3(14.0, 1.7, 3.0)
	var look := c + Vector3(-10.0, 1.2, -1.0)
	for mode: String in ["taa", "fsr2", "smaa"]:
		vp.use_taa = mode == "taa"
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if mode == "fsr2" else Viewport.SCALING_3D_MODE_BILINEAR
		vp.scaling_3d_scale = 1.0
		vp.fsr_sharpness = 0.2
		vp.msaa_3d = Viewport.MSAA_DISABLED # keep the temporal comparison honest: MSAA off
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if mode == "smaa" else Viewport.SCREEN_SPACE_AA_DISABLED
		await _frames(30)
		await _shot(scene, "signs_market_" + mode, eye, look)
	# what Siêu thực now does: raster MSAA 4x under the FSR2 temporal pass
	# (above scale 1.0 Godot drops FSR2 to bilinear, so the top level stays
	# native + MSAA)
	vp.use_taa = false
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	vp.fsr_sharpness = 0.2
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.msaa_3d = Viewport.MSAA_4X
	vp.scaling_3d_scale = 1.0
	await _frames(30)
	await _shot(scene, "signs_market_fsr2_msaa", eye, look)

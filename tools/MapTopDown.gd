extends SceneTree
# tools/MapTopDown.gd — orthographic top-down tiles of the game for the 2D map
# (tools/gen_map.py stitches them). The player is moved to each tile so the
# outer world streams in round it; HUD, fog and clouds are off.
#   godot --path D:/game --position -4000,-4000 --script res://tools/MapTopDown.gd -- --fresh --no-opening --no-clouds
#         [--area=core|world] (default both)
# Writes artifacts/map/top_<i>_<j>.png (core, 6x6 over the 833 m valley) and
# artifacts/map/wtop_<i>_<j>.png (world, 16x16 over the 4096 m square). Each
# PNG is the window; the middle square (the window's height) is the tile.

const OUT := "res://artifacts/map/"

var scene
var cam: Camera3D
var _pos := Vector3.ZERO
var _ext := 100.0


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await physics_frame
		await process_frame


func _wait_ms(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame


func _hook() -> void:
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = _ext
	cam.near = 1.0
	cam.far = 1600.0
	cam.global_transform = Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)), _pos)


func _set_hour(h: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": int(h), "minute": int(fmod(h, 1.0) * 60.0), "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.clock.free_minute = h * 60.0


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var area := "both"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--area="):
			area = a.get_slice("=", 1)
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	_set_hour(11.5)
	if "combat" in scene and scene.combat != null:
		scene.combat.invulnerable_until = 1e9
	await _wait_ms(12000)
	_set_hour(11.5)
	for n in scene.find_children("*", "CanvasLayer", true, false):
		n.visible = false
	for n in scene.find_children("*", "WorldEnvironment", true, false):
		var e: Environment = n.environment
		e.fog_enabled = false
		e.volumetric_fog_enabled = false
	cam = scene.get_viewport().get_camera_3d()
	cam.attributes = null
	RenderingServer.frame_pre_draw.connect(_hook)
	if area != "world":
		await _grid(Vector2(-424.0, -441.0), 832.0, 6, "top", 420.0)
	if area != "core":
		await _grid(Vector2(-2056.0, -2073.0), 4096.0, 16, "wtop", 700.0)
	RenderingServer.frame_pre_draw.disconnect(_hook)
	print("MAPTOPDOWN DONE")
	quit(0)


func _grid(origin: Vector2, span: float, n: int, prefix: String, height: float) -> void:
	_ext = span / float(n)
	for tj in n:
		for ti in n:
			var cx := origin.x + _ext * (ti + 0.5)
			var cz := origin.y + _ext * (tj + 0.5)
			_pos = Vector3(cx, height, cz)
			scene.free_cam = {"pos": Vector3(cx, 120.0, cz + 60.0), "look": Vector3(cx, 0.0, cz)}
			if scene.player != null:
				var y: float = scene._terrain_height(cx, cz)
				var wt = scene.get("world_terrain")
				if wt != null and wt.has_method("covers") and wt.covers(cx, cz):
					y = wt.height(cx, cz)
				scene.player.global_position = Vector3(cx, maxf(y, 0.0) + 1.0, cz)
				if scene.has_method("notify_teleport"):
					scene.notify_teleport()
			await _frames(8)
			await _wait_ms(2600 if prefix == "wtop" else 2200)
			await RenderingServer.frame_post_draw
			var img: Image = scene.get_viewport().get_texture().get_image()
			img.save_png(OUT + "%s_%d_%d.png" % [prefix, ti, tj])
		print("MAPTOPDOWN %s row %d/%d" % [prefix, tj + 1, n])

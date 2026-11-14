extends SceneTree
# Bakes assets/textures/grass_mask.png: a top-down orthographic render where
# lawn-green albedo (unshaded) is white; roads, roofs, water and props are
# black. Realism grass only grows on white.
# Usage: godot --path . --script res://tools/BakeGrassMask.gd -- raw

const MIN := Vector2(-170.0, -190.0)
const SIZE := 320.0
const RES := 2048


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(5)
	for gi in scene.scene_root.find_children("", "GeometryInstance3D", true, false):
		var path := str(gi.get_path())
		if "Tán cây" in path or "PlayerController" in path or str(gi.name).begins_with("Person_") or gi is Label3D:
			gi.visible = false
	var vp := SubViewport.new()
	vp.size = Vector2i(RES, RES)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.world_3d = scene.get_viewport().world_3d
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	root.add_child(vp)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = SIZE
	cam.near = 1.0
	cam.far = 400.0
	cam.position = Vector3(MIN.x + SIZE * 0.5, 200.0, MIN.y + SIZE * 0.5)
	cam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	var plain := Environment.new()
	plain.background_mode = Environment.BG_COLOR
	plain.background_color = Color.BLACK
	plain.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	cam.environment = plain
	vp.add_child(cam)
	cam.current = true
	await _frames(8)
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	# classify: lawn-green albedo grows grass
	var mask := Image.create(RES, RES, false, Image.FORMAT_L8)
	var count := 0
	for y in RES:
		for x in RES:
			var c := img.get_pixel(x, y)
			var green := c.h * 360.0 > 65.0 and c.h * 360.0 < 150.0 and c.s > 0.25 and c.v > 0.25
			mask.set_pixel(x, y, Color.WHITE if green else Color.BLACK)
			count += int(green)
	mask.save_png(ProjectSettings.globalize_path("res://assets/textures/grass_mask.png"))
	img.save_png(ProjectSettings.globalize_path("res://artifacts/realism/topdown-raw.png"))
	var meta := {"min": [MIN.x, MIN.y], "size": SIZE, "res": RES}
	var f := FileAccess.open("res://assets/textures/grass_mask.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(meta))
	print("BAKED grass mask, grass pixels: ", count)
	quit()

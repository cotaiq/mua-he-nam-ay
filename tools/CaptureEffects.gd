extends SceneTree
# Renders effect close-ups (energy beam, wings, butterfly, fireflies) to artifacts/realism/fx-*.png.
# Usage: godot --path . --script res://tools/CaptureEffects.gd
func _frames(n):
	for i in n: await process_frame
func _shot(name):
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/realism/fx-%s.png" % name))
func _initialize(): call_deferred("_run")
func _run():
	var scene = load("res://Main.tscn").instantiate(); root.add_child(scene); current_scene = scene
	await _frames(60)
	scene.cam_yaw = PI * 0.7; scene.cam_distance = 6.0
	await _frames(30)
	scene._fire_kame()
	await _frames(14)
	await _shot("kame")
	await _frames(60)
	scene._toggle_fly()
	Input.action_press("move_forward")
	await _frames(50)
	scene.cam_yaw = PI * 1.15
	await _frames(20)
	await _shot("wings")
	Input.action_release("move_forward")
	var b = scene.butterflies[0]
	scene.free_cam = {"pos": b.node.global_position + Vector3(0.35, 0.25, 0.35), "look": b.node.global_position}
	for i in 6:
		await _frames(1)
		scene.free_cam = {"pos": b.node.global_position + Vector3(0.35, 0.25, 0.35), "look": b.node.global_position}
	await _shot("butterfly")
	scene._set_time(true)
	await _frames(90)
	var f = scene.fireflies[0]
	scene.free_cam = {"pos": Vector3(f.anchor[0] + 4, 1.6, f.anchor[1] + 4), "look": Vector3(f.anchor[0], 0.6, f.anchor[1])}
	await _frames(30)
	await _shot("fireflies")
	quit()

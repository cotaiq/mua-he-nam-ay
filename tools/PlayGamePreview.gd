extends SceneTree
## Normal interactive game, with a one-time HUD screenshot for review.
## Loads the normal save; does not simulate input or quit after capturing.
func _initialize() -> void:
	call_deferred("_launch")

func _launch() -> void:
	var game: Node = load("res://Main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	for i in 80:
		await process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://artifacts/hud_review")
	root.get_texture().get_image().save_png("res://artifacts/hud_review/game.png")
	print("HUD REVIEW ready: artifacts/hud_review/game.png")

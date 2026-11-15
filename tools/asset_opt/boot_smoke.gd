extends SceneTree
## W1.3 boot smoke: load Main.tscn headless, run some frames, print verdict, quit.
## Judge: look for "BOOT SMOKE OK" in the log (exit code alone is not a verdict).
func _initialize() -> void:
	call_deferred("_launch")

func _launch() -> void:
	var game: Node = load("res://Main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	for i in 120:
		await process_frame
	if game == null or not is_instance_valid(game):
		push_error("BOOT SMOKE FAIL: game node freed")
		quit(1)
		return
	print("BOOT SMOKE OK: Main.tscn alive after 120 frames")
	quit(0)

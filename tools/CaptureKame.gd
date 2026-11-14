extends SceneTree
var _main: Node
func _init() -> void:
	_main = load("res://Main.tscn").instantiate()
	root.add_child(_main)
	for i in range(150):
		await process_frame
	_main.heading_angle = 1.5708
	_main._fire_kame(110.0, 2.2)
	for i in range(20):
		await process_frame
	var img := root.get_viewport().get_texture().get_image()
	img.save_png("res://artifacts/kame_east.png")
	print("SHOT east, heading=", _main.heading_angle)
	quit(0)

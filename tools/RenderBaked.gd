extends SceneTree
# Renders the BAKED scene (no game scripts) from fixed viewpoints to
# artifacts/realism/baked-<view>.png, to compare with the game's own captures
# (tools/CaptureViews.gd). Run off-screen:
#   Godot_v4.7.2-stable_win64_console.exe --position -4000,-4000 --path .
#       --script res://tools/RenderBaked.gd -- [view[,view...]] [res://baked/Baked.tscn]

const VIEWS := {
	"aerial": [Vector3(-9.0, 120.0, 150.0), Vector3(-9.0, 4.0, -14.0)],
	"mtn_aerial": [Vector3(-60.0, 150.0, 60.0), Vector3(30.0, 30.0, -230.0)],
	"road": [Vector3(-4.0, 1.8, 20.0), Vector3(-6.0, 1.0, 4.0)],
	"waterfall": [Vector3(43.0, 22.0, -135.0), Vector3(43.0, 20.0, -175.0)],
}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var only := args[0].split(",") if args.size() > 0 else PackedStringArray(["aerial"])
	var path := args[1] if args.size() > 1 else "res://baked/Baked.tscn"
	var world: Node = load(path).instantiate()
	root.add_child(world)
	var cam := Camera3D.new()
	cam.fov = 54.0
	cam.far = 920.0 # the game camera
	root.add_child(cam)
	cam.current = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/realism"))
	for v in only:
		var pl: Array = VIEWS[v]
		cam.global_position = pl[0]
		cam.look_at(pl[1])
		# the game thins its ground haze with camera height every frame
		# (Realism.update_world, by day); the bake holds the ground-level values
		var aloft := clampf((cam.global_position.y - 25.0) / 60.0, 0.0, 1.0)
		for we in world.find_children("", "WorldEnvironment", true, false):
			var env: Environment = we.environment
			env.volumetric_fog_density = lerpf(0.0007, 0.0002, aloft)
			env.fog_aerial_perspective = lerpf(0.85, 0.5, aloft)
			env.fog_density = lerpf(0.00022, 0.00006, aloft)
		for i in 90:
			await process_frame
		await RenderingServer.frame_post_draw
		var img := root.get_texture().get_image()
		var out := ProjectSettings.globalize_path("res://artifacts/realism/baked-%s.png" % v)
		img.save_png(out)
		print("RENDERED ", out)
	quit(0)

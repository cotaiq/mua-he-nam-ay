extends SceneTree
# Contact sheet of every clip in a loose GLB: one row per clip, `n` frames across its
# length, front 3/4 view, the time under each frame.
#   godot --path D:/game --position -4000,-4000 --script res://tools/player3/ClipSheet.gd -- path=<glb> out=<png> [n=8] [only=a,b]

var opts := {}
const CELL := Vector2i(150, 210)


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		opts[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_run.call_deferred()


func _run() -> void:
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var path := ProjectSettings.globalize_path(str(opts.get("path", "res://artifacts/player3/player3_raw.glb")))
	if doc.append_from_file(path, st) != OK:
		print("SHEET cannot load ", path)
		quit(1)
		return
	var model: Node3D = doc.generate_scene(st)
	var ap: AnimationPlayer = model.find_children("", "AnimationPlayer", true, false)[0]
	var vp := SubViewport.new()
	vp.size = CELL * 2
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(vp)
	var root := Node3D.new()
	vp.add_child(root)
	root.add_child(model)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.2, 0.22, 0.26)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.62, 0.66)
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	root.add_child(sun)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(6, 6)
	floor.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.32, 0.34, 0.38)
	floor.material_override = fm
	root.add_child(floor)
	var cam := Camera3D.new()
	cam.fov = 40
	root.add_child(cam)
	var n := int(opts.get("n", "8"))
	var only: PackedStringArray = str(opts.get("only", "")).split(",", false)
	var names: Array = []
	for a in ap.get_animation_list():
		if only.is_empty() or str(a) in only:
			names.append(str(a))
	var sheet := Image.create(CELL.x * n + 260, CELL.y * names.size(), false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.1, 0.1, 0.12))
	var font_rows: Array = []
	for row in names.size():
		var anim: Animation = ap.get_animation(names[row])
		var length := anim.length
		ap.play(names[row])
		for i in n:
			var t := length * float(i) / float(maxi(n - 1, 1))
			ap.seek(t, true)
			ap.pause()
			# keep the body in frame: the camera follows the hips
			var skel: Skeleton3D = model.find_children("", "Skeleton3D", true, false)[0]
			var hips := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("Hips")).origin
			var focus := Vector3(hips.x, 0.65, hips.z)
			cam.position = focus + Vector3(1.6, 0.35, 2.6)
			cam.look_at(focus, Vector3.UP)
			await process_frame
			await process_frame
			var img := vp.get_texture().get_image()
			img.resize(CELL.x, CELL.y, Image.INTERPOLATE_BILINEAR)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, CELL), Vector2i(260 + i * CELL.x, row * CELL.y))
		font_rows.append([names[row], length])
		print("SHEET %s %.2f" % [names[row], length])
	var out := ProjectSettings.globalize_path(str(opts.get("out", "res://artifacts/player3/sheet.png")))
	sheet.save_png(out)
	var f := FileAccess.open(out.get_basename() + ".txt", FileAccess.WRITE)
	f.store_string(JSON.stringify(font_rows))
	print("SHEET wrote ", out)
	quit()

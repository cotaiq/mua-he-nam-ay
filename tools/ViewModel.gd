extends SceneTree
# Turnaround of a loose GLB (no project import needed):
#   godot --path D:/game --position -4000,-4000 --script res://tools/ViewModel.gd -- path=<glb> out=<png prefix> [height=1.3] [face]
# Writes <prefix>_sheet.png (front, 3/4, side, back) and with `face` a head close-up.

var opts := {}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		opts[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_run.call_deferred()


func _run() -> void:
	var path := str(opts.get("path", "res://artifacts/boy_v3/trellis2/boy.glb"))
	var out := str(opts.get("out", "res://artifacts/boy_v3/view"))
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), st) != OK:
		print("VIEW cannot load ", path)
		quit(1)
		return
	var model: Node3D = doc.generate_scene(st)
	if opts.has("figure"):
		var skel: Skeleton3D = model.find_children("", "Skeleton3D", true, false)[0]
		for mi in skel.get_children():
			if mi is MeshInstance3D:
				mi.free()
		load("res://game/PlayerFigure.gd").build(skel)
	if opts.has("clip"):
		# play one of the file's own clips (animals): the first whose name contains it
		for apn in model.find_children("", "AnimationPlayer", true, false):
			var ap := apn as AnimationPlayer
			for a in ap.get_animation_list():
				if str(a).contains(str(opts.clip)):
					ap.play(a)
					ap.seek(float(opts.get("t", "0.3")), true)
					ap.pause()
					print("VIEW clip ", a)
					break
	if opts.has("pose"):
		var skel: Skeleton3D = model.find_children("", "Skeleton3D", true, false)[0]
		if true:
			var ap := AnimationPlayer.new()
			model.add_child(ap)
			skel.get_parent().name = "Armature"
			skel.name = "Skeleton3D"
			ap.root_node = NodePath("..")
			var rc = load("res://RealismCharacters.gd").new(null)
			ap.add_animation_library("", rc._library(false, skel, "AI"))
			ap.play(str(opts.pose))
			ap.seek(float(opts.get("t", "0.3")), true)
			ap.pause()
	var vp := SubViewport.new()
	vp.size = Vector2i(560, 900)
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	get_root().add_child(vp)
	var root := Node3D.new()
	vp.add_child(root)
	root.add_child(model)
	# fit: feet on 0, height `height`, centred
	var aabb := _aabb(model)
	var h := float(opts.get("height", "1.3"))
	var s := h / maxf(aabb.size.y, 0.001)
	model.scale = Vector3.ONE * s
	model.position = -Vector3(aabb.get_center().x, aabb.position.y, aabb.get_center().z) * s
	print("VIEW aabb ", aabb, " scale ", s)
	if opts.has("vcol"):
		var vm := StandardMaterial3D.new()
		vm.vertex_color_use_as_albedo = true
		vm.vertex_color_is_srgb = true
		vm.roughness = 0.7
		for mi in model.find_children("", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_override = vm
	if opts.has("flat"):
		var flat := StandardMaterial3D.new()
		flat.albedo_color = Color(0.8, 0.62, 0.5)
		for mi in model.find_children("", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_override = flat

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.78, 0.82, 0.86)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.85, 0.88, 0.95)
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	sun.light_energy = 1.6
	sun.shadow_enabled = true
	root.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, 200, 0)
	fill.light_energy = 0.4
	root.add_child(fill)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(6, 6)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.72, 0.66, 0.55)
	floor_mi.material_override = fm
	root.add_child(floor_mi)

	var cam := Camera3D.new()
	cam.fov = 30
	root.add_child(cam)
	var shots: Array = []
	for yaw in [0.0, 35.0, 90.0, 180.0]:
		var d := Vector3(sin(deg_to_rad(yaw)), 0.0, cos(deg_to_rad(yaw)))
		var reach := maxf(h, maxf(aabb.size.x, aabb.size.z) * s * 0.75)
		shots.append([d * reach * 2.05 + Vector3(0, h * 0.52, 0), Vector3(0, h * 0.5, 0)])
	if opts.has("face"):
		shots.append([Vector3(0, h * 0.86, 0.75), Vector3(0, h * 0.86, 0)])
		shots.append([Vector3(0.55, h * 0.86, 0.5), Vector3(0, h * 0.86, 0)])
	if opts.has("views"):
		# separate square shots for image-to-3d: white background, long lens, no floor
		e.background_color = Color(1, 1, 1)
		e.ambient_light_energy = 0.9
		floor_mi.visible = false
		sun.light_energy = 1.1
		sun.shadow_enabled = false
		vp.size = Vector2i(1024, 1024)
		cam.fov = 12.0
		var names := {"front": 0.0, "right": 90.0, "back": 180.0, "left": 270.0, "q": 55.0}
		for n in names:
			var a := deg_to_rad(float(names[n]))
			var d := Vector3(sin(a), 0.0, cos(a))
			var ext := maxf(h, maxf(aabb.size.x, aabb.size.z) * s)
			cam.position = d * ext * 6.2 + Vector3(0, h * 0.5, 0)
			cam.look_at(Vector3(0, h * 0.5, 0))
			for i in 12:
				await process_frame
			var vi := vp.get_texture().get_image()
			vi.convert(Image.FORMAT_RGB8)
			vi.save_png(ProjectSettings.globalize_path(out + "_" + n + ".png"))
		print("VIEW views saved")
		quit(0)
		return
	var imgs: Array[Image] = []
	for sh in shots:
		cam.position = sh[0]
		cam.look_at(sh[1])
		for i in 12:
			await process_frame
		var im := vp.get_texture().get_image()
		im.convert(Image.FORMAT_RGB8)
		imgs.append(im)
	var w := imgs[0].get_width()
	var ht := imgs[0].get_height()
	var sheet := Image.create(w * imgs.size(), ht, false, Image.FORMAT_RGB8)
	for i in imgs.size():
		sheet.blit_rect(imgs[i], Rect2i(0, 0, w, ht), Vector2i(w * i, 0))
	var p := ProjectSettings.globalize_path(out + "_sheet.png")
	sheet.save_png(p)
	print("VIEW saved ", p)
	quit(0)


func _aabb(n: Node) -> AABB:
	var box := AABB()
	var first := true
	for mi in n.find_children("", "MeshInstance3D", true, false):
		var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box

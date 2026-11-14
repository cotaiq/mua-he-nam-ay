extends SceneTree
# Outer World Task 4 self-check: renders the flora library to GPU images in
# D:/game/artifacts/world/:
#   flora_sheet.png        every tree species (rows) x variant (cols), 3/4 view
#   flora_sheet_small.png  shrubs, rocks, tall plants
#   flora_lineup.png       variant 0 of every tree side by side at eye level
#   flora_coconut.png, flora_areca.png, flora_banana.png   eye-level close-ups
#   flora_impostors.png    the baked far-LOD cross billboards of every tree
# Usage (off-screen, a GPU is required):
#   Godot_v4.7.2-stable_win64_console.exe --position -4000,-4000 --path .
#       --script res://tools/RenderFloraSheet.gd

const FloraMeshesScript = preload("res://game/world/FloraMeshes.gd")
const ImpostorsScript = preload("res://game/world/Impostors.gd")

const TREE_PX := 320
const SMALL_PX := 220
const COLS := 5

var vp: SubViewport
var holder: Node3D
var cam: Camera3D
var ground: MeshInstance3D


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _out(name: String) -> String:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/world"))
	return ProjectSettings.globalize_path("res://artifacts/world/" + name)


func _make_stage() -> void:
	vp = SubViewport.new()
	vp.size = Vector2i(TREE_PX, TREE_PX)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	root.add_child(vp)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.36, 0.55, 0.82)
	sm.sky_horizon_color = Color(0.72, 0.8, 0.88)
	sm.ground_horizon_color = Color(0.6, 0.62, 0.58)
	sm.ground_bottom_color = Color(0.3, 0.32, 0.26)
	sky.sky_material = sm
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	we.environment = env
	vp.add_child(we)
	holder = Node3D.new()
	vp.add_child(holder)
	cam = Camera3D.new()
	vp.add_child(cam)
	var light := DirectionalLight3D.new()
	light.light_energy = 1.6
	light.light_color = Color(1.0, 0.96, 0.9)
	light.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(35.0), 0.0)
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 120.0
	vp.add_child(light)
	ground = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(400, 400)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.36, 0.4, 0.26)
	gm.roughness = 1.0
	ground.material_override = gm
	vp.add_child(ground)


func _clear() -> void:
	for c in holder.get_children():
		c.free()


func _add(e: Dictionary, at: Vector3, lod: String = "lod0") -> void:
	var mesh: Mesh = e.get(lod)
	if mesh == null:
		return
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat: Material = e.get("mat0")
	if mat != null:
		mi.material_override = mat
	mi.position = at
	holder.add_child(mi)


func _shot(size: Vector2i) -> Image:
	vp.size = size
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await _frames(3)
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	if img == null:
		return Image.create(size.x, size.y, false, Image.FORMAT_RGBA8)
	img = img.duplicate()
	img.convert(Image.FORMAT_RGBA8)
	return img


func _frame_mesh(mesh: Mesh, persp: bool) -> void:
	var aabb: AABB = mesh.get_aabb()
	var centre: Vector3 = aabb.get_center()
	var half: float = maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z)) * 0.6 + 0.4
	if persp:
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.fov = 40.0
		cam.position = centre + Vector3(half * 1.9, half * 0.35, half * 1.9)
	else:
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.size = half * 2.0
		cam.position = centre + Vector3(half * 1.6, half * 0.45, half * 1.6)
	cam.look_at(centre, Vector3.UP)


func _sheet(lib: Dictionary, kinds: Array, px: int, cols: int, name: String) -> void:
	var cells: Array = []
	var per_row: Array = []
	for kind in kinds:
		var variants: Array = lib.get(kind, [])
		per_row.append(variants.size())
		for v in variants.size():
			var e: Dictionary = variants[v]
			_clear()
			_add(e, Vector3.ZERO)
			_frame_mesh(e.lod0, true)
			cells.append(await _shot(Vector2i(px, px)))
	var rows := 0
	for c: int in per_row:
		rows += int(ceil(float(c) / cols))
	var sheet := Image.create(px * cols, px * rows, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.12, 0.13, 0.11, 1.0))
	var i := 0
	var row := 0
	for c: int in per_row:
		for v in c:
			var img: Image = cells[i]
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i((v % cols) * px, (row + v / cols) * px))
			i += 1
		row += int(ceil(float(c) / cols))
	sheet.save_png(_out(name))
	print("RENDERED ", _out(name))


func _closeup(e: Dictionary, name: String, eye_dist: float, look_h: float) -> void:
	_clear()
	_add(e, Vector3.ZERO)
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 55.0
	cam.position = Vector3(eye_dist * 0.8, 1.6, eye_dist * 0.6)
	cam.look_at(Vector3(0, look_h, 0), Vector3.UP)
	cam.fov = 62.0
	var img: Image = await _shot(Vector2i(1280, 800))
	img.save_png(_out(name))
	print("RENDERED ", _out(name))


func _lineup(lib: Dictionary) -> void:
	_clear()
	var x := 0.0
	var kinds := [3, 0, 1, 2, 9, 10, 4, 5, 6, 7, 8]
	var spacing := [9.0, 7.0, 6.0, 6.0, 9.0, 9.0, 13.0, 16.0, 11.0, 10.0, 8.0]
	for k in kinds.size():
		var variants: Array = lib.get(kinds[k], [])
		if variants.is_empty():
			continue
		x += spacing[k] * 0.5
		_add(variants[0], Vector3(x, 0, 0))
		x += spacing[k] * 0.5
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 50.0
	cam.position = Vector3(x * 0.5, 1.7, x * 0.62)
	cam.look_at(Vector3(x * 0.5, 9.0, 0), Vector3.UP)
	var img: Image = await _shot(Vector2i(2048, 900))
	img.save_png(_out("flora_lineup.png"))
	print("RENDERED ", _out("flora_lineup.png"))


func _impostor_sheet(lib: Dictionary, scene: Node) -> void:
	var imp := ImpostorsScript.new().setup(scene)
	for kind in range(0, 11):
		var arr: Array = lib.get(kind, [])
		for v in arr.size():
			imp.queue((arr[v] as Dictionary).lod0, "%d_%d" % [kind, v])
	var guard := 0
	while not imp.step() and guard < 2000:
		await process_frame
		guard += 1
	_clear()
	var x := 0.0
	for kind in range(0, 11):
		var cross: Mesh = imp.cross_for("%d_0" % kind)
		var e: Dictionary = (lib.get(kind, []) as Array)[0]
		if cross != null:
			var mi := MeshInstance3D.new()
			mi.mesh = cross
			mi.position = Vector3(x, 0, 0)
			holder.add_child(mi)
		# the real mesh right behind for a size/framing comparison
		_add(e, Vector3(x, 0, -40.0))
		x += 12.0
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 34.0
	cam.position = Vector3(x * 0.5 - 6.0, 14.0, 60.0)
	cam.look_at(Vector3(x * 0.5 - 6.0, 12.0, 0), Vector3.UP)
	var img: Image = await _shot(Vector2i(2400, 640))
	img.save_png(_out("flora_impostors.png"))
	print("RENDERED ", _out("flora_impostors.png"), " failed=", imp.failed)


func _run() -> void:
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(30)
	var fm = FloraMeshesScript.new().setup(scene, scene.mountains)
	var t0 := Time.get_ticks_msec()
	var lib: Dictionary = fm.library()
	print("library ms ", Time.get_ticks_msec() - t0)
	for kind in lib.keys():
		var arr: Array = lib[kind]
		var line := "tris kind %d:" % kind
		for e: Dictionary in arr:
			line += " %d/%d" % [_tris(e.lod0), _tris(e.lod1)]
		print(line)
	_make_stage()
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
	if only == "" or only == "sheet":
		await _sheet(lib, range(0, 11), TREE_PX, COLS, "flora_sheet.png")
	if only == "" or only == "small":
		await _sheet(lib, [20, 21, 22, 30, 31, 32, 33, 40, 41, 42, 43, 44], SMALL_PX, COLS, "flora_sheet_small.png")
	if only == "" or only == "close":
		await _closeup((lib[9] as Array)[1], "flora_coconut.png", 17.0, 7.5)
		await _closeup((lib[2] as Array)[1], "flora_areca.png", 13.0, 6.0)
		await _closeup((lib[1] as Array)[1], "flora_banana.png", 6.5, 2.0)
	if only == "" or only == "lineup":
		await _lineup(lib)
	if only == "" or only == "imp":
		await _impostor_sheet(lib, scene)
	quit()


func _tris(m: Mesh) -> int:
	if m == null:
		return 0
	var t := 0
	for s in m.get_surface_count():
		var a := m.surface_get_arrays(s)
		var ix: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		t += ix.size() / 3
	return t

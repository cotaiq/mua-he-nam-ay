extends RefCounted
class_name Impostors
# Outer World Task 4: the far LOD for every tree species/variant, a
# cross-quad billboard (2 quads at 90 degrees) textured from one shared
# atlas of offscreen orthographic renders.
#
# Asynchronous (fix round 1): queue() every mesh, then call step() once per
# frame. Each step reads back the SubViewports rendered last frame and sets
# up the next meshes, SLOTS at a time, so there is never a force_draw()
# stall. When the queue drains the atlas texture is built once and done
# becomes true; cross_for(key) returns null until then (callers fall back to
# the lowest mesh LOD) and forever when there is no GPU (--headless) or a
# read-back fails: that key simply has no impostor.
#
# Framing: a square of side S centred on the vertical axis at the mesh's
# AABB centre height, S = max(height, 2 * farthest horizontal extent). The
# cross quads use exactly that square, so tall palms and leaning trunks
# keep their proportions.

const CELL_PX := 128
const ATLAS_COLS := 8
const SLOTS := 4

var game # SceneRebuilder (a Node in the tree: the SubViewports hang off it)
var done := false
var failed := false
var _queue: Array = [] # [key, mesh]
var _slots: Array = [] # {vp: SubViewport, cam: Camera3D, holder: Node3D, key: String, frame: Rect2, wait: int, tries: int, mesh: Mesh}
var _images: Dictionary = {} # key -> Image
var _frames: Dictionary = {} # key -> Rect2(x = centre height, y = side)
var _cross: Dictionary = {} # key -> ArrayMesh
var _material: StandardMaterial3D
var _started := false


func setup(g) -> Impostors:
	game = g
	return self


func queue(mesh: Mesh, key: String) -> void:
	if mesh != null and not done:
		_queue.append([key, mesh])


func cross_for(key: String) -> Mesh:
	return _cross.get(key, null)


func material() -> Material:
	return _material


func _headless() -> bool:
	return DisplayServer.get_name() == "headless" or RenderingServer.get_video_adapter_name() == ""


func _start() -> void:
	_started = true
	if game == null or not is_instance_valid(game) or not (game as Node).is_inside_tree() or _headless():
		failed = true
		done = true
		_queue.clear()
		return
	for s in SLOTS:
		var vp := SubViewport.new()
		vp.size = Vector2i(CELL_PX, CELL_PX)
		vp.transparent_bg = true
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		vp.own_world_3d = true
		vp.msaa_3d = Viewport.MSAA_4X
		var env := WorldEnvironment.new()
		var e := Environment.new()
		e.background_mode = Environment.BG_CLEAR_COLOR
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color(0.62, 0.68, 0.75)
		e.ambient_light_energy = 0.75
		env.environment = e
		vp.add_child(env)
		var holder := Node3D.new()
		vp.add_child(holder)
		var cam := Camera3D.new()
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL
		cam.far = 400.0
		vp.add_child(cam)
		var light := DirectionalLight3D.new()
		light.light_energy = 1.1
		light.rotation = Vector3(-0.9, 0.5, 0.0)
		vp.add_child(light)
		(game as Node).add_child(vp)
		_slots.append({"vp": vp, "cam": cam, "holder": holder, "key": "", "wait": 0, "tries": 0, "mesh": null})


# One frame of work. True once everything is baked (or skipped).
func step() -> bool:
	if done:
		return true
	if not _started:
		_start()
		if done:
			return true
	for slot: Dictionary in _slots:
		var key: String = slot.key
		if key != "":
			slot.wait = int(slot.wait) + 1
			if int(slot.wait) < 2:
				continue
			var vp: SubViewport = slot.vp
			var tex := vp.get_texture()
			var img: Image = tex.get_image() if tex != null else null
			if img != null and not img.is_empty():
				img = img.duplicate()
				if img.get_format() != Image.FORMAT_RGBA8:
					img.convert(Image.FORMAT_RGBA8)
				if img.get_size() != Vector2i(CELL_PX, CELL_PX):
					img.resize(CELL_PX, CELL_PX)
				_images[key] = img
			elif int(slot.tries) < 3:
				slot.tries = int(slot.tries) + 1
				slot.wait = 0
				vp.render_target_update_mode = SubViewport.UPDATE_ONCE
				continue
			for c in (slot.holder as Node3D).get_children():
				c.queue_free()
			slot.key = ""
		if _queue.is_empty():
			continue
		var job: Array = _queue.pop_front()
		_setup_slot(slot, String(job[0]), job[1])
	var busy := false
	for slot: Dictionary in _slots:
		if String(slot.key) != "":
			busy = true
	if not busy and _queue.is_empty():
		_finish()
		return true
	return false


func _setup_slot(slot: Dictionary, key: String, mesh: Mesh) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	(slot.holder as Node3D).add_child(mi)
	var aabb := mesh.get_aabb()
	var ext := 0.0
	for c in 8:
		var p := aabb.get_endpoint(c)
		ext = maxf(ext, maxf(absf(p.x), absf(p.z)))
	var side := maxf(aabb.size.y, ext * 2.0) * 1.04 + 0.2
	var cy := aabb.get_center().y
	_frames[key] = Rect2(cy, side, 0.0, 0.0)
	var cam: Camera3D = slot.cam
	cam.size = side
	cam.position = Vector3(0.0, cy, side * 2.0 + 20.0)
	cam.look_at(Vector3(0.0, cy, 0.0), Vector3.UP)
	slot.key = key
	slot.wait = 0
	slot.tries = 0
	(slot.vp as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE


func _finish() -> void:
	done = true
	for slot: Dictionary in _slots:
		var vp: SubViewport = slot.vp
		if is_instance_valid(vp):
			vp.queue_free()
	_slots.clear()
	if _images.is_empty():
		failed = true
		return
	var keys: Array = _images.keys()
	var rows := int(ceil(float(keys.size()) / ATLAS_COLS))
	var atlas := Image.create(CELL_PX * ATLAS_COLS, CELL_PX * rows, true, Image.FORMAT_RGBA8)
	var rects: Dictionary = {}
	for i in keys.size():
		var col := i % ATLAS_COLS
		var row := i / ATLAS_COLS
		var img: Image = _images[keys[i]]
		atlas.blit_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(col * CELL_PX, row * CELL_PX))
		# half-texel inset so mipmaps/filtering don't bleed from neighbours
		var inset := Vector2(1.0 / atlas.get_width(), 1.0 / atlas.get_height())
		var uv0 := Vector2(float(col * CELL_PX) / atlas.get_width(), float(row * CELL_PX) / atlas.get_height()) + inset
		var uv1 := Vector2(float((col + 1) * CELL_PX) / atlas.get_width(), float((row + 1) * CELL_PX) / atlas.get_height()) - inset
		rects[keys[i]] = Rect2(uv0, uv1 - uv0)
	atlas.generate_mipmaps()
	_material = StandardMaterial3D.new()
	_material.albedo_texture = ImageTexture.create_from_image(atlas)
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	_material.alpha_scissor_threshold = 0.4
	_material.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT
	_material.roughness = 0.9
	_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for key in keys:
		var fr: Rect2 = _frames[key]
		_cross[key] = _cross_mesh(fr.position.x, fr.position.y, rects[key])
	_images.clear()


func _cross_mesh(cy: float, side: float, uv: Rect2) -> ArrayMesh:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var y0 := cy - side * 0.5
	var y1 := cy + side * 0.5
	var axes: Array[Vector3] = [Vector3(1, 0, 0), Vector3(0, 0, 1)]
	for ax: Vector3 in axes:
		var base := pos.size()
		var h := ax * side * 0.5
		pos.append(-h + Vector3(0, y0, 0))
		pos.append(h + Vector3(0, y0, 0))
		pos.append(h + Vector3(0, y1, 0))
		pos.append(-h + Vector3(0, y1, 0))
		# normals bent up: the billboard lights like a crown, not a wall
		var n := (ax.cross(Vector3.UP) * 0.35 + Vector3.UP).normalized()
		for i in 4:
			nrm.append(n)
		uvs.append(Vector2(uv.position.x, uv.end.y))
		uvs.append(Vector2(uv.end.x, uv.end.y))
		uvs.append(Vector2(uv.end.x, uv.position.y))
		uvs.append(Vector2(uv.position.x, uv.position.y))
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _material)
	return mesh


func free_viewports() -> void:
	for slot: Dictionary in _slots:
		var vp: SubViewport = slot.vp
		if is_instance_valid(vp):
			vp.queue_free()
	_slots.clear()

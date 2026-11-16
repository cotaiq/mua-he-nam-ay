extends Node3D
# Streams 3D grass clumps around the camera on lawn areas recorded in
# assets/textures/grass_mask.png (baked by tools/BakeGrassMask.gd). Chunks are
# built a few per frame and freed once they fall out of range.

const CHUNK := 12.0
const SPACING := 0.3
const BUILD_RADIUS := 56.0
const FREE_RADIUS := 72.0
# Chunks are built a few rows at a time inside a per-frame time budget (a whole
# chunk is ~1500 clumps, each a mask test and a ground-height probe: built in
# one go it cost 20-30 ms, and two of them per frame made the walk stutter).
# A missing chunk close by gets a bigger budget so the grass round the child
# is never late; the far ring fills in quietly.
const BUDGET_US := 2200
const NEAR_BUDGET_US := 5000
const NEAR_MISSING := 24.0
const FoliageCards = preload("res://game/FoliageCards.gd")

var game: Node
var mask: Image
var mask_min := Vector2.ZERO
var mask_size := 320.0
var mask_res := 2048
var clump_mesh: ArrayMesh
var material: ShaderMaterial
var chunks := {}
var density := 1.0
var exclusions: Array = [] # world XZ Rect2s kept bare (e.g. Nhà em's floors/yard)
var road_filter: Callable = Callable() # (x, z) -> true on a paved road (game/world/Transit.gd): no grass there
var _job := {} # the chunk being built: key, row, steps, spacing, seed, buf, n


func setup(owner: Node) -> void:
	game = owner
	name = "Realism grass"
	var meta = JSON.parse_string(FileAccess.get_file_as_string("res://assets/textures/grass_mask.json"))
	var tex: Texture2D = load("res://assets/textures/grass_mask.png")
	if tex == null or meta == null:
		push_warning("Grass mask missing: run tools/BakeGrassMask.gd")
		return
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	_adopt_mask(meta, img)
	clump_mesh = _build_clump()
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/realism_grass.gdshader")
	material.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))


# Takes the covered rect (min, size) from the JSON and the pixel grid from
# the image that actually loaded. grass_mask.json's `res` describes the png
# on disk, but a stale .import remap can hand the game an older, smaller
# .ctex of the same texture: a re-bake at 2048 while the remap still pointed
# at the old 1024 .ctex made every pixel test pass the meta's bounds check
# and then read get_pixel() out of the image — one engine error per clump
# until the VerifyGame run died (2026-11-16). The rect is the meta's, the
# grid is the image's own, whatever the meta says; a disagreement means the
# bake/import pair is stale and gets said out loud instead of crashing.
func _adopt_mask(meta: Dictionary, img: Image) -> void:
	mask = img
	mask_min = Vector2(meta.min[0], meta.min[1])
	mask_size = float(meta.size)
	mask_res = img.get_height()
	if int(meta.res) != mask_res or img.get_width() != img.get_height():
		push_warning("Grass mask image is %dx%d but grass_mask.json says res=%d — re-run tools/BakeGrassMask.gd and re-import the texture" % [img.get_width(), img.get_height(), int(meta.res)])


func _build_clump() -> ArrayMesh:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var col := PackedColorArray()
	var idx := PackedInt32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 91
	for b in 12:
		var a := rng.randf() * TAU
		var r := rng.randf() * 0.1
		var root := Vector3(cos(a) * r, 0.0, sin(a) * r)
		var height := rng.randf_range(0.1, 0.3)
		var width := rng.randf_range(0.012, 0.024)
		var lean_dir := Vector3(cos(a + rng.randf_range(-0.6, 0.6)), 0.0, sin(a + rng.randf_range(-0.6, 0.6)))
		var lean := rng.randf_range(0.05, 0.2)
		var face := rng.randf() * TAU
		var side := Vector3(cos(face), 0.0, sin(face))
		var tint := rng.randf()
		var stiff := rng.randf()
		var base := pos.size()
		var segs := 3
		for s in segs + 1:
			var t := float(s) / float(segs)
			var centre := root + Vector3(0.0, t * height, 0.0) + lean_dir * lean * t * t
			var w := width * (1.0 - t * 0.92)
			var n := side.cross(Vector3.UP + lean_dir * lean).normalized()
			for k in [-1.0, 1.0]:
				pos.append(centre + side * w * k)
				nrm.append(n)
				col.append(Color(t, tint, stiff))
		for s in segs:
			var i := base + s * 2
			idx.append_array([i, i + 1, i + 2, i + 1, i + 3, i + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _is_grass(x: float, z: float) -> bool:
	# the mountains have their own grass cover (RealismMountains masks)
	if game.mountains != null and game.mountains.in_zone(x, z) and game.mountains.height(x, z) > 0.15:
		return game.mountains.grass_at(x, z) and not (road_filter.is_valid() and road_filter.call(x, z))
	# the cheap mask test first: the road filter only runs where there would be grass
	var px := int((x - mask_min.x) / mask_size * mask_res)
	var py := int((z - mask_min.y) / mask_size * mask_res)
	if px < 0 or py < 0 or px >= mask_res or py >= mask_res:
		return false
	if mask.get_pixel(px, py).r <= 0.5:
		return false
	for r in exclusions:
		if (r as Rect2).has_point(Vector2(x, z)):
			return false
	if road_filter.is_valid() and road_filter.call(x, z):
		return false
	return true


func set_density(value: float) -> void:
	density = value
	for key in chunks:
		chunks[key].queue_free()
	chunks.clear()
	_job = {}
	visible = value > 0.0


# A whole chunk at once (tests, tools); update() builds them row by row.
func _build_chunk(key: Vector2i) -> Node3D:
	var job := _start_job(key)
	while not _step_job(job, INF):
		pass
	return _finish_job(job)


func _start_job(key: Vector2i) -> Dictionary:
	var spacing := SPACING / sqrt(maxf(density, 0.1))
	return {"key": key, "row": 0, "steps": int(CHUNK / spacing), "spacing": spacing,
		"seed": float(key.x * 73856 + key.y * 19349), "buf": PackedFloat32Array(), "n": 0}


# Builds rows of the chunk until `until_us` (Time.get_ticks_usec) has passed;
# true once every row is done. Same placement as before, row for row.
func _step_job(job: Dictionary, until_us: float) -> bool:
	var key: Vector2i = job.key
	var ox := float(key.x) * CHUNK
	var oz := float(key.y) * CHUNK
	var spacing: float = job.spacing
	var steps: int = job.steps
	var seed: float = job.seed
	var buf: PackedFloat32Array = job.buf
	while int(job.row) < steps:
		var iz: int = job.row
		for ix in steps:
			var jx: float = FoliageCards.hash2(float(ix) + seed, float(iz))
			var jz: float = FoliageCards.hash2(float(iz) - seed, float(ix) + 3.1)
			var x := ox + (float(ix) + jx) * spacing
			var z := oz + (float(iz) + jz) * spacing
			if not _is_grass(x, z):
				continue
			var y: float = game._ground_height(x, z)
			var s := lerpf(0.7, 1.35, FoliageCards.hash2(x, z))
			var b := Basis(Vector3.UP, jx * TAU).scaled(Vector3(s, s * lerpf(0.8, 1.2, jz), s))
			# MultiMesh TRANSFORM_3D buffer layout: the basis rows, each with its origin component
			buf.append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, x, b.x.y, b.y.y, b.z.y, y - 0.02, b.x.z, b.y.z, b.z.z, z]))
			job.n = int(job.n) + 1
		job.row = iz + 1
		if float(Time.get_ticks_usec()) >= until_us:
			break
	job.buf = buf
	return int(job.row) >= steps


func _finish_job(job: Dictionary) -> Node3D:
	var key: Vector2i = job.key
	var holder := MultiMeshInstance3D.new()
	holder.name = "Grass %d,%d" % [key.x, key.y]
	if int(job.n) == 0:
		return holder
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = clump_mesh
	mm.instance_count = int(job.n)
	mm.buffer = job.buf
	holder.multimesh = mm
	holder.material_override = material
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	holder.visibility_range_end = BUILD_RADIUS
	return holder


func update(camera_pos: Vector3, player_pos: Vector3) -> void:
	if mask == null or density <= 0.0:
		return
	material.set_shader_parameter("player_pos", player_pos)
	var centre := Vector2i(floori(camera_pos.x / CHUNK), floori(camera_pos.z / CHUNK))
	var reach := int(ceil(BUILD_RADIUS / CHUNK))
	var best: Array = []
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			var key := centre + Vector2i(dx, dz)
			if chunks.has(key):
				continue
			var c := Vector2((float(key.x) + 0.5) * CHUNK, (float(key.y) + 0.5) * CHUNK)
			var d := c.distance_to(Vector2(camera_pos.x, camera_pos.z))
			if d < BUILD_RADIUS:
				best.append([d, key])
	best.sort_custom(func(a, b): return a[0] < b[0])
	var cam2 := Vector2(camera_pos.x, camera_pos.z)
	# a job whose chunk has drifted out of range is dropped
	if not _job.is_empty():
		var jk: Vector2i = _job.key
		if Vector2((float(jk.x) + 0.5) * CHUNK, (float(jk.y) + 0.5) * CHUNK).distance_to(cam2) > BUILD_RADIUS + CHUNK:
			_job = {}
	if not best.is_empty() or not _job.is_empty():
		var urgent: bool = not best.is_empty() and float(best[0][0]) < NEAR_MISSING
		var until := float(Time.get_ticks_usec() + (NEAR_BUDGET_US if urgent else BUDGET_US))
		var i := 0
		while float(Time.get_ticks_usec()) < until:
			if _job.is_empty():
				# the nearest missing chunk next (one queued by this frame's list)
				while i < best.size() and chunks.has(best[i][1]):
					i += 1
				if i >= best.size():
					break
				_job = _start_job(best[i][1])
				i += 1
			if _step_job(_job, until):
				var node := _finish_job(_job)
				add_child(node)
				chunks[_job.key] = node
				_job = {}
	for key in chunks.keys():
		var c := Vector2((float(key.x) + 0.5) * CHUNK, (float(key.y) + 0.5) * CHUNK)
		if c.distance_to(Vector2(camera_pos.x, camera_pos.z)) > FREE_RADIUS:
			chunks[key].queue_free()
			chunks.erase(key)

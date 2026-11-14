extends RefCounted
# One background build job for WorldStreamer (runs on WorkerThreadPool).
#
# Never touches the scene tree, and creates no RenderingServer/PhysicsServer
# resources (a mesh created off the main thread races the main thread's own
# RID allocations: seen as "Attempting to use an uninitialized RID"). It reads
# the cell (WorldTerrain.load_cell) and builds the ground mesh arrays, the
# HeightMapShape3D samples and the mask Images; the main thread turns them
# into ArrayMesh / ImageTexture / HeightMapShape3D when it attaches the cell.
#
#   ring 0 (near): 4 x 4 sub-chunks of 64 m, each at 1 m and at 2 m (two LODs
#     switched by visibility range), skirts on every sub-chunk rim, plus the
#     257 x 257 collider samples (core samples dropped out of the way).
#   ring 1 (mid): one 65 x 65 mesh at 4 m, skirts, no collider.
#   ring 2 (far): every cell's 17 x 17 overview mesh (16 m), built once.
#
# Mesh contract (Task 3's shader): vertex positions carry the heights,
# normals are computed here, UV = (x - origin.x) / 256, (z - origin.z) / 256.
# Skirt vertices keep their rim UV and hang `drop` m lower. Quads (and skirt
# segments) whose centre lies inside the core zone are left out.

const WorldTerrainScript = preload("res://game/world/WorldTerrain.gd")
const CHUNK := 64
const NEAR_STEPS := [1, 2]

# Fallback vertex colours (sRGB) when the terrain shader isn't there yet.
const PALETTE8 := [Color(0.2, 0.31, 0.12), Color(0.47, 0.37, 0.25), Color(0.52, 0.50, 0.46), Color(0.86, 0.79, 0.60), Color(0.0, 0.0, 0.0), Color(0.36, 0.30, 0.21), Color(0.23, 0.23, 0.24), Color(0.58, 0.47, 0.32)]
const PALETTE4 := [Color(0.2, 0.31, 0.12), Color(0.52, 0.50, 0.46), Color(0.86, 0.79, 0.60), Color(0.30, 0.29, 0.28)]
const GROUND := Color(0.45, 0.42, 0.33) # no mask weight at all

var terrain # WorldTerrain (read-only from here)
var key := Vector2i.ZERO
var ring := 0
var colors := false # bake mask colours into the vertices (no terrain shader)

# results
var data: Dictionary = {}
var meshes: Array = [] # [{arrays: Array (Mesh.ARRAY_MAX), pos: Vector3, lod: int}] lod -1 = single
var collider := PackedFloat32Array()
var collider_pos := Vector3.ZERO
var mask_a: Image # RGBA8, channels 0-3 (mipmapped)
var mask_b: Image # RGBA8, channels 4-7
var shore_img: Image # R8
var far: Array = [] # ring 2: [[Vector2i, arrays]]
var usec := 0


func setup(t, k: Vector2i, r: int, bake_colors: bool) -> void:
	terrain = t
	key = k
	ring = r
	colors = bake_colors


func run() -> void:
	var t0 := Time.get_ticks_usec()
	if ring == 2:
		_run_far()
	else:
		_run_cell()
	usec = Time.get_ticks_usec() - t0


func _run_cell() -> void:
	data = terrain.load_cell(key)
	if data.is_empty():
		return
	var hs: PackedFloat32Array = data.heights
	var mask: PackedByteArray = data.mask
	var gn: int = data.n
	var cell_m := float(gn - 1)
	var o: Vector2 = terrain.cell_origin(key)
	var core: Rect2 = terrain.core_local(key)
	var col_mask := mask if colors else PackedByteArray()
	if ring == 0:
		collider = hs.duplicate()
		if core.size.x > 0.0:
			for j in gn:
				if float(j) <= core.position.y or float(j) >= core.end.y:
					continue
				for i in gn:
					if float(i) > core.position.x and float(i) < core.end.x:
						collider[j * gn + i] = WorldTerrainScript.CORE_HOLE
		collider_pos = Vector3(o.x + cell_m * 0.5, 0.0, o.y + cell_m * 0.5)
		var per := (gn - 1) / CHUNK
		for cz in per:
			for cx in per:
				for l in NEAR_STEPS.size():
					var step: int = NEAR_STEPS[l]
					var mesh := grid_arrays(hs, gn, cx * CHUNK, cz * CHUNK, CHUNK / step, step, 1.0, 1.0 + float(step) * 0.75, 1, col_mask, 8, core, 1.0 / cell_m)
					if not mesh.is_empty():
						meshes.append({"arrays": mesh, "pos": Vector3(o.x + float(cx * CHUNK), 0.0, o.y + float(cz * CHUNK)), "lod": l})
	else:
		var mesh := grid_arrays(hs, gn, 0, 0, (gn - 1) / 4, 4, 1.0, 5.0, 2, col_mask, 8, core, 1.0 / cell_m)
		if not mesh.is_empty():
			meshes.append({"arrays": mesh, "pos": Vector3(o.x, 0.0, o.y), "lod": -1})
	_mask_textures(mask, data.shore, gn)


# mask_a = channels 0-3, mask_b = 4-7 (RGBA8), shore_tex = R8.
func _mask_textures(mask: PackedByteArray, shore: PackedByteArray, gn: int) -> void:
	var nn := gn * gn
	var ints := mask.to_int32_array() # sample k: ints[2k] = ch 0-3, ints[2k+1] = ch 4-7
	var a := PackedInt32Array()
	a.resize(nn)
	var b := PackedInt32Array()
	b.resize(nn)
	for k in nn:
		a[k] = ints[2 * k]
		b[k] = ints[2 * k + 1]
	var ia := Image.create_from_data(gn, gn, false, Image.FORMAT_RGBA8, a.to_byte_array())
	var ib := Image.create_from_data(gn, gn, false, Image.FORMAT_RGBA8, b.to_byte_array())
	var isr := Image.create_from_data(gn, gn, false, Image.FORMAT_R8, shore)
	ia.generate_mipmaps()
	ib.generate_mipmaps()
	isr.generate_mipmaps()
	mask_a = ia
	mask_b = ib
	shore_img = isr


func _run_far() -> void:
	var on: int = terrain.ov_n
	if on < 2:
		return
	var per := (on - 1) / int(terrain.cells)
	var core: Rect2 = terrain.core_overview()
	var ov_h: PackedFloat32Array = terrain.ov_heights
	var ov_m: PackedByteArray = terrain.ov_mask
	var step_m: float = terrain.ov_step
	for cz in int(terrain.cells):
		for cx in int(terrain.cells):
			var k := Vector2i(cx, cz)
			if terrain.cell_in_core(k):
				continue
			var mesh := grid_arrays(ov_h, on, cx * per, cz * per, per, 1, step_m, 12.0, 1, ov_m, 4, core, 1.0 / float(on - 1))
			if not mesh.is_empty():
				far.append([k, mesh])


# A cnt x cnt quad grid at `step` samples, taken from the gn x gn height grid
# `hs` starting at sample (i0, j0); `spacing` metres per sample. Vertices are
# local to the chunk's corner. Normals by central differences `nd` samples
# wide. `mask` (channels per sample: mch = 8 or 4) turns into vertex colours
# when non-empty. Quads/skirt segments centred inside `core` (sample units of
# hs) are dropped. Returns the Mesh.ARRAY_MAX surface arrays (make_mesh() on
# the main thread), or [] when nothing is left.
static func grid_arrays(hs: PackedFloat32Array, gn: int, i0: int, j0: int, cnt: int, step: int, spacing: float, drop: float, nd: int, mask: PackedByteArray, mch: int, core: Rect2, uv_scale: float) -> Array:
	var use_core := core.size.x > 0.0
	if use_core and core.encloses(Rect2(float(i0), float(j0), float(cnt * step), float(cnt * step))):
		return []
	var row := cnt + 1
	var nv := row * row
	var rim_n := cnt * 4
	var pos := PackedVector3Array()
	pos.resize(nv + rim_n)
	var nrm := PackedVector3Array()
	nrm.resize(nv + rim_n)
	var uv := PackedVector2Array()
	uv.resize(nv + rim_n)
	var col := PackedColorArray()
	var use_col := not mask.is_empty()
	if use_col:
		col.resize(nv + rim_n)
	var inv_sp := 1.0 / spacing
	for j in row:
		var gj := j0 + j * step
		var jl := maxi(gj - nd, 0)
		var jr := mini(gj + nd, gn - 1)
		for i in row:
			var gi := i0 + i * step
			var g := gj * gn + gi
			var v := j * row + i
			pos[v] = Vector3(float(i * step) * spacing, hs[g], float(j * step) * spacing)
			var il := maxi(gi - nd, 0)
			var ir := mini(gi + nd, gn - 1)
			var dx := (hs[gj * gn + ir] - hs[gj * gn + il]) * inv_sp / float(ir - il)
			var dz := (hs[jr * gn + gi] - hs[jl * gn + gi]) * inv_sp / float(jr - jl)
			nrm[v] = Vector3(-dx, 1.0, -dz).normalized()
			uv[v] = Vector2(float(gi), float(gj)) * uv_scale
			if use_col:
				col[v] = _mask_color(mask, g, mch)
	var idx := PackedInt32Array()
	idx.resize(cnt * cnt * 6 + rim_n * 12)
	var w := 0
	var half := float(step) * 0.5
	for j in cnt:
		var cjz := float(j0 + j * step) + half
		var row_core := use_core and cjz > core.position.y and cjz < core.end.y
		for i in cnt:
			if row_core:
				var cix := float(i0 + i * step) + half
				if cix > core.position.x and cix < core.end.x:
					continue
			var a := j * row + i
			idx[w] = a
			idx[w + 1] = a + 1
			idx[w + 2] = a + row
			idx[w + 3] = a + 1
			idx[w + 4] = a + row + 1
			idx[w + 5] = a + row
			w += 6
	if w == 0:
		return []
	# skirts: walk the rim, duplicating each rim vertex `drop` m lower
	var rim := PackedInt32Array()
	for i in cnt:
		rim.append(i)
	for j in cnt:
		rim.append(j * row + cnt)
	for i in range(cnt, 0, -1):
		rim.append(cnt * row + i)
	for j in range(cnt, 0, -1):
		rim.append(j * row)
	for k in rim_n:
		var s := rim[k]
		pos[nv + k] = pos[s] - Vector3(0.0, drop, 0.0)
		nrm[nv + k] = nrm[s]
		uv[nv + k] = uv[s]
		if use_col:
			col[nv + k] = col[s]
	for k in rim_n:
		var k2 := (k + 1) % rim_n
		var a := rim[k]
		var b := rim[k2]
		if use_core:
			var mid := (Vector2(pos[a].x, pos[a].z) + Vector2(pos[b].x, pos[b].z)) * 0.5 / spacing + Vector2(float(i0), float(j0))
			if mid.x > core.position.x and mid.x < core.end.x and mid.y > core.position.y and mid.y < core.end.y:
				continue
		var da := nv + k
		var db := nv + k2
		for x: int in [a, db, b, a, da, db, a, b, db, a, db, da]: # both sides
			idx[w] = x
			w += 1
	idx.resize(w)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_NORMAL] = nrm
	arrays[Mesh.ARRAY_TEX_UV] = uv
	if use_col:
		arrays[Mesh.ARRAY_COLOR] = col
	arrays[Mesh.ARRAY_INDEX] = idx
	return arrays


# Main thread only.
static func make_mesh(arrays: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _mask_color(mask: PackedByteArray, g: int, mch: int) -> Color:
	var b := g * mch
	var c := Color(0.0, 0.0, 0.0)
	var sum := 0.0
	if mch == 8:
		for ch in 8:
			if ch == 4:
				continue # wetness darkens below
			var wgt := float(mask[b + ch])
			if wgt > 0.0:
				c += (PALETTE8[ch] as Color) * wgt
				sum += wgt
	else:
		for ch in 4:
			var wgt := float(mask[b + ch])
			if wgt > 0.0:
				c += (PALETTE4[ch] as Color) * wgt
				sum += wgt
	if sum <= 0.0:
		c = GROUND
	else:
		c /= sum
	if mch == 8:
		var wet := float(mask[b + 4]) / 255.0
		c = c * (1.0 - 0.35 * wet)
	c.a = 1.0
	return c

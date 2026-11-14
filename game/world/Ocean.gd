extends Node3D
# Outer World ocean (Task 5): a camera-following clip-chunk mesh, Gerstner
# surf via shaders/ocean.gdshader, and the swash_phase global that also
# drives the wet-sand shoreline animation in world_terrain.gdshader (Task 3).
#
# Clipmap: 5 LOD levels (2/4/8/16/32 m quad steps) out to 3 km. Each level is
# split into square "chunks" sized so every chunk has the SAME 16x16 quad
# grid (only its world scale differs), so one shared ArrayMesh is reused by a
# pool of MeshInstance3D that just get repositioned/rescaled/hidden. Chunks
# whose whole footprint sits above LAND_CLEAR metres (checked against the
# overview heightfield) are skipped so there's no overdraw over dry land.
#
# wave_height(x, z, t) is the public query (Task 7 and future swimming use
# it); it sums the same 5 Gerstner components the shader animates with.
#
# FFT waves (2026-10-24): on the desktop renderer the sea is a GPU FFT ocean
# (game/world/OceanFFT.gd: three cascades of a JONSWAP spectrum, choppy
# crests, whitecaps where the surface folds); surface_at() then reads the FFT
# heights back so a swimmer rides the waves that are drawn. The Mobile
# renderer, no RenderingDevice and `--no-fft` keep the Gerstner sum.
# Level 0 of the clipmap has 1 m quads within 32 m of the camera for the
# choppy near waves.

const OCEAN_SHADER := "res://shaders/ocean.gdshader"
const CHUNK_GRID := 16 # quads per chunk side; every chunk reuses one mesh
const SNAP := 32.0 # the clipmap repositions on this grid (brief: "32 m grid")
const LAND_CLEAR := 1.0 # fallback-only threshold, see is_sea()'s degenerate branch
const DEPTH_STEP := 8.0 # metres; the baked depth + shore-distance textures' sample spacing
const SHORE_BAND := 48.0 # metres either side of the waterline the distance transform bothers to resolve accurately

# Ocean-fix (oceanfix-report): overview_height() alone can't tell real sea
# from "land that happens to read low" -- the core zone stores the mountain
# heightfield's own values there (sentinel ~-1.5) even under the valley
# floor, and inland ponds/paddies/the city river also dip below sea_level
# without being connected to the open ocean. _build_sea_mask() answers "is
# this open sea" properly: a flood fill from the overview grid's border
# across samples below sea_level, with the core always excluded (never
# entered, whatever height it stores) and a cap on how far the fill may
# travel from the border.
#
# SEA_FILL_CAP bounds the one real ambiguity: the river mouth is a genuine
# below-sea-level channel where the city river meets the sea, so the flood
# legitimately continues a little way up it. Measured against the baked
# overview.bin, this map's open-ocean band (grid border to the true
# coastline) is at most ~800 m wide (checked along the beach_east/beach_south
# rows), while the nearest inland feature (city/paddies spawns) sits over
# 1100 m from the nearest border sample -- and the intervening borders are
# mountains well above sea_level, so they never even seed the fill. Capping
# the fill's border-to-here path length at 1000 m comfortably covers the
# whole open-ocean band (with ~150-200 m of headroom past the coastline for
# the river mouth, matching the brief's "~150 m inland" allowance) while
# leaving city/paddies/the village core completely unreachable.
const SEA_FILL_CAP := 1000.0

# step, inner half-extent, outer half-extent, chunk world size (chunk/16 == step)
const LEVELS: Array = [
	{"step": 1.0, "r_in": 0.0, "r_out": 32.0, "chunk": 16.0},
	{"step": 2.0, "r_in": 32.0, "r_out": 128.0, "chunk": 32.0},
	{"step": 4.0, "r_in": 128.0, "r_out": 256.0, "chunk": 64.0},
	{"step": 8.0, "r_in": 256.0, "r_out": 768.0, "chunk": 128.0},
	{"step": 16.0, "r_in": 768.0, "r_out": 1536.0, "chunk": 256.0},
	{"step": 32.0, "r_in": 1536.0, "r_out": 3072.0, "chunk": 512.0},
]

# amplitude (m), wavelength (m), direction (world XZ, roughly onshore from
# the SE: north is -Z, east is +X, so onshore travel points toward -X,-Z),
# angular speed (rad/s).
const GERSTNER: Array = [
	{"amp": 0.6, "wl": 60.0, "dir": Vector2(-0.68, -0.73), "speed": 0.62},
	{"amp": 0.35, "wl": 34.0, "dir": Vector2(-0.55, -0.84), "speed": 0.86},
	{"amp": 0.2, "wl": 18.0, "dir": Vector2(-0.82, -0.52), "speed": 1.15},
	{"amp": 0.1, "wl": 9.0, "dir": Vector2(-0.45, -0.9), "speed": 1.55},
	{"amp": 0.05, "wl": 4.0, "dir": Vector2(-0.9, -0.35), "speed": 2.2},
]

const SURF_K := 0.42 # breaker spacing (ocean.gdshader surf_k): 2 pi / k = 15 m between crests
const SURF_SPEED := 2.2 # crests run shoreward at SURF_SPEED / SURF_K = 5 m/s (surf_speed)
const SWASH_SPEED := 0.9 # rad/s; matches the breaker-band phase speed used in both shaders

var game # SceneRebuilder
var terrain # WorldTerrain
var material: ShaderMaterial
var sea_level := 0.0

var _pool: Array[MeshInstance3D] = []
var _chunk_mesh: ArrayMesh
var _last_snap := Vector2(1e30, 1e30)
var _swash := 0.0
var _surf_check_t := 0.0
var _has_swash_global := false
var _spray: GPUParticles3D # droplets thrown up where the breakers crash, near the camera
var _mist: GPUParticles3D # the faint mist over the breakers (child of _spray)
var _spray_shore := 6.0 # m from the emitter to the waterline
var _spray_t := 0.0
var _sea_ov := PackedByteArray() # ov_n * ov_n, 1 = open sea, 0 = land (see _build_sea_mask)
var fft = null # OceanFFT, when the GPU can run it
var fft_on := false # the FFT waves are what is drawn now
var _fft_bound := false
var _quality_t := 0.0
var _any_visible := false
var _mobile: bool = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "")) == "mobile" or OS.has_feature("mobile")
var _near_visible := false # a chunk of the first three levels (within 256 m) touches the sea
var _fft_skip := 0
var _fft_dt := 0.0


func setup(g, t) -> void:
	game = g
	terrain = t
	sea_level = float(terrain.sea_level)
	name = "Ocean"
	_has_swash_global = ProjectSettings.has_setting("shader_globals/swash_phase")
	_build_sea_mask()
	_chunk_mesh = _build_chunk_mesh()
	_build_material()
	var total := 0
	for lv: Dictionary in LEVELS:
		total += _slot_count(lv)
	for i in total:
		var mi := MeshInstance3D.new()
		mi.mesh = _chunk_mesh
		mi.material_override = material
		mi.visible = false
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(mi)
		_pool.append(mi)
	_spray = _make_spray()
	add_child(_spray)
	_rebuild(_camera_xz())
	if not "--no-fft" in OS.get_cmdline_user_args():
		fft = preload("res://game/world/OceanFFT.gd").new()
		fft.wind_dir = (GERSTNER[0].dir as Vector2).normalized()
		if fft.setup():
			_bind_fft.call_deferred()
		else:
			fft = null


# The FFT textures exist once the render thread has built them.
func _bind_fft() -> void:
	await get_tree().process_frame
	if fft == null or not fft.ok:
		return
	fft.bind_textures()
	material.set_shader_parameter("fft_disp", fft.disp_tex)
	material.set_shader_parameter("fft_slope", fft.slope_tex)
	material.set_shader_parameter("fft_len", Vector3(fft.LENGTHS[0], fft.LENGTHS[1], fft.LENGTHS[2]))
	_fft_bound = true
	_update_quality()


# FFT waves at every level on the desktop renderer (about 1.3 ms of GPU:
# AutoQuality often settles on level 0, and the Gerstner sea there looked
# like the old one); the Mobile renderer keeps the Gerstner sum.
func _update_quality() -> void:
	var on := _fft_bound and not _mobile
	if on != fft_on:
		fft_on = on
		material.set_shader_parameter("use_fft", on)


func _exit_tree() -> void:
	if fft != null:
		fft.free_gpu()


func _process(delta: float) -> void:
	_swash = fmod(_swash + delta * SWASH_SPEED, TAU)
	if _has_swash_global:
		RenderingServer.global_shader_parameter_set("swash_phase", _swash)
	var cam_xz := _camera_xz()
	var snap := (cam_xz / SNAP).round() * SNAP
	if snap != _last_snap:
		_rebuild(snap)
	_quality_t -= delta
	if _quality_t <= 0.0:
		_quality_t = 1.0
		_update_quality()
	_spray_pulse()
	if fft_on and _any_visible:
		# far out (only the outer rings over the sea) the waves step 4x slower
		_fft_dt += delta
		_fft_skip = (_fft_skip + 1) % (1 if _near_visible else 4)
		if _fft_skip == 0:
			fft.step(_fft_dt)
			_fft_dt = 0.0
	_surf_check_t += delta
	if _surf_check_t >= 0.4:
		_surf_check_t = 0.0
		_update_surf_audio()
		_update_spray()


func _camera_xz() -> Vector2:
	if game != null and game.camera != null and is_instance_valid(game.camera):
		var p: Vector3 = game.camera.global_position
		return Vector2(p.x, p.z)
	if game != null and game.player != null and is_instance_valid(game.player):
		var p2: Vector3 = game.player.global_position
		return Vector2(p2.x, p2.z)
	return Vector2.ZERO


# The public gameplay query: Gerstner wave height (metres, relative to sea
# level) at a world XZ point and time t (seconds), summing the same 5
# components the shader displaces vertices with.
func wave_height(x: float, z: float, t: float) -> float:
	var h := 0.0
	var p := Vector2(x, z)
	for w: Dictionary in GERSTNER:
		var d: Vector2 = (w.dir as Vector2).normalized()
		var k := TAU / float(w.wl)
		var phase := d.dot(p) * k - t * float(w.speed)
		h += float(w.amp) * sin(phase)
	return h


# The water surface a swimmer floats on at (x, z) right now: the shader's
# Gerstner sum at its own clock (TIME: engine seconds, rolling over at the
# project's time_rollover_secs), faded over the shallows exactly like the
# vertex stage (fully on by 1.5 m of water). The shoaling breakers are left
# out: a swimmer bobs over them.
func surface_at(x: float, z: float) -> float:
	var depth: float = sea_level - float(terrain.height(x, z)) if terrain != null else 10.0
	if fft_on:
		var h: float = fft.height(x, z)
		if not is_nan(h):
			return sea_level + h * smoothstep(-0.3, 1.5, depth)
	var rollover := float(ProjectSettings.get_setting("rendering/limits/time/time_rollover_secs", 3600.0))
	var t := fmod(Time.get_ticks_msec() * 0.001, rollover)
	return sea_level + wave_height(x, z, t) * smoothstep(-0.3, 1.5, depth)


# ------------------------------------------------------------ sea mask

# Multi-source BFS flood fill over the overview grid (terrain.ov_heights),
# starting from every border sample that is both below sea_level and outside
# the core, and never entering the core (the core's stored height is the
# mountain heightfield's own sentinel, not real ground here -- see the class
# comment). See SEA_FILL_CAP for why the fill is bounded.
func _build_sea_mask() -> void:
	var on: int = terrain.ov_n
	_sea_ov = PackedByteArray()
	_sea_ov.resize(on * on)
	if on < 2:
		return
	var heights: PackedFloat32Array = terrain.ov_heights
	var ox: float = terrain.ov_x0
	var oz: float = terrain.ov_z0
	var step: float = terrain.ov_step
	var queue: Array[Vector2i] = []
	var qd: Array[float] = []
	for j in on:
		for i in on:
			if i != 0 and i != on - 1 and j != 0 and j != on - 1:
				continue # border samples only
			var idx := j * on + i
			var wx := ox + float(i) * step
			var wz := oz + float(j) * step
			if heights[idx] < sea_level and not terrain.in_core(wx, wz):
				_sea_ov[idx] = 1
				queue.append(Vector2i(i, j))
				qd.append(0.0)
	const NEI: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var head := 0
	while head < queue.size():
		var c: Vector2i = queue[head]
		var d: float = qd[head]
		head += 1
		for delta: Vector2i in NEI:
			var ni := c.x + delta.x
			var nj := c.y + delta.y
			if ni < 0 or nj < 0 or ni >= on or nj >= on:
				continue
			var nidx := nj * on + ni
			if _sea_ov[nidx] == 1:
				continue
			var nd := d + step
			if nd > SEA_FILL_CAP:
				continue
			var nwx := ox + float(ni) * step
			var nwz := oz + float(nj) * step
			if terrain.in_core(nwx, nwz):
				continue
			if heights[nidx] >= sea_level:
				continue
			_sea_ov[nidx] = 1
			qd.append(nd)
			queue.append(Vector2i(ni, nj))


# The public "is this point open sea" query, used for chunk culling, the
# depth/shore-distance/mask textures and surf audio placement. Nearest-sample
# lookup, clamped to the grid like overview_height()'s tri_height, so points
# beyond the 4096 m square inherit the border sample's classification.
func is_sea(x: float, z: float) -> bool:
	var on: int = terrain.ov_n
	if on < 2 or _sea_ov.size() != on * on:
		return terrain.overview_height(x, z) <= LAND_CLEAR # degenerate fallback, shouldn't happen
	var i := clampi(int(round((x - float(terrain.ov_x0)) / float(terrain.ov_step))), 0, on - 1)
	var j := clampi(int(round((z - float(terrain.ov_z0)) / float(terrain.ov_step))), 0, on - 1)
	return _sea_ov[j * on + i] == 1


# ------------------------------------------------------------ mesh + material

func _build_chunk_mesh() -> ArrayMesh:
	var n := CHUNK_GRID
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize((n + 1) * (n + 1))
	normals.resize((n + 1) * (n + 1))
	uvs.resize((n + 1) * (n + 1))
	for j in n + 1:
		for i in n + 1:
			var idx := j * (n + 1) + i
			verts[idx] = Vector3(float(i), 0.0, float(j))
			normals[idx] = Vector3.UP
			uvs[idx] = Vector2(float(i) / float(n), float(j) / float(n))
	var indices := PackedInt32Array()
	indices.resize(n * n * 6)
	var t := 0
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			var b := a + 1
			var c := a + (n + 1)
			var d2 := c + 1
			indices[t] = a; indices[t + 1] = c; indices[t + 2] = b
			indices[t + 3] = b; indices[t + 4] = c; indices[t + 5] = d2
			t += 6
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return am


func _build_material() -> void:
	material = ShaderMaterial.new()
	if ResourceLoader.exists(OCEAN_SHADER):
		var sh: Resource = load(OCEAN_SHADER)
		if sh is Shader:
			material.shader = sh
	for i in GERSTNER.size():
		var w: Dictionary = GERSTNER[i]
		material.set_shader_parameter("wave%d_amp" % i, float(w.amp))
		material.set_shader_parameter("wave%d_len" % i, float(w.wl))
		material.set_shader_parameter("wave%d_dir" % i, (w.dir as Vector2).normalized())
		material.set_shader_parameter("wave%d_speed" % i, float(w.speed))
	var dn := int((float(terrain.cell) * float(terrain.cells)) / DEPTH_STEP) + 1
	var land_h := _sample_overview_grid(dn)
	var sea_m := _sample_sea_mask_grid(dn)
	# Correct the raw overview height wherever the sea mask disagrees with it
	# (the core sentinel, inland ponds/paddies, the city river above the
	# 150 m-ish tidal reach): force it clearly above sea_level so depth_tex
	# and shore_dist_tex both read those samples as land, not seafloor.
	for i in land_h.size():
		if sea_m[i] < 0.5:
			land_h[i] = maxf(land_h[i], sea_level + 0.5)
	material.set_shader_parameter("depth_tex", _heights_to_texture(land_h, dn))
	material.set_shader_parameter("shore_dist_tex", _build_shore_dist_texture(land_h, dn))
	material.set_shader_parameter("sea_mask_tex", _heights_to_texture(sea_m, dn))
	material.set_shader_parameter("depth_origin", Vector2(float(terrain.x0), float(terrain.z0)))
	material.set_shader_parameter("depth_size", float(terrain.cell) * float(terrain.cells))
	material.set_shader_parameter("sea_level", sea_level)
	material.set_shader_parameter("caustic_tex", _caustic_texture())
	material.set_shader_parameter("surf_k", SURF_K)
	material.set_shader_parameter("surf_speed", SURF_SPEED)


# Caustic webs for the shallows: a seamless cellular texture whose bright
# lines are the cell edges (the same recipe as WaterSystem's).
func _caustic_texture() -> Texture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.seed = 29
	n.frequency = 0.022
	n.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	n.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.invert = true
	tex.normalize = true
	tex.generate_mipmaps = true
	tex.noise = n
	return tex


# One-time DEPTH_STEP-spaced sample of the overview heightfield (land height,
# metres, relative to sea level) covering the whole 4096 m square.
func _sample_overview_grid(dn: int) -> PackedFloat32Array:
	var h := PackedFloat32Array()
	h.resize(dn * dn)
	for j in dn:
		var z := float(terrain.z0) + float(j) * DEPTH_STEP
		for i in dn:
			var x := float(terrain.x0) + float(i) * DEPTH_STEP
			h[j * dn + i] = terrain.overview_height(x, z)
	return h


# One-time DEPTH_STEP-spaced sample of the sea mask (see is_sea()), same grid
# as _sample_overview_grid, feeding both the land_h correction above and the
# sea_mask_tex shader uniform (ocean.gdshader discards on it, with the
# bilinear filtering on the resulting texture giving a free soft edge at the
# shore band).
func _sample_sea_mask_grid(dn: int) -> PackedFloat32Array:
	var m := PackedFloat32Array()
	m.resize(dn * dn)
	for j in dn:
		var z := float(terrain.z0) + float(j) * DEPTH_STEP
		for i in dn:
			var x := float(terrain.x0) + float(i) * DEPTH_STEP
			m[j * dn + i] = 1.0 if is_sea(x, z) else 0.0
	return m


func _heights_to_texture(land_h: PackedFloat32Array, dn: int) -> ImageTexture:
	var img := Image.create(dn, dn, false, Image.FORMAT_RH)
	for j in dn:
		for i in dn:
			img.set_pixel(i, j, Color(land_h[j * dn + i], 0.0, 0.0))
	return ImageTexture.create_from_image(img)


# A true shore-distance field: metres from every sample to the nearest
# waterline crossing (the depth_tex zero-contour), unsigned -- valid on both
# the land and water sides. Built once at startup with a 2-pass chamfer
# distance transform over the same DEPTH_STEP grid the depth bake uses, so
# the ocean shader gets real "distance along the beach normal" rather than
# using water depth (which follows local seafloor bumps, not the actual
# coastline shape) as a breaker/foam proxy. This is what fixes the quilted
# checkerboard surf: depth-as-proxy aliases badly on a winding coastline,
# a real distance field gives smooth parallel bands that hug the shore.
func _build_shore_dist_texture(land_h: PackedFloat32Array, dn: int) -> ImageTexture:
	const INF := 1.0e8
	var dist := PackedFloat32Array()
	dist.resize(dn * dn)
	for i in dist.size():
		dist[i] = INF
	# Seed: any sample whose 4-neighbour crosses the waterline sign starts at 0.
	for j in dn:
		for i in dn:
			var idx := j * dn + i
			var h := land_h[idx]
			var seeded := false
			if i + 1 < dn and (h > sea_level) != (land_h[idx + 1] > sea_level):
				seeded = true
			if j + 1 < dn and (h > sea_level) != (land_h[idx + dn] > sea_level):
				seeded = true
			if seeded:
				dist[idx] = 0.0
	var ortho := DEPTH_STEP
	var diag := DEPTH_STEP * 1.41421356
	# Forward pass (top-left -> bottom-right).
	for j in dn:
		for i in dn:
			var idx := j * dn + i
			var best: float = dist[idx]
			if i > 0:
				best = minf(best, dist[idx - 1] + ortho)
			if j > 0:
				best = minf(best, dist[idx - dn] + ortho)
			if i > 0 and j > 0:
				best = minf(best, dist[idx - dn - 1] + diag)
			if i + 1 < dn and j > 0:
				best = minf(best, dist[idx - dn + 1] + diag)
			dist[idx] = best
	# Backward pass (bottom-right -> top-left).
	for j in range(dn - 1, -1, -1):
		for i in range(dn - 1, -1, -1):
			var idx := j * dn + i
			var best: float = dist[idx]
			if i + 1 < dn:
				best = minf(best, dist[idx + 1] + ortho)
			if j + 1 < dn:
				best = minf(best, dist[idx + dn] + ortho)
			if i + 1 < dn and j + 1 < dn:
				best = minf(best, dist[idx + dn + 1] + diag)
			if i > 0 and j + 1 < dn:
				best = minf(best, dist[idx + dn - 1] + diag)
			dist[idx] = best
	var img := Image.create(dn, dn, false, Image.FORMAT_RH)
	for j in dn:
		for i in dn:
			img.set_pixel(i, j, Color(minf(dist[j * dn + i], SHORE_BAND * 4.0), 0.0, 0.0))
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------ chunk layout

static func _slot_count(lv: Dictionary) -> int:
	var axis := int(round((float(lv.r_out) * 2.0) / float(lv.chunk)))
	var inner := int(round((float(lv.r_in) * 2.0) / float(lv.chunk)))
	return axis * axis - inner * inner


func _rebuild(snap: Vector2) -> void:
	_last_snap = snap
	var slot := 0
	_near_visible = false
	for li in LEVELS.size():
		slot = _layout_level(LEVELS[li], snap, slot)
		if li == 2:
			_near_visible = slot > 0
	_any_visible = slot > 0
	while slot < _pool.size():
		_pool[slot].visible = false
		slot += 1


func _layout_level(lv: Dictionary, snap: Vector2, slot0: int) -> int:
	var chunk := float(lv.chunk)
	var step := float(lv.step)
	var axis := int(round((float(lv.r_out) * 2.0) / chunk))
	var inner := int(round((float(lv.r_in) * 2.0) / chunk))
	var inner_start := (axis - inner) / 2
	var slot := slot0
	for jz in axis:
		var is_hole_z: bool = jz >= inner_start and jz < inner_start + inner
		for ix in axis:
			if is_hole_z and ix >= inner_start and ix < inner_start + inner:
				continue
			var min_x := snap.x + float(ix - axis / 2) * chunk
			var min_z := snap.y + float(jz - axis / 2) * chunk
			if not _chunk_touches_water(min_x, min_z, chunk):
				continue
			if slot >= _pool.size():
				continue
			var mi: MeshInstance3D = _pool[slot]
			mi.position = Vector3(min_x, 0.0, min_z)
			mi.scale = Vector3(step, 1.0, step)
			mi.visible = true
			# LOD seam fix: near this level's outer edge (the boundary shared
			# with the next, coarser level) morph vertices toward the coarser
			# level's grid so the two meshes' shared border vertices coincide
			# exactly -- see the morph block in ocean.gdshader's vertex().
			mi.set_instance_shader_parameter("morph_low", float(lv.r_out) - chunk)
			mi.set_instance_shader_parameter("morph_high", float(lv.r_out))
			mi.set_instance_shader_parameter("morph_next_step", step * 2.0)
			slot += 1
	return slot


func _chunk_touches_water(min_x: float, min_z: float, size: float) -> bool:
	var max_x := min_x + size
	var max_z := min_z + size
	var mid_x := min_x + size * 0.5
	var mid_z := min_z + size * 0.5
	var samples: Array = [
		Vector2(min_x, min_z), Vector2(max_x, min_z),
		Vector2(min_x, max_z), Vector2(max_x, max_z),
		Vector2(mid_x, mid_z),
	]
	for p: Vector2 in samples:
		if is_sea(p.x, p.y):
			return true
	return false


# ------------------------------------------------------------ surf audio

# A surf loop through AudioManager, at the nearest shore point to the
# player, louder the closer the player stands to the waterline. Reuses
# amb/amb_canal_water.mp3 -- there is no dedicated surf/wave sample in
# assets/audio/amb/ yet (see task-5-report.md).
func _update_surf_audio() -> void:
	if game == null or game.audio == null or game.player == null or not is_instance_valid(game.player):
		return
	var p: Vector3 = game.player.global_position
	if not terrain.covers(p.x, p.z):
		if game.audio.has_method("stop_loop"):
			game.audio.stop_loop("ocean_surf")
		return
	var shore_m: float = terrain.shore_at(p.x, p.z)
	if shore_m > 140.0 or not _sea_nearby(p.x, p.z, shore_m + 16.0):
		game.audio.stop_loop("ocean_surf")
		return
	var t: float = clampf(shore_m / 140.0, 0.0, 1.0)
	var vol_db: float = lerpf(2.0, -34.0, t)
	game.audio.play_loop("ocean_surf", "beach_surf", null, vol_db)


# terrain.shore_at() reports distance to ANY waterline crossing, including an
# inland pond, paddy or the city river -- none of which are the sea. Gate the
# surf loop on the sea mask too so it only plays near the real coast: true
# when open sea (is_sea()) is at the player or within `r` in a cardinal
# direction (cheap 5-sample check, same style as _chunk_touches_water).
func _sea_nearby(x: float, z: float, r: float) -> bool:
	if is_sea(x, z):
		return true
	for d: Vector2 in [Vector2(r, 0.0), Vector2(-r, 0.0), Vector2(0.0, r), Vector2(0.0, -r)]:
		if is_sea(x + d.x, z + d.y):
			return true
	return false


# ------------------------------------------------------------ breaker spray

# The breakers' spray: fine droplets thrown up and falling back, and a faint
# drifting mist, both in bursts as each wave breaks across the emitter
# (_spray_pulse follows the same surf phase as ocean.gdshader).
func _make_spray() -> GPUParticles3D:
	var root := GPUParticles3D.new()
	root.name = "SurfSpray"
	_setup_drops(root)
	_mist = GPUParticles3D.new()
	_mist.name = "SurfMist"
	_setup_mist(_mist)
	root.add_child(_mist)
	return root


func _puff_texture(hard: float) -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 64
	tex.height = 64
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.add_point(hard, Color(1, 1, 1, 0.85))
	g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
	tex.gradient = g
	return tex


func _billboard(tex: Texture2D, size: float, tint: Color) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex
	mat.albedo_color = tint
	# fade out right at the lens: a puff passing the camera read as a blurry disc
	mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	mat.distance_fade_min_distance = 1.0
	mat.distance_fade_max_distance = 5.0
	quad.material = mat
	return quad


func _fade_ramp(peak: float) -> GradientTexture1D:
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0.0))
	ramp.add_point(0.08, Color(1, 1, 1, peak))
	ramp.add_point(0.6, Color(1, 1, 1, peak * 0.7))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = ramp
	return gt


func _setup_drops(ps: GPUParticles3D) -> void:
	ps.amount = 2600
	ps.lifetime = 1.3
	ps.visibility_aabb = AABB(Vector3(-50, -2, -14), Vector3(100, 10, 28))
	ps.emitting = false
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(45.0, 0.15, 2.5)
	pm.direction = Vector3(0.0, 1.0, 0.45)
	pm.spread = 22.0
	pm.initial_velocity_min = 2.5
	pm.initial_velocity_max = 6.5
	pm.gravity = Vector3(0.0, -9.8, 0.0)
	pm.damping_min = 0.3
	pm.damping_max = 0.9
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	pm.color_ramp = _fade_ramp(0.95)
	ps.process_material = pm
	ps.draw_pass_1 = _billboard(_puff_texture(0.35), 0.13, Color(0.97, 0.99, 1.0))


func _setup_mist(ps: GPUParticles3D) -> void:
	ps.amount = 160
	ps.lifetime = 2.8
	ps.visibility_aabb = AABB(Vector3(-50, -2, -14), Vector3(100, 12, 28))
	ps.emitting = false
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(45.0, 0.3, 2.5)
	pm.direction = Vector3(0.0, 1.0, 0.8)
	pm.spread = 35.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.8
	pm.gravity = Vector3(0.0, -0.4, 0.0)
	pm.damping_min = 0.8
	pm.damping_max = 1.6
	pm.scale_min = 1.0
	pm.scale_max = 2.2
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.5))
	grow.add_point(Vector2(1.0, 1.8))
	var ct := CurveTexture.new()
	ct.curve = grow
	pm.scale_curve = ct
	pm.color_ramp = _fade_ramp(0.16)
	ps.process_material = pm
	ps.draw_pass_1 = _billboard(_puff_texture(0.05), 2.2, Color(0.95, 0.98, 1.0))


# Bursts as the crest passes the emitter: the surf phase there (shore
# distance and the shader's clock, like surface_at) in the window from just
# before the crest to a little after it breaks.
func _spray_pulse() -> void:
	if _spray == null or not _spray.emitting:
		return
	var p := _spray.global_position
	var rollover := float(ProjectSettings.get_setting("rendering/limits/time/time_rollover_secs", 3600.0))
	var t := fmod(Time.get_ticks_msec() * 0.001, rollover)
	var u := fposmod((_spray_shore * SURF_K + t * SURF_SPEED) / TAU, 1.0)
	var burst := 1.0 if (u < 0.2 or u > 0.97) else 0.0
	_spray.amount_ratio = lerpf(_spray.amount_ratio, maxf(burst, 0.04), 0.5)
	_mist.amount_ratio = lerpf(_mist.amount_ratio, maxf(burst, 0.15), 0.2)


# The breaker line nearest the camera: search rings for the sea's edge, then
# put the spray emitter a few metres out from it, lying along the shore.
func _update_spray() -> void:
	if _spray == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var c := Vector2(cam.global_position.x, cam.global_position.z)
	if not terrain.covers(c.x, c.y) or terrain.shore_at(c.x, c.y) > 150.0:
		_spray.emitting = false
		_mist.emitting = false
		return
	var best := Vector2.INF
	var best_d := INF
	for ring: float in [6.0, 14.0, 24.0, 36.0, 55.0, 80.0, 120.0]:
		for i in 24:
			var a := TAU * float(i) / 24.0
			var q := c + Vector2(cos(a), sin(a)) * ring
			var h: float = terrain.height(q.x, q.y)
			if h < -0.35 and h > -1.6 and is_sea(q.x, q.y):
				var d := q.distance_to(c)
				if d < best_d:
					best_d = d
					best = q
		if best != Vector2.INF:
			break
	if best == Vector2.INF:
		_spray.emitting = false
		_mist.emitting = false
		return
	# the seaward direction from the terrain slope
	var gx: float = terrain.height(best.x + 3.0, best.y) - terrain.height(best.x - 3.0, best.y)
	var gz: float = terrain.height(best.x, best.y + 3.0) - terrain.height(best.x, best.y - 3.0)
	var sea := -Vector2(gx, gz)
	if sea.length() < 0.001:
		return
	sea = sea.normalized()
	# local +z of the emitter points toward the beach (the spray leans in)
	var yaw := atan2(-sea.x, -sea.y)
	_spray.global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(best.x, sea_level + 0.1, best.y))
	_spray_shore = float(terrain.shore_at(best.x, best.y))
	_spray.emitting = true
	_mist.emitting = true

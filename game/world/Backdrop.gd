extends Node3D
# game/world/Backdrop.gd: the mountain ranges beyond the edge of the world.
#
# The playable world is a 4 km square; past it the camera used to see sky.
# The valley should sit in a deep, enclosed basin, so on every landward side
# (the sea's sides stay open) this raises range behind range of forested
# mountains with rocky crests, from just outside the square out to ~9 km:
#   * one polar heightfield round the world, its foot following the square
#     120 m past the edge; heights grow with distance (near foothills a few
#     hundred metres, the far crests 1.2-1.6 km), ridged noise carves peaks,
#     spurs and saddles, so the silhouettes stack into distinct layers;
#   * the sea directions are found from the world overview (the ground at the
#     edge at or under sea level) and the ranges fall away into headlands
#     there;
#   * shaded by shaders/backdrop_mountain.gdshader (forest canopy, rock on
#     the steep faces and the crests, haze with distance); no collision, no
#     shadows, no GI.
# Built on a worker thread; the sectors are added a few per frame.

const HALF := 2060.0 # half size of the world square
const FOOT := -220.0 # the foot starts inside the edge: it covers the moat of sea round the island
const DEPTH := 7200.0
const A_STEPS := 1440
const R_STEPS := 84
const SECTORS := 36
const SHADER := "res://shaders/backdrop_mountain.gdshader"

var game
var material: ShaderMaterial
var _task := -1
var _sectors: Array = [] # Array of mesh arrays, filled by the worker
var _land := PackedFloat32Array() # per azimuth step, 0 sea .. 1 land
var _ridge: FastNoiseLite
var _warp: FastNoiseLite
var _peaks: FastNoiseLite


func setup(g) -> Node3D:
	game = g
	name = "Backdrop mountains"
	if "--no-backdrop" in OS.get_cmdline_user_args():
		return self
	material = ShaderMaterial.new()
	material.shader = load(SHADER)
	if g.realism != null:
		material.set_shader_parameter("noise_tex", g.realism.noise_tex)
	_ridge = FastNoiseLite.new()
	_ridge.seed = 4242
	_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridge.fractal_octaves = 6
	_ridge.fractal_lacunarity = 2.1
	_ridge.fractal_gain = 0.48
	_ridge.frequency = 1.0 / 1500.0
	_warp = FastNoiseLite.new()
	_warp.seed = 99
	_warp.frequency = 1.0 / 2600.0
	_peaks = FastNoiseLite.new()
	_peaks.seed = 1777
	_peaks.frequency = 1.0 / 3200.0
	_find_land()
	_task = WorkerThreadPool.add_task(_build, false, "backdrop mountains")
	return self


func _process(_delta: float) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if _sectors.is_empty():
		set_process(false)
		return
	for i in 4:
		if _sectors.is_empty():
			break
		var arrays: Array = _sectors.pop_back()
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.ignore_occlusion_culling = true
		add_child(mi)


func _edge(a: float) -> float:
	var c := absf(cos(a))
	var s := absf(sin(a))
	return HALF / maxf(maxf(c, s), 0.0001)


# 0 where the world edge in this direction is sea, 1 where it is land; smoothed
# over the neighbouring directions so the ranges taper into headlands.
func _find_land() -> void:
	var raw := PackedFloat32Array()
	raw.resize(A_STEPS)
	var wt = game.world_terrain
	for i in A_STEPS:
		var a := TAU * float(i) / float(A_STEPS)
		var d := Vector2(cos(a), sin(a))
		var land := 1.0
		if wt != null and wt.ok:
			var sea := 0
			for k in 4:
				# well inside the edge: the whole island has a thin moat of sea
				# round it, the real coasts are hundreds of metres deep
				var r := _edge(a) - 500.0 - float(k) * 200.0
				if wt.overview_height(d.x * r, d.y * r) <= wt.sea_level + 0.4:
					sea += 1
			land = 1.0 - float(sea) / 4.0
		raw[i] = land
	_land.resize(A_STEPS)
	var w := 40 # ~10 degrees each side
	for i in A_STEPS:
		var sum := 0.0
		for k in range(-w, w + 1):
			sum += raw[(i + k + A_STEPS) % A_STEPS]
		_land[i] = smoothstep(0.25, 0.85, sum / float(2 * w + 1))


func height_at(a_idx: float, r: float, x: float, z: float) -> float:
	var i0 := int(floor(a_idx)) % A_STEPS
	var land := lerpf(_land[(i0 + A_STEPS) % A_STEPS], _land[(i0 + 1) % A_STEPS], a_idx - floor(a_idx))
	if land <= 0.001:
		return -30.0
	var a := TAU * a_idx / float(A_STEPS)
	var t := clampf((r - _edge(a) - FOOT) / DEPTH, 0.0, 1.0)
	# how high the ground can get here: foothills first, the high ranges behind
	var big := 0.55 + 0.45 * _peaks.get_noise_2d(x, z)
	var ceiling := (160.0 + 1450.0 * pow(t, 0.75) * (0.7 + 0.6 * big)) * land
	var wx := x + _warp.get_noise_2d(x, z) * 600.0
	var wz := z + _warp.get_noise_2d(z + 500.0, x) * 600.0
	var ridged := _ridge.get_noise_2d(wx, wz) * 0.5 + 0.5 # 0..1, sharp crests
	var h := ceiling * (0.18 + 0.82 * pow(ridged, 1.35))
	# the foot rises out of the plain instead of starting as a wall
	h *= smoothstep(0.0, 0.16, t) * (0.35 + 0.65 * smoothstep(0.0, 0.3, t))
	# never under the sea on the landward side (the moat round the island
	# would show through); where the ranges give way to the sea they sink
	return lerpf(-80.0, maxf(h, 0.0) + 1.5, smoothstep(0.0, 0.35, land))


func _build() -> void:
	var per := A_STEPS / SECTORS
	for s in SECTORS:
		var a0 := s * per
		var any_land := false
		for i in per + 1:
			if _land[(a0 + i) % A_STEPS] > 0.001:
				any_land = true
				break
		if not any_land:
			continue # open sea
		var verts := PackedVector3Array()
		var uvs := PackedVector2Array()
		var idx := PackedInt32Array()
		var cols := per + 1
		for j in R_STEPS + 1:
			var t := float(j) / float(R_STEPS)
			for i in cols:
				var ai := float(a0 + i)
				var a := TAU * ai / float(A_STEPS)
				var r := _edge(a) + FOOT + DEPTH * 1.05 * pow(t, 1.7)
				var x := cos(a) * r
				var z := sin(a) * r
				verts.append(Vector3(x, height_at(ai, r, x, z), z))
				uvs.append(Vector2(ai / float(A_STEPS), t))
		for j in R_STEPS:
			for i in per:
				var p := j * cols + i
				var q := p + cols
				idx.append_array([p, q, p + 1, p + 1, q, q + 1])
		# normals from the grid
		var nrm := PackedVector3Array()
		nrm.resize(verts.size())
		for j in R_STEPS + 1:
			for i in cols:
				var k := j * cols + i
				var il := k - 1 if i > 0 else k
				var ir := k + 1 if i < cols - 1 else k
				var jd := k - cols if j > 0 else k
				var ju := k + cols if j < R_STEPS else k
				var n := (verts[ju] - verts[jd]).cross(verts[ir] - verts[il]).normalized()
				nrm[k] = n if n.y >= 0.0 else -n
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = nrm
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = idx
		_sectors.append(arrays)

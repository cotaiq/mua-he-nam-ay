extends RefCounted
# game/world/OceanFFT.gd — the open sea's waves as a Tessendorf FFT ocean on
# the GPU (the Gerstner sum in shaders/ocean.gdshader is the fallback for
# Realism level 0 and for renderers without a RenderingDevice).
#   * three cascades of N x N, each tiling a square of LENGTHS[c] metres and
#     owning one band of wave numbers (CUTS), so long swells, wind waves and
#     ripples all come from one JONSWAP spectrum (shaders/ocean_fft/spectrum)
#     without the same waves twice;
#   * every frame: the spectrum at time t (evolve), the inverse FFT of rows
#     then columns in shared memory (fft), and the fields into two texture
#     arrays (assemble): disp = choppy shift + height + whitecap foam (born
#     where the surface folds, Jacobian < FOAM_BIAS, fading over seconds),
#     slope = the slopes of the displaced surface;
#   * Ocean.gd hands disp_tex / slope_tex (Texture2DArrayRD) to its material;
#   * height(x, z): the heights read back from the GPU (asynchronously, only
#     while somebody asks, a frame or two late), so a swimmer bobs on the
#     waves that are drawn.
# All RenderingDevice work runs on the render thread (call_on_render_thread).

const N := 256
const LENGTHS := [250.0, 47.0, 11.0] # m tiled by each cascade (no common multiples: no visible repeat)
const CUTS := [0.0, 0.8, 3.4, 1.0e9] # wave-number bands: cascade c owns [CUTS[c], CUTS[c+1])
const WIND := 7.5 # m/s
const FETCH := 80000.0 # m
const GAMMA := 3.3
const DEPTH := 60.0 # m (the waves come in from deep water; the shallows are shaped in the shader)
const SPREAD_FLOOR := 0.12 # share of the energy that goes every way (short-crested, not corduroy)
const SWELL := 0.25 # a long swell on top of the wind sea
const AMP := 1.0
const CHOPPY := 0.95
const FOAM_DECAY := 0.8 # 1/s
const FOAM_BIAS := 0.38
const FOAM_GAIN := 2.2
const SEED := 5
const READ_LAYERS := 2 # cascades whose heights come back for height()

var ok := false
var wind_dir := Vector2(-0.68, -0.73).normalized()
var time := 0.0
var disp_tex := Texture2DArrayRD.new()
var slope_tex := Texture2DArrayRD.new()

var _rd: RenderingDevice
var _shaders := {}
var _pipes := {}
var _h0 := RID()
var _spec := RID()
var _disp := RID()
var _slope := RID()
var _sets := {}
var _mutex := Mutex.new()
var _heights: Array = [] # per cascade: PackedByteArray (rgba16f) or empty
var _want_read := 0.0 # s left to keep reading back (someone asked for a height)
var _reading := 0


func setup() -> bool:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return false
	for c in READ_LAYERS:
		_heights.append(PackedByteArray())
	RenderingServer.call_on_render_thread(_init_gpu)
	return true


# The textures exist once the render thread has run _init_gpu.
func bind_textures() -> void:
	disp_tex.texture_rd_rid = _disp
	slope_tex.texture_rd_rid = _slope


func _load(name: String) -> RID:
	var f: RDShaderFile = load("res://shaders/ocean_fft/%s.glsl" % name)
	var spirv := f.get_spirv()
	if spirv.compile_error_compute != "":
		push_error("ocean_fft/%s: %s" % [name, spirv.compile_error_compute])
		return RID()
	return _rd.shader_create_from_spirv(spirv)


func _array_texture(fmt: int, layers: int, usage: int) -> RID:
	var tf := RDTextureFormat.new()
	tf.format = fmt
	tf.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
	tf.width = N
	tf.height = N
	tf.array_layers = layers
	tf.usage_bits = usage
	return _rd.texture_create(tf, RDTextureView.new())


func _image(rid: RID, binding: int) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.binding = binding
	u.add_id(rid)
	return u


func _init_gpu() -> void:
	for nm in ["spectrum", "evolve", "fft", "assemble"]:
		var sh := _load(nm)
		if not sh.is_valid():
			return
		_shaders[nm] = sh
		_pipes[nm] = _rd.compute_pipeline_create(sh)
	var cas := LENGTHS.size()
	var storage := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	var sampled := storage | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	_h0 = _array_texture(RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, cas, storage)
	_spec = _array_texture(RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT, cas * 2, storage)
	_disp = _array_texture(RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, cas, sampled)
	_slope = _array_texture(RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, cas, sampled)
	_rd.texture_clear(_disp, Color(0, 0, 0, 0), 0, 1, 0, cas)
	_sets["spectrum"] = _rd.uniform_set_create([_image(_h0, 0)], _shaders.spectrum, 0)
	_sets["evolve"] = _rd.uniform_set_create([_image(_h0, 0), _image(_spec, 1)], _shaders.evolve, 0)
	_sets["fft"] = _rd.uniform_set_create([_image(_spec, 0)], _shaders.fft, 0)
	_sets["assemble"] = _rd.uniform_set_create([_image(_spec, 0), _image(_disp, 1), _image(_slope, 2)], _shaders.assemble, 0)
	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pipes.spectrum)
	_rd.compute_list_bind_uniform_set(cl, _sets.spectrum, 0)
	for c in cas:
		var pc := PackedFloat32Array([
			LENGTHS[c], CUTS[c], CUTS[c + 1], c,
			WIND, wind_dir.x, wind_dir.y, FETCH,
			GAMMA, DEPTH, SPREAD_FLOOR, SEED,
			N, AMP, SWELL, 0.0]).to_byte_array()
		_rd.compute_list_set_push_constant(cl, pc, pc.size())
		_rd.compute_list_dispatch(cl, N / 8, N / 8, 1)
	_rd.compute_list_end()
	ok = true


# One frame of waves at `time` (call from _process with the frame's delta).
func step(delta: float) -> void:
	if not ok:
		return
	time += delta
	_want_read = maxf(_want_read - delta, 0.0)
	RenderingServer.call_on_render_thread(_step_gpu.bind(time, delta, _want_read > 0.0))


func _step_gpu(t: float, dt: float, read: bool) -> void:
	var cas := LENGTHS.size()
	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pipes.evolve)
	_rd.compute_list_bind_uniform_set(cl, _sets.evolve, 0)
	for c in cas:
		var pc := PackedFloat32Array([LENGTHS[c], t, c, DEPTH, N, 0, 0, 0]).to_byte_array()
		_rd.compute_list_set_push_constant(cl, pc, pc.size())
		_rd.compute_list_dispatch(cl, N / 8, N / 8, 1)
	_rd.compute_list_add_barrier(cl)
	_rd.compute_list_bind_compute_pipeline(cl, _pipes.fft)
	_rd.compute_list_bind_uniform_set(cl, _sets.fft, 0)
	for vertical in 2:
		var pf := PackedInt32Array([vertical, 0, 0, 0]).to_byte_array()
		_rd.compute_list_set_push_constant(cl, pf, pf.size())
		_rd.compute_list_dispatch(cl, 1, N, cas * 2)
		_rd.compute_list_add_barrier(cl)
	_rd.compute_list_bind_compute_pipeline(cl, _pipes.assemble)
	_rd.compute_list_bind_uniform_set(cl, _sets.assemble, 0)
	var pa := PackedFloat32Array([CHOPPY, dt, FOAM_DECAY, FOAM_BIAS, FOAM_GAIN, N, 0, 0]).to_byte_array()
	_rd.compute_list_set_push_constant(cl, pa, pa.size())
	_rd.compute_list_dispatch(cl, N / 8, N / 8, cas)
	_rd.compute_list_end()
	if read and _reading == 0:
		for c in READ_LAYERS:
			_reading += 1
			_rd.texture_get_data_async(_disp, c, _on_read.bind(c))


func _on_read(data: PackedByteArray, c: int) -> void:
	_mutex.lock()
	_heights[c] = data
	_reading = maxi(_reading - 1, 0)
	_mutex.unlock()


# Half-float channel ch (0 x, 1 y, 2 z, 3 foam) of texel (i, j) of cascade c.
func _texel(data: PackedByteArray, i: int, j: int, ch: int) -> float:
	return data.decode_half(((posmod(j, N) * N + posmod(i, N)) * 4 + ch) * 2)


func _sample(data: PackedByteArray, c: int, x: float, z: float, ch: int) -> float:
	var u := x / float(LENGTHS[c]) * N
	var v := z / float(LENGTHS[c]) * N
	var i := floori(u)
	var j := floori(v)
	var fu := u - float(i)
	var fv := v - float(j)
	return lerpf(lerpf(_texel(data, i, j, ch), _texel(data, i + 1, j, ch), fu),
		lerpf(_texel(data, i, j + 1, ch), _texel(data, i + 1, j + 1, ch), fu), fv)


# The FFT surface's height over sea level at (x, z), or NAN until the first
# readback has come in. Asking keeps the readback going for a few seconds.
func height(x: float, z: float) -> float:
	_want_read = 3.0
	_mutex.lock()
	var d0: PackedByteArray = _heights[0] if not _heights.is_empty() else PackedByteArray()
	var d1: PackedByteArray = _heights[1] if _heights.size() > 1 else PackedByteArray()
	_mutex.unlock()
	if d0.size() != N * N * 8:
		return NAN
	# the texel drawn over (x, z) started a little upwind: undo the sideways shift
	var px := x
	var pz := z
	for it in 2:
		px = x - _sample(d0, 0, px, pz, 0)
		pz = z - _sample(d0, 0, px, pz, 2)
	var h := _sample(d0, 0, px, pz, 1)
	if d1.size() == N * N * 8:
		h += _sample(d1, 1, px, pz, 1)
	return h


func free_gpu() -> void:
	if _rd == null or not ok:
		return
	ok = false
	disp_tex.texture_rd_rid = RID() # the material lets go before the textures are freed
	slope_tex.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_free_gpu)


func _free_gpu() -> void:
	for rid in [_h0, _spec, _disp, _slope]:
		if rid.is_valid():
			_rd.free_rid(rid)
	for nm in _shaders:
		_rd.free_rid(_shaders[nm]) # frees its pipeline and uniform sets with it

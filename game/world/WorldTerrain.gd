extends RefCounted
# The outer world's ground (Outer World phase 1, Task 2).
#
# tools/gen_world.py bakes a 4096 m square around the village as 16 x 16 cells
# of 256 m (1 m samples, 257 per side, edges shared) plus a 16 m overview of
# the whole square (see the Task 2 brief for the file formats):
#   <data_dir>/meta.json, <data_dir>/overview.bin, <data_dir>/cells/c_<cx>_<cz>.bin
#
# height() is the exact surface of the near mesh and its HeightMapShape3D (same
# triangle split as RealismMountains.height()) when the cell is cached, else
# the overview's. Cells come into the cache from WorldStreamer's jobs
# (put_cell) or from cell_data()'s synchronous load. The core zone (the old
# village + mountain grid) is never covered: RealismMountains / the village
# keep their own ground there.
#
# Thread safety: after load_meta() the meta/overview members never change, so
# load_cell() / read_cell() / synth_cell() may run on WorkerThreadPool. The
# cache (put_cell, cell_data, pin) is main-thread only.

const DEFAULT_DIR := "res://assets/world/"
const LRU_SIZE := 120
const CORE_HOLE := -100.0 # collider samples strictly inside the core drop to here

var data_dir := DEFAULT_DIR
var ok := false
var meta: Dictionary = {}
var x0 := -2056.0
var z0 := -2073.0
var cell := 256.0
var cells := 16
var n := 257 # samples per cell side
var sea_level := 0.0
var core := Rect2(-424.0, -441.0, 832.0, 832.0) # world metres

var ov_n := 0
var ov_x0 := 0.0
var ov_z0 := 0.0
var ov_step := 16.0
var ov_heights := PackedFloat32Array()
var ov_mask := PackedByteArray() # 4 channels: grass, rock, sand, road

var _cache := {} # Vector2i -> Dictionary (see read_cell)
var _stamp := {} # Vector2i -> int, last use
var _pinned := {} # Vector2i -> true: live in the streamer, never evicted
var _tick := 0


# Reads meta.json + overview.bin. False (and ok = false) when either is
# missing, malformed or the wrong size: the game then keeps its old bounds.
func load_meta() -> bool:
	ok = false
	var mpath := data_dir.path_join("meta.json")
	if not FileAccess.file_exists(mpath):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(mpath))
	if not (parsed is Dictionary):
		push_warning("World meta.json is not a JSON object: " + mpath)
		return false
	var m: Dictionary = parsed
	x0 = float(m.get("x0", -2056.0))
	z0 = float(m.get("z0", -2073.0))
	cell = float(m.get("cell", 256))
	cells = int(m.get("cells", 16))
	n = int(cell) + 1
	sea_level = float(m.get("sea_level", 0.0))
	var c: Variant = m.get("core", {})
	if c is Dictionary:
		var cd: Dictionary = c
		var cn := float(cd.get("n", 833))
		core = Rect2(float(cd.get("x0", -424.0)), float(cd.get("z0", -441.0)), cn - 1.0, cn - 1.0)
	var f := FileAccess.open(data_dir.path_join("overview.bin"), FileAccess.READ)
	if f == null:
		return false
	if f.get_length() < 20 or f.get_buffer(4).get_string_from_ascii() != "WOV1":
		push_warning("World overview.bin has a bad header")
		return false
	ov_n = int(f.get_32())
	ov_x0 = f.get_float()
	ov_z0 = f.get_float()
	ov_step = f.get_float()
	var nn := ov_n * ov_n
	ov_heights = f.get_buffer(nn * 4).to_float32_array()
	ov_mask = f.get_buffer(nn * 4)
	if ov_n < 2 or ov_heights.size() != nn or ov_mask.size() != nn * 4:
		push_warning("World overview.bin has the wrong size")
		return false
	meta = m
	_cache.clear()
	_stamp.clear()
	ok = true
	return true


# ------------------------------------------------------------ geometry

func cell_of(x: float, z: float) -> Vector2i:
	return Vector2i(clampi(floori((x - x0) / cell), 0, cells - 1), clampi(floori((z - z0) / cell), 0, cells - 1))


func cell_origin(key: Vector2i) -> Vector2:
	return Vector2(x0 + float(key.x) * cell, z0 + float(key.y) * cell)


func cell_centre(key: Vector2i) -> Vector2:
	return cell_origin(key) + Vector2(cell, cell) * 0.5


func in_square(x: float, z: float) -> bool:
	return x >= x0 and z >= z0 and x <= x0 + cell * cells and z <= z0 + cell * cells


func in_core(x: float, z: float) -> bool:
	return x >= core.position.x and z >= core.position.y and x <= core.end.x and z <= core.end.y


# Inside the 4096 m square and not in the core zone.
func covers(x: float, z: float) -> bool:
	return ok and in_square(x, z) and not in_core(x, z)


# The whole cell lies in the core: never built.
func cell_in_core(key: Vector2i) -> bool:
	return core.encloses(Rect2(cell_origin(key), Vector2(cell, cell)))


# The core in this cell's sample-index units (1 m, relative to the cell
# origin), or an empty Rect2 when the cell doesn't touch it.
func core_local(key: Vector2i) -> Rect2:
	var r := Rect2(core.position - cell_origin(key), core.size)
	if not r.intersects(Rect2(0.0, 0.0, cell, cell)):
		return Rect2()
	return r


# The core in overview sample-index units.
func core_overview() -> Rect2:
	return Rect2((core.position - Vector2(ov_x0, ov_z0)) / ov_step, core.size / ov_step)


# ------------------------------------------------------------ sampling

# Triangle-split bilinear, the HeightMapShape3D split (see RealismMountains).
static func tri_height(hs: PackedFloat32Array, gn: int, fx: float, fz: float) -> float:
	fx = clampf(fx, 0.0, float(gn - 1) - 0.0001)
	fz = clampf(fz, 0.0, float(gn - 1) - 0.0001)
	var ix := int(fx)
	var iz := int(fz)
	var u := fx - float(ix)
	var v := fz - float(iz)
	var i := iz * gn + ix
	var h00 := hs[i]
	var h10 := hs[i + 1]
	var h01 := hs[i + gn]
	if u + v <= 1.0:
		return h00 + (h10 - h00) * u + (h01 - h00) * v
	var h11 := hs[i + gn + 1]
	return h11 + (h01 - h11) * (1.0 - u) + (h10 - h11) * (1.0 - v)


func overview_height(x: float, z: float) -> float:
	return tri_height(ov_heights, ov_n, (x - ov_x0) / ov_step, (z - ov_z0) / ov_step)


func height(x: float, z: float) -> float:
	if not ok:
		return 0.0
	var key := cell_of(x, z)
	if _cache.has(key):
		var d: Dictionary = _cache[key]
		var o := cell_origin(key)
		return tri_height(d.heights, n, x - o.x, z - o.y)
	return overview_height(x, z)


# 8 channels (see the brief's mask table), nearest sample.
func mask_at(x: float, z: float) -> PackedByteArray:
	if not ok:
		return PackedByteArray([0, 0, 0, 0, 0, 0, 0, 0])
	var key := cell_of(x, z)
	if _cache.has(key):
		var d: Dictionary = _cache[key]
		var o := cell_origin(key)
		var i := clampi(int(round(x - o.x)), 0, n - 1)
		var j := clampi(int(round(z - o.y)), 0, n - 1)
		var k := (j * n + i) * 8
		var mask: PackedByteArray = d.mask
		return mask.slice(k, k + 8)
	return _overview_mask8(x, z)


func _overview_mask8(x: float, z: float) -> PackedByteArray:
	var i := clampi(int(round((x - ov_x0) / ov_step)), 0, ov_n - 1)
	var j := clampi(int(round((z - ov_z0) / ov_step)), 0, ov_n - 1)
	var k := (j * ov_n + i) * 4
	return PackedByteArray([ov_mask[k], 0, ov_mask[k + 1], ov_mask[k + 2], 0, 0, ov_mask[k + 3], 0])


# Metres to the waterline (0 at and below it), bilinear. Uncached cells
# estimate from the overview: 0 under water, 255 (far) above it.
func shore_at(x: float, z: float) -> float:
	if not ok:
		return 255.0
	var key := cell_of(x, z)
	if not _cache.has(key):
		return 0.0 if overview_height(x, z) <= sea_level else 255.0
	var d: Dictionary = _cache[key]
	var s: PackedByteArray = d.shore
	var o := cell_origin(key)
	var fx := clampf(x - o.x, 0.0, float(n - 1) - 0.0001)
	var fz := clampf(z - o.y, 0.0, float(n - 1) - 0.0001)
	var ix := int(fx)
	var iz := int(fz)
	var u := fx - float(ix)
	var v := fz - float(iz)
	var i := iz * n + ix
	var a := lerpf(float(s[i]), float(s[i + 1]), u)
	var b := lerpf(float(s[i + n]), float(s[i + n + 1]), u)
	return lerpf(a, b, v)


# ------------------------------------------------------------ cell cache

func cell_path(key: Vector2i) -> String:
	return data_dir.path_join("cells/c_%d_%d.bin" % [key.x, key.y])


func is_cached(key: Vector2i) -> bool:
	return _cache.has(key)


# {heights: PackedFloat32Array, mask: PackedByteArray, shore: PackedByteArray,
#  scatter: PackedFloat32Array, n: int, synthetic: bool}. Sync-loads (file, or
# the overview when the file is missing/bad) and keeps it in the LRU (120).
func cell_data(key: Vector2i) -> Dictionary:
	if not ok or key.x < 0 or key.y < 0 or key.x >= cells or key.y >= cells:
		return {}
	if _cache.has(key):
		_touch(key)
		return _cache[key]
	var d := load_cell(key)
	put_cell(key, d)
	return d


func put_cell(key: Vector2i, d: Dictionary) -> void:
	if d.is_empty():
		return
	_cache[key] = d
	_touch(key)
	while _cache.size() > LRU_SIZE:
		var oldest := Vector2i(-1, -1)
		var best := 1 << 62
		for k: Vector2i in _cache:
			if _pinned.has(k):
				continue
			var s: int = _stamp.get(k, 0)
			if s < best:
				best = s
				oldest = k
		if oldest.x < 0:
			break # everything pinned
		_cache.erase(oldest)
		_stamp.erase(oldest)


func pin(key: Vector2i, on: bool) -> void:
	if on:
		_pinned[key] = true
	else:
		_pinned.erase(key)


func _touch(key: Vector2i) -> void:
	_tick += 1
	_stamp[key] = _tick


# Thread-safe: the cell file, else a cell synthesised from the overview (so a
# missing / half-written file still gives ground that matches height()).
func load_cell(key: Vector2i) -> Dictionary:
	var d := read_cell(cell_path(key), n)
	if d.is_empty():
		d = synth_cell(key)
	return d


static func _s32(v: int) -> int:
	return v - 4294967296 if v >= 2147483648 else v


# Parses one c_<cx>_<cz>.bin; {} when missing, truncated or malformed.
static func read_cell(path: String, expect_n: int) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 24:
		return {}
	if f.get_buffer(4).get_string_from_ascii() != "WCL1":
		return {}
	var version := int(f.get_32())
	var cx := _s32(int(f.get_32()))
	var cz := _s32(int(f.get_32()))
	var cn := int(f.get_32())
	if version != 1 or cn != expect_n:
		return {}
	var nn := cn * cn
	if f.get_length() < 24 + nn * 13 + 4:
		return {}
	var heights := f.get_buffer(nn * 4).to_float32_array()
	var mask := f.get_buffer(nn * 8)
	var shore := f.get_buffer(nn)
	var count := int(f.get_32())
	var scatter := PackedFloat32Array()
	if count > 0:
		scatter = f.get_buffer(count * 32).to_float32_array()
	if heights.size() != nn or mask.size() != nn * 8 or shore.size() != nn or scatter.size() != count * 8:
		return {}
	return {"heights": heights, "mask": mask, "shore": shore, "scatter": scatter, "n": cn, "cx": cx, "cz": cz, "synthetic": false}


# A cell from the overview alone: heights on the overview's triangle-split
# surface (so the 1 m re-triangulation reproduces it exactly), nearest
# overview mask, shore 0/255, no scatter.
func synth_cell(key: Vector2i) -> Dictionary:
	if ov_n < 2:
		return {}
	var nn := n * n
	var heights := PackedFloat32Array()
	heights.resize(nn)
	var mask := PackedByteArray()
	mask.resize(nn * 8)
	var shore := PackedByteArray()
	shore.resize(nn)
	var o := cell_origin(key)
	var fx0 := (o.x - ov_x0) / ov_step
	var fz0 := (o.y - ov_z0) / ov_step
	var inv := 1.0 / ov_step
	for j in n:
		var fz := fz0 + float(j) * inv
		var mj := clampi(int(round(fz)), 0, ov_n - 1) * ov_n
		for i in n:
			var fx := fx0 + float(i) * inv
			var k := j * n + i
			var h := tri_height(ov_heights, ov_n, fx, fz)
			heights[k] = h
			shore[k] = 0 if h <= sea_level else 255
			var m := (mj + clampi(int(round(fx)), 0, ov_n - 1)) * 4
			var b := k * 8
			mask[b] = ov_mask[m]
			mask[b + 2] = ov_mask[m + 1]
			mask[b + 3] = ov_mask[m + 2]
			mask[b + 6] = ov_mask[m + 3]
	return {"heights": heights, "mask": mask, "shore": shore, "scatter": PackedFloat32Array(), "n": n, "cx": key.x, "cz": key.y, "synthetic": true}

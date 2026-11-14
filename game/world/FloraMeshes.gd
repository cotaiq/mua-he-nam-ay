extends RefCounted
class_name FloraMeshes
# Outer World Task 4: procedural species library for the streamed world's
# flora (trees 0-10, shrubs 20-22, tall plants 40-44) plus the Task 3 rock
# glb catalogue for rocks 30-33.
#
# Fix round 1 (realism): the palms (coconut, areca), banana, casuarina,
# bang, sao, eucalyptus and the shrubs are rebuilt here with their own
# geometry: real trunks/branches (_tube, world_flora_bark.gdshader) and
# leaves drawn procedurally on cheap strips/cards (_strip,
# world_flora_frond.gdshader: palm leaflets, needle strands, torn banana
# blades, bang leaf whorls). Bamboo, longan/mango, phuong and pine keep the
# RealismMountains builders. Rocks use the glb's own imported LOD index
# buffers (the coast scans are 0.7-1.3 M triangles at LOD0).
#
# Threading: prepare() makes every material on the main thread; build()
# only makes geometry and can run on a WorkerThreadPool task (WorldFlora
# does that). library() = prepare() + build() synchronously (tools).
#
# Library: kind -> Array of variant entries
#   {lod0: Mesh, lod1: Mesh, height: float, radius: float,
#    collider: "capsule"|"convex"|"", collider_r: float, collider_h: float,
#    mat0/mat1: Material or absent (absent = the mesh carries its own),
#    hull: PackedVector3Array (convex collider points, rocks only)}

const Geo = preload("res://RealismGeo.gd")
const RealismMountainsScript = preload("res://RealismMountains.gd")
const FoliageCards = preload("res://game/FoliageCards.gd")

const VARIANTS := 4 # default variants per tree species (brief: 3-5)
const TREE_VARIANTS := {9: 5, 1: 4, 2: 4, 10: 4, 4: 4, 5: 4, 7: 4}
const ROCK_DIR := "res://assets/thirdparty/polyhaven/rocks/"
const ROCK_SETS := {
	30: ["boulder_01", "rock_07", "rock_09"], # boulder
	31: ["rock_face_01", "rock_face_02", "mountainside"], # outcrop
	32: ["coast_rocks_01", "coast_rocks_02", "coastal_cliff_01"], # beach rock
	33: ["coast_land_rocks_02", "rock_09", "rock_07"], # pebble cluster (smaller reuse)
}
const ROCK_LOD0_TRIS := 7000
const ROCK_LOD1_TRIS := 1200
const TREE_NAMES := {
	0: "bamboo", 1: "banana", 2: "areca", 3: "longan", 4: "bang", 5: "sao",
	6: "phuong", 7: "eucalyptus", 8: "pine", 9: "coconut", 10: "casuarina",
}
const SHRUB_NAMES := {20: "shrub", 21: "hedge", 22: "coastal_shrub"}
const PLANT_NAMES := {40: "tall_grass", 41: "wildflowers", 42: "reeds", 43: "dune_grass", 44: "lotus"}

# frond shader modes (world_flora_frond.gdshader)
const M_PALM := 0
const M_NEEDLE := 1
const M_BANANA := 2
const M_ROSETTE := 3

var game # SceneRebuilder
var mountains: RealismMountainsScript
var realism # Realism.gd (game.realism)
var leaf_mat: Material
var leaf_mat_green: Material # the same leaves without the many-coloured palette (pine, casuarina, bamboo, shrubs)
var frond_mat: Material
var _mats: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _lib: Dictionary = {}
var _built := false
var _prepared := false


func setup(g, m) -> FloraMeshes:
	game = g
	mountains = m
	realism = g.realism if g != null else null
	return self


static func variant_count(kind: int) -> int:
	if TREE_NAMES.has(kind):
		return int(TREE_VARIANTS.get(kind, VARIANTS))
	if SHRUB_NAMES.has(kind) or PLANT_NAMES.has(kind):
		return 3
	if ROCK_SETS.has(kind):
		var names: Array = ROCK_SETS[kind]
		return names.size()
	return 0


func library() -> Dictionary:
	if not _built:
		prepare()
		build()
	return _lib


func is_built() -> bool:
	return _built


# Main thread: every Material (Realism's material caches aren't thread-safe).
func prepare() -> void:
	if _prepared:
		return
	_prepared = true
	leaf_mat = _flora_leaf_material()
	leaf_mat_green = _flora_leaf_material()
	(leaf_mat_green as ShaderMaterial).set_shader_parameter("use_palette", false)
	frond_mat = _frond_material()
	_mats["coconut"] = _bark_material(0.13, 0.42, 0.35, Color(0, 0, 0), 0.0, 0.9)
	_mats["areca"] = _bark_material(0.11, 0.55, 0.2, Color(0, 0, 0), 0.0, 0.7)
	_mats["banana"] = _bark_material(0.0, 0.0, 0.55, Color(0, 0, 0), 0.0, 0.6)
	_mats["furrowed"] = _bark_material(0.0, 0.0, 0.75, Color(0, 0, 0), 0.0, 0.92)
	_mats["smooth"] = _bark_material(0.0, 0.0, 0.35, Color(0, 0, 0), 0.0, 0.85)
	_mats["eucalyptus"] = _bark_material(0.0, 0.0, 0.3, Color(0.62, 0.5, 0.36), 0.7, 0.75)
	_mats["canopy_bark"] = _bark(Color(0.4, 0.32, 0.24))
	_mats["phuong_bark"] = _bark(Color(0.42, 0.34, 0.24))
	_mats["pine_bark"] = _bark(Color(0.35, 0.28, 0.2))
	if realism != null:
		_mats["culm"] = realism._surface({"base": Color(0.46, 0.56, 0.24), "top": realism.WOOD, "side": realism.WOOD, "tint": 0.85, "object_space": true, "tile": 0.6, "normal": 0.8})
	else:
		_mats["culm"] = StandardMaterial3D.new()
	for kind in PLANT_NAMES.keys():
		var pc := _plant_colour(kind)
		_mats["plant_%d" % kind] = _flora_plant_material(pc[0], pc[1])
	for kind in ROCK_SETS.keys():
		_mats["rock_%d" % kind] = _rock_flat_material(kind)


# Geometry only (safe on a worker thread once prepare() ran).
func build() -> void:
	if _built:
		return
	for kind in TREE_NAMES.keys():
		var arr := []
		for v in variant_count(kind):
			arr.append(_build_tree(kind, v))
		_lib[kind] = arr
	for kind in SHRUB_NAMES.keys():
		var arr2 := []
		for v in 3:
			arr2.append(_build_shrub(kind, v))
		_lib[kind] = arr2
	for kind in ROCK_SETS.keys():
		var arr3 := []
		var names: Array = ROCK_SETS[kind]
		for v in names.size():
			arr3.append(_build_rock(kind, v, String(names[v])))
		_lib[kind] = arr3
	for kind in PLANT_NAMES.keys():
		var arr4 := []
		for v in 3:
			arr4.append(_build_plant(kind, v))
		_lib[kind] = arr4
	_built = true


# ------------------------------------------------------------ materials

func _flora_leaf_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/world_flora_foliage.gdshader")
	mat.set_shader_parameter("leaf_atlas", load("res://assets/textures/leaf_atlas.png"))
	mat.set_shader_parameter("leaf_normal", load("res://assets/textures/leaf_atlas_n.png"))
	mat.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))
	return mat


func _frond_material() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/world_flora_frond.gdshader")
	mat.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))
	return mat


func _bark_material(ring_spacing: float, ring_strength: float, streaks: float, patch: Color, patch_strength: float, rough: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/world_flora_bark.gdshader")
	mat.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))
	mat.set_shader_parameter("ring_spacing", ring_spacing)
	mat.set_shader_parameter("ring_strength", ring_strength)
	mat.set_shader_parameter("streak_strength", streaks)
	mat.set_shader_parameter("patch_color", patch)
	mat.set_shader_parameter("patch_strength", patch_strength)
	mat.set_shader_parameter("rough", rough)
	return mat


func _flora_plant_material(colour: Color, height_m: float) -> ShaderMaterial:
	var pm := ShaderMaterial.new()
	pm.shader = load("res://shaders/world_flora_plant.gdshader")
	if realism != null:
		pm.set_shader_parameter("noise_tex", realism.noise_tex)
	else:
		pm.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))
	pm.set_shader_parameter("base_color", colour)
	pm.set_shader_parameter("plant_height", height_m)
	pm.set_shader_parameter("plant_base", 0.0)
	pm.set_shader_parameter("wind_strength", 0.1)
	return pm


func _bark(colour: Color) -> Material:
	if realism != null:
		return realism._bark(colour)
	return StandardMaterial3D.new()


func _rock_flat_material(kind: int) -> Material:
	var colour := Color(0.55, 0.53, 0.5)
	if kind == 32 or kind == 33:
		colour = Color(0.62, 0.58, 0.5)
	if realism != null:
		return realism._surface({"base": colour, "top": realism.ROCK, "side": realism.ROCK, "tint": 0.5, "normal": 1.6, "tile": 2.5, "macro": 0.3})
	var sm := StandardMaterial3D.new()
	sm.albedo_color = colour
	return sm


# ------------------------------------------------------------ geometry helpers

func _mb() -> Dictionary:
	return {"pos": PackedVector3Array(), "nrm": PackedVector3Array(), "col": PackedColorArray(), "uv": PackedVector2Array(), "uv2": PackedVector2Array(), "idx": PackedInt32Array()}


func _mb_arrays(mb: Dictionary) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = mb.pos
	arrays[Mesh.ARRAY_NORMAL] = mb.nrm
	arrays[Mesh.ARRAY_COLOR] = mb.col
	arrays[Mesh.ARRAY_TEX_UV] = mb.uv
	var uv2: PackedVector2Array = mb.uv2
	if uv2.size() == (mb.pos as PackedVector3Array).size() and not uv2.is_empty():
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = mb.idx
	return arrays


# Mesh with a wood surface (0) and a leaf surface (1). `leaves` is either an
# _mb() dict (frond shader) or a FoliageCards.geo_new() dict (atlas cards).
func _two(wood: Dictionary, wood_mat: Material, leaves: Dictionary, lmat: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if not (wood.idx as PackedInt32Array).is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _mb_arrays(wood))
		mesh.surface_set_material(mesh.get_surface_count() - 1, wood_mat)
	if not (leaves.idx as PackedInt32Array).is_empty():
		var arrays: Array
		if leaves.has("uv2"):
			arrays = _mb_arrays(leaves)
		else:
			arrays = []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = leaves.pos
			arrays[Mesh.ARRAY_NORMAL] = leaves.nrm
			arrays[Mesh.ARRAY_COLOR] = leaves.col
			arrays[Mesh.ARRAY_TEX_UV] = leaves.uv
			arrays[Mesh.ARRAY_INDEX] = leaves.idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, lmat)
	return mesh


# Generalised tube along a polyline (parallel-transport frame). UV.x runs
# around, UV.y is metres along (+v_start); COLOR.a = ring mask.
func _tube(mb: Dictionary, pts: Array, radii: Array, sides: int, col: Color, ring_mask: float, v_start: float = 0.0) -> void:
	var n := pts.size()
	if n < 2:
		return
	var p0: Vector3 = pts[0]
	var p1: Vector3 = pts[1]
	var t0 := (p1 - p0).normalized()
	var ref := Vector3.RIGHT if absf(t0.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
	var a := t0.cross(ref).normalized()
	var base: int = (mb.pos as PackedVector3Array).size()
	var v := v_start
	var c := Color(col.r, col.g, col.b, ring_mask)
	for i in n:
		var pi: Vector3 = pts[i]
		var t: Vector3
		if i == 0:
			t = t0
		elif i == n - 1:
			t = (pi - (pts[i - 1] as Vector3)).normalized()
		else:
			t = ((pts[i + 1] as Vector3) - (pts[i - 1] as Vector3)).normalized()
		a = (a - t * a.dot(t)).normalized()
		var b := t.cross(a)
		if i > 0:
			v += pi.distance_to(pts[i - 1])
		var r: float = radii[i]
		for s in sides + 1:
			var ang := TAU * float(s) / sides
			var d := a * cos(ang) + b * sin(ang)
			mb.pos.append(pi + d * r)
			mb.nrm.append(d)
			mb.col.append(c)
			mb.uv.append(Vector2(float(s) / sides, v))
	for i in n - 1:
		for s in sides:
			var i0 := base + i * (sides + 1) + s
			var i1 := i0 + 1
			var i2 := i0 + sides + 1
			var i3 := i2 + 1
			mb.idx.append_array([i0, i2, i1, i1, i2, i3])


# Low-poly ellipsoid (fruit, buds), outward normals.
func _blob(mb: Dictionary, c: Vector3, r: Vector3, col: Color, seg: int = 7, rows: int = 5) -> void:
	var base: int = (mb.pos as PackedVector3Array).size()
	var cc := Color(col.r, col.g, col.b, 0.0)
	for j in rows + 1:
		var phi := PI * float(j) / rows
		for i in seg + 1:
			var th := TAU * float(i) / seg
			var d := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			mb.pos.append(c + d * r)
			mb.nrm.append(d)
			mb.col.append(cc)
			mb.uv.append(Vector2(float(i) / seg, phi * r.y))
	for j in rows:
		for i in seg:
			var i0 := base + j * (seg + 1) + i
			var i1 := i0 + 1
			var i2 := i0 + seg + 1
			var i3 := i2 + 1
			mb.idx.append_array([i0, i1, i2, i1, i3, i2])


# A leaf strip: rows of across-points (index 0 = rachis/midrib). UV.x runs
# 0..1 across, UV.y = the row's v. Normals from the surface, flipped toward
# `up_ref`. COLOR.a = the row's sway weight.
func _strip(mb: Dictionary, rows: Array, col: Color, uv2: Vector2, up_ref: Vector3) -> void:
	var nr := rows.size()
	if nr < 2:
		return
	var na: int = (rows[0][0] as Array).size()
	var base: int = (mb.pos as PackedVector3Array).size()
	for i in nr:
		var pts: Array = rows[i][0]
		var prev_pts: Array = rows[maxi(i - 1, 0)][0]
		var next_pts: Array = rows[mini(i + 1, nr - 1)][0]
		var v: float = rows[i][1]
		var sway: float = rows[i][2]
		for j in na:
			var p: Vector3 = pts[j]
			var along: Vector3 = (next_pts[j] as Vector3) - (prev_pts[j] as Vector3)
			var across: Vector3 = (pts[mini(j + 1, na - 1)] as Vector3) - (pts[maxi(j - 1, 0)] as Vector3)
			var n := along.cross(across)
			if n.length_squared() < 1e-10:
				n = up_ref
			n = n.normalized()
			if n.dot(up_ref) < 0.0:
				n = -n
			mb.pos.append(p)
			mb.nrm.append(n)
			mb.col.append(Color(col.r, col.g, col.b, sway))
			mb.uv.append(Vector2(float(j) / float(na - 1), v))
			mb.uv2.append(uv2)
	for i in nr - 1:
		for j in na - 1:
			var i0 := base + i * na + j
			var i1 := i0 + 1
			var i2 := i0 + na
			var i3 := i2 + 1
			mb.idx.append_array([i0, i2, i1, i1, i2, i3])


# A flat card (rosette / needle spray) centred at p with axes ax (UV.x) and ay (UV.y).
func _quad(mb: Dictionary, p: Vector3, ax: Vector3, ay: Vector3, col: Color, uv2: Vector2, sway_top: float, sway_bottom: float) -> void:
	var n := ax.cross(ay).normalized()
	if n.y < 0.0:
		n = -n
	var rows := [
		[[p - ax * 0.5 - ay * 0.5, p + ax * 0.5 - ay * 0.5], 0.0, sway_top],
		[[p - ax * 0.5 + ay * 0.5, p + ax * 0.5 + ay * 0.5], 1.0, sway_bottom],
	]
	_strip(mb, rows, col, uv2, n)


func _uv2(mode: int, dry: float, prm: int, seed: float) -> Vector2:
	return Vector2(float(mode) + clampf(dry, 0.0, 0.998), float(prm) + clampf(seed, 0.0, 0.998))


# The same atlas leaf card as SceneRebuilder._card (kept local so the
# geometry pass never calls into the scene from a worker thread).
func _card(g: Dictionary, p: Vector3, normal: Vector3, facing: Vector3, spin: float, size: float, cell: int, tint: Color, depth: float) -> void:
	var tangent := facing.cross(Vector3.UP)
	if tangent.length_squared() < 0.01:
		tangent = facing.cross(Vector3.RIGHT)
	tangent = tangent.normalized().rotated(facing.normalized(), spin)
	var bitangent := tangent.cross(facing).normalized()
	var base: int = (g.pos as PackedVector3Array).size()
	var o := Vector2(float(cell % 2) * 0.5, float(cell / 2) * 0.5)
	var c := Color(tint.r, tint.g, tint.b, depth)
	for corner: Vector2 in [Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
		g.pos.append(p + (tangent * corner.x + bitangent * corner.y) * size)
		g.nrm.append(normal)
		g.col.append(c)
		g.uv.append(o + Vector2(corner.x + 0.5, 0.5 - corner.y) * 0.5)
	g.idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


func _cards() -> Dictionary:
	return {"pos": PackedVector3Array(), "col": PackedColorArray(), "idx": PackedInt32Array(), "nrm": PackedVector3Array(), "uv": PackedVector2Array()}


# A dense atlas-card crown lobe: cards on an ellipsoid shell (r 0.55..1)
# facing out, so the silhouette reads solid, not as loose floating cards.
func _lobe(g: Dictionary, c: Vector3, half: Vector3, count: int, cells: Array, t_lo: Color, t_hi: Color, size_lo: float, size_hi: float, floor_y: float = -INF) -> void:
	for i in count:
		var th := _rng.randf() * TAU
		var cp := _rng.randf_range(-1.0, 1.0)
		var sp := sqrt(1.0 - cp * cp)
		var r := pow(_rng.randf(), 0.35) * 0.45 + 0.55
		var local := Vector3(sp * cos(th), cp, sp * sin(th)) * r
		var p := c + local * half
		if p.y < floor_y:
			p.y = floor_y + _rng.randf() * 0.1
		var normal := (local.normalized() + Vector3(0.0, 0.45, 0.0)).normalized()
		var facing := (normal + Vector3(_rng.randf_range(-0.5, 0.5), _rng.randf_range(-0.3, 0.5), _rng.randf_range(-0.5, 0.5))).normalized()
		var cell: int = cells[_rng.randi() % cells.size()]
		_card(g, p, normal, facing, _rng.randf() * TAU, _rng.randf_range(size_lo, size_hi), cell, t_lo.lerp(t_hi, _rng.randf()), clampf(r, 0.3, 1.0))


# LOD1 of an atlas-card tree: every `keep`-th card, grown to fill the gaps.
func _decimate_cards(mesh: ArrayMesh, keep: int, grow: float) -> ArrayMesh:
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		var pos: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var is_cards := s == mesh.get_surface_count() - 1 and (s > 0 or mesh.get_surface_count() == 1) and idx.size() == pos.size() / 4 * 6 and pos.size() % 4 == 0
		if is_cards:
			var nrm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var col: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var uv2_in = arr[Mesh.ARRAY_TEX_UV2] # FoliageCards' crown palette pick, when present
			var w2 := PackedVector2Array()
			var p2 := PackedVector3Array()
			var n2 := PackedVector3Array()
			var c2 := PackedColorArray()
			var u2 := PackedVector2Array()
			var i2 := PackedInt32Array()
			var quads := pos.size() / 4
			for q in quads:
				if q % keep != 0:
					continue
				var b := q * 4
				var ctr := (pos[b] + pos[b + 1] + pos[b + 2] + pos[b + 3]) * 0.25
				var nb := p2.size()
				for k in 4:
					p2.append(ctr + (pos[b + k] - ctr) * grow)
					n2.append(nrm[b + k])
					c2.append(col[b + k])
					u2.append(uv[b + k])
					if uv2_in is PackedVector2Array:
						w2.append((uv2_in as PackedVector2Array)[b + k])
				i2.append_array([nb, nb + 1, nb + 2, nb, nb + 2, nb + 3])
			arr[Mesh.ARRAY_VERTEX] = p2
			arr[Mesh.ARRAY_NORMAL] = n2
			arr[Mesh.ARRAY_COLOR] = c2
			arr[Mesh.ARRAY_TEX_UV] = u2
			if uv2_in is PackedVector2Array:
				arr[Mesh.ARRAY_TEX_UV2] = w2
			arr[Mesh.ARRAY_INDEX] = i2
			arr[Mesh.ARRAY_TANGENT] = null
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(s, mesh.surface_get_material(s))
	return out


func _entry(lod0: Mesh, lod1: Mesh, height: float, radius: float, collider: String, cr: float, ch: float) -> Dictionary:
	return {"lod0": lod0, "lod1": lod1, "height": height, "radius": radius, "collider": collider, "collider_r": cr, "collider_h": ch}


func _hsv_jit(c: Color, h: float, s: float, v: float) -> Color:
	return Color.from_hsv(fposmod(c.h + _rng.randf_range(-h, h), 1.0), clampf(c.s * (1.0 + _rng.randf_range(-s, s)), 0.0, 1.0), clampf(c.v * (1.0 + _rng.randf_range(-v, v)), 0.0, 1.0))


# ------------------------------------------------------------ trees 0-10

func _build_tree(kind: int, variant: int) -> Dictionary:
	var seed := kind * 131 + variant * 97 + 11
	match kind:
		0: return _t_bamboo(seed, variant)
		1: return _t_banana(seed, variant)
		2: return _t_areca(seed, variant)
		3: return _t_canopy(seed, variant, 7.5, 3.6)
		4: return _t_bang(seed, variant)
		5: return _t_sao(seed, variant)
		6: return _t_phuong(seed, variant)
		7: return _t_eucalyptus(seed, variant)
		8: return _t_pine(seed, variant)
		9: return _t_coconut(seed, variant)
		10: return _t_casuarina(seed, variant)
	return {}


func randf_variant(seed: int, lo: float, hi: float) -> float:
	_rng.seed = seed * 7919 + 3
	return _rng.randf_range(lo, hi)


# --- kept species (reviewed good): RealismMountains builders

func _t_bamboo(seed: int, variant: int) -> Dictionary:
	var mesh: ArrayMesh = mountains._bamboo_mesh(seed + variant * 3, null, leaf_mat_green)
	mesh.surface_set_material(0, _mats["culm"])
	var lod1 := _decimate_cards(mesh, 2, 1.35)
	return _entry(mesh, lod1, 8.0, 1.0, "capsule", 0.5, 3.0)


func _t_canopy(seed: int, variant: int, h: float, spread: float) -> Dictionary:
	var height_m := h * randf_variant(seed, 0.85, 1.2)
	var mesh: ArrayMesh = mountains._canopy_mesh(seed + variant * 5, _mats["canopy_bark"], leaf_mat, height_m, spread)
	var lod1 := _decimate_cards(mesh, 2, 1.35)
	return _entry(mesh, lod1, height_m, spread, "capsule", 0.22 * height_m / h, minf(height_m * 0.7, 4.0))


func _t_pine(seed: int, variant: int) -> Dictionary:
	var height_m := 9.0 + variant * 2.2
	var mesh: ArrayMesh = mountains._pine_mesh(seed + variant * 3, _mats["pine_bark"], leaf_mat_green, height_m)
	var lod1 := _decimate_cards(mesh, 2, 1.35)
	return _entry(mesh, lod1, height_m, height_m * 0.16, "capsule", 0.18, 4.0)


func _t_phuong(seed: int, variant: int) -> Dictionary:
	var flower := variant == VARIANTS - 1
	_rng.seed = seed + variant * 29
	var height_m := _rng.randf_range(7.0, 10.0)
	var lean := Vector3(_rng.randf_range(-0.4, 0.4), 0.0, _rng.randf_range(-0.4, 0.4))
	var trunk: Array = mountains._trunk_arrays(height_m * 0.55, 0.26, 0.11, lean)
	var g: Dictionary = FoliageCards.geo_new()
	var top := lean + Vector3(0.0, height_m * 0.55, 0.0)
	var spread := height_m * 0.6
	var tint := Color(0.85, 0.2, 0.15) if flower else Color(0.32, 0.48, 0.18)
	for lobe in 3:
		var a := TAU * float(lobe) / 3.0 + _rng.randf_range(-0.2, 0.2)
		var c := top + Vector3(cos(a) * spread * 0.5, spread * 0.1, sin(a) * spread * 0.5)
		FoliageCards.grow(g, {"x": c.x, "y": c.y, "z": c.z, "sx": spread * 0.75, "sy": spread * 0.3, "sz": spread * 0.75}, float(seed + lobe), 0.85)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trunk)
	mesh.surface_set_material(0, _mats["phuong_bark"])
	var leaf_mesh: ArrayMesh = FoliageCards.build_leaf_mesh(g)
	if leaf_mesh != null:
		var arrs := leaf_mesh.surface_get_arrays(0)
		if flower:
			var col: PackedColorArray = arrs[Mesh.ARRAY_COLOR]
			for i in col.size():
				col[i] = col[i].lerp(tint, 0.6)
			arrs[Mesh.ARRAY_COLOR] = col
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs)
		mesh.surface_set_material(1, leaf_mat)
	var lod1 := _decimate_cards(mesh, 2, 1.35)
	return _entry(mesh, lod1, height_m, spread, "capsule", 0.24, minf(height_m * 0.6, 4.0))


# --- palms (coconut 9, areca 2): one shared frond generator

# One pinnate palm frond: a rachis arching out and down, and two leaflet
# halves hanging off it in a V (drawn by the frond shader, mode 0).
func _palm_frond(mb: Dictionary, base: Vector3, azim: float, elev: float, length: float, width: float, droop: float, fold: float, segs: int, col: Color, dry: float, leaflets: int, seed: float) -> void:
	var heading := Vector3(cos(azim), 0.0, sin(azim))
	var side := Vector3(-heading.z, 0.0, heading.x)
	var twist := _rng.randf_range(-0.25, 0.25)
	var p := base
	var ds := length / segs
	var halves := [[], []]
	for i in segs + 1:
		var t := float(i) / segs
		var pitch := elev - droop * pow(t, 1.45)
		var dir := (heading * cos(pitch) + Vector3.UP * sin(pitch)).normalized()
		if i > 0:
			p += dir * ds
		var up_l := side.cross(dir).normalized()
		var env := 0.0
		if t > 0.1:
			env = pow(sin(PI * clampf((t - 0.08) / 0.94, 0.0, 1.0)), 0.6) * (1.0 - 0.25 * t)
		var w := maxf(width * env, 0.045)
		var f := fold + dry * 0.6 + t * 0.35
		var sway := clampf(t * 1.1, 0.0, 1.0)
		for h in 2:
			var k := -1.0 if h == 0 else 1.0
			var roll := twist * k
			var ld := (side * k * cos(f + roll) - up_l * sin(f + roll)).normalized()
			var pts := [p, p + ld * w * 0.5 - up_l * w * 0.05, p + ld * w - up_l * w * (0.16 + dry * 0.25)]
			(halves[h] as Array).append([pts, t, sway])
	var uv2 := _uv2(M_PALM, dry, leaflets, fposmod(seed, 1.0))
	for h in 2:
		_strip(mb, halves[h], col, uv2, Vector3.UP)


# Palm trunk: gently curved, base swelling, ring scars (bark shader).
func _palm_trunk(mb: Dictionary, height_m: float, r_base: float, r_top: float, lean_dir: Vector3, bend: float, sides: int, steps: int, col: Color) -> Vector3:
	var pts := []
	var radii := []
	var wob := Vector3(-lean_dir.z, 0.0, lean_dir.x) * _rng.randf_range(-0.25, 0.25)
	for i in steps + 1:
		var t := float(i) / steps
		var off := lean_dir * bend * pow(t, 1.6) + wob * sin(t * PI) * bend
		pts.append(off + Vector3(0.0, t * (height_m + 0.5) - 0.5, 0.0))
		var r := lerpf(r_base, r_top, pow(t, 0.6)) + r_base * 0.55 * pow(1.0 - t, 9.0)
		radii.append(r)
	_tube(mb, pts, radii, sides, col, 1.0)
	return pts[steps]


func _t_coconut(seed: int, variant: int) -> Dictionary:
	var lod0 := _coconut(seed, variant, 1.0)
	var lod1 := _coconut(seed, variant, 0.0)
	return _entry(lod0[0], lod1[0], lod0[1], 5.0, "capsule", 0.2, 4.0)


func _coconut(seed: int, variant: int, q: float) -> Array:
	_rng.seed = seed + variant * 37
	var heights := [9.5, 13.0, 16.5, 19.0, 11.0]
	var bends := [0.9, 2.4, 1.4, 3.6, 0.35]
	var height_m: float = heights[variant % 5] * _rng.randf_range(0.93, 1.07)
	var bend: float = bends[variant % 5] * _rng.randf_range(0.85, 1.15)
	var la := _rng.randf() * TAU
	var lean_dir := Vector3(cos(la), 0.0, sin(la))
	var wood := _mb()
	var bark_col := _hsv_jit(Color(0.56, 0.53, 0.48), 0.02, 0.15, 0.08)
	var top := _palm_trunk(wood, height_m, 0.24, 0.15, lean_dir, bend, 10 if q > 0.5 else 6, 16 if q > 0.5 else 7, bark_col)
	# crown boot: fibrous frond bases just under the crown
	var boot_col := Color(0.42, 0.36, 0.26)
	_tube(wood, [top - Vector3(0, 0.55, 0), top - Vector3(0, 0.1, 0), top + Vector3(0, 0.35, 0)], [0.2, 0.25, 0.14], 8 if q > 0.5 else 5, boot_col, 0.0)
	var crown := top + Vector3(0, 0.2, 0)
	# coconuts: 2-3 bunches under the crown
	var bunches := 2 + _rng.randi() % 2
	for b in bunches:
		var ba := _rng.randf() * TAU
		var bc := crown + Vector3(cos(ba) * 0.32, -0.55, sin(ba) * 0.32)
		var nuts := (5 + _rng.randi() % 6) if q > 0.5 else 3
		var nut_col := [Color(0.38, 0.46, 0.16), Color(0.55, 0.5, 0.2), Color(0.45, 0.33, 0.18)][_rng.randi() % 3] as Color
		for n in nuts:
			var o := Vector3(_rng.randf_range(-0.22, 0.22), _rng.randf_range(-0.25, 0.1), _rng.randf_range(-0.22, 0.22))
			var r := _rng.randf_range(0.13, 0.17)
			_blob(wood, bc + o, Vector3(r, r * 1.12, r), _hsv_jit(nut_col, 0.02, 0.1, 0.1), 7 if q > 0.5 else 5, 5 if q > 0.5 else 3)
	var leaves := _mb()
	var fronds := (20 + _rng.randi() % 6) if q > 0.5 else 12
	var segs := 16 if q > 0.5 else 7
	var golden := 2.39996
	var a0 := _rng.randf() * TAU
	var green := _hsv_jit(Color(0.42, 0.56, 0.2), 0.02, 0.12, 0.08)
	var flen := height_m * 0.33 + 1.4
	for f in fronds:
		var age := float(f) / float(fronds - 1) # 0 youngest (top), 1 oldest (lowest)
		var azim := a0 + f * golden + _rng.randf_range(-0.15, 0.15)
		var elev := lerpf(1.0, -0.3, pow(age, 0.8)) + _rng.randf_range(-0.12, 0.12)
		var length := clampf(flen, 4.0, 6.0) * _rng.randf_range(0.85, 1.08) * lerpf(0.8, 1.0, minf(age * 2.0, 1.0))
		var droop := lerpf(1.15, 1.75, age) + _rng.randf_range(-0.2, 0.2)
		var col := green.lerp(Color(0.55, 0.58, 0.28), age * 0.35 * _rng.randf())
		var base := crown + Vector3(cos(azim), 0, sin(azim)) * 0.12 - Vector3(0, age * 0.35, 0)
		_palm_frond(leaves, base, azim, elev, length, 0.95, droop, 0.8 + age * 0.3, segs, col, 0.0, 42, _rng.randf())
	# spear leaf: the unopened young frond pointing up
	var spear_a := _rng.randf() * TAU
	_palm_frond(leaves, crown + Vector3(0, 0.2, 0), spear_a, 1.45, 1.8, 0.12, 0.3, 1.2, 5, green.lightened(0.15), 0.0, 40, 0.5)
	# dead brown fronds hanging against the trunk
	var dead := (2 + _rng.randi() % 3) if q > 0.5 else 1
	for d in dead:
		var azim2 := _rng.randf() * TAU
		_palm_frond(leaves, crown - Vector3(0, 0.45, 0), azim2, -0.9 - _rng.randf() * 0.4, _rng.randf_range(3.2, 4.4), 0.55, 0.45, 1.2, segs / 2 + 2, Color(0.52, 0.4, 0.25), _rng.randf_range(0.75, 0.99), 50, _rng.randf())
	return [_two(wood, _mats["coconut"], leaves, frond_mat), height_m]


func _t_areca(seed: int, variant: int) -> Dictionary:
	var lod0 := _areca(seed, variant, 1.0)
	var lod1 := _areca(seed, variant, 0.0)
	return _entry(lod0[0], lod1[0], lod0[1], 2.4, "capsule", 0.13, 4.0)


func _areca(seed: int, variant: int, q: float) -> Array:
	_rng.seed = seed + variant * 17
	var height_m := [8.5, 11.0, 13.5, 10.0][variant % 4] as float
	height_m *= _rng.randf_range(0.94, 1.06)
	var la := _rng.randf() * TAU
	var lean_dir := Vector3(cos(la), 0.0, sin(la))
	var wood := _mb()
	var bark_col := _hsv_jit(Color(0.66, 0.65, 0.6), 0.02, 0.2, 0.06)
	var shaft_h := _rng.randf_range(1.2, 1.6)
	var trunk_h := height_m - shaft_h
	var top := _palm_trunk(wood, trunk_h, 0.13, 0.1, lean_dir, _rng.randf_range(0.05, 0.4), 8 if q > 0.5 else 5, 12 if q > 0.5 else 5, bark_col)
	# glossy green crown shaft
	var shaft_col := _hsv_jit(Color(0.36, 0.52, 0.2), 0.02, 0.1, 0.08)
	var sp := []
	var sr := []
	for i in 5:
		var t := float(i) / 4.0
		sp.append(top + Vector3(0, -0.05 + t * shaft_h, 0))
		sr.append(lerpf(0.13, 0.1, t) * (1.0 + 0.12 * sin(t * PI)))
	_tube(wood, sp, sr, 8 if q > 0.5 else 5, shaft_col, 0.0)
	var crown: Vector3 = sp[4]
	# nut bunches below the crown shaft
	if q > 0.5:
		for b in 1 + _rng.randi() % 2:
			var ba := _rng.randf() * TAU
			var bc := top + Vector3(cos(ba) * 0.18, -0.15, sin(ba) * 0.18)
			var nut := [Color(0.85, 0.5, 0.12), Color(0.45, 0.55, 0.2)][_rng.randi() % 2] as Color
			for n in 9:
				var o := Vector3(_rng.randf_range(-0.14, 0.14), _rng.randf_range(-0.35, 0.05), _rng.randf_range(-0.14, 0.14))
				_blob(wood, bc + o, Vector3(0.04, 0.05, 0.04), nut, 5, 3)
	var leaves := _mb()
	var fronds := 6 + _rng.randi() % 4
	var segs := 13 if q > 0.5 else 6
	var green := _hsv_jit(Color(0.4, 0.56, 0.22), 0.02, 0.12, 0.08)
	var a0 := _rng.randf() * TAU
	for f in fronds:
		var age := float(f) / float(fronds - 1)
		var azim := a0 + f * 2.39996 + _rng.randf_range(-0.2, 0.2)
		var elev := lerpf(1.35, 0.25, age) + _rng.randf_range(-0.1, 0.1)
		var length := _rng.randf_range(2.0, 2.7)
		var droop := lerpf(1.1, 1.8, age)
		_palm_frond(leaves, crown, azim, elev, length, 0.62, droop, 0.85 + age * 0.25, segs, green.lerp(Color(0.52, 0.56, 0.28), age * 0.3), 0.0, 30, _rng.randf())
	if q > 0.5 and _rng.randf() < 0.7:
		_palm_frond(leaves, crown - Vector3(0, shaft_h * 0.6, 0), _rng.randf() * TAU, -1.2, 2.0, 0.4, 0.3, 1.2, 6, Color(0.55, 0.42, 0.26), 0.9, 36, 0.3)
	return [_two(wood, _mats["areca"], leaves, frond_mat), height_m]


# --- banana (1): pseudostem clump, huge torn paddle leaves, dead hanging leaves

func _t_banana(seed: int, variant: int) -> Dictionary:
	var lod0 := _banana(seed, variant, 1.0)
	var lod1 := _banana(seed, variant, 0.0)
	return _entry(lod0[0], lod1[0], lod0[1], 2.4, "capsule", 0.22, 2.0)


func _banana_leaf(mb: Dictionary, base: Vector3, azim: float, elev: float, petiole: float, length: float, half_w: float, droop: float, segs: int, col: Color, dry: float, tear: float, seed: float) -> void:
	var heading := Vector3(cos(azim), 0.0, sin(azim))
	var side := Vector3(-heading.z, 0.0, heading.x)
	var total := petiole + length
	var ds := total / segs
	var p := base
	var halves := [[], []]
	var pf := petiole / total
	for i in segs + 1:
		var t := float(i) / segs
		var bt := clampf((t - pf) / (1.0 - pf), 0.0, 1.0)
		var pitch := elev - droop * pow(t, 1.25)
		var dir := (heading * cos(pitch) + Vector3.UP * sin(pitch)).normalized()
		if i > 0:
			p += dir * ds
		var up_l := side.cross(dir).normalized()
		var env := 0.0
		if t > pf:
			env = pow(sin(PI * clampf(bt * 0.97 + 0.03, 0.0, 1.0)), 0.35)
		var w := maxf(half_w * env, 0.035)
		var f := lerpf(-0.18, 0.35, bt) + dry * 0.9 # halves rise a little from the midrib, then droop at the tip
		for h in 2:
			var k := -1.0 if h == 0 else 1.0
			var ld := (side * k * cos(f) - up_l * sin(f)).normalized()
			var pts := [p, p + ld * w * 0.55 - up_l * w * 0.02, p + ld * w - up_l * w * (0.14 + dry * 0.3)]
			(halves[h] as Array).append([pts, t, clampf(t * 1.2, 0.0, 1.0)])
	var uv2 := _uv2(M_BANANA, dry, int(tear * 100.0), fposmod(seed, 1.0))
	for h in 2:
		_strip(mb, halves[h], col, uv2, Vector3.UP)


func _banana(seed: int, variant: int, q: float) -> Array:
	_rng.seed = seed + variant * 13
	var wood := _mb()
	var leaves := _mb()
	var stems := 2 + variant % 3
	var tallest := 0.0
	var green := _hsv_jit(Color(0.45, 0.62, 0.2), 0.02, 0.1, 0.08)
	for s in stems:
		var main := s == 0
		var sh := _rng.randf_range(2.4, 3.3) if main else _rng.randf_range(0.8, 2.2)
		var sa := _rng.randf() * TAU
		var sb := Vector3.ZERO if main else Vector3(cos(sa), 0, sin(sa)) * _rng.randf_range(0.35, 0.7)
		var tilt := Vector3(cos(sa), 0, sin(sa)) * _rng.randf_range(0.0, 0.25) * (0.3 if main else 1.0)
		var r0 := 0.17 if main else lerpf(0.07, 0.13, sh / 2.2)
		var pts := []
		var radii := []
		for i in 5:
			var t := float(i) / 4.0
			pts.append(sb + tilt * t * sh + Vector3(0, t * (sh + 0.3) - 0.3, 0))
			radii.append(lerpf(r0, r0 * 0.68, t))
		var stem_col := _hsv_jit(Color(0.47, 0.5, 0.28), 0.03, 0.15, 0.1)
		_tube(wood, pts, radii, 9 if q > 0.5 else 5, stem_col, 0.0)
		var top: Vector3 = pts[4]
		var h_total := sh + 1.2
		tallest = maxf(tallest, h_total)
		var nleaves := (8 + _rng.randi() % 5) if main else (3 + _rng.randi() % 3)
		if q < 0.5:
			nleaves = maxi(nleaves / 2, 2)
		var a0 := _rng.randf() * TAU
		var scale_l := 1.0 if main else lerpf(0.45, 0.85, sh / 2.2)
		for l in nleaves:
			var age := float(l) / float(maxi(nleaves - 1, 1))
			var azim := a0 + l * 2.39996 + _rng.randf_range(-0.2, 0.2)
			var elev := lerpf(1.25, 0.2, age) + _rng.randf_range(-0.12, 0.12)
			var length := _rng.randf_range(2.0, 2.8) * scale_l
			var droop := lerpf(0.9, 1.9, age) + _rng.randf_range(-0.2, 0.2)
			var tear := clampf(age * 0.9 + _rng.randf_range(-0.2, 0.3), 0.0, 0.95)
			var col := green.lerp(Color(0.5, 0.6, 0.24), _rng.randf() * 0.3)
			_banana_leaf(leaves, top, azim, elev, 0.35 * scale_l, length, 0.34 * scale_l, droop, 12 if q > 0.5 else 6, col, 0.0, tear, _rng.randf())
		# young rolled leaf ("cigar")
		if q > 0.5:
			_banana_leaf(leaves, top, _rng.randf() * TAU, 1.5, 0.1, 0.9 * scale_l, 0.05, 0.2, 4, green.lightened(0.2), 0.0, 0.0, 0.1)
		# dried leaves hanging down the pseudostem
		var dead := (1 + _rng.randi() % 3) if q > 0.5 else (1 if main else 0)
		for d in dead:
			var azim2 := _rng.randf() * TAU
			var dh := top - Vector3(0, _rng.randf_range(0.0, 0.5), 0)
			_banana_leaf(leaves, dh + Vector3(cos(azim2), 0, sin(azim2)) * 0.12, azim2, -0.6, 0.15 * scale_l, _rng.randf_range(1.3, 1.9) * scale_l, 0.16 * scale_l, 0.9, 8 if q > 0.5 else 4, Color(0.66, 0.54, 0.34), _rng.randf_range(0.7, 0.99), 0.6, _rng.randf())
		# a fruit bunch with the purple bell on the older main stems
		if main and variant % 2 == 1 and q > 0.5:
			var ba := _rng.randf() * TAU
			var dir := Vector3(cos(ba), 0, sin(ba))
			var stalk := [top, top + dir * 0.35 + Vector3(0, 0.1, 0), top + dir * 0.6 - Vector3(0, 0.3, 0), top + dir * 0.65 - Vector3(0, 1.0, 0)]
			_tube(wood, stalk, [0.035, 0.03, 0.03, 0.025], 5, Color(0.4, 0.45, 0.22), 0.0)
			for hnd in 5:
				var hp: Vector3 = (stalk[2] as Vector3).lerp(stalk[3], float(hnd) / 5.0)
				for f in 6:
					var fa := TAU * float(f) / 6.0 + hnd * 0.5
					var fd := Vector3(cos(fa), 0, sin(fa))
					var fp := hp + fd * 0.09
					_tube(wood, [fp, fp + fd * 0.06 + Vector3(0, 0.08, 0), fp + fd * 0.07 + Vector3(0, 0.17, 0)], [0.022, 0.026, 0.012], 5, Color(0.45, 0.55, 0.2), 0.0)
			_blob(wood, (stalk[3] as Vector3) - Vector3(0, 0.12, 0), Vector3(0.07, 0.16, 0.07), Color(0.45, 0.18, 0.25), 6, 4)
	return [_two(wood, _mats["banana"], leaves, frond_mat), tallest]


# --- casuarina (10): tall wispy conifer-like tree of drooping needle sprays

func _t_casuarina(seed: int, variant: int) -> Dictionary:
	var lod0 := _casuarina(seed, variant, 1.0)
	var lod1 := _casuarina(seed, variant, 0.0)
	return _entry(lod0[0], lod1[0], lod0[1], 3.0, "capsule", 0.18, 4.0)


func _needle_spray(mb: Dictionary, p: Vector3, out: Vector3, w: float, h: float, col: Color, seed: float, strands: int) -> void:
	# a bent hanging card: out and down from the twig, plus a crossed twin
	for twin in 2:
		var o := out if twin == 0 else out.rotated(Vector3.UP, PI * 0.5)
		var side := Vector3(-o.z, 0, o.x).normalized()
		if side.length_squared() < 0.01:
			side = Vector3.RIGHT
		var rows := []
		for i in 4:
			var t := float(i) / 3.0
			var c := p + o * h * 0.35 * sin(t * PI * 0.5) - Vector3(0, h * t, 0)
			var ww := w * lerpf(0.75, 1.0, t)
			rows.append([[c - side * ww * 0.5, c + side * ww * 0.5], t, lerpf(0.3, 1.0, t)])
		_strip(mb, rows, col, _uv2(M_NEEDLE, 0.0, strands, fposmod(seed + twin * 0.37, 1.0)), Vector3.UP)


func _casuarina(seed: int, variant: int, q: float) -> Array:
	_rng.seed = seed + variant * 41
	var height_m := [13.0, 16.5, 19.0, 11.5][variant % 4] as float
	height_m *= _rng.randf_range(0.94, 1.06)
	var la := _rng.randf() * TAU
	var lean := Vector3(cos(la), 0, sin(la)) * _rng.randf_range(0.2, 1.2)
	var wood := _mb()
	var bark_col := _hsv_jit(Color(0.4, 0.34, 0.28), 0.02, 0.1, 0.1)
	var tp := []
	var tr := []
	var steps := 10 if q > 0.5 else 5
	for i in steps + 1:
		var t := float(i) / steps
		tp.append(lean * t * t + Vector3(sin(t * 5.0 + la) * 0.12 * t, t * (height_m + 0.5) - 0.5, cos(t * 4.0) * 0.1 * t))
		tr.append(lerpf(0.26, 0.03, pow(t, 0.8)) + 0.12 * pow(1.0 - t, 8.0))
	_tube(wood, tp, tr, 8 if q > 0.5 else 5, bark_col, 0.0)
	var leaves := _mb()
	var needle := _hsv_jit(Color(0.4, 0.5, 0.36), 0.02, 0.12, 0.08)
	var crown_r := height_m * _rng.randf_range(0.2, 0.27)
	var branches := (26 + _rng.randi() % 8) if q > 0.5 else 14
	var sprays_per := 7 if q > 0.5 else 4
	var a0 := _rng.randf() * TAU
	for b in branches:
		var t := lerpf(0.28, 0.97, pow(float(b) / float(branches - 1), 0.9))
		var fi := t * steps
		var i0 := mini(int(fi), steps - 1)
		var root: Vector3 = (tp[i0] as Vector3).lerp(tp[i0 + 1], fi - i0)
		var azim := a0 + b * 2.39996 + _rng.randf_range(-0.3, 0.3)
		var dir := Vector3(cos(azim), 0, sin(azim))
		# conical with an irregular edge: long low branches, short near the top
		var reach := crown_r * pow(1.0 - (t - 0.28) / 0.72, 0.75) * _rng.randf_range(0.6, 1.15) + 0.4
		var rise := _rng.randf_range(0.25, 0.7)
		var bp := [root, root + dir * reach * 0.5 + Vector3(0, reach * rise * 0.5, 0), root + dir * reach + Vector3(0, reach * rise * 0.6, 0)]
		if q > 0.5:
			_tube(wood, bp, [0.05 * (1.0 - t * 0.6), 0.03, 0.012], 4, bark_col, 0.0)
		for s in sprays_per:
			var f := lerpf(0.3, 1.05, float(s) / float(sprays_per - 1))
			var sp: Vector3 = (bp[0] as Vector3).lerp(bp[2], f) + Vector3(_rng.randf_range(-0.25, 0.25), _rng.randf_range(-0.1, 0.25), _rng.randf_range(-0.25, 0.25))
			var sw := _rng.randf_range(0.8, 1.3) * (1.4 if q < 0.5 else 1.0)
			var shh := _rng.randf_range(1.0, 1.8) * (1.2 if q < 0.5 else 1.0)
			var col := needle.lerp(Color(0.5, 0.55, 0.42), _rng.randf() * 0.4)
			_needle_spray(leaves, sp, (dir + Vector3(_rng.randf_range(-0.5, 0.5), 0, _rng.randf_range(-0.5, 0.5))).normalized(), sw, shh, col, _rng.randf(), 22)
	# leader tip sprays
	for s in (5 if q > 0.5 else 2):
		var tip: Vector3 = tp[steps]
		var a := _rng.randf() * TAU
		_needle_spray(leaves, tip + Vector3(cos(a) * 0.3, _rng.randf_range(-0.5, 0.3), sin(a) * 0.3), Vector3(cos(a), 0, sin(a)), 0.8, 1.2, needle, _rng.randf(), 20)
	return [_two(wood, _mats["furrowed"], leaves, frond_mat), height_m]


# --- bang (4): pagoda tiers of horizontal branches, big-leaf whorls at the tips

func _t_bang(seed: int, variant: int) -> Dictionary:
	var lod0 := _bang(seed, variant, 1.0)
	var lod1 := _bang(seed, variant, 0.0)
	return _entry(lod0[0], lod1[0], lod0[1], lod0[2], "capsule", 0.24, 4.0)


func _bang(seed: int, variant: int, q: float) -> Array:
	_rng.seed = seed + variant * 19
	var height_m := [11.0, 13.5, 9.5, 12.0][variant % 4] as float
	height_m *= _rng.randf_range(0.94, 1.06)
	var red_pct := 35 if variant == 3 else 10
	var wood := _mb()
	var bark_col := _hsv_jit(Color(0.42, 0.37, 0.32), 0.02, 0.1, 0.1)
	var tp := []
	var tr := []
	var la := _rng.randf() * TAU
	var lean := Vector3(cos(la), 0, sin(la)) * _rng.randf_range(0.0, 0.5)
	for i in 7:
		var t := float(i) / 6.0
		tp.append(lean * t * t + Vector3(0, t * (height_m + 0.5) - 0.5, 0))
		tr.append(lerpf(0.3, 0.06, t) * height_m / 12.0 + 0.14 * pow(1.0 - t, 8.0))
	_tube(wood, tp, tr, 9 if q > 0.5 else 5, bark_col, 0.0)
	var leaves := _mb()
	var tiers := 3 + variant % 3
	var spread := height_m * _rng.randf_range(0.42, 0.52)
	var green := _hsv_jit(Color(0.38, 0.55, 0.2), 0.02, 0.1, 0.08)
	for k in tiers:
		var tt := float(k) / float(tiers - 1)
		var y := lerpf(0.36, 0.93, tt) * height_m + _rng.randf_range(-0.3, 0.3)
		var root: Vector3 = lean * pow(y / height_m, 2.0) + Vector3(0, y, 0)
		var reach := spread * lerpf(1.0, 0.35, pow(tt, 1.2)) * _rng.randf_range(0.85, 1.1)
		var nb := 4 + _rng.randi() % 3
		var a0 := _rng.randf() * TAU
		for b in nb:
			var azim := a0 + TAU * float(b) / nb + _rng.randf_range(-0.3, 0.3)
			var dir := Vector3(cos(azim), 0, sin(azim))
			var lr := reach * _rng.randf_range(0.75, 1.1)
			var bp := [root, root + dir * lr * 0.35 + Vector3(0, 0.25, 0), root + dir * lr * 0.7 + Vector3(0, 0.3, 0), root + dir * lr + Vector3(0, 0.45, 0)]
			_tube(wood, bp, [0.1 * (1.0 - tt * 0.5), 0.07, 0.045, 0.02], 5 if q > 0.5 else 4, bark_col, 0.0)
			# whorls of big leaves crowded on the outer half of each branch and its side twigs
			var nw := (24 + _rng.randi() % 8) if q > 0.5 else 9
			for w in nw:
				var f := lerpf(0.4, 1.08, pow(_rng.randf(), 0.6))
				var sideo := Vector3(-dir.z, 0, dir.x) * _rng.randf_range(-0.35, 0.35) * lr
				var pp: Vector3 = root + dir * lr * f + sideo * f + Vector3(0, 0.3 + 0.15 * f + _rng.randf_range(-0.15, 0.35), 0)
				var d := _rng.randf_range(1.0, 1.6) * (1.3 if q < 0.5 else 1.0)
				var tilt := Vector3(_rng.randf_range(-0.35, 0.35), 0, _rng.randf_range(-0.35, 0.35)) + dir * 0.2
				var ax := Vector3(1, 0, 0).rotated(Vector3.UP, _rng.randf() * TAU)
				var nrm := (Vector3.UP + tilt).normalized()
				var ay := nrm.cross(ax).normalized()
				ax = ay.cross(nrm).normalized()
				var col := green.lerp(Color(0.5, 0.62, 0.25), _rng.randf() * 0.35)
				_quad(leaves, pp, ax * d, ay * d, col, _uv2(M_ROSETTE, 0.0, red_pct, _rng.randf()), 0.6, 0.9)
	# top whorl
	for w in 5:
		var top: Vector3 = tp[6]
		var d2 := _rng.randf_range(1.0, 1.4)
		_quad(leaves, top + Vector3(_rng.randf_range(-0.5, 0.5), _rng.randf_range(-0.2, 0.2), _rng.randf_range(-0.5, 0.5)), Vector3(d2, 0, 0).rotated(Vector3.UP, _rng.randf() * TAU), Vector3(0, 0, d2).rotated(Vector3.UP, _rng.randf() * TAU), green, _uv2(M_ROSETTE, 0.0, red_pct, _rng.randf()), 0.6, 0.9)
	return [_two(wood, _mats["smooth"], leaves, frond_mat), height_m, spread]


# --- sao (5): tall clear bole, broad irregular multi-lobed crown up top

func _t_sao(seed: int, variant: int) -> Dictionary:
	var lod0 := _sao(seed, variant, 1.0)
	var lod1 := _sao(seed, variant, 0.0)
	return _entry(lod0[0], lod1[0], lod0[1], lod0[2], "capsule", 0.4, 4.0)


func _sao(seed: int, variant: int, q: float) -> Array:
	_rng.seed = seed + variant * 23
	var height_m := [24.0, 28.0, 21.0, 31.0][variant % 4] as float
	height_m *= _rng.randf_range(0.95, 1.05)
	var wood := _mb()
	var bark_col := _hsv_jit(Color(0.5, 0.45, 0.38), 0.02, 0.1, 0.08)
	var bole := height_m * _rng.randf_range(0.55, 0.62)
	var tp := []
	var tr := []
	var la := _rng.randf() * TAU
	var lean := Vector3(cos(la), 0, sin(la)) * _rng.randf_range(0.1, 0.8)
	for i in 9:
		var t := float(i) / 8.0
		tp.append(lean * t * t + Vector3(0, t * (bole + 0.5) - 0.5, 0))
		tr.append(lerpf(0.42, 0.24, t) + 0.45 * pow(1.0 - t, 12.0)) # buttress flare
	_tube(wood, tp, tr, 10 if q > 0.5 else 6, bark_col, 0.0)
	var top: Vector3 = tp[8]
	var g := _cards()
	var crown_r := height_m * _rng.randf_range(0.36, 0.44)
	var lobes := 7 + _rng.randi() % 4
	var a0 := _rng.randf() * TAU
	var tint_lo := Color(0.86, 0.95, 0.8)
	var tint_hi := Color(1.1, 1.1, 0.9)
	for l in lobes:
		var azim := a0 + TAU * float(l) / lobes + _rng.randf_range(-0.4, 0.4)
		var dir := Vector3(cos(azim), 0, sin(azim))
		var dist := crown_r * _rng.randf_range(0.3, 0.85)
		var up := (height_m - bole) * _rng.randf_range(0.35, 0.8)
		var lc := top + dir * dist + Vector3(0, up, 0)
		# a main limb from the bole top into the lobe, forking once
		var mid := top.lerp(lc, 0.5) + Vector3(0, up * 0.15, 0)
		_tube(wood, [top - Vector3(0, 0.6, 0), mid, lc - Vector3(0, 0.6, 0)], [0.2, 0.12, 0.06], 6 if q > 0.5 else 4, bark_col, 0.0)
		var half := Vector3(crown_r * _rng.randf_range(0.45, 0.65), crown_r * _rng.randf_range(0.22, 0.32), crown_r * _rng.randf_range(0.45, 0.65))
		var count := int((half.x * half.z * 5.5 + 30.0) * (1.0 if q > 0.5 else 0.4))
		var sz := 1.6 if q > 0.5 else 2.3
		_lobe(g, lc, half, count, [0, 0, 0, 2], tint_lo, tint_hi, sz * 0.8, sz * 1.25)
	# crown top cap to close the gaps between lobes
	_lobe(g, top + Vector3(0, (height_m - bole) * 0.75, 0), Vector3(crown_r * 0.6, crown_r * 0.25, crown_r * 0.6), int(60 * (1.0 if q > 0.5 else 0.4)), [0, 0, 2], tint_lo, tint_hi, 1.6 if q > 0.5 else 2.3, 2.2 if q > 0.5 else 3.0)
	return [_two(wood, _mats["furrowed"], g, leaf_mat), height_m, crown_r]


# --- eucalyptus (7): pale forking trunk, sparse drooping crown

func _t_eucalyptus(seed: int, variant: int) -> Dictionary:
	var lod0 := _eucalyptus(seed, variant, 1.0)
	var lod1 := _eucalyptus(seed, variant, 0.0)
	return _entry(lod0[0], lod1[0], lod0[1], 3.5, "capsule", 0.2, 4.0)


func _eucalyptus(seed: int, variant: int, q: float) -> Array:
	_rng.seed = seed + variant * 31
	var height_m := [15.0, 18.5, 13.0, 20.0][variant % 4] as float
	height_m *= _rng.randf_range(0.94, 1.06)
	var wood := _mb()
	var bark_col := _hsv_jit(Color(0.86, 0.84, 0.78), 0.02, 0.2, 0.05)
	var fork_h := height_m * _rng.randf_range(0.38, 0.55)
	var la := _rng.randf() * TAU
	var lean := Vector3(cos(la), 0, sin(la)) * _rng.randf_range(0.2, 0.9)
	var tp := []
	var tr := []
	for i in 6:
		var t := float(i) / 5.0
		tp.append(lean * t + Vector3(0, t * (fork_h + 0.5) - 0.5, 0))
		tr.append(lerpf(0.26, 0.18, t) + 0.1 * pow(1.0 - t, 8.0))
	var sides := 8 if q > 0.5 else 5
	_tube(wood, tp, tr, sides, bark_col, 1.0)
	var g := _cards()
	var fork: Vector3 = tp[5]
	var leaders := 2 + _rng.randi() % 2
	var a0 := _rng.randf() * TAU
	var tips: Array = []
	for l in leaders:
		var azim := a0 + TAU * float(l) / leaders + _rng.randf_range(-0.4, 0.4)
		var dir := Vector3(cos(azim), 0, sin(azim))
		var lh := (height_m - fork_h) * _rng.randf_range(0.8, 1.0)
		var spread := _rng.randf_range(0.25, 0.5)
		var lp := [fork, fork + dir * lh * spread * 0.3 + Vector3(0, lh * 0.35, 0), fork + dir * lh * spread * 0.7 + Vector3(0, lh * 0.7, 0), fork + dir * lh * spread + Vector3(0, lh, 0)]
		_tube(wood, lp, [0.16, 0.11, 0.07, 0.025], sides - 1, bark_col, 1.0)
		# secondary forks and drooping side branches off the leader
		for s in 4:
			var st: Vector3 = (lp[1] as Vector3).lerp(lp[3], float(s) / 4.0 + _rng.randf_range(0.0, 0.2))
			var sa := azim + _rng.randf_range(-1.6, 1.6)
			var sd := Vector3(cos(sa), 0, sin(sa))
			var sl := _rng.randf_range(1.6, 3.2)
			var tip := st + sd * sl + Vector3(0, _rng.randf_range(-0.3, 0.8), 0)
			_tube(wood, [st, st.lerp(tip, 0.5) + Vector3(0, 0.3, 0), tip], [0.05, 0.03, 0.012], 4, bark_col, 1.0)
			tips.append([st.lerp(tip, 0.55), sd])
			tips.append([tip, sd])
		tips.append([lp[3], dir])
		tips.append([lp[2], dir])
	# sparse hanging leaf clusters (long narrow leaves, atlas cell 1)
	var tint_lo := Color(0.82, 0.92, 0.95)
	var tint_hi := Color(1.0, 1.05, 1.05)
	for tip_d: Array in tips:
		var tip: Vector3 = tip_d[0]
		var sd: Vector3 = tip_d[1]
		var cards := (9 + _rng.randi() % 5) if q > 0.5 else 4
		for c in cards:
			var p := tip + Vector3(_rng.randf_range(-0.7, 0.7), _rng.randf_range(-1.0, 0.3), _rng.randf_range(-0.7, 0.7))
			var facing := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.15, 0.15), _rng.randf_range(-1, 1)).normalized()
			var normal := (sd * 0.4 + Vector3(0, 0.8, 0) + facing * 0.3).normalized()
			_card(g, p, normal, facing, PI + _rng.randf_range(-0.7, 0.7), _rng.randf_range(1.0, 1.5) * (1.5 if q < 0.5 else 1.0), 1, tint_lo.lerp(tint_hi, _rng.randf()), 0.8)
	return [_two(wood, _mats["eucalyptus"], g, leaf_mat), height_m]


# ------------------------------------------------------------ shrubs 20-22

func _build_shrub(kind: int, variant: int) -> Dictionary:
	_rng.seed = kind * 71 + variant * 13 + 3
	var g := _cards()
	var h := 1.0
	var r := 0.8
	match kind:
		21: # hedge: dense, boxy, elongated
			h = _rng.randf_range(0.9, 1.2)
			var length := _rng.randf_range(2.2, 3.0)
			for s in 4:
				var x := lerpf(-length * 0.38, length * 0.38, float(s) / 3.0)
				_lobe(g, Vector3(x, h * 0.5, 0), Vector3(length * 0.2, h * 0.5, 0.45), 55, [2, 2, 0], Color(0.85, 0.95, 0.8), Color(1.05, 1.1, 0.9), 0.45, 0.7, 0.05)
			r = length * 0.5
		22: # coastal shrub: low, wide, glossy darker mound of several lobes
			h = _rng.randf_range(0.7, 1.0)
			var lobes := 4 + variant
			for l in lobes:
				var a := TAU * float(l) / lobes + _rng.randf_range(-0.4, 0.4)
				var d := _rng.randf_range(0.3, 0.75) if l > 0 else 0.0
				var sz := _rng.randf_range(0.5, 0.75)
				_lobe(g, Vector3(cos(a) * d, sz * h * 0.8, sin(a) * d), Vector3(sz, sz * h, sz), 42, [1, 2, 0], Color(0.78, 0.88, 0.76), Color(0.98, 1.02, 0.86), 0.45, 0.7, 0.05)
			r = 1.2
		_: # shrub: rounded dense mound
			h = _rng.randf_range(0.9, 1.3)
			var lobes2 := 3 + variant
			for l in lobes2:
				var a2 := TAU * float(l) / lobes2 + _rng.randf_range(-0.4, 0.4)
				var d2 := _rng.randf_range(0.2, 0.45) if l > 0 else 0.0
				var sz2 := _rng.randf_range(0.45, 0.65)
				_lobe(g, Vector3(cos(a2) * d2, h * 0.5 + _rng.randf_range(-0.1, 0.1), sin(a2) * d2), Vector3(sz2, h * 0.5, sz2), 48, [2, 0, 2], Color(0.85, 0.95, 0.8), Color(1.1, 1.12, 0.9), 0.4, 0.65, 0.05)
			r = 0.9
	var m := _two(_mb(), null, g, leaf_mat_green)
	var lod1 := _decimate_cards(m, 2, 1.35)
	return _entry(m, lod1, h, r, "capsule", 0.35, 0.5)


# ------------------------------------------------------------ tall plants 40-44

func _plant_colour(kind: int) -> Array:
	match kind:
		41: return [Color(0.55, 0.5, 0.22), 0.7]
		42: return [Color(0.4, 0.5, 0.28), 1.4]
		43: return [Color(0.62, 0.6, 0.42), 0.7]
		44: return [Color(0.3, 0.5, 0.3), 0.35]
	return [Color(0.42, 0.52, 0.2), 0.7]


func _build_plant(kind: int, variant: int) -> Dictionary:
	var seed := kind * 53 + variant * 7 + 1
	var mesh: ArrayMesh = mountains._tuft_mesh(seed)
	var pc := _plant_colour(kind)
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(0))
	m.surface_set_material(0, _mats["plant_%d" % kind])
	return _entry(m, m, pc[1], 0.3, "", 0.0, 0.0)


# ------------------------------------------------------------ rocks 30-33 (Task 3 scanned glb)

func _find_mesh_instance(node: Node) -> MeshInstance3D:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return node
	for c in node.get_children():
		var m := _find_mesh_instance(c)
		if m != null:
			return m
	return null


# A compact copy of `mesh` surface 0 drawn with one of its imported LOD index
# buffers: the coarsest-but-not-below target_tris one (or LOD0 when it's
# already small). Returns [ArrayMesh, PackedVector3Array hull points].
func _rock_lod(mesh: ArrayMesh, target_tris: int, full: Array) -> ArrayMesh:
	var idx: PackedInt32Array = full[Mesh.ARRAY_INDEX]
	var chosen := idx
	if idx.size() / 3 > target_tris:
		var surfs: Array = mesh.get("_surfaces")
		if not surfs.is_empty():
			var sd: Dictionary = surfs[0]
			var lods: Array = sd.get("lods", [])
			var vc := int(sd.get("vertex_count", 0))
			var best := PackedInt32Array()
			var i := 0
			while i + 1 < lods.size():
				var bytes: PackedByteArray = lods[i + 1]
				var li := bytes.to_int32_array() if vc > 65535 else _u16_to_i32(bytes)
				best = li
				if li.size() / 3 <= target_tris:
					break
				i += 2
			if not best.is_empty():
				chosen = best
	# compact the vertices the chosen indices use
	var pos: PackedVector3Array = full[Mesh.ARRAY_VERTEX]
	var remap := PackedInt32Array()
	remap.resize(pos.size())
	remap.fill(-1)
	var used := PackedInt32Array()
	var ni := PackedInt32Array()
	ni.resize(chosen.size())
	for k in chosen.size():
		var o := chosen[k]
		var r := remap[o]
		if r < 0:
			r = used.size()
			remap[o] = r
			used.append(o)
		ni[k] = r
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_COLOR, Mesh.ARRAY_TANGENT]:
		var src = full[slot]
		if src == null:
			continue
		if slot == Mesh.ARRAY_TANGENT:
			var st: PackedFloat32Array = src
			var dt := PackedFloat32Array()
			dt.resize(used.size() * 4)
			for k in used.size():
				for c in 4:
					dt[k * 4 + c] = st[used[k] * 4 + c]
			arr[slot] = dt
		elif src is PackedVector3Array:
			var s3: PackedVector3Array = src
			var d3 := PackedVector3Array()
			d3.resize(used.size())
			for k in used.size():
				d3[k] = s3[used[k]]
			arr[slot] = d3
		elif src is PackedVector2Array:
			var s2: PackedVector2Array = src
			var d2 := PackedVector2Array()
			d2.resize(used.size())
			for k in used.size():
				d2[k] = s2[used[k]]
			arr[slot] = d2
		elif src is PackedColorArray:
			var sc: PackedColorArray = src
			var dc := PackedColorArray()
			dc.resize(used.size())
			for k in used.size():
				dc[k] = sc[used[k]]
			arr[slot] = dc
	arr[Mesh.ARRAY_INDEX] = ni
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return out


func _u16_to_i32(bytes: PackedByteArray) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(bytes.size() / 2)
	for k in out.size():
		out[k] = bytes.decode_u16(k * 2)
	return out


func _hull_points(mesh: Mesh, max_pts: int) -> PackedVector3Array:
	var pos: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var out := PackedVector3Array()
	var step := maxi(1, pos.size() / max_pts)
	for k in range(0, pos.size(), step):
		out.append(pos[k])
	return out


func _build_rock(kind: int, variant: int, res_name: String) -> Dictionary:
	var path := ROCK_DIR + res_name + ".glb"
	var lod0: Mesh = null
	var lod1: Mesh = null
	var mat: Material = null
	if ResourceLoader.exists(path):
		var scene: PackedScene = load(path)
		if scene != null:
			var inst := scene.instantiate()
			var mi := _find_mesh_instance(inst)
			if mi != null and mi.mesh is ArrayMesh:
				var src: ArrayMesh = mi.mesh
				mat = mi.get_active_material(0)
				if mat == null:
					mat = src.surface_get_material(0)
				var full := src.surface_get_arrays(0)
				lod0 = _rock_lod(src, ROCK_LOD0_TRIS, full)
				lod1 = _rock_lod(src, ROCK_LOD1_TRIS, full)
			inst.free()
	var rock_mat: Material = _mats.get("rock_%d" % kind)
	if lod0 == null:
		lod1 = mountains._boulder_mesh(kind * 17 + variant * 5 + 61, 0.5 + float(variant) * 0.1)
		lod0 = lod1
		mat = rock_mat
	var scale := 1.0
	match kind:
		30: scale = 1.4
		31: scale = 2.2
		32: scale = 1.1
		33: scale = 0.5
	var entry := _entry(lod0, lod1, scale, scale * 0.6, "convex", scale * 0.55, scale * 0.9)
	entry["mat0"] = mat
	entry["mat1"] = mat
	entry["scale"] = scale
	entry["hull"] = _hull_points(lod1, 96)
	return entry

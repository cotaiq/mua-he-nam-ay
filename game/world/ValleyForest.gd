extends Node
# game/world/ValleyForest.gd: the mountain ring's forest.
#
# The baked mountain scatter (RealismMountains) plants single trees evenly
# over the slopes, which from the air reads as lollipops on a lawn. This adds
# the forest itself, the way a humid valley grows it:
#   * clustered stands from two noise octaves (big forest masses, glades and
#     clearings between them) instead of an even scatter;
#   * thicker in the damp hollows (the baked lush mask) and along the gullies,
#     thinner on dry spurs, none on rock, cliffs, the footpath, the roads, the
#     race lines, the summit viewpoints or the cave apron;
#   * the species follow the ground: bamboo and broad crowns in the hollows,
#     sao and longan-type crowns on the slopes, eucalyptus and casuarina on
#     the spurs, pines on the high ridges; sizes and shades vary per tree;
#   * an undergrowth of shrubs under the stands.
# Trees come from the world flora library (game/world/FloraMeshes.gd) with
# three LODs: the full tree near, the decimated one mid-range and the baked
# impostor cross (game/world/Impostors.gd) far, once the atlas is ready.
# It also bakes the forest density into a small texture the mountain ground
# shader reads (forest_tex): leaf litter under the stands near by, a dark,
# lumpy canopy colour far away, so a distant slope reads as unbroken forest.

const STEP := 3.1 # candidate spacing, m
const TILE := 128.0
const LOD0_END := 80.0 # dense stands: the full trees only close by
const LOD1_BEGIN := 68.0
const LOD1_END := 460.0
const FAR_END := 3200.0
const SHRUB_END := 120.0
const TEX_CELL := 4.0 # forest_tex resolution, m

var game
var mountains
var count := 0
var shrubs := 0
var _root: Node3D
var _far: Array = [] # [MultiMeshInstance3D, key]
var _far_done := false
var _rng := RandomNumberGenerator.new()
var _blocked := {} # Vector2i (2 m cell) -> true
var _trees := {} # Vector2i (4 m cell) -> Array[Vector2] (trees already planted)
var _mass: FastNoiseLite
var _glade: FastNoiseLite
var _shade: FastNoiseLite
var density_img: Image


func setup(g) -> Node:
	game = g
	name = "Valley forest"
	mountains = g.mountains
	if mountains == null or not mountains.ok or g.world_flora == null or "--no-forest" in OS.get_cmdline_user_args():
		return self
	var t0 := Time.get_ticks_msec()
	game.world_flora._ensure_library()
	var lib: Dictionary = game.world_flora._lib
	_root = Node3D.new()
	_root.name = "Valley forest"
	game.scene_root.add_child(_root)
	_mark_clearings()
	var groups := _scatter(lib)
	_build(groups, lib)
	_bake_texture()
	print("VALLEY FOREST: %d trees, %d shrubs, %d batches in %d ms" % [count, shrubs, groups.size(), Time.get_ticks_msec() - t0])
	return self


func _process(_delta: float) -> void:
	if _far_done or game == null or game.world_flora == null:
		return
	if not game.world_flora._imp_done or game.world_flora.impostors == null:
		return
	_far_done = true
	for item: Array in _far:
		var holder: MultiMeshInstance3D = item[0]
		var cross: Mesh = game.world_flora.impostors.cross_for(String(item[1]))
		if cross != null and is_instance_valid(holder):
			holder.multimesh.mesh = cross
			holder.visible = true
	set_process(false)


# ---------------------------------------------------------------- clearings

func _block_disc(c: Vector2, r: float) -> void:
	var cr := int(ceil(r / 2.0))
	var k := Vector2i(floori(c.x / 2.0), floori(c.y / 2.0))
	for dz in range(-cr, cr + 1):
		for dx in range(-cr, cr + 1):
			var q := k + Vector2i(dx, dz)
			if (Vector2(q) * 2.0 + Vector2.ONE).distance_to(c) <= r + 1.0:
				_blocked[q] = true


func _block_line(pts: Array, r: float) -> void:
	for i in pts.size():
		var p = pts[i]
		var c := Vector2(p.x, p.z) if p is Vector3 else Vector2(p.x, p.y)
		_block_disc(c, r)
		if i + 1 < pts.size():
			var q = pts[i + 1]
			var d := Vector2(q.x, q.z) if q is Vector3 else Vector2(q.x, q.y)
			var steps := int(c.distance_to(d) / 1.5)
			for s in range(1, steps):
				_block_disc(c.lerp(d, float(s) / float(steps)), r)


func _mark_clearings() -> void:
	_block_line(mountains.trail, 4.0) # the footpath to the summits
	for s: Vector3 in mountains.summits:
		_block_disc(Vector2(s.x, s.z), 16.0) # the viewpoints stay open
	for g: Vector3 in mountains.goals:
		_block_disc(Vector2(g.x, g.z), 8.0)
	if game.races != null:
		for c: Dictionary in game.races.courses.values():
			_block_line(Array(c.pts), 4.5)
	if game.cave != null:
		var m: Vector3 = game.cave.mouth
		_block_disc(Vector2(m.x, m.z), 34.0)
	# the baked scatter trees: keep a trunk width between them and ours
	for b: Array in mountains.tree_bases:
		_remember_tree(b[0].x, b[0].z)


func _remember_tree(x: float, z: float) -> void:
	var k := Vector2i(floori(x / 4.0), floori(z / 4.0))
	if not _trees.has(k):
		_trees[k] = []
	_trees[k].append(Vector2(x, z))


func _near_tree(x: float, z: float, r: float) -> bool:
	var k := Vector2i(floori(x / 4.0), floori(z / 4.0))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for q: Vector2 in _trees.get(k + Vector2i(dx, dz), []):
				if q.distance_squared_to(Vector2(x, z)) < r * r:
					return true
	return false


# ---------------------------------------------------------------- scatter

func _noise(seed: int, freq: float, octaves: int) -> FastNoiseLite:
	var nz := FastNoiseLite.new()
	nz.seed = seed
	nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nz.frequency = freq
	nz.fractal_octaves = octaves
	return nz


# 0..1: how much forest the ground at (x, z) carries.
func forest_at(x: float, z: float) -> float:
	if not mountains.in_zone(x, z):
		return 0.0
	var mk: Color = mountains.mask_at(x, z)
	var slope: float = mountains.slope_at(x, z)
	if mk.r > 0.35 or slope > 0.62:
		return 0.0
	var m := _mass.get_noise_2d(x, z) # big stands
	var g := _glade.get_noise_2d(x, z) # clearings inside them
	var d := smoothstep(-0.45, 0.2, m + mk.b * 0.55)
	d *= smoothstep(-0.62, -0.3, g)
	d *= 1.0 - smoothstep(0.35, 0.62, slope) * 0.7
	d *= 1.0 - mk.g * 0.6 # bare dirt
	d *= 1.0 - smoothstep(0.1, 0.4, mk.a) # near the trail
	# the rim meeting the outer world thins out rather than stopping at a line
	var fx: float = minf(x - mountains.x0, mountains.x0 + mountains.n - 1 - x)
	var fz: float = minf(z - mountains.z0, mountains.z0 + mountains.n - 1 - z)
	d *= smoothstep(0.0, 30.0, minf(fx, fz))
	# nor right at the edge of the valley: the village keeps its open fields
	var r := Vector2(x + 8.0, z + 25.0).length()
	d *= smoothstep(122.0, 152.0, r)
	return clampf(d, 0.0, 1.0)


func _pick_kind(x: float, z: float, y: float, lush: float, u: float) -> int:
	var hi := smoothstep(38.0, 58.0, y + _shade.get_noise_2d(z, x) * 8.0)
	if lush > 0.55 and y < 30.0 and u < 0.3:
		return 0 # bamboo in the damp hollows
	if hi > 0.5:
		if u < 0.4:
			return 8 # pine
		if u < 0.55:
			return 10 # casuarina
		return 3 if u < 0.85 else 5
	if u < 0.42:
		return 3 # longan-type round crowns: the mass of the forest
	if u < 0.64:
		return 5 # sao, taller, umbrella crowns over the rest
	if u < 0.74:
		return 4 # bàng
	if u < 0.86:
		return 7 # eucalyptus
	if u < 0.93:
		return 10
	return 8


func _scatter(lib: Dictionary) -> Dictionary:
	_rng.seed = 7071
	_mass = _noise(311, 1.0 / 110.0, 3)
	_glade = _noise(733, 1.0 / 38.0, 2)
	_shade = _noise(919, 1.0 / 70.0, 2)
	var tr = game.transit if game.transit != null and game.transit.ok else null
	var dr = game.valley_dressing
	var groups := {}
	var x_end: float = mountains.x0 + float(mountains.n - 1)
	var z_end: float = mountains.z0 + float(mountains.n - 1)
	var z: float = mountains.z0 + 2.0
	while z < z_end - 2.0:
		var x: float = mountains.x0 + 2.0
		while x < x_end - 2.0:
			var px := x + _rng.randf_range(-1.4, 1.4)
			var pz := z + _rng.randf_range(-1.4, 1.4)
			var u := _rng.randf()
			var u2 := _rng.randf()
			x += STEP
			var d := forest_at(px, pz)
			if d <= 0.02 or u > d * 0.92:
				continue
			if _blocked.has(Vector2i(floori(px / 2.0), floori(pz / 2.0))):
				continue
			if tr != null and tr.on_road(px, pz, 6.5):
				continue
			if dr != null and (dr.water_near(px, pz, 3.0) or dr.fall_clearing(px, pz)):
				continue # the streams, the pool and the view of the waterfall stay open
			if _near_tree(px, pz, 2.6):
				continue
			var y: float = mountains.height(px, pz)
			var mk: Color = mountains.mask_at(px, pz)
			var kind := _pick_kind(px, pz, y, mk.b, u2)
			var arr: Array = lib.get(kind, [])
			if arr.is_empty():
				continue
			var variant := _rng.randi() % arr.size()
			# the big trees in the middle of a stand, younger ones at its edge
			var sc := _rng.randf_range(0.75, 1.1) * lerpf(0.85, 1.35, smoothstep(0.3, 1.0, d))
			if kind == 0:
				sc = _rng.randf_range(0.9, 1.3)
			var tint := clampf(0.5 + _shade.get_noise_2d(px, pz) * 0.7 + _rng.randf_range(-0.2, 0.2), 0.0, 1.0)
			_add(groups, kind, variant, px, pz, mountains.ground_min(px, pz, 0.6) - 0.3, _rng.randf() * TAU, sc, tint)
			_remember_tree(px, pz)
			count += 1
			# undergrowth
			if d > 0.45 and _rng.randf() < 0.55:
				var a := _rng.randf() * TAU
				var sx := px + cos(a) * _rng.randf_range(1.6, 2.8)
				var sz := pz + sin(a) * _rng.randf_range(1.6, 2.8)
				if (tr == null or not tr.on_road(sx, sz, 2.0)) and not _blocked.has(Vector2i(floori(sx / 2.0), floori(sz / 2.0))):
					var sk := 20 if _rng.randf() < 0.7 else 21
					var sarr: Array = lib.get(sk, [])
					if not sarr.is_empty():
						_add(groups, sk, _rng.randi() % sarr.size(), sx, sz, mountains.height(sx, sz) - 0.08, _rng.randf() * TAU, _rng.randf_range(0.8, 1.5), tint)
						shrubs += 1
		z += STEP
	return groups


func _add(groups: Dictionary, kind: int, variant: int, x: float, z: float, y: float, yaw: float, s: float, tint: float) -> void:
	var tile := Vector2i(floori(x / TILE), floori(z / TILE))
	var key := "%d|%d|%d|%d" % [kind, variant, tile.x, tile.y]
	var grp: Dictionary = groups.get(key, {})
	if grp.is_empty():
		grp = {"kind": kind, "variant": variant, "origin": Vector3((float(tile.x) + 0.5) * TILE, 0.0, (float(tile.y) + 0.5) * TILE), "buf": PackedFloat32Array(), "n": 0, "pts": PackedVector3Array(), "s": PackedFloat32Array()}
		groups[key] = grp
	var o: Vector3 = grp.origin
	var cy := cos(yaw) * s
	var sy := sin(yaw) * s
	var buf: PackedFloat32Array = grp.buf
	buf.append_array([cy, 0.0, sy, x - o.x, 0.0, s, 0.0, y - o.y, -sy, 0.0, cy, z - o.z, tint, tint, tint, 1.0])
	grp.buf = buf
	grp.n = int(grp.n) + 1
	var pts: PackedVector3Array = grp.pts
	pts.append(Vector3(x, y, z))
	grp.pts = pts
	var ss: PackedFloat32Array = grp.s
	ss.append(s)
	grp.s = ss


# ---------------------------------------------------------------- build

func _multimesh(grp: Dictionary, mesh: Mesh, label: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = int(grp.n)
	mm.buffer = grp.buf
	var holder := MultiMeshInstance3D.new()
	holder.name = label
	holder.multimesh = mm
	holder.position = grp.origin
	_root.add_child(holder)
	return holder


func _build(groups: Dictionary, lib: Dictionary) -> void:
	var bodies := {} # tile -> StaticBody3D
	for grp: Dictionary in groups.values():
		var kind: int = grp.kind
		var entry: Dictionary = (lib[kind] as Array)[int(grp.variant)]
		var label := "forest_%d_%d" % [kind, int(grp.variant)]
		var lod0: Mesh = entry.get("lod0")
		var lod1: Mesh = entry.get("lod1")
		var m0 := _multimesh(grp, lod0, label + "_l0")
		m0.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if kind > 10:
			m0.visibility_range_end = SHRUB_END
			m0.visibility_range_end_margin = 10.0
			m0.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		m0.visibility_range_end = LOD0_END
		m0.visibility_range_end_margin = 12.0
		if lod1 != null and lod1 != lod0:
			var m1 := _multimesh(grp, lod1, label + "_l1")
			m1.visibility_range_begin = LOD1_BEGIN
			m1.visibility_range_begin_margin = 12.0
			m1.visibility_range_end = LOD1_END
			m1.visibility_range_end_margin = 20.0
			m1.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			m1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# far: the impostor cross once the atlas is baked (hidden till then)
		var mf := _multimesh(grp, lod1 if lod1 != null else lod0, label + "_far")
		mf.visibility_range_begin = LOD1_END - 20.0
		mf.visibility_range_begin_margin = 20.0
		mf.visibility_range_end = FAR_END
		mf.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mf.visible = false
		_far.append([mf, "%d_%d" % [kind, int(grp.variant)]])
		# trunks: the player and the animals walk round them
		var tile := Vector2i(floori(float(grp.origin.x) / TILE), floori(float(grp.origin.z) / TILE))
		if not bodies.has(tile):
			var body := StaticBody3D.new()
			body.name = "Forest trunks %d,%d" % [tile.x, tile.y]
			_root.add_child(body)
			bodies[tile] = body
		var pts: PackedVector3Array = grp.pts
		var ss: PackedFloat32Array = grp.s
		var cr: float = float(entry.get("collider_r", 0.25))
		var ch: float = float(entry.get("collider_h", 3.0))
		for i in pts.size():
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = clampf(cr * ss[i], 0.15, 0.7)
			cyl.height = ch
			cs.shape = cyl
			cs.position = pts[i] + Vector3(0.0, 0.3 + ch * 0.5, 0.0)
			(bodies[tile] as StaticBody3D).add_child(cs)


# ---------------------------------------------------------------- ground texture

func _bake_texture() -> void:
	var w := int(ceil(float(mountains.n) / TEX_CELL))
	density_img = Image.create(w, w, false, Image.FORMAT_L8)
	for j in w:
		for i in w:
			var x: float = mountains.x0 + (float(i) + 0.5) * TEX_CELL
			var z: float = mountains.z0 + (float(j) + 0.5) * TEX_CELL
			var d := forest_at(x, z)
			if d > 0.0 and _blocked.has(Vector2i(floori(x / 2.0), floori(z / 2.0))):
				d *= 0.2
			var dr = game.valley_dressing
			if d > 0.0 and dr != null and (dr.water_near(x, z, 2.0) or dr.fall_clearing(x, z)):
				d *= 0.1
			density_img.set_pixel(i, j, Color(d, d, d))
	var mat: ShaderMaterial = mountains.material
	if mat != null:
		mat.set_shader_parameter("forest_tex", ImageTexture.create_from_image(density_img))
		mat.set_shader_parameter("forest_span", float(w) * TEX_CELL)

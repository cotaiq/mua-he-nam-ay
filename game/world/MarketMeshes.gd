extends RefCounted
# game/world/MarketMeshes.gd — the city market (chợ), after "chợ => là cái
# gì thế? thô kệch, chả có gì cả?".
#
# A covered market hall on the bake's market lot (60 x 40 m): steel columns
# and lattice trusses under a two-tier corrugated-iron roof with a clerestory,
# a terrazzo floor, eight lines of stalls (fruit, vegetables, fish, meat, dry
# goods in sacks, clothes, flowers, household plastics) with their goods made
# from round shapes -- fruit piles in bamboo trays, bulging sacks, basins of
# water with fish, hanging bananas and garments, sagging tarps -- plus a gate
# with the market's name, open-air sellers under umbrellas out front and rows
# of parked motorbikes behind.
#
# Pure SurfaceTool work (run on a worker by WorldTown): per-material tools
# (KEYS), colliders [Transform3D, Vector3 size], labels [pos, yaw, text,
# width, size], bulbs [pos] and people spots (layout()).
# Textures are CC0 (Poly Haven), world-triplanar and tinted by vertex colour,
# so none of this needs UVs.

const TEX := "res://assets/thirdparty/polyhaven/textures/"
const KEYS := ["floor", "tile", "steel", "roof", "wood", "wicker", "sack", "cloth", "denim", "canvas", "plastic", "produce", "metal", "water", "bulb", "paint"]

const HALL_HX := 23.5 # hall half-size along the lot's width (local x)
const HALL_HZ := 14.2 # ... and depth (local z); the gate is on local -z
const EAVE_Y := 6.2
const RIDGE_Y := 8.9 # the lower roof's top edge, under the clerestory
const CLER_Y := 10.1 # the clerestory roof's ridge
const FLOOR_LIFT := 0.14 # the slab over the surrounding paving
const ROWS := [[-11.2, 1], [-5.6, 2], [0.0, 2], [5.6, 2], [11.2, -1]] # [z, 1 faces +z / -1 faces -z / 2 both sides]
const STALL_W := 2.7
const STALL_STEP := 3.0
const COLUMN_X := [0.0, -7.5, 7.5, -16.5, 16.5, -22.5, 22.5]
const COLUMN_Z := [-13.5, -5.6, 5.6, 13.5]

const STEEL := Color(0.36, 0.46, 0.42) # painted green-grey steel
const CREAM := Color(0.93, 0.88, 0.76)
const MARKET_RED := Color(0.72, 0.1, 0.08)
const TARPS: Array[Color] = [Color(0.18, 0.42, 0.78), Color(0.9, 0.32, 0.18), Color(0.95, 0.78, 0.2), Color(0.22, 0.6, 0.42), Color(0.85, 0.85, 0.82), Color(0.6, 0.2, 0.5)]
const PLASTIC: Array[Color] = [Color(0.85, 0.15, 0.12), Color(0.12, 0.42, 0.8), Color(0.16, 0.62, 0.3), Color(0.95, 0.7, 0.1), Color(0.95, 0.95, 0.93), Color(0.9, 0.45, 0.65)]
const PRICES := ["15k", "20k/kg", "25k", "10k", "35k/kg", "50k", "12k/bó", "30k", "8k", "40k/kg", "5k", "18k"]

static var _mats := {}


static func mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	match key:
		"floor":
			_tex(m, "dirty_concrete", 3.0, true)
			m.roughness = 0.9
		"tile":
			_tex(m, "terrazzo_tiles", 1.6, true)
			m.roughness = 0.38
		"steel":
			_tex(m, "metal_plate", 1.2, false)
			m.roughness = 0.5
			m.metallic = 0.35
		"roof":
			_tex(m, "corrugated_iron_02", 2.4, true)
			m.roughness = 0.45
			m.metallic = 0.55
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"wood":
			_tex(m, "wood_table_worn", 1.3, true)
			m.roughness = 0.75
		"wicker":
			_tex(m, "bamboo_wall", 0.45, true)
			m.roughness = 0.85
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"sack":
			_tex(m, "hessian_230", 0.55, true)
			m.roughness = 0.95
		"cloth":
			_tex(m, "fabric_pattern_07", 0.7, true)
			m.roughness = 0.9
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"denim":
			_tex(m, "denim_fabric", 0.5, true)
			m.roughness = 0.9
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"canvas":
			_tex(m, "fabric_pattern_07", 0.9, false) # the weave only; the tarp colour is the vertex colour
			m.roughness = 0.85
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"plastic":
			m.roughness = 0.32
			m.clearcoat_enabled = true
			m.clearcoat = 0.3
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"produce":
			m.roughness = 0.42
			m.rim_enabled = true
			m.rim = 0.25
			m.rim_tint = 0.6
		"metal":
			_tex(m, "metal_plate", 0.7, false)
			m.roughness = 0.28
			m.metallic = 0.85
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"water":
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.roughness = 0.04
			m.metallic_specular = 0.9
		"bulb":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.emission_enabled = true
			m.emission = Color(1.0, 0.82, 0.5)
			m.emission_energy_multiplier = 3.0
		"paint":
			_tex(m, "painted_plaster_wall", 2.0, true)
			m.roughness = 0.8
		_:
			m.roughness = 0.7
	_mats[key] = m
	return m


static func _tex(m: StandardMaterial3D, id: String, scale_m: float, albedo: bool) -> void:
	var base := TEX + id + "/" + id + "_1k_"
	if not ResourceLoader.exists(base + "normal.jpg"):
		return
	if albedo and ResourceLoader.exists(base + "diffuse.jpg"):
		m.albedo_texture = load(base + "diffuse.jpg")
	m.normal_enabled = true
	m.normal_texture = load(base + "normal.jpg")
	m.normal_scale = 0.9
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / scale_m


static func new_tools() -> Dictionary:
	var sts := {}
	for k in KEYS:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		sts[k] = st
	return sts


# ------------------------------------------------------------ layout (shared with CityLife)

# Stall fronts: [x, z, facing (+1/-1 along local z)] in the lot's frame.
static func stalls() -> Array:
	var out: Array = []
	for row: Array in ROWS:
		var z: float = row[0]
		var sides: Array = [1.0, -1.0] if int(row[1]) == 2 else [float(row[1])]
		for f: float in sides:
			var front := z + f * (1.5 if int(row[1]) == 2 else 0.75)
			for k in 7:
				for sgn: float in [-1.0, 1.0]:
					out.append([sgn * (3.0 + STALL_STEP * float(k)), front, f])
	return out


# Where market people go, in world space: vendor seats behind the stalls and
# the aisles shoppers walk. `base` is the slab top at the lot centre.
static func layout(lot: Dictionary, base_y: float) -> Dictionary:
	var basis := Basis(Vector3.UP, float(lot.get("yaw", 0.0)))
	var o := Vector3(float(lot.x), base_y, float(lot.z))
	var vendors: Array = []
	var i := 0
	for s: Array in stalls():
		var f: float = s[2]
		var off := 0.6 if (i % 2 == 0) else -0.6
		var local := Vector3(float(s[0]) + off * 0.5, 0.0, float(s[1]) - f * 1.55)
		# facing the aisle: local +z * f
		vendors.append([o + basis * local, float(lot.get("yaw", 0.0)) + (0.0 if f > 0.0 else PI)])
		i += 1
	var aisles: Array = []
	for z: float in [-8.8, -2.8, 2.8, 8.8]:
		aisles.append([o + basis * Vector3(-21.5, 0.0, z), o + basis * Vector3(21.5, 0.0, z)])
	aisles.append([o + basis * Vector3(0.0, 0.0, -13.0), o + basis * Vector3(0.0, 0.0, 13.0)])
	aisles.append([o + basis * Vector3(-27.0, 0.0, -17.2), o + basis * Vector3(27.0, 0.0, -17.2)])
	return {"vendors": vendors, "aisles": aisles, "centre": o}


# ------------------------------------------------------------ build

# Everything for the lot. `ground` is a Callable(x, z) -> terrain height,
# thread-safe. Returns {"cols", "labels", "bulbs", "parked", "base_y"}.
static func build(sts: Dictionary, lot: Dictionary, ground: Callable, seed_id: int) -> Dictionary:
	var w: float = float(lot.get("w", 60.0))
	var d: float = float(lot.get("d", 40.0))
	var yaw: float = float(lot.get("yaw", 0.0))
	var basis := Basis(Vector3.UP, yaw)
	var cx: float = float(lot.x)
	var cz: float = float(lot.z)
	# the slab sits on the highest ground under the lot
	var top := -INF
	for j in 7:
		for i in 9:
			var p: Vector3 = basis * Vector3((float(i) / 8.0 - 0.5) * w, 0.0, (float(j) / 6.0 - 0.5) * d)
			top = maxf(top, float(ground.call(cx + p.x, cz + p.z)))
	var base_y := top + FLOOR_LIFT
	var xf := Transform3D(basis, Vector3(cx, base_y, cz))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_id * 7919 + 17
	var out := {"cols": [], "labels": [], "bulbs": [], "parked": [], "base_y": base_y}
	_slab(sts, xf, w, d, out.cols)
	_hall(sts, xf, out)
	var i := 0
	for s: Array in stalls():
		_stall(sts, xf, float(s[0]), float(s[1]), float(s[2]), rng, out, i)
		i += 1
	_gate(sts, xf, out)
	_outdoor(sts, xf, w, d, rng, out)
	return out


# The slab: a terrazzo hall floor inside, worn concrete round it, a kerb
# step at the edge (the player steps up it).
static func _slab(sts: Dictionary, xf: Transform3D, w: float, d: float, cols: Array) -> void:
	var hx := w * 0.5
	var hz := d * 0.5
	_quad_up(sts.floor, xf, Vector3(-hx, 0.0, -hz), Vector3(hx, 0.0, hz), Color(0.82, 0.8, 0.76))
	_quad_up(sts.tile, xf, Vector3(-HALL_HX, 0.004, -HALL_HZ), Vector3(HALL_HX, 0.004, HALL_HZ), Color(0.95, 0.93, 0.9))
	# kerb faces all round, down to below the paving
	var y0 := -FLOOR_LIFT - 0.5
	var c := Color(0.7, 0.68, 0.64)
	var corners := [Vector3(-hx, 0.0, -hz), Vector3(hx, 0.0, -hz), Vector3(hx, 0.0, hz), Vector3(-hx, 0.0, hz)]
	for k in 4:
		var a: Vector3 = corners[k]
		var b: Vector3 = corners[(k + 1) % 4]
		_quad(sts.floor, xf * a, xf * b, xf * (b + Vector3(0.0, y0, 0.0)), xf * (a + Vector3(0.0, y0, 0.0)), c)
	cols.append([xf * Transform3D(Basis.IDENTITY, Vector3(0.0, -0.3, 0.0)), Vector3(w, 0.6, d)])


# Columns, trusses, the two-tier roof with its clerestory, gutters and the
# hanging bulbs over the aisles.
static func _hall(sts: Dictionary, xf: Transform3D, out: Dictionary) -> void:
	for x: float in COLUMN_X:
		for z: float in COLUMN_Z:
			_cyl(sts.steel, xf, Vector3(x, 0.0, z), 0.16, 0.14, EAVE_Y + 0.1, STEEL, 10, false)
			_cyl(sts.paint, xf, Vector3(x, 0.0, z), 0.26, 0.24, 0.35, CREAM, 10, true) # a concrete footing collar
			out.cols.append([xf * Transform3D(Basis.IDENTITY, Vector3(x, EAVE_Y * 0.5, z)), Vector3(0.34, EAVE_Y, 0.34)])
	# roof profile along local z (ridge along x): eave -> clerestory wall -> ridge
	var ez := HALL_HZ + 1.3 # eave overhang
	var cz := 3.4 # the clerestory's half-width
	var prof: Array[Vector2] = [Vector2(-ez, EAVE_Y - 0.35), Vector2(-cz - 0.4, RIDGE_Y), Vector2(-cz, CLER_Y - 0.55), Vector2(0.0, CLER_Y), Vector2(cz, CLER_Y - 0.55), Vector2(cz + 0.4, RIDGE_Y), Vector2(ez, EAVE_Y - 0.35)]
	var rx := HALL_HX + 1.3
	var roof_col := Color(0.78, 0.8, 0.8)
	for k in prof.size() - 1:
		if k == 1 or k == 4:
			continue # the clerestory's open side (louvres below)
		var a: Vector2 = prof[k]
		var b: Vector2 = prof[k + 1]
		var sheet_col := roof_col if k != 2 and k != 3 else Color(0.62, 0.68, 0.72)
		_quad(sts.roof, xf * Vector3(-rx, a.y, a.x), xf * Vector3(rx, a.y, a.x), xf * Vector3(rx, b.y, b.x), xf * Vector3(-rx, b.y, b.x), sheet_col)
	# clerestory louvres: slats on both sides between the two roof tiers
	for side: float in [-1.0, 1.0]:
		for n in 4:
			var y := RIDGE_Y + 0.1 + float(n) * 0.28
			_bar(sts.steel, xf, Vector3(-rx, y, side * (cz + 0.25)), Vector3(rx, y + 0.12, side * (cz + 0.35)), Vector3(0.0, 0.0, side * 0.05), STEEL)
	# gable end fill (triangle-ish panels) with a vent gap
	for sx: float in [-1.0, 1.0]:
		var x := sx * (HALL_HX + 0.02)
		for k in prof.size() - 1:
			var a2: Vector2 = prof[k]
			var b2: Vector2 = prof[k + 1]
			var lo := EAVE_Y + 0.2
			if a2.y <= lo and b2.y <= lo:
				continue
			_quad(sts.roof, xf * Vector3(x, lo, clampf(a2.x, -HALL_HZ, HALL_HZ)), xf * Vector3(x, lo, clampf(b2.x, -HALL_HZ, HALL_HZ)), xf * Vector3(x, b2.y - 0.05, clampf(b2.x, -HALL_HZ, HALL_HZ)), xf * Vector3(x, a2.y - 0.05, clampf(a2.x, -HALL_HZ, HALL_HZ)), Color(0.7, 0.72, 0.72))
	# lattice trusses over each column line: top chords follow the roof, a
	# bottom chord at the eaves, and diagonals between them
	for x: float in COLUMN_X:
		var top_pts: Array[Vector3] = []
		for k in 13:
			var zz := lerpf(-HALL_HZ, HALL_HZ, float(k) / 12.0)
			top_pts.append(Vector3(x, _roof_y(prof, zz) - 0.22, zz))
		for k in 12:
			_rod(sts.steel, xf, top_pts[k], top_pts[k + 1], 0.07, STEEL)
			var b0 := Vector3(x, EAVE_Y, top_pts[k].z)
			var b1 := Vector3(x, EAVE_Y, top_pts[k + 1].z)
			_rod(sts.steel, xf, b0, b1, 0.06, STEEL)
			_rod(sts.steel, xf, b0, top_pts[k + 1] if k % 2 == 0 else top_pts[k], 0.035, STEEL)
			_rod(sts.steel, xf, b0, top_pts[k], 0.035, STEEL)
	# purlins along x under the roof sheets
	for k in 9:
		var zz := lerpf(-HALL_HZ, HALL_HZ, float(k) / 8.0)
		var y := _roof_y(prof, zz) - 0.14
		_bar(sts.steel, xf, Vector3(-HALL_HX, y - 0.06, zz - 0.04), Vector3(HALL_HX, y + 0.06, zz + 0.04), Vector3.ZERO, STEEL)
	# gutters and downpipes
	for side: float in [-1.0, 1.0]:
		_bar(sts.metal, xf, Vector3(-rx, EAVE_Y - 0.55, side * ez - 0.1), Vector3(rx, EAVE_Y - 0.4, side * ez + 0.1), Vector3.ZERO, Color(0.7, 0.72, 0.74))
		for x2: float in [-HALL_HX, HALL_HX]:
			_cyl(sts.metal, xf, Vector3(x2, 0.0, side * (ez - 0.05)), 0.06, 0.06, EAVE_Y - 0.4, Color(0.7, 0.72, 0.74), 6, false)
	# bulbs on wires over the aisles
	for z: float in [-8.8, -2.8, 2.8, 8.8]:
		for k in 9:
			var x3 := -20.0 + 5.0 * float(k)
			var hang := Vector3(x3, EAVE_Y - 0.1, z)
			var bulb := Vector3(x3, 3.4, z)
			_rod(sts.steel, xf, hang, bulb + Vector3(0.0, 0.12, 0.0), 0.008, Color(0.1, 0.1, 0.1), 3)
			_cone_shade(sts.metal, xf, bulb + Vector3(0.0, 0.2, 0.0), 0.22, 0.16, Color(0.2, 0.35, 0.3))
			_sphere(sts.bulb, xf, bulb, Vector3(0.07, 0.09, 0.07), Color(1.0, 0.9, 0.7), 6, 4)
			if k % 3 == 1:
				out.bulbs.append(xf * bulb)


static func _roof_y(prof: Array[Vector2], z: float) -> float:
	for k in prof.size() - 1:
		var a: Vector2 = prof[k]
		var b: Vector2 = prof[k + 1]
		if z >= a.x and z <= b.x:
			return lerpf(a.y, b.y, (z - a.x) / maxf(b.x - a.x, 0.001))
	return EAVE_Y


# ------------------------------------------------------------ stalls

# A stall whose front edge is at (x, zf) facing local +z * f: a timber table
# on legs (or a tiled counter), its goods, a stool for the vendor behind it,
# maybe a price card and a tarp.
static func _stall(sts: Dictionary, xf: Transform3D, x: float, zf: float, f: float, rng: RandomNumberGenerator, out: Dictionary, idx: int) -> void:
	var kind := rng.randi() % 8
	var tz := zf - f * 0.5 # table centre
	var th := 0.78
	var tw := STALL_W
	var td := 1.0
	if kind == 2 or kind == 3:
		# fish / meat: a tiled counter with a steel top
		_rbox(sts.tile, xf, Vector3(x, th * 0.5, tz), Vector3(tw * 0.5, th * 0.5, td * 0.5), 0.03, Color(0.92, 0.94, 0.95))
		_rbox(sts.metal, xf, Vector3(x, th + 0.015, tz), Vector3(tw * 0.5 + 0.02, 0.018, td * 0.5 + 0.02), 0.012, Color(0.8, 0.82, 0.84))
	else:
		_table(sts, xf, Vector3(x, 0.0, tz), tw, td, th)
	out.cols.append([xf * Transform3D(Basis.IDENTITY, Vector3(x, th * 0.5, tz)), Vector3(tw, th, td)])
	var top := Vector3(x, th + 0.03, tz)
	match kind:
		0:
			_fruit_goods(sts, xf, top, f, rng)
		1:
			_veg_goods(sts, xf, top, f, rng)
		2:
			_fish_goods(sts, xf, top, f, rng)
		3:
			_meat_goods(sts, xf, top, zf, f, rng)
		4:
			_dry_goods(sts, xf, top, zf, f, rng)
		5:
			_clothes_goods(sts, xf, top, zf, f, rng)
		6:
			_flower_goods(sts, xf, top, zf, f, rng)
		_:
			_household_goods(sts, xf, top, zf, f, rng)
	# the vendor's stool behind the table
	var stool := Vector3(x + (0.3 if idx % 2 == 0 else -0.3), 0.0, zf - f * 1.55)
	_stool(sts, xf, stool, PLASTIC[rng.randi() % PLASTIC.size()])
	# a price card on a stick, facing the aisle
	if rng.randf() < 0.55:
		var cp := Vector3(x + rng.randf_range(-0.9, 0.9), th + 0.26, zf - f * 0.08)
		_rbox(sts.sack, xf, cp, Vector3(0.17, 0.1, 0.008), 0.004, Color(0.86, 0.74, 0.55))
		_rod(sts.wood, xf, cp - Vector3(0.0, 0.1, 0.0), cp - Vector3(0.0, 0.3, 0.0), 0.008, Color(0.5, 0.36, 0.22), 3)
		out.labels.append([xf * (cp + Vector3(0.0, 0.0, f * 0.012)), xf.basis.get_euler().y + (0.0 if f > 0.0 else PI), PRICES[rng.randi() % PRICES.size()], 0.3, 0.9])
	# a stall-name board on the rear posts for some stalls
	if rng.randf() < 0.3:
		var bp := Vector3(x, 2.35, zf - f * 1.05)
		_rod(sts.steel, xf, Vector3(x - 1.2, 0.0, zf - f * 1.05), Vector3(x - 1.2, 2.5, zf - f * 1.05), 0.03, STEEL, 5)
		_rod(sts.steel, xf, Vector3(x + 1.2, 0.0, zf - f * 1.05), Vector3(x + 1.2, 2.5, zf - f * 1.05), 0.03, STEEL, 5)
		_rbox(sts.paint, xf, bp, Vector3(1.25, 0.22, 0.02), 0.01, [Color(0.85, 0.2, 0.15), Color(0.15, 0.4, 0.75), Color(0.95, 0.8, 0.2), Color(0.2, 0.55, 0.35)][rng.randi() % 4])
		var names := ["Sạp %d" % (idx + 1), "Cô Ba", "Dì Tư", "Chị Hoa", "Bà Năm", "Cô Lan", "Anh Tuấn", "Chị Mai"]
		out.labels.append([xf * (bp + Vector3(0.0, 0.0, f * 0.025)), xf.basis.get_euler().y + (0.0 if f > 0.0 else PI), names[rng.randi() % names.size()], 1.5, 1.0])


static func _table(sts: Dictionary, xf: Transform3D, c: Vector3, w: float, d: float, h: float) -> void:
	var wood := Color(0.78, 0.66, 0.52)
	_rbox(sts.wood, xf, c + Vector3(0.0, h - 0.025, 0.0), Vector3(w * 0.5, 0.025, d * 0.5), 0.012, wood)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_rbox(sts.wood, xf, c + Vector3(sx * (w * 0.5 - 0.08), (h - 0.05) * 0.5, sz * (d * 0.5 - 0.08)), Vector3(0.035, (h - 0.05) * 0.5, 0.035), 0.01, wood * 0.85)
	# a lower shelf with a crate or a basket under the table
	_rbox(sts.wood, xf, c + Vector3(0.0, 0.18, 0.0), Vector3(w * 0.5 - 0.1, 0.012, d * 0.5 - 0.1), 0.006, wood * 0.8)


static func _stool(sts: Dictionary, xf: Transform3D, p: Vector3, col: Color) -> void:
	# a low plastic stool: a round seat on a flared skirt
	_cyl(sts.plastic, xf, p, 0.17, 0.13, 0.26, col, 10, false)
	_cyl(sts.plastic, xf, p + Vector3(0.0, 0.26, 0.0), 0.15, 0.15, 0.025, col, 10, true)


# ------------------------------------------------------------ goods

static func _tray(sts: Dictionary, xf: Transform3D, c: Vector3, r: float) -> void:
	# a flat round bamboo tray (nia/mẹt)
	_bowl(sts.wicker, xf, c, r, r * 0.92, 0.06, Color(0.92, 0.8, 0.58), 14)


static func _heap(sts: Dictionary, xf: Transform3D, c: Vector3, r: float, h: float, item: Vector3, cols: Array, rng: RandomNumberGenerator, n: int) -> void:
	# fruit piled in a low dome: rings of items, each ring higher and tighter
	var placed := 0
	var layer := 0
	while placed < n:
		var t := float(layer) / 3.0
		var ring_r := r * (1.0 - t) * 0.85
		var y := h * t + item.y
		var count := maxi(1, int(TAU * ring_r / (item.x * 2.1)))
		if ring_r < item.x * 0.6:
			count = 1
			ring_r = 0.0
		var ph := rng.randf() * TAU
		for k in count:
			if placed >= n:
				break
			var a := ph + TAU * float(k) / float(count)
			var p := c + Vector3(cos(a) * ring_r, y, sin(a) * ring_r) + Vector3(rng.randf_range(-0.01, 0.01), 0.0, rng.randf_range(-0.01, 0.01))
			var col: Color = cols[rng.randi() % cols.size()]
			col = col * rng.randf_range(0.85, 1.08)
			col.a = 1.0
			_sphere(sts.produce, xf, p, item * rng.randf_range(0.9, 1.1), col, 7, 5)
			placed += 1
		layer += 1
		if ring_r == 0.0:
			break


static func _fruit_goods(sts: Dictionary, xf: Transform3D, top: Vector3, f: float, rng: RandomNumberGenerator) -> void:
	var kinds := [
		[Vector3(0.042, 0.04, 0.042), [Color(0.95, 0.55, 0.1), Color(0.98, 0.62, 0.15)]], # oranges
		[Vector3(0.05, 0.036, 0.034), [Color(0.95, 0.8, 0.22), Color(0.85, 0.72, 0.2)]], # mangoes
		[Vector3(0.05, 0.055, 0.05), [Color(0.88, 0.2, 0.45)]], # dragon fruit
		[Vector3(0.075, 0.07, 0.075), [Color(0.55, 0.72, 0.28), Color(0.62, 0.78, 0.3)]], # pomelos
		[Vector3(0.024, 0.024, 0.024), [Color(0.8, 0.12, 0.08), Color(0.7, 0.1, 0.06)]], # rambutan / lychee
		[Vector3(0.035, 0.035, 0.035), [Color(0.35, 0.55, 0.15), Color(0.45, 0.6, 0.2)]], # guava
	]
	for k in 3:
		var c := top + Vector3(-0.85 + 0.85 * float(k), 0.0, rng.randf_range(-0.12, 0.12))
		_tray(sts, xf, c, 0.36)
		var kd: Array = kinds[rng.randi() % kinds.size()]
		var it: Vector3 = kd[0]
		_heap(sts, xf, c + Vector3(0.0, 0.03, 0.0), 0.3, it.y * 4.0, it, kd[1], rng, 22 if it.x < 0.03 else 14)
	# a bunch of bananas hanging from a bar over the table
	var bar_y := top.y + 1.25
	_rod(sts.wood, xf, top + Vector3(-1.3, 1.25, -f * 0.45), top + Vector3(1.3, 1.25, -f * 0.45), 0.02, Color(0.55, 0.4, 0.25), 5)
	for sx: float in [-1.3, 1.3]:
		_rod(sts.wood, xf, Vector3(top.x + sx, 0.0, top.z - f * 0.45), top + Vector3(sx, 1.3, -f * 0.45), 0.025, Color(0.55, 0.4, 0.25), 5)
	for b in 2:
		var hp := Vector3(top.x + rng.randf_range(-1.0, 1.0), bar_y - 0.35, top.z - f * 0.45)
		_banana_hand(sts, xf, hp, rng)


static func _banana_hand(sts: Dictionary, xf: Transform3D, c: Vector3, rng: RandomNumberGenerator) -> void:
	_rod(sts.produce, xf, c, c + Vector3(0.0, 0.35, 0.0), 0.02, Color(0.35, 0.45, 0.2), 5)
	for tier in 4:
		var y := c.y + 0.26 - float(tier) * 0.08
		for k in 7:
			var a := TAU * float(k) / 7.0 + float(tier) * 0.4
			var root := Vector3(c.x + cos(a) * 0.04, y, c.z + sin(a) * 0.04)
			var tip := root + Vector3(cos(a) * 0.12, 0.1, sin(a) * 0.12)
			var col := Color(0.92, 0.82, 0.22) if rng.randf() < 0.8 else Color(0.62, 0.72, 0.2)
			_rod(sts.produce, xf, root, tip, 0.018, col, 5)


static func _veg_goods(sts: Dictionary, xf: Transform3D, top: Vector3, _f: float, rng: RandomNumberGenerator) -> void:
	for k in 4:
		var c := top + Vector3(-0.95 + 0.63 * float(k), 0.0, rng.randf_range(-0.1, 0.1))
		var choice := rng.randi() % 5
		match choice:
			0: # leafy greens in bunches
				_tray(sts, xf, c, 0.3)
				for n in 7:
					var p := c + Vector3(rng.randf_range(-0.18, 0.18), 0.08, rng.randf_range(-0.18, 0.18))
					_sphere(sts.produce, xf, p, Vector3(0.09, 0.05, 0.14), Color(0.22, 0.52, 0.16) * rng.randf_range(0.8, 1.15), 7, 4)
			1: # cabbages
				for n in 5:
					var p := c + Vector3(rng.randf_range(-0.16, 0.16), 0.09 + (0.1 if n == 4 else 0.0), rng.randf_range(-0.16, 0.16))
					_sphere(sts.produce, xf, p, Vector3(0.1, 0.09, 0.1), Color(0.6, 0.8, 0.45) * rng.randf_range(0.9, 1.1), 8, 6)
			2: # tomatoes
				_tray(sts, xf, c, 0.28)
				_heap(sts, xf, c + Vector3(0.0, 0.03, 0.0), 0.22, 0.12, Vector3(0.035, 0.03, 0.035), [Color(0.85, 0.15, 0.1), Color(0.9, 0.3, 0.1)], rng, 18)
			3: # carrots / chillies piles
				_tray(sts, xf, c, 0.28)
				var col := Color(0.95, 0.45, 0.08) if rng.randf() < 0.5 else Color(0.8, 0.08, 0.06)
				for n in 14:
					var p := c + Vector3(rng.randf_range(-0.18, 0.18), 0.05, rng.randf_range(-0.18, 0.18))
					var q := p + Vector3(rng.randf_range(-0.12, 0.12), 0.02, rng.randf_range(-0.12, 0.12))
					_rod(sts.produce, xf, p, q, 0.016, col, 5)
			_: # gourds / squash
				for n in 3:
					var p := c + Vector3(rng.randf_range(-0.15, 0.15), 0.07, rng.randf_range(-0.12, 0.12))
					_sphere(sts.produce, xf, p, Vector3(0.17, 0.07, 0.07), Color(0.4, 0.55, 0.22) * rng.randf_range(0.85, 1.1), 8, 5)


static func _fish_goods(sts: Dictionary, xf: Transform3D, top: Vector3, _f: float, rng: RandomNumberGenerator) -> void:
	for k in 3:
		var c := top + Vector3(-0.85 + 0.85 * float(k), 0.0, 0.0)
		_bowl(sts.metal, xf, c, 0.34, 0.26, 0.16, Color(0.82, 0.84, 0.86), 16)
		_disc(sts.water, xf, c + Vector3(0.0, 0.11, 0.0), 0.31, Color(0.35, 0.45, 0.45, 0.55), 16)
		for n in 5:
			var a := rng.randf() * TAU
			var p := c + Vector3(cos(a) * 0.14, 0.1, sin(a) * 0.14)
			_fish(sts, xf, p, a + rng.randf_range(-0.4, 0.4), rng)
	# ice-covered fish laid out on the board
	for n in 6:
		var p2 := top + Vector3(rng.randf_range(-1.1, 1.1), 0.03, rng.randf_range(-0.35, 0.35))
		_fish(sts, xf, p2, rng.randf() * TAU, rng)


static func _fish(sts: Dictionary, xf: Transform3D, p: Vector3, yaw: float, rng: RandomNumberGenerator) -> void:
	var dir := Vector3(cos(yaw), 0.0, sin(yaw))
	var col := [Color(0.72, 0.76, 0.8), Color(0.55, 0.6, 0.62), Color(0.85, 0.55, 0.45)][rng.randi() % 3] as Color
	var sz := rng.randf_range(0.8, 1.3)
	# body: a squashed ellipsoid oriented along dir
	var b := Basis(Vector3.UP, -yaw)
	var local := Transform3D(b, p)
	_sphere(sts.produce, xf * local, Vector3.ZERO, Vector3(0.13, 0.035, 0.04) * sz, col, 8, 5)
	# tail fin
	var t0 := p - dir * 0.12 * sz
	var t1 := p - dir * 0.2 * sz
	var side := Vector3(-dir.z, 0.0, dir.x)
	_tri2(sts.produce, xf * t0, xf * (t1 + side * 0.05 * sz + Vector3(0.0, 0.01, 0.0)), xf * (t1 - side * 0.05 * sz + Vector3(0.0, 0.01, 0.0)), col * 0.8)


static func _meat_goods(sts: Dictionary, xf: Transform3D, top: Vector3, zf: float, f: float, rng: RandomNumberGenerator) -> void:
	# a chopping block and cuts on the counter
	_cyl(sts.wood, xf, top + Vector3(0.7, 0.0, 0.0), 0.24, 0.24, 0.12, Color(0.72, 0.56, 0.38), 12, true)
	for n in 7:
		var p := top + Vector3(rng.randf_range(-1.1, 0.3), 0.04, rng.randf_range(-0.3, 0.3))
		_sphere(sts.produce, xf, p, Vector3(0.11, 0.035, 0.07) * rng.randf_range(0.8, 1.2), Color(0.62, 0.16, 0.13) * rng.randf_range(0.9, 1.1), 8, 5)
	# a hook rail with hanging pieces
	var rz := zf - f * 0.95
	_rod(sts.metal, xf, Vector3(top.x - 1.3, 1.95, rz), Vector3(top.x + 1.3, 1.95, rz), 0.025, Color(0.75, 0.77, 0.8), 6)
	for sx: float in [-1.3, 1.3]:
		_rod(sts.metal, xf, Vector3(top.x + sx, 0.0, rz), Vector3(top.x + sx, 1.95, rz), 0.025, Color(0.75, 0.77, 0.8), 6)
	for n in 4:
		var hx := top.x + rng.randf_range(-1.0, 1.0)
		_rod(sts.metal, xf, Vector3(hx, 1.95, rz), Vector3(hx, 1.72, rz), 0.006, Color(0.7, 0.7, 0.72), 3)
		_sphere(sts.produce, xf, Vector3(hx, 1.52, rz), Vector3(0.07, 0.14, 0.045), Color(0.6, 0.15, 0.12) * rng.randf_range(0.9, 1.05), 8, 6)


static func _sack(sts: Dictionary, xf: Transform3D, p: Vector3, r: float, h: float, fill: Color) -> void:
	# a burlap sack with its mouth rolled down, bulging at the waist
	var seg := 12
	var rings: Array[Vector2] = [Vector2(r * 0.85, 0.0), Vector2(r * 1.05, h * 0.3), Vector2(r * 1.0, h * 0.7), Vector2(r * 1.08, h * 0.92), Vector2(r * 1.02, h)]
	_lathe(sts.sack, xf, p, rings, Color(0.86, 0.76, 0.58), seg)
	# the grain inside: a shallow dome
	_sphere(sts.produce, xf, p + Vector3(0.0, h - 0.03, 0.0), Vector3(r * 0.98, 0.06, r * 0.98), fill, 10, 4)


static func _dry_goods(sts: Dictionary, xf: Transform3D, top: Vector3, zf: float, f: float, rng: RandomNumberGenerator) -> void:
	var fills := [Color(0.95, 0.94, 0.9), Color(0.55, 0.12, 0.1), Color(0.12, 0.1, 0.1), Color(0.35, 0.55, 0.2), Color(0.85, 0.7, 0.45), Color(0.95, 0.85, 0.4)]
	# sacks on the ground in front of the table, open to the aisle
	for k in 4:
		var p := Vector3(top.x - 1.05 + 0.7 * float(k), 0.0, zf + f * 0.35)
		_sack(sts, xf, p, 0.22, rng.randf_range(0.45, 0.6), fills[rng.randi() % fills.size()])
	# small bowls of spices / dried goods on the table
	for k in 5:
		var c := top + Vector3(-1.05 + 0.52 * float(k), 0.0, rng.randf_range(-0.15, 0.2))
		_bowl(sts.plastic, xf, c, 0.16, 0.11, 0.1, PLASTIC[rng.randi() % PLASTIC.size()], 12)
		_sphere(sts.produce, xf, c + Vector3(0.0, 0.08, 0.0), Vector3(0.14, 0.05, 0.14), fills[rng.randi() % fills.size()], 8, 4)


static func _clothes_goods(sts: Dictionary, xf: Transform3D, top: Vector3, zf: float, f: float, rng: RandomNumberGenerator) -> void:
	# folded stacks on the table
	for k in 5:
		var c := top + Vector3(-1.05 + 0.52 * float(k), 0.0, rng.randf_range(-0.2, 0.2))
		var col := TARPS[rng.randi() % TARPS.size()]
		var layers := rng.randi_range(3, 7)
		for n in layers:
			var lc := col if n % 2 == 0 else col * 0.85
			lc.a = 1.0
			_rbox(sts.cloth if n % 3 != 0 else sts.denim, xf, c + Vector3(rng.randf_range(-0.01, 0.01), 0.025 + 0.045 * float(n), 0.0), Vector3(0.2, 0.022, 0.15), 0.018, lc)
	# a rack behind with hanging garments
	var rz := zf - f * 1.05
	var ry := 2.1
	for sx: float in [-1.25, 1.25]:
		_rod(sts.steel, xf, Vector3(top.x + sx, 0.0, rz), Vector3(top.x + sx, ry, rz), 0.022, Color(0.7, 0.72, 0.74), 6)
	_rod(sts.steel, xf, Vector3(top.x - 1.25, ry, rz), Vector3(top.x + 1.25, ry, rz), 0.018, Color(0.7, 0.72, 0.74), 6)
	for n in 7:
		var gx := top.x - 1.05 + 0.35 * float(n)
		var col2 := TARPS[rng.randi() % TARPS.size()] if rng.randf() < 0.7 else Color(0.2, 0.3, 0.55)
		var len := rng.randf_range(0.6, 1.1)
		var wd := rng.randf_range(0.36, 0.46)
		var st: SurfaceTool = sts.denim if col2.b > 0.5 and col2.r < 0.3 else sts.cloth
		_garment(st, xf, Vector3(gx, ry - 0.05, rz), wd, len, f, col2)


static func _garment(st: SurfaceTool, xf: Transform3D, top_c: Vector3, w: float, len: float, f: float, col: Color) -> void:
	# a shirt/dress hanging off the rail: a panel wider at the shoulders, with
	# a slight fold, facing the aisle; a hanger hook above
	var nx := 4
	var ny := 5
	var pts: Array = []
	for j in ny + 1:
		var t := float(j) / float(ny)
		var row: Array = []
		var hw := w * 0.5 * (1.0 if t > 0.12 else 0.7 + t * 2.4)
		for i in nx + 1:
			var s := float(i) / float(nx) * 2.0 - 1.0
			var fold := sin(s * PI * 1.5 + t * 2.0) * 0.02
			row.append(top_c + Vector3(s * hw, -t * len, f * fold))
		pts.append(row)
	for j in ny:
		for i in nx:
			_quad(st, xf * (pts[j][i] as Vector3), xf * (pts[j][i + 1] as Vector3), xf * (pts[j + 1][i + 1] as Vector3), xf * (pts[j + 1][i] as Vector3), col)


static func _flower_goods(sts: Dictionary, xf: Transform3D, top: Vector3, zf: float, f: float, rng: RandomNumberGenerator) -> void:
	var blooms := [Color(0.85, 0.08, 0.12), Color(0.98, 0.8, 0.12), Color(0.95, 0.55, 0.7), Color(0.98, 0.98, 0.95), Color(0.95, 0.4, 0.1), Color(0.6, 0.2, 0.6)]
	# buckets of cut flowers on the ground in front and on the table
	var spots: Array[Vector3] = []
	for k in 4:
		spots.append(Vector3(top.x - 1.05 + 0.7 * float(k), 0.0, zf + f * 0.32))
	for k in 3:
		spots.append(top + Vector3(-0.8 + 0.8 * float(k), 0.0, 0.0))
	for p: Vector3 in spots:
		var bc := PLASTIC[rng.randi() % PLASTIC.size()]
		_bowl(sts.plastic, xf, p, 0.16, 0.13, 0.32, bc, 12)
		var col: Color = blooms[rng.randi() % blooms.size()]
		for n in 9:
			var a := rng.randf() * TAU
			var rr := rng.randf_range(0.0, 0.11)
			var sp := p + Vector3(cos(a) * rr * 0.5, 0.3, sin(a) * rr * 0.5)
			var tp := p + Vector3(cos(a) * rr * 1.6, rng.randf_range(0.65, 0.85), sin(a) * rr * 1.6)
			_rod(sts.produce, xf, sp, tp, 0.006, Color(0.25, 0.45, 0.15), 3)
			_sphere(sts.produce, xf, tp, Vector3(0.045, 0.035, 0.045), col * rng.randf_range(0.85, 1.05), 6, 4)


static func _household_goods(sts: Dictionary, xf: Transform3D, top: Vector3, zf: float, f: float, rng: RandomNumberGenerator) -> void:
	# nested stacks of plastic basins and buckets
	for k in 3:
		var c := top + Vector3(-0.85 + 0.85 * float(k), 0.0, 0.0)
		var col := PLASTIC[rng.randi() % PLASTIC.size()]
		for n in rng.randi_range(3, 6):
			_bowl(sts.plastic, xf, c + Vector3(0.0, 0.035 * float(n), 0.0), 0.3, 0.2, 0.14, col, 16)
	for k in 3:
		var p := Vector3(top.x - 0.9 + 0.9 * float(k), 0.0, zf + f * 0.3)
		_bowl(sts.plastic, xf, p, 0.17, 0.14, 0.34, PLASTIC[rng.randi() % PLASTIC.size()], 12)
	# brooms leaning on the table
	for n in 3:
		var bx := top.x + 1.15 - 0.12 * float(n)
		var b0 := Vector3(bx, 0.02, zf + f * 0.1)
		var b1 := Vector3(bx + 0.05, 1.3, zf - f * 0.15)
		_rod(sts.wood, xf, b0 + Vector3(0.0, 0.35, 0.0), b1, 0.013, Color(0.7, 0.58, 0.4), 4)
		_cyl(sts.wicker, xf, b0, 0.13, 0.03, 0.38, Color(0.85, 0.72, 0.42), 8, false)


# ------------------------------------------------------------ gate and outside

static func _gate(sts: Dictionary, xf: Transform3D, out: Dictionary) -> void:
	var z := -HALL_HZ - 1.9
	for sx: float in [-1.0, 1.0]:
		var p := Vector3(sx * 4.3, 0.0, z)
		_rbox(sts.paint, xf, p + Vector3(0.0, 3.4, 0.0), Vector3(0.38, 3.4, 0.38), 0.04, CREAM)
		_rbox(sts.paint, xf, p + Vector3(0.0, 0.3, 0.0), Vector3(0.48, 0.3, 0.48), 0.04, Color(0.6, 0.58, 0.55))
		_rbox(sts.paint, xf, p + Vector3(0.0, 6.95, 0.0), Vector3(0.48, 0.15, 0.48), 0.04, CREAM * 0.95)
		out.cols.append([xf * Transform3D(Basis.IDENTITY, p + Vector3(0.0, 3.5, 0.0)), Vector3(0.8, 7.0, 0.8)])
	# the name board between them: red with a cream frame, and a small
	# pagoda-like roof over it
	_rbox(sts.paint, xf, Vector3(0.0, 6.1, z), Vector3(4.0, 0.75, 0.16), 0.05, MARKET_RED)
	_rbox(sts.paint, xf, Vector3(0.0, 6.1, z - 0.03), Vector3(4.12, 0.87, 0.12), 0.05, CREAM)
	_rbox(sts.roof, xf, Vector3(0.0, 7.2, z), Vector3(4.9, 0.05, 0.7), 0.02, Color(0.62, 0.22, 0.14))
	out.labels.append([xf * Vector3(0.0, 6.12, z - 0.2), xf.basis.get_euler().y + PI, "CHỢ TRUNG TÂM", 7.4, 3.2])
	out.labels.append([xf * Vector3(0.0, 5.08, z - 0.2), xf.basis.get_euler().y + PI, "Mở cửa 5:00 – 19:00", 3.0, 1.4])


static func _umbrella(sts: Dictionary, xf: Transform3D, p: Vector3, r: float, h: float, col: Color) -> void:
	# a big square market umbrella: 8 sagging panels on ribs, alternating
	# shades, a valance round the rim
	_rod(sts.steel, xf, p, p + Vector3(0.0, h + 0.2, 0.0), 0.028, Color(0.8, 0.8, 0.78), 6)
	var apex := p + Vector3(0.0, h + 0.35, 0.0)
	var n := 8
	for k in n:
		var a0 := TAU * float(k) / float(n) + PI / 8.0
		var a1 := TAU * float(k + 1) / float(n) + PI / 8.0
		var r0 := p + Vector3(cos(a0) * r, h - 0.1, sin(a0) * r)
		var r1 := p + Vector3(cos(a1) * r, h - 0.1, sin(a1) * r)
		var mid := (r0 + r1) * 0.5 + Vector3(0.0, 0.06, 0.0)
		var c := col if k % 2 == 0 else Color(0.96, 0.95, 0.9)
		_tri2(sts.canvas, xf * apex, xf * r0, xf * mid, c)
		_tri2(sts.canvas, xf * apex, xf * mid, xf * r1, c)
		_quad(sts.canvas, xf * r0, xf * r1, xf * (r1 + Vector3(0.0, -0.18, 0.0)), xf * (r0 + Vector3(0.0, -0.18, 0.0)), c * 0.92)
		_rod(sts.steel, xf, p + Vector3(0.0, h - 0.5, 0.0), r0, 0.01, Color(0.75, 0.75, 0.72), 3)


static func _tarp(sts: Dictionary, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, d: Vector3, sag: float, col: Color) -> void:
	# a sagging tarp between four corners (a-b front, d-c back)
	var nx := 6
	var ny := 4
	var grid: Array = []
	for j in ny + 1:
		var v := float(j) / float(ny)
		var row: Array = []
		for i in nx + 1:
			var u := float(i) / float(nx)
			var p: Vector3 = a.lerp(b, u).lerp(d.lerp(c, u), v)
			p.y -= sag * 4.0 * u * (1.0 - u) * (0.6 + 0.4 * 4.0 * v * (1.0 - v))
			row.append(p)
		grid.append(row)
	for j in ny:
		for i in nx:
			_quad(sts.canvas, xf * (grid[j][i] as Vector3), xf * (grid[j][i + 1] as Vector3), xf * (grid[j + 1][i + 1] as Vector3), xf * (grid[j + 1][i] as Vector3), col)


static func _outdoor(sts: Dictionary, xf: Transform3D, w: float, d: float, rng: RandomNumberGenerator, out: Dictionary) -> void:
	var hx := w * 0.5
	var hz := d * 0.5
	# open-air sellers along the front, under umbrellas, sitting behind low
	# trays laid on the ground
	var x := -hx + 3.0
	var i := 0
	while x < hx - 2.5:
		if absf(x) < 5.5:
			x += 3.2
			continue
		var p := Vector3(x, 0.0, -hz + 2.4)
		_umbrella(sts, xf, p + Vector3(0.0, 0.0, 0.9), 1.5, 2.3, TARPS[rng.randi() % TARPS.size()])
		var kind := rng.randi() % 3
		for k in 2:
			var c := p + Vector3(-0.45 + 0.9 * float(k), 0.0, -0.2)
			_tray(sts, xf, c + Vector3(0.0, 0.02, 0.0), 0.36)
			match kind:
				0:
					_heap(sts, xf, c + Vector3(0.0, 0.05, 0.0), 0.3, 0.14, Vector3(0.04, 0.038, 0.04), [Color(0.95, 0.55, 0.1), Color(0.9, 0.75, 0.2), Color(0.55, 0.72, 0.28)], rng, 16)
				1:
					for n in 8:
						var q := c + Vector3(rng.randf_range(-0.2, 0.2), 0.08, rng.randf_range(-0.2, 0.2))
						_sphere(sts.produce, xf, q, Vector3(0.09, 0.05, 0.13), Color(0.25, 0.55, 0.18) * rng.randf_range(0.8, 1.1), 7, 4)
				_:
					_heap(sts, xf, c + Vector3(0.0, 0.05, 0.0), 0.28, 0.1, Vector3(0.025, 0.022, 0.025), [Color(0.8, 0.12, 0.08), Color(0.9, 0.2, 0.1)], rng, 22)
		_stool(sts, xf, p + Vector3(0.0, 0.0, 0.75), PLASTIC[rng.randi() % PLASTIC.size()])
		out.cols.append([xf * Transform3D(Basis.IDENTITY, p + Vector3(0.0, 1.2, 0.9)), Vector3(0.12, 2.4, 0.12)])
		x += 3.2
		i += 1
	# a tarp-covered row of stalls down each short side
	for sx: float in [-1.0, 1.0]:
		var xx := sx * (hx - 2.6)
		for k in 4:
			var zc := -hz + 8.5 + 6.2 * float(k)
			var col := TARPS[rng.randi() % TARPS.size()]
			var a := Vector3(xx - sx * 1.6, 2.5, zc - 2.8)
			var b := Vector3(xx - sx * 1.6, 2.5, zc + 2.8)
			var c2 := Vector3(xx + sx * 1.6, 2.1, zc + 2.8)
			var d2 := Vector3(xx + sx * 1.6, 2.1, zc - 2.8)
			_tarp(sts, xf, a, b, c2, d2, 0.35, col)
			for pc: Vector3 in [a, b, c2, d2]:
				_rod(sts.wood, xf, Vector3(pc.x, 0.0, pc.z), pc, 0.045, Color(0.55, 0.42, 0.28), 6)
				out.cols.append([xf * Transform3D(Basis.IDENTITY, Vector3(pc.x, pc.y * 0.5, pc.z)), Vector3(0.12, pc.y, 0.12)])
			# a table under it
			_table(sts, xf, Vector3(xx, 0.0, zc), 2.2, 0.9, 0.75)
			out.cols.append([xf * Transform3D(Basis.IDENTITY, Vector3(xx, 0.375, zc)), Vector3(2.2, 0.75, 0.9)])
			var top := Vector3(xx, 0.78, zc)
			if k % 2 == 0:
				_fruit_goods(sts, xf, top + Vector3(0.0, 0.0, 0.0), -sx, rng)
			else:
				_household_goods(sts, xf, top, zc + 0.45, -sx, rng)
	# parked motorbikes along the back, the way people actually leave them:
	# nose-in but not squared off, gaps where a bike is missing, and loose
	# clusters rather than one continuous row. Each bike also gets a
	# collision box (missing before: players and NPCs walked straight
	# through the whole row).
	var z := hz - 2.0
	var px := -hx + 2.0
	var base_yaw := xf.basis.get_euler().y + PI * 0.5
	while px < hx - 2.0:
		var cluster := rng.randi_range(2, 5) # bikes parked close together, then a gap
		for bi in cluster:
			if px >= hx - 2.0:
				break
			if rng.randf() < 0.15: # a bike missing from the row
				px += rng.randf_range(0.85, 1.25)
				continue
			var rows := 1 if rng.randf() < 0.35 else 2
			for row in rows:
				var zz := z - float(row) * rng.randf_range(1.9, 2.5) + rng.randf_range(-0.15, 0.15)
				var yaw := base_yaw + rng.randf_range(-0.3, 0.3)
				var xx := px + rng.randf_range(-0.08, 0.08)
				var p := xf * Vector3(xx, 0.0, zz)
				out.parked.append([Transform3D(Basis(Vector3.UP, yaw), p), rng.randi() % 4])
				out.cols.append([Transform3D(Basis(Vector3.UP, yaw), p + Vector3(0.0, 0.55, 0.0)), Vector3(0.62, 1.1, 1.85)])
			px += rng.randf_range(0.85, 1.15)
		px += rng.randf_range(1.4, 2.6) # the gap between clusters


# ------------------------------------------------------------ primitives

# One triangle, wound the way Godot draws as front-facing for its normals.
static func _t3(st: SurfaceTool, p0: Vector3, n0: Vector3, p1: Vector3, n1: Vector3, p2: Vector3, n2: Vector3, c: Color) -> void:
	if (p0 - p2).cross(p0 - p1).dot(n0 + n1 + n2) < 0.0:
		_add(st, p0, n0, c)
		_add(st, p2, n2, c)
		_add(st, p1, n1, c)
	else:
		_add(st, p0, n0, c)
		_add(st, p1, n1, c)
		_add(st, p2, n2, c)


static func _add(st: SurfaceTool, p: Vector3, n: Vector3, c: Color) -> void:
	st.set_color(c)
	st.set_normal(n)
	st.add_vertex(p)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var n := (b - a).cross(d - a)
	if n.length_squared() < 1e-12:
		n = (c - b).cross(a - b)
	n = n.normalized()
	_t3(st, a, n, b, n, c, n, col)
	_t3(st, a, n, c, n, d, n, col)


static func _tri2(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (b - a).cross(c - a).normalized()
	_t3(st, a, n, b, n, c, n, col)


# An upward quad from lo to hi (local x/z) at lo.y, facing up.
static func _quad_up(st: SurfaceTool, xf: Transform3D, lo: Vector3, hi: Vector3, col: Color) -> void:
	var a := xf * Vector3(lo.x, lo.y, lo.z)
	var b := xf * Vector3(lo.x, lo.y, hi.z)
	var c := xf * Vector3(hi.x, lo.y, hi.z)
	var d := xf * Vector3(hi.x, lo.y, lo.z)
	_t3(st, a, Vector3.UP, b, Vector3.UP, c, Vector3.UP, col)
	_t3(st, a, Vector3.UP, c, Vector3.UP, d, Vector3.UP, col)


# A rounded box of half-size `h` whose edges are bevelled with radius `r`
# (two facets and smooth normals round every edge), so nothing reads as a
# hard-edged plastic block. Each face is a 4 x 4 grid: the flat middle spans
# the inner box, the outer ring bends round the edges.
static func _rbox(st: SurfaceTool, xf: Transform3D, c: Vector3, h: Vector3, r: float, col: Color) -> void:
	r = minf(r, minf(h.x, minf(h.y, h.z)) * 0.95)
	var inner := h - Vector3(r, r, r)
	var faces := [[Vector3.RIGHT, Vector3.BACK, Vector3.UP], [Vector3.LEFT, Vector3.FORWARD, Vector3.UP], [Vector3.UP, Vector3.RIGHT, Vector3.BACK],
		[Vector3.DOWN, Vector3.RIGHT, Vector3.FORWARD], [Vector3.BACK, Vector3.LEFT, Vector3.UP], [Vector3.FORWARD, Vector3.RIGHT, Vector3.UP]]
	var place := [-1.0, -1.0, 1.0, 1.0]
	var bend := [-1.0, 0.0, 0.0, 1.0]
	var nb := xf.basis
	for fc: Array in faces:
		var nrm: Vector3 = fc[0]
		var u: Vector3 = fc[1]
		var v: Vector3 = fc[2]
		var grid: Array = []
		for j in 4:
			var row: Array = []
			for i in 4:
				var q: Vector3 = nrm + u * float(place[i]) + v * float(place[j])
				var core := Vector3(q.x * inner.x, q.y * inner.y, q.z * inner.z)
				var dirv: Vector3 = (nrm + u * float(bend[i]) + v * float(bend[j])).normalized()
				row.append([xf * (c + core + dirv * r), (nb * dirv).normalized()])
			grid.append(row)
		for j in 3:
			for i in 3:
				var p00: Array = grid[j][i]
				var p10: Array = grid[j][i + 1]
				var p11: Array = grid[j + 1][i + 1]
				var p01: Array = grid[j + 1][i]
				_t3(st, p00[0], p00[1], p10[0], p10[1], p11[0], p11[1], col)
				_t3(st, p00[0], p00[1], p11[0], p11[1], p01[0], p01[1], col)


# A vertical frustum (r0 at the bottom, r1 at the top), smooth sides.
static func _cyl(st: SurfaceTool, xf: Transform3D, c: Vector3, r0: float, r1: float, h: float, col: Color, seg: int, cap: bool) -> void:
	var slope := (r0 - r1) / maxf(h, 0.001)
	for k in seg:
		var a0 := TAU * float(k) / float(seg)
		var a1 := TAU * float(k + 1) / float(seg)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var n0 := (xf.basis * (d0 + Vector3(0.0, slope, 0.0))).normalized()
		var n1 := (xf.basis * (d1 + Vector3(0.0, slope, 0.0))).normalized()
		var b0 := xf * (c + d0 * r0)
		var b1 := xf * (c + d1 * r0)
		var t0 := xf * (c + d0 * r1 + Vector3(0.0, h, 0.0))
		var t1 := xf * (c + d1 * r1 + Vector3(0.0, h, 0.0))
		_t3(st, b0, n0, t1, n1, b1, n1, col)
		_t3(st, b0, n0, t0, n0, t1, n1, col)
		if cap:
			var up := xf.basis * Vector3.UP
			_t3(st, xf * (c + Vector3(0.0, h, 0.0)), up, t1, up, t0, up, col)


# A lathe: rings of [radius, height] around a vertical axis at c.
static func _lathe(st: SurfaceTool, xf: Transform3D, c: Vector3, rings: Array[Vector2], col: Color, seg: int) -> void:
	for j in rings.size() - 1:
		var ra: Vector2 = rings[j]
		var rb: Vector2 = rings[j + 1]
		var slope := (ra.x - rb.x) / maxf(rb.y - ra.y, 0.001)
		for k in seg:
			var a0 := TAU * float(k) / float(seg)
			var a1 := TAU * float(k + 1) / float(seg)
			var d0 := Vector3(cos(a0), 0.0, sin(a0))
			var d1 := Vector3(cos(a1), 0.0, sin(a1))
			var n0 := (xf.basis * (d0 + Vector3(0.0, slope, 0.0))).normalized()
			var n1 := (xf.basis * (d1 + Vector3(0.0, slope, 0.0))).normalized()
			var p00 := xf * (c + d0 * ra.x + Vector3(0.0, ra.y, 0.0))
			var p10 := xf * (c + d1 * ra.x + Vector3(0.0, ra.y, 0.0))
			var p01 := xf * (c + d0 * rb.x + Vector3(0.0, rb.y, 0.0))
			var p11 := xf * (c + d1 * rb.x + Vector3(0.0, rb.y, 0.0))
			_t3(st, p00, n0, p11, n1, p10, n1, col)
			_t3(st, p00, n0, p01, n0, p11, n1, col)


# An open basin: an outer wall, an inner wall a little in and a bottom.
static func _bowl(st: SurfaceTool, xf: Transform3D, c: Vector3, r_top: float, r_bot: float, h: float, col: Color, seg: int) -> void:
	var outer: Array[Vector2] = [Vector2(r_bot, 0.0), Vector2(r_top, h), Vector2(r_top * 1.04, h + 0.01)]
	_lathe(st, xf, c, outer, col, seg)
	var inner: Array[Vector2] = [Vector2(r_top * 0.97, h), Vector2(r_bot * 0.95, 0.015)]
	_lathe(st, xf, c, inner, col * 0.9, seg)
	_disc(st, xf, c + Vector3(0.0, 0.015, 0.0), r_bot * 0.95, col * 0.85, seg)


static func _disc(st: SurfaceTool, xf: Transform3D, c: Vector3, r: float, col: Color, seg: int) -> void:
	var up := xf.basis * Vector3.UP
	for k in seg:
		var a0 := TAU * float(k) / float(seg)
		var a1 := TAU * float(k + 1) / float(seg)
		_t3(st, xf * c, up, xf * (c + Vector3(cos(a1), 0.0, sin(a1)) * r), up, xf * (c + Vector3(cos(a0), 0.0, sin(a0)) * r), up, col)


static func _cone_shade(st: SurfaceTool, xf: Transform3D, c: Vector3, r: float, h: float, col: Color) -> void:
	var rings: Array[Vector2] = [Vector2(r, -h), Vector2(r * 0.25, 0.0)]
	_lathe(st, xf, c, rings, col, 10)


# An ellipsoid (radii rad) at c.
static func _sphere(st: SurfaceTool, xf: Transform3D, c: Vector3, rad: Vector3, col: Color, seg: int, rings: int) -> void:
	var prev: Array = []
	for j in rings + 1:
		var phi := PI * float(j) / float(rings)
		var row: Array = []
		for k in seg + 1:
			var th := TAU * float(k) / float(seg)
			var unit := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			var p := c + Vector3(unit.x * rad.x, unit.y * rad.y, unit.z * rad.z)
			var nrm := Vector3(unit.x / maxf(rad.x, 1e-4), unit.y / maxf(rad.y, 1e-4), unit.z / maxf(rad.z, 1e-4)).normalized()
			row.append([xf * p, (xf.basis * nrm).normalized()])
		if j > 0:
			for k in seg:
				var a: Array = prev[k]
				var b: Array = prev[k + 1]
				var cc: Array = row[k + 1]
				var d: Array = row[k]
				if j > 1:
					_t3(st, a[0], a[1], b[0], b[1], cc[0], cc[1], col)
				if j < rings:
					_t3(st, a[0], a[1], cc[0], cc[1], d[0], d[1], col)
		prev = row


# A round rod between two local points.
static func _rod(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, r: float, col: Color, seg: int = 6) -> void:
	var wa := xf * a
	var wb := xf * b
	var axis := wb - wa
	if axis.length_squared() < 1e-8:
		return
	var dir := axis.normalized()
	var side := dir.cross(Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT).normalized()
	var up := side.cross(dir).normalized()
	for k in seg:
		var a0 := TAU * float(k) / float(seg)
		var a1 := TAU * float(k + 1) / float(seg)
		var n0 := side * cos(a0) + up * sin(a0)
		var n1 := side * cos(a1) + up * sin(a1)
		_t3(st, wa + n0 * r, n0, wb + n1 * r, n1, wa + n1 * r, n1, col)
		_t3(st, wa + n0 * r, n0, wb + n0 * r, n0, wb + n1 * r, n1, col)


# A straight bar between two local corners (a rounded box).
static func _bar(st: SurfaceTool, xf: Transform3D, lo: Vector3, hi: Vector3, _tilt: Vector3, col: Color) -> void:
	var c := (lo + hi) * 0.5
	var h := (hi - lo).abs() * 0.5
	_rbox(st, xf, c, h, minf(0.02, minf(h.y, h.z) * 0.9), col)

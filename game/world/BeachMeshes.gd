extends RefCounted
# game/world/BeachMeshes.gd — the resorts and the beach, rebuilt for realism
# ("enhance luôn biển và resort cho chân thực hơn"): stilted bamboo
# bungalows under layered thatch with verandas and steps, a terrace pool with
# tiled basin and timber deck, a railed pier with lamps and a thatched
# gazebo at its end, a beach bar, a lifeguard tower, basket boats (thuyền
# thúng) and a fishing boat drawn up on the sand, a volleyball net, proper
# umbrellas and loungers — every solid piece with a collider.
#
# Pure SurfaceTool work into per-material tools (`sts`, see KEYS) plus a
# collider list (`cols`: [Transform3D, Vector3 size]), so WorldCoast runs it
# on a worker thread. Box helpers come from TownMeshes.

const TownMeshes = preload("res://game/world/TownMeshes.gd")
const TEX := "res://assets/thirdparty/polyhaven/textures/"
const KEYS := ["thatch", "planks", "bamboo", "tiles", "trim", "canvas", "glass"]

const WOOD := Color(0.62, 0.62, 0.64) # tints the plank texture (already brown)
const WOOD_DARK := Color(0.42, 0.33, 0.25)
const THATCH_TINT := Color(1.25, 1.02, 0.66) # warm dry straw (the scan is grey)
const CANVAS: Array[Color] = [Color(0.92, 0.3, 0.22), Color(0.98, 0.84, 0.3), Color(0.22, 0.55, 0.85), Color(0.95, 0.95, 0.92), Color(0.2, 0.62, 0.45)]

static var _mats := {}


static func mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	match key:
		"thatch":
			_tex(m, "thatch_roof_angled", 2.2)
			m.roughness = 0.95
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"planks":
			_tex(m, "plank_flooring_02", 2.0)
			m.roughness = 0.8
		"bamboo":
			_tex(m, "bamboo_wall", 1.6)
			m.roughness = 0.75
		"tiles":
			_tex(m, "blue_floor_tiles_01", 1.2)
			m.roughness = 0.35
		"glass":
			m.roughness = 0.1
			m.metallic = 0.5
		"canvas":
			m.roughness = 0.85
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_:
			m.roughness = 0.7
	_mats[key] = m
	return m


static func _tex(m: StandardMaterial3D, id: String, scale_m: float) -> void:
	var base := TEX + id + "/" + id + "_1k_"
	if not ResourceLoader.exists(base + "diffuse.jpg"):
		return
	m.albedo_texture = load(base + "diffuse.jpg")
	m.normal_enabled = true
	m.normal_texture = load(base + "normal.jpg")
	m.normal_scale = 0.8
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


# ------------------------------------------------------------ primitives

static func _box(st: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, s: Vector3, col: Color) -> void:
	TownMeshes._lbox(st, base, basis, c, s, col)


static func _solid(sts: Dictionary, key: String, cols: Array, base: Vector3, basis: Basis, c: Vector3, s: Vector3, col: Color) -> void:
	TownMeshes._lbox(sts[key], base, basis, c, s, col)
	TownMeshes._col(cols, base, basis, c, s)


# A hip roof: eaves at y0 over a hx × hz half-footprint, ridge `h` above.
static func _hip_roof(st: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, hx: float, hz: float, h: float, col: Color) -> void:
	var along_x := hx >= hz
	var r := absf(hx - hz)
	var a := base + basis * (c + Vector3(-hx, 0.0, -hz))
	var b := base + basis * (c + Vector3(hx, 0.0, -hz))
	var cc := base + basis * (c + Vector3(hx, 0.0, hz))
	var d := base + basis * (c + Vector3(-hx, 0.0, hz))
	var r0: Vector3
	var r1: Vector3
	if along_x:
		r0 = base + basis * (c + Vector3(-r, h, 0.0))
		r1 = base + basis * (c + Vector3(r, h, 0.0))
		TownMeshes._quad(st, a, b, r1, r0, basis * Vector3(0, 1, -1), col)
		TownMeshes._quad(st, cc, d, r0, r1, basis * Vector3(0, 1, 1), col)
		TownMeshes._tri(st, d, a, r0, basis * Vector3(-1, 1, 0), col * 0.95)
		TownMeshes._tri(st, b, cc, r1, basis * Vector3(1, 1, 0), col * 0.95)
	else:
		r0 = base + basis * (c + Vector3(0.0, h, -r))
		r1 = base + basis * (c + Vector3(0.0, h, r))
		TownMeshes._quad(st, d, a, r0, r1, basis * Vector3(-1, 1, 0), col)
		TownMeshes._quad(st, b, cc, r1, r0, basis * Vector3(1, 1, 0), col)
		TownMeshes._tri(st, a, b, r0, basis * Vector3(0, 1, -1), col * 0.95)
		TownMeshes._tri(st, cc, d, r1, basis * Vector3(0, 1, 1), col * 0.95)
	# the soffit under the eaves
	TownMeshes._quad(st, a, b, cc, d, basis * Vector3.DOWN, col * 0.6)


# Two stacked hip roofs read as a thick layered thatch, with a ridge cap.
static func _thatch(sts: Dictionary, base: Vector3, basis: Basis, c: Vector3, hx: float, hz: float, h: float) -> void:
	_hip_roof(sts.thatch, base, basis, c, hx, hz, h, THATCH_TINT)
	_hip_roof(sts.thatch, base, basis, c + Vector3(0.0, -0.18, 0.0), hx + 0.12, hz + 0.12, h + 0.02, THATCH_TINT * 0.8)
	var ridge := maxf(absf(hx - hz), 0.2)
	var s := Vector3(ridge * 2.0 + 0.3, 0.16, 0.3) if hx >= hz else Vector3(0.3, 0.16, ridge * 2.0 + 0.3)
	_box(sts.trim, base, basis, c + Vector3(0.0, h + 0.04, 0.0), s, WOOD_DARK)


static func _post(st: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, h: float, r: float, col: Color) -> void:
	TownMeshes._cyl_local(st, base, basis, c, r, h, col, 8)


# A railing along local x from x0 to x1 at z, deck height y.
static func _rail(sts: Dictionary, cols: Array, base: Vector3, basis: Basis, x0: float, x1: float, z: float, y: float, along_z := false) -> void:
	var len := absf(x1 - x0)
	var mid := (x0 + x1) * 0.5
	var n := maxi(1, int(len / 1.2))
	for i in n + 1:
		var t := x0 + (x1 - x0) * float(i) / float(n)
		var p := Vector3(z, y, t) if along_z else Vector3(t, y, z)
		_box(sts.planks, base, basis, p + Vector3(0, 0.5, 0), Vector3(0.09, 1.0, 0.09), WOOD)
	for hy in [0.95, 0.5]:
		var c := Vector3(z, y + hy, mid) if along_z else Vector3(mid, y + hy, z)
		var s := Vector3(0.07, 0.07, len) if along_z else Vector3(len, 0.07, 0.07)
		_box(sts.planks, base, basis, c, s, WOOD * 1.05)
	var cc := Vector3(z, y + 0.5, mid) if along_z else Vector3(mid, y + 0.5, z)
	var cs := Vector3(0.12, 1.0, len) if along_z else Vector3(len, 1.0, 0.12)
	TownMeshes._col(cols, base, basis, cc, cs)


# ------------------------------------------------------------ bungalow

# A stilted bungalow: floor 0.9 m up on posts, bamboo walls with a glass door
# and shuttered windows, a veranda with railing, chairs and steps down to the
# sand, all under a deep layered thatch. The front (-z local) faces the sea.
static func bungalow(sts: Dictionary, cols: Array, lot: Dictionary, ground_y: float, seed_id: int) -> void:
	var rng := TownMeshes.lot_rng(seed_id)
	var w: float = maxf(5.0, float(lot.get("w", 6.0)))
	var d: float = maxf(5.0, float(lot.get("d", 7.0)))
	var hw := w * 0.5
	var hd := d * 0.5
	var basis := Basis(Vector3.UP, float(lot.get("yaw", 0.0)))
	var base := Vector3(float(lot.x), ground_y, float(lot.z))
	var fy := 0.9
	var ver := 2.2 # veranda depth
	var wall_h := 2.7
	# stilts under house and veranda
	for ix in 3:
		for iz in 4:
			var px := -hw + 0.3 + (w - 0.6) * float(ix) / 2.0
			var pz := -hd - ver + 0.3 + (d + ver - 0.6) * float(iz) / 3.0
			_post(sts.planks, base, basis, Vector3(px, -0.3, pz), fy + 0.3, 0.12, WOOD_DARK)
	# floor + veranda deck (collidable)
	_solid(sts, "planks", cols, base, basis, Vector3(0.0, fy - 0.1, -ver * 0.5), Vector3(w + 0.2, 0.2, d + ver), WOOD * 1.1)
	# the room: bamboo walls
	var walls := [[Vector3(0.0, fy + wall_h * 0.5, hd - 0.08), Vector3(w, wall_h, 0.16)],
		[Vector3(-hw + 0.08, fy + wall_h * 0.5, 0.0), Vector3(0.16, wall_h, d)],
		[Vector3(hw - 0.08, fy + wall_h * 0.5, 0.0), Vector3(0.16, wall_h, d)],
		[Vector3(-hw * 0.6 - 0.1, fy + wall_h * 0.5, -hd + 0.08), Vector3(w * 0.4 - 0.2, wall_h, 0.16)],
		[Vector3(hw * 0.6 + 0.1, fy + wall_h * 0.5, -hd + 0.08), Vector3(w * 0.4 - 0.2, wall_h, 0.16)]]
	for wl: Array in walls:
		_solid(sts, "bamboo", cols, base, basis, wl[0], wl[1], Color(1, 1, 1))
	# over the door: a lintel; the doorway itself is a glass door ajar
	_box(sts.bamboo, base, basis, Vector3(0.0, fy + wall_h - 0.3, -hd + 0.08), Vector3(w * 0.2 + 0.4, 0.6, 0.16), Color(1, 1, 1))
	TownMeshes._lbox_faces(sts.glass, base, basis, Vector3(-0.35, fy + 1.05, -hd - 0.3), Vector3(0.05, 2.1, 0.9), TownMeshes.GLASS_COLOR * 2.0, ["left", "right"])
	# windows with open shutters on the sides and the front
	for side: float in [-1.0, 1.0]:
		var sb := Basis(Vector3.UP, float(lot.get("yaw", 0.0)) + side * PI * 0.5)
		TownMeshes._window(sts.trim, sts.glass, base, sb, Vector3(0.0, fy + 1.5, -hw - 0.02), 1.1, 1.1, rng)
		TownMeshes._window(sts.trim, sts.glass, base, basis, Vector3(side * hw * 0.62, fy + 1.5, -hd - 0.02), 1.0, 1.0, rng)
	# veranda railing (a gap for the steps) and the steps down to the sand
	var fz := -hd - ver + 0.06
	_rail(sts, cols, base, basis, -hw + 0.05, -0.75, fz, fy)
	_rail(sts, cols, base, basis, 0.75, hw - 0.05, fz, fy)
	_rail(sts, cols, base, basis, -hd - ver + 0.1, -hd, -hw + 0.06, fy, true)
	_rail(sts, cols, base, basis, -hd - ver + 0.1, -hd, hw - 0.06, fy, true)
	for s in 4:
		var top := maxf(fy - 0.225 * float(s + 1), 0.06)
		_solid(sts, "planks", cols, base, basis, Vector3(0.0, top * 0.5, fz - 0.3 - 0.3 * float(s)), Vector3(1.4, top, 0.32), WOOD)
	# veranda furniture: two deck chairs, a little table, a hanging lantern
	for side: float in [-1.0, 1.0]:
		var cpos := Vector3(side * hw * 0.55, fy, -hd - ver * 0.5)
		_box(sts.planks, base, basis, cpos + Vector3(0.0, 0.22, 0.0), Vector3(0.6, 0.06, 0.65), WOOD * 1.2)
		_box(sts.planks, base, basis, cpos + Vector3(0.0, 0.5, 0.33), Vector3(0.6, 0.55, 0.06), WOOD * 1.2)
		_box(sts.canvas, base, basis, cpos + Vector3(0.0, 0.27, -0.02), Vector3(0.52, 0.05, 0.55), CANVAS[(seed_id + int(side > 0.0)) % CANVAS.size()])
		TownMeshes._col(cols, base, basis, cpos + Vector3(0.0, 0.35, 0.0), Vector3(0.6, 0.7, 0.65))
	_box(sts.planks, base, basis, Vector3(0.0, fy + 0.35, -hd - ver * 0.5), Vector3(0.5, 0.05, 0.5), WOOD_DARK)
	_post(sts.planks, base, basis, Vector3(0.0, fy, -hd - ver * 0.5), 0.35, 0.05, WOOD_DARK)
	TownMeshes._cyl_local(sts.trim, base, basis, Vector3(hw - 0.5, fy + wall_h - 0.4, -hd - ver + 0.4), 0.13, 0.3, Color(1.4, 1.1, 0.6), 8)
	# inside: a bed with white linen, a bedside table and a lamp
	var bed_c := Vector3(0.0, fy, hd * 0.35)
	_solid(sts, "planks", cols, base, basis, bed_c + Vector3(0.0, 0.22, 0.0), Vector3(1.7, 0.44, 2.1), WOOD_DARK)
	_box(sts.canvas, base, basis, bed_c + Vector3(0.0, 0.5, -0.05), Vector3(1.62, 0.14, 1.95), Color(0.97, 0.97, 0.95))
	for px: float in [-0.4, 0.4]:
		_box(sts.canvas, base, basis, bed_c + Vector3(px, 0.62, 0.8), Vector3(0.6, 0.12, 0.35), Color(0.99, 0.99, 0.97))
	_box(sts.canvas, base, basis, bed_c + Vector3(0.0, 0.58, -0.45), Vector3(1.64, 0.04, 0.9), CANVAS[seed_id % CANVAS.size()])
	_solid(sts, "planks", cols, base, basis, bed_c + Vector3(1.25, 0.3, 0.8), Vector3(0.45, 0.6, 0.45), WOOD_DARK)
	TownMeshes._cyl_local(sts.trim, base, basis, bed_c + Vector3(1.25, 0.6, 0.8), 0.12, 0.35, Color(1.4, 1.2, 0.8), 8)
	# thatch over room and veranda
	_thatch(sts, base, basis, Vector3(0.0, fy + wall_h, -ver * 0.5), hw + 0.9, (d + ver) * 0.5 + 0.8, 2.3)
	# a boardwalk from the steps down to the sand
	_box(sts.planks, base, basis, Vector3(0.0, 0.06, fz - 1.6 - 2.0), Vector3(1.3, 0.1, 4.0), WOOD * 0.95)


# ------------------------------------------------------------ pool terrace

# A terrace pool (the ground cannot be dug): a timber deck 1 m up around a
# tiled basin, steps down to the sand, loungers and umbrellas on the deck.
# Returns the water surface's centre/size/yaw for the caller's water plane.
static func pool(sts: Dictionary, cols: Array, p: Dictionary, ground_y: float, seed_id: int) -> Array:
	var rng := TownMeshes.lot_rng(seed_id)
	var w: float = float(p.get("w", 24.0))
	var d: float = float(p.get("d", 12.0))
	var basis := Basis(Vector3.UP, float(p.get("yaw", 0.0)))
	var base := Vector3(float(p.x), ground_y, float(p.z))
	var ty := 1.0 # the terrace top
	var rim := 3.0 # deck width around the basin
	var hw := w * 0.5
	var hd := d * 0.5
	var ow := hw + rim
	var od := hd + rim
	# the deck ring (4 slabs) and the retaining wall under it
	for side: float in [-1.0, 1.0]:
		_solid(sts, "planks", cols, base, basis, Vector3(0.0, ty - 0.1, side * (hd + rim * 0.5)), Vector3(ow * 2.0, 0.2, rim), WOOD * 1.1)
		_solid(sts, "planks", cols, base, basis, Vector3(side * (hw + rim * 0.5), ty - 0.1, 0.0), Vector3(rim, 0.2, d), WOOD * 1.1)
		_box(sts.trim, base, basis, Vector3(0.0, (ty - 0.2) * 0.5, side * od), Vector3(ow * 2.0, ty - 0.2, 0.3), Color(0.82, 0.78, 0.7))
		_box(sts.trim, base, basis, Vector3(side * ow, (ty - 0.2) * 0.5, 0.0), Vector3(0.3, ty - 0.2, od * 2.0), Color(0.82, 0.78, 0.7))
	# the basin: tiled walls and floor
	for side: float in [-1.0, 1.0]:
		TownMeshes._lbox_faces(sts.tiles, base, basis, Vector3(0.0, ty * 0.5, side * (hd + 0.05)), Vector3(w, ty, 0.1), Color(0.8, 0.95, 1.0), ["back" if side < 0.0 else "front"])
		TownMeshes._lbox_faces(sts.tiles, base, basis, Vector3(side * (hw + 0.05), ty * 0.5, 0.0), Vector3(0.1, ty, d), Color(0.8, 0.95, 1.0), ["right" if side < 0.0 else "left"])
		TownMeshes._col(cols, base, basis, Vector3(0.0, ty * 0.5, side * (hd + 0.15)), Vector3(w, ty, 0.3))
		TownMeshes._col(cols, base, basis, Vector3(side * (hw + 0.15), ty * 0.5, 0.0), Vector3(0.3, ty, d))
	_solid(sts, "tiles", cols, base, basis, Vector3(0.0, 0.05, 0.0), Vector3(w, 0.1, d), Color(0.75, 0.92, 1.0))
	# a coping stone lip around the water
	for side: float in [-1.0, 1.0]:
		_box(sts.trim, base, basis, Vector3(0.0, ty + 0.02, side * (hd + 0.2)), Vector3(w + 0.8, 0.06, 0.4), Color(0.92, 0.9, 0.85))
		_box(sts.trim, base, basis, Vector3(side * (hw + 0.2), ty + 0.02, 0.0), Vector3(0.4, 0.06, d), Color(0.92, 0.9, 0.85))
	# steps from the sand up to the deck on the sea side (-z)
	for s in 4:
		_solid(sts, "planks", cols, base, basis, Vector3(0.0, 0.125 + 0.25 * float(s) - 0.125, -od - 1.2 + 0.3 * float(s)), Vector3(3.0, 0.25 * float(s + 1), 0.3), WOOD)
	# loungers and umbrellas along both long sides of the pool
	var n := int(w / 3.2)
	for side: float in [-1.0, 1.0]:
		for i in n:
			var x := -hw + 1.6 + float(i) * 3.2
			var lp := base + basis * Vector3(x, ty, side * (hd + rim * 0.55))
			lounger(sts, cols, lp, float(p.get("yaw", 0.0)) + (0.0 if side > 0.0 else PI), rng)
			if i % 2 == 0:
				umbrella(sts, cols, base + basis * Vector3(x + 1.1, ty, side * (hd + rim * 0.7)), rng.randf() * TAU, rng, rng.randf() < 0.4)
	return [base + basis * Vector3(0.0, ty - 0.12, 0.0), Vector2(w, d), float(p.get("yaw", 0.0))]


# ------------------------------------------------------------ beach furniture

static func lounger(sts: Dictionary, cols: Array, pos: Vector3, yaw: float, rng: RandomNumberGenerator) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var col: Color = CANVAS[rng.randi() % CANVAS.size()]
	for lx: float in [-0.3, 0.3]:
		for lz: float in [-0.8, 0.6]:
			_box(sts.planks, pos, basis, Vector3(lx, 0.15, lz), Vector3(0.05, 0.3, 0.05), WOOD)
	_box(sts.planks, pos, basis, Vector3(0.0, 0.32, -0.15), Vector3(0.66, 0.06, 1.3), WOOD * 1.15)
	_box(sts.canvas, pos, basis, Vector3(0.0, 0.38, -0.2), Vector3(0.6, 0.06, 1.15), col)
	# the backrest, tilted up at the head end
	var bb := basis * Basis(Vector3.RIGHT, -0.9)
	_box(sts.planks, pos + basis * Vector3(0.0, 0.62, 0.72), bb, Vector3.ZERO, Vector3(0.66, 0.06, 0.7), WOOD * 1.15)
	_box(sts.canvas, pos + basis * Vector3(0.0, 0.64, 0.68), bb, Vector3(0.0, 0.04, 0.0), Vector3(0.6, 0.05, 0.62), col)
	TownMeshes._col(cols, pos, basis, Vector3(0.0, 0.3, 0.0), Vector3(0.66, 0.6, 1.9))


static func umbrella(sts: Dictionary, cols: Array, pos: Vector3, yaw: float, rng: RandomNumberGenerator, thatched := false) -> void:
	var basis := Basis(Vector3.UP, yaw)
	TownMeshes._cyl_local(sts.trim, pos, basis, Vector3.ZERO, 0.035, 2.45, Color(0.85, 0.85, 0.82), 6)
	TownMeshes._col(cols, pos, basis, Vector3(0.0, 1.1, 0.0), Vector3(0.12, 2.2, 0.12))
	var r := 1.35 if not thatched else 1.5
	var top := pos + Vector3(0.0, 2.65 if not thatched else 2.8, 0.0)
	var segs := 10
	var ca: Color = CANVAS[rng.randi() % CANVAS.size()]
	var cb := Color(0.97, 0.97, 0.94)
	for i in segs:
		var a0 := TAU * float(i) / float(segs) + yaw
		var a1 := TAU * float(i + 1) / float(segs) + yaw
		var p0 := pos + Vector3(cos(a0) * r, 2.2, sin(a0) * r)
		var p1 := pos + Vector3(cos(a1) * r, 2.2, sin(a1) * r)
		if thatched:
			TownMeshes._tri(sts.thatch, top, p0 + Vector3(0, -0.15, 0), p1 + Vector3(0, -0.15, 0), Vector3.UP, THATCH_TINT)
		else:
			TownMeshes._tri(sts.canvas, top, p0, p1, Vector3.UP, ca if i % 2 == 0 else cb)
			# the scalloped valance hanging from the rim
			TownMeshes._quad(sts.canvas, p0, p1, p1 + Vector3(0, -0.14, 0), p0 + Vector3(0, -0.14, 0), (p0 + p1) * 0.5 - pos - Vector3(0, 2.2, 0), ca if i % 2 == 0 else cb)


# ------------------------------------------------------------ pier

static func pier(sts: Dictionary, cols: Array, terrain, p0: Vector2, p1: Vector2, width: float, seed_id: int) -> void:
	var rng := TownMeshes.lot_rng(seed_id)
	var length: float = p0.distance_to(p1)
	if length < 1.0:
		return
	var dir: Vector2 = (p1 - p0) / length
	var yaw := atan2(dir.x, dir.y)
	var basis := Basis(Vector3.UP, yaw)
	var y0: float = maxf(terrain.height(p0.x, p0.y), 0.4)
	var deck_y := y0 + 0.9
	var base := Vector3(p0.x, 0.0, p0.y)
	var hw := width * 0.5
	# deck (planks), stringers, railings
	_solid(sts, "planks", cols, base, basis, Vector3(0.0, deck_y - 0.08, length * 0.5), Vector3(width, 0.16, length), WOOD * 1.1)
	# stairs up from the sand at the landward end (treads <= 0.22 m, which
	# the player's step-up climbs), with handrails
	var g0: float = terrain.height(p0.x - dir.x * 3.0, p0.y - dir.y * 3.0)
	var rise := deck_y - g0
	var nsteps := maxi(1, int(ceil(rise / 0.22)))
	var tread := 0.34
	for k in nsteps:
		var top := g0 + rise * float(k + 1) / float(nsteps)
		var zc := -tread * (float(nsteps - k) - 0.5)
		var ht := top - g0 + 0.2
		_solid(sts, "planks", cols, base, basis, Vector3(0.0, top - ht * 0.5, zc), Vector3(width, ht, tread), WOOD * 1.05)
	for side: float in [-1.0, 1.0]:
		var a := base + basis * Vector3(side * (hw - 0.05), g0 + 1.0, -tread * float(nsteps))
		var b := base + basis * Vector3(side * (hw - 0.05), deck_y + 1.0, 0.0)
		TownMeshes._rod(sts.planks, a, b, 0.05, WOOD)
		TownMeshes._rod(sts.planks, a, a - Vector3(0.0, 1.0, 0.0), 0.05, WOOD)
	for side: float in [-1.0, 1.0]:
		_box(sts.planks, base, basis, Vector3(side * (hw - 0.1), deck_y - 0.3, length * 0.5), Vector3(0.18, 0.3, length), WOOD_DARK)
		_rail(sts, cols, base, basis, 0.5, length - 6.0, side * (hw - 0.05), deck_y, true)
	# pilings down to the sea floor every 3 m, lamp posts every 15 m
	var n := int(length / 3.0)
	for i in n + 1:
		var z := float(i) * length / float(n)
		var wp := p0 + dir * z
		var floor_y: float = terrain.height(wp.x, wp.y)
		for side: float in [-1.0, 1.0]:
			var ph := deck_y - floor_y + 0.3
			_post(sts.planks, base, basis, Vector3(side * (hw - 0.15), deck_y - ph, z), ph, 0.14, WOOD_DARK * 0.9)
		if i % 5 == 2:
			var lp := Vector3(hw - 0.05, deck_y, z)
			_post(sts.trim, base, basis, lp, 2.6, 0.05, Color(0.2, 0.2, 0.22))
			TownMeshes._lbox(sts.trim, base, basis, lp + Vector3(0.0, 2.7, 0.0), Vector3(0.28, 0.35, 0.28), Color(1.5, 1.3, 0.9))
	# the gazebo at the end: posts, benches and a thatched roof
	var gz := length - 3.0
	var gs := maxf(width + 2.0, 5.0)
	_solid(sts, "planks", cols, base, basis, Vector3(0.0, deck_y - 0.08, gz), Vector3(gs, 0.16, 6.0), WOOD * 1.1)
	for cx: float in [-1.0, 1.0]:
		for cz: float in [-1.0, 1.0]:
			_post(sts.planks, base, basis, Vector3(cx * (gs * 0.5 - 0.2), deck_y, gz + cz * 2.8), 2.7, 0.12, WOOD_DARK)
			TownMeshes._col(cols, base, basis, Vector3(cx * (gs * 0.5 - 0.2), deck_y + 1.35, gz + cz * 2.8), Vector3(0.25, 2.7, 0.25))
		_solid(sts, "planks", cols, base, basis, Vector3(cx * (gs * 0.5 - 0.5), deck_y + 0.25, gz), Vector3(0.5, 0.5, 4.0), WOOD)
	_rail(sts, cols, base, basis, -gs * 0.5, gs * 0.5, gz + 3.0, deck_y)
	_thatch(sts, base, basis, Vector3(0.0, deck_y + 2.7, gz), gs * 0.5 + 0.6, 3.6, 1.8)
	# a basket boat and a longtail moored alongside
	var bz := length * rng.randf_range(0.45, 0.7)
	var bp := p0 + dir * bz
	var side_v := Vector2(-dir.y, dir.x) * (hw + 1.6)
	basket_boat(sts, cols, Vector3(bp.x + side_v.x, 0.05, bp.y + side_v.y), rng)
	var fp := p0 + dir * (bz + 12.0) - side_v * 1.4
	fishing_boat(sts, cols, Vector3(fp.x, 0.1, fp.y), yaw + rng.randf_range(-0.2, 0.2), rng, true)


# ------------------------------------------------------------ boats

# A Meshy model placed instead of the drawn one, when the job lets it
# (`sts._meshy`: the names it may use, set on the main thread; the placements
# go to `sts._placed` and WorldCoast instances them with their colliders).
static func _meshy(sts: Dictionary, name: String, xf: Transform3D) -> bool:
	if not (sts.get("_meshy", {}) as Dictionary).has(name):
		return false
	(sts._placed as Array).append([name, xf])
	return true


# Thuyền thúng: a round woven basket boat, tarred dark, with a paddle.
static func basket_boat(sts: Dictionary, cols: Array, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var r := rng.randf_range(0.9, 1.15)
	# on the water (a pier's mooring, pos at sea level) it floats a third deep
	var sink := Vector3(0.0, 0.22 if pos.y < 0.15 else 0.0, 0.0)
	if _meshy(sts, "basket_boat", Transform3D(Basis(Vector3.UP, fposmod(pos.x * 1.7 + pos.z * 0.37, TAU)), pos - sink)):
		return
	var rings := [[0.0, r * 0.55], [0.18, r * 0.85], [0.38, r], [0.52, r * 1.02]]
	var segs := 16
	for k in rings.size() - 1:
		var a: Array = rings[k]
		var b: Array = rings[k + 1]
		for i in segs:
			var t0 := TAU * float(i) / float(segs)
			var t1 := TAU * float(i + 1) / float(segs)
			var q0 := pos + Vector3(cos(t0) * float(a[1]), float(a[0]), sin(t0) * float(a[1]))
			var q1 := pos + Vector3(cos(t1) * float(a[1]), float(a[0]), sin(t1) * float(a[1]))
			var q2 := pos + Vector3(cos(t1) * float(b[1]), float(b[0]), sin(t1) * float(b[1]))
			var q3 := pos + Vector3(cos(t0) * float(b[1]), float(b[0]), sin(t0) * float(b[1]))
			var out := Vector3(cos(t0), 0.3, sin(t0))
			TownMeshes._quad(sts.bamboo, q0, q1, q2, q3, out, Color(0.35, 0.28, 0.2))
			TownMeshes._quad(sts.bamboo, q0, q3, q2, q1, -out, Color(0.55, 0.45, 0.3))
	TownMeshes._cyl_local(sts.bamboo, pos, Basis.IDENTITY, Vector3.ZERO, r * 0.55, 0.02, Color(0.45, 0.36, 0.24), segs)
	TownMeshes._rod(sts.planks, pos + Vector3(-r * 0.4, 0.5, 0.0), pos + Vector3(r * 1.3, 0.1, 0.4), 0.03, WOOD)
	TownMeshes._col(cols, pos, Basis.IDENTITY, Vector3(0.0, 0.26, 0.0), Vector3(r * 1.8, 0.52, r * 1.8))


# A small wooden fishing boat: a lofted hull painted blue with a red strake,
# benches, a little wheelhouse; `afloat` sits it at sea level.
static func fishing_boat(sts: Dictionary, cols: Array, pos: Vector3, yaw: float, rng: RandomNumberGenerator, afloat := false) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var L := rng.randf_range(6.5, 8.0)
	var hull_col: Color = [Color(0.12, 0.32, 0.6), Color(0.1, 0.45, 0.4), Color(0.75, 0.72, 0.65)][rng.randi() % 3]
	# afloat it sits its draft in the water (the model's keel is at y = 0)
	if _meshy(sts, "fishing_boat", Transform3D(Basis(Vector3.UP, yaw), pos - Vector3(0.0, 0.55 if afloat else 0.0, 0.0))):
		return
	var sections := 8
	var prev: Array = []
	for i in sections + 1:
		var t := float(i) / float(sections)
		var z := (t - 0.5) * L
		var beam := 1.0 * sin(PI * clampf(t * 0.95 + 0.04, 0.0, 1.0)) + 0.12
		var sheer := 0.9 + 0.35 * pow(absf(t - 0.45) * 2.0, 2.0)
		var keel := 0.05 + 0.1 * pow(absf(t - 0.5) * 2.0, 2.0)
		var cur := [Vector3(-beam, sheer, z), Vector3(-beam * 0.55, keel + 0.12, z), Vector3(0.0, keel, z), Vector3(beam * 0.55, keel + 0.12, z), Vector3(beam, sheer, z)]
		if not prev.is_empty():
			for k in 4:
				var a: Vector3 = pos + basis * prev[k]
				var b: Vector3 = pos + basis * prev[k + 1]
				var c: Vector3 = pos + basis * cur[k + 1]
				var d: Vector3 = pos + basis * cur[k]
				var mid: Vector3 = (prev[k] + cur[k + 1]) * 0.5
				var outn: Vector3 = basis * Vector3(mid.x, -0.4, 0.0)
				var col: Color = hull_col if k != 0 and k != 3 else hull_col * 0.9
				TownMeshes._quad(sts.trim, a, b, c, d, outn, col)
				TownMeshes._quad(sts.trim, a, d, c, b, -outn, Color(0.5, 0.38, 0.25))
			# the red strake below the gunwale
			for side_i in [0, 3]:
				var s0: Vector3 = prev[side_i] if side_i == 0 else prev[4]
				var s1: Vector3 = cur[side_i] if side_i == 0 else cur[4]
				var dn := Vector3(0.0, -0.18, 0.0)
				var on := Vector3(signf(s0.x), 0.0, 0.0)
				TownMeshes._quad(sts.trim, pos + basis * (s0 + on * 0.01), pos + basis * (s1 + on * 0.01), pos + basis * (s1 + dn + on * 0.01), pos + basis * (s0 + dn + on * 0.01), basis * on, Color(0.75, 0.15, 0.12))
		prev = cur
	for bz: float in [-L * 0.2, L * 0.15]:
		_box(sts.planks, pos, basis, Vector3(0.0, 0.62, bz), Vector3(1.7, 0.06, 0.3), WOOD)
	_box(sts.trim, pos, basis, Vector3(0.0, 1.25, -L * 0.28), Vector3(1.1, 0.9, 1.2), Color(0.9, 0.88, 0.82))
	_box(sts.trim, pos, basis, Vector3(0.0, 1.72, -L * 0.28), Vector3(1.3, 0.06, 1.4), Color(0.7, 0.2, 0.15))
	TownMeshes._col(cols, pos, basis, Vector3(0.0, 0.6, 0.0), Vector3(2.0, 1.2, L))


# ------------------------------------------------------------ beach bar, lifeguard tower, volleyball

static func beach_bar(sts: Dictionary, cols: Array, pos: Vector3, yaw: float, rng: RandomNumberGenerator) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var s := 5.0
	var hs := s * 0.5
	_solid(sts, "planks", cols, pos, basis, Vector3(0.0, 0.1, 0.0), Vector3(s + 2.0, 0.2, s + 2.0), WOOD)
	for cx: float in [-1.0, 1.0]:
		for cz: float in [-1.0, 1.0]:
			_post(sts.bamboo, pos, basis, Vector3(cx * hs, 0.2, cz * hs), 2.8, 0.1, Color(0.9, 0.85, 0.6))
	# U-shaped counter facing the sea (-z), stools out front
	_solid(sts, "bamboo", cols, pos, basis, Vector3(0.0, 0.7, -hs + 0.3), Vector3(s - 0.4, 1.0, 0.5), Color(1, 1, 1))
	for side: float in [-1.0, 1.0]:
		_solid(sts, "bamboo", cols, pos, basis, Vector3(side * (hs - 0.3), 0.7, -0.4), Vector3(0.5, 1.0, s * 0.5), Color(1, 1, 1))
	_box(sts.planks, pos, basis, Vector3(0.0, 1.23, -hs + 0.3), Vector3(s - 0.2, 0.06, 0.7), WOOD_DARK)
	for i in 5:
		var sx := -hs + 0.7 + float(i) * (s - 1.4) / 4.0
		TownMeshes._cyl_local(sts.trim, pos, basis, Vector3(sx, 0.2, -hs - 0.45), 0.2, 0.55, Color(0.3, 0.22, 0.15), 8)
		TownMeshes._cyl_local(sts.trim, pos, basis, Vector3(sx, 0.75, -hs - 0.45), 0.22, 0.06, CANVAS[i % CANVAS.size()], 8)
	# a shelf of bottles at the back
	_box(sts.planks, pos, basis, Vector3(0.0, 1.4, hs - 0.3), Vector3(s - 0.8, 0.05, 0.3), WOOD_DARK)
	for i in 14:
		var bx := -hs + 0.7 + float(i) * 0.26
		var bc: Color = [Color(0.2, 0.5, 0.25), Color(0.55, 0.3, 0.1), Color(0.9, 0.9, 0.95), Color(0.7, 0.15, 0.1)][rng.randi() % 4]
		TownMeshes._cyl_local(sts.glass, pos, basis, Vector3(bx, 1.43, hs - 0.3), 0.04, 0.28, bc, 6)
	_thatch(sts, pos, basis, Vector3(0.0, 3.0, 0.0), hs + 1.2, hs + 1.2, 2.0)
	var sign_p := pos + basis * Vector3(0.0, 3.3, -hs - 1.0)
	_box(sts.trim, sign_p, basis, Vector3.ZERO, Vector3(2.4, 0.5, 0.08), Color(0.2, 0.55, 0.7))


static func lifeguard_tower(sts: Dictionary, cols: Array, pos: Vector3, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var h := 2.4
	for cx: float in [-0.8, 0.8]:
		for cz: float in [-0.8, 0.8]:
			TownMeshes._rod(sts.planks, pos + basis * Vector3(cx * 1.15, 0.0, cz * 1.15), pos + basis * Vector3(cx, h, cz), 0.08, Color(0.95, 0.95, 0.95))
	TownMeshes._col(cols, pos, basis, Vector3(0.0, h * 0.5, 0.0), Vector3(2.0, h, 2.0))
	_box(sts.planks, pos, basis, Vector3(0.0, h, 0.0), Vector3(2.0, 0.12, 2.0), Color(0.95, 0.95, 0.95))
	for side: float in [-1.0, 1.0]:
		_box(sts.trim, pos, basis, Vector3(side * 0.95, h + 0.5, 0.0), Vector3(0.06, 0.9, 1.9), Color(0.85, 0.15, 0.12))
	_box(sts.trim, pos, basis, Vector3(0.0, h + 0.5, 0.95), Vector3(1.9, 0.9, 0.06), Color(0.85, 0.15, 0.12))
	for i in 5:
		_box(sts.planks, pos, basis, Vector3(0.0, 0.3 + float(i) * 0.45, -1.2 - float(i) * 0.12), Vector3(0.8, 0.05, 0.25), Color(0.9, 0.9, 0.9))
	_hip_roof(sts.canvas, pos, basis, Vector3(0.0, h + 1.9, 0.0), 1.3, 1.3, 0.5, Color(0.95, 0.95, 0.95))
	for cx: float in [-0.9, 0.9]:
		for cz: float in [-0.9, 0.9]:
			TownMeshes._rod(sts.trim, pos + basis * Vector3(cx, h, cz), pos + basis * Vector3(cx, h + 1.9, cz), 0.03, Color(0.9, 0.9, 0.9))
	TownMeshes._rod(sts.trim, pos + basis * Vector3(0.9, h + 1.9, 0.9), pos + basis * Vector3(0.9, h + 3.2, 0.9), 0.02, Color(0.8, 0.8, 0.8))
	TownMeshes._quad(sts.canvas, pos + basis * Vector3(0.9, h + 3.15, 0.9), pos + basis * Vector3(0.9, h + 3.15, 1.7), pos + basis * Vector3(0.9, h + 2.7, 1.7), pos + basis * Vector3(0.9, h + 2.7, 0.9), basis * Vector3.RIGHT, Color(0.95, 0.8, 0.1))


static func volleyball_net(sts: Dictionary, cols: Array, pos: Vector3, yaw: float) -> void:
	var basis := Basis(Vector3.UP, yaw)
	for side: float in [-1.0, 1.0]:
		TownMeshes._cyl_local(sts.trim, pos, basis, Vector3(side * 4.8, 0.0, 0.0), 0.05, 2.5, Color(0.9, 0.9, 0.9), 6)
		TownMeshes._col(cols, pos, basis, Vector3(side * 4.8, 1.25, 0.0), Vector3(0.12, 2.5, 0.12))
	for i in 9:
		TownMeshes._lbox_faces(sts.canvas, pos, basis, Vector3(0.0, 1.55 + float(i) * 0.1, 0.0), Vector3(9.5, 0.012, 0.01), Color(0.95, 0.95, 0.95), ["front", "back"])
	for i in 48:
		TownMeshes._lbox_faces(sts.canvas, pos, basis, Vector3(-4.7 + float(i) * 0.2, 1.95, 0.0), Vector3(0.012, 0.9, 0.01), Color(0.95, 0.95, 0.95), ["front", "back"])
	TownMeshes._lbox_faces(sts.canvas, pos, basis, Vector3(0.0, 2.42, 0.0), Vector3(9.5, 0.06, 0.02), Color(0.98, 0.98, 0.98), ["front", "back", "top"])


# The resort's entrance: two bamboo pillars and a thatched lintel over the
# gate, a sign board (WorldCoast writes the name on it).
static func entrance(sts: Dictionary, cols: Array, pos: Vector3, yaw: float) -> Vector3:
	var basis := Basis(Vector3.UP, yaw)
	for side: float in [-1.0, 1.0]:
		_post(sts.bamboo, pos, basis, Vector3(side * 2.4, 0.0, 0.0), 3.4, 0.22, Color(0.95, 0.9, 0.7))
		TownMeshes._col(cols, pos, basis, Vector3(side * 2.4, 1.7, 0.0), Vector3(0.45, 3.4, 0.45))
		# a low fence running off to each side
		for i in 6:
			_post(sts.bamboo, pos, basis, Vector3(side * (3.2 + float(i) * 1.1), 0.0, 0.0), 1.1, 0.06, Color(0.9, 0.85, 0.65))
		_box(sts.bamboo, pos, basis, Vector3(side * (3.2 + 2.75), 0.9, 0.0), Vector3(5.6, 0.08, 0.08), Color(0.9, 0.85, 0.65))
		TownMeshes._col(cols, pos, basis, Vector3(side * (3.2 + 2.75), 0.55, 0.0), Vector3(5.6, 1.1, 0.2))
	_box(sts.planks, pos, basis, Vector3(0.0, 3.35, 0.0), Vector3(5.6, 0.25, 0.4), WOOD_DARK)
	_thatch(sts, pos, basis, Vector3(0.0, 3.5, 0.0), 3.3, 0.9, 0.9)
	_box(sts.trim, pos, basis, Vector3(0.0, 2.85, -0.26), Vector3(3.4, 0.7, 0.08), Color(0.16, 0.4, 0.55))
	return pos + basis * Vector3(0.0, 2.85, -0.31)

extends RefCounted
# game/world/CityMeshes.gd — the city's ground and big buildings (see
# CityPlan.gd for the layout): paved ground between the houses, asphalt
# streets with dashed centre lines, tiled sidewalks with kerbs, concrete
# alleys, and the tall apartment / hotel / office blocks. Pure SurfaceTool
# work (no nodes, no RIDs) so WorldTown can run it on a worker thread; the
# materials are built once on the main thread.

const TownMeshes = preload("res://game/world/TownMeshes.gd")
const CityPlan = preload("res://game/world/CityPlan.gd")

const TEX := "res://assets/thirdparty/polyhaven/textures/"
const Y_PAVE := 0.03 # above the terrain: paved ground
const Y_ROAD := 0.05 # plus the road crown, see _ribbon's `crown`
const Y_WALK := 0.08
const Y_MARK := 0.075
const Y_KERB := 0.12
const CROWN := 0.0 # (the max-filtered surface already rides over the baked camber)

static var _mats := {}


static func _tex_mat(dir: String, name: String, scale_m: float, tint: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var base := TEX + dir + "/" + name
	m.albedo_texture = load(base + "_diffuse.jpg")
	m.albedo_color = tint
	if ResourceLoader.exists(base + "_normal.jpg"):
		m.normal_enabled = true
		m.normal_texture = load(base + "_normal.jpg")
		m.normal_scale = 0.8
	m.roughness = rough
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / scale_m
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# Load every city material now (2K textures: ~0.1–0.4 s each on first use,
# which must not happen mid-game inside WorldTown's attach budget).
static func preload_all() -> void:
	for k in ["paving", "sidewalk", "asphalt", "marks"]:
		mat(k)


static func mat(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m: StandardMaterial3D
	match key:
		"paving":
			m = _tex_mat("concrete_floor_02", "concrete_floor_02_1k", 4.0, Color(0.74, 0.72, 0.68))
		"sidewalk":
			m = _tex_mat("checkered_pavement_tiles", "checkered_pavement_tiles_1k", 1.6, Color(0.86, 0.8, 0.74))
		"asphalt":
			m = _tex_mat("asphalt_02", "asphalt_02_2k", 5.0, Color(0.62, 0.62, 0.64), 0.85)
		"facade":
			m = _tex_mat("painted_plaster_wall", "painted_plaster_wall_1k", 2.5, Color(1.0, 1.0, 1.0), 0.88)
		"roof":
			m = _tex_mat("concrete_floor_02", "concrete_floor_02_1k", 3.0, Color(1.0, 1.0, 1.0), 0.92)
		"tile_roof":
			m = _tex_mat("clay_roof_tiles_02", "clay_roof_tiles_02_1k", 2.0, Color(1.0, 1.0, 1.0), 0.8)
		_:
			m = StandardMaterial3D.new()
			m.vertex_color_use_as_albedo = true
			m.roughness = 0.6
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[key] = m
	return m


# ------------------------------------------------------------ height sampling (worker-safe)

# Heights of one streamer cell (the WorldTerrain cell_data array), bilinear;
# points just outside the cell clamp to its border.
class Ground extends RefCounted:
	var heights: PackedFloat32Array
	var n := 257
	var origin := Vector2.ZERO

	# The city's drawn surface: the highest terrain within ~1.3 m, so paving,
	# sidewalks and everything standing on them bridge the baked roads'
	# 0.4 m ditches and the old lot pads instead of dipping into them.
	func at(x: float, z: float) -> float:
		var h := _raw(x, z)
		for o: Vector2 in [Vector2(1.3, 0.0), Vector2(-1.3, 0.0), Vector2(0.0, 1.3), Vector2(0.0, -1.3)]:
			h = maxf(h, _raw(x + o.x, z + o.y))
		return h

	func _raw(x: float, z: float) -> float:
		var fx := clampf(x - origin.x, 0.0, float(n - 1) - 0.001)
		var fz := clampf(z - origin.y, 0.0, float(n - 1) - 0.001)
		var i := int(fx)
		var j := int(fz)
		var tx := fx - float(i)
		var tz := fz - float(j)
		var h00 := heights[j * n + i]
		var h10 := heights[j * n + i + 1]
		var h01 := heights[(j + 1) * n + i]
		var h11 := heights[(j + 1) * n + i + 1]
		return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


# ------------------------------------------------------------ ground

static func _v(st: SurfaceTool, p: Vector3, col: Color) -> void:
	st.set_color(col)
	st.set_normal(Vector3.UP)
	st.add_vertex(p)


static func _flat_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	# counter-clockwise seen from above (Godot front faces are clockwise from the viewer)
	var up := (b - a).cross(c - a).y < 0.0
	if up:
		_v(st, a, col); _v(st, b, col); _v(st, c, col)
		_v(st, a, col); _v(st, c, col); _v(st, d, col)
	else:
		_v(st, a, col); _v(st, c, col); _v(st, b, col)
		_v(st, a, col); _v(st, d, col); _v(st, c, col)


# Paved ground over every built-up 4 m square of the cell (not the river).
static func build_paving(st: SurfaceTool, plan: CityPlan, g: Ground, lo: Vector2, size: float) -> int:
	var step := 4.0
	var cnt := 0
	var steps := int(size / step)
	for j in steps:
		for i in steps:
			var x0 := lo.x + float(i) * step
			var z0 := lo.y + float(j) * step
			var cx := x0 + step * 0.5
			var cz := z0 + step * 0.5
			if not plan.contains(cx, cz) or absf(cz - plan._river_z(cx)) < CityPlan.RIVER_HALF - 5.0:
				continue
			var shade := 0.9 + 0.1 * sin(cx * 0.37 + cz * 0.23) * cos(cz * 0.11)
			var col := Color(shade, shade, shade * 0.98)
			_flat_quad(st,
				Vector3(x0, g.at(x0, z0) + Y_PAVE, z0), Vector3(x0 + step, g.at(x0 + step, z0) + Y_PAVE, z0),
				Vector3(x0 + step, g.at(x0 + step, z0 + step) + Y_PAVE, z0 + step), Vector3(x0, g.at(x0, z0 + step) + Y_PAVE, z0 + step), col)
			cnt += 1
	return cnt


# A ribbon between lateral offsets [o0, o1] along a street segment, sampled
# every <= 3 m so it follows the ground.
static func _ribbon(st: SurfaceTool, g: Ground, a: Vector2, b: Vector2, o0: float, o1: float, y: float, col: Color, hw_crown := 0.0) -> void:
	var len := a.distance_to(b)
	if len < 0.05:
		return
	# a ribbon across the crown of a road is split at the centre line so it
	# follows the camber (a flat quad from kerb to kerb sank into it)
	if hw_crown > 0.0 and o0 < 0.0 and o1 > 0.0:
		_ribbon(st, g, a, b, o0, 0.0, y, col, hw_crown)
		_ribbon(st, g, a, b, 0.0, o1, y, col, hw_crown)
		return
	var t := (b - a) / len
	var nrm := Vector2(-t.y, t.x)
	var n := maxi(1, int(ceil(len / 3.0)))
	var c0 := (CROWN * (1.0 - clampf(absf(o0) / hw_crown, 0.0, 1.0))) if hw_crown > 0.0 else 0.0
	var c1 := (CROWN * (1.0 - clampf(absf(o1) / hw_crown, 0.0, 1.0))) if hw_crown > 0.0 else 0.0
	for i in n:
		var p0 := a + t * (len * float(i) / float(n))
		var p1 := a + t * (len * float(i + 1) / float(n))
		var q := [p0 + nrm * o0, p1 + nrm * o0, p1 + nrm * o1, p0 + nrm * o1]
		_flat_quad(st,
			Vector3(q[0].x, g.at(q[0].x, q[0].y) + y + c0, q[0].y), Vector3(q[1].x, g.at(q[1].x, q[1].y) + y + c0, q[1].y),
			Vector3(q[2].x, g.at(q[2].x, q[2].y) + y + c1, q[2].y), Vector3(q[3].x, g.at(q[3].x, q[3].y) + y + c1, q[3].y), col)


# One street segment: asphalt (or concrete for an alley), dashed centre
# line, sidewalks with a light kerb stripe.
static func build_street_segment(st_road: SurfaceTool, st_walk: SurfaceTool, st_mark: SurfaceTool, st_pave: SurfaceTool, g: Ground, s: Dictionary, k: int) -> void:
	var pts: PackedVector2Array = s.pts
	var a := pts[k]
	var b := pts[k + 1]
	# overlap the joints a little so there are no slivers at polyline bends
	var dir := (b - a).normalized()
	a -= dir * 0.3
	b += dir * 0.3
	var hw: float = float(s.w) * 0.5
	var kind := String(s.kind)
	if kind == "alley":
		_ribbon(st_pave, g, a, b, -hw, hw, Y_ROAD, Color(0.8, 0.79, 0.76))
		return
	var tint := 0.93 + 0.07 * sin(a.x * 0.05 + a.y * 0.03)
	_ribbon(st_road, g, a, b, -hw, hw, Y_ROAD, Color(tint, tint, tint), hw)
	for side: float in [-1.0, 1.0]:
		_ribbon(st_walk, g, a, b, side * hw, side * (hw + CityPlan.SIDEWALK), Y_WALK, Color(1, 1, 1))
		_ribbon(st_mark, g, a, b, side * hw, side * (hw + 0.28), Y_KERB, Color(0.78, 0.77, 0.74))
		# white edge line on the main streets
		if kind == "main":
			_ribbon(st_mark, g, a, b, side * (hw - 0.45), side * (hw - 0.3), Y_MARK, Color(0.92, 0.92, 0.9), hw)
	# dashed centre line: 3 m dash, 3 m gap, phased by world position so the
	# pattern runs on across segment joints
	var len := a.distance_to(b)
	var t := (b - a) / maxf(len, 0.001)
	var phase := fposmod(a.dot(t), 6.0)
	var s0 := -phase
	while s0 < len:
		var d0 := maxf(s0, 0.0)
		var d1 := minf(s0 + 3.0, len)
		if d1 > d0 + 0.2:
			var col := Color(0.95, 0.93, 0.85) if kind == "main" else Color(0.92, 0.92, 0.9)
			_ribbon(st_mark, g, a + t * d0, a + t * d1, -0.08, 0.08, Y_MARK, col, hw)
		s0 += 6.0


# ------------------------------------------------------------ tall blocks (style 1)

const TOWER_COLORS: Array[Color] = [
	Color(0.9, 0.88, 0.82), Color(0.8, 0.84, 0.86), Color(0.93, 0.85, 0.7), Color(0.72, 0.78, 0.74), Color(0.86, 0.8, 0.8),
]


# A 5–13 floor apartment / hotel / office block: ground-floor shops, a grid
# of windows with sills on every street floor, balconies stacked on the
# apartments, a flat roof with parapet, water tanks and an antenna.
static func build_tower(st_f: SurfaceTool, st_r: SurfaceTool, st_t: SurfaceTool, st_g: SurfaceTool, b: Dictionary, base_y: float) -> void:
	var w: float = b.w
	var d: float = b.d
	var floors: int = b.floors
	var basis := Basis(Vector3.UP, float(b.yaw))
	var base := Vector3(float(b.x), base_y, float(b.z))
	var rng := TownMeshes.lot_rng(int(b.seed))
	var col: Color = TOWER_COLORS[rng.randi() % TOWER_COLORS.size()]
	var fh := 3.1
	var h := fh * float(floors)
	var hw := w * 0.5
	var hd := d * 0.5
	var apartments := rng.randf() < 0.6
	TownMeshes._grime_box(st_f, base, basis, Vector3(0.0, h * 0.5, 0.0), Vector3(w - 0.1, h, d - 0.1), col, rng, true)
	# a darker plinth band over the shop floor
	TownMeshes._lbox_faces(st_t, base, basis, Vector3(0.0, fh + 0.15, -hd - 0.02), Vector3(w, 0.3, 0.1), col * 0.7, ["front", "bottom", "top"])
	# ground-floor shops
	var bays := maxi(2, int(w / 4.5))
	for i in bays:
		var bx := -hw + w * (float(i) + 0.5) / float(bays)
		TownMeshes._lbox_faces(st_g, base, basis, Vector3(bx, 1.35, -hd - 0.03), Vector3(w / float(bays) - 0.6, 2.3, 0.04), TownMeshes.GLASS_COLOR * 1.5, ["front"])
		var sc: Color = TownMeshes.SIGN_COLORS[rng.randi() % TownMeshes.SIGN_COLORS.size()]
		TownMeshes._lbox(st_t, base, basis, Vector3(bx, 2.75, -hd - 0.06), Vector3(w / float(bays) - 0.4, 0.55, 0.1), sc)
	# windows on every upper floor, front and back
	var cols := maxi(3, int(w / 3.0))
	for fl in range(1, floors):
		var wy := float(fl) * fh + fh * 0.55
		for i in cols:
			var wx := -hw + w * (float(i) + 0.5) / float(cols)
			for face: float in [-1.0, 1.0]:
				var zc := face * (hd + 0.01)
				var cb := Basis(Vector3.UP, float(b.yaw) + (0.0 if face < 0.0 else PI))
				var local := Vector3(wx * (1.0 if face < 0.0 else -1.0), wy, -hd - 0.045)
				TownMeshes._window(st_t, st_g, base, cb, local, 1.3, 1.55, rng)
				TownMeshes._lbox(st_t, base, cb, local + Vector3(0.0, -0.85, -0.08), Vector3(1.45, 0.08, 0.18), col * 0.85)
				if face > 0.0:
					continue
				if apartments and i % 2 == 0 and fl % 1 == 0:
					# stacked balconies on the street face
					TownMeshes._lbox(st_f, base, basis, Vector3(wx, float(fl) * fh + 0.05, -hd - 0.55), Vector3(2.6, 0.12, 1.1), col * 0.95)
					TownMeshes._lbox(st_t, base, basis, Vector3(wx, float(fl) * fh + 0.6, -hd - 1.08), Vector3(2.6, 1.0, 0.05), col * 0.8)
				elif not apartments and rng.randf() < 0.18:
					TownMeshes._ac_unit(st_t, base, basis, Vector3(wx + 0.9, wy - 0.4, -hd - 0.02), rng)
		# a thin floor band
		TownMeshes._lbox_faces(st_t, base, basis, Vector3(0.0, float(fl) * fh, -hd - 0.02), Vector3(w, 0.12, 0.05), col * 0.88, ["front", "top", "bottom"])
	# side windows (the block usually stands taller than its neighbours)
	for fl in range(max(4, 1), floors):
		var wy2 := float(fl) * fh + fh * 0.55
		for side: float in [-1.0, 1.0]:
			var sb := Basis(Vector3.UP, float(b.yaw) + side * PI * 0.5)
			var ncols := maxi(2, int(d / 4.0))
			for i in ncols:
				var zx := -hd + d * (float(i) + 0.5) / float(ncols)
				TownMeshes._lbox_faces(st_g, base, sb, Vector3(zx * -side, wy2, -hw - 0.03), Vector3(1.1, 1.4, 0.03), TownMeshes.GLASS_COLOR, ["front"])
	# roof: parapet, tanks, a stair hut and an antenna
	TownMeshes._lbox(st_r, base, basis, Vector3(0.0, h + 0.1, 0.0), Vector3(w, 0.2, d), TownMeshes.ROOF_FLAT_COLOR)
	TownMeshes._lbox_faces(st_r, base, basis, Vector3(0.0, h + 0.55, 0.0), Vector3(w, 0.9, d), col * 0.85, ["front", "back", "left", "right"])
	TownMeshes._lbox(st_f, base, basis, Vector3(hw * 0.4, h + 1.4, hd * 0.3), Vector3(3.0, 2.6, 3.5), col * 0.9)
	for i in rng.randi_range(1, 3):
		TownMeshes._cyl_local(st_t, base, basis, Vector3(-hw * 0.5 + float(i) * 1.4, h + 0.2, -hd * 0.2), 0.55, 1.2, TownMeshes.TANK_COLOR)
	TownMeshes._rod(st_t, base + basis * Vector3(hw * 0.4, h + 2.7, hd * 0.3), base + basis * Vector3(hw * 0.4, h + 6.5, hd * 0.3), 0.04, TownMeshes.TRIM_COLOR)
	if not apartments:
		# a rooftop billboard on the hotels / offices
		var bc: Color = TownMeshes.SIGN_COLORS[rng.randi() % TownMeshes.SIGN_COLORS.size()]
		TownMeshes._lbox(st_t, base, basis, Vector3(0.0, h + 2.0, -hd + 0.6), Vector3(w * 0.7, 2.2, 0.2), bc)
		TownMeshes._lbox(st_t, base, basis, Vector3(0.0, h + 2.0, -hd + 0.75), Vector3(w * 0.72, 2.3, 0.08), Color(0.95, 0.95, 0.93))

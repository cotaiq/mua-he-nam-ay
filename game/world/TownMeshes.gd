extends RefCounted
# game/world/TownMeshes.gd — procedural Vietnamese-town geometry for
# WorldTown.gd (Outer World Task 6): city tube houses (nha ong) with real
# window/door/balcony detail, hamlet houses, market/station buildings,
# streets (kerbs, sidewalks, power poles + sagging wires, street lamps,
# parked motorbikes, stools, awnings) and the road-crossing bridge decks.
#
# Fix round 1 (realism): the first pass read as flat pastel boxes. This
# version punches (overlaid, not true holes -- see _window) window and door
# openings into every street-facing facade, adds a grime/rain-streak vertex
# colour gradient near the ground, varies roofs (flat+parapet+tank+rail,
# gable tile, corrugated sheet) and adds street-level clutter that sells the
# scene as a lived-in street rather than an empty diorama.
#
# Style matches ResortMeshes.gd / HouseBuilder.gd: primitive meshes built
# with SurfaceTool, no external assets (Task 3 fetched no facade/concrete
# CC0 texture -- assets/thirdparty only has terrain-type textures -- so the
# grime/streak look comes from a vertex-colour AO gradient, not a texture or
# a new shader). Every function here writes into a SurfaceTool the caller
# already owns (one per shared material), so a whole cell's worth of houses
# still ends up as a handful of MeshInstance3D draws.

const FACADE_COLORS: Array[Color] = [ # lime-wash and faded paint, like the village walls
	Color(0.88, 0.84, 0.74), # cream
	Color(0.88, 0.76, 0.5),  # ochre yellow
	Color(0.64, 0.76, 0.7),  # faded mint
	Color(0.84, 0.68, 0.66), # dusty pink
	Color(0.74, 0.73, 0.7),  # grey
	Color(0.9, 0.89, 0.85),  # white-wash
	Color(0.64, 0.72, 0.8),  # faded blue
]
const ROOF_FLAT_COLOR := Color(0.58, 0.56, 0.52)
const ROOF_TILE_COLOR := Color(0.55, 0.24, 0.16)
const ROOF_SHEET_COLORS: Array[Color] = [Color(0.42, 0.44, 0.46), Color(0.36, 0.38, 0.4)]
const TRIM_COLOR := Color(0.22, 0.22, 0.24)
const TANK_COLOR := Color(0.65, 0.65, 0.68)
const KERB_COLOR := Color(0.72, 0.7, 0.65)
const SIDEWALK_COLOR := Color(0.78, 0.76, 0.7)
const GLASS_COLOR := Color(0.09, 0.13, 0.17)
const SHUTTER_COLORS: Array[Color] = [Color(0.14, 0.42, 0.32), Color(0.12, 0.3, 0.52), Color(0.5, 0.14, 0.12)]
const AC_COLOR := Color(0.86, 0.87, 0.85)
const MOTO_COLORS: Array[Color] = [Color(0.72, 0.1, 0.1), Color(0.1, 0.12, 0.55), Color(0.08, 0.08, 0.08), Color(0.82, 0.82, 0.8), Color(0.75, 0.55, 0.08)]
const STOOL_COLORS: Array[Color] = [Color(0.78, 0.14, 0.14), Color(0.1, 0.42, 0.75), Color(0.15, 0.58, 0.3), Color(0.9, 0.6, 0.1)]
const SIGN_COLORS: Array[Color] = [
	Color(0.8, 0.15, 0.1), Color(0.1, 0.45, 0.75), Color(0.95, 0.75, 0.1), Color(0.15, 0.55, 0.3),
]
const FLOOR_H := 3.2
const HAMLET_FLOOR_H := 2.7
const EAVE_OVERLAP := 0.1 # m the hamlet gable's eave sinks into the wall top
const GRIME_BAND_H := 0.9
const GRIME_FACTOR := 0.74

static var _mat_facade: StandardMaterial3D
static var _mat_roof: StandardMaterial3D
static var _mat_trim: StandardMaterial3D
static var _mat_mid: StandardMaterial3D
static var _mat_glass: StandardMaterial3D
# The village's own surface shader (Realism._surface) for the town, set by
# WorldTown when the game has a Realism layer: the same plaster, concrete,
# paint textures, grime and colour handling as the village houses.
static var realism_mats := {}


# Plaster walls / concrete roofs: a CC0 texture (world triplanar, so no UVs
# needed) tinted by the vertex colour -- flat vertex colour alone read as
# plastic boxes.
static func _textured(tex: String, scale_m: float, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = rough
	var base := "res://assets/thirdparty/polyhaven/textures/%s/%s_1k_" % [tex, tex]
	if ResourceLoader.exists(base + "diffuse.jpg"):
		m.albedo_texture = load(base + "diffuse.jpg")
		m.normal_enabled = true
		m.normal_texture = load(base + "normal.jpg")
		m.normal_scale = 0.7
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE / scale_m
	return m


static func mat_facade() -> Material:
	if realism_mats.has("facade"):
		return realism_mats["facade"]
	if _mat_facade == null:
		_mat_facade = _textured("painted_plaster_wall", 2.5, 0.85)
	return _mat_facade


static func mat_roof() -> Material:
	if realism_mats.has("roof"):
		return realism_mats["roof"]
	if _mat_roof == null:
		_mat_roof = _textured("concrete_floor_02", 3.0, 0.92)
	return _mat_roof


static func mat_trim() -> Material:
	if realism_mats.has("trim"):
		return realism_mats["trim"]
	if _mat_trim == null:
		_mat_trim = StandardMaterial3D.new()
		_mat_trim.vertex_color_use_as_albedo = true
		_mat_trim.roughness = 0.55
		_mat_trim.metallic = 0.15
	return _mat_trim


static func mat_mid() -> Material:
	if realism_mats.has("mid"):
		return realism_mats["mid"]
	if _mat_mid == null:
		_mat_mid = StandardMaterial3D.new()
		_mat_mid.vertex_color_use_as_albedo = true
		_mat_mid.roughness = 0.9
	return _mat_mid


# A dark, slightly reflective pane for window glass and shop-front glazing.
static func mat_glass() -> StandardMaterial3D:
	if _mat_glass == null:
		_mat_glass = StandardMaterial3D.new()
		_mat_glass.vertex_color_use_as_albedo = true
		_mat_glass.roughness = 0.12
		_mat_glass.metallic = 0.55
		_mat_glass.metallic_specular = 0.8
	return _mat_glass


# ------------------------------------------------------------ RNG

static func lot_rng(seed_id: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed_id)
	return rng


# ------------------------------------------------------------ low-level geometry (world space)

static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3, col: Color) -> void:
	if (a - c).cross(a - b).dot(outward) < 0.0:
		var t := b
		b = c
		c = t
	st.set_color(col)
	st.add_vertex(a)
	st.set_color(col)
	st.add_vertex(b)
	st.set_color(col)
	st.add_vertex(c)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3, col: Color) -> void:
	_tri(st, a, b, c, outward, col)
	_tri(st, a, c, d, outward, col)


# A box in a local frame (base + basis * local), centre c, size s.
static func _lbox(st: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, s: Vector3, col: Color) -> void:
	st.set_smooth_group(-1)
	var ax := Vector3(s.x * 0.5, 0.0, 0.0)
	var ay := Vector3(0.0, s.y * 0.5, 0.0)
	var az := Vector3(0.0, 0.0, s.z * 0.5)
	for f in [[ax, ay, az], [-ax, ay, az], [ay, az, ax], [-ay, az, ax], [az, ax, ay], [-az, ax, ay]]:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var wn: Vector3 = basis * n.normalized()
		_quad(st, base + basis * (c + n - u - v), base + basis * (c + n + u - v), base + basis * (c + n + u + v), base + basis * (c + n - u + v), wn, col)


# Like _lbox, but only the named faces ("top","bottom","front"(-z),"back"(+z),
# "left"(-x),"right"(+x)) are emitted -- used for facades where we only need
# the street-facing quad and don't want to pay for the hidden interior faces.
static func _lbox_faces(st: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, s: Vector3, col: Color, faces: Array[String]) -> void:
	st.set_smooth_group(-1)
	var ax := Vector3(s.x * 0.5, 0.0, 0.0)
	var ay := Vector3(0.0, s.y * 0.5, 0.0)
	var az := Vector3(0.0, 0.0, s.z * 0.5)
	var table := {
		"right": [ax, ay, az], "left": [-ax, ay, az], "top": [ay, az, ax],
		"bottom": [-ay, az, ax], "back": [az, ax, ay], "front": [-az, ax, ay],
	}
	for face_name: String in faces:
		if not table.has(face_name):
			continue
		var f: Array = table[face_name]
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var wn: Vector3 = basis * n.normalized()
		_quad(st, base + basis * (c + n - u - v), base + basis * (c + n + u - v), base + basis * (c + n + u + v), base + basis * (c + n - u + v), wn, col)


# A box whose colour darkens toward the ground (grime) and carries a couple
# of random darker vertical streaks on its front (-z) face (rain stains).
# Built as stacked bands rather than a single box so the gradient is visible.
static func _grime_box(st: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, s: Vector3, col: Color, rng: RandomNumberGenerator, front_streaks: bool = true) -> void:
	var bands := 3
	var y0 := c.y - s.y * 0.5
	for i in bands:
		var t0 := float(i) / float(bands)
		var t1 := float(i + 1) / float(bands)
		var band_y := y0 + s.y * (t0 + t1) * 0.5
		var band_h := s.y / float(bands)
		# grime fades out by GRIME_BAND_H above the ground; only the bottom
		# band(s) actually darken, matching a low, subtle stain
		var ground_frac: float = clampf(1.0 - (band_y - y0) / maxf(GRIME_BAND_H, 0.01), 0.0, 1.0)
		var shade: float = lerpf(1.0, GRIME_FACTOR, ground_frac)
		_lbox(st, base, basis, Vector3(c.x, band_y, c.z), Vector3(s.x, band_h, s.z), col * shade)
	if front_streaks and rng.randf() < 0.8:
		var n_streaks := rng.randi_range(1, 3)
		for i in n_streaks:
			var sx: float = c.x + (rng.randf() - 0.5) * s.x * 0.8
			var top_frac: float = rng.randf_range(0.35, 0.95)
			var streak_h: float = s.y * rng.randf_range(0.25, 0.55)
			var streak_top: float = y0 + s.y * top_frac
			_lbox(st, base, basis, Vector3(sx, streak_top - streak_h * 0.5, c.z - s.z * 0.5 - 0.005), Vector3(0.12 + rng.randf() * 0.1, streak_h, 0.01), col * 0.8)


# A cylinder along the local frame's +y, base at local `c`.
static func _cyl_local(st: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, r: float, h: float, col: Color, seg: int = 8) -> void:
	var top_l := c + Vector3(0.0, h, 0.0)
	for i in seg:
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		st.set_smooth_group(1)
		_quad(st, base + basis * (c + d0 * r), base + basis * (c + d1 * r), base + basis * (top_l + d1 * r), base + basis * (top_l + d0 * r), basis * (d0 + d1), col)
		st.set_smooth_group(-1)
		_tri(st, base + basis * top_l, base + basis * (top_l + d0 * r), base + basis * (top_l + d1 * r), basis * Vector3.UP, col)
		_tri(st, base + basis * c, base + basis * (c + d0 * r), base + basis * (c + d1 * r), basis * Vector3.DOWN, col)


# A rod (cylinder) from world point a to world point b.
static func _rod(st: SurfaceTool, a: Vector3, b: Vector3, r: float, col: Color, seg: int = 5) -> void:
	var d := b - a
	var len := d.length()
	if len < 0.001:
		return
	var y := d / len
	var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
	var z := x.cross(y).normalized()
	_cyl_local(st, a, Basis(x, y, z), Vector3.ZERO, r, len, col, seg)


# A gabled roof over a local rectangle [-half_w, half_w] x [-half_d, half_d],
# eaves at y0, ridge (along local x = 0) at y1.
static func _gable_roof(st: SurfaceTool, base: Vector3, basis: Basis, half_w: float, half_d: float, y0: float, y1: float, col: Color) -> void:
	var w := func(u: float, v: float, y: float) -> Vector3: return base + basis * Vector3(u, y, v)
	var ridge_a: Vector3 = w.call(0.0, -half_d, y1)
	var ridge_b: Vector3 = w.call(0.0, half_d, y1)
	var el_a: Vector3 = w.call(-half_w, -half_d, y0)
	var el_b: Vector3 = w.call(-half_w, half_d, y0)
	var er_a: Vector3 = w.call(half_w, -half_d, y0)
	var er_b: Vector3 = w.call(half_w, half_d, y0)
	var out_l: Vector3 = basis * Vector3(-1.0, 0.6, 0.0)
	var out_r: Vector3 = basis * Vector3(1.0, 0.6, 0.0)
	_quad(st, el_a, el_b, ridge_b, ridge_a, out_l, col)
	_quad(st, er_b, er_a, ridge_a, ridge_b, out_r, col)
	var out_f: Vector3 = basis * Vector3(0.0, 0.3, -1.0)
	var out_bk: Vector3 = basis * Vector3(0.0, 0.3, 1.0)
	_tri(st, el_a, er_a, ridge_a, out_f, col)
	_tri(st, er_b, el_b, ridge_b, out_bk, col)


# A single-pitch corrugated sheet roof (front lower, back higher), with a
# handful of alternating-tint ridge strips along the slope for a cheap
# corrugation read.
static func _sheet_roof(st: SurfaceTool, base: Vector3, basis: Basis, half_w: float, half_d: float, y0: float, y1: float, colors: Array[Color]) -> void:
	var strips := 7
	for i in strips:
		var v0: float = -half_d + 2.0 * half_d * float(i) / float(strips)
		var v1: float = -half_d + 2.0 * half_d * float(i + 1) / float(strips)
		var y_at := func(v: float) -> float: return lerpf(y0, y1, (v + half_d) / (2.0 * half_d))
		var col: Color = colors[i % colors.size()]
		var a := base + basis * Vector3(-half_w, y_at.call(v0), v0)
		var b := base + basis * Vector3(half_w, y_at.call(v0), v0)
		var c := base + basis * Vector3(half_w, y_at.call(v1), v1)
		var d := base + basis * Vector3(-half_w, y_at.call(v1), v1)
		var out: Vector3 = basis * Vector3(0.0, 0.85, -0.3)
		_quad(st, a, b, c, d, out, col)


static func add_collider(body: StaticBody3D, base: Vector3, basis: Basis, w: float, h: float, d: float, y_off: float = 0.0) -> void:
	if body == null:
		return # worker-built city houses: WorldTown makes their boxes on the main thread
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w, h, d)
	cs.shape = bs
	cs.transform = Transform3D(basis, base + basis * Vector3(0.0, y_off + h * 0.5, 0.0))
	body.add_child(cs)


# ------------------------------------------------------------ windows / doors (overlay, not true cutouts)
#
# True holes would need a punched wall mesh (much more geometry, and Task 6's
# budget is a handful of merged meshes per cell). Instead each opening is a
# recessed dark glass pane a few cm proud of the wall, boxed by a frame and
# optionally shuttered -- from street distance this reads as a real window
# without doubling the triangle count.

static func _window(st_t: SurfaceTool, st_glass: SurfaceTool, base: Vector3, basis: Basis, centre: Vector3, w: float, h: float, rng: RandomNumberGenerator) -> void:
	var frame_col := TRIM_COLOR
	# a frame of four bars standing proud of the wall, the pane recessed 4 cm
	# behind their faces (a full-size frame face drawn in the pane's plane
	# z-fought with it: the windows flickered)
	var fb := 0.06
	for sy: float in [-1.0, 1.0]:
		_lbox_faces(st_t, base, basis, centre + Vector3(0.0, sy * (h - fb) * 0.5, 0.0), Vector3(w, fb, 0.06), frame_col, ["front", "top", "bottom"])
	for sx: float in [-1.0, 1.0]:
		_lbox_faces(st_t, base, basis, centre + Vector3(sx * (w - fb) * 0.5, 0.0, 0.0), Vector3(fb, h - fb * 2.0, 0.06), frame_col, ["front", "left", "right"])
	_lbox_faces(st_t, base, basis, centre + Vector3(0.0, 0.0, 0.0), Vector3(0.035, h - fb * 2.0, 0.03), frame_col, ["front", "left", "right"]) # the mullion
	_lbox_faces(st_glass, base, basis, centre + Vector3(0.0, 0.0, 0.03), Vector3(w - fb * 2.0, h - fb * 2.0, 0.01), GLASS_COLOR, ["front"])
	if rng.randf() < 0.35:
		# a couple of vertical bars over the glass (an giving the "song sat" look)
		for bx in [-w * 0.16, w * 0.16]:
			_lbox_faces(st_t, base, basis, centre + Vector3(bx, 0.0, -0.03), Vector3(0.03, h - 0.14, 0.02), frame_col, ["front"])
	if rng.randf() < 0.4:
		var shutter_col: Color = SHUTTER_COLORS[rng.randi() % SHUTTER_COLORS.size()]
		for side in [-1.0, 1.0]:
			_lbox_faces(st_t, base, basis, centre + Vector3(side * (w * 0.5 + 0.08), 0.0, -0.05), Vector3(0.1, h + 0.06, 0.03), shutter_col, ["front", "left", "right"])


# An air-conditioning condenser unit hung on a facade.
static func _ac_unit(st_t: SurfaceTool, base: Vector3, basis: Basis, centre: Vector3, rng: RandomNumberGenerator) -> void:
	_lbox(st_t, base, basis, centre, Vector3(0.75, 0.45, 0.28), AC_COLOR)
	for gy in [-0.1, 0.02, 0.14]:
		_lbox_faces(st_t, base, basis, centre + Vector3(0.0, gy, -0.14), Vector3(0.65, 0.03, 0.02), Color(0.55, 0.56, 0.55), ["front"])
	_rod(st_t, base + basis * (centre + Vector3(0.3, -0.2, -0.14)), base + basis * (centre + Vector3(0.3, -1.1, 0.05)), 0.02, TRIM_COLOR)


# A tall vertical shop sign mounted near the corner (typical VN street front).
static func _vertical_sign(st_t: SurfaceTool, base: Vector3, basis: Basis, centre: Vector3, h: float, col: Color) -> void:
	_lbox(st_t, base, basis, centre, Vector3(0.5, h, 0.1), col)
	_lbox(st_t, base, basis, centre + Vector3(0.0, h * 0.5 + 0.06, 0.0), Vector3(0.56, 0.1, 0.14), TRIM_COLOR)


# A striped canvas awning over the shop front, tilted out from the wall.
static func _awning(st_t: SurfaceTool, base: Vector3, basis: Basis, centre: Vector3, w: float, col_a: Color, col_b: Color) -> void:
	var strips := 6
	for i in strips:
		var x0: float = -w * 0.5 + w * float(i) / float(strips)
		var x1: float = -w * 0.5 + w * float(i + 1) / float(strips)
		var col: Color = col_a if i % 2 == 0 else col_b
		var a := base + basis * (centre + Vector3(x0, 0.0, 0.0))
		var b := base + basis * (centre + Vector3(x1, 0.0, 0.0))
		var c := base + basis * (centre + Vector3(x1, -0.35, -0.85))
		var d := base + basis * (centre + Vector3(x0, -0.35, -0.85))
		var out: Vector3 = basis * Vector3(0.0, 0.5, -0.6)
		_quad(st_t, a, b, c, d, out, col)


# ------------------------------------------------------------ street clutter

static func build_motorbike(st: SurfaceTool, pos: Vector3, yaw: float, rng: RandomNumberGenerator) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var col: Color = MOTO_COLORS[rng.randi() % MOTO_COLORS.size()]
	_lbox(st, pos, basis, Vector3(0.0, 0.55, 0.0), Vector3(0.42, 0.32, 1.55), col)
	_lbox(st, pos, basis, Vector3(0.0, 0.85, 0.3), Vector3(0.3, 0.18, 0.4), Color(0.1, 0.1, 0.1))
	for side in [-1.0, 1.0]:
		_cyl_local(st, pos, basis, Vector3(0.0, 0.28, 0.62 * side), 0.28, 0.06, Color(0.06, 0.06, 0.06), 10)
	_rod(st, pos + basis * Vector3(0.0, 0.9, 0.85), pos + basis * Vector3(0.0, 1.05, 1.05), 0.02, TRIM_COLOR)


static func build_stool(st: SurfaceTool, pos: Vector3, rng: RandomNumberGenerator) -> void:
	var col: Color = STOOL_COLORS[rng.randi() % STOOL_COLORS.size()]
	_cyl_local(st, pos, Basis.IDENTITY, Vector3.ZERO, 0.16, 0.28, col, 8)
	for i in 4:
		var a := TAU * float(i) / 4.0
		var leg := Vector3(cos(a) * 0.14, 0.0, sin(a) * 0.14)
		_rod(st, pos + leg, pos + leg + Vector3(0.0, -0.02, 0.0), 0.015, col * 0.9)


# ------------------------------------------------------------ city tube houses (nha ong)

# `fill_w` is the footprint width to actually build (>= the lot's own `w`),
# closing most of the gap to the next lot so the street reads as continuous
# frontages rather than detached boxes -- see WorldTown._build_near.
static func build_house_near(st_f: SurfaceTool, st_r: SurfaceTool, st_t: SurfaceTool, st_g: SurfaceTool, body: StaticBody3D, lot: Dictionary, seed_id: int, fill_w: float = -1.0, cols = null, st_i: SurfaceTool = null) -> void:
	var lot_w: float = maxf(3.0, float(lot.get("w", 6.0)))
	var w: float = maxf(lot_w, fill_w) if fill_w > 0.0 else lot_w
	var d: float = maxf(4.0, float(lot.get("d", 10.0)))
	var yaw: float = float(lot.get("yaw", 0.0))
	var floors: int = clampi(int(lot.get("floors", 2)), 2, 6)
	var base := Vector3(float(lot.get("x", 0.0)), float(lot.get("y", 0.0)), float(lot.get("z", 0.0)))
	var basis := Basis(Vector3.UP, yaw)
	var rng := lot_rng(seed_id)
	var facade: Color = FACADE_COLORS[rng.randi() % FACADE_COLORS.size()]
	var roof_kind := rng.randi() % 3 # 0 flat+parapet, 1 gable tile, 2 corrugated sheet
	var h: float = float(floors) * FLOOR_H
	var hw := w * 0.5
	var hd := d * 0.5
	var bw := w - 0.15
	var bd := d - 0.15

	# shell: a grime/rain-streak gradient near the ground on every wall;
	# window/door/balcony/roof detail is then overlaid on top (see below)
	# a walk-in shop on the ground floor (city houses, which pass a collider list)
	var room_d := minf(bd * 0.6, 7.5)
	var walk_in: bool = cols != null and shop_kind(seed_id) >= 0 and room_d >= 4.0 and bw >= 3.4
	if walk_in:
		_open_shell(st_f, st_t, base, basis, bw, bd, h, room_d, facade, rng, cols)
	else:
		_grime_box(st_f, base, basis, Vector3(0.0, h * 0.5, 0.0), Vector3(bw, h, bd), facade, rng, true)
		if cols != null:
			_col(cols, base, basis, Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d))

	var win_w := 0.9
	var win_h := 1.5
	var n_win: int = 2 if bw > 5.5 else 1
	var floor0_h := FLOOR_H

	for fl in floors:
		var fy: float = float(fl) * FLOOR_H
		if fl == 0:
			if walk_in:
				_shop_room(st_i if st_i != null else st_t, st_g, base, basis, bw, bd, room_d, rng, seed_id, cols)
			else:
				_shop_front(st_f, st_t, st_g, base, basis, bw, hw, hd, rng, seed_id)
		else:
			var wy := fy + FLOOR_H * 0.5
			if n_win == 2:
				for wx in [-bw * 0.22, bw * 0.22]:
					_window(st_t, st_g, base, basis, Vector3(wx, wy, -hd + 0.03), win_w, win_h, rng)
			else:
				_window(st_t, st_g, base, basis, Vector3(0.0, wy, -hd + 0.03), win_w, win_h, rng)
			if rng.randf() < 0.3:
				_ac_unit(st_t, base, basis, Vector3(hw - 0.55, wy + 0.15, -hd + 0.02), rng)
			# balcony + railing on floors 2+
			var bal_d := 0.85
			_lbox(st_f, base, basis, Vector3(0.0, fy + 0.05, -hd - bal_d * 0.5), Vector3(bw * 0.78, 0.1, bal_d), facade)
			var rail_y := fy + 0.1
			var rw := bw * 0.78
			# railing: a top rail and a row of balusters on the balcony's
			# front edge only (the sides and back are hidden by the house)
			_lbox_faces(st_t, base, basis, Vector3(0.0, rail_y + 1.0, -hd - bal_d + 0.05), Vector3(rw, 0.07, 0.07), TRIM_COLOR, ["front", "top", "bottom"])
			_lbox_faces(st_t, base, basis, Vector3(0.0, rail_y + 0.12, -hd - bal_d + 0.05), Vector3(rw, 0.05, 0.05), TRIM_COLOR, ["front", "top"])
			var bars := maxi(3, int(rw / 0.55))
			for i in bars + 1:
				var bx: float = -rw * 0.5 + rw * float(i) / float(bars)
				_lbox_faces(st_t, base, basis, Vector3(bx, rail_y + 0.55, -hd - bal_d + 0.05), Vector3(0.035, 0.9, 0.035), TRIM_COLOR, ["front", "left", "right"])
			for side_x: float in [-rw * 0.5, rw * 0.5]:
				_lbox_faces(st_t, base, basis, Vector3(side_x, rail_y + 0.55, -hd - bal_d * 0.5), Vector3(0.035, 0.9, bal_d), TRIM_COLOR, ["left", "right"])
			if rng.randf() < 0.45:
				# a potted plant on the balcony rail
				var px: float = -rw * 0.35 + rng.randf() * rw * 0.7
				_cyl_local(st_t, base, basis, Vector3(px, rail_y + 0.55, -hd - bal_d + 0.1), 0.12, 0.18, Color(0.5, 0.32, 0.22), 6)
				_cyl_local(st_t, base, basis, Vector3(px, rail_y + 0.73, -hd - bal_d + 0.1), 0.02, 0.35, Color(0.2, 0.5, 0.22), 5)
			elif rng.randf() < 0.35:
				# a laundry line across the balcony
				var lp0 := base + basis * Vector3(-rw * 0.4, rail_y + 0.9, -hd - bal_d * 0.5)
				var lp1 := base + basis * Vector3(rw * 0.4, rail_y + 0.9, -hd - bal_d * 0.5)
				_rod(st_t, lp0, lp1, 0.008, TRIM_COLOR)
				for i in 3:
					var t := (float(i) + 0.5) / 3.0
					var cp := lp0.lerp(lp1, t) + Vector3(0.0, -0.22, 0.0)
					var cc: Color = SIGN_COLORS[(i + seed_id) % SIGN_COLORS.size()]
					_lbox(st_t, cp, Basis.IDENTITY, Vector3.ZERO, Vector3(0.28, 0.4, 0.03), cc)

	match roof_kind:
		0:
			_lbox(st_r, base, basis, Vector3(0.0, h + 0.1, 0.0), Vector3(w, 0.2, d), ROOF_FLAT_COLOR)
			_lbox_faces(st_r, base, basis, Vector3(0.0, h + 0.5, 0.0), Vector3(w, 0.6, d), ROOF_FLAT_COLOR * 0.9, ["front", "back", "left", "right"])
			for i in 5:
				var bx: float = -w * 0.42 + w * 0.84 * float(i) / 4.0
				_lbox(st_t, base, basis, Vector3(bx, h + 0.95, -hd + 0.1), Vector3(0.04, 0.7, 0.04), TRIM_COLOR)
			_lbox(st_t, base, basis, Vector3(0.0, h + 1.25, -hd + 0.1), Vector3(w * 0.86, 0.04, 0.04), TRIM_COLOR)
			if rng.randf() < 0.7:
				var tx: float = hw * 0.45 * (1.0 if rng.randf() < 0.5 else -1.0)
				_cyl_local(st_t, base, basis, Vector3(tx, h + 0.2, hd * 0.3), 0.5, 1.1, TANK_COLOR)
		1:
			_gable_roof(st_r, base, basis, hw + 0.35, hd + 0.35, h, h + 1.4, ROOF_TILE_COLOR)
		_:
			_sheet_roof(st_r, base, basis, hw + 0.3, hd + 0.3, h + 0.2, h + 1.1, ROOF_SHEET_COLORS)

	_street_clutter(st_t, base, basis, hw, hd, rng, cols)
	add_collider(body, base, basis, w, h, d)


# ------------------------------------------------------------ shop fronts

const SHOP_NAMES := [
	["TẠP HÓA", "BÁCH HÓA", "TẠP HÓA THU HÀ", "ĐẠI LÝ GẠO", "BIA - NƯỚC NGỌT", "TẠP HÓA MINH ANH", "VĂN PHÒNG PHẨM"],
	["PHỞ BÒ", "CƠM BÌNH DÂN", "BÚN CHẢ", "BÁNH MÌ", "CÀ PHÊ", "CHÈ", "BÚN RIÊU", "PHỞ GÀ", "BÁNH CUỐN", "LẨU"],
	["QUẦN ÁO", "THỜI TRANG", "VẢI SỢI", "GIÀY DÉP", "MAY ĐO"],
	["SỬA XE", "ĐIỆN MÁY", "ĐỒNG HỒ", "THUỐC TÂY", "TIỆM VÀNG", "HỚT TÓC", "SỬA ĐIỆN TỬ", "RADIO - CASSETTE"],
]
const GOODS: Array[Color] = [Color(0.72, 0.22, 0.16), Color(0.86, 0.68, 0.26), Color(0.24, 0.4, 0.66), Color(0.3, 0.52, 0.3), Color(0.86, 0.85, 0.8), Color(0.55, 0.36, 0.22), Color(0.7, 0.42, 0.52), Color(0.95, 0.93, 0.88), Color(0.35, 0.3, 0.26)]
const SHOP_H := 2.5


# -1 a closed shutter, else 0 grocery, 1 eatery / cafe, 2 clothes, 3 repair /
# pharmacy / gold shop. Deterministic per house, so WorldTown can label it.
static func shop_kind(seed_id: int) -> int:
	var r := lot_rng(seed_id ^ 0x51a9)
	if r.randf() < 0.22:
		return -1
	var x := r.randf()
	return 0 if x < 0.3 else (1 if x < 0.62 else (2 if x < 0.8 else 3))


static func shop_name(seed_id: int) -> String:
	var k := shop_kind(seed_id)
	if k < 0:
		return ""
	var names: Array = SHOP_NAMES[k]
	return names[lot_rng(seed_id ^ 0x7777).randi() % names.size()]


# The ground floor: open shops show a lit interior with goods spilling onto
# the sidewalk (a street of closed shutters read as a ghost town); a few stay
# shuttered. Overlays on the house shell's front wall (see _window).
static func _shop_front(st_f: SurfaceTool, st_t: SurfaceTool, st_g: SurfaceTool, base: Vector3, basis: Basis, bw: float, hw: float, hd: float, rng: RandomNumberGenerator, seed_id: int) -> void:
	var shop_w := bw * 0.86
	var shop_h := SHOP_H
	var front := -hd
	var kind := shop_kind(seed_id)
	var sign_col: Color = SIGN_COLORS[rng.randi() % SIGN_COLORS.size()]
	# the sign board over the opening (WorldTown writes the shop's name on it)
	_lbox(st_t, base, basis, Vector3(0.0, shop_h + 0.5, front - 0.06), Vector3(shop_w * 1.02, 0.8, 0.1), sign_col)
	if kind < 0:
		_lbox_faces(st_t, base, basis, Vector3(0.0, shop_h * 0.5, front - 0.03), Vector3(shop_w, shop_h, 0.06), Color(0.42, 0.44, 0.45), ["front"])
		for slat in range(10):
			var sy: float = 0.15 + shop_h * float(slat) / 10.0
			_lbox_faces(st_t, base, basis, Vector3(0.0, sy, front - 0.065), Vector3(shop_w - 0.04, 0.025, 0.01), Color(0.3, 0.32, 0.33), ["front"])
		return
	# the dark room behind the opening, a lit ceiling strip, the shutter rolled up
	_lbox_faces(st_t, base, basis, Vector3(0.0, shop_h * 0.5, front - 0.02), Vector3(shop_w, shop_h, 0.04), Color(0.16, 0.13, 0.1), ["front"])
	_lbox_faces(st_t, base, basis, Vector3(0.0, shop_h - 0.12, front - 0.05), Vector3(shop_w - 0.2, 0.08, 0.04), Color(1.0, 0.93, 0.75), ["front", "bottom"])
	_lbox(st_t, base, basis, Vector3(0.0, shop_h + 0.02, front - 0.14), Vector3(shop_w, 0.22, 0.22), Color(0.5, 0.52, 0.53))
	for side: float in [-1.0, 1.0]:
		_lbox(st_f, base, basis, Vector3(side * (shop_w * 0.5 + 0.06), shop_h * 0.5, front - 0.05), Vector3(0.14, shop_h, 0.12), Color(0.8, 0.78, 0.74))
	match kind:
		0:
			# shelves of goods at the opening, crates and sacks out front
			for row in 3:
				var sy: float = 0.5 + float(row) * 0.6
				_lbox(st_t, base, basis, Vector3(0.0, sy, front - 0.22), Vector3(shop_w - 0.4, 0.04, 0.35), Color(0.45, 0.33, 0.22))
				var nb := int((shop_w - 0.5) / 0.28)
				for i in nb:
					var bx := -shop_w * 0.5 + 0.35 + float(i) * 0.28
					_goods(st_t, base, basis, Vector3(bx, sy + 0.02, front - 0.24), 0.3, rng)
			for i in rng.randi_range(2, 4):
				var cx := rng.randf_range(-hw + 0.5, hw - 0.5)
				_lbox(st_t, base, basis, Vector3(cx, 0.2, front - 0.7 - rng.randf() * 0.5), Vector3(0.45, 0.4, 0.35), GOODS[rng.randi() % GOODS.size()] * 0.9)
		1:
			# the kitchen counter at the door, low tables and plastic stools
			_lbox(st_t, base, basis, Vector3(-shop_w * 0.25, 0.45, front - 0.45), Vector3(1.4, 0.9, 0.6), Color(0.7, 0.7, 0.72))
			_cyl_local(st_t, base, basis, Vector3(-shop_w * 0.25 - 0.3, 0.9, front - 0.45), 0.24, 0.42, Color(0.6, 0.6, 0.62), 10)
			_cyl_local(st_t, base, basis, Vector3(-shop_w * 0.25 + 0.3, 0.9, front - 0.45), 0.2, 0.3, Color(0.35, 0.33, 0.3), 10)
			for t in rng.randi_range(1, 2):
				var tx: float = shop_w * 0.15 + float(t) * 1.2 - 0.6
				var tp := base + basis * Vector3(tx, 0.0, front - 1.4)
				_lbox(st_t, tp, basis, Vector3(0.0, 0.48, 0.0), Vector3(0.8, 0.05, 0.6), Color(0.85, 0.3, 0.2) if rng.randf() < 0.5 else Color(0.2, 0.45, 0.75))
				for leg: Vector2 in [Vector2(-0.35, -0.25), Vector2(0.35, -0.25), Vector2(-0.35, 0.25), Vector2(0.35, 0.25)]:
					_lbox(st_t, tp, basis, Vector3(leg.x, 0.24, leg.y), Vector3(0.04, 0.48, 0.04), Color(0.3, 0.3, 0.3))
				for sx: float in [-0.65, 0.65]:
					build_stool(st_t, tp + basis * Vector3(sx, 0.0, 0.0), rng)
		2:
			# clothes racks: hanging garments in a row
			for rack in 2:
				var rz: float = front - 0.3 - float(rack) * 0.5
				_lbox(st_t, base, basis, Vector3(0.0, 1.9, rz), Vector3(shop_w - 0.4, 0.03, 0.03), Color(0.7, 0.7, 0.72))
				var nc := int((shop_w - 0.6) / 0.3)
				for i in nc:
					var gx := -shop_w * 0.5 + 0.45 + float(i) * 0.3
					_lbox_faces(st_t, base, basis, Vector3(gx, 1.45, rz), Vector3(0.05, 0.85, 0.42), GOODS[rng.randi() % GOODS.size()], ["left", "right", "front", "back"])
		_:
			# a glass display counter, tyres stacked by the door
			_lbox(st_t, base, basis, Vector3(0.0, 0.45, front - 0.4), Vector3(shop_w * 0.7, 0.9, 0.5), Color(0.55, 0.5, 0.45))
			_lbox_faces(st_g, base, basis, Vector3(0.0, 0.7, front - 0.66), Vector3(shop_w * 0.66, 0.35, 0.02), GLASS_COLOR * 2.0, ["front"])
			for i in rng.randi_range(2, 4):
				var tx := rng.randf_range(-shop_w * 0.4, shop_w * 0.4)
				_cyl_local(st_t, base, basis, Vector3(tx, 0.04 + float(i) * 0.09, front - 1.1), 0.3, 0.08, Color(0.08, 0.08, 0.08), 10)
	if rng.randf() < 0.55:
		_awning(st_t, base, basis, Vector3(0.0, shop_h + 1.0, front), shop_w * 1.05, sign_col, Color(0.96, 0.96, 0.92))
	if rng.randf() < 0.45:
		_vertical_sign(st_t, base, basis, Vector3(hw - 0.35, shop_h + 1.9, front - 0.25), 2.4, SIGN_COLORS[rng.randi() % SIGN_COLORS.size()])


# ------------------------------------------------------------ walk-in shops

const ROOM_WALL := 0.2
const WALL_IN: Array[Color] = [Color(0.93, 0.91, 0.84), Color(0.86, 0.9, 0.88), Color(0.95, 0.89, 0.78), Color(0.9, 0.9, 0.92)]
const FLOOR_TILE: Array[Color] = [Color(0.78, 0.72, 0.62), Color(0.72, 0.7, 0.68), Color(0.62, 0.5, 0.42), Color(0.82, 0.8, 0.76)]


static func _col(cols: Array, base: Vector3, basis: Basis, c: Vector3, s: Vector3) -> void:
	cols.append([Transform3D(basis, base + basis * c), s])


# The house shell with an open, walk-in shop on the ground floor: a room
# room_d deep behind a full-width opening (side walls, a lintel, the rear
# of the house and the floors above are solid). Colliders go into `cols`.
static func _open_shell(st_f: SurfaceTool, st_t: SurfaceTool, base: Vector3, basis: Basis, bw: float, bd: float, h: float, room_d: float, facade: Color, rng: RandomNumberGenerator, cols: Array) -> void:
	var hw := bw * 0.5
	var hd := bd * 0.5
	var g := FLOOR_H
	# the floors above
	_grime_box(st_f, base, basis, Vector3(0.0, g + (h - g) * 0.5, 0.0), Vector3(bw, h - g, bd), facade, rng, true)
	_col(cols, base, basis, Vector3(0.0, g + (h - g) * 0.5, 0.0), Vector3(bw, h - g, bd))
	# the ground floor behind the shop room
	var rear := bd - room_d
	_grime_box(st_f, base, basis, Vector3(0.0, g * 0.5, -hd + room_d + rear * 0.5), Vector3(bw, g, rear), facade, rng, false)
	_col(cols, base, basis, Vector3(0.0, g * 0.5, -hd + room_d + rear * 0.5), Vector3(bw, g, rear))
	# side walls and the lintel over the opening
	for side: float in [-1.0, 1.0]:
		var c := Vector3(side * (hw - ROOM_WALL * 0.5), g * 0.5, -hd + room_d * 0.5)
		_grime_box(st_f, base, basis, c, Vector3(ROOM_WALL, g, room_d), facade, rng, false)
		_col(cols, base, basis, c, Vector3(ROOM_WALL, g, room_d))
	_lbox(st_f, base, basis, Vector3(0.0, (SHOP_H + g) * 0.5, -hd + 0.1), Vector3(bw, g - SHOP_H, 0.2), facade * 0.92)
	# inside: painted walls, a tiled floor, a white ceiling with lit strips
	var wall_in: Color = WALL_IN[rng.randi() % WALL_IN.size()]
	var iw := bw - ROOM_WALL * 2.0
	_lbox_faces(st_t, base, basis, Vector3(0.0, g * 0.5, -hd + room_d - 0.01), Vector3(iw, g, 0.02), wall_in, ["front"])
	for side: float in [-1.0, 1.0]:
		var face: Array[String] = []
		face.append("left" if side > 0.0 else "right")
		_lbox_faces(st_t, base, basis, Vector3(side * (hw - ROOM_WALL - 0.01), g * 0.5, -hd + room_d * 0.5), Vector3(0.02, g, room_d), wall_in, face)
	var tile: Color = FLOOR_TILE[rng.randi() % FLOOR_TILE.size()]
	_lbox_faces(st_t, base, basis, Vector3(0.0, 0.1, -hd + room_d * 0.5), Vector3(iw, 0.2, room_d), tile, ["top"])
	_col(cols, base, basis, Vector3(0.0, 0.1, -hd + room_d * 0.5), Vector3(iw, 0.2, room_d))
	var nj := int(room_d / 0.6)
	for j in nj:
		_lbox_faces(st_t, base, basis, Vector3(0.0, 0.205, -hd + 0.3 + float(j) * 0.6), Vector3(iw, 0.005, 0.02), tile * 0.8, ["top"])
	_lbox_faces(st_t, base, basis, Vector3(0.0, g - 0.01, -hd + room_d * 0.5), Vector3(iw, 0.02, room_d), Color(0.95, 0.95, 0.93), ["bottom"])
	for k in maxi(1, int(room_d / 2.5)):
		_lbox_faces(st_t, base, basis, Vector3(0.0, g - 0.04, -hd + 1.2 + float(k) * 2.5), Vector3(1.2, 0.04, 0.12), Color(1.6, 1.55, 1.4), ["bottom"])


# What is inside a walk-in shop, by kind; every solid piece also gets a
# collider (shelves, counters, tables) so the room can be walked around in.
static func _shop_room(st_t: SurfaceTool, st_g: SurfaceTool, base: Vector3, basis: Basis, bw: float, bd: float, room_d: float, rng: RandomNumberGenerator, seed_id: int, cols: Array) -> void:
	var hw := bw * 0.5 - ROOM_WALL
	var hd := bd * 0.5
	var z0 := -hd # the opening
	var zb := -hd + room_d # the back wall
	var y0 := 0.2 # the floor
	var kind := shop_kind(seed_id)
	var sign_col: Color = SIGN_COLORS[rng.randi() % SIGN_COLORS.size()]
	# sign board on the lintel, the shutter rolled up under it
	_lbox(st_t, base, basis, Vector3(0.0, SHOP_H + 0.4, z0 - 0.08), Vector3(bw * 0.96, 0.75, 0.1), sign_col)
	_lbox(st_t, base, basis, Vector3(0.0, SHOP_H - 0.08, z0 + 0.18), Vector3(bw - 0.4, 0.18, 0.18), Color(0.5, 0.52, 0.53))
	match kind:
		0:
			# grocery: tall shelving on both side walls and the back, a counter by the door
			for side: float in [-1.0, 1.0]:
				_shelf_unit(st_t, base, basis, Vector3(side * (hw - 0.25), y0, z0 + 0.8 + (room_d - 1.6) * 0.5), Vector3(0.45, 2.0, room_d - 1.6), 4, rng, cols, true)
			_shelf_unit(st_t, base, basis, Vector3(0.0, y0, zb - 0.25), Vector3(maxf(bw - 1.6, 0.8), 2.0, 0.45), 4, rng, cols, false)
			if hw > 1.8:
				_shelf_unit(st_t, base, basis, Vector3(0.0, y0, z0 + room_d * 0.55), Vector3(0.5, 1.3, room_d * 0.4), 3, rng, cols, true)
			_counter(st_t, st_g, base, basis, Vector3(-hw + 1.0, y0, z0 + 0.8), Vector3(1.0, 0.95, 0.55), cols)
			for i in rng.randi_range(2, 4):
				var cx := rng.randf_range(-hw + 0.4, hw - 0.4)
				var cz := z0 - rng.randf_range(0.4, 1.1)
				_lbox(st_t, base, basis, Vector3(cx, 0.2, cz), Vector3(0.45, 0.4, 0.35), GOODS[rng.randi() % GOODS.size()] * 0.9)
				_col(cols, base, basis, Vector3(cx, 0.2, cz), Vector3(0.45, 0.4, 0.35))
		1:
			# eatery / cafe: the kitchen at the back, tables inside and out
			_counter(st_t, st_g, base, basis, Vector3(0.0, y0, zb - 0.4), Vector3(maxf(bw - 1.6, 0.8), 0.9, 0.6), cols)
			for i in 3:
				_cyl_local(st_t, base, basis, Vector3(-hw + 0.8 + float(i) * 0.9, y0 + 0.9, zb - 0.4), 0.22, 0.35, Color(0.62, 0.62, 0.64), 10)
			_lbox(st_t, base, basis, Vector3(hw - 0.4, y0 + 0.9, zb - 0.45), Vector3(0.7, 1.8, 0.6), Color(0.92, 0.93, 0.94)) # fridge
			_col(cols, base, basis, Vector3(hw - 0.4, y0 + 0.9, zb - 0.45), Vector3(0.7, 1.8, 0.6))
			_lbox_faces(st_t, base, basis, Vector3(-hw + 0.02, 1.9, z0 + room_d * 0.5), Vector3(0.02, 0.8, 1.2), Color(0.12, 0.2, 0.15), ["right"]) # menu board
			var rows := maxi(1, int((room_d - 2.2) / 1.6))
			for r in rows:
				var pair := 2 if hw > 1.6 else 1
				for c2 in pair:
					var tx: float = (-hw * 0.45 + float(c2) * hw * 0.9) if pair == 2 else 0.0
					_table_set(st_t, base, basis, Vector3(tx, y0, z0 + 1.0 + float(r) * 1.6), rng, cols)
			_table_set(st_t, base, basis, Vector3(rng.randf_range(-hw * 0.5, hw * 0.5), 0.0, z0 - 1.2), rng, cols)
		2:
			# clothes: racks along the walls, a mirror, a counter
			for side: float in [-1.0, 1.0]:
				var rz := z0 + 0.6
				var rl := room_d - 1.2
				_lbox(st_t, base, basis, Vector3(side * (hw - 0.35), 1.9, rz + rl * 0.5), Vector3(0.03, 0.03, rl), Color(0.75, 0.75, 0.78))
				var nc := int(rl / 0.28)
				for i in nc:
					_lbox_faces(st_t, base, basis, Vector3(side * (hw - 0.35), 1.42, rz + 0.14 + float(i) * 0.28), Vector3(0.42, 0.85, 0.05), GOODS[rng.randi() % GOODS.size()], ["left", "right", "front", "back"])
				_col(cols, base, basis, Vector3(side * (hw - 0.35), 1.2, rz + rl * 0.5), Vector3(0.45, 1.6, rl))
			_lbox_faces(st_g, base, basis, Vector3(0.0, 1.3, zb - 0.02), Vector3(0.9, 1.7, 0.02), GLASS_COLOR * 3.0, ["front"])
			_counter(st_t, st_g, base, basis, Vector3(0.0, y0, zb - 1.2), Vector3(1.4, 0.95, 0.55), cols)
		_:
			# repair / pharmacy / gold: glass display counters, shelves behind
			_counter(st_t, st_g, base, basis, Vector3(0.0, y0, zb - 1.3), Vector3(maxf(bw - 1.4, 0.8), 0.95, 0.55), cols)
			for side: float in [-1.0, 1.0]:
				_counter(st_t, st_g, base, basis, Vector3(side * (hw - 0.35), y0, z0 + room_d * 0.45), Vector3(0.55, 0.95, room_d * 0.45), cols)
			_shelf_unit(st_t, base, basis, Vector3(0.0, y0, zb - 0.25), Vector3(maxf(bw - 1.0, 0.8), 2.1, 0.4), 4, rng, cols, false)
			if rng.randf() < 0.5:
				for i in 4:
					_cyl_local(st_t, base, basis, Vector3(hw - 0.5, 0.25 + float(i) * 0.1, z0 - 0.6), 0.32, 0.09, Color(0.07, 0.07, 0.07), 12)
				_col(cols, base, basis, Vector3(hw - 0.5, 0.45, z0 - 0.6), Vector3(0.65, 0.5, 0.65))
	if rng.randf() < 0.5:
		_awning(st_t, base, basis, Vector3(0.0, SHOP_H + 0.95, z0), bw * 0.96, sign_col, Color(0.96, 0.96, 0.92))
	if rng.randf() < 0.45:
		_vertical_sign(st_t, base, basis, Vector3(bw * 0.5 - 0.35, SHOP_H + 1.9, z0 - 0.25), 2.4, SIGN_COLORS[rng.randi() % SIGN_COLORS.size()])


# A shelving unit (posts, boards and rows of goods); `along_z` puts its long
# side along the room's depth (against a side wall).
static func _shelf_unit(st_t: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, s: Vector3, levels: int, rng: RandomNumberGenerator, cols: Array, along_z: bool) -> void:
	var wood := Color(0.5, 0.36, 0.24)
	var long_len := s.z if along_z else s.x
	var depth := s.x if along_z else s.z
	for lv in levels:
		var y := c.y + 0.15 + float(lv) * (s.y - 0.2) / float(maxi(levels - 1, 1))
		var board := Vector3(depth, 0.035, long_len) if along_z else Vector3(long_len, 0.035, depth)
		_lbox(st_t, base, basis, Vector3(c.x, y, c.z), board, wood)
		if lv == levels - 1:
			continue
		var n := int(long_len / 0.3)
		for i in n:
			var t := -long_len * 0.5 + 0.15 + float(i) * 0.3
			var gp := Vector3(c.x, y + 0.02, c.z + t) if along_z else Vector3(c.x + t, y + 0.02, c.z)
			_goods(st_t, base, basis, gp, depth, rng)
	for e: float in [-0.5, 0.5]:
		var pp := Vector3(c.x, c.y + s.y * 0.5, c.z + e * long_len) if along_z else Vector3(c.x + e * long_len, c.y + s.y * 0.5, c.z)
		_lbox(st_t, base, basis, pp, Vector3(0.05, s.y, 0.05), wood * 0.8)
	_col(cols, base, basis, Vector3(c.x, c.y + s.y * 0.5, c.z), Vector3(s.x, s.y, s.z))


# One shelf slot's worth of goods standing at `p` (its base): cartons with
# a printed band, rows of packets, a pair of bottles, cans or a jar -- not a
# coloured block. Kept lean (a city block holds thousands of these).
static func _goods(st: SurfaceTool, base: Vector3, basis: Basis, p: Vector3, depth: float, rng: RandomNumberGenerator) -> void:
	var col: Color = GOODS[rng.randi() % GOODS.size()]
	var r := rng.randf()
	if r < 0.35: # a carton with a printed band
		var h := rng.randf_range(0.18, 0.3)
		var cs := Vector3(0.26, h, minf(depth * 0.7, 0.26))
		_lbox_faces(st, base, basis, p + Vector3(0.0, h * 0.5, 0.0), cs, Color(0.72, 0.6, 0.44), ["front", "top", "left", "right"])
		_lbox_faces(st, base, basis, p + Vector3(0.0, h * 0.55, 0.0), Vector3(cs.x + 0.004, h * 0.35, cs.z + 0.004), col, ["front"])
	elif r < 0.6: # packets in a row
		for k in 3:
			_lbox_faces(st, base, basis, p + Vector3(-0.08 + 0.08 * float(k), 0.08, 0.0), Vector3(0.06, 0.16, 0.11), col * rng.randf_range(0.85, 1.05), ["front", "top", "left", "right"])
	elif r < 0.75: # bottles: body and neck
		var glass := Color(0.35, 0.55, 0.3) if col.g > col.r else Color(0.55, 0.35, 0.18)
		for k in 2:
			var bp := p + Vector3(-0.05 + 0.1 * float(k), 0.0, 0.0)
			_can(st, base, basis, bp, 0.032, 0.17, glass, 6)
			_can(st, base, basis, bp + Vector3(0.0, 0.17, 0.0), 0.014, 0.08, col, 5)
	elif r < 0.9: # cans
		for k in 3:
			_can(st, base, basis, p + Vector3(-0.08 + 0.08 * float(k), 0.0, 0.0), 0.033, 0.115, col, 6)
	else: # a jar with a lid
		_can(st, base, basis, p, 0.05, 0.13, col * 0.8, 7)
		_can(st, base, basis, p + Vector3(0.0, 0.13, 0.0), 0.052, 0.03, Color(0.85, 0.2, 0.15) if rng.randf() < 0.5 else Color(0.9, 0.85, 0.3), 7)


# A small upright cylinder: sides and top only (the bottom stands on a shelf).
static func _can(st: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, r: float, h: float, col: Color, seg: int) -> void:
	var top_l := c + Vector3(0.0, h, 0.0)
	for i in seg:
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		st.set_smooth_group(1)
		_quad(st, base + basis * (c + d0 * r), base + basis * (c + d1 * r), base + basis * (top_l + d1 * r), base + basis * (top_l + d0 * r), basis * (d0 + d1), col)
		st.set_smooth_group(-1)
		_tri(st, base + basis * top_l, base + basis * (top_l + d0 * r), base + basis * (top_l + d1 * r), basis * Vector3.UP, col)


# A counter with a glass front panel.
static func _counter(st_t: SurfaceTool, st_g: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, s: Vector3, cols: Array) -> void:
	_lbox(st_t, base, basis, Vector3(c.x, c.y + s.y * 0.5, c.z), s, Color(0.55, 0.45, 0.35))
	_lbox(st_t, base, basis, Vector3(c.x, c.y + s.y + 0.02, c.z), Vector3(s.x + 0.04, 0.04, s.z + 0.04), Color(0.85, 0.83, 0.78))
	_lbox_faces(st_g, base, basis, Vector3(c.x, c.y + s.y * 0.62, c.z - s.z * 0.5 - 0.01), Vector3(s.x * 0.9, s.y * 0.45, 0.02), GLASS_COLOR * 2.2, ["front"])
	_col(cols, base, basis, Vector3(c.x, c.y + s.y * 0.5, c.z), s)


# A low table with plastic stools around it.
static func _table_set(st_t: SurfaceTool, base: Vector3, basis: Basis, c: Vector3, rng: RandomNumberGenerator, cols: Array) -> void:
	var top_col := Color(0.85, 0.3, 0.2) if rng.randf() < 0.5 else Color(0.2, 0.45, 0.75)
	_lbox(st_t, base, basis, c + Vector3(0.0, 0.5, 0.0), Vector3(0.8, 0.05, 0.6), top_col)
	for leg: Vector2 in [Vector2(-0.35, -0.25), Vector2(0.35, -0.25), Vector2(-0.35, 0.25), Vector2(0.35, 0.25)]:
		_lbox(st_t, base, basis, c + Vector3(leg.x, 0.25, leg.y), Vector3(0.04, 0.5, 0.04), Color(0.3, 0.3, 0.3))
	_col(cols, base, basis, c + Vector3(0.0, 0.26, 0.0), Vector3(0.8, 0.52, 0.6))
	for sx: float in [-0.65, 0.65]:
		build_stool(st_t, base + basis * (c + Vector3(sx, 0.0, 0.0)), rng)
		_col(cols, base, basis, c + Vector3(sx, 0.15, 0.0), Vector3(0.32, 0.3, 0.32))


# Parked motorbikes and a plastic stool or two along the sidewalk in front of
# the shop -- the small touches that read as a lived-in street.
static func _street_clutter(st_t: SurfaceTool, base: Vector3, basis: Basis, hw: float, hd: float, rng: RandomNumberGenerator, cols = null) -> void:
	# (parked motorbikes are real Super Cub meshes placed by WorldTown)
	if rng.randf() < 0.4:
		var sx: float = (rng.randf() - 0.5) * hw * 1.4
		build_stool(st_t, base + basis * Vector3(sx, 0.0, -hd - 0.6), rng)
		if cols != null:
			_col(cols, base, basis, Vector3(sx, 0.15, -hd - 0.6), Vector3(0.32, 0.3, 0.32))


static func build_house_mid(st: SurfaceTool, lot: Dictionary, seed_id: int) -> void:
	var w: float = maxf(3.0, float(lot.get("w", 6.0)))
	var d: float = maxf(4.0, float(lot.get("d", 10.0)))
	var yaw: float = float(lot.get("yaw", 0.0))
	var floors: int = clampi(int(lot.get("floors", 2)), 1, 14)
	var base := Vector3(float(lot.get("x", 0.0)), float(lot.get("y", 0.0)), float(lot.get("z", 0.0)))
	var basis := Basis(Vector3.UP, yaw)
	var rng := lot_rng(seed_id)
	var facade: Color = FACADE_COLORS[rng.randi() % FACADE_COLORS.size()]
	var h: float = maxf(FLOOR_H, float(floors) * FLOOR_H)
	_lbox(st, base, basis, Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d), facade)
	_lbox(st, base, basis, Vector3(0.0, h + 0.08, 0.0), Vector3(w * 1.02, 0.16, d * 1.02), ROOF_FLAT_COLOR)


# ------------------------------------------------------------ market / station

# A market square (cho): a paved yard with rows of stalls (table + posts +
# tilted awning) rather than a single shed building -- floors is 0 for this
# lot.
static func build_market(st_f: SurfaceTool, st_r: SurfaceTool, st_t: SurfaceTool, body: StaticBody3D, lot: Dictionary, seed_id: int) -> void:
	var w: float = float(lot.get("w", 40.0))
	var d: float = float(lot.get("d", 30.0))
	var yaw: float = float(lot.get("yaw", 0.0))
	var base := Vector3(float(lot.get("x", 0.0)), float(lot.get("y", 0.0)), float(lot.get("z", 0.0)))
	var basis := Basis(Vector3.UP, yaw)
	var rng := lot_rng(seed_id)
	# paved square (a dark warm grey: 0.68 read as near-white/blown-out under
	# the strong daytime sun + bloom over a lot this size)
	_lbox(st_f, base, basis, Vector3(0.0, -0.03, 0.0), Vector3(w, 0.06, d), Color(0.4, 0.38, 0.35))
	var rows := 3
	var cols := 6
	var stall_w := w / float(cols) * 0.7
	var stall_d := d / float(rows) * 0.55
	for r in rows:
		var cz: float = -d * 0.5 + d * (float(r) + 0.5) / float(rows)
		for c in cols:
			var cx: float = -w * 0.5 + w * (float(c) + 0.5) / float(cols)
			var awning: Color = SIGN_COLORS[rng.randi() % SIGN_COLORS.size()]
			_lbox(st_t, base, basis, Vector3(cx, 0.8, cz), Vector3(stall_w, 0.06, stall_d), Color(0.55, 0.42, 0.28))
			var posts: Array[Vector2] = [
				Vector2(cx - stall_w * 0.45, cz - stall_d * 0.45), Vector2(cx + stall_w * 0.45, cz - stall_d * 0.45),
				Vector2(cx - stall_w * 0.45, cz + stall_d * 0.45), Vector2(cx + stall_w * 0.45, cz + stall_d * 0.45),
			]
			for p: Vector2 in posts:
				_lbox(st_t, base, basis, Vector3(p.x, 0.4, p.y), Vector3(0.05, 0.8, 0.05), TRIM_COLOR)
			_lbox(st_r, base, basis, Vector3(cx, 1.65, cz), Vector3(stall_w + 0.25, 0.04, stall_d + 0.25), awning)
			if rng.randf() < 0.5:
				build_stool(st_t, base + basis * Vector3(cx + stall_w * 0.3, 0.0, cz + stall_d * 0.6), rng)
	add_collider(body, base, basis, w, 0.4, d, -0.15)


static func build_station(st_f: SurfaceTool, st_r: SurfaceTool, st_t: SurfaceTool, st_g: SurfaceTool, body: StaticBody3D, lot: Dictionary, seed_id: int) -> void:
	var w: float = float(lot.get("w", 80.0))
	var d: float = float(lot.get("d", 20.0))
	var yaw: float = float(lot.get("yaw", 0.0))
	var base := Vector3(float(lot.get("x", 0.0)), float(lot.get("y", 0.0)), float(lot.get("z", 0.0)))
	var basis := Basis(Vector3.UP, yaw)
	var rng := lot_rng(seed_id)
	var h := 5.0
	_grime_box(st_f, base, basis, Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d), FACADE_COLORS[0], rng, true)
	_gable_roof(st_r, base, basis, w * 0.5 + 1.0, d * 0.5 + 1.5, h, h + 2.2, ROOF_TILE_COLOR)
	_lbox(st_t, base, basis, Vector3(0.0, h - 0.5, 0.0), Vector3(w * 0.9, 0.7, 0.15), TRIM_COLOR)
	var n_win := int(w / 6.0)
	for i in n_win:
		var wx: float = -w * 0.5 + w * (float(i) + 0.5) / float(n_win)
		_window(st_t, st_g, base, basis, Vector3(wx, h * 0.55, -d * 0.5 + 0.03), 1.3, 2.0, rng)
	add_collider(body, base, basis, w, h, d)


# ------------------------------------------------------------ hamlet houses

static func build_hamlet_house(st_f: SurfaceTool, st_r: SurfaceTool, st_t: SurfaceTool, st_g: SurfaceTool, body: StaticBody3D, lot: Dictionary, seed_id: int) -> void:
	var w: float = maxf(4.0, float(lot.get("w", 7.0)))
	var d: float = maxf(5.0, float(lot.get("d", 8.0)))
	var yaw: float = float(lot.get("yaw", 0.0))
	var floors: int = clampi(int(lot.get("floors", 1)), 1, 2)
	var base := Vector3(float(lot.get("x", 0.0)), float(lot.get("y", 0.0)), float(lot.get("z", 0.0)))
	var basis := Basis(Vector3.UP, yaw)
	var rng := lot_rng(seed_id)
	var facade: Color = FACADE_COLORS[rng.randi() % FACADE_COLORS.size()]
	var h: float = float(floors) * HAMLET_FLOOR_H
	var hw := w * 0.5
	var hd := d * 0.5
	_grime_box(st_f, base, basis, Vector3(0.0, h * 0.5, 0.0), Vector3(w, h, d), facade, rng, true)
	# Eaves sink slightly into the wall top (h - EAVE_OVERLAP, not h) so the
	# roof reads as resting on the wall instead of floating above it with a
	# visible gap -- the flat-roof and sheet-roof kinds elsewhere in this file
	# already have that overlap built into their box/strip geometry; the
	# gabled roof's own eave plane needs it added explicitly.
	_gable_roof(st_r, base, basis, hw + 0.6, hd + 0.6, h - EAVE_OVERLAP, h + 1.3 - EAVE_OVERLAP, ROOF_TILE_COLOR)
	# a door and a window either side of it, facing the street (local -z)
	_lbox_faces(st_t, base, basis, Vector3(0.0, 1.05, -hd + 0.03), Vector3(0.9, 2.1, 0.06), Color(0.35, 0.22, 0.14), ["front"])
	_window(st_t, st_g, base, basis, Vector3(-hw * 0.5, h * 0.55, -hd + 0.03), 0.85, 1.1, rng)
	if w > 6.0:
		_window(st_t, st_g, base, basis, Vector3(hw * 0.5, h * 0.55, -hd + 0.03), 0.85, 1.1, rng)
	# small brick/dirt yard patch in front (local -z, toward the street)
	_lbox(st_f, base, basis, Vector3(0.0, 0.03, -hd - 1.6), Vector3(w * 0.8, 0.06, 3.0), Color(0.65, 0.42, 0.3))
	add_collider(body, base, basis, w, h, d)


# ------------------------------------------------------------ streets

static func build_kerb_segment(st: SurfaceTool, a2: Vector2, b2: Vector2, road_width: float, terrain) -> void:
	var d2 := b2 - a2
	if d2.length() < 0.05:
		return
	var dir := d2.normalized()
	var side := Vector2(-dir.y, dir.x)
	var kerb_off := road_width * 0.5 + 0.3
	var walk_off := kerb_off + 2.2
	for s in [-1.0, 1.0]:
		var pa: Vector2 = a2 + side * kerb_off * s
		var pb: Vector2 = b2 + side * kerb_off * s
		var ya: float = terrain.height(pa.x, pa.y)
		var yb: float = terrain.height(pb.x, pb.y)
		var a_lo := Vector3(pa.x, ya, pa.y)
		var b_lo := Vector3(pb.x, yb, pb.y)
		var a_hi := a_lo + Vector3(0.0, 0.14, 0.0)
		var b_hi := b_lo + Vector3(0.0, 0.14, 0.0)
		var out: Vector3 = Vector3(side.x, 0.3, side.y) * s
		_quad(st, a_lo, b_lo, b_hi, a_hi, out, KERB_COLOR)
		# the sidewalk itself: a flat paved strip from the kerb out to the
		# building line (the town ground is a flat plain, so this is the
		# only visual relief between the road and the house fronts)
		var wa: Vector2 = a2 + side * walk_off * s
		var wb: Vector2 = b2 + side * walk_off * s
		var wya: float = terrain.height(wa.x, wa.y)
		var wyb: float = terrain.height(wb.x, wb.y)
		var top: Vector3 = Vector3(0.0, 0.14, 0.0)
		_quad(st, a_hi, b_hi, Vector3(wb.x, wyb, wb.y) + top, Vector3(wa.x, wya, wa.y) + top, Vector3.UP, SIDEWALK_COLOR)


# Pole + crossarm at `pos` (ground level); returns the wire attach point.
static func build_power_pole(st: SurfaceTool, pos: Vector3) -> Vector3:
	var h := 8.0
	_cyl_local(st, pos, Basis.IDENTITY, Vector3.ZERO, 0.14, h, TRIM_COLOR, 6)
	var top := pos + Vector3(0.0, h, 0.0)
	_lbox(st, top, Basis.IDENTITY, Vector3(0.0, -0.1, 0.0), Vector3(1.6, 0.12, 0.12), TRIM_COLOR)
	return top + Vector3(0.0, -0.1, 0.0)


static func build_wire_catenary(st: SurfaceTool, a: Vector3, b: Vector3, sag: float, segs: int = 8) -> void:
	var prev := a
	for i in range(1, segs + 1):
		var t := float(i) / float(segs)
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		_rod(st, prev, p, 0.025, TRIM_COLOR)
		prev = p


# Pole + lamp head at `pos` (ground level); returns the light's position.
static func build_street_lamp(st: SurfaceTool, pos: Vector3) -> Vector3:
	var h := 5.0
	_cyl_local(st, pos, Basis.IDENTITY, Vector3.ZERO, 0.09, h, TRIM_COLOR, 6)
	var head := pos + Vector3(0.0, h, 0.0)
	_lbox(st, head, Basis.IDENTITY, Vector3(0.3, -0.05, 0.0), Vector3(0.6, 0.18, 0.22), TRIM_COLOR)
	return head + Vector3(0.55, -0.1, 0.0)


static func build_bridge(st_f: SurfaceTool, st_t: SurfaceTool, body: StaticBody3D, bridge: Dictionary) -> void:
	var x0: float = bridge.get("x0", 0.0)
	var z0: float = bridge.get("z0", 0.0)
	var x1: float = bridge.get("x1", 0.0)
	var z1: float = bridge.get("z1", 0.0)
	var y0: float = bridge.get("y0", 0.0)
	var y1: float = bridge.get("y1", 0.0)
	var width: float = bridge.get("width", 6.0)
	var a := Vector3(x0, y0, z0)
	var b := Vector3(x1, y1, z1)
	var mid := (a + b) * 0.5
	var d := b - a
	var length := Vector2(d.x, d.z).length()
	if length < 0.1:
		return
	var yaw := atan2(d.x, d.z)
	var basis := Basis(Vector3.UP, yaw)
	var deck_h := 0.35
	var deck_len := length + 1.0
	_lbox(st_f, mid, basis, Vector3(0.0, deck_h * 0.5, 0.0), Vector3(width, deck_h, deck_len), Color(0.55, 0.53, 0.5))
	for s in [-1.0, 1.0]:
		_lbox(st_t, mid, basis, Vector3(width * 0.5 * s, deck_h + 0.45, 0.0), Vector3(0.08, 0.9, deck_len), TRIM_COLOR)
	add_collider(body, mid, basis, width, deck_h + 0.9, deck_len)

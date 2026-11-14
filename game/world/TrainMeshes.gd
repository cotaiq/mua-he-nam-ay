extends RefCounted
# Procedural rolling stock for the railway (rail pass, 2026-09-29): a
# 1980s Vietnamese metre-gauge passenger train — a Czech-built D12E-style
# diesel (hood unit, blue and white) and green-and-cream passenger coaches.
#
# Shapes are built from real cross-sections, not boxes: the coach body is its
# profile (tumblehome sides, a curved roof) extruded along the length, with
# the window band left open between the pillars (glass in the openings, an
# interior behind: floor, wooden seats, ceiling, so seated passengers show);
# doors and steps at both ends, gangway bellows, underframe boxes, roof
# vents. Bogies (frame, springs, flanged wheels on axles) are separate so
# they can turn on the curves and the wheels can spin.
#
# Local axes: +z forward along the track, +x to the right, y up from the
# rail top. Everything is shared between trains (built once).

const GAUGE := 1.0 # metre gauge
const COACH_LEN := 19.5
const COACH_HW := 1.42 # half width of the body
const FLOOR_Y := 1.12
const LOCO_LEN := 15.0
const WHEEL_R := 0.46
const BOGIE_SPACING_COACH := 13.2 # centre to centre
const BOGIE_SPACING_LOCO := 8.2

const COACH_GREEN := Color(0.13, 0.29, 0.25)
const COACH_CREAM := Color(0.86, 0.82, 0.68)
const ROOF_GREY := Color(0.46, 0.47, 0.47)
const LOCO_BLUE := Color(0.1, 0.24, 0.5)
const LOCO_WHITE := Color(0.9, 0.9, 0.86)
const LOCO_YELLOW := Color(0.92, 0.72, 0.12)
const DARK := Color(0.12, 0.12, 0.13)
const INTERIOR := Color(0.78, 0.74, 0.62)
const SEAT_WOOD := Color(0.5, 0.33, 0.2)

static var _cache := {}


# The shared materials: paint (vertex colours, a little clearcoat), glass,
# dark steel, and the interior.
static func mats() -> Dictionary:
	if _cache.has("mats"):
		return _cache.mats
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.roughness = 0.42
	paint.metallic = 0.15
	paint.clearcoat_enabled = true
	paint.clearcoat = 0.35
	paint.clearcoat_roughness = 0.3
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.2, 0.26, 0.28, 0.32)
	glass.roughness = 0.04
	glass.metallic = 0.4
	glass.metallic_specular = 0.9
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var steel := StandardMaterial3D.new()
	steel.vertex_color_use_as_albedo = true
	steel.vertex_color_is_srgb = true
	steel.roughness = 0.55
	steel.metallic = 0.7
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	var inside := StandardMaterial3D.new()
	inside.vertex_color_use_as_albedo = true
	inside.vertex_color_is_srgb = true
	inside.roughness = 0.8
	inside.cull_mode = BaseMaterial3D.CULL_DISABLED
	var lamp := StandardMaterial3D.new()
	lamp.albedo_color = Color(1.0, 0.95, 0.8)
	lamp.emission_enabled = true
	lamp.emission = Color(1.0, 0.92, 0.7)
	lamp.emission_energy_multiplier = 0.0
	var m := {"paint": paint, "glass": glass, "steel": steel, "inside": inside, "lamp": lamp}
	_cache.mats = m
	return m


# ------------------------------------------------------------ helpers

# Every triangle gets the normal its own winding implies, and the materials
# draw both sides (the renderer flips a back face's normal to the viewer), so
# the lighting is right whichever way round a face was listed.
static func _tri3(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	for v: Vector3 in [a, b, c]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(v)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	_tri3(st, a, b, c, col)
	_tri3(st, a, c, d, col)


# A box with every face pointing out (for the small parts).
static func _box(st: SurfaceTool, c: Vector3, s: Vector3, col: Color) -> void:
	var h := s * 0.5
	var p := [c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(-h.x, h.y, -h.z),
		c + Vector3(-h.x, -h.y, h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z)]
	for f: Array in [[4, 5, 6, 7], [1, 0, 3, 2], [5, 1, 2, 6], [0, 4, 7, 3], [7, 6, 2, 3], [0, 1, 5, 4]]:
		_quad(st, p[f[0]], p[f[1]], p[f[2]], p[f[3]], col)


# A cylinder along x (wheels, axles, lamps) or any axis via `axis`.
static func _cyl(st: SurfaceTool, c: Vector3, axis: Vector3, r: float, len: float, col: Color, seg := 14, caps := true) -> void:
	var a := axis.normalized()
	var u := a.cross(Vector3.UP if absf(a.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := a.cross(u)
	var p0 := c - a * len * 0.5
	var p1 := c + a * len * 0.5
	for i in seg:
		var t0 := TAU * float(i) / seg
		var t1 := TAU * float(i + 1) / seg
		var d0 := u * cos(t0) + v * sin(t0)
		var d1 := u * cos(t1) + v * sin(t1)
		_quad(st, p0 + d0 * r, p0 + d1 * r, p1 + d1 * r, p1 + d0 * r, col)
		if caps:
			_tri3(st, p1, p1 + d0 * r, p1 + d1 * r, col)
			_tri3(st, p0, p0 + d1 * r, p0 + d0 * r, col)


# Extrudes a half cross-section (x >= 0, listed bottom to top, each point
# with its colour) mirrored to the left, from z0 to z1, plus end caps.
static func _extrude(st: SurfaceTool, half: Array, z0: float, z1: float, caps := true) -> void:
	var full: Array = []
	for i in range(half.size() - 1, -1, -1):
		var q: Array = half[i]
		full.append([-float(q[0]), float(q[1]), q[2]])
	for q: Array in half:
		if float(q[0]) != 0.0 or full.is_empty() or float(full[full.size() - 1][0]) != 0.0:
			full.append(q)
	for i in full.size() - 1:
		var a: Array = full[i]
		var b: Array = full[i + 1]
		var col: Color = b[2] if float(b[1]) > float(a[1]) else a[2]
		_quad(st, Vector3(a[0], a[1], z0), Vector3(b[0], b[1], z0), Vector3(b[0], b[1], z1), Vector3(a[0], a[1], z1), col)
	if caps:
		var poly := PackedVector2Array()
		for q: Array in full:
			poly.append(Vector2(float(q[0]), float(q[1])))
		var idx := Geometry2D.triangulate_polygon(poly)
		for zz: float in [z0, z1]:
			for k in range(0, idx.size(), 3):
				var pa := poly[idx[k]]
				var pb := poly[idx[k + 1]]
				var pc := poly[idx[k + 2]]
				_tri3(st, Vector3(pa.x, pa.y, zz), Vector3(pb.x, pb.y, zz), Vector3(pc.x, pc.y, zz), full[idx[k]][2])


# ------------------------------------------------------------ the coach

# {body, glass, steel, inside, lamps: ArrayMesh; seats: Array of Vector3 (a
# passenger's seat, local), doors: Array of Vector3 (door positions, local)}
static func coach() -> Dictionary:
	if _cache.has("coach"):
		return _cache.coach
	var body := SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glass := SurfaceTool.new()
	glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steel := SurfaceTool.new()
	steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inside := SurfaceTool.new()
	inside.begin(Mesh.PRIMITIVE_TRIANGLES)
	var L := COACH_LEN
	var hz := L * 0.5
	var hw := COACH_HW
	var wy0 := 1.98 # window band
	var wy1 := 2.78
	# lower body (sill to the window band), the band above the windows and the
	# roof: profile pieces extruded full length
	var lower := [[hw - 0.03, FLOOR_Y - 0.12, COACH_GREEN], [hw, FLOOR_Y + 0.05, COACH_GREEN], [hw, wy0 - 0.12, COACH_GREEN], [hw, wy0 - 0.1, COACH_CREAM], [hw, wy0, COACH_CREAM]]
	_side_strips(body, lower, -hz + 0.9, hz - 0.9)
	var upper := [[hw, wy1, COACH_CREAM], [hw, wy1 + 0.08, COACH_CREAM], [hw, wy1 + 0.1, COACH_GREEN], [hw - 0.02, 3.08, COACH_GREEN], [hw - 0.08, 3.3, ROOF_GREY],
		[hw - 0.3, 3.55, ROOF_GREY], [hw - 0.7, 3.7, ROOF_GREY], [0.0, 3.76, ROOF_GREY]]
	_extrude(body, upper, -hz, hz, false)
	# the window band: pillars between 11 windows a side, glass in the gaps
	var n_win := 11
	var span := L - 3.6
	var pitch := span / float(n_win)
	var win_w := pitch - 0.42
	for side: float in [1.0, -1.0]:
		var x := hw * side
		var z := -hz + 1.8
		for i in n_win:
			var za := z + 0.21
			var zb := za + win_w
			# pillar before this window
			_quad(body, Vector3(x, wy0, z if side > 0 else za), Vector3(x, wy1, z if side > 0 else za), Vector3(x, wy1, za if side > 0 else z), Vector3(x, wy0, za if side > 0 else z), COACH_CREAM)
			# glass (a little inset) and its dark rubber frame
			var gx := x - 0.025 * side
			_quad(glass, Vector3(gx, wy0 + 0.04, za), Vector3(gx, wy1 - 0.04, za), Vector3(gx, wy1 - 0.04, zb), Vector3(gx, wy0 + 0.04, zb), Color.WHITE)
			for fr: Array in [[wy0, wy0 + 0.05], [wy1 - 0.05, wy1]]:
				_quad(steel, Vector3(x + 0.004 * side, fr[0], za), Vector3(x + 0.004 * side, fr[1], za), Vector3(x + 0.004 * side, fr[1], zb), Vector3(x + 0.004 * side, fr[0], zb), DARK)
			z = zb + 0.21
		_quad(body, Vector3(x, wy0, z if side > 0 else hz - 0.9), Vector3(x, wy1, z if side > 0 else hz - 0.9), Vector3(x, wy1, hz - 0.9 if side > 0 else z), Vector3(x, wy0, hz - 0.9 if side > 0 else z), COACH_CREAM)
		_quad(body, Vector3(x, wy0, -hz + 0.9 if side > 0 else -hz + 1.8), Vector3(x, wy1, -hz + 0.9 if side > 0 else -hz + 1.8), Vector3(x, wy1, -hz + 1.8 if side > 0 else -hz + 0.9), Vector3(x, wy0, -hz + 1.8 if side > 0 else -hz + 0.9), COACH_CREAM)
	# the door bays at both ends (0.9 m): recessed door, a small window, steps
	var doors: Array = []
	for end: float in [1.0, -1.0]:
		var za2 := (hz - 0.9) * end
		var zb2 := hz * end
		for side: float in [1.0, -1.0]:
			var x := (hw - 0.06) * side
			var z0 := minf(za2, zb2)
			var z1 := maxf(za2, zb2)
			_quad(body, Vector3(x, FLOOR_Y - 0.1, z0 if side > 0 else z1), Vector3(x, 3.08, z0 if side > 0 else z1), Vector3(x, 3.08, z1 if side > 0 else z0), Vector3(x, FLOOR_Y - 0.1, z1 if side > 0 else z0), COACH_GREEN)
			var gx2 := x + 0.005 * side
			_quad(glass, Vector3(gx2, 2.05, z0 + 0.2), Vector3(gx2, 2.6, z0 + 0.2), Vector3(gx2, 2.6, z1 - 0.2), Vector3(gx2, 2.05, z1 - 0.2), Color.WHITE)
			# two steps below the door
			for k in 2:
				_box(steel, Vector3((hw - 0.15 - k * 0.12) * side, FLOOR_Y - 0.35 - k * 0.3, (z0 + z1) * 0.5), Vector3(0.28, 0.05, 0.8), DARK)
			doors.append(Vector3(hw * side, FLOOR_Y, (z0 + z1) * 0.5))
		# end wall with its door, and the gangway bellows
		var ze := hz * end
		var ends := [[hw, FLOOR_Y - 0.12, COACH_GREEN], [hw, wy0, COACH_GREEN], [hw, wy0, COACH_CREAM], [hw, wy1 + 0.08, COACH_CREAM], [hw, wy1 + 0.1, COACH_GREEN], [hw - 0.02, 3.08, COACH_GREEN],
			[hw - 0.08, 3.3, ROOF_GREY], [hw - 0.3, 3.55, ROOF_GREY], [hw - 0.7, 3.7, ROOF_GREY], [0.0, 3.76, ROOF_GREY]]
		_cap(body, ends, ze, end)
		_box(steel, Vector3(0, 2.25, ze + 0.18 * end), Vector3(1.3, 2.3, 0.36), Color(0.08, 0.08, 0.08))
		# coupler and buffer beam
		_box(steel, Vector3(0, 0.78, ze + 0.25 * end), Vector3(2.4, 0.28, 0.1), DARK)
		_box(steel, Vector3(0, 0.78, ze + 0.45 * end), Vector3(0.26, 0.22, 0.45), Color(0.18, 0.18, 0.19))
	# underframe: the sill and equipment boxes between the bogies
	_box(steel, Vector3(0, FLOOR_Y - 0.2, 0), Vector3(hw * 2.0 - 0.1, 0.16, L - 0.2), DARK)
	for zc: float in [-3.2, 0.0, 3.2]:
		_box(steel, Vector3(0.35, FLOOR_Y - 0.6, zc), Vector3(1.1, 0.62, 2.1), Color(0.16, 0.17, 0.17))
	# roof vents
	for k in 6:
		var zv := -hz + 2.2 + k * (L - 4.4) / 5.0
		_box(steel, Vector3(0, 3.8, zv), Vector3(0.55, 0.12, 0.9), Color(0.55, 0.56, 0.55))
	# the interior: floor, ceiling, inner walls with the window openings, seats
	_quad(inside, Vector3(-hw + 0.06, FLOOR_Y, -hz + 0.2), Vector3(-hw + 0.06, FLOOR_Y, hz - 0.2), Vector3(hw - 0.06, FLOOR_Y, hz - 0.2), Vector3(hw - 0.06, FLOOR_Y, -hz + 0.2), Color(0.42, 0.36, 0.3))
	_quad(inside, Vector3(-hw + 0.06, 3.02, -hz + 0.2), Vector3(hw - 0.06, 3.02, -hz + 0.2), Vector3(hw - 0.06, 3.02, hz - 0.2), Vector3(-hw + 0.06, 3.02, hz - 0.2), INTERIOR)
	for side: float in [1.0, -1.0]:
		var xi := (hw - 0.06) * side
		for band: Array in [[FLOOR_Y, wy0], [wy1, 3.02]]:
			_quad(inside, Vector3(xi, band[0], hz - 0.2 if side > 0 else -hz + 0.2), Vector3(xi, band[1], hz - 0.2 if side > 0 else -hz + 0.2), Vector3(xi, band[1], -hz + 0.2 if side > 0 else hz - 0.2), Vector3(xi, band[0], -hz + 0.2 if side > 0 else hz - 0.2), INTERIOR)
	var seats: Array = []
	var rows := 11
	for r in rows:
		var zr := -hz + 1.9 + (float(r) + 0.5) * (L - 3.8) / rows
		for side: float in [1.0, -1.0]:
			for k in 2:
				var xs := (0.45 + k * 0.5) * side
				_box(inside, Vector3(xs, FLOOR_Y + 0.44, zr), Vector3(0.46, 0.07, 0.44), SEAT_WOOD)
				_box(inside, Vector3(xs, FLOOR_Y + 0.78, zr - 0.22), Vector3(0.46, 0.6, 0.05), SEAT_WOOD)
				seats.append(Vector3(xs, FLOOR_Y + 0.46, zr))
			_box(inside, Vector3(0.7 * side, FLOOR_Y + 0.21, zr), Vector3(0.95, 0.42, 0.06), Color(0.25, 0.22, 0.2))
	var lamps := SurfaceTool.new()
	lamps.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 5:
		_box(lamps, Vector3(0, 3.0, -hz + 2.5 + k * (L - 5.0) / 4.0), Vector3(0.25, 0.04, 1.1), Color.WHITE)
	var out := {"body": body.commit(), "glass": glass.commit(), "steel": steel.commit(), "inside": inside.commit(), "lamps": lamps.commit(), "seats": seats, "doors": doors}
	_cache.coach = out
	return out


# The sides of a profile band from z0 to z1 (both sides, no caps).
static func _side_strips(st: SurfaceTool, half: Array, z0: float, z1: float) -> void:
	for side: float in [1.0, -1.0]:
		for i in half.size() - 1:
			var a: Array = half[i]
			var b: Array = half[i + 1]
			var ax := float(a[0]) * side
			var bx := float(b[0]) * side
			var col: Color = b[2]
			if side > 0:
				_quad(st, Vector3(ax, a[1], z1), Vector3(bx, b[1], z1), Vector3(bx, b[1], z0), Vector3(ax, a[1], z0), col)
			else:
				_quad(st, Vector3(ax, a[1], z0), Vector3(bx, b[1], z0), Vector3(bx, b[1], z1), Vector3(ax, a[1], z1), col)


# An end wall: the full profile as a cap at z, facing `dir` (+1 / -1).
static func _cap(st: SurfaceTool, half: Array, z: float, dir: float) -> void:
	var poly := PackedVector2Array()
	var cols: Array = []
	for i in range(half.size() - 1, -1, -1):
		poly.append(Vector2(-float(half[i][0]), float(half[i][1])))
		cols.append(half[i][2])
	for q: Array in half:
		if float(q[0]) == 0.0:
			continue
		poly.append(Vector2(float(q[0]), float(q[1])))
		cols.append(q[2])
	var idx := Geometry2D.triangulate_polygon(poly)
	for k in range(0, idx.size(), 3):
		var a := Vector3(poly[idx[k]].x, poly[idx[k]].y, z)
		var b := Vector3(poly[idx[k + 1]].x, poly[idx[k + 1]].y, z)
		var c := Vector3(poly[idx[k + 2]].x, poly[idx[k + 2]].y, z)
		_tri3(st, a, b, c, cols[idx[k]])


# ------------------------------------------------------------ the locomotive

# {body, glass, steel, lamps: ArrayMesh, heads: [Vector3 front lamp, rear lamp]}
static func loco() -> Dictionary:
	if _cache.has("loco"):
		return _cache.loco
	var body := SurfaceTool.new()
	body.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glass := SurfaceTool.new()
	glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steel := SurfaceTool.new()
	steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lamps := SurfaceTool.new()
	lamps.begin(Mesh.PRIMITIVE_TRIANGLES)
	var L := LOCO_LEN
	var hz := L * 0.5
	var deck := 1.3 # walkway deck height
	# the frame / walkway deck, full width, with a white stripe on its face
	var frame := [[1.37, deck - 0.34, LOCO_BLUE], [1.38, deck - 0.12, LOCO_BLUE], [1.38, deck - 0.1, LOCO_WHITE], [1.38, deck, LOCO_WHITE]]
	_extrude(body, frame, -hz, hz)
	# hoods: narrower than the deck (walkways either side), rounded tops;
	# cab: full width, taller, with windows all round
	var hood_hw := 1.02
	var hood := [[hood_hw, deck, LOCO_BLUE], [hood_hw, deck + 1.3, LOCO_BLUE], [hood_hw, deck + 1.36, LOCO_WHITE], [hood_hw, deck + 1.5, LOCO_WHITE], [hood_hw - 0.06, deck + 1.72, LOCO_BLUE], [hood_hw - 0.3, deck + 1.9, LOCO_BLUE], [0.0, deck + 1.96, LOCO_BLUE]]
	var cab_z0 := hz - 5.2
	var cab_z1 := hz - 2.4
	_extrude(body, hood, -hz + 0.6, cab_z0) # long hood (the engine)
	var short := [[hood_hw, deck, LOCO_BLUE], [hood_hw, deck + 0.9, LOCO_BLUE], [hood_hw - 0.1, deck + 1.1, LOCO_YELLOW], [0.0, deck + 1.16, LOCO_YELLOW]]
	_extrude(body, short, cab_z1, hz - 0.5) # short front hood, yellow nose
	var cab_hw := 1.36
	var cab := [[cab_hw, deck, LOCO_BLUE], [cab_hw, deck + 1.05, LOCO_BLUE], [cab_hw, deck + 1.1, LOCO_WHITE], [cab_hw, deck + 1.2, LOCO_WHITE], [cab_hw, deck + 2.15, LOCO_WHITE], [cab_hw - 0.12, deck + 2.38, LOCO_BLUE], [cab_hw - 0.5, deck + 2.5, LOCO_BLUE], [0.0, deck + 2.54, LOCO_BLUE]]
	_extrude(body, cab, cab_z0, cab_z1)
	# cab windows: front and back pairs, side windows
	for zz: float in [cab_z1 + 0.005, cab_z0 - 0.005]:
		for sx: float in [-0.62, 0.62]:
			var c := Vector3(sx, deck + 1.72, zz)
			_quad(glass, c + Vector3(-0.45, -0.38, 0), c + Vector3(-0.45, 0.38, 0), c + Vector3(0.45, 0.38, 0), c + Vector3(0.45, -0.38, 0), Color.WHITE)
	for side: float in [1.0, -1.0]:
		var x := cab_hw * side + 0.005 * side
		for zc: float in [cab_z0 + 0.75, cab_z1 - 0.75]:
			_quad(glass, Vector3(x, deck + 1.35, zc - 0.5), Vector3(x, deck + 2.08, zc - 0.5), Vector3(x, deck + 2.08, zc + 0.5), Vector3(x, deck + 1.35, zc + 0.5), Color.WHITE)
		# hood grilles and access doors along the long hood
		for k in 6:
			var zg := -hz + 1.2 + k * 1.2
			_quad(steel, Vector3((hood_hw + 0.004) * side, deck + 0.35, zg), Vector3((hood_hw + 0.004) * side, deck + 1.1, zg), Vector3((hood_hw + 0.004) * side, deck + 1.1, zg + 0.9), Vector3((hood_hw + 0.004) * side, deck + 0.35, zg + 0.9), Color(0.07, 0.09, 0.14))
		# handrails along the walkway (stanchions and a rail)
		var xr := 1.3 * side
		var zr := -hz + 0.6
		while zr < hz - 0.4:
			if zr < cab_z0 - 0.1 or zr > cab_z1 + 0.1:
				_cyl(steel, Vector3(xr, deck + 0.55, zr), Vector3.UP, 0.02, 1.1, LOCO_YELLOW, 6, false)
			zr += 1.4
		_cyl(steel, Vector3(xr, deck + 1.1, (-hz + 0.6 + cab_z0) * 0.5), Vector3.FORWARD, 0.022, cab_z0 - (-hz + 0.6), LOCO_YELLOW, 6, false)
		_cyl(steel, Vector3(xr, deck + 1.1, (cab_z1 + hz - 0.4) * 0.5), Vector3.FORWARD, 0.022, hz - 0.4 - cab_z1, LOCO_YELLOW, 6, false)
	# end rails, steps, buffer beams with couplers, headlamps, horns, stack
	for end: float in [1.0, -1.0]:
		var ze := hz * end
		_box(body, Vector3(0, deck - 0.5, ze - 0.1 * end), Vector3(2.7, 0.42, 0.2), LOCO_YELLOW)
		for k in 5: # red/yellow chevrons on the buffer beam
			_box(body, Vector3(-1.1 + k * 0.55, deck - 0.5, ze + 0.001 * end), Vector3(0.22, 0.36, 0.02), Color(0.75, 0.12, 0.1))
		_box(steel, Vector3(0, deck - 0.55, ze + 0.28 * end), Vector3(0.28, 0.24, 0.5), Color(0.18, 0.18, 0.19))
		_cyl(steel, Vector3(0, deck + 0.8, ze - 0.45 * end), Vector3.RIGHT, 0.02, 2.5, LOCO_YELLOW, 6, false)
		for sx: float in [-1.15, 1.15]:
			_box(steel, Vector3(sx, deck - 0.75, ze - 0.2 * end), Vector3(0.5, 0.05, 0.3), DARK)
	# headlamps: on the short hood's nose and the long hood's end, and on the cab roof
	var heads := [Vector3(0, deck + 1.0, hz - 0.49), Vector3(0, deck + 1.8, -hz + 0.59)]
	for hp: Vector3 in heads:
		_cyl(lamps, hp, Vector3.FORWARD, 0.14, 0.06, Color.WHITE, 12)
		_cyl(steel, hp - Vector3(0, 0, 0.06 * signf(hp.z)), Vector3.FORWARD, 0.18, 0.12, DARK, 12)
	for sx: float in [-0.25, 0.25]:
		_cyl(steel, Vector3(sx, deck + 2.62, cab_z1 - 0.6), Vector3.FORWARD, 0.06, 0.55, Color(0.7, 0.7, 0.72), 8)
	_cyl(steel, Vector3(0, deck + 2.05, -hz + 3.8), Vector3.UP, 0.18, 0.35, DARK, 10)
	# fuel tank between the bogies, air reservoirs
	_box(steel, Vector3(0, deck - 0.75, -0.6), Vector3(2.0, 0.8, 3.2), Color(0.14, 0.15, 0.16))
	for sx: float in [-0.95, 0.95]:
		_cyl(steel, Vector3(sx, deck - 0.55, 2.0), Vector3.FORWARD, 0.2, 1.8, Color(0.2, 0.2, 0.21), 10)
	var out := {"body": body.commit(), "glass": glass.commit(), "steel": steel.commit(), "lamps": lamps.commit(), "heads": heads}
	_cache.loco = out
	return out


# ------------------------------------------------------------ bogies

# {frame: ArrayMesh (the bogie frame, springs, axle boxes), wheelset: ArrayMesh
# (two flanged wheels on an axle, spinning about local x), axles: [z, z]}
static func bogie(loco_bogie := false) -> Dictionary:
	var key := "bogie_loco" if loco_bogie else "bogie"
	if _cache.has(key):
		return _cache[key]
	var fr := SurfaceTool.new()
	fr.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wb := 2.2 if loco_bogie else 2.0 # axle spacing
	var sy := WHEEL_R # axle height
	for side: float in [1.0, -1.0]:
		var x := (GAUGE * 0.5 + 0.28) * side
		_box(fr, Vector3(x, sy + 0.12, 0), Vector3(0.14, 0.3, wb + 0.9), DARK) # side frame
		for zc: float in [-wb * 0.5, wb * 0.5]:
			_box(fr, Vector3(x, sy, zc), Vector3(0.22, 0.26, 0.34), Color(0.2, 0.2, 0.2)) # axle box
			for k in 3: # the coil springs above the axle box
				_cyl(fr, Vector3(x, sy + 0.24 + k * 0.05, zc), Vector3.UP, 0.08, 0.03, Color(0.28, 0.28, 0.27), 8, false)
	_box(fr, Vector3(0, sy + 0.2, 0), Vector3(GAUGE + 0.5, 0.22, 0.4), DARK) # bolster
	var ws := SurfaceTool.new()
	ws.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side: float in [1.0, -1.0]:
		var x := GAUGE * 0.5 * side
		_cyl(ws, Vector3(x + 0.03 * side, 0, 0), Vector3.RIGHT, WHEEL_R, 0.1, Color(0.26, 0.24, 0.22), 18) # the tread
		_cyl(ws, Vector3(x - 0.035 * side, 0, 0), Vector3.RIGHT, WHEEL_R + 0.035, 0.03, Color(0.3, 0.28, 0.25), 18) # flange (inside)
		for k in 6: # spokes / web marks so the spin shows
			var a := TAU * k / 6.0
			_box(ws, Vector3(x + 0.085 * side, sin(a) * 0.22, cos(a) * 0.22), Vector3(0.02, 0.08, 0.08), Color(0.55, 0.5, 0.4))
	_cyl(ws, Vector3.ZERO, Vector3.RIGHT, 0.075, GAUGE + 0.1, Color(0.3, 0.3, 0.3), 10) # axle
	var out := {"frame": fr.commit(), "wheelset": ws.commit(), "axles": [-wb * 0.5, wb * 0.5]}
	_cache[key] = out
	return out

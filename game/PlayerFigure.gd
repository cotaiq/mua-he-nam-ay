extends RefCounted
# The player boy, built in code: a clean toy-figure pupil (1991 uniform) made of
# smooth lofted shapes, skinned to the child skeleton of boy_ai.glb so every UAL
# clip plays on it. No picture is projected anywhere: the face is geometry
# (eyes, thick brows, a cheeky grin), colours are flat vertex colours.
#
#   var mi := PlayerFigure.build(skeleton)   # adds a MeshInstance3D under it
#
# Shapes are written in bind space from the bones' global rests (+Z is the
# front, the skeleton stands in a T-pose with the arms along X).

const SKIN := Color(0.74, 0.57, 0.46) # the game's grade adds saturation
const SKIN_DARK := Color(0.66, 0.49, 0.39)
const HAIR := Color(0.055, 0.045, 0.04)
const SHIRT := Color(0.95, 0.95, 0.93)
const SHIRT_SHADE := Color(0.86, 0.87, 0.88)
const SHORTS := Color(0.11, 0.14, 0.30)
const SCARF := Color(0.86, 0.10, 0.09)
const SANDAL := Color(0.09, 0.10, 0.16)
const EYE_WHITE := Color(0.97, 0.97, 0.95)
const IRIS := Color(0.2, 0.11, 0.06)
const MOUTH := Color(0.35, 0.09, 0.08)
const TEETH := Color(0.98, 0.97, 0.94)

var sk: Skeleton3D
var k := 1.0 # skeleton units per metre
var verts := PackedVector3Array()
var norms := PackedVector3Array()
var cols := PackedColorArray()
var bones := PackedInt32Array()
var wts := PackedFloat32Array()
var idx := PackedInt32Array()


static func build(skeleton: Skeleton3D) -> MeshInstance3D:
	var f = load("res://game/PlayerFigure.gd").new()
	return f._build(skeleton)


func J(name: String) -> Vector3:
	var b := sk.find_bone(name)
	return sk.get_bone_global_rest(b).origin if b >= 0 else Vector3.ZERO


func B(name: String) -> int:
	return sk.find_bone(name)


func m(v: float) -> float:
	return v * k


# ------------------------------------------------------------------ core
# A grid of rows (each a ring of points, closed around) -> triangles; normals
# from the grid's own neighbours (the pole rows fall back to `centre`).
func _grid(rows: Array, col_of: Callable, w_of: Callable, centre: Vector3, closed_u := true, flip := false) -> void:
	var nr := rows.size()
	var nu: int = rows[0].size()
	var base := verts.size()
	for r in nr:
		for u in nu:
			var p: Vector3 = rows[r][u]
			var pu: Vector3 = rows[r][(u + 1) % nu] if closed_u or u < nu - 1 else rows[r][u]
			var pm: Vector3 = rows[r][(u - 1 + nu) % nu] if closed_u or u > 0 else rows[r][u]
			var pr: Vector3 = rows[mini(r + 1, nr - 1)][u]
			var pl: Vector3 = rows[maxi(r - 1, 0)][u]
			var n := (pu - pm).cross(pr - pl)
			if flip:
				n = -n
			if n.length() < 1e-9:
				n = p - centre
			n = n.normalized()
			if n.dot(p - centre) < 0.0 and not flip:
				n = -n
			verts.append(p)
			norms.append(n)
			cols.append(col_of.call(p, r, u))
			var bw: Array = w_of.call(p)
			for i in 4:
				bones.append(bw[0][i])
				wts.append(bw[1][i])
	var ucount := nu if closed_u else nu - 1
	for r in nr - 1:
		for u in ucount:
			var a := base + r * nu + u
			var b := base + r * nu + (u + 1) % nu
			var c := base + (r + 1) * nu + u
			var d := base + (r + 1) * nu + (u + 1) % nu
			if _keep_tri(verts[a], verts[b], verts[c]):
				_quad(a, b, c, d)


var _cut: Callable = Callable()


# two triangles, wound so they face along the vertex normals (front faces only render)
func _quad(a: int, b: int, c: int, d: int) -> void:
	var fn := (verts[c] - verts[a]).cross(verts[b] - verts[a])
	if fn.length_squared() < 1e-18:
		fn = (verts[c] - verts[b]).cross(verts[d] - verts[b])
	var vn := norms[a] + norms[b] + norms[c] + norms[d]
	# Godot's front faces are clockwise seen from outside
	if fn.dot(vn) <= 0.0:
		idx.append_array([a, c, b, b, c, d])
	else:
		idx.append_array([a, b, c, b, d, c])


func _keep_tri(a: Vector3, b: Vector3, c: Vector3) -> bool:
	if not _cut.is_valid():
		return true
	return bool(_cut.call(a)) or bool(_cut.call(b)) or bool(_cut.call(c))


func _solid(c: Color) -> Callable:
	return func(_p, _r, _u): return c


# one bone, rigid
func _rigid(bone: String) -> Callable:
	var b := B(bone)
	return func(_p): return [[b, 0, 0, 0], [1.0, 0.0, 0.0, 0.0]]


# smooth weights from the distance to bone segments [[bone, from, to], ...]
func _segs(segs: Array, power := 4.0) -> Callable:
	var list := []
	for s in segs:
		list.append([B(s[0]), s[1], s[2]])
	return func(p: Vector3):
		var ws := []
		for s in list:
			var a: Vector3 = s[1]
			var b: Vector3 = s[2]
			var ab := b - a
			var t := 0.0 if ab.length_squared() < 1e-12 else clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
			var d := p.distance_to(a + ab * t)
			ws.append([s[0], 1.0 / pow(d + m(0.012), power)])
		ws.sort_custom(func(x, y): return x[1] > y[1])
		var bi := [0, 0, 0, 0]
		var bw := [0.0, 0.0, 0.0, 0.0]
		var tot := 0.0
		for i in mini(3, ws.size()):
			tot += ws[i][1]
		for i in mini(3, ws.size()):
			bi[i] = ws[i][0]
			bw[i] = ws[i][1] / tot
		return [bi, bw]


# ------------------------------------------------------------------ shapes
# ellipsoid with a local basis; `e` > 2 makes it boxier (superellipsoid)
func ellipsoid(c: Vector3, r: Vector3, basis: Basis, col, w: Callable, seg := 24, rings := 16, e := 2.0) -> void:
	var rows := []
	for i in rings + 1:
		var th := PI * float(i) / rings # 0 top .. PI bottom
		var row := []
		for j in seg:
			var ph := TAU * float(j) / seg
			var st := _sp(sin(th), e)
			var p := Vector3(st * _sp(cos(ph), e) * r.x, _sp(cos(th), e) * r.y, st * _sp(sin(ph), e) * r.z)
			row.append(c + basis * p)
		rows.append(row)
	_grid(rows, col if col is Callable else _solid(col), w, c)


func _sp(v: float, e: float) -> float:
	return signf(v) * pow(absf(v), 2.0 / e)


# a lofted tube along a polyline with radii, capped by half-spheres when `caps`
func tube(path: Array, radii: Array, col, w: Callable, seg := 18, caps := true, squash := Vector2.ONE) -> void:
	var rows := []
	var n := path.size()
	var ups := []
	for i in n:
		var t: Vector3 = (path[mini(i + 1, n - 1)] - path[maxi(i - 1, 0)]).normalized()
		var ref := Vector3.UP if absf(t.dot(Vector3.UP)) < 0.9 else Vector3.FORWARD
		var a := t.cross(ref).normalized()
		var b := t.cross(a).normalized()
		ups.append([t, a, b])
	var cap_rows := 5 if caps else 0
	# start cap
	for ci in cap_rows:
		var ang := PI * 0.5 * float(ci) / cap_rows
		var rr: float = radii[0] * sin(ang)
		var off: float = -radii[0] * cos(ang)
		rows.append(_ring(path[0] + ups[0][0] * off, ups[0][1], ups[0][2], rr, seg, squash))
	for i in n:
		rows.append(_ring(path[i], ups[i][1], ups[i][2], radii[i], seg, squash))
	for ci in range(cap_rows - 1, -1, -1):
		var ang := PI * 0.5 * float(ci) / cap_rows
		var rr: float = radii[n - 1] * sin(ang)
		var off: float = radii[n - 1] * cos(ang)
		rows.append(_ring(path[n - 1] + ups[n - 1][0] * off, ups[n - 1][1], ups[n - 1][2], rr, seg, squash))
	var mid: Vector3 = (path[0] + path[n - 1]) * 0.5
	_grid_tube(rows, col if col is Callable else _solid(col), w, path)


func _ring(c: Vector3, a: Vector3, b: Vector3, r: float, seg: int, squash: Vector2) -> Array:
	var row := []
	for j in seg:
		var ph := TAU * float(j) / seg
		row.append(c + (a * cos(ph) * squash.x + b * sin(ph) * squash.y) * r)
	return row


# tube rows: the normal faces away from the nearest path point
func _grid_tube(rows: Array, col_of: Callable, w_of: Callable, path: Array) -> void:
	var base := verts.size()
	var nu: int = rows[0].size()
	var nr := rows.size()
	for r in nr:
		for u in nu:
			var p: Vector3 = rows[r][u]
			var pu: Vector3 = rows[r][(u + 1) % nu]
			var pm: Vector3 = rows[r][(u - 1 + nu) % nu]
			var pr: Vector3 = rows[mini(r + 1, nr - 1)][u]
			var pl: Vector3 = rows[maxi(r - 1, 0)][u]
			var n := (pu - pm).cross(pr - pl)
			var near := _nearest(path, p)
			if n.length() < 1e-9:
				n = p - near
			if n.dot(p - near) < 0.0:
				n = -n
			if n.length() < 1e-9:
				n = (path[path.size() - 1] - path[0]) * (1.0 if r > nr / 2 else -1.0)
			verts.append(p)
			norms.append(n.normalized())
			cols.append(col_of.call(p, r, u))
			var bw: Array = w_of.call(p)
			for i in 4:
				bones.append(bw[0][i])
				wts.append(bw[1][i])
	for r in nr - 1:
		for u in nu:
			var a := base + r * nu + u
			var b := base + r * nu + (u + 1) % nu
			var c := base + (r + 1) * nu + u
			var d := base + (r + 1) * nu + (u + 1) % nu
			if _keep_tri(verts[a], verts[b], verts[c]):
				_quad(a, b, c, d)


func _nearest(path: Array, p: Vector3) -> Vector3:
	var best: Vector3 = path[0]
	var bd := INF
	for i in path.size() - 1:
		var a: Vector3 = path[i]
		var ab: Vector3 = path[i + 1] - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-12), 0.0, 1.0)
		var q := a + ab * t
		var d := p.distance_squared_to(q)
		if d < bd:
			bd = d
			best = q
	return best


# a cone (hair spike): base disc on `base` facing `dir`
func cone(base: Vector3, tip: Vector3, r: float, col, w: Callable, seg := 10, flat := 1.0) -> void:
	var path := []
	var radii := []
	for i in 7:
		var t := float(i) / 6.0
		path.append(base.lerp(tip, t))
		radii.append(r * pow(1.0 - t, 1.1) + m(0.0015))
	tube(path, radii, col, w, seg, true, Vector2(1.0, flat))


# the hair: an ellipsoid shell from the crown down to a smooth hairline
# (forehead high in front, just above the ears at the sides, the nape behind)
func hair_line(zn: float) -> float:
	if zn > 0.0:
		return lerpf(m(-0.012), m(0.062), pow(zn, 0.9))
	return lerpf(m(-0.012), m(-0.10), pow(-zn, 1.3))


func hair_cap(c: Vector3, r: Vector3, w: Callable, seg := 48, rings := 22) -> void:
	var rows := []
	for i in rings + 1:
		rows.append([])
	for j in seg:
		var ph := TAU * float(j) / seg
		# the polar angle where the shell meets the hairline at this azimuth
		var lo := 0.0
		var hi := PI
		for _it in 30:
			var th := (lo + hi) * 0.5
			var y := cos(th) * r.y
			var zn := sin(ph) * sin(th)
			if y > hair_line(zn):
				lo = th
			else:
				hi = th
		for i in rings + 1:
			var th := lo * float(i) / rings
			rows[i].append(c + Vector3(sin(th) * cos(ph) * r.x, cos(th) * r.y, sin(th) * sin(ph) * r.z))
	_grid(rows, _solid(HAIR), w, c)


# a point on the head ellipsoid seen from the front at local (x, y)
func head_surface(hc: Vector3, hr: Vector3, x: float, y: float, lift := 0.0) -> Array:
	var nx := x / hr.x
	var ny := y / hr.y
	var nz := sqrt(maxf(1.0 - nx * nx - ny * ny, 0.02))
	var p := hc + Vector3(x, y, nz * hr.z)
	var n := Vector3(nx / hr.x, ny / hr.y, nz / hr.z).normalized()
	return [p + n * lift, n]


func _facing(n: Vector3, roll := 0.0) -> Basis:
	var z := n.normalized()
	var x := Vector3.UP.cross(z).normalized()
	var y := z.cross(x)
	return Basis(x, y, z) * Basis(Vector3.BACK, roll)


# ------------------------------------------------------------------ build
func _build(skeleton: Skeleton3D) -> MeshInstance3D:
	sk = skeleton
	k = J("Head").y / 0.92
	var head := J("Head")
	var neck := J("neck_01")
	var s3 := J("spine_03")
	var s2 := J("spine_02")
	var s1 := J("spine_01")
	var pel := J("pelvis")
	var hc := head + Vector3(0, m(0.125), m(0.012))
	var hr := Vector3(m(0.13), m(0.14), m(0.124))
	var rig_head := _rigid("Head")

	# -- head, ears, nose
	ellipsoid(hc, hr, Basis(), SKIN, rig_head, 40, 28)
	for sx: float in [-1.0, 1.0]:
		var ec := hc + Vector3(sx * m(0.125), m(-0.014), m(-0.006))
		ellipsoid(ec, Vector3(m(0.016), m(0.03), m(0.022)), Basis(Vector3.UP, sx * 0.35), SKIN_DARK.lerp(SKIN, 0.6), rig_head, 14, 10)
	var nose: Array = head_surface(hc, hr, 0.0, m(-0.03))
	ellipsoid(nose[0] + nose[1] * m(0.0), Vector3(m(0.0095), m(0.008), m(0.008)), _facing(nose[1]), SKIN, rig_head, 14, 10)

	# -- eyes: white, iris, highlight; thick straight brows; a wide grin
	for sx: float in [-1.0, 1.0]:
		var e: Array = head_surface(hc, hr, sx * m(0.043), m(0.006))
		var bz := _facing(e[1])
		ellipsoid(e[0] + e[1] * m(-0.002), Vector3(m(0.024), m(0.028), m(0.006)), bz, EYE_WHITE, rig_head, 20, 12)
		var ir: Array = head_surface(hc, hr, sx * m(0.040), m(0.004))
		ellipsoid(ir[0] + ir[1] * m(0.0035), Vector3(m(0.016), m(0.019), m(0.004)), _facing(ir[1]), IRIS, rig_head, 18, 10)
		var hl: Array = head_surface(hc, hr, sx * m(0.040) + m(0.005), m(0.011))
		ellipsoid(hl[0] + hl[1] * m(0.0065), Vector3(m(0.0035), m(0.0035), m(0.0015)), _facing(hl[1]), EYE_WHITE, rig_head, 10, 6)
		# upper lid line
		var lid := []
		var lr := []
		for i in 7:
			var t := float(i) / 6.0
			var lx := sx * m(0.043) + (t - 0.5) * m(0.052)
			var ly := m(0.006) + m(0.026) * sin(PI * t) * 0.96 + m(0.0015)
			var q: Array = head_surface(hc, hr, lx, ly, m(0.003))
			lid.append(q[0])
			lr.append(m(0.0028))
		tube(lid, lr, HAIR, rig_head, 8)
		# brow: thick, straight, a little lower toward the nose (a determined look)
		var brow := []
		var br := []
		for i in 6:
			var t := float(i) / 5.0
			var bx := sx * (m(0.020) + t * m(0.046))
			var by := m(0.046) + t * m(0.005)
			var q: Array = head_surface(hc, hr, bx, by, m(0.003))
			brow.append(q[0])
			br.append(m(0.008) * (1.0 - 0.2 * t))
		tube(brow, br, HAIR, rig_head, 10, true, Vector2(0.45, 1.0))
	# grin: a dark open half-moon with a strip of teeth along its top
	var mouth_rows := []
	for i in 9:
		var t := float(i) / 8.0
		var row := []
		for j in 13:
			var u := float(j) / 12.0
			var mx := (0.5 - u) * m(0.06)
			var curve := m(0.006) * pow(2.0 * (u - 0.5), 2.0) # corners turn up
			var depth := m(0.018) * sqrt(maxf(1.0 - pow(2.0 * (u - 0.5), 2.0), 0.0))
			var my := m(-0.066) + curve - depth * t
			var q: Array = head_surface(hc, hr, mx, my, m(0.0012))
			row.append(q[0])
		mouth_rows.append(row)
	_cut = Callable()
	_grid(mouth_rows, func(_p, r, _u): return TEETH if r <= 2 else MOUTH, rig_head, hc - Vector3(0, 0, m(0.3)), false)

	# -- hair: a cap over the skull cut along a hairline, plus spikes
	var cap_c := hc + Vector3(0, m(0.014), m(-0.006))
	var cap_r := hr + Vector3(m(0.012), m(0.014), m(0.014))
	hair_cap(cap_c, cap_r, rig_head)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1991
	# crown tufts: chunky, swept back, lying close to the head
	for i in 22:
		var az := TAU * float(i) / 22.0 + rng.randf_range(-0.12, 0.12)
		var el := rng.randf_range(0.35, 1.25)
		var dirv := Vector3(cos(el) * sin(az), sin(el), cos(el) * cos(az))
		var bp := cap_c + Vector3(dirv.x * cap_r.x, dirv.y * cap_r.y, dirv.z * cap_r.z) * 0.9
		var out := (dirv * 0.55 + Vector3(0, 0.35, -0.75)).normalized()
		var tip := bp + out * m(rng.randf_range(0.03, 0.05))
		cone(bp, tip, m(rng.randf_range(0.03, 0.04)), HAIR, rig_head, 10, 0.5)
	# fringe: short spikes over the forehead, pointing down and forward
	for i in 7:
		var t := (float(i) / 6.0 - 0.5)
		var bx := t * m(0.17)
		var top: Array = head_surface(cap_c, cap_r, bx * 0.9, m(0.095), 0.0)
		var tip := hc + Vector3(bx * 1.1 + rng.randf_range(-0.004, 0.004) * k, m(0.078) - absf(t) * m(0.012), 0.0)
		var tz: Array = head_surface(hc, hr, tip.x - hc.x, tip.y - hc.y, m(0.006))
		cone(top[0], tz[0], m(0.03), HAIR, rig_head, 10, 0.5)

	# -- neck
	var neck_w := _segs([["neck_01", neck, head], ["Head", head, hc], ["spine_03", s3, neck]])
	tube([neck + Vector3(0, m(-0.03), 0), head + Vector3(0, m(0.05), 0)], [m(0.04), m(0.037)], SKIN, neck_w, 18, false)

	# -- shirt: a lofted rounded-box torso, waist .. shoulders
	var torso_w := _segs([["pelvis", pel, s1], ["spine_01", s1, s2], ["spine_02", s2, s3], ["spine_03", s3, neck],
		["clavicle_l", J("clavicle_l"), J("upperarm_l")], ["clavicle_r", J("clavicle_r"), J("upperarm_r")]], 3.0)
	var top_y := J("upperarm_l").y
	var prof := [[pel.y + m(0.07), 0.116, 0.082], [pel.y + m(0.15), 0.114, 0.083], [pel.y + m(0.27), 0.124, 0.088],
		[top_y - m(0.07), 0.13, 0.09], [top_y - m(0.025), 0.126, 0.084], [top_y + m(0.008), 0.106, 0.072],
		[top_y + m(0.03), 0.07, 0.05], [top_y + m(0.038), 0.04, 0.035]]
	var rows := []
	for pr in prof:
		var row := []
		for j in 32:
			var ph := TAU * float(j) / 32
			row.append(Vector3(_sp(cos(ph), 2.5) * m(pr[1]), pr[0], _sp(sin(ph), 2.5) * m(pr[2]) + m(0.004)))
		rows.append(row)
	var shirt_col := func(p: Vector3, _r, _u):
		# a soft fold shade at the sides
		return SHIRT.lerp(SHIRT_SHADE, clampf(absf(p.x) / m(0.12) - 0.75, 0.0, 1.0) * 0.8)
	_grid(rows, shirt_col, torso_w, Vector3(0, (pel.y + top_y) * 0.5, 0))
	# collar flaps
	for sx: float in [-1.0, 1.0]:
		var cc := Vector3(sx * m(0.034), top_y + m(0.006), m(0.07))
		ellipsoid(cc, Vector3(m(0.032), m(0.018), m(0.005)), Basis(Vector3.BACK, sx * 0.55) * Basis(Vector3.RIGHT, -0.5), SHIRT, torso_w, 14, 8)
	# pocket on the left chest
	ellipsoid(Vector3(m(0.055), top_y - m(0.08), m(0.086)), Vector3(m(0.026), m(0.028), m(0.004)), Basis(), SHIRT_SHADE, torso_w, 12, 8, 6.0)

	# -- red scarf: band round the neck, knot, two tails
	var sc_w := torso_w
	var band := []
	var band_r := []
	for i in 21:
		var a := TAU * float(i) / 20.0
		band.append(Vector3(sin(a) * m(0.062), top_y + m(0.022) - cos(a) * m(0.012), cos(a) * m(0.06) + m(0.004)))
		band_r.append(m(0.011))
	tube(band, band_r, SCARF, sc_w, 10, false)
	var knot := Vector3(0, top_y + m(0.0), m(0.082))
	ellipsoid(knot, Vector3(m(0.02), m(0.017), m(0.013)), Basis(), SCARF, sc_w, 14, 10)
	for sx: float in [-1.0, 1.0]:
		var tail := [knot, knot + Vector3(sx * m(0.014), m(-0.05), m(0.008)), knot + Vector3(sx * m(0.026), m(-0.11), m(0.008))]
		tube(tail, [m(0.02), m(0.017), m(0.005)], SCARF, sc_w, 10, true, Vector2(1.0, 0.3))

	# -- arms: sleeves, skin, mitten hands with a thumb
	for side: String in ["l", "r"]:
		var sx := 1.0 if side == "l" else -1.0
		var ua := J("upperarm_" + side)
		var la := J("lowerarm_" + side)
		var hd := J("hand_" + side)
		var arm_w := _segs([["upperarm_" + side, ua, la], ["lowerarm_" + side, la, hd], ["hand_" + side, hd, hd + Vector3(sx * m(0.07), 0, 0)],
			["spine_03", s3, Vector3(0, top_y, 0)], ["clavicle_" + side, J("clavicle_" + side), ua]])
		var sleeve_end := ua.lerp(la, 0.55)
		tube([ua + Vector3(sx * m(-0.035), 0, 0), ua, sleeve_end], [m(0.056), m(0.054), m(0.05)], SHIRT, arm_w, 20, false)
		# sleeve hem (a slightly thicker ring)
		tube([sleeve_end - Vector3(sx * m(0.006), 0, 0), sleeve_end + Vector3(sx * m(0.002), 0, 0)], [m(0.052), m(0.052)], SHIRT_SHADE, arm_w, 20, false)
		tube([ua.lerp(la, 0.3), ua.lerp(la, 0.75), la, la.lerp(hd, 0.5), hd], [m(0.037), m(0.035), m(0.032), m(0.031), m(0.026)], SKIN, arm_w, 16, true)
		var hand_w := _segs([["hand_" + side, hd, hd + Vector3(sx * m(0.07), 0, 0)], ["lowerarm_" + side, la, hd]])
		ellipsoid(hd + Vector3(sx * m(0.042), m(-0.002), m(0.002)), Vector3(m(0.045), m(0.02), m(0.034)), Basis(), SKIN, hand_w, 18, 12, 2.4)
		tube([hd + Vector3(sx * m(0.016), 0, m(0.022)), hd + Vector3(sx * m(0.036), m(-0.004), m(0.044))], [m(0.011), m(0.009)], SKIN, hand_w, 10)

	# -- shorts: hips and two wide legs with a turned-up cuff
	var hip_w := _segs([["pelvis", pel, s1], ["spine_01", s1, s2], ["thigh_l", J("thigh_l"), J("calf_l")], ["thigh_r", J("thigh_r"), J("calf_r")]], 3.0)
	var hrows := []
	for pr in [[pel.y + m(0.10), 0.12, 0.085], [pel.y + m(0.06), 0.122, 0.086], [pel.y + m(0.0), 0.122, 0.082], [pel.y - m(0.04), 0.115, 0.076], [pel.y - m(0.07), 0.07, 0.056]]:
		var row := []
		for j in 32:
			var ph := TAU * float(j) / 32
			row.append(Vector3(_sp(cos(ph), 3.0) * m(pr[1]), pr[0], _sp(sin(ph), 3.0) * m(pr[2]) + m(0.004)))
		hrows.append(row)
	_grid(hrows, _solid(SHORTS), hip_w, Vector3(0, pel.y, 0))
	# belt line
	var belt := _loop(pel.y + m(0.095), 0.12, 0.085)
	var belt_r := []
	for i in belt.size():
		belt_r.append(m(0.006))
	tube(belt, belt_r, SHORTS.darkened(0.25), hip_w, 6, false)
	for side: String in ["l", "r"]:
		var th := J("thigh_" + side)
		var ca := J("calf_" + side)
		var leg_w := _segs([["thigh_" + side, th, ca], ["pelvis", pel, s1], ["calf_" + side, ca, J("foot_" + side)]], 3.0)
		var top := Vector3(th.x * 0.95, pel.y + m(0.0), th.z + m(0.004))
		var hem := th.lerp(ca, 0.8)
		tube([top, th.lerp(ca, 0.3), hem], [m(0.064), m(0.06), m(0.058)], SHORTS, leg_w, 20, false)
		tube([hem + Vector3(0, m(0.012), 0), hem - Vector3(0, m(0.006), 0)], [m(0.062), m(0.062)], SHORTS.lightened(0.08), leg_w, 20, false)
		# legs
		var ft := J("foot_" + side)
		var skin_w := _segs([["thigh_" + side, th, ca], ["calf_" + side, ca, ft], ["foot_" + side, ft, J("ball_" + side)]])
		tube([th.lerp(ca, 0.45), ca, ca.lerp(ft, 0.35), ft + Vector3(0, m(0.01), 0)], [m(0.045), m(0.039), m(0.04), m(0.03)], SKIN, skin_w, 16, true)
		# foot and sandal
		var ball := J("ball_" + side)
		var foot_w := _segs([["foot_" + side, ft, ball], ["ball_" + side, ball, ball + Vector3(0, 0, m(0.05))]])
		var fc := Vector3(ft.x, m(0.03), ft.z + m(0.045))
		ellipsoid(fc, Vector3(m(0.034), m(0.026), m(0.075)), Basis(), SKIN, foot_w, 18, 12)
		ellipsoid(Vector3(ft.x, m(0.009), ft.z + m(0.042)), Vector3(m(0.042), m(0.01), m(0.088)), Basis(), SANDAL, foot_w, 20, 10, 3.0)
		for zo: float in [0.02, 0.075]:
			var arc := []
			var ar := []
			for i in 9:
				var a := PI * float(i) / 8.0
				arc.append(Vector3(ft.x + cos(a) * m(0.037), m(0.012) + sin(a) * m(0.03), ft.z + m(zo)))
				ar.append(m(0.007))
			tube(arc, ar, SANDAL, foot_w, 8, false, Vector2(1.0, 0.5))
		# heel strap
		var heel := []
		var hr2 := []
		for i in 9:
			var a := PI * float(i) / 8.0
			heel.append(Vector3(ft.x + cos(a) * m(0.035), m(0.03), ft.z + m(-0.02) - sin(a) * m(0.018)))
			hr2.append(m(0.006))
		tube(heel, hr2, SANDAL, foot_w, 8, false, Vector2(1.0, 0.5))

	# -- mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = wts
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.78
	mat.metallic_specular = 0.3
	mat.rim_enabled = true
	mat.rim = 0.25
	mat.rim_tint = 0.6
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = "BoyFigure"
	mi.mesh = mesh
	var skin := Skin.new()
	for b in sk.get_bone_count():
		skin.add_named_bind(sk.get_bone_name(b), sk.get_bone_global_rest(b).affine_inverse())
	mi.skin = skin
	sk.add_child(mi)
	mi.skeleton = NodePath("..")
	mi.set_meta("realism_keep", true)
	print("PLAYER FIGURE: %d verts, %d tris" % [verts.size(), idx.size() / 3])
	return mi


func _loop(y: float, rx: float, rz: float) -> Array:
	var out := []
	for i in 33:
		var ph := TAU * float(i) / 32
		out.append(Vector3(_sp(cos(ph), 3.0) * m(rx + 0.002), y, _sp(sin(ph), 3.0) * m(rz + 0.002) + m(0.004)))
	return out

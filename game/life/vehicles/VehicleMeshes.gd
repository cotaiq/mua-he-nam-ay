extends RefCounted
# Procedural 1990s Vietnamese vehicles for game/life/Vehicles.gd: a GAZ-24
# Volga-style sedan, a UAZ-469 jeep, a ZIL-130-style truck with a canvas
# covered bed, a provincial coach (xe khách) with a loaded roof rack and a
# Honda Super Cub. Every part is a rounded (bevelled) box, a tube or a lathe
# built with SurfaceTool (clockwise front faces, generate_normals), so edges
# catch the light instead of reading as primitives. Parts are grouped into
# one surface per material (paint, glass, chrome, rubber, ...) to keep draw
# calls low; each vehicle kind's body mesh and each wheel size are built once
# and shared. Vertex colours carry road dirt (darker toward the sills) and
# per-part tints (the coach's luggage).
#
# Model space: +z forward, +x the vehicle's left, y up, origin on the ground
# midway between the axles. Wheel axles are separate nodes (they spin/steer).

const DIRT := Color(0.46, 0.39, 0.3)

var sts := {} # material key -> SurfaceTool
var order: Array = []
var dirt := {} # material key -> dirt strength 0..1
var tint := Color.WHITE # multiplies the vertex colour of parts added now
var group := 0 # smooth group of the triangles added now (extrude splits at sharp corners)


func _init(dirt_keys := {}) -> void:
	dirt = dirt_keys


func _st(key: String) -> SurfaceTool:
	if not sts.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		sts[key] = st
		order.append(key)
	return sts[key]


func _col(p: Vector3, key: String) -> Color:
	var c := tint
	var k: float = dirt.get(key, 0.0)
	if k > 0.0:
		var up := clampf((p.y - 0.1) / 0.8, 0.0, 1.0)
		var n := 0.5 + 0.5 * sin(p.x * 7.3 + p.z * 3.1) * sin(p.z * 5.7 - p.y * 4.3)
		var amount := (1.0 - up) * (1.0 - up) * (0.45 + 0.55 * n) * k
		c = c * Color.WHITE.lerp(DIRT, amount)
	return c


# One triangle, wound clockwise as seen from `out` (Godot's front face).
func tri(key: String, a: Vector3, b: Vector3, c: Vector3, out: Vector3) -> void:
	if (b - a).cross(c - a).dot(out) > 0.0:
		var t := b
		b = c
		c = t
	var st := _st(key)
	for p in [a, b, c]:
		st.set_smooth_group(group)
		st.set_color(_col(p, key))
		st.add_vertex(p)


func quad(key: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3) -> void:
	tri(key, a, b, c, out)
	tri(key, a, c, d, out)


static func _coords(h: float, r: float) -> Array:
	var inner := maxf(h - r, 0.0)
	var raw := [-h, -h + r * 0.5, -inner, inner, h - r * 0.5, h] if r > 0.001 else [-h, h]
	var out: Array = []
	for v in raw:
		if out.is_empty() or absf(float(v) - float(out[out.size() - 1])) > 0.0005:
			out.append(v)
	return out


# A box with edges rounded to radius r. opts: sx/sz = x/z scale at the top
# (taper), dz = z shift of the top (rake), rot = Basis applied about the
# centre, tint = Color.
func rbox(key: String, centre: Vector3, size: Vector3, r: float, opts := {}) -> void:
	var h := size * 0.5
	r = minf(r, minf(h.x, minf(h.y, h.z)))
	var inner := Vector3(maxf(h.x - r, 0.0), maxf(h.y - r, 0.0), maxf(h.z - r, 0.0))
	var sx: float = opts.get("sx", 1.0)
	var sz: float = opts.get("sz", 1.0)
	var dz: float = opts.get("dz", 0.0)
	var rot: Basis = opts.get("rot", Basis.IDENTITY)
	var old_tint := tint
	if opts.has("tint"):
		tint = opts.tint
	var cx := _coords(h.x, r)
	var cy := _coords(h.y, r)
	var cz := _coords(h.z, r)
	# faces: normal axis, U axis, V axis (U x V = N)
	var faces := [
		[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.BACK, Vector3.UP],
		[Vector3.UP, Vector3.BACK, Vector3.RIGHT], [Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],
		[Vector3.BACK, Vector3.RIGHT, Vector3.UP], [Vector3.FORWARD, Vector3.UP, Vector3.RIGHT],
	]
	for f in faces:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var us: Array = _axis_coords(u, cx, cy, cz)
		var vs: Array = _axis_coords(v, cx, cy, cz)
		var nh: float = absf(n.dot(h))
		var grid: Array = []
		var hints: Array = []
		for i in us.size():
			var row: Array = []
			var hrow: Array = []
			for j in vs.size():
				var q: Vector3 = n * nh + u.abs() * float(us[i]) + v.abs() * float(vs[j])
				var c := q.clamp(-inner, inner)
				var d := q - c
				var p := q
				var hint := n
				if d.length() > 0.00001:
					hint = d.normalized()
					p = c + hint * r
				var t := (p.y + h.y) / maxf(size.y, 0.0001)
				p.x *= lerpf(1.0, sx, t)
				p.z = p.z * lerpf(1.0, sz, t) + dz * t
				row.append(rot * p + centre)
				hrow.append(rot * hint)
			grid.append(row)
			hints.append(hrow)
		for i in us.size() - 1:
			for j in vs.size() - 1:
				var hint: Vector3 = (hints[i][j] + hints[i + 1][j] + hints[i + 1][j + 1] + hints[i][j + 1])
				quad(key, grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1], hint)
	tint = old_tint


static func _axis_coords(axis: Vector3, cx: Array, cy: Array, cz: Array) -> Array:
	var a := axis.abs()
	var src: Array = cx if a.x > 0.5 else (cy if a.y > 0.5 else cz)
	if axis.x + axis.y + axis.z < 0.0:
		var rev: Array = src.duplicate()
		rev.reverse()
		var out: Array = []
		for x in rev:
			out.append(-float(x))
		return out
	return src


static func _frame(axis: Vector3) -> Array:
	var e1 := axis.cross(Vector3.UP)
	if e1.length() < 0.1:
		e1 = axis.cross(Vector3.RIGHT)
	e1 = e1.normalized()
	return [e1, axis.cross(e1).normalized()]


# A tube from a to b (radius r at a, r2 at b), with small bevelled caps.
func cyl(key: String, a: Vector3, b: Vector3, r: float, segs := 10, caps := true, r2 := -1.0, opts := {}) -> void:
	if r2 < 0.0:
		r2 = r
	var old_tint := tint
	if opts.has("tint"):
		tint = opts.tint
	var axis := (b - a).normalized()
	var fr := _frame(axis)
	var e1: Vector3 = fr[0]
	var e2: Vector3 = fr[1]
	for k in segs:
		var a0 := TAU * float(k) / float(segs)
		var a1 := TAU * float(k + 1) / float(segs)
		var d0 := e1 * cos(a0) + e2 * sin(a0)
		var d1 := e1 * cos(a1) + e2 * sin(a1)
		quad(key, a + d0 * r, a + d1 * r, b + d1 * r2, b + d0 * r2, d0 + d1)
		if caps:
			for end in [[a, r, -axis], [b, r2, axis]]:
				var o: Vector3 = end[0]
				var rr: float = end[1]
				var ax: Vector3 = end[2]
				var bev := minf(rr * 0.12, 0.012)
				var o2 := o + ax * bev
				quad(key, o + d0 * rr, o + d1 * rr, o2 + d1 * (rr - bev), o2 + d0 * (rr - bev), ax + (d0 + d1) * 0.5)
				tri(key, o2, o2 + d0 * (rr - bev), o2 + d1 * (rr - bev), ax)
	tint = old_tint


# A side profile (z, y) extruded across the width (x in -xh..xh) with a
# bevel b around both faces: car bodies with real wheel-arch cut-outs.
# Sharp profile corners (> 40 deg) keep a crease (their own smooth group).
func extrude(key: String, poly: Array, xh: float, b: float, opts := {}) -> void:
	# drop points closer than 1.5 bevels to the last kept one (a fold in the inset)
	var clean: Array = []
	for p in poly:
		if clean.is_empty() or (p as Vector2).distance_to(clean[clean.size() - 1]) > b * 1.5:
			clean.append(p)
	if clean.size() > 3 and (clean[0] as Vector2).distance_to(clean[clean.size() - 1]) <= b * 1.5:
		clean.remove_at(clean.size() - 1)
	var n := clean.size()
	var area := 0.0
	for i in n:
		var p: Vector2 = clean[i]
		var q: Vector2 = clean[(i + 1) % n]
		area += p.x * q.y - q.x * p.y
	var pts: Array = clean.duplicate()
	if area < 0.0:
		pts.reverse()
	var old_tint := tint
	if opts.has("tint"):
		tint = opts.tint
	var en: Array = [] # outward edge normals (CCW: outward is right of the edge)
	for i in n:
		var d: Vector2 = (pts[(i + 1) % n] as Vector2) - (pts[i] as Vector2)
		en.append(Vector2(d.y, -d.x).normalized())
	var inset: Array = []
	var eg: Array = []
	var g := 1
	for i in n:
		var a: Vector2 = en[(i - 1 + n) % n]
		var c: Vector2 = en[i]
		var m := (a + c).normalized()
		var k := maxf(m.dot(c), 0.5)
		inset.append((pts[i] as Vector2) - m * b / k)
		if a.dot(c) < cos(deg_to_rad(40.0)):
			g += 1
		eg.append(g)
	var P := func(p: Vector2, x: float) -> Vector3: return Vector3(x, p.y, p.x)
	group = 0
	var tris := Geometry2D.triangulate_polygon(PackedVector2Array(inset))
	if tris.is_empty():
		push_warning("VehicleMeshes.extrude: inset profile did not triangulate, using the outline")
		inset = pts.duplicate()
		tris = Geometry2D.triangulate_polygon(PackedVector2Array(inset))
	for t in range(0, tris.size(), 3):
		for sgn in [1.0, -1.0]:
			tri(key, P.call(inset[tris[t]], xh * sgn), P.call(inset[tris[t + 1]], xh * sgn), P.call(inset[tris[t + 2]], xh * sgn), Vector3(sgn, 0.0, 0.0))
	for i in n:
		var j := (i + 1) % n
		group = eg[i]
		var o := Vector3(0.0, (en[i] as Vector2).y, (en[i] as Vector2).x)
		quad(key, P.call(inset[i], xh), P.call(inset[j], xh), P.call(pts[j], xh - b), P.call(pts[i], xh - b), o + Vector3.RIGHT)
		quad(key, P.call(pts[i], xh - b), P.call(pts[j], xh - b), P.call(pts[j], -xh + b), P.call(pts[i], -xh + b), o)
		quad(key, P.call(pts[i], -xh + b), P.call(pts[j], -xh + b), P.call(inset[j], -xh), P.call(inset[i], -xh), o + Vector3.LEFT)
	group = 0
	tint = old_tint


# A side profile with arch cut-outs along its bottom edge: from the rear
# bottom corner forward. arches: [[z, radius, axle y], ...] (rear first).
static func arch_profile(top: Array, z_rear: float, z_front: float, y_bottom: float, arches: Array) -> Array:
	var out: Array = []
	out.append(Vector2(z_rear, y_bottom))
	for a in arches:
		var z: float = a[0]
		var r: float = a[1]
		var yc: float = a[2]
		var dy := y_bottom - yc
		var half := sqrt(maxf(r * r - dy * dy, 0.0))
		var a0 := atan2(dy, -half) # rear foot of the arch
		var a1 := atan2(dy, half) # front foot
		# walk over the top: from angle a0 (behind) decreasing through PI/2 to a1
		var steps := 10
		var start := a0 if a0 > 0.0 else a0 + TAU
		for k in steps + 1:
			var ang := lerpf(start, a1, float(k) / float(steps))
			out.append(Vector2(z + cos(ang) * r, yc + sin(ang) * r))
	out.append(Vector2(z_front, y_bottom))
	for p in top:
		out.append(p)
	return out


# Revolves a profile of (radius, axial) points about `axis` through `centre`.
# out_mode "centroid": outward = away from the profile's centroid (closed
# tubes like a tyre); otherwise a fixed (radial, axial) hint direction.
func lathe(key: String, centre: Vector3, axis: Vector3, profile: Array, segs: int, closed: bool, hint := Vector2.ZERO) -> void:
	var fr := _frame(axis)
	var e1: Vector3 = fr[0]
	var e2: Vector3 = fr[1]
	var centroid := Vector2.ZERO
	for p in profile:
		centroid += p
	centroid /= float(profile.size())
	var count := profile.size() if closed else profile.size() - 1
	for k in segs:
		var a0 := TAU * float(k) / float(segs)
		var a1 := TAU * float(k + 1) / float(segs)
		var d0 := e1 * cos(a0) + e2 * sin(a0)
		var d1 := e1 * cos(a1) + e2 * sin(a1)
		for i in count:
			var p: Vector2 = profile[i]
			var q: Vector2 = profile[(i + 1) % profile.size()]
			var h2: Vector2 = hint if hint != Vector2.ZERO else ((p + q) * 0.5 - centroid)
			var out := (d0 + d1).normalized() * h2.x + axis * h2.y
			quad(key, centre + d0 * p.x + axis * p.y, centre + d1 * p.x + axis * p.y, centre + d1 * q.x + axis * q.y, centre + d0 * q.x + axis * q.y, out)


func commit(materials: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for key in order:
		var st: SurfaceTool = sts[key]
		st.index()
		st.generate_normals()
		st.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, materials.get(key))
		mesh.surface_set_name(mesh.get_surface_count() - 1, key)
	return mesh


# --- wheels --------------------------------------------------------------------
# Axis +x (the outer face, hub cap side). R: tyre radius, w: tread width,
# rim: rim radius / R.

static func wheel(mats: Dictionary, R: float, w: float, rim: float, style: String) -> ArrayMesh:
	var k = load("res://game/life/vehicles/VehicleMeshes.gd").new({"rubber": 0.8, "rim": 0.5})
	var ri := R * rim
	var rr := minf(w * 0.32, (R - ri) * 0.45)
	var prof: Array = []
	# tyre cross-section: a rounded rectangle, walked around its outline
	# corner centres in (radius, axial); arc from the given start angle, 90 deg, clockwise in (r, a)
	var arcs := [[Vector2(R - rr, w * 0.5 - rr), 0.5 * PI, 0.0, rr], [Vector2(R - rr, -w * 0.5 + rr), 0.0, -0.5 * PI, rr], [Vector2(ri + rr * 0.3, -w * 0.5 + rr * 0.3), -0.5 * PI, -PI, rr * 0.3], [Vector2(ri + rr * 0.3, w * 0.5 - rr * 0.3), PI, 0.5 * PI, rr * 0.3]]
	for arc in arcs:
		for s in 4:
			var ang: float = lerpf(arc[1], arc[2], float(s) / 3.0)
			prof.append(arc[0] + Vector2(cos(ang), sin(ang)) * arc[3])
	var segs := 20 if R > 0.2 else 18
	k.lathe("rubber", Vector3.ZERO, Vector3.RIGHT, prof, segs, true)
	if style == "spoke":
		# Super Cub: chrome rim channel, 12 spokes, drum hub
		k.lathe("chrome", Vector3.ZERO, Vector3.RIGHT, [Vector2(ri + 0.004, w * 0.42), Vector2(ri - 0.018, w * 0.3), Vector2(ri - 0.02, -w * 0.3), Vector2(ri + 0.004, -w * 0.42)], segs, false, Vector2(-1.0, 0.0))
		k.cyl("rim", Vector3(-0.06, 0.0, 0.0), Vector3(0.06, 0.0, 0.0), 0.055, 12)
		k.cyl("chrome", Vector3(0.06, 0.0, 0.0), Vector3(0.075, 0.0, 0.0), 0.025, 8)
		for s in 12:
			var ang := TAU * float(s) / 12.0
			var side := 0.045 if s % 2 == 0 else -0.045
			var d := Vector3(0.0, cos(ang), sin(ang))
			k.cyl("chrome", Vector3(side, 0.0, 0.0) + d * 0.05, Vector3(side * 0.2, 0.0, 0.0) + d * (ri - 0.02), 0.0028, 4, false)
	else:
		# steel disc wheel: dished face, a hub boss, a hub cap / lug ring
		var face := w * 0.5 - rr * 0.3
		k.lathe("rim", Vector3.ZERO, Vector3.RIGHT, [Vector2(ri + 0.002, face), Vector2(ri * 0.94, face - 0.012), Vector2(ri * 0.72, face - 0.035), Vector2(ri * 0.5, face - 0.02), Vector2(ri * 0.38, face + 0.005), Vector2(0.0, face + 0.01)], segs, false, Vector2(0.0, 1.0))
		k.lathe("rim", Vector3.ZERO, Vector3.RIGHT, [Vector2(0.0, -face * 0.6), Vector2(ri + 0.002, -face * 0.6)], segs, false, Vector2(0.0, -1.0))
		if style == "cap":
			k.lathe("chrome", Vector3.ZERO, Vector3.RIGHT, [Vector2(ri * 0.62, face + 0.004), Vector2(ri * 0.55, face + 0.03), Vector2(ri * 0.3, face + 0.045), Vector2(0.0, face + 0.05)], segs, false, Vector2(0.0, 1.0))
		else:
			k.cyl("chrome", Vector3(face, 0.0, 0.0), Vector3(face + 0.03, 0.0, 0.0), ri * 0.26, 10)
			for s in 6: # lug nuts
				var ang := TAU * float(s) / 6.0
				var at := Vector3(face + 0.004, cos(ang) * ri * 0.36, sin(ang) * ri * 0.36)
				k.cyl("chrome", at, at + Vector3(0.022, 0.0, 0.0), 0.014, 6)
	return k.commit(mats)


# --- vehicle bodies ------------------------------------------------------------
# Each returns {"mesh": ArrayMesh, "tail": ArrayMesh, "wheels": [...], ...}
# wheels: [{"pos": Vector3 axle centre, "side": 1 left / -1 right, "steer": bool, "size": key}]

static func _k(dirt_amount := 1.0):
	return load("res://game/life/vehicles/VehicleMeshes.gd").new({"paint": dirt_amount, "paint2": dirt_amount, "accent": dirt_amount, "trim": 0.6, "canvas": 0.8, "wood": 0.5, "engine": 0.5, "rubber": 0.8})


static func _round_lamp(k, key: String, at: Vector3, fwd: Vector3, r: float, ring_key := "chrome") -> void:
	k.cyl(ring_key, at - fwd * 0.05, at + fwd * 0.012, r * 1.18, 14)
	k.lathe(key, at + fwd * 0.012, fwd, [Vector2(r, 0.0), Vector2(r * 0.8, r * 0.18), Vector2(r * 0.4, r * 0.28), Vector2(0.0, r * 0.3)], 14, false, Vector2(0.0, 1.0))


static func _mirror(k, at: Vector3, side: float, stalk_from: Vector3) -> void:
	k.cyl("chrome", stalk_from, at, 0.01, 5, false)
	k.rbox("trim", at + Vector3(side * 0.02, 0.0, 0.0), Vector3(0.05, 0.1, 0.14), 0.02)
	k.rbox("glass", at + Vector3(side * 0.02, 0.0, -0.026), Vector3(0.04, 0.085, 0.004), 0.001)


static func _tail_mesh(mats: Dictionary, lamps: Array) -> ArrayMesh:
	var k = load("res://game/life/vehicles/VehicleMeshes.gd").new({})
	for l in lamps:
		if l.size() > 2 and l[2] == "round":
			k.lathe("tail", l[0], Vector3.FORWARD, [Vector2(l[1].x, 0.0), Vector2(l[1].x * 0.7, l[1].x * 0.25), Vector2(0.0, l[1].x * 0.3)], 12, false, Vector2(0.0, 1.0))
		else:
			k.rbox("tail", l[0], l[1], 0.015)
	return k.commit(mats)


# GAZ-24 Volga-style saloon: long bonnet, chrome bumpers and grille, round lamps.
static func sedan(mats: Dictionary) -> Dictionary:
	var k = _k(0.8)
	var L := 4.72
	var W := 1.8
	var zf := L * 0.5
	var wb := 2.8
	var wr := 0.34
	# lower body: the side profile (long bonnet, boot) with round wheel
	# arches cut out, extruded across the width; dark wheel wells behind
	var top := [Vector2(zf, 0.47), Vector2(zf + 0.02, 0.62), Vector2(zf - 0.01, 0.8), Vector2(zf - 0.1, 0.88), Vector2(zf - 0.4, 0.92), Vector2(1.0, 0.95),
		Vector2(-1.55, 0.95), Vector2(-zf + 0.35, 0.93), Vector2(-zf + 0.08, 0.9), Vector2(-zf, 0.8), Vector2(-zf - 0.01, 0.55), Vector2(-zf + 0.04, 0.4)]
	var prof := arch_profile(top, -zf + 0.1, zf - 0.08, 0.36, [[-wb * 0.5, 0.43, wr], [wb * 0.5, 0.43, wr]])
	k.extrude("paint", prof, W * 0.5, 0.075)
	for z in [wb * 0.5, -wb * 0.5]:
		k.rbox("trim", Vector3(0.0, 0.55, z), Vector3(W - 0.5, 0.5, 0.86), 0.05)
	# greenhouse: raked glass, then the roof and pillars over it
	k.rbox("glass", Vector3(0.0, 1.16, -0.32), Vector3(W - 0.16, 0.44, 2.36), 0.06, {"sx": 0.85, "sz": 0.7, "dz": -0.06})
	k.rbox("paint", Vector3(0.0, 1.395, -0.38), Vector3(W * 0.84 - 0.1, 0.07, 1.68), 0.035)
	var top_x := (W - 0.16) * 0.5 * 0.85
	var low_x := (W - 0.16) * 0.5
	for s in [1.0, -1.0]:
		k.cyl("paint", Vector3(s * low_x, 0.94, -0.32 + 1.18), Vector3(s * top_x, 1.38, -0.32 + 1.18 * 0.7 - 0.06), 0.045, 6) # A
		k.cyl("paint", Vector3(s * (low_x + 0.005), 0.94, -0.42), Vector3(s * (top_x + 0.005), 1.38, -0.46), 0.05, 6) # B
		k.cyl("paint", Vector3(s * low_x, 0.94, -0.32 - 1.18), Vector3(s * top_x, 1.38, -0.32 - 1.18 * 0.7 - 0.06), 0.07, 6) # C
		# belt-line chrome and door seams, handles
		k.rbox("chrome", Vector3(s * (W * 0.5 - 0.005), 0.925, -0.3), Vector3(0.018, 0.018, 2.6), 0.008)
		k.rbox("chrome", Vector3(s * (W * 0.5 - 0.008), 0.68, 0.0), Vector3(0.012, 0.03, L - 0.5), 0.006)
		for z in [0.86, -0.44, -1.52]:
			k.rbox("trim", Vector3(s * (W * 0.5 - 0.004), 0.7, z), Vector3(0.008, 0.46, 0.012), 0.003)
		for z in [0.4, -0.85]:
			k.rbox("chrome", Vector3(s * (W * 0.5 + 0.005), 0.86, z), Vector3(0.02, 0.025, 0.14), 0.008)
		_mirror(k, Vector3(s * (W * 0.5 + 0.1), 1.02, 0.9), s, Vector3(s * (W * 0.5 - 0.02), 0.95, 0.92))
	# nose: grille, bumpers, round lamps, bonnet deer-less mascot strip
	k.rbox("trim", Vector3(0.0, 0.7, zf - 0.02), Vector3(1.05, 0.22, 0.05), 0.02)
	for y in [0.63, 0.7, 0.77]:
		k.rbox("chrome", Vector3(0.0, y, zf + 0.005), Vector3(1.02, 0.018, 0.02), 0.008)
	for x in [-0.33, 0.0, 0.33]:
		k.rbox("chrome", Vector3(x, 0.7, zf + 0.008), Vector3(0.018, 0.2, 0.02), 0.008)
	k.rbox("chrome", Vector3(0.0, 0.94, 1.3), Vector3(0.03, 0.02, 1.4), 0.01)
	for s in [1.0, -1.0]:
		_round_lamp(k, "head", Vector3(s * 0.66, 0.72, zf - 0.01), Vector3.BACK, 0.085)
		k.rbox("accent", Vector3(s * 0.66, 0.53, zf + 0.02), Vector3(0.14, 0.05, 0.03), 0.01, {"tint": Color(1.0, 0.6, 0.2)})
	k.rbox("chrome", Vector3(0.0, 0.46, zf + 0.06), Vector3(W + 0.04, 0.11, 0.1), 0.045)
	k.rbox("chrome", Vector3(0.0, 0.46, -zf - 0.06), Vector3(W + 0.04, 0.11, 0.1), 0.045)
	for s in [1.0, -1.0]:
		k.rbox("chrome", Vector3(s * 0.45, 0.5, zf + 0.12), Vector3(0.05, 0.16, 0.06), 0.02) # overriders
	k.rbox("plate", Vector3(0.0, 0.37, zf + 0.1), Vector3(0.52, 0.12, 0.012), 0.004)
	k.rbox("plate", Vector3(0.0, 0.62, -zf - 0.01), Vector3(0.52, 0.12, 0.012), 0.004)
	k.rbox("trim", Vector3(0.0, 0.3, 0.0), Vector3(W - 0.3, 0.1, L - 0.6), 0.03) # floor pan shadow
	var tail := _tail_mesh(mats, [[Vector3(0.66, 0.78, -zf - 0.005), Vector3(0.3, 0.1, 0.03)], [Vector3(-0.66, 0.78, -zf - 0.005), Vector3(0.3, 0.1, 0.03)]])
	var wheels := []
	for z in [wb * 0.5, -wb * 0.5]:
		for s in [1.0, -1.0]:
			wheels.append({"pos": Vector3(s * 0.74, wr, z), "side": s, "steer": z > 0.0, "size": "car"})
	return {"mesh": k.commit(mats), "tail": tail, "wheels": wheels, "head": [Vector3(0.0, 0.72, zf + 0.1)], "plates": [[Vector3(0.0, 0.37, zf + 0.108), 0.0], [Vector3(0.0, 0.62, -zf - 0.018), PI]],
		"hull": [[Vector3(0.0, 0.64, 0.0), Vector3(W, 0.66, L + 0.2)], [Vector3(0.0, 1.16, -0.35), Vector3(W - 0.3, 0.44, 2.0)]], "half_w": W * 0.5, "half_len": L * 0.5 + 0.12, "wheelbase": wb, "wheel_r": wr}


# A half ring (upper half) of a dark lip around a wheel opening on side s.
static func _arch_ring(k, centre: Vector3, s: float, r: float, t: float) -> void:
	var n := 10
	for i in n:
		var a0 := PI * float(i) / float(n)
		var a1 := PI * float(i + 1) / float(n)
		var d0 := Vector3(0.0, sin(a0), cos(a0))
		var d1 := Vector3(0.0, sin(a1), cos(a1))
		var o := Vector3(s * 0.03, 0.0, 0.0)
		k.quad("trim", centre + d0 * r + o, centre + d1 * r + o, centre + d1 * (r + t) + o, centre + d0 * (r + t) + o, Vector3(s, 0.0, 0.0))
		k.quad("trim", centre + d0 * r, centre + d1 * r, centre + d1 * r + o, centre + d0 * r + o, -(d0 + d1))


# UAZ-469: olive, flat panels, flared wings, canvas top, spare on the back.
static func jeep(mats: Dictionary) -> Dictionary:
	var k = _k(1.0)
	var L := 4.02
	var W := 1.78
	var zf := 1.98
	var wb := 2.38
	var wr := 0.4
	k.rbox("engine", Vector3(0.0, 0.52, -0.1), Vector3(0.9, 0.18, 3.7), 0.04) # ladder frame
	# tub: lower body from the scuttle back
	k.rbox("paint", Vector3(0.0, 0.98, -0.52), Vector3(W, 0.66, 2.9), 0.05)
	k.rbox("paint", Vector3(0.0, 0.7, -0.52), Vector3(W - 0.24, 0.2, 1.3), 0.04)
	# bonnet + front panel
	k.rbox("paint", Vector3(0.0, 1.06, 1.38), Vector3(1.28, 0.5, 1.22), 0.07, {"sx": 0.96})
	k.rbox("paint", Vector3(0.0, 0.93, zf - 0.03), Vector3(1.56, 0.6, 0.08), 0.03)
	for i in 8: # the UAZ's vertical grille slots
		k.rbox("trim", Vector3(-0.28 + 0.08 * float(i), 0.95, zf + 0.012), Vector3(0.035, 0.34, 0.02), 0.01)
	# flared front wings with the lamps in the front panel
	for s in [1.0, -1.0]:
		k.rbox("paint", Vector3(s * 0.74, 1.08, 1.34), Vector3(0.34, 0.07, 1.3), 0.03, {"sz": 0.95})
		k.rbox("paint", Vector3(s * 0.88, 0.9, 1.34), Vector3(0.05, 0.36, 1.3), 0.02)
		_round_lamp(k, "head", Vector3(s * 0.6, 0.98, zf + 0.02), Vector3.BACK, 0.085)
		k.rbox("accent", Vector3(s * 0.6, 0.78, zf + 0.02), Vector3(0.07, 0.05, 0.03), 0.01, {"tint": Color(1.0, 0.6, 0.2)})
		_arch_ring(k, Vector3(s * (W * 0.5 + 0.005), wr + 0.02, -wb * 0.5), s, 0.47, 0.05)
		# door lines, hinges, handles, step
		for z in [0.62, -0.42, -0.5]:
			k.rbox("trim", Vector3(s * (W * 0.5 - 0.002), 1.0, z), Vector3(0.008, 0.6, 0.012), 0.003)
		k.rbox("chrome", Vector3(s * (W * 0.5 + 0.01), 1.18, 0.1), Vector3(0.02, 0.02, 0.12), 0.006)
		k.rbox("trim", Vector3(s * 0.84, 0.6, -0.1), Vector3(0.14, 0.035, 0.9), 0.012)
		_mirror(k, Vector3(s * (W * 0.5 + 0.12), 1.55, 0.72), s, Vector3(s * (W * 0.5 - 0.05), 1.42, 0.72))
	# windscreen in its frame, then the canvas top with clear side panels
	k.rbox("glass", Vector3(0.0, 1.6, 0.74), Vector3(1.56, 0.5, 0.04), 0.01, {"dz": -0.12})
	k.rbox("paint", Vector3(0.0, 1.87, 0.66), Vector3(1.66, 0.06, 0.08), 0.02)
	k.rbox("paint", Vector3(0.0, 1.33, 0.78), Vector3(1.7, 0.06, 0.1), 0.02)
	for s in [1.0, -1.0]:
		k.cyl("paint", Vector3(s * 0.81, 1.33, 0.78), Vector3(s * 0.81, 1.88, 0.66), 0.03, 6)
	k.cyl("paint", Vector3(0.0, 1.33, 0.78), Vector3(0.0, 1.88, 0.66), 0.016, 5)
	k.rbox("canvas", Vector3(0.0, 1.66, -0.62), Vector3(W - 0.02, 0.62, 2.62), 0.1, {"sx": 0.97})
	for s in [1.0, -1.0]:
		for z in [0.2, -0.75]:
			k.rbox("glass", Vector3(s * (W * 0.5 - 0.02), 1.68, z), Vector3(0.02, 0.34, 0.66), 0.03)
		for z in [0.62, -0.25, -1.2]:
			k.rbox("canvas", Vector3(s * (W * 0.5 - 0.005), 1.66, z), Vector3(0.02, 0.62, 0.04), 0.01, {"tint": Color(0.85, 0.85, 0.8)})
	k.rbox("glass", Vector3(0.0, 1.7, -1.93), Vector3(0.9, 0.3, 0.02), 0.03)
	# bumpers, tow hooks, rear spare wheel carrier, plates
	k.rbox("paint", Vector3(0.0, 0.64, zf + 0.12), Vector3(1.86, 0.12, 0.1), 0.03)
	k.rbox("paint", Vector3(0.0, 0.64, -zf - 0.12), Vector3(1.86, 0.12, 0.1), 0.03)
	for s in [1.0, -1.0]:
		k.cyl("engine", Vector3(s * 0.5, 0.62, zf + 0.15), Vector3(s * 0.5, 0.62, zf + 0.24), 0.03, 6)
	k.rbox("plate", Vector3(0.0, 0.8, zf + 0.02), Vector3(0.5, 0.12, 0.012), 0.004)
	k.rbox("plate", Vector3(-0.4, 0.8, -zf - 0.03), Vector3(0.5, 0.12, 0.012), 0.004)
	var tail := _tail_mesh(mats, [[Vector3(0.78, 0.86, -zf - 0.02), Vector3(0.1, 0.16, 0.04)], [Vector3(-0.78, 0.86, -zf - 0.02), Vector3(0.1, 0.16, 0.04)]])
	var wheels := []
	for z in [wb * 0.5, -wb * 0.5]:
		for s in [1.0, -1.0]:
			wheels.append({"pos": Vector3(s * 0.72, wr, z), "side": s, "steer": z > 0.0, "size": "jeep"})
	return {"mesh": k.commit(mats), "tail": tail, "wheels": wheels, "spare": {"pos": Vector3(0.38, 1.22, -zf - 0.2), "size": "jeep"},
		"head": [Vector3(0.0, 0.98, zf + 0.1)], "plates": [[Vector3(0.0, 0.8, zf + 0.028), 0.0], [Vector3(-0.4, 0.8, -zf - 0.038), PI]],
		"hull": [[Vector3(0.0, 0.92, -0.1), Vector3(W, 0.9, L + 0.3)], [Vector3(0.0, 1.66, -0.55), Vector3(W - 0.1, 0.62, 2.8)]], "half_w": W * 0.5, "half_len": L * 0.5 + 0.18, "wheelbase": wb, "wheel_r": wr}


# ZIL-130-style lorry: rounded cab behind a long bonnet, wood-sided bed
# under a roped canvas tarp, dual rear wheels.
static func truck(mats: Dictionary) -> Dictionary:
	var k = _k(1.0)
	var W := 2.4
	var wb := 3.8
	var wr := 0.5
	var zf := 3.25
	var zr := -3.45
	for s in [1.0, -1.0]:
		k.rbox("engine", Vector3(s * 0.44, 0.78, -0.1), Vector3(0.12, 0.22, 6.4), 0.02)
	k.rbox("engine", Vector3(0.0, 0.62, -1.9), Vector3(1.3, 0.24, 0.3), 0.05) # rear axle
	k.rbox("engine", Vector3(0.0, 0.58, 1.9), Vector3(1.4, 0.14, 0.2), 0.04) # front axle
	# bonnet, grille, wings
	k.rbox("paint", Vector3(0.0, 1.42, 2.45), Vector3(1.28, 0.68, 1.55), 0.18, {"sx": 0.84})
	k.rbox("paint2", Vector3(0.0, 1.33, zf - 0.02), Vector3(1.22, 0.62, 0.12), 0.06, {"sx": 0.84})
	for i in 6:
		k.rbox("chrome", Vector3(0.0, 1.13 + 0.08 * float(i), zf + 0.05), Vector3(0.95 - 0.02 * float(i), 0.025, 0.03), 0.01)
	for s in [1.0, -1.0]:
		k.rbox("paint", Vector3(s * 0.93, 1.25, 2.5), Vector3(0.56, 0.12, 1.55), 0.05, {"sz": 0.92, "dz": -0.04})
		k.rbox("paint", Vector3(s * 0.93, 1.02, 3.0), Vector3(0.56, 0.44, 0.35), 0.12, {"sz": 0.7, "dz": -0.1})
		_round_lamp(k, "head", Vector3(s * 0.93, 1.12, 3.18), Vector3.BACK, 0.1)
		k.rbox("accent", Vector3(s * 0.93, 1.36, 3.02), Vector3(0.1, 0.06, 0.05), 0.02, {"tint": Color(1.0, 0.6, 0.2)})
		k.rbox("engine", Vector3(s * 0.85, 0.84, 0.95), Vector3(0.36, 0.05, 0.3), 0.01) # step
	k.rbox("paint2", Vector3(0.0, 0.78, zf + 0.12), Vector3(2.3, 0.18, 0.14), 0.04)
	k.rbox("plate", Vector3(0.0, 0.77, zf + 0.2), Vector3(0.52, 0.12, 0.012), 0.004)
	# cab
	k.rbox("paint", Vector3(0.0, 1.72, 0.92), Vector3(2.16, 1.3, 1.48), 0.16, {"sx": 0.94})
	k.rbox("paint", Vector3(0.0, 2.36, 0.9), Vector3(2.0, 0.08, 1.46), 0.04)
	for s in [1.0, -1.0]:
		k.rbox("glass", Vector3(s * 0.46, 2.05, 1.66), Vector3(0.84, 0.5, 0.03), 0.04, {"dz": -0.05})
		k.rbox("glass", Vector3(s * 1.03, 2.02, 0.98), Vector3(0.03, 0.46, 0.9), 0.05, {"sx": 0.94})
		k.rbox("trim", Vector3(s * 1.07, 1.45, 1.43), Vector3(0.01, 0.7, 0.012), 0.003)
		k.rbox("chrome", Vector3(s * 1.09, 1.72, 0.7), Vector3(0.02, 0.025, 0.14), 0.008)
		_mirror(k, Vector3(s * 1.36, 2.02, 1.62), s, Vector3(s * 1.06, 2.0, 1.55))
		k.cyl("chrome", Vector3(s * 1.36, 1.72, 1.62), Vector3(s * 1.36, 1.95, 1.62), 0.012, 5, false)
	k.rbox("paint", Vector3(0.0, 2.05, 1.66), Vector3(0.08, 0.52, 0.05), 0.02)
	# bed: floor, drop sides with rub rails, headboard, tailgate, tarp
	k.rbox("wood", Vector3(0.0, 1.22, -1.65), Vector3(W, 0.12, 3.6), 0.02)
	for s in [1.0, -1.0]:
		k.rbox("wood", Vector3(s * (W * 0.5 - 0.03), 1.5, -1.65), Vector3(0.06, 0.46, 3.6), 0.02)
		for z in [-0.1, -1.0, -1.9, -2.8]:
			k.rbox("engine", Vector3(s * (W * 0.5 + 0.005), 1.5, z - 0.35), Vector3(0.03, 0.46, 0.06), 0.01)
		k.rbox("engine", Vector3(s * (W * 0.5), 1.15, -1.65), Vector3(0.05, 0.08, 3.6), 0.01)
	k.rbox("wood", Vector3(0.0, 1.5, zr + 0.03), Vector3(W, 0.46, 0.06), 0.02)
	k.rbox("wood", Vector3(0.0, 1.6, 0.14), Vector3(W, 0.66, 0.08), 0.02)
	k.rbox("canvas", Vector3(0.0, 2.2, -1.64), Vector3(W + 0.04, 1.12, 3.62), 0.26, {"sx": 0.97})
	for z in [-0.35, -1.25, -2.15, -3.05]: # the tarp's ropes / hoops
		k.rbox("canvas", Vector3(0.0, 2.2, z), Vector3(W + 0.06, 1.13, 0.04), 0.27, {"sx": 0.97, "tint": Color(0.7, 0.66, 0.55)})
	k.rbox("plate", Vector3(0.0, 1.0, zr + 0.02), Vector3(0.52, 0.12, 0.012), 0.004)
	for s in [1.0, -1.0]:
		k.rbox("trim", Vector3(s * 0.95, 1.0, zr + 0.3), Vector3(0.4, 0.5, 0.03), 0.01) # mud flaps
	k.cyl("chrome", Vector3(-0.8, 0.72, -0.3), Vector3(-0.8, 0.72, 0.5), 0.07, 8) # silencer
	k.rbox("engine", Vector3(0.8, 0.95, -0.3), Vector3(0.35, 0.4, 0.6), 0.05) # fuel tank / box
	var tail := _tail_mesh(mats, [[Vector3(0.95, 1.0, zr - 0.01), Vector3(0.16, 0.1, 0.04)], [Vector3(-0.95, 1.0, zr - 0.01), Vector3(0.16, 0.1, 0.04)]])
	var wheels := []
	for s in [1.0, -1.0]:
		wheels.append({"pos": Vector3(s * 0.9, wr, 1.9), "side": s, "steer": true, "size": "truck"})
		wheels.append({"pos": Vector3(s * 0.84, wr, -1.9), "side": s, "steer": false, "size": "truck"})
		wheels.append({"pos": Vector3(s * 0.84 - s * 0.29, wr, -1.9), "side": s, "steer": false, "size": "truck"})
	return {"mesh": k.commit(mats), "tail": tail, "wheels": wheels, "head": [Vector3(0.0, 1.12, zf + 0.1)],
		"plates": [[Vector3(0.0, 0.77, zf + 0.208), 0.0], [Vector3(0.0, 1.0, zr + 0.012), PI]],
		"hull": [[Vector3(0.0, 1.3, 2.4), Vector3(2.0, 1.0, 1.8)], [Vector3(0.0, 1.72, 0.92), Vector3(2.16, 1.4, 1.5)], [Vector3(0.0, 1.75, -1.65), Vector3(W, 1.8, 3.62)], [Vector3(0.0, 0.8, 0.0), Vector3(1.9, 0.5, 6.4)]],
		"half_w": W * 0.5, "half_len": (zf - zr) * 0.5 + 0.1, "centre_z": (zf + zr) * 0.5, "wheelbase": wb, "wheel_r": wr}


# Provincial coach (xe khách): two-tone body, glass band with pillars, route
# board, roof rack piled with sacks, baskets and a bicycle.
static func bus(mats: Dictionary) -> Dictionary:
	var k = _k(1.0)
	var W := 2.4
	var L := 9.0
	var zf := L * 0.5
	var wb := 4.7
	var wr := 0.5
	var zfa := 2.45 # front axle
	var zra := -2.25
	k.rbox("engine", Vector3(0.0, 0.66, 0.0), Vector3(1.2, 0.26, L - 1.0), 0.04)
	# lower body (paint), stripes (accent), upper body and roof (paint2)
	var top := [Vector2(zf + 0.02, 1.0), Vector2(zf, 1.63), Vector2(-zf, 1.63)]
	var prof := arch_profile(top, -zf, zf - 0.02, 0.46, [[zra, 0.62, wr], [zfa, 0.62, wr]])
	k.extrude("paint", prof, W * 0.5, 0.12)
	for z in [zfa, zra]:
		k.rbox("trim", Vector3(0.0, 0.8, z), Vector3(W - 0.66, 0.7, 1.2), 0.05)
	k.rbox("accent", Vector3(0.0, 1.38, 0.0), Vector3(W + 0.012, 0.12, L + 0.012), 0.05)
	k.rbox("chrome", Vector3(0.0, 0.8, 0.0), Vector3(W + 0.014, 0.03, L - 0.4), 0.012)
	k.rbox("glass", Vector3(0.0, 2.0, 0.04), Vector3(W - 0.03, 0.82, L - 0.2), 0.1)
	k.rbox("paint2", Vector3(0.0, 2.62, 0.0), Vector3(W, 0.44, L), 0.22)
	k.rbox("paint2", Vector3(0.0, 1.61, 0.0), Vector3(W + 0.008, 0.06, L + 0.004), 0.03)
	for s in [1.0, -1.0]:
		var pz := zf - 1.35
		while pz > -zf + 0.3:
			k.rbox("paint2", Vector3(s * (W * 0.5 - 0.006), 2.0, pz), Vector3(0.03, 0.82, 0.11), 0.015)
			pz -= 1.05
		k.rbox("trim", Vector3(s * (W * 0.5 - 0.002), 1.78, 0.0), Vector3(0.015, 0.02, L - 0.3), 0.006) # window slides
		_mirror(k, Vector3(s * (W * 0.5 + 0.28), 2.05, zf + 0.12), s, Vector3(s * (W * 0.5 - 0.02), 2.35, zf - 0.1))
		k.cyl("chrome", Vector3(s * (W * 0.5 + 0.28), 2.12, zf + 0.12), Vector3(s * (W * 0.5 + 0.28), 1.8, zf + 0.12), 0.012, 5, false)
	# the door on the right (kerb) side, just behind the front axle
	k.rbox("trim", Vector3(-(W * 0.5 - 0.004), 1.5, zfa - 1.05), Vector3(0.012, 1.9, 0.9), 0.02)
	k.rbox("glass", Vector3(-(W * 0.5 + 0.002), 1.72, zfa - 1.05), Vector3(0.012, 1.1, 0.74), 0.03)
	k.rbox("chrome", Vector3(-(W * 0.5 + 0.01), 1.2, zfa - 1.05), Vector3(0.012, 0.03, 0.7), 0.01)
	# face: split windscreen, route board, grille, lamps, bumper
	k.rbox("glass", Vector3(0.0, 2.02, zf + 0.004), Vector3(W - 0.12, 0.9, 0.02), 0.06)
	k.rbox("paint2", Vector3(0.0, 2.02, zf + 0.02), Vector3(0.07, 0.9, 0.03), 0.015)
	k.rbox("trim", Vector3(0.0, 2.6, zf + 0.02), Vector3(1.6, 0.26, 0.03), 0.03)
	k.rbox("plate", Vector3(0.0, 2.6, zf + 0.035), Vector3(1.5, 0.2, 0.01), 0.01)
	for i in 5:
		k.rbox("chrome", Vector3(0.0, 0.95 + 0.07 * float(i), zf + 0.01), Vector3(0.8, 0.022, 0.03), 0.01)
	for s in [1.0, -1.0]:
		_round_lamp(k, "head", Vector3(s * 0.84, 1.02, zf + 0.01), Vector3.BACK, 0.1)
		k.rbox("accent", Vector3(s * 0.84, 1.22, zf + 0.01), Vector3(0.12, 0.06, 0.03), 0.01, {"tint": Color(1.0, 0.6, 0.2)})
		k.rbox("head", Vector3(s * 0.7, 2.86, zf - 0.08), Vector3(0.07, 0.04, 0.03), 0.01) # marker lamps
	k.rbox("paint2", Vector3(0.0, 0.66, zf + 0.08), Vector3(W + 0.04, 0.16, 0.14), 0.05)
	k.rbox("plate", Vector3(0.0, 0.62, zf + 0.15), Vector3(0.52, 0.12, 0.012), 0.004)
	# back: small window, ladder to the rack, bumper, plate
	k.rbox("glass", Vector3(0.0, 2.08, -zf - 0.004), Vector3(1.9, 0.6, 0.02), 0.05)
	for x in [0.72, 0.98]:
		k.cyl("chrome", Vector3(x, 0.9, -zf - 0.06), Vector3(x, 3.02, -zf - 0.06), 0.014, 5, false)
	for i in 8:
		k.cyl("chrome", Vector3(0.72, 1.0 + 0.27 * float(i), -zf - 0.06), Vector3(0.98, 1.0 + 0.27 * float(i), -zf - 0.06), 0.011, 5, false)
	k.rbox("paint2", Vector3(0.0, 0.66, -zf - 0.08), Vector3(W + 0.04, 0.16, 0.14), 0.05)
	k.rbox("plate", Vector3(-0.3, 0.95, -zf - 0.01), Vector3(0.52, 0.12, 0.012), 0.004)
	# roof rack: rails on posts, piled luggage
	var ry := 3.0
	for s in [1.0, -1.0]:
		k.cyl("chrome", Vector3(s * 1.05, ry, -zf + 0.3), Vector3(s * 1.05, ry, zf - 0.6), 0.02, 6)
		var rz := -zf + 0.3
		while rz <= zf - 0.5:
			k.cyl("chrome", Vector3(s * 1.05, 2.82, rz), Vector3(s * 1.05, ry, rz), 0.016, 5, false)
			rz += 0.9
	for ez in [-zf + 0.3, zf - 0.6]:
		k.cyl("chrome", Vector3(-1.05, ry, ez), Vector3(1.05, ry, ez), 0.02, 6)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1991
	var cols := [Color(0.62, 0.55, 0.4), Color(0.25, 0.36, 0.55), Color(0.72, 0.68, 0.6), Color(0.5, 0.3, 0.2), Color(0.35, 0.45, 0.3), Color(0.75, 0.3, 0.25), Color(0.8, 0.78, 0.7)]
	var z := zf - 1.2
	while z > -zf + 0.8:
		var n := rng.randi_range(1, 3)
		var x := -0.8
		for i in n:
			var wdt := rng.randf_range(0.5, 0.8)
			var hgt := rng.randf_range(0.28, 0.5)
			var ln := rng.randf_range(0.5, 0.95)
			var c: Color = cols[rng.randi() % cols.size()]
			var cx := clampf(x + wdt * 0.5, -0.8, 0.8)
			var kind := rng.randi() % 3
			if kind == 0: # a sack (bao tải): very round
				k.rbox("cargo", Vector3(cx, 2.86 + hgt * 0.5, z), Vector3(wdt, hgt, ln), minf(hgt, wdt) * 0.45, {"tint": c, "rot": Basis(Vector3.UP, rng.randf_range(-0.3, 0.3))})
			elif kind == 1: # a rattan basket
				k.cyl("cargo", Vector3(cx, 2.84, z), Vector3(cx, 2.84 + hgt, z), wdt * 0.42, 10, true, wdt * 0.5, {"tint": Color(0.62, 0.48, 0.28)})
			else: # a tied bundle / crate
				k.rbox("cargo", Vector3(cx, 2.85 + hgt * 0.5, z), Vector3(wdt, hgt, ln), 0.05, {"tint": c})
			x += wdt + 0.05
			if x > 0.8:
				break
		z -= rng.randf_range(0.75, 1.05)
	# a bicycle lashed on the rack, on its side
	var by := 3.42
	k.lathe("rubber", Vector3(0.3, by, -zf + 1.4), Vector3.UP, [Vector2(0.3, 0.0), Vector2(0.33, 0.0), Vector2(0.33, 0.02), Vector2(0.3, 0.02)], 16, true)
	k.lathe("rubber", Vector3(0.3, by, -zf + 2.45), Vector3.UP, [Vector2(0.3, 0.0), Vector2(0.33, 0.0), Vector2(0.33, 0.02), Vector2(0.3, 0.02)], 16, true)
	k.cyl("accent", Vector3(0.3, by + 0.02, -zf + 1.4), Vector3(0.3, by + 0.02, -zf + 2.45), 0.018, 6)
	k.cyl("accent", Vector3(0.3, by + 0.02, -zf + 1.75), Vector3(0.75, by + 0.02, -zf + 2.3), 0.016, 6)
	k.rbox("cargo", Vector3(0.0, 3.3, 0.5), Vector3(2.0, 0.08, 0.05), 0.02, {"tint": Color(0.3, 0.25, 0.2)}) # rope
	k.rbox("cargo", Vector3(0.0, 3.3, -1.5), Vector3(2.0, 0.08, 0.05), 0.02, {"tint": Color(0.3, 0.25, 0.2)})
	var tail := _tail_mesh(mats, [[Vector3(0.95, 1.1, -zf - 0.01), Vector3(0.1, 0.1, 0.0), "round"], [Vector3(-0.95, 1.1, -zf - 0.01), Vector3(0.1, 0.1, 0.0), "round"], [Vector3(0.95, 1.32, -zf - 0.01), Vector3(0.07, 0.07, 0.0), "round"], [Vector3(-0.95, 1.32, -zf - 0.01), Vector3(0.07, 0.07, 0.0), "round"]])
	var wheels := []
	for s in [1.0, -1.0]:
		wheels.append({"pos": Vector3(s * 0.95, wr, zfa), "side": s, "steer": true, "size": "truck"})
		wheels.append({"pos": Vector3(s * 0.9, wr, zra), "side": s, "steer": false, "size": "truck"})
		wheels.append({"pos": Vector3(s * 0.9 - s * 0.29, wr, zra), "side": s, "steer": false, "size": "truck"})
	return {"mesh": k.commit(mats), "tail": tail, "wheels": wheels, "head": [Vector3(0.0, 1.02, zf + 0.12)],
		"plates": [[Vector3(0.0, 0.62, zf + 0.158), 0.0], [Vector3(-0.3, 0.95, -zf - 0.018), PI]], "board": Vector3(0.0, 2.6, zf + 0.042),
		"hull": [[Vector3(0.0, 1.72, 0.0), Vector3(W, 2.3, L + 0.2)], [Vector3(0.0, 3.1, 0.0), Vector3(2.2, 0.5, L - 1.0)]],
		"half_w": W * 0.5, "half_len": L * 0.5 + 0.15, "centre_z": (zfa + zra) * 0.5, "wheelbase": wb, "wheel_r": wr}


# Honda Super Cub (C70-style): pressed-steel step-through frame, white leg
# shield, handlebar cowl with the lamp, chrome fork and rack, silver drums.
static func moto(mats: Dictionary) -> Dictionary:
	var k = _k(0.6)
	var wr := 0.29
	var zf := 0.62
	var zr := -0.56
	# backbone: headstock down under the step and up to the seat
	var head := Vector3(0.0, 0.86, 0.44)
	k.rbox("paint", Vector3(0.0, 0.56, 0.24), Vector3(0.2, 0.2, 0.52), 0.08, {"rot": Basis(Vector3.RIGHT, 0.8)})
	k.rbox("paint", Vector3(0.0, 0.4, -0.02), Vector3(0.2, 0.14, 0.4), 0.06)
	# rear body under the seat, side covers
	k.rbox("paint", Vector3(0.0, 0.6, -0.34), Vector3(0.28, 0.34, 0.66), 0.12, {"sz": 0.85, "dz": -0.04})
	k.rbox("paint", Vector3(0.0, 0.62, -0.72), Vector3(0.18, 0.12, 0.28), 0.05, {"rot": Basis(Vector3.RIGHT, -0.3)})
	# leg shield (cream), footrests
	# the shield wraps back round the rider's shins: a front panel and two
	# swept-back wings
	k.rbox("paint2", Vector3(0.0, 0.6, 0.37), Vector3(0.3, 0.52, 0.05), 0.04, {"sx": 0.75, "rot": Basis(Vector3.RIGHT, -0.2)})
	for s in [1.0, -1.0]:
		k.rbox("paint2", Vector3(s * 0.17, 0.58, 0.29), Vector3(0.05, 0.48, 0.2), 0.025, {"sz": 0.7, "rot": Basis(Vector3.UP, s * 0.55) * Basis(Vector3.RIGHT, -0.2)})
	k.rbox("paint2", Vector3(0.0, 0.34, 0.3), Vector3(0.36, 0.12, 0.08), 0.03, {"rot": Basis(Vector3.RIGHT, 0.6)})
	for s in [1.0, -1.0]:
		k.cyl("rubber", Vector3(s * 0.08, 0.26, 0.0), Vector3(s * 0.2, 0.26, 0.0), 0.018, 6)
	# seat, grab rack
	k.rbox("seat", Vector3(0.0, 0.81, -0.3), Vector3(0.27, 0.09, 0.62), 0.04, {"sx": 0.9})
	k.rbox("chrome", Vector3(0.0, 0.81, -0.8), Vector3(0.24, 0.018, 0.34), 0.008)
	for s in [1.0, -1.0]:
		k.cyl("chrome", Vector3(s * 0.11, 0.81, -0.95), Vector3(s * 0.11, 0.62, -0.72), 0.008, 5, false)
	# engine, cylinder, kick lever, chain case, exhaust
	k.rbox("engine", Vector3(0.0, 0.3, 0.02), Vector3(0.22, 0.22, 0.3), 0.06)
	k.cyl("engine", Vector3(0.0, 0.33, 0.14), Vector3(0.0, 0.34, 0.34), 0.06, 8)
	for i in 4:
		k.cyl("engine", Vector3(0.0, 0.335, 0.18 + 0.04 * float(i)), Vector3(0.0, 0.335, 0.2 + 0.04 * float(i)), 0.075, 8)
	k.rbox("trim", Vector3(0.1, 0.32, -0.28), Vector3(0.06, 0.1, 0.62), 0.03)
	k.cyl("chrome", Vector3(-0.04, 0.3, 0.3), Vector3(-0.12, 0.22, 0.0), 0.02, 6, false)
	k.cyl("chrome", Vector3(-0.12, 0.22, 0.0), Vector3(-0.14, 0.26, -0.45), 0.022, 6, false)
	k.cyl("chrome", Vector3(-0.14, 0.26, -0.45), Vector3(-0.14, 0.32, -0.82), 0.045, 10, true, 0.035)
	# rear shocks, swing arm
	for s in [1.0, -1.0]:
		k.cyl("chrome", Vector3(s * 0.09, wr, zr), Vector3(s * 0.12, 0.72, -0.5), 0.016, 6)
		k.cyl("trim", Vector3(s * 0.09, wr, zr), Vector3(s * 0.1, 0.3, -0.05), 0.018, 6)
	# rear mudguard, tail lamp housing, plate hanger
	k.rbox("paint", Vector3(0.0, 0.66, -0.9), Vector3(0.14, 0.06, 0.22), 0.025, {"rot": Basis(Vector3.RIGHT, 0.5)})
	k.rbox("chrome", Vector3(0.0, 0.7, -0.96), Vector3(0.12, 0.07, 0.06), 0.02)
	k.rbox("plate", Vector3(0.0, 0.54, -0.97), Vector3(0.17, 0.12, 0.008), 0.003, {"rot": Basis(Vector3.RIGHT, 0.15)})
	# front: chrome leading-link fork, mudguard, handlebar cowl with lamp
	for s in [1.0, -1.0]:
		k.cyl("chrome", Vector3(s * 0.065, wr + 0.05, zf - 0.04), Vector3(s * 0.06, 0.86, 0.47), 0.018, 6)
		k.cyl("trim", Vector3(s * 0.065, wr, zf), Vector3(s * 0.065, wr + 0.06, zf - 0.08), 0.015, 5)
	for i in 6: # the front mudguard, curved over the tyre
		var a0 := deg_to_rad(30.0 + 21.0 * float(i))
		var a1 := a0 + deg_to_rad(21.0)
		var am := (a0 + a1) * 0.5
		var r := wr + 0.05
		k.rbox("paint", Vector3(0.0, wr + sin(am) * r, zf + cos(am) * r), Vector3(0.12, 0.012, r * deg_to_rad(22.0)), 0.005, {"rot": Basis(Vector3.RIGHT, -(am - PI * 0.5))})
	k.cyl("chrome", head, head + Vector3(0.0, 0.14, -0.05), 0.03, 6)
	k.rbox("paint", Vector3(0.0, 1.0, 0.44), Vector3(0.26, 0.12, 0.2), 0.05, {"sz": 0.8})
	k.rbox("paint2", Vector3(0.0, 1.07, 0.42), Vector3(0.2, 0.03, 0.16), 0.015)
	_round_lamp(k, "head", Vector3(0.0, 0.99, 0.545), Vector3.BACK, 0.06)
	for s in [1.0, -1.0]:
		k.cyl("chrome", Vector3(s * 0.12, 1.0, 0.42), Vector3(s * 0.3, 1.04, 0.32), 0.013, 6)
		k.cyl("rubber", Vector3(s * 0.26, 1.035, 0.33), Vector3(s * 0.37, 1.045, 0.3), 0.02, 8)
		k.cyl("chrome", Vector3(s * 0.25, 1.03, 0.4), Vector3(s * 0.3, 1.02, 0.47), 0.005, 4, false) # lever
		k.cyl("chrome", Vector3(s * 0.19, 1.03, 0.42), Vector3(s * 0.24, 1.26, 0.38), 0.006, 4, false) # mirror stalk
		k.lathe("chrome", Vector3(s * 0.24, 1.28, 0.38), Vector3.FORWARD, [Vector2(0.0, 0.0), Vector2(0.045, 0.0), Vector2(0.045, 0.012), Vector2(0.0, 0.016)], 10, false, Vector2(0.0, 1.0))
		k.rbox("accent", Vector3(s * 0.11, 0.99, 0.5), Vector3(0.04, 0.03, 0.03), 0.01, {"tint": Color(1.0, 0.6, 0.2)})
	var tail := _tail_mesh(mats, [[Vector3(0.0, 0.71, -0.995), Vector3(0.1, 0.05, 0.02)]])
	var wheels := [{"pos": Vector3(0.0, wr, zf), "side": 1.0, "steer": true, "size": "moto"}, {"pos": Vector3(0.0, wr, zr), "side": 1.0, "steer": false, "size": "moto"}]
	return {"mesh": k.commit(mats), "tail": tail, "wheels": wheels, "head": [Vector3(0.0, 0.99, 0.6)],
		"plates": [[Vector3(0.0, 0.54, -0.978), PI]], "seat": Vector3(0.0, 0.86, -0.14),
		"hull": [[Vector3(0.0, 0.8, 0.0), Vector3(0.62, 1.4, 1.95)]], "half_w": 0.36, "half_len": 1.0, "wheelbase": zf - zr, "wheel_r": wr}

extends RefCounted
# game/life/CropMeshes.gd — procedural garden plants (3c Task 2): rau muống,
# cải, bí ngô and lúa, each at growth stages 0..3, as real leaf / stem /
# fruit geometry (no alpha cards) coloured per vertex for
# shaders/realism_crop.gdshader.
#
# build(crop, stage, size, seed) returns an ArrayMesh in a bed-local frame:
# origin at the middle of the soil surface, +x along the bed (size.x), +z
# across it (size.y), y up. Surface "leaf" is the foliage (translucent,
# sways); surface "fruit" (pumpkins, flowers) is firmer and waxier. COLOR.a
# is the sway weight (0 at the roots and on fruit, 1 on leaf tips); UV.x runs
# across a blade (0.5 = midrib) and UV.y along it, UV (0, 0) = no veins.
# Deterministic for a given seed, so a reload regrows the same garden.

class Geo:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var col := PackedColorArray()
	var uv := PackedVector2Array()
	var idx := PackedInt32Array()

	func v(p: Vector3, n: Vector3, c: Color, t: Vector2) -> int:
		pos.append(p)
		nrm.append(n)
		col.append(c)
		uv.append(t)
		return pos.size() - 1

	func tri(a: int, b: int, c: int) -> void:
		idx.append(a)
		idx.append(b)
		idx.append(c)

	func quad(a: int, b: int, c: int, d: int) -> void:
		tri(a, b, c)
		tri(a, c, d)

	func commit(mesh: ArrayMesh, surface_name: String) -> void:
		if idx.is_empty():
			return
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = pos
		arrays[Mesh.ARRAY_NORMAL] = nrm
		arrays[Mesh.ARRAY_COLOR] = col
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = idx
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_name(mesh.get_surface_count() - 1, surface_name)


enum Shape { BLADE, ARROW, OBOVATE, OVAL }

var leaf := Geo.new()
var fruit := Geo.new()
var rng := RandomNumberGenerator.new()
var flex_h := 0.4 # height (m) at which the sway weight reaches 1


func build(crop: String, stage: int, size: Vector2, seed: int) -> ArrayMesh:
	leaf = Geo.new()
	fruit = Geo.new()
	rng.seed = hash([crop, stage, seed])
	stage = clampi(stage, 0, 3)
	match crop:
		"rau_muong":
			_rau_muong(stage, size)
		"cai":
			_cai(stage, size)
		"bi_ngo":
			_bi_ngo(stage, size)
		"lua":
			_lua(stage, size)
	var mesh := ArrayMesh.new()
	leaf.commit(mesh, "leaf")
	fruit.commit(mesh, "fruit")
	return mesh


func vertex_count() -> int:
	return leaf.pos.size() + fruit.pos.size()


# --- Primitives -------------------------------------------------------------

func _flex(p: Vector3, extra: float = 0.0) -> float:
	return clampf(pow(maxf(p.y, 0.0) / maxf(flex_h, 0.01), 1.5) + extra, 0.0, 1.0)


func _width(shape: int, t: float) -> float:
	match shape:
		Shape.BLADE:
			return (0.65 + 0.35 * minf(1.0, t * 6.0)) * pow(1.0 - t, 0.75)
		Shape.ARROW:
			# hastate: broad, squared-off base with short lobes, long taper
			if t < 0.16:
				return lerpf(0.72, 1.0, sin(t / 0.16 * PI * 0.5))
			return pow((1.0 - t) / 0.84, 1.05)
		Shape.OBOVATE:
			return pow(maxf(sin(PI * pow(t, 1.5)), 0.0), 0.55)
		Shape.OVAL:
			return pow(maxf(sin(PI * t), 0.0), 0.65)
	return 1.0


# A leaf blade grown along a spine that bends under its own weight. `dir` is
# the initial growth direction, `droop` how strongly the spine curls down
# (0 stiff .. ~2 hanging). The first `pet_frac` of the length is a narrow
# petiole in `pet_col`; the blade is shaded c0 (base) -> c1 (tip). `fold`
# lifts the edges (V-shaped cross-section).
func strip_leaf(g: Geo, base: Vector3, dir: Vector3, length: float, width: float, droop: float, shape: int, c0: Color, c1: Color, fold := 0.25, segs := 6, pet_frac := 0.0, pet_col := Color(), side_hint := Vector3.ZERO, wave := 0.0) -> void:
	var d := dir.normalized()
	var side := side_hint if side_hint.length_squared() > 0.0001 else d.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = Vector3.RIGHT
	side = (side - d * side.dot(d)).normalized()
	var flip := 1.0 if side.cross(d).y >= 0.0 else -1.0
	var p := base
	var step := length / float(segs)
	var prev: Array = []
	for i in segs + 1:
		var t := float(i) / float(segs)
		var n := side.cross(d).normalized() * flip
		var w: float
		var c: Color
		if pet_frac > 0.0 and t < pet_frac:
			w = width * 0.13
			c = pet_col
		else:
			var bt := (t - pet_frac) / (1.0 - pet_frac) if pet_frac > 0.0 else t
			w = width * _width(shape, bt)
			c = c0.lerp(c1, bt)
		var f := _flex(p, t * 0.35)
		var ca := Color(c.r, c.g, c.b, f)
		var lift := n * fold * w
		var wv := n * wave * w * sin(t * 17.0 + base.x * 40.0)
		var a := g.v(p - side * w + lift + wv, (n + side * fold).normalized(), ca, Vector2(0.0, t))
		var m := g.v(p, n, ca, Vector2(0.5, t))
		var b := g.v(p + side * w + lift - wv, (n - side * fold).normalized(), ca, Vector2(1.0, t))
		if not prev.is_empty():
			g.quad(prev[0], prev[1], m, a)
			g.quad(prev[1], prev[2], b, m)
		prev = [a, m, b]
		d = (d + Vector3.DOWN * droop * (1.0 / float(segs)) * 1.6).normalized()
		side = (side - d * side.dot(d)).normalized()
		p += d * step


func _frame(t: Vector3) -> Array:
	var ref := Vector3.UP if absf(t.y) < 0.95 else Vector3.RIGHT
	var a := t.cross(ref).normalized()
	var b := a.cross(t).normalized()
	return [a, b]


# A round stem through `pts` (radii per point), shaded c0 -> c1.
func tube(g: Geo, pts: Array, radii: Array, c0: Color, c1: Color, sides := 5, rigid := false) -> void:
	var n := pts.size()
	if n < 2:
		return
	var prev_ring: Array = []
	for i in n:
		var p: Vector3 = pts[i]
		var t: Vector3
		if i == 0:
			t = (pts[1] - pts[0])
		elif i == n - 1:
			t = (pts[i] - pts[i - 1])
		else:
			t = (pts[i + 1] - pts[i - 1])
		t = t.normalized()
		var fr := _frame(t)
		var r: float = radii[i]
		var c := c0.lerp(c1, float(i) / float(n - 1))
		var ca := Color(c.r, c.g, c.b, 0.0 if rigid else _flex(p))
		var ring: Array = []
		for s in sides + 1:
			var ang := TAU * float(s) / float(sides)
			var dirv: Vector3 = fr[0] * cos(ang) + fr[1] * sin(ang)
			ring.append(g.v(p + dirv * r, dirv, ca, Vector2.ZERO))
		if not prev_ring.is_empty():
			for s in sides:
				g.quad(prev_ring[s], prev_ring[s + 1], ring[s + 1], ring[s])
		prev_ring = ring


# A curve from `a` growing along `dir`, bending by `bend` (added per step).
func _curve(a: Vector3, dir: Vector3, length: float, bend: Vector3, steps: int) -> Array:
	var pts: Array = [a]
	var p := a
	var d := dir.normalized()
	for i in steps:
		d = (d + bend / float(steps)).normalized()
		p += d * (length / float(steps))
		pts.append(p)
	return pts


func _radii(n: int, r0: float, r1: float) -> Array:
	var out: Array = []
	for i in n:
		out.append(lerpf(r0, r1, float(i) / float(maxi(n - 1, 1))))
	return out


# A palmately lobed leaf (pumpkin): five rounded lobes around the petiole
# end, drooping at the rim like an umbrella. Veins run down each lobe.
func palm_leaf(g: Geo, centre: Vector3, fwd: Vector3, up: Vector3, radius: float, c0: Color, c1: Color, droop := 0.22) -> void:
	up = up.normalized()
	var side := up.cross(fwd).normalized()
	fwd = side.cross(up).normalized()
	var spans := [[-2.95, -1.77, 0.78], [-1.77, -0.59, 0.93], [-0.59, 0.59, 1.0], [0.59, 1.77, 0.93], [1.77, 2.95, 0.78]]
	var au := 5
	var rs := 4
	for lobe in spans:
		var a0: float = lobe[0]
		var a1: float = lobe[1]
		var sc: float = lobe[2]
		var grid: Array = []
		for j in rs + 1:
			var s := float(j) / float(rs)
			var row: Array = []
			for i in au + 1:
				var u := float(i) / float(au)
				var th := lerpf(a0, a1, u)
				var edge := radius * sc * (0.8 + 0.16 * pow(sin(PI * u), 1.4) + 0.07 * exp(-pow((u - 0.5) / 0.09, 2.0)))
				var r := s * edge
				var radial := fwd * cos(th) + side * sin(th)
				var rr := r / radius
				var h := -droop * radius * rr * rr + 0.035 * radius * sin(th * 11.0 + radius * 50.0) * s * s
				var p := centre + radial * r + up * h
				var nn := (up + radial * (2.0 * droop * rr)).normalized()
				var c := c0.lerp(c1, s)
				c = Color(c.r, c.g, c.b, _flex(p, 0.15 + s * 0.3))
				row.append(g.v(p, nn, c, Vector2(u, s * 0.9 + 0.05)))
			grid.append(row)
		for j in rs:
			for i in au:
				g.quad(grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i])


# A ribbed, slightly flattened pumpkin resting on the soil at `ground`.
func pumpkin(g: Geo, ground: Vector3, r: float, base_col: Color, yaw: float) -> void:
	var nu := 30
	var nv := 14
	var hgt := 0.66
	var centre := ground + Vector3(0.0, r * hgt * 0.92, 0.0)
	var f := func(th: float, ph: float) -> Vector3:
		var rib := pow(absf(sin(th * 5.0)), 0.45)
		var k := 0.88 + 0.12 * rib
		var y := -cos(ph) * r * hgt
		y *= 1.0 - 0.2 * pow(absf(cos(ph)), 10.0)
		return Vector3(sin(ph) * cos(th + yaw) * r * k, y, sin(ph) * sin(th + yaw) * r * k)
	var grid: Array = []
	for j in nv + 1:
		var ph := PI * float(j) / float(nv)
		var row: Array = []
		for i in nu + 1:
			var th := TAU * float(i) / float(nu)
			var p: Vector3 = f.call(th, ph)
			var e := 0.001
			var du: Vector3 = f.call(th + e, ph) - f.call(th - e, ph)
			var php := clampf(ph, 0.02, PI - 0.02)
			var dv: Vector3 = f.call(th, php + e) - f.call(th, php - e)
			var n := dv.cross(du).normalized()
			if n.dot(p) < 0.0:
				n = -n
			var rib := pow(absf(sin(th * 5.0)), 0.45)
			var mott := 0.93 + 0.07 * sin(th * 23.0 + ph * 7.0)
			var c: Color = base_col * (0.72 + 0.28 * rib) * mott
			c = c.lerp(Color(0.93, 0.66, 0.2), 0.25 * clampf(-cos(ph), 0.0, 1.0))
			row.append(g.v(centre + p, n, Color(c.r, c.g, c.b, 0.0), Vector2.ZERO))
		grid.append(row)
	for j in nv:
		for i in nu:
			g.quad(grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i])
	# the stalk: a short woody hook out of the top dimple
	var top := centre + Vector3(0.0, r * hgt * 0.8, 0.0)
	var pts := _curve(top - Vector3(0.0, 0.01, 0.0), Vector3(0.25, 1.0, 0.0).rotated(Vector3.UP, yaw), r * 0.45, Vector3(0.9, -0.6, 0.0).rotated(Vector3.UP, yaw), 4)
	tube(g, pts, _radii(pts.size(), r * 0.1, r * 0.07), Color(0.42, 0.4, 0.24), Color(0.52, 0.5, 0.3), 6, true)


# A yellow pumpkin flower: a trumpet of five flared petals on a pedicel.
func flower(g: Geo, base: Vector3, size: float) -> void:
	var pts := _curve(base, Vector3(0.1, 1.0, 0.05), size * 1.2, Vector3.ZERO, 2)
	tube(g, pts, _radii(pts.size(), 0.004, 0.003), Color(0.3, 0.45, 0.16), Color(0.36, 0.5, 0.18), 4, true)
	var top: Vector3 = pts[-1]
	for i in 5:
		var az := TAU * float(i) / 5.0 + rng.randf() * 0.2
		var out := Vector3(cos(az), 0.0, sin(az))
		var d := (out * 0.55 + Vector3.UP).normalized()
		strip_leaf(g, top, d, size, size * 0.3, 1.2, Shape.OVAL, Color(0.95, 0.62, 0.08), Color(0.99, 0.8, 0.22), 0.35, 4)


# One rice grain: a small husked spindle (one diamond, randomly turned).
func _grain(g: Geo, p: Vector3, d: Vector3, len_m: float, c: Color) -> void:
	var fr := _frame(d)
	var w := len_m * 0.3
	var spin := p.x * 91.0 + p.z * 57.0 # each grain turned differently, so the head reads from any side
	var side: Vector3 = fr[0] * cos(spin) + fr[1] * sin(spin)
	for s in [side]:
		var a := g.v(p, s.cross(d), c * 0.9, Vector2.ZERO)
		var b := g.v(p + d * len_m * 0.5 + s * w, s.cross(d), c, Vector2.ZERO)
		var e := g.v(p + d * len_m, s.cross(d), c * 1.05, Vector2.ZERO)
		var f := g.v(p + d * len_m * 0.5 - s * w, s.cross(d), c, Vector2.ZERO)
		g.quad(a, b, e, f)


# Scatter helpers: plant spots on a jittered grid inside the bed.
func _spots(size: Vector2, cols: int, rows: int, margin: Vector2, jitter: float) -> Array:
	var out: Array = []
	for j in rows:
		for i in cols:
			var x := lerpf(-size.x * 0.5 + margin.x, size.x * 0.5 - margin.x, (float(i) + 0.5) / float(cols))
			var z := lerpf(-size.y * 0.5 + margin.y, size.y * 0.5 - margin.y, (float(j) + 0.5) / float(rows))
			out.append(Vector3(x + rng.randf_range(-jitter, jitter), 0.0, z + rng.randf_range(-jitter, jitter)))
	return out


func _vary(c: Color, amount: float) -> Color:
	var k := 1.0 + rng.randf_range(-amount, amount)
	return Color(c.r * k, c.g * k * (1.0 + rng.randf_range(-amount, amount) * 0.3), c.b * k)


func _seedling(base: Vector3, h: float, leaf_len: float, leaf_w: float, stem_col: Color, leaf_col: Color) -> void:
	var lean := Vector3(rng.randf_range(-0.2, 0.2), 1.0, rng.randf_range(-0.2, 0.2))
	var pts := _curve(base - Vector3(0.0, 0.01, 0.0), lean, h + 0.01, Vector3(rng.randf_range(-0.2, 0.2), 0.0, 0.0), 3)
	tube(leaf, pts, _radii(pts.size(), 0.0018, 0.0014), stem_col, stem_col.lightened(0.1), 4)
	var top: Vector3 = pts[-1]
	var az := rng.randf() * TAU
	for k in 2:
		var out := Vector3(cos(az + PI * k), 0.0, sin(az + PI * k))
		strip_leaf(leaf, top, (out + Vector3.UP * 0.45).normalized(), leaf_len, leaf_w, 0.35, Shape.OVAL, _vary(leaf_col, 0.08), _vary(leaf_col.lightened(0.12), 0.08), 0.2, 4)


# --- Rau muống (water spinach): hollow, jointed stems in dense rows with
# long arrow-shaped leaves on short petioles. -----------------------------

func _rau_muong(stage: int, size: Vector2) -> void:
	flex_h = [0.05, 0.15, 0.28, 0.38][stage]
	var spots := _spots(size, 8, 3, Vector2(0.1, 0.1), 0.035)
	var stem_c := Color(0.56, 0.7, 0.36)
	var leaf_c0 := Color(0.2, 0.4, 0.12)
	var leaf_c1 := Color(0.27, 0.48, 0.15)
	for spot: Vector3 in spots:
		if stage == 0:
			for k in 2:
				var off := Vector3(rng.randf_range(-0.02, 0.02), 0.0, rng.randf_range(-0.02, 0.02))
				_seedling(spot + off, rng.randf_range(0.025, 0.04), 0.018, 0.006, stem_c, Color(0.36, 0.6, 0.2))
			continue
		var stems: int = [0, 2, 3, 4][stage]
		var height: float = [0.0, 0.09, 0.24, 0.36][stage]
		var nleaves: int = [0, 4, 6, 7][stage]
		var leaf_len: float = [0.0, 0.065, 0.1, 0.13][stage]
		for s in stems:
			var az := rng.randf() * TAU
			var out := Vector3(cos(az), 0.0, sin(az))
			var h := height * rng.randf_range(0.75, 1.15)
			var dir := (Vector3.UP + out * rng.randf_range(0.15, 0.5)).normalized()
			var pts := _curve(spot + out * 0.01 - Vector3(0.0, 0.01, 0.0), dir, h, out * rng.randf_range(0.1, 0.45) + Vector3(rng.randf_range(-0.1, 0.1), 0.0, rng.randf_range(-0.1, 0.1)), 6)
			var sc := _vary(stem_c, 0.08)
			tube(leaf, pts, _radii(pts.size(), 0.0045, 0.0028), sc.darkened(0.15).lerp(Color(0.55, 0.38, 0.35), 0.3), sc.lightened(0.08), 5)
			var phase := rng.randf() * TAU
			for i in nleaves:
				var t := lerpf(0.3, 0.97, float(i) / float(maxi(nleaves - 1, 1)))
				var fi := t * float(pts.size() - 1)
				var i0 := mini(int(fi), pts.size() - 2)
				var node: Vector3 = (pts[i0] as Vector3).lerp(pts[i0 + 1], fi - float(i0))
				var la := phase + float(i) * 2.4
				var lout := Vector3(cos(la), 0.0, sin(la))
				var up_k := lerpf(0.5, 1.4, t) # the young top leaves stand up
				var ldir := (lout + Vector3.UP * up_k).normalized()
				var pet := node + ldir * 0.018
				tube(leaf, [node, pet], [0.0016, 0.0014], sc, sc, 3)
				var ll := leaf_len * rng.randf_range(0.8, 1.15) * lerpf(1.0, 0.7, t * t)
				strip_leaf(leaf, pet, ldir, ll, ll * 0.23, lerpf(0.9, 0.3, t), Shape.ARROW, _vary(leaf_c0, 0.1), _vary(leaf_c1, 0.1), 0.18, 6)
			# the folded shoot tip
			var tip: Vector3 = pts[-1]
			strip_leaf(leaf, tip, (dir + Vector3.UP).normalized(), leaf_len * 0.55, leaf_len * 0.08, 0.1, Shape.ARROW, leaf_c1.lightened(0.1), leaf_c1.lightened(0.18), 0.5, 4)


# --- Cải (mustard greens): an upright rosette of broad, bright, crinkly
# leaves on pale fleshy petioles; bigger and brighter every stage. ---------

func _cai(stage: int, size: Vector2) -> void:
	flex_h = [0.04, 0.1, 0.18, 0.26][stage]
	var spots := _spots(size, 5, 2, Vector2(0.12, 0.2), 0.03)
	var pet_c := Color(0.68, 0.78, 0.52)
	var blade: Color = [Color(0.2, 0.38, 0.12), Color(0.24, 0.44, 0.14), Color(0.28, 0.5, 0.16), Color(0.32, 0.56, 0.19)][stage]
	var tip_c: Color = blade.lightened(0.12)
	for spot: Vector3 in spots:
		if stage == 0:
			_seedling(spot, 0.025, 0.014, 0.008, Color(0.5, 0.6, 0.36), blade)
			continue
		var n: int = [0, 5, 8, 12][stage]
		var lmax: float = [0.0, 0.085, 0.16, 0.22][stage]
		var phase := rng.randf() * TAU
		for i in n:
			var k := float(i) / float(maxi(n - 1, 1)) # 0 outer/oldest .. 1 inner/youngest
			var az := phase + float(i) * 2.39996 + rng.randf_range(-0.15, 0.15)
			var out := Vector3(cos(az), 0.0, sin(az))
			var elev := lerpf(0.7, 1.4, k) + rng.randf_range(-0.1, 0.1) # radians above horizontal
			var dir := (out * cos(elev) + Vector3.UP * sin(elev)).normalized()
			var ll := lmax * lerpf(1.0, 0.55, k) * rng.randf_range(0.9, 1.1)
			var base := spot + out * 0.006 - Vector3(0.0, 0.005, 0.0)
			strip_leaf(leaf, base, dir, ll, ll * 0.3, lerpf(0.95, 0.35, k), Shape.OBOVATE, _vary(blade, 0.07), _vary(tip_c, 0.07), lerpf(0.22, 0.45, k), 9, 0.3, _vary(pet_c, 0.05), Vector3.ZERO, 0.22)


# --- Bí ngô (pumpkin): creeping vines with big lobed leaves on long
# petioles; yellow flowers, then an orange pumpkin on the soil. ------------

func _bi_ngo(stage: int, size: Vector2) -> void:
	flex_h = 0.32
	var plants := [Vector3(-0.45, 0.0, -0.08), Vector3(0.42, 0.0, 0.1)]
	var vine_c := Color(0.36, 0.5, 0.18)
	var leaf_c0 := Color(0.15, 0.28, 0.08)
	var leaf_c1 := Color(0.21, 0.37, 0.11)
	var pet_c := Color(0.45, 0.58, 0.27)
	var plant_i := 0
	for base: Vector3 in plants:
		base += Vector3(rng.randf_range(-0.04, 0.04), 0.0, rng.randf_range(-0.04, 0.04))
		if stage == 0:
			_seedling(base, 0.045, 0.04, 0.017, Color(0.5, 0.62, 0.3), Color(0.3, 0.52, 0.17))
			palm_leaf(leaf, base + Vector3(0.0, 0.055, 0.0), Vector3(1, 0, 0), Vector3(0.2, 1.0, 0.0), 0.022, leaf_c0, leaf_c1, 0.1)
			continue
		var vines: int = [0, 1, 2, 2][stage]
		for vi in vines:
			var heading := (0.0 if plant_i == 0 else PI) + (0.0 if vi == 0 else (PI * 0.62 if plant_i == 0 else -PI * 0.62)) + rng.randf_range(-0.3, 0.3)
			var vlen: float = [0.0, 0.25, 0.55, 0.72][stage] * (1.0 if vi == 0 else 0.6)
			var steps := 10
			var pts: Array = [base + Vector3(0.0, 0.01, 0.0)]
			var p := base
			var hd := heading
			for s in steps:
				hd += rng.randf_range(-0.25, 0.25)
				var nx := p + Vector3(cos(hd), 0.0, sin(hd)) * (vlen / float(steps))
				nx.x = clampf(nx.x, -size.x * 0.5 + 0.06, size.x * 0.5 - 0.06)
				nx.z = clampf(nx.z, -size.y * 0.5 + 0.06, size.y * 0.5 - 0.06)
				nx.y = 0.012 + 0.006 * sin(float(s) * 1.7)
				p = nx
				pts.append(p)
			tube(leaf, pts, _radii(pts.size(), 0.007, 0.004), vine_c.darkened(0.1), vine_c, 5)
			# the ripe pumpkin sits on the soil to one side of the vine, in the
			# open: leaves on that side turn away so it isn't buried
			var has_pp := stage == 3 and vi == 0 and plant_i == 0
			var pp := Vector3.ZERO
			if has_pp:
				var pnode: Vector3 = pts[int(pts.size() * 0.75)]
				var zs := -1.0 if pnode.z > 0.0 else 1.0
				pp = Vector3(clampf(pnode.x, -0.5, 0.5), 0.0, clampf(pnode.z + zs * 0.26, -0.24, 0.24))
				pumpkin(fruit, pp, 0.14, Color(0.92, 0.5, 0.12), rng.randf() * TAU)
			var nl: int = [0, 3, 7, 10][stage] if vi == 0 else [0, 0, 4, 6][stage]
			var rleaf: float = [0.0, 0.08, 0.13, 0.17][stage]
			var ph_h: float = [0.0, 0.12, 0.2, 0.26][stage]
			for li in nl:
				var t := (float(li) + 0.6) / float(nl)
				var node: Vector3 = pts[int(t * float(pts.size() - 1))]
				var lside := Vector3(-sin(hd), 0.0, cos(hd)) * (1.0 if li % 2 == 0 else -1.0)
				if has_pp:
					var to_pp := Vector3(pp.x - node.x, 0.0, pp.z - node.z)
					if to_pp.length() < 0.5 and lside.dot(to_pp) > 0.0:
						lside = -lside
				var ph := ph_h * rng.randf_range(0.75, 1.15) * lerpf(1.0, 0.75, t)
				var top := node + lside * 0.05 + Vector3(0.0, ph, 0.0)
				var ppts := _curve(node, (Vector3.UP * 1.6 + lside).normalized(), ph * 1.05, lside * 0.4 + Vector3(0.0, -0.3, 0.0), 4)
				top = ppts[-1]
				tube(leaf, ppts, _radii(ppts.size(), 0.0045, 0.0032), pet_c.darkened(0.1), pet_c, 4)
				var fwd := (lside + Vector3(cos(hd), 0.0, sin(hd)) * 0.4).normalized()
				var upv := (Vector3.UP * 1.3 + fwd * 0.55 + Vector3(rng.randf_range(-0.2, 0.2), 0.0, rng.randf_range(-0.2, 0.2))).normalized()
				palm_leaf(leaf, top, fwd, upv, rleaf * rng.randf_range(0.8, 1.15) * lerpf(1.0, 0.7, t), _vary(leaf_c0, 0.08), _vary(leaf_c1, 0.08), 0.2)
			if stage >= 2 and vi == 0:
				var fnode: Vector3 = pts[int(pts.size() * 0.55)]
				flower(fruit, fnode + Vector3(0.03, 0.0, 0.03), 0.045)
		plant_i += 1


# --- Lúa (rice): hills of tillers set out in rows in the flooded paddy;
# green blades that turn golden, with heavy drooping panicles at stage 3. --

func _lua(stage: int, size: Vector2) -> void:
	flex_h = [0.12, 0.3, 0.62, 0.8][stage]
	var n := 9
	var spots := _spots(size, n, n, Vector2(0.14, 0.14), 0.02)
	var ripe := stage == 3
	var blade_lo: Color = Color(0.6, 0.56, 0.26) if ripe else [Color(0.42, 0.64, 0.24), Color(0.36, 0.58, 0.2), Color(0.3, 0.52, 0.16)][mini(stage, 2)]
	var blade_hi: Color = Color(0.8, 0.66, 0.3) if ripe else blade_lo.lightened(0.14)
	var culm_c: Color = Color(0.74, 0.64, 0.32) if ripe else blade_lo.lightened(0.05)
	var grain_c := Color(0.86, 0.68, 0.28)
	for spot: Vector3 in spots:
		# Ripe hills carry fewer, heavier stalks (final fix M-rice: the ripe
		# paddy was 131k vertices, a 0.2 s hitch); the drooping heads fill in.
		var tillers: int = [3, 5, 8, 5][stage]
		var culm_h: float = [0.06, 0.1, 0.28, 0.5][stage]
		var blade_len: float = [0.12, 0.24, 0.42, 0.38][stage]
		var blade_w: float = [0.0028, 0.0045, 0.0065, 0.006][stage]
		var phase := rng.randf() * TAU
		for ti in tillers:
			var az := phase + float(ti) * 2.4 + rng.randf_range(-0.3, 0.3)
			var out := Vector3(cos(az), 0.0, sin(az))
			var lean := rng.randf_range(0.08, 0.28) * (1.4 if ripe else 1.0)
			var dir := (Vector3.UP + out * lean).normalized()
			var h := culm_h * rng.randf_range(0.85, 1.1)
			var culm := _curve(spot + out * 0.008 - Vector3(0.0, 0.03, 0.0), dir, h + 0.03, out * (0.25 if ripe else 0.05), 3 if ripe else 4)
			tube(leaf, culm, _radii(culm.size(), 0.0028, 0.0018), culm_c.darkened(0.2), culm_c, 3 if ripe else 4)
			var top: Vector3 = culm[-1]
			var blades := (2 if ripe else 3) if stage > 0 else 2
			var bsegs := 4 if ripe else 5
			for bi in blades:
				var bt := float(bi) / float(blades)
				var anchor: Vector3 = (culm[1] as Vector3).lerp(top, bt)
				var bout := out.rotated(Vector3.UP, rng.randf_range(-0.7, 0.7))
				var bdir := (Vector3.UP * rng.randf_range(1.8, 3.6) + bout).normalized()
				var bl := blade_len * rng.randf_range(0.8, 1.15) * (0.75 if bi == blades - 1 and ripe else 1.0)
				var lo := blade_lo
				var hi := blade_hi
				if ripe and rng.randf() < 0.35:
					lo = Color(0.52, 0.52, 0.22) # a few blades still a little green
				strip_leaf(leaf, anchor, bdir, bl, blade_w * (1.6 if ripe else 1.0), rng.randf_range(0.35, 0.85), Shape.BLADE, _vary(lo, 0.08), _vary(hi, 0.08), 0.12, bsegs)
			if ripe:
				_panicle(top, out, rng.randf_range(0.24, 0.3), grain_c)


# The ripe head: the neck keeps rising a little, then arches over and hangs,
# with short branchlets of golden grains along its outer half.
func _panicle(top: Vector3, out: Vector3, length: float, grain_c: Color) -> void:
	var pts: Array = [top]
	var p := top
	var d := (Vector3.UP + out * 0.35).normalized()
	var steps := 5
	for i in steps:
		var t := float(i + 1) / float(steps)
		d = (d + (out * 0.55 + Vector3.DOWN * 0.9) * (0.45 * t)).normalized()
		p += d * (length / float(steps))
		pts.append(p)
	tube(leaf, pts, _radii(pts.size(), 0.0022, 0.0032), Color(0.7, 0.62, 0.3), Color(0.86, 0.7, 0.32), 3) # thickening into the grain-laden head
	for i in range(2, pts.size()):
		var a: Vector3 = pts[i - 1]
		var b: Vector3 = pts[i]
		var ax := (b - a).normalized()
		var fr := _frame(ax)
		for k in 3:
			var q := a.lerp(b, (float(k) + 0.5) / 3.0)
			var ang := float(i * 3 + k) * 2.1
			var off: Vector3 = fr[0] * cos(ang) + fr[1] * sin(ang)
			var gd := (ax + off * 0.4 + Vector3.DOWN * 0.25).normalized()
			var gc := _vary(grain_c, 0.1)
			_grain(leaf, q + off * 0.004, gd, 0.018, Color(gc.r, gc.g, gc.b, _flex(q)))

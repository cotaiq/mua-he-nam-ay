extends RefCounted
# game/life/activities/paintball/PaintballField.gd — builds Chiến khu dinh thự,
# the paintball field round the abandoned manor, from paintball_arena.json:
# earth banks (the fort's ramparts, the trench's berms, the fire step), the
# mound in the middle, sandbag walls and rings, the bamboo watchtower with its
# stair, the bamboo hut, the wrecked jeep, the broken ox cart, bamboo fences,
# Meshy haystacks and water jars (YardProps), window benches in the manor;
# then the net with its gate, cloth team flags, bunting, old paint on the
# walls and the scoreboard. Everything solid is a StaticBody3D on layer 1
# (the player, the bots, the paint and the sight lines all meet it, and
# FootIK's rays see it); the bots' navmesh is baked from the same colliders
# (PaintballNav). Positions are world x, z of the layout, moved with the
# arena's origin (arena.wpos).

const PaintballMeshes = preload("res://game/life/activities/paintball/PaintballMeshes.gd")
const ClothFlag = preload("res://game/world/ClothFlag.gd")
const R = preload("res://Realism.gd")

const TEAM := PaintballMeshes.TEAM
const BAG := Vector3(0.52, 0.165, 0.28) # one sandbag, m

var arena
var game
var root: Node3D
var grass_rects: Array = [] # Rect2 (world xz) the realism grass must keep off
var score_labels: Array = [] # Label3D on the scoreboard: [title, score, clock]
var _mats := {}
var _bag_mesh: Mesh
var rng := RandomNumberGenerator.new()


func _init(a) -> void:
	arena = a
	game = a.game
	root = Node3D.new()
	root.name = "Field"
	a.add_child(root)
	rng.seed = 4407


func build(layout: Dictionary) -> void:
	for s in layout.get("structures", []):
		match str(s.get("type", "")):
			"berm":
				berm(_v2(s.a), _v2(s.b), float(s.h), float(s.top), float(s.base))
			"step":
				berm(_v2(s.a), _v2(s.b), float(s.h), float(s.top), float(s.base), true)
			"mound":
				mound(_v2(s.c), float(s.h), float(s.top_r), float(s.base_r))
			"sandbags":
				if s.has("arc"):
					sandbag_arc(_v2(s.arc), float(s.r), float(s.from), float(s.to), float(s.h), float(s.get("y", 0.0)))
				else:
					sandbags(_v2(s.a), _v2(s.b), float(s.h), float(s.get("y", 0.0)))
			"fence":
				fence(_v2(s.a), _v2(s.b), float(s.get("h", 1.5)))
			"tower":
				tower(_v2(s.c))
			"hut":
				hut(_v2(s.c), float(s.get("yaw", 0.0)))
			"jeep":
				jeep(_v2(s.c), float(s.get("yaw", 0.0)))
			"cart":
				cart(_v2(s.c), float(s.get("yaw", 0.0)))
			"prop":
				prop(str(s.kind), _v2(s.c), float(s.get("yaw", 0.0)))
			"bench":
				bench(_v2(s.c), float(s.get("yaw", 0.0)), float(s.get("y", 0.0)))
	_net(layout)
	_decor(layout)
	var rl = game.get("realism") if game != null else null
	if rl != null and rl.get("grass") != null and "exclusions" in rl.grass:
		for r in grass_rects:
			rl.grass.exclusions.append(r)


# --- helpers -------------------------------------------------------------------

func _v2(a) -> Vector2:
	return Vector2(float(a[0]), float(a[1]))


func _w(p: Vector2, y := 0.0) -> Vector3:
	return arena.wpos(p.x, p.y, y)


func mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var p := {}
	match key:
		"sandbag": p = {"base": Color(0.5, 0.4, 0.26), "top": R.FABRIC, "side": R.FABRIC, "tint": 1.0, "rough": 1.0, "normal": 1.6, "tile": 0.45}
		"bamboo": p = {"base": Color(0.67, 0.6, 0.34), "top": R.WOOD, "side": R.WOOD, "tint": 0.7, "rough": 0.75, "tile": 0.6}
		"bamboo_old": p = {"base": Color(0.5, 0.45, 0.3), "top": R.WOOD, "side": R.WOOD, "tint": 0.75, "rough": 0.9, "tile": 0.6}
		"weave": p = {"base": Color(0.62, 0.53, 0.32), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.85, "rough": 1.0, "tile": 0.5, "normal": 1.6}
		"thatch": p = {"base": Color(0.52, 0.43, 0.27), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.95, "rough": 1.0, "tile": 0.7, "normal": 2.0}
		"wood": p = {"base": Color(0.38, 0.28, 0.18), "top": R.WOOD, "side": R.WOOD, "tint": 0.85, "rough": 0.95}
		"plank": p = {"base": Color(0.5, 0.38, 0.25), "top": R.WOOD, "side": R.WOOD, "tint": 0.85, "rough": 0.9}
		"olive": p = {"base": Color(0.3, 0.33, 0.2), "top": R.METAL, "side": R.METAL, "tint": 0.9, "rough": 0.75, "metal": 0.35, "grime": 0.7}
		"rust": p = {"base": Color(0.38, 0.22, 0.12), "top": R.METAL, "side": R.METAL, "tint": 0.9, "rough": 0.9, "metal": 0.25, "grime": 0.6}
		"rubber": p = {"base": Color(0.07, 0.07, 0.07), "top": R.CONCRETE, "side": R.CONCRETE, "tint": 0.4, "rough": 0.95}
		"board": p = {"base": Color(0.18, 0.22, 0.17), "top": R.PAINT, "side": R.PAINT, "tint": 0.9, "rough": 0.85}
		"rope": p = {"base": Color(0.7, 0.62, 0.45), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.9}
		_: p = {"base": Color(0.5, 0.5, 0.5), "top": R.CONCRETE, "side": R.CONCRETE}
	var m: Material
	var rl = game.get("realism") if game != null else null
	if rl != null and rl.get("albedo_layers") != null:
		m = rl._surface(p)
	else:
		var sm := StandardMaterial3D.new()
		sm.albedo_color = p.base
		sm.roughness = float(p.get("rough", 0.9))
		m = sm
	_mats[key] = m
	return m


func earth_mat() -> Material:
	if _mats.has("earth"):
		return _mats.earth
	var m: Material
	var rl = game.get("realism") if game != null else null
	if rl != null and rl.get("albedo_layers") != null:
		var sm := ShaderMaterial.new()
		sm.shader = load("res://shaders/field_dirt.gdshader")
		sm.set_shader_parameter("albedo_layers", rl.albedo_layers)
		sm.set_shader_parameter("pack_layers", rl.pack_layers)
		sm.set_shader_parameter("noise_tex", rl.noise_tex)
		sm.set_shader_parameter("earth_color", Color(0.6, 0.47, 0.33))
		sm.set_shader_parameter("packed_color", Color(0.5, 0.39, 0.27))
		m = sm
	else:
		var st := StandardMaterial3D.new()
		st.albedo_color = Color(0.55, 0.43, 0.3)
		st.roughness = 1.0
		m = st
	_mats.earth = m
	return m


func _body(shape: Shape3D, xf: Transform3D, parent: Node3D = null) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1
	b.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = shape
	b.add_child(cs)
	(parent if parent != null else root).add_child(b)
	b.global_transform = xf
	return b


func box_body(size: Vector3, xf: Transform3D) -> StaticBody3D:
	var bs := BoxShape3D.new()
	bs.size = size
	return _body(bs, xf)


func box(size: Vector3, xf: Transform3D, m: Material, collide := true, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	mi.global_transform = xf
	if collide:
		box_body(size, xf)
	return mi


func cyl(r: float, h: float, xf: Transform3D, m: Material, segs := 10) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r * 1.05
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	mi.mesh = c
	mi.material_override = m
	root.add_child(mi)
	mi.global_transform = xf
	return mi


# A bamboo culm between two points (with the node rings drawn as a slightly
# darker band every 0.35 m would cost too much; the material's grain does).
func culm(a: Vector3, b: Vector3, r: float, m: Material) -> MeshInstance3D:
	var d := b - a
	var up := d.normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var basis := Basis(side, up, side.cross(up))
	return cyl(r, d.length(), Transform3D(basis, (a + b) * 0.5), m, 8)


func _rect_of(points: Array, pad := 0.3) -> Rect2:
	var r := Rect2(Vector2((points[0] as Vector3).x, (points[0] as Vector3).z), Vector2.ZERO)
	for p in points:
		r = r.expand(Vector2(p.x, p.z))
	return r.grow(pad)


# --- earth -----------------------------------------------------------------------

# An earth bank from a to b: a rounded profile `h` high, `top` wide on its
# crown, `base` wide at its foot, its ends sloping down like the sides. Drawn
# and collided with the same triangles; its foot sinks a little into the
# ground so no gap shows. step = a fire step (flatter, packed earth).
func berm(a: Vector2, b: Vector2, h: float, top: float, base: float, step := false) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.01:
		return
	var dir := d / length
	var nrm := Vector2(-dir.y, dir.x)
	var run := (base - top) * 0.5
	var nu := maxi(3, ceili((length + run * 2.0) / 0.7))
	var nw := 10
	var grid: Array = []
	for i in nu + 1:
		var u := -run + (length + run * 2.0) * float(i) / float(nu)
		var row: Array = []
		for j in nw + 1:
			var w := lerpf(-base * 0.5, base * 0.5, float(j) / float(nw))
			# a rounded bank; a fire step is a plain ramp (its slope must stay
			# walkable all the way up)
			var fw := 1.0 - smoothstep(top * 0.5, base * 0.5, absf(w))
			var past := maxf(-u, u - length)
			var fu := 1.0 - smoothstep(0.0, maxf(run, 0.01), past)
			if step:
				fw = 1.0 - clampf((absf(w) - top * 0.5) / maxf(run, 0.01), 0.0, 1.0)
				fu = 1.0 - clampf(past / maxf(run, 0.01), 0.0, 1.0)
			var k := fw * fu
			var p2 := a + dir * u + nrm * w
			var bump := 0.0 if step else (_noise(p2) - 0.5) * 0.12 * h * k
			var hh := h * k + bump
			var wp := _w(p2, maxf(hh, 0.0) - (0.07 if k < 0.02 else 0.0))
			row.append([wp, Color(0.55 + 0.45 * k, 0.55 if step else 0.18, 0.0)])
		grid.append(row)
	_earth_mesh(grid, "Berm" if not step else "FireStep")


# The mound in the middle: a flat top (the hill ring) and gentle sides.
func mound(c: Vector2, h: float, top_r: float, base_r: float) -> void:
	var rings := 14
	var segs := 40
	var grid: Array = []
	for i in rings + 1:
		var r := base_r * float(i) / float(rings)
		var row: Array = []
		for j in segs + 1:
			var ang := TAU * float(j % segs) / float(segs)
			var p2 := c + Vector2(cos(ang), sin(ang)) * r
			var k := 1.0 - smoothstep(top_r, base_r, r)
			var hh := h * k + (_noise(p2) - 0.5) * 0.1 * (k * (1.0 - k) * 4.0)
			var wp := _w(p2, maxf(hh, 0.0) - (0.07 if k < 0.02 else 0.0))
			row.append([wp, Color(0.55 + 0.45 * k, 0.45 * smoothstep(top_r + 0.5, 0.0, r) + 0.15, 0.0)])
		grid.append(row)
	# rows run outward: the grid's first row is the centre point, every column
	_earth_mesh(grid, "Mound", true)


func _noise(p: Vector2) -> float:
	return 0.5 + 0.25 * sin(p.x * 1.7 + p.y * 0.6) * cos(p.y * 1.3 - p.x * 0.4) + 0.25 * sin(p.x * 3.1 - p.y * 2.3)


func _earth_mesh(grid: Array, nm: String, radial := false) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	var pts: Array = []
	for i in grid.size() - 1:
		for j in (grid[i] as Array).size() - 1:
			var q := [grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]]
			for tri in [[0, 1, 2], [0, 2, 3]]:
				var v: Array = [q[tri[0]], q[tri[1]], q[tri[2]]]
				if (v[0][0] as Vector3).is_equal_approx(v[1][0]) or (v[1][0] as Vector3).is_equal_approx(v[2][0]) or (v[0][0] as Vector3).is_equal_approx(v[2][0]):
					continue
				# Godot's front faces wind clockwise seen from outside: keep the
				# face normal pointing up
				var n: Vector3 = ((v[1][0] as Vector3) - v[0][0]).cross((v[2][0] as Vector3) - v[0][0])
				if n.y > 0.0:
					v = [v[0], v[2], v[1]]
				for e in v:
					st.set_color(e[1])
					st.add_vertex(e[0])
					faces.append(e[0])
				pts.append(v[0][0])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = st.commit()
	mi.material_override = earth_mat()
	root.add_child(mi)
	var cs := ConcavePolygonShape3D.new()
	cs.set_faces(faces)
	_body(cs, Transform3D.IDENTITY)
	grass_rects.append(_rect_of(pts, 0.2))


# --- sandbags ----------------------------------------------------------------------

# One sandbag: a stuffed pillow, its long side along x (BAG), flattened where
# it sits.
func _bag() -> Mesh:
	if _bag_mesh != null:
		return _bag_mesh
	var cap := CapsuleMesh.new()
	cap.radius = 0.5
	cap.height = 2.0
	cap.radial_segments = 10
	cap.rings = 4
	var arr := cap.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var h := BAG * 0.5
	for i in v.size():
		var q := v[i]
		var y := q.x * 2.0 * h.y
		# (x, y, z) -> (y, x, -z): a swap and a mirror, so the faces keep their winding
		v[i] = Vector3(q.y * h.x, maxf(y, -h.y * 0.75), -q.z * 2.0 * h.z)
		n[i] = Vector3(n[i].y / h.x, n[i].x / (2.0 * h.y), -n[i].z / (2.0 * h.z)).normalized()
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TANGENT] = null
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_bag_mesh = m
	return m


# A wall of sandbags from a to b, `h` high, standing on `y` (over the ground).
func sandbags(a: Vector2, b: Vector2, h: float, y := 0.0) -> void:
	_bag_line([a, b], h, y)


func sandbag_arc(c: Vector2, r: float, from_deg: float, to_deg: float, h: float, y := 0.0) -> void:
	var pts: Array = []
	var n := maxi(2, ceili(absf(to_deg - from_deg) / 15.0))
	for i in n + 1:
		var ang := deg_to_rad(lerpf(from_deg, to_deg, float(i) / float(n)))
		pts.append(c + Vector2(cos(ang), sin(ang)) * r)
	_bag_line(pts, h, y)


func _bag_line(pts: Array, h: float, y: float) -> void:
	var rows := maxi(1, roundi(h / (BAG.y * 0.97)))
	var xfs: Array = []
	for k in pts.size() - 1:
		var a: Vector2 = pts[k]
		var b: Vector2 = pts[k + 1]
		var d := b - a
		var length := d.length()
		if length < 0.05:
			continue
		var dir := d / length
		var yaw := atan2(dir.x, dir.y)
		var basis := Basis(Vector3.UP, yaw - PI * 0.5) # the bag's long side along the wall
		for r in rows:
			var off := (BAG.x * 0.5) if r % 2 == 1 else 0.0
			var n := maxi(1, ceili((length - off) / (BAG.x * 0.92)))
			for i in n:
				var u := off + (float(i) + 0.5) * (length - off) / float(n)
				var p2 := a + dir * u + Vector2(-dir.y, dir.x) * rng.randf_range(-0.03, 0.03)
				var base := _w(p2, y)
				var jitter := Basis(Vector3.UP, rng.randf_range(-0.12, 0.12)).rotated(dir.x * Vector3.FORWARD + dir.y * Vector3.RIGHT, rng.randf_range(-0.06, 0.06))
				var sc := Vector3(rng.randf_range(0.92, 1.05), rng.randf_range(0.9, 1.08), rng.randf_range(0.95, 1.05))
				xfs.append(Transform3D((jitter * basis).scaled_local(sc), base + Vector3(0.0, BAG.y * 0.4 + float(r) * BAG.y * 0.93, 0.0)))
		# the wall's collider: one box per straight piece
		var mid := (a + b) * 0.5
		var top := float(rows) * BAG.y * 0.93 + 0.03
		box_body(Vector3(BAG.z + 0.06, top, length + 0.1), Transform3D(Basis(Vector3.UP, yaw), _w(mid, y + top * 0.5)))
		grass_rects.append(_rect_of([_w(a), _w(b)], 0.35))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _bag()
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Sandbags"
	mmi.multimesh = mm
	mmi.material_override = mat("sandbag")
	root.add_child(mmi)


# --- bamboo ------------------------------------------------------------------------

# A bamboo fence from a to b: close-set culms on two rails, posts every 1.5 m.
func fence(a: Vector2, b: Vector2, h: float) -> void:
	var d := b - a
	var length := d.length()
	var dir := d / length
	var yaw := atan2(dir.x, dir.y)
	var xfs: Array = []
	var n := int(length / 0.085)
	for i in n:
		var p2 := a + dir * ((float(i) + 0.5) * length / float(n))
		var hh := h * rng.randf_range(0.93, 1.04)
		var base := _w(p2, 0.0)
		xfs.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, hh, 1.0)), base + Vector3(0.0, hh * 0.5, 0.0)))
	var c := CylinderMesh.new()
	c.top_radius = 0.036
	c.bottom_radius = 0.04
	c.height = 1.0
	c.radial_segments = 7
	c.rings = 1
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = c
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "BambooFence"
	mmi.multimesh = mm
	mmi.material_override = mat("bamboo_old")
	root.add_child(mmi)
	var side := Vector3(-dir.y, 0.0, dir.x) * 0.06
	for ry in [0.35, h - 0.3]:
		for s in [-1.0, 1.0]:
			culm(_w(a, ry) + side * s, _w(b, ry) + side * s, 0.03, mat("bamboo"))
	var np := maxi(2, ceili(length / 1.5) + 1)
	for i in np:
		var p2 := a + dir * (length * float(i) / float(np - 1))
		culm(_w(p2, -0.05), _w(p2, h + 0.12), 0.055, mat("bamboo"))
	box_body(Vector3(0.14, h, length), Transform3D(Basis(Vector3.UP, yaw), _w((a + b) * 0.5, h * 0.5)))
	grass_rects.append(_rect_of([_w(a), _w(b)], 0.2))


# A woven bamboo panel (half wall, railing): a frame of culms and a mat.
func panel(a: Vector3, b: Vector3, h: float) -> void:
	var d := b - a
	d.y = 0.0
	var length := d.length()
	if length < 0.05:
		return
	var yaw := atan2(d.x, d.z)
	var basis := Basis(Vector3.UP, yaw)
	box(Vector3(0.05, h, length), Transform3D(basis, (a + b) * 0.5 + Vector3(0.0, h * 0.5, 0.0)), mat("weave"), true)
	culm(a + Vector3(0.0, h, 0.0), b + Vector3(0.0, h, 0.0), 0.035, mat("bamboo"))


# Thatch on a gable over the rect (centre c, half extents hx along x, hz along
# z), eaves at y0, ridge at y1, the ridge along x.
func thatch(c: Vector3, hx: float, hz: float, y0: float, y1: float) -> void:
	var rise := y1 - y0
	var slope := sqrt(hz * hz + rise * rise)
	var ang := atan2(rise, hz)
	for s in [-1.0, 1.0]:
		var basis := Basis(Vector3.RIGHT, ang * s)
		var mi := box(Vector3(hx * 2.0, 0.14, slope + 0.1), Transform3D(basis, c + Vector3(0.0, (y0 + y1) * 0.5, hz * 0.5 * s)), mat("thatch"), false)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	culm(c + Vector3(-hx, y1 + 0.03, 0.0), c + Vector3(hx, y1 + 0.03, 0.0), 0.06, mat("bamboo_old"))


# The red team's watchtower: a platform 2.4 m up on bamboo posts (tầng trên),
# woven half walls round it and round the ground floor under it, a thatched
# roof, a stair 28 degrees up its west side from the south.
func tower(c: Vector2) -> void:
	var hx := 2.15
	var hz := 1.9
	var deck := 2.4
	var cx := _w(c, 0.0)
	var p := func(dx: float, dz: float, y: float) -> Vector3: return arena.wpos(c.x + dx, c.y + dz, y)
	# posts: corners and the middles of the long sides, up to the roof
	for dx in [-hx + 0.08, 0.0, hx - 0.08]:
		for dz in [-hz + 0.08, hz - 0.08]:
			culm(p.call(dx, dz, -0.1), p.call(dx, dz, 4.35), 0.085, mat("bamboo_old"))
			box_body(Vector3(0.17, 4.4, 0.17), Transform3D(Basis(), p.call(dx, dz, 2.2)))
	# the deck: planks on bearers
	box(Vector3(hx * 2.0, 0.12, hz * 2.0), Transform3D(Basis(), p.call(0.0, 0.0, deck - 0.06)), mat("plank"), true)
	for dz in [-hz + 0.3, 0.0, hz - 0.3]:
		culm(p.call(-hx, dz, deck - 0.17), p.call(hx, dz, deck - 0.17), 0.06, mat("bamboo"))
	# half walls round the deck (the stair comes up at the south-west corner)
	var rail := 0.95
	panel(p.call(-hx, hz, deck), p.call(hx, hz, deck), rail)
	panel(p.call(hx, -hz, deck), p.call(hx, hz, deck), rail)
	panel(p.call(-hx, -hz, deck), p.call(-hx, hz, deck), rail)
	panel(p.call(-hx + 1.05, -hz, deck), p.call(hx, -hz, deck), rail)
	# the ground floor's walls on the north and east (shelter under the deck)
	panel(p.call(-hx, hz, 0.0), p.call(hx, hz, 0.0), 1.0)
	panel(p.call(hx, -hz, 0.0), p.call(hx, hz, 0.0), 1.0)
	thatch(cx, hx + 0.45, hz + 0.45, 3.95, 4.75)
	# the stair: a ramp collider under drawn treads on two stringers
	var run := 4.4
	var x0 := c.x - hx + 0.5 # the stair's centre line, 1 m wide
	var z_top := c.y - hz
	var z_bot := z_top - run
	var ang := atan2(deck, run)
	var length := sqrt(run * run + deck * deck)
	var mid: Vector3 = arena.wpos(x0, (z_top + z_bot) * 0.5, deck * 0.5)
	# the ramp's top surface runs from the ground at z_bot to the deck at z_top
	var thick := 0.12
	box_body(Vector3(1.0, thick, length), Transform3D(Basis(Vector3.RIGHT, -ang), mid - Vector3(0.0, thick * 0.5 / cos(ang), 0.0)))
	var steps := 15
	for i in steps:
		var t := (float(i) + 0.5) / float(steps)
		var z := lerpf(z_bot, z_top, t)
		var y := deck * t
		box(Vector3(0.95, 0.05, run / float(steps) + 0.04), Transform3D(Basis(), arena.wpos(x0, z, y - 0.02)), mat("plank"), false)
	for sx in [-0.5, 0.5]:
		culm(arena.wpos(x0 + sx, z_bot, 0.0), arena.wpos(x0 + sx, z_top, deck), 0.05, mat("bamboo"))
		culm(arena.wpos(x0 + sx, z_bot + 0.1, 0.9), arena.wpos(x0 + sx, z_top, deck + 0.9), 0.03, mat("bamboo")) # hand rail
		for k in 3:
			var t2 := float(k + 1) / 4.0
			var z2 := lerpf(z_bot, z_top, t2)
			culm(arena.wpos(x0 + sx, z2, deck * t2), arena.wpos(x0 + sx, z2, deck * t2 + 0.9), 0.025, mat("bamboo"))
	# the red flag on the ridge
	_cloth_flag(arena.wpos(c.x + hx - 0.3, c.y, 4.75), 0, 1.6)
	grass_rects.append(_rect_of([p.call(-hx - 0.3, -hz - run - 0.3, 0.0), p.call(hx + 0.3, hz + 0.3, 0.0)], 0.0))


# The bamboo hut (chòi): half walls on three sides, open to the east, a
# thatched roof on four posts.
func hut(c: Vector2, yaw_deg: float) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var o := _w(c, 0.0)
	var h := 1.6
	var at := func(dx: float, dz: float, y: float) -> Vector3: return o + b * Vector3(dx, y, dz)
	for dx in [-h, h]:
		for dz in [-h, h]:
			culm(at.call(dx, dz, -0.05), at.call(dx, dz, 2.45), 0.075, mat("bamboo_old"))
			box_body(Vector3(0.15, 2.5, 0.15), Transform3D(b, at.call(dx, dz, 1.25)))
	panel(at.call(-h, -h, 0.0), at.call(-h, h, 0.0), 0.95)
	panel(at.call(-h, h, 0.0), at.call(h, h, 0.0), 0.95)
	panel(at.call(-h, -h, 0.0), at.call(h, -h, 0.0), 0.95)
	# a low bench inside
	box(Vector3(0.4, 0.35, 2.2), Transform3D(b, at.call(h - 0.5, 0.0, 0.175)), mat("plank"), true)
	thatch(o, h + 0.4, h + 0.4, 2.3, 3.05)
	grass_rects.append(_rect_of([at.call(-h, -h, 0.0), at.call(h, h, 0.0)], 0.3))


# --- wrecks ----------------------------------------------------------------------

# An old army jeep, its paint gone to rust: open body, bonnet, two flat tyres,
# one wheel off and lying against it, the windscreen frame folded down.
func jeep(c: Vector2, yaw_deg: float) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var o := _w(c, 0.0)
	var tilt := Basis(Vector3(1, 0, 0), deg_to_rad(-3.0)) # it sits low on the flat front tyres
	var bb := b * tilt
	var at := func(v: Vector3) -> Vector3: return o + bb * v
	var olive := mat("olive")
	var rust := mat("rust")
	var dark := mat("rubber")
	# the open tub (local z along the jeep, the front at +z): floor, sides, back
	box(Vector3(1.6, 0.08, 2.3), Transform3D(bb, at.call(Vector3(0.0, 0.42, -0.45))), olive, false)
	for sx in [-0.78, 0.78]:
		box(Vector3(0.05, 0.5, 2.3), Transform3D(bb, at.call(Vector3(sx, 0.7, -0.45))), olive, false)
		# the cut-down door opening
		box(Vector3(0.06, 0.18, 0.6), Transform3D(bb, at.call(Vector3(sx * 1.01, 0.88, 0.25))), rust, false)
	box(Vector3(1.6, 0.5, 0.05), Transform3D(bb, at.call(Vector3(0.0, 0.7, -1.6))), olive, false)
	# bonnet sloping to the grille, the grille with its lamps
	box(Vector3(1.4, 0.06, 1.2), Transform3D(bb * Basis(Vector3.RIGHT, 0.08), at.call(Vector3(0.0, 0.92, 1.3))), olive, false)
	box(Vector3(1.4, 0.48, 1.2), Transform3D(bb, at.call(Vector3(0.0, 0.66, 1.3))), olive, false)
	box(Vector3(1.3, 0.46, 0.06), Transform3D(bb, at.call(Vector3(0.0, 0.66, 1.93))), dark, false)
	for sx in [-0.48, 0.48]:
		var lamp := cyl(0.09, 0.08, Transform3D(bb * Basis(Vector3.RIGHT, PI * 0.5), at.call(Vector3(sx, 0.78, 1.97))), mat("rust"), 10)
		lamp.name = "Lamp"
	box(Vector3(1.66, 0.1, 0.2), Transform3D(bb, at.call(Vector3(0.0, 0.38, 2.05))), rust, false) # bumper
	# mudguards over the wheels
	for w in [[-0.86, 1.25], [0.86, 1.25], [-0.86, -1.05], [0.86, -1.05]]:
		box(Vector3(0.32, 0.05, 0.85), Transform3D(bb, at.call(Vector3(float(w[0]), 0.74, float(w[1])))), olive, false)
	# the windscreen frame folded down, the dash, a steering wheel, seats
	box(Vector3(1.4, 0.06, 0.06), Transform3D(bb * Basis(Vector3.RIGHT, 1.2), at.call(Vector3(0.0, 0.98, 0.72))), rust, false)
	box(Vector3(1.4, 0.32, 0.08), Transform3D(bb, at.call(Vector3(0.0, 0.92, 0.62))), olive, false)
	var tm := TorusMesh.new()
	tm.inner_radius = 0.15
	tm.outer_radius = 0.18
	var wheel := MeshInstance3D.new()
	wheel.mesh = tm
	wheel.material_override = dark
	root.add_child(wheel)
	wheel.global_transform = Transform3D(bb * Basis(Vector3.RIGHT, -1.0), at.call(Vector3(-0.38, 1.02, 0.42)))
	for sx in [-0.4, 0.4]:
		box(Vector3(0.5, 0.1, 0.48), Transform3D(bb, at.call(Vector3(sx, 0.68, -0.05))), mat("wood"), false)
		box(Vector3(0.5, 0.45, 0.08), Transform3D(bb * Basis(Vector3.RIGHT, -0.15), at.call(Vector3(sx, 0.9, -0.3))), mat("wood"), false)
	# the roll bar
	for sx in [-0.72, 0.72]:
		culm(at.call(Vector3(sx, 0.9, -0.75)), at.call(Vector3(sx, 1.65, -0.75)), 0.03, rust)
	culm(at.call(Vector3(-0.72, 1.65, -0.75)), at.call(Vector3(0.72, 1.65, -0.75)), 0.03, rust)
	# wheels: two flat at the front, one gone (its axle on a stone), one lying by it
	for w in [[-0.86, 1.25, 0.26], [0.86, 1.25, 0.26], [0.86, -1.05, 0.34]]:
		cyl(0.36, 0.24, Transform3D(bb * Basis(Vector3.FORWARD, PI * 0.5), at.call(Vector3(float(w[0]), float(w[2]), float(w[1])))), dark, 16)
	box(Vector3(0.3, 0.3, 0.3), Transform3D(b, at.call(Vector3(-0.86, 0.15, -1.05))), mat("rust"), false)
	cyl(0.36, 0.24, Transform3D(b * Basis(Vector3.RIGHT, 0.25), o + b * Vector3(-1.4, 0.13, -1.7)), dark, 16)
	cyl(0.34, 0.22, Transform3D(bb * Basis(Vector3.RIGHT, PI * 0.5), at.call(Vector3(0.0, 0.8, -1.75))), dark, 16) # the spare
	box_body(Vector3(1.75, 1.15, 3.9), Transform3D(b, o + b * Vector3(0.0, 0.575, 0.15)))
	grass_rects.append(_rect_of([o + b * Vector3(-1.1, 0, -2.2), o + b * Vector3(1.1, 0, 2.4), o + b * Vector3(-1.1, 0, 2.4), o + b * Vector3(1.1, 0, -2.2)], 0.2))


# A broken ox cart: its bed tipped down at the back onto the ground, one big
# spoked wheel still on, the other fallen flat, the shafts in the air.
func cart(c: Vector2, yaw_deg: float) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var o := _w(c, 0.0)
	var tip := Basis(Vector3.RIGHT, deg_to_rad(16.0))
	var bb := b * tip
	var at := func(v: Vector3) -> Vector3: return o + b * v
	var wood := mat("wood")
	box(Vector3(1.3, 0.08, 2.3), Transform3D(bb, at.call(Vector3(0.0, 0.42, 0.0))), mat("plank"), false)
	for sx in [-0.66, 0.66]:
		box(Vector3(0.05, 0.42, 2.3), Transform3D(bb, at.call(Vector3(sx, 0.62, 0.0))), wood, false)
	box(Vector3(1.3, 0.42, 0.05), Transform3D(bb, at.call(Vector3(0.0, 0.3, -1.12))), wood, false)
	for sx in [-0.4, 0.4]:
		culm(at.call(Vector3(sx, 0.75, 1.0)), at.call(Vector3(sx * 0.5, 1.6, 2.9)), 0.045, wood) # shafts
	# the standing wheel and the fallen one: rims with spokes
	_wheel(o + b * Vector3(0.78, 0.62, 0.15), b * Basis(Vector3.FORWARD, PI * 0.5), wood)
	_wheel(o + b * Vector3(-1.5, 0.05, 0.6), b, wood)
	box_body(Vector3(1.4, 0.7, 2.4), Transform3D(bb, at.call(Vector3(0.0, 0.42, 0.0))))
	box_body(Vector3(0.2, 1.25, 1.25), Transform3D(b, at.call(Vector3(0.78, 0.62, 0.15))))
	grass_rects.append(_rect_of([at.call(Vector3(-2.1, 0, -1.3)), at.call(Vector3(1.0, 0, 3.0))], 0.2))


func _wheel(centre: Vector3, basis: Basis, m: Material) -> void:
	var tm := TorusMesh.new()
	tm.inner_radius = 0.55
	tm.outer_radius = 0.62
	tm.rings = 24
	tm.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = tm
	mi.material_override = m
	root.add_child(mi)
	mi.global_transform = Transform3D(basis, centre)
	for k in 8:
		var ang := TAU * float(k) / 8.0
		var dir := basis * Vector3(cos(ang), 0.0, sin(ang))
		culm(centre, centre + dir * 0.56, 0.025, m)


# --- props -------------------------------------------------------------------------

# A Meshy village prop through YardProps (a haystack, a water jar), a stand-in
# box when there is none (the tests).
func prop(kind: String, c: Vector2, yaw_deg: float) -> void:
	var at := _w(c, 0.0)
	var yp = game.get("yard_props") if game != null else null
	if yp != null and yp.has_method("_spawn"):
		var body = yp._spawn(kind, at, deg_to_rad(yaw_deg), false)
		if body != null:
			arena.extra_colliders.append(body)
			return
	var r := 1.25 if kind == "cay_rom" else 0.4
	var h := 2.7 if kind == "cay_rom" else 0.9
	var cs := CylinderShape3D.new()
	cs.radius = r
	cs.height = h
	_body(cs, Transform3D(Basis(), at + Vector3(0.0, h * 0.5, 0.0)))
	grass_rects.append(Rect2(Vector2(at.x - r, at.z - r), Vector2(r * 2.0, r * 2.0)))


# A plank bench (a firing step under a window, `y` is its floor).
func bench(c: Vector2, yaw_deg: float, y: float) -> void:
	var b := Basis(Vector3.UP, deg_to_rad(yaw_deg))
	var o: Vector3 = arena.wpos(c.x, c.y, 0.0)
	o.y = arena.origin.y + y if absf(y) > 0.01 else o.y
	box(Vector3(1.2, 0.05, 0.42), Transform3D(b, o + Vector3(0.0, 0.275, 0.0)), mat("plank"), false)
	for sx in [-0.5, 0.5]:
		box(Vector3(0.06, 0.25, 0.36), Transform3D(b, o + b * Vector3(sx, 0.125, 0.0)), mat("wood"), false)
	box_body(Vector3(1.2, 0.3, 0.42), Transform3D(b, o + Vector3(0.0, 0.15, 0.0)))


# --- net, flags, bunting, old paint, the scoreboard ------------------------------

func _net(layout: Dictionary) -> void:
	var bd: Array = layout.get("bounds", [52.0, -105.0, 112.0, -68.0])
	var x0 := float(bd[0])
	var z0 := float(bd[1])
	var x1 := float(bd[2])
	var z1 := float(bd[3])
	var gate: Array = layout.get("gate", [x0, -75.6, -73.2])
	var gap: Array = layout.get("net_gap", [-96.1, -81.9]) # the manor's west face closes the west side there
	var segs := [
		[Vector2(x0, z1), Vector2(x0, float(gate[2]))], [Vector2(x0, float(gate[1])), Vector2(x0, float(gap[1]))],
		[Vector2(x0, float(gap[0])), Vector2(x0, z0)], [Vector2(x0, z0), Vector2(x1, z0)],
		[Vector2(x1, z0), Vector2(x1, z1)], [Vector2(x1, z1), Vector2(x0, z1)],
	]
	var net_mat := StandardMaterial3D.new()
	net_mat.albedo_texture = arena._net_texture()
	net_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	net_mat.alpha_scissor_threshold = 0.4
	net_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	net_mat.albedo_color = Color(0.12, 0.14, 0.12)
	var post := PaintballMeshes.mat(Color(0.3, 0.3, 0.32), 0.5, 0.6)
	var nh := 3.2
	for sd in segs:
		var a: Vector2 = sd[0]
		var b: Vector2 = sd[1]
		var length := a.distance_to(b)
		if length < 0.1:
			continue
		var wa := _w(a)
		var wb := _w(b)
		var dir3 := wb - wa
		dir3.y = 0.0
		dir3 = dir3.normalized()
		var basis := Basis(dir3, Vector3.UP, dir3.cross(Vector3.UP))
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(length, nh)
		mi.mesh = q
		var m := net_mat.duplicate() as StandardMaterial3D
		m.uv1_scale = Vector3(length * 2.0, nh * 2.0, 1.0)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
		mi.global_transform = Transform3D(basis, (wa + wb) * 0.5 + Vector3(0.0, nh * 0.5, 0.0))
		box_body(Vector3(length, nh, 0.1), Transform3D(basis, (wa + wb) * 0.5 + Vector3(0.0, nh * 0.5, 0.0)))
		var n := maxi(1, int(length / 5.0))
		for k in n + 1:
			var pp := a.lerp(b, float(k) / float(n))
			var pm := cyl(0.05, nh + 0.2, Transform3D(Basis(), _w(pp, (nh + 0.2) * 0.5)), post, 8)
			pm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# the gate's frame and the sign over it
	var gz0 := float(gate[1])
	var gz1 := float(gate[2])
	culm(_w(Vector2(x0, gz0), 0.0), _w(Vector2(x0, gz0), 2.7), 0.07, mat("bamboo_old"))
	culm(_w(Vector2(x0, gz1), 0.0), _w(Vector2(x0, gz1), 2.7), 0.07, mat("bamboo_old"))
	box(Vector3(0.08, 0.55, absf(gz1 - gz0) + 0.6), Transform3D(Basis(), _w(Vector2(x0 - 0.06, (gz0 + gz1) * 0.5), 2.95)), mat("board"), false)
	var sign_ := Label3D.new()
	sign_.text = "CHIẾN KHU DINH THỰ\nSân súng sơn"
	sign_.font_size = 54
	sign_.pixel_size = 0.0042
	sign_.modulate = Color(1.0, 0.92, 0.6)
	sign_.outline_size = 6
	sign_.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(sign_)
	sign_.global_transform = Transform3D(Basis(Vector3.UP, -PI * 0.5), _w(Vector2(x0 - 0.11, (gz0 + gz1) * 0.5), 2.95))


func _cloth_flag(top: Vector3, team: int, pole_h: float) -> void:
	culm(top - Vector3(0.0, pole_h, 0.0), top + Vector3(0.0, 0.1, 0.0), 0.025, PaintballMeshes.mat(Color(0.75, 0.75, 0.72), 0.4, 0.5))
	var f := ClothFlag.make(0.9, 0.6)
	var sm := f.material_override as ShaderMaterial
	var col: Color = TEAM[team]
	sm.set_shader_parameter("red", Vector3(col.r, col.g, col.b))
	sm.set_shader_parameter("yellow", Vector3(col.r, col.g, col.b)) # no star: a plain team flag
	root.add_child(f)
	f.global_position = top


func _decor(layout: Dictionary) -> void:
	var bd: Array = layout.get("bounds", [52.0, -105.0, 112.0, -68.0])
	# team flags: red on the fort's corners, blue at the manor's breach and corners
	for fp in [[102.2, -79.4, 0], [102.2, -94.6, 0], [107.6, -79.4, 0], [74.6, -81.6, 1], [74.6, -96.4, 1], [75.0, -85.0, 1]]:
		_cloth_flag(_w(Vector2(float(fp[0]), float(fp[1])), 3.0), int(fp[2]), 3.0)
	# bunting: along the north net and across the field from the manor to the tower
	_bunting(_w(Vector2(float(bd[0]), float(bd[3])), 3.25), _w(Vector2(float(bd[2]), float(bd[3])), 3.25), 0.5)
	_bunting(_w(Vector2(float(bd[0]), float(bd[1])), 3.25), _w(Vector2(float(bd[2]), float(bd[1])), 3.25), 0.5)
	_bunting(_w(Vector2(74.1, -82.4), 6.6), _w(Vector2(108.4, -82.3), 4.7), 1.9)
	_bunting(_w(Vector2(74.1, -95.6), 6.6), _w(Vector2(97.8, -92.4), 3.0), 1.6)
	# old paint from other days
	_old_paint()
	_scoreboard(layout)


# A string of little triangular flags from a to b sagging `sag` m.
func _bunting(a: Vector3, b: Vector3, sag: float) -> void:
	var length := a.distance_to(b)
	var n := int(length / 0.42)
	if n < 2:
		return
	var cols := [Color(0.9, 0.18, 0.14), Color(0.98, 0.8, 0.12), Color(0.15, 0.45, 0.88), Color(0.2, 0.62, 0.3), Color(0.96, 0.96, 0.92)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var line := PackedVector3Array()
	for i in n + 1:
		var t := float(i) / float(n)
		line.append(a.lerp(b, t) - Vector3(0.0, sag * 4.0 * t * (1.0 - t), 0.0))
	for i in n:
		if i % 2 == 1:
			continue
		var p0 := line[i]
		var p1 := line[i + 1]
		var tip := (p0 + p1) * 0.5 - Vector3(0.0, 0.26, 0.0)
		st.set_color(cols[(i / 2) % cols.size()])
		st.set_normal(Vector3(0, 0, 1))
		st.add_vertex(p0)
		st.add_vertex(p1)
		st.add_vertex(tip)
	var mi := MeshInstance3D.new()
	mi.name = "Bunting"
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.9
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	# the cord
	for i in n:
		var seg := MeshInstance3D.new()
		var cm := BoxMesh.new()
		var d := line[i + 1] - line[i]
		cm.size = Vector3(0.012, 0.012, d.length())
		seg.mesh = cm
		seg.material_override = mat("rope")
		seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(seg)
		seg.global_transform = Transform3D(Basis.looking_at(d.normalized(), Vector3.UP), (line[i] + line[i + 1]) * 0.5)


# Faded splats of both colours on the manor's east face, the fort's wall, the
# wreck and the fences, and some on the ground.
func _old_paint() -> void:
	var tex := PaintballMeshes.splat_texture()
	var spots := [
		# x, y, z, facing (the wall's outward normal)
		[74.02, 1.6, -86.5, Vector3.RIGHT], [74.02, 2.4, -88.6, Vector3.RIGHT], [74.02, 0.9, -91.0, Vector3.RIGHT],
		[74.02, 3.9, -85.2, Vector3.RIGHT], [74.02, 1.3, -80.9, Vector3.RIGHT], [74.02, 2.0, -93.4, Vector3.RIGHT],
		[101.0, 0.8, -84.0, Vector3.LEFT], [101.0, 0.6, -89.5, Vector3.LEFT], [101.0, 1.0, -92.6, Vector3.LEFT],
		[80.3, 0.9, -101.6, Vector3.RIGHT], [93.5, 1.0, -102.6, Vector3.LEFT], [99.7, 0.8, -97.0, Vector3.RIGHT],
		[63.0, 1.6, -81.95, Vector3.BACK], [69.4, 2.2, -81.95, Vector3.BACK], [60.0, 1.2, -96.05, Vector3.FORWARD],
	]
	for k in spots.size():
		var e: Array = spots[k]
		_paint_decal(tex, arena.wpos(float(e[0]), float(e[2]), float(e[1])), e[3], k)
	for k in 14:
		var p2 := Vector2(rng.randf_range(76.0, 104.0), rng.randf_range(-103.0, -71.0))
		_paint_decal(tex, _w(p2, 0.05), Vector3.UP, 100 + k)


func _paint_decal(tex: Texture2D, at: Vector3, normal: Vector3, k: int) -> void:
	var d := Decal.new()
	d.texture_albedo = tex
	var s := rng.randf_range(0.35, 0.8)
	d.size = Vector3(s, 0.5, s)
	var col: Color = TEAM[k % 2]
	col = col.lerp(Color(0.85, 0.82, 0.75), 0.35)
	col.a = rng.randf_range(0.55, 0.8)
	d.modulate = col
	d.albedo_mix = 0.9
	d.distance_fade_enabled = true
	d.distance_fade_begin = 45.0
	d.distance_fade_length = 10.0
	root.add_child(d)
	# a Decal projects along its -Y: turn +Y to the surface's normal
	var y := normal.normalized()
	var x := y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	d.global_transform = Transform3D(Basis(x, y, x.cross(y)).rotated(y, rng.randf() * TAU), at)


# The big board on the north net: the score and the clock in a match, the
# field's name between matches.
func _scoreboard(layout: Dictionary) -> void:
	var sb: Array = layout.get("scoreboard", [82.0, -68.5])
	var c := Vector2(float(sb[0]), float(sb[1]))
	var face := Basis(Vector3.UP, PI) # the board faces the field (-z)
	for dx in [-2.4, 2.4]:
		culm(_w(c + Vector2(dx, 0.0), -0.1), _w(c + Vector2(dx, 0.0), 4.1), 0.07, mat("bamboo_old"))
	box(Vector3(5.2, 1.7, 0.08), Transform3D(face, _w(c, 3.05)), mat("board"), false)
	box(Vector3(5.4, 0.1, 0.12), Transform3D(face, _w(c, 3.95)), mat("plank"), false)
	box(Vector3(5.4, 0.1, 0.12), Transform3D(face, _w(c, 2.15)), mat("plank"), false)
	var title := _board_label(_w(c, 3.62) + Vector3(0.0, 0.0, -0.05), 44, Color(1.0, 0.92, 0.6))
	title.text = "CHIẾN KHU DINH THỰ"
	var score := _board_label(_w(c, 3.08) + Vector3(0.0, 0.0, -0.05), 96, Color(1, 1, 1))
	score.text = "ĐỎ  –  XANH"
	var clock := _board_label(_w(c, 2.5) + Vector3(0.0, 0.0, -0.05), 52, Color(0.95, 0.95, 0.85))
	clock.text = ""
	score_labels = [title, score, clock]


func _board_label(at: Vector3, size: int, col: Color) -> Label3D:
	var l := Label3D.new()
	l.font_size = size
	l.pixel_size = 0.0045
	l.modulate = col
	l.outline_size = 8
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(l)
	l.global_transform = Transform3D(Basis(Vector3.UP, PI), at)
	return l

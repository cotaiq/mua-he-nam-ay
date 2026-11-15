extends Node
# Wave 4, Task 6: rare herbs on cliff ledges — linh chi (a glossy red-brown
# shelf fungus) and lan rừng (a purple-and-white wild orchid spray), on cliff
# ledges or steep rock (slope > 40 deg) chosen deterministically from the
# baked mountain heightfield (RealismMountains.gd). They regrow on a new
# real_day_index, the same way fruit trees regrow (SceneRebuilder's FI3
# fruit_regrow_check). Hooked into SceneRebuilder.gd through the small
# `_herb_*` functions only; this file owns everything else: picking the
# spots, the meshes, the F pick and the save dict.

const Items = preload("res://game/life/shops/Items.gd")
const HeldToolMeshes = preload("res://game/life/HeldToolMeshes.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")

const LINH_CHI_COUNT := 12
const LAN_RUNG_COUNT := 8
const SLOPE_MIN := 0.9 # tan(42 deg): steep rock / cliff ledges only
const SCAN_STEP := 3.0 # m; grid stride when scanning the heightfield for candidates
const MARGIN := 6.0 # m; keep candidates off the very edge of the baked grid
const MIN_SEP := 10.0 # m; least separation kept between any two chosen spots
const PICK_RANGE := 2.2 # m; same order of magnitude as the fruit-pick range
const PICK_HEIGHT := 1.5 # m; the player must be up on the ledge, not at the cliff foot below it or flying past
# The square heightfield's corners, outside the baked mountain disc, are flat
# -1.5 padding; the padding/terrain step there reads as a huge false "cliff"
# under slope_at. Every summit is within r ~345 m (mountains-report), so keep
# candidates well inside that and off any padding.
const MAX_RADIUS := 335.0 # m from the world origin
const MIN_HEIGHT := 1.0 # m; the -1.5 padding and the valley floor (~0) both fail this
# gen_mountains.py bakes mask.bin as R=rock, G=dirt, B=lush, A=trail; its rock
# channel only ramps up past slope ~0.95-1.35 (a smoothstep), so a slope-only
# filter around 0.84-0.95 picks plenty of spots that are steep but still read
# as grass/lush underfoot (confirmed by capture: a fungus placed there sat in
# a lawn, not on rock). Gate on the baked rock mask directly so every spot is
# unambiguously exposed rock, not just geometrically steep.
const MASK_ROCK_MIN := 0.85

var game
var linh_chi: Array = [] # [{pos: Vector3, taken: bool, node: Node3D}]
var lan_rung: Array = []
var day := -1 # real_day_index the herbs were last checked on (like fruit_day / FI3)


func setup(g) -> void:
	game = g
	name = "Herbs"
	var mtn = g.get("mountains") if g != null else null
	var spots: Dictionary = _pick_spots(mtn)
	var has_scene: bool = g != null and "scene_root" in g and g.scene_root != null
	for p in spots.get("linh_chi", []):
		linh_chi.append({"pos": p, "taken": false, "node": _build_linh_chi(p, mtn) if has_scene else null})
	for p in spots.get("lan_rung", []):
		lan_rung.append({"pos": p, "taken": false, "node": _build_lan_rung(p, mtn) if has_scene else null})


# ---------------------------------------------------------- spot picking
#
# Scans the heightfield on a 3 m stride for cells steeper than 40 deg (the
# same slope_at() RealismMountains and its tests already use), then greedily
# keeps the candidates that spread out the most from each other (deterministic:
# no RNG, only the heightfield and a fixed scan order), 10 m apart at least.
# The first 12 well-spread picks are linh chi, the next 8 are lan rừng — since
# greedy farthest-point picking already jumps around the whole mountain, this
# split does not cluster either kind.
func _pick_spots(mtn) -> Dictionary:
	if mtn == null or not mtn.ok:
		return {"linh_chi": [], "lan_rung": []}
	var candidates: Array = []
	var x0: float = mtn.x0 + MARGIN
	var z0: float = mtn.z0 + MARGIN
	var x1: float = mtn.x0 + float(mtn.n - 1) - MARGIN
	var z1: float = mtn.z0 + float(mtn.n - 1) - MARGIN
	var z := z0
	while z <= z1:
		var x := x0
		while x <= x1:
			var h: float = mtn.height(x, z)
			if mtn.in_zone(x, z) and h > MIN_HEIGHT and Vector2(x, z).length() <= MAX_RADIUS \
					and mtn.slope_at(x, z) > SLOPE_MIN and mtn.mask_at(x, z).r >= MASK_ROCK_MIN:
				candidates.append(Vector3(x, h, z))
			x += SCAN_STEP
		z += SCAN_STEP
	if candidates.is_empty():
		return {"linh_chi": [], "lan_rung": []}
	var total := LINH_CHI_COUNT + LAN_RUNG_COUNT
	var chosen: Array = [candidates[0]]
	while chosen.size() < total and chosen.size() < candidates.size():
		var best_i := -1
		var best_d := -1.0
		for i in candidates.size():
			var c: Vector3 = candidates[i]
			var dmin := INF
			for s in chosen:
				dmin = minf(dmin, Vector2(c.x - s.x, c.z - s.z).length())
			if dmin < MIN_SEP:
				continue
			if dmin > best_d:
				best_d = dmin
				best_i = i
		if best_i == -1:
			break
		chosen.append(candidates[best_i])
	var n_linh: int = mini(LINH_CHI_COUNT, chosen.size())
	var linh: Array = chosen.slice(0, n_linh)
	var lan: Array = chosen.slice(n_linh, mini(n_linh + LAN_RUNG_COUNT, chosen.size()))
	return {"linh_chi": linh, "lan_rung": lan}


# ---------------------------------------------------------- placement helpers

func _terrain_normal(mtn, x: float, z: float) -> Vector3:
	if mtn == null:
		return Vector3.UP
	var gx: float = mtn.height(x + 0.5, z) - mtn.height(x - 0.5, z)
	var gz: float = mtn.height(x, z + 0.5) - mtn.height(x, z - 0.5)
	return Vector3(-gx, 1.0, -gz).normalized()


func _hash_angle(p: Vector3) -> float:
	var h := sin(p.x * 12.9898 + p.z * 78.233) * 43758.5453
	return fposmod(h, 1.0) * TAU


# Deterministic 0..1 noise from a 3D seed (mottling, "not clean" jitter, and
# choosing per-spot variation like cap count) — no RNG, so spot visuals are
# stable across saves/reloads.
func _hash01(p: Vector3) -> float:
	var h := sin(p.x * 12.9898 + p.y * 37.719 + p.z * 78.233) * 43758.5453
	return fposmod(h, 1.0)


func _basis_from_normal(up: Vector3, twist: float) -> Basis:
	var ref := Vector3.RIGHT
	if absf(up.dot(ref)) > 0.9:
		ref = Vector3.FORWARD
	var x_axis := ref.cross(up).normalized()
	var z_axis := up.cross(x_axis).normalized()
	return Basis(x_axis, up, z_axis).rotated(up, twist)


# ---------------------------------------------------------- linh chi visuals
#
# Real Ganoderma lucidum: a cluster of 2-3 thick (1.2-2.8 cm), lacquer-glossy
# kidney/fan caps with a rounded, slightly curled rim, concentric growth
# ridges baked into the geometry (not just colour), a deep mahogany centre
# grading through orange-brown to a thin cream growing margin, a pale cream
# pored underside, and a short lateral stalk — all growing out of a mossy
# rock knob set into the cliff (the same HEDGE-on-ROCK recipe
# RealismMountains uses for boulders, via realism._surface).

const CAP_RINGS := 7
const CAP_RADIAL := 16
const CAP_CENTRE := Color(0.12, 0.024, 0.014) # near-black maroon right at the stalk
# The brief's #5a1a0e..#7a2a12 read as candy-apple red once lit and clear-coated
# in the game's bright daylight; darkened ~45% here to a duller, browner
# mahogany that still lands in that family under strong light.
const CAP_DARK := Color(0.19, 0.055, 0.03)
const CAP_MID := Color(0.27, 0.09, 0.04)
const CAP_MARGIN := Color(0.85, 0.75, 0.42) # thin cream-yellow growing rim
const CAP_RIM_ORANGE := Color(0.42, 0.17, 0.06) # the young, lighter lacquer just inside it
const CAP_UNDERSIDE := Color(0.85, 0.78, 0.62) # pale cream pore surface


# One solid cap, kidney-shaped: the outline goes all the way round a centre
# out in front of the stalk, with a soft notch where the stalk joins (no
# straight, pie-slice cut edges). The profile runs as one continuous sheet
# from the top's centre out over the ridged, lacquered top, round a rolled,
# half-round growing margin and back in under the pale pored underside, so
# the rim is soft and round and the normals are smooth all over it.
const CAP_AROUND := 28
const CAP_ROLL := 5 # rows round the rolled margin
func _cap_mesh(radius: float, seed_off: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var big := radius * 0.82 # the far edge from the centre
	var notch_a := -PI * 0.5 # the stalk side: local -Z, toward the rock
	# the centre sits so the stalk joins the underside near the local origin
	var centre := Vector3(0.0, 0.0, big * 0.5)
	var margin_t := 0.011 # margin thickness (the roll's diameter)
	var roll_r := margin_t * 0.5
	var rows: Array = [] # each row: [points], [colours]; profile order top -> rim -> under
	var profile: Array = [] # [kind, t or phi]
	for r in range(CAP_RINGS + 1):
		profile.append(["top", float(r) / float(CAP_RINGS)])
	for k in range(1, CAP_ROLL):
		profile.append(["roll", PI * float(k) / float(CAP_ROLL)])
	for r in range(CAP_RINGS, -1, -1):
		profile.append(["under", float(r) / float(CAP_RINGS)])
	for pr in profile:
		var pts: Array = []
		var cols: Array = []
		for a_i in range(CAP_AROUND + 1):
			var a := TAU * float(a_i) / float(CAP_AROUND) + notch_a
			var off := wrapf(a - notch_a, -PI, PI)
			var dir := Vector3(cos(a), 0.0, sin(a))
			# the kidney outline: a wavy round edge pulled in at the stalk notch
			var n: float = _hash01(Vector3(cos(a) * 7.0, seed_off, sin(a) * 7.0))
			var edge := big * (1.0 - 0.24 * exp(-off * off / 0.6)) * (0.96 + 0.05 * sin(a * 3.0 + seed_off) + 0.02 * n)
			var edge0 := edge - roll_r # where the top and the underside meet the roll
			var kind: String = pr[0]
			var p := Vector3.ZERO
			var col := CAP_MARGIN
			if kind == "roll":
				var phi: float = pr[1]
				var yc := _cap_top(1.0, seed_off, a) - roll_r
				p = centre + dir * (edge0 + roll_r * sin(phi))
				p.y = yc + roll_r * cos(phi)
				# the growing margin: a thin cream line right at the outer edge,
				# the lacquer's orange-brown above it, the pale pores below
				var u := phi / PI
				var edge_top := CAP_MID.lerp(CAP_RIM_ORANGE, 0.6)
				col = edge_top.lerp(CAP_MARGIN, smoothstep(0.3, 0.5, u)).lerp(CAP_UNDERSIDE, smoothstep(0.6, 0.95, u))
			else:
				var t: float = pr[1]
				p = centre + dir * (edge0 * t)
				var y_top := _cap_top(t, seed_off, a)
				if kind == "top":
					p.y = y_top
					var nn: float = _hash01(Vector3(p.x * 41.0, seed_off, p.z * 41.0))
					var body := CAP_DARK.lerp(CAP_MID, 0.5 + 0.5 * sin(t * 9.5 + nn * 0.6))
					if t < 0.18:
						col = CAP_CENTRE.lerp(body, t / 0.18)
					elif t < 0.88:
						col = body
					else:
						col = body.lerp(CAP_MID.lerp(CAP_RIM_ORANGE, 0.6), smoothstep(0.88, 1.0, t))
					var mottle := 0.94 + nn * 0.09
					col = Color(clampf(col.r * mottle, 0.0, 1.0), clampf(col.g * mottle, 0.0, 1.0), clampf(col.b * mottle, 0.0, 1.0))
				else:
					# thick over the centre, thinning to the margin
					p.y = y_top - lerpf(0.03, margin_t, smoothstep(0.0, 1.0, t))
					var nu: float = _hash01(Vector3(p.x * 53.0, seed_off + 2.0, p.z * 53.0))
					col = CAP_UNDERSIDE * (0.9 + 0.2 * nu)
					col.a = 1.0
			pts.append(p)
			cols.append(col)
		rows.append([pts, cols])
	for r in rows.size() - 1:
		var p0: Array = rows[r][0]
		var p1: Array = rows[r + 1][0]
		var c0: Array = rows[r][1]
		var c1: Array = rows[r + 1][1]
		for a_i in CAP_AROUND:
			var a: Vector3 = p0[a_i]
			var b: Vector3 = p0[a_i + 1]
			var c: Vector3 = p1[a_i + 1]
			var d: Vector3 = p1[a_i]
			st.set_color(c0[a_i]); st.add_vertex(a)
			st.set_color(c1[a_i + 1]); st.add_vertex(c)
			st.set_color(c0[a_i + 1]); st.add_vertex(b)
			st.set_color(c0[a_i]); st.add_vertex(a)
			st.set_color(c1[a_i]); st.add_vertex(d)
			st.set_color(c1[a_i + 1]); st.add_vertex(c)
	st.index() # shares the seam and the centre, so the normals come out smooth
	st.generate_normals()
	return st.commit()


# The top's height at t (0 centre .. 1 margin): a low dome with concentric
# growth ridges as real relief, easing down to the rolled margin.
func _cap_top(t: float, seed_off: float, a: float) -> float:
	var dome := 0.024 * (1.0 - t * t)
	var ridge := sin(t * 12.0 + sin(a * 2.0 + seed_off) * 0.6) * 0.0028 * smoothstep(0.15, 0.5, t) * (1.0 - smoothstep(0.85, 1.0, t))
	return dome + ridge + 0.004


func _cap_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true # our vertex colours are plain sRGB hex, not linear
	mat.roughness = 0.36
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.22
	mat.clearcoat_roughness = 0.16
	return mat


func _stalk_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = CAP_DARK.darkened(0.1)
	mat.roughness = 0.3
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.5
	return mat


# A small irregular, moss-topped rock knob (a noise-pushed sphere, flat-shaded
# facets, flattened where it beds into the cliff) — the host the caps grow
# out of, so they read as rooted in the rock ledge, not floating on grass.
func _rock_knob_mesh(seed: int, radius: float) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 1.7
	sphere.radial_segments = 10
	sphere.rings = 6
	var arr := sphere.get_mesh_arrays()
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 2.2
	noise.fractal_octaves = 3
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for v in verts.size():
		var p := verts[v]
		var d := noise.get_noise_3dv(p * 3.0) * 0.3 * radius + noise.get_noise_3dv(p * 9.0) * 0.08 * radius
		p += p.normalized() * d
		if p.y < -radius * 0.25:
			p.y = -radius * 0.25 + (p.y + radius * 0.25) * 0.2 # bed flat into the cliff
		verts[v] = p
	arr[Mesh.ARRAY_VERTEX] = verts
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.deindex()
	var flat := st.commit_to_arrays()
	flat[Mesh.ARRAY_NORMAL] = null
	flat[Mesh.ARRAY_TANGENT] = null
	var out := SurfaceTool.new()
	out.create_from_arrays(flat)
	out.generate_normals()
	return out.commit()


func _host_material(seed_off: float) -> Material:
	var mossy_grey := Color(0.42, 0.4, 0.34).lerp(Color(0.3, 0.36, 0.24), _hash01(Vector3(seed_off, 3.1, 0.0)) * 0.5)
	if game != null and game.get("realism") != null:
		return game.realism._surface({"base": mossy_grey, "top": game.realism.HEDGE, "side": game.realism.ROCK, "tint_top": 0.5, "tint_side": 0.55, "top_start": 0.6, "top_end": 0.9, "normal": 1.8, "tile": 2.2, "macro": 0.3})
	var mat := StandardMaterial3D.new()
	mat.albedo_color = mossy_grey
	mat.roughness = 0.92
	return mat


func _build_linh_chi(pos: Vector3, mtn) -> Node3D:
	var root := Node3D.new()
	root.name = "LinhChi"
	var n := _terrain_normal(mtn, pos.x, pos.z)
	root.position = pos + n * 0.03
	root.transform.basis = _basis_from_normal(n, _hash_angle(pos))
	game.scene_root.add_child(root)

	# The knob is a modest rock nub set into the cliff *behind and below* the
	# caps (the caps' own fan shape spreads toward local +Z from their pivot,
	# CAP_START_A/END_A) — sized smaller than a cap so it reads as the rock
	# the fungus grows out of, not a boulder burying it.
	var knob_radius := 0.075 + 0.02 * _hash01(pos + Vector3(9.0, 0.0, 2.0))
	var knob := MeshInstance3D.new()
	knob.name = "RockKnob"
	knob.mesh = _rock_knob_mesh(int(pos.x * 131.0 + pos.z * 977.0), knob_radius)
	knob.material_override = _host_material(pos.x + pos.z)
	knob.position = Vector3(0.0, -knob_radius * 0.5, -knob_radius * 0.7)
	root.add_child(knob)

	var n_caps := 3 if _hash01(pos + Vector3(0.0, 5.0, 0.0)) > 0.45 else 2
	var primary_r := 0.095 + 0.025 * _hash01(pos + Vector3(1.0, 0.0, 0.0))
	var sizes := [primary_r, primary_r * 0.7, primary_r * 0.52]
	# local offsets so the caps overlap in tiers like a real cluster, each
	# tilted a little differently so they don't read as identical stamps —
	# all pivoted near the surface (small y) with the fan itself spreading
	# out over and past the knob toward +Z.
	var offsets := [Vector3(0.0, 0.03, 0.015), Vector3(0.05, 0.05, -0.005), Vector3(-0.045, 0.045, 0.05)]
	var tilts := [Vector3(8.0, 0.0, -3.0), Vector3(10.0, -20.0, 5.0), Vector3(12.0, 22.0, -6.0)]
	var cap_mat := _cap_material()
	var stalk_mat := _stalk_material()
	var attach_local := Vector3.ZERO
	for i in n_caps:
		var cap := MeshInstance3D.new()
		cap.name = "Cap%d" % i
		cap.mesh = _cap_mesh(sizes[i], pos.x * 3.7 + pos.z * 5.3 + float(i) * 17.0)
		cap.material_override = cap_mat
		cap.position = offsets[i]
		cap.rotation_degrees = tilts[i] + Vector3(0.0, rad_to_deg(_hash_angle(pos + Vector3(float(i), 0.0, 0.0))) * 0.15, 0.0)
		root.add_child(cap)
		if i == 0:
			attach_local = offsets[i] + Vector3(sizes[i] * 0.1, -0.014, sizes[i] * 0.12)
	# a short, thick lateral stalk from the primary cap's underside into the rock knob
	var stalk_pts := PackedVector3Array([knob.position + Vector3(0.0, knob_radius * 0.75, 0.0), attach_local * 0.5 + knob.position * 0.15, attach_local])
	var stalk_radii := PackedFloat32Array([0.021, 0.02, 0.017])
	var stalk := MeshInstance3D.new()
	stalk.name = "Stalk"
	stalk.mesh = HeldToolMeshes.tube_mesh(stalk_pts, stalk_radii, 7)
	stalk.material_override = stalk_mat
	root.add_child(stalk)
	return root


# ---------------------------------------------------------- lan rừng visuals
#
# A clump on a weathered, mossy rock nub: arching strap leaves and two
# arching sprays of curved, cupped white-and-purple blooms with buds at the
# tip (_build_lan_rung), all vertex-coloured meshes (no textures needed).

func _stem_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.34, 0.38, 0.22)
	mat.roughness = 0.8
	return mat


# One petal as a real curved sheet (rows along its length, columns across):
# cupped across its width, arched forward off the column and curling back at
# the tip, with a rounded tip and a colour that deepens toward the base. It
# lies in the flower's XY plane pointing along `angle`; +Z faces the viewer.
# `ruffle` waves the edge (the lip's frilled margin).
func _add_petal(st: SurfaceTool, angle: float, length: float, width: float, base_col: Color, tip_col: Color, cup: float, reflex: float, ruffle := 0.0, edge_col := Color(0, 0, 0, 0)) -> void:
	var rows := 7
	var cols_n := 6
	var dir := Vector3(cos(angle), sin(angle), 0.0)
	var side := Vector3(-dir.y, dir.x, 0.0)
	var grid: Array = []
	var cols: Array = []
	for i in range(rows + 1):
		var t := float(i) / float(rows)
		# a narrow claw at the base, widest past the middle, a round tip
		var w := width * 0.5 * pow(sin(PI * minf(t * 0.92 + 0.04, 1.0)), 0.55) * (0.45 + 0.55 * smoothstep(0.0, 0.35, t))
		var row: Array = []
		var crow: Array = []
		for j in range(cols_n + 1):
			var u := float(j) / float(cols_n) * 2.0 - 1.0
			var z := cup * w * u * u # the edges come forward: a cupped petal
			z += length * 0.16 * sin(PI * t) # arched off the column
			z -= reflex * length * t * t * t # the tip curls back
			if ruffle > 0.0:
				z += ruffle * sin(u * 5.0 + t * 9.0) * absf(u) * t
			row.append(dir * (length * t) + side * (w * u) + Vector3(0.0, 0.0, z))
			var c := base_col.lerp(tip_col, smoothstep(0.0, 0.8, t))
			if edge_col.a > 0.0:
				c = c.lerp(edge_col, smoothstep(0.55, 1.0, maxf(absf(u), t * 0.9)))
			crow.append(c)
		grid.append(row)
		cols.append(crow)
	for i in rows:
		for j in cols_n:
			var a: Vector3 = grid[i][j]
			var b: Vector3 = grid[i][j + 1]
			var c: Vector3 = grid[i + 1][j + 1]
			var d: Vector3 = grid[i + 1][j]
			st.set_color(cols[i][j]); st.add_vertex(a)
			st.set_color(cols[i + 1][j + 1]); st.add_vertex(c)
			st.set_color(cols[i][j + 1]); st.add_vertex(b)
			st.set_color(cols[i][j]); st.add_vertex(a)
			st.set_color(cols[i + 1][j]); st.add_vertex(d)
			st.set_color(cols[i + 1][j + 1]); st.add_vertex(c)


# A wild orchid bloom (a Dendrobium-like lan rừng, ~6 cm across): the dorsal
# sepal up, two lateral sepals, two broader petals, and the showy purple lip
# below: a funnel-based, frilled labellum with a yellow throat, round a small
# pale column. Every part is a cupped, curved sheet, so the bloom has real
# depth from any side.
func _orchid_flower_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var white := Color(0.97, 0.94, 0.97)
	var blush := Color(0.93, 0.8, 0.92)
	var pink := Color(0.86, 0.55, 0.8)
	var lip_col := Color(0.46, 0.08, 0.36)
	var lip_edge := Color(0.9, 0.66, 0.86)
	var throat := Color(0.95, 0.8, 0.28)
	_add_petal(st, deg_to_rad(90.0), 0.03, 0.014, blush, white, 0.5, 0.35) # dorsal sepal
	_add_petal(st, deg_to_rad(208.0), 0.029, 0.014, blush, white, 0.5, 0.3) # lateral sepals
	_add_petal(st, deg_to_rad(-28.0), 0.029, 0.014, blush, white, 0.5, 0.3)
	_add_petal(st, deg_to_rad(152.0), 0.031, 0.024, white, pink.lerp(white, 0.5), 0.35, 0.25) # petals, broader
	_add_petal(st, deg_to_rad(28.0), 0.031, 0.024, white, pink.lerp(white, 0.5), 0.35, 0.25)
	# the lip: rolled into a funnel at its base (strong cup), flaring into a
	# frilled, light-edged blade that hangs down and forward
	_add_petal(st, deg_to_rad(270.0), 0.034, 0.028, throat, lip_col, 1.6, -0.25, 0.0025, lip_edge)
	# the column: a short, pale, rounded stub at the centre, pointing forward
	var sides := 8
	var col_c := Color(0.96, 0.94, 0.9)
	for j in sides:
		var a0 := TAU * float(j) / float(sides)
		var a1 := TAU * float(j + 1) / float(sides)
		for k in 3:
			var z0 := 0.004 * float(k)
			var z1 := 0.004 * float(k + 1)
			var r0 := 0.0042 * (1.0 - 0.25 * float(k))
			var r1 := 0.0042 * (1.0 - 0.25 * float(k + 1))
			var p00 := Vector3(cos(a0) * r0, sin(a0) * r0 + 0.002, z0)
			var p01 := Vector3(cos(a1) * r0, sin(a1) * r0 + 0.002, z0)
			var p10 := Vector3(cos(a0) * r1, sin(a0) * r1 + 0.002, z1)
			var p11 := Vector3(cos(a1) * r1, sin(a1) * r1 + 0.002, z1)
			for v in [p00, p11, p01, p00, p10, p11]:
				st.set_color(col_c)
				st.add_vertex(v)
	st.index()
	st.generate_normals()
	return st.commit()


# A closed bud: a small pointed, blushing egg.
func _orchid_bud_mesh() -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 0.006
	sphere.height = 0.02
	sphere.radial_segments = 8
	sphere.rings = 5
	var arr := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	for v in verts.size():
		var p := verts[v]
		var k := clampf(p.y / 0.01 * 0.5 + 0.5, 0.0, 1.0)
		p.x *= 1.0 - 0.45 * k * k # a pointed tip
		p.z *= 1.0 - 0.45 * k * k
		verts[v] = p
		colors.append(Color(0.62, 0.72, 0.4).lerp(Color(0.9, 0.62, 0.84), k))
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


func _flower_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true # our vertex colours are plain sRGB hex, not linear
	mat.roughness = 0.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# thin petals glow a little with the light behind them
	mat.backlight_enabled = true
	mat.backlight = Color(0.35, 0.28, 0.34)
	return mat


func _leaf_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.38 # waxy
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.backlight_enabled = true
	mat.backlight = Color(0.12, 0.2, 0.06)
	return mat


# One strap leaf along a centreline (points from the root), folded into a
# shallow V along its midrib, tapering to a blunt tip.
func _add_leaf(st: SurfaceTool, pts: Array, width: float) -> void:
	var n := pts.size()
	var prev: Array = []
	var prev_c: Array = []
	for i in n:
		var t := float(i) / float(n - 1)
		var p: Vector3 = pts[i]
		var tan: Vector3 = ((pts[mini(i + 1, n - 1)] as Vector3) - (pts[maxi(i - 1, 0)] as Vector3)).normalized()
		var side := tan.cross(Vector3.UP).normalized()
		var up := side.cross(tan).normalized()
		var w := width * 0.5 * (0.55 + 0.45 * sin(PI * minf(t * 0.8 + 0.2, 1.0))) * (1.0 - 0.7 * smoothstep(0.8, 1.0, t))
		var fold := w * 0.45 # the halves rise from the midrib
		var row := [p + side * w + up * fold, p, p - side * w + up * fold]
		var c_edge := Color(0.2, 0.36, 0.1).lerp(Color(0.42, 0.52, 0.16), smoothstep(0.6, 1.0, t))
		var c_mid := Color(0.3, 0.46, 0.15).lerp(Color(0.5, 0.58, 0.2), smoothstep(0.6, 1.0, t))
		var row_c := [c_edge, c_mid, c_edge]
		if not prev.is_empty():
			for k in 2:
				st.set_color(prev_c[k]); st.add_vertex(prev[k])
				st.set_color(row_c[k + 1]); st.add_vertex(row[k + 1])
				st.set_color(prev_c[k + 1]); st.add_vertex(prev[k + 1])
				st.set_color(prev_c[k]); st.add_vertex(prev[k])
				st.set_color(row_c[k]); st.add_vertex(row[k])
				st.set_color(row_c[k + 1]); st.add_vertex(row[k + 1])
		prev = row
		prev_c = row_c


# The lan rừng clump on its cliff: a smooth, weathered rock nub and a moss
# cushion at the root, a fan of arching strap leaves, and two arching sprays
# (open blooms along each, buds at the tip) that lean out from the rock and
# droop under their own weight. Built in the world's frame from the cliff's
# outward normal, every point kept clear of the heightfield below it, so the
# sprays hang in the open air and never dip into the cliff.
func _build_lan_rung(pos: Vector3, mtn) -> Node3D:
	var root := Node3D.new()
	root.name = "LanRung"
	var n := _terrain_normal(mtn, pos.x, pos.z)
	root.position = pos
	game.scene_root.add_child(root)
	var out := Vector3(n.x, 0.0, n.z)
	out = out.normalized() if out.length() > 0.05 else Vector3.FORWARD
	var across := out.cross(Vector3.UP).normalized()
	var seed_a := _hash_angle(pos + Vector3(5.1, 0.0, 2.3))
	var clear := func(p: Vector3, gap: float) -> Vector3:
		if mtn == null:
			return p
		var w := pos + p
		var g: float = mtn.height(w.x, w.z)
		if w.y < g + gap:
			p.y += g + gap - w.y
		return p
	# the host: a weathered rock nub bedded in the cliff, and a moss cushion
	var knob := MeshInstance3D.new()
	knob.name = "RockNub"
	knob.mesh = _smooth_rock_mesh(int(pos.x * 71.0 + pos.z * 313.0), 0.2)
	knob.material_override = _host_material(pos.x - pos.z)
	knob.position = -n * 0.1
	knob.basis = _basis_from_normal(n, seed_a)
	root.add_child(knob)
	var moss := MeshInstance3D.new()
	moss.name = "Moss"
	moss.mesh = _smooth_rock_mesh(int(pos.z * 53.0 + 7.0), 0.13)
	moss.material_override = _moss_material()
	moss.position = n * 0.02 + Vector3(0.0, 0.02, 0.0)
	moss.basis = _basis_from_normal(n, seed_a + 1.0).scaled(Vector3(1.2, 0.45, 1.0))
	root.add_child(moss)
	var base := n * 0.05 + Vector3(0.0, 0.03, 0.0)
	# the leaves: 6 straps fanning out and arching over
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 6:
		var fan := (float(k) / 5.0 - 0.5) * 1.9 + (_hash01(pos + Vector3(float(k), 2.0, 0.0)) - 0.5) * 0.3
		var d := out.rotated(Vector3.UP, fan)
		var length := 0.2 + 0.1 * _hash01(pos + Vector3(float(k), 0.0, 4.0))
		var rise := 0.5 + 0.35 * _hash01(pos + Vector3(0.0, float(k), 1.0))
		var pts: Array = []
		for i in 9:
			var t := float(i) / 8.0
			var p := base + d * (length * t) + Vector3.UP * (length * (rise * t - (rise + 0.55) * t * t))
			pts.append(clear.call(p, 0.02))
		_add_leaf(st, pts, 0.034)
	st.generate_normals()
	var leaves := MeshInstance3D.new()
	leaves.name = "Leaves"
	leaves.mesh = st.commit()
	leaves.material_override = _leaf_material()
	root.add_child(leaves)
	# the sprays: arching racemes of 6 blooms and 2 buds each
	var flower_mesh := _orchid_flower_mesh()
	var bud_mesh := _orchid_bud_mesh()
	var flower_mat := _flower_material()
	var stem_mat := _stem_material()
	var idx := 0
	var bud_idx := 0
	for s in 2:
		var d := out.rotated(Vector3.UP, (-0.45 if s == 0 else 0.4) + (seed_a - PI) * 0.05)
		var length := 0.62 if s == 0 else 0.5
		var curve: Array = []
		for i in 13:
			var t := float(i) / 12.0
			# up and out from the leaves, then over and down under the blooms' weight
			var p := base + d * (length * (0.75 * t + 0.05 * sin(PI * t))) + Vector3.UP * (length * (0.55 * t - 1.05 * t * t))
			curve.append(clear.call(p, 0.08))
		var radii := PackedFloat32Array()
		for i in 13:
			radii.append(lerpf(0.0038, 0.0018, float(i) / 12.0))
		var stem := MeshInstance3D.new()
		stem.name = "Spray%d" % s
		stem.mesh = HeldToolMeshes.tube_mesh(PackedVector3Array(curve), radii, 5)
		stem.material_override = stem_mat
		root.add_child(stem)
		for f in 8:
			var ft := 0.4 + 0.6 * float(f) / 7.0
			var fi := ft * 12.0
			var i0 := mini(int(fi), 11)
			var at: Vector3 = (curve[i0] as Vector3).lerp(curve[i0 + 1], fi - float(i0))
			var tan: Vector3 = ((curve[i0 + 1] as Vector3) - (curve[i0] as Vector3)).normalized()
			# alternate sides of the stem, facing out from the cliff and a little down
			var sgn := 1.0 if f % 2 == 0 else -1.0
			var fl := MeshInstance3D.new()
			fl.material_override = flower_mat
			fl.position = at - Vector3.UP * 0.012 + across * sgn * 0.012
			if f >= 6:
				fl.name = "Bud%d" % bud_idx
				bud_idx += 1
				fl.mesh = bud_mesh
				var bx := across
				var by := (-Vector3.UP + tan * 0.5).normalized()
				fl.basis = Basis(bx, by, bx.cross(by).normalized()).orthonormalized()
			else:
				fl.name = "Flower%d" % idx
				idx += 1
				fl.mesh = flower_mesh
				var face := (out + across * sgn * 0.45 - Vector3.UP * 0.25 + tan * 0.2).normalized()
				var x_axis := Vector3.UP.cross(face).normalized()
				var y_axis := face.cross(x_axis).normalized()
				var sc := lerpf(1.1, 0.85, float(f) / 5.0)
				fl.basis = Basis(x_axis, y_axis, face).rotated(face, sgn * 0.25).scaled(Vector3.ONE * sc)
			root.add_child(fl)
	return root


# A dull, deep olive moss cushion with the hedge texture's fine clumps.
func _moss_material() -> Material:
	var moss_col := Color(0.2, 0.26, 0.1)
	if game != null and game.get("realism") != null:
		return game.realism._surface({"base": moss_col, "top": game.realism.HEDGE, "side": game.realism.HEDGE, "tint_top": 0.7, "tint_side": 0.7, "top_start": 0.0, "top_end": 0.3, "normal": 2.0, "tile": 0.8, "macro": 0.4})
	var mat := StandardMaterial3D.new()
	mat.albedo_color = moss_col
	mat.roughness = 1.0
	return mat


# A weathered, rounded rock: a noise-pushed sphere with smooth normals (no
# hard facets), flattened where it beds into the cliff.
func _smooth_rock_mesh(seed: int, radius: float) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 1.4
	sphere.radial_segments = 20
	sphere.rings = 12
	var arr := sphere.get_mesh_arrays()
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 1.6
	noise.fractal_octaves = 3
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for v in verts.size():
		var p := verts[v]
		var d := noise.get_noise_3dv(p / radius * 0.9) * 0.28 * radius + noise.get_noise_3dv(p / radius * 3.0) * 0.06 * radius
		p += p.normalized() * d
		if p.y < -radius * 0.2:
			p.y = -radius * 0.2 + (p.y + radius * 0.2) * 0.25
		verts[v] = p
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = null
	arr[Mesh.ARRAY_TANGENT] = null
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.generate_normals()
	return st.commit()


# ---------------------------------------------------------- F pick / prompt

func _nearest(ppos: Vector3) -> Dictionary:
	var best := {}
	var dist := PICK_RANGE
	for i in linh_chi.size():
		var f: Dictionary = linh_chi[i]
		if f.taken or absf(ppos.y - f.pos.y) > PICK_HEIGHT:
			continue
		var d := Vector2(ppos.x - f.pos.x, ppos.z - f.pos.z).length()
		if d < dist:
			dist = d
			best = {"list": linh_chi, "index": i, "id": "linh_chi"}
	for i in lan_rung.size():
		var f: Dictionary = lan_rung[i]
		if f.taken or absf(ppos.y - f.pos.y) > PICK_HEIGHT:
			continue
		var d := Vector2(ppos.x - f.pos.x, ppos.z - f.pos.z).length()
		if d < dist:
			dist = d
			best = {"list": lan_rung, "index": i, "id": "lan_rung"}
	return best


# Flat distance to the herb F would pick, INF if none in range.
func nearest_dist(ppos: Vector3) -> float:
	var found := _nearest(ppos)
	if found.is_empty():
		return INF
	var at: Vector3 = found.list[found.index].pos
	return Vector2(ppos.x - at.x, ppos.z - at.z).length()


func prompt(ppos: Vector3) -> String:
	var found := _nearest(ppos)
	if found.is_empty():
		return ""
	return "F · Hái %s" % Items.name_of(str(found.id))


func interact(ppos: Vector3) -> bool:
	var found := _nearest(ppos)
	if found.is_empty():
		return false
	var list: Array = found.list
	var f: Dictionary = list[found.index]
	f.taken = true
	if f.node != null:
		f.node.visible = false
	var id: String = str(found.id)
	var item_name: String = Items.name_of(id)
	if game != null:
		if game.get("player_skills") != null:
			game.player_skills.play_clip("Farm_Harvest", 1.0)
		var added: int = game.give_item(id, 1, false)
		if added > 0:
			game._toast("Hái được %s!" % item_name)
			# W1.13: really picked — note it in the album (one door).
			AlbumActions.note(game, "hoa", id, "vách núi")
			# W1.14: the pick is a diary line (spec §3.2 picked_herb).
			var dsvc = game.get("service")
			if dsvc != null:
				dsvc.request("diary_note", {"key": "picked_herb", "args": {"herb": id}})
		else:
			game._toast("Túi đầy — %s rơi mất!" % item_name)
	return true


# ---------------------------------------------------------- daily regrow (like FI3's fruit_regrow_check)

func regrow_check() -> bool:
	if game == null or not game.has_method("_aff_day"):
		return false
	var d: int = game._aff_day()
	if d == day:
		return false
	var first := day == -1
	day = d
	if first:
		return false # start of play / a load: SaveGame already decided
	for f in linh_chi:
		f.taken = false
		if f.node != null:
			f.node.visible = true
	for f in lan_rung:
		f.taken = false
		if f.node != null:
			f.node.visible = true
	return true


# ---------------------------------------------------------- save

func _taken_indices(list: Array) -> Array:
	var out := []
	for i in list.size():
		if list[i].taken:
			out.append(i)
	return out


func _apply_taken(list: Array, idxs: Array) -> void:
	var keep := {}
	for v in idxs:
		keep[int(v)] = true
	for i in list.size():
		var taken: bool = keep.has(i)
		list[i].taken = taken
		if list[i].node != null:
			list[i].node.visible = not taken


func to_dict() -> Dictionary:
	return {"day": day, "linh_taken": _taken_indices(linh_chi), "lan_taken": _taken_indices(lan_rung)}


func from_dict(d: Dictionary) -> void:
	var today := 0
	if game != null and game.has_method("_aff_day"):
		today = game._aff_day()
	day = today
	var same_day: bool = int(d.get("day", -2)) == today
	var lt: Array = d.get("linh_taken", []) if same_day else []
	var lat: Array = d.get("lan_taken", []) if same_day else []
	_apply_taken(linh_chi, lt)
	_apply_taken(lan_rung, lat)

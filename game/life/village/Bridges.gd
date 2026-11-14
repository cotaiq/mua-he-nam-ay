extends Node3D
# game/life/Bridges.gd — the village's four bridges made solid (bridges fix,
# 2026-09-27). scene.json gave them no walkable collision: only the terrain
# collides, the bridge GLBs are drawn only, and the export's "gap" entries
# (the holes cut through the canal banks for the bridges, top 99 bottom -99)
# had become 198 m tall invisible boxes standing across each bridge
# (SceneRebuilder._add_colliders skips them now). Here, on the normal static
# world layer (1), so the player, the bike and FootIK's rays all stand on
# them:
#
# - the arched stone footbridge (cầu đá vòm) over the canal at (7, -1.9): its
#   deck is a parabola, 0.705 m at the ends rising 0.8 m to 1.505 m (the
#   drawn slabs' top corners lie on it, within a centimetre); 24 convex
#   segments of it between the parapets, parapet colliders 0.9 m over the
#   deck on both sides, and at each end, where the drawn deck stopped in a
#   0.7 m sheer step, a stone approach ramp (drawn here) down to the bank;
# - the plank bridge over the canal at (7, -23), the plank footbridge by the
#   pond at (10, -101) (turned 19.5 degrees) and the plank pier at (19.5, 43):
#   the deck box (its drawn frame, raised to the plank tops), the pond
#   bridge's hand rails, and a plank gangway (drawn here) from each end that
#   stands on land down to the ground.
#
# arch_deck()/arch_ground() are the analytic heights SceneRebuilder's
# _ground_height() uses for the arch, the same surfaces as the colliders.

const ARCH_CX := 7.0
const ARCH_HALF := 2.5 # the parabola's half span (u = (x - CX) / HALF)
const ARCH_BASE := 0.705 # deck height at u = +-1
const ARCH_RISE := 0.8
const ARCH_X0 := 4.445 # the drawn deck's ends
const ARCH_X1 := 9.555
const DECK_Z := Vector2(-2.975, -0.975) # between the parapets
const PARAPET_Z := Vector2(-3.225, -0.725) # the parapets' outer faces
const PARAPET_X := Vector2(4.285, 9.53)
const PARAPET_H := 0.9 # over the deck (the drawn parapet is ~0.6: a child can't hop it)
const ARCH_RUN := 2.0 # the approach ramps' length, m
const BANK_Y := -0.05 # the canal bank (terrain collision) at the arch
const SEGMENTS := 24
# the plank bridges: base (frame) mesh, plank mesh, plank top height, rail meshes
const PLANK_BRIDGES := [
	{"id": "canal_planks", "base": "mesh_458", "planks": "mesh_459", "top": 0.4, "rails": []},
	{"id": "pond_bridge", "base": "mesh_465", "planks": "mesh_466", "top": 0.605, "rails": ["mesh_468", "mesh_467"]},
	{"id": "pier", "base": "mesh_474", "planks": "mesh_475", "top": 0.79, "rails": []},
]
const RAMP_DEG := 20.0

var game
var body: StaticBody3D
var ramps: Array = [] # [{from: Vector3, to: Vector3, half_w}] (VerifyGame, captures)
var _mat_cache := {}


# ------------------------------------------------------------ analytic

# The arch deck's height at x (the parabola through the drawn slab tops).
static func arch_deck(x: float) -> float:
	var u := (x - ARCH_CX) / ARCH_HALF
	return ARCH_BASE + ARCH_RISE * (1.0 - u * u)


# The arch's walkable height at (x, z): the deck (between the drawn deck
# ends, the parapets' strip included), or an approach ramp; -INF off it.
static func arch_ground(x: float, z: float) -> float:
	if x >= ARCH_X0 and x <= ARCH_X1 and z > -3.35 and z < -0.5:
		return arch_deck(x)
	if z < DECK_Z.x or z > DECK_Z.y:
		return -INF
	var end_y := arch_deck(ARCH_X0)
	if x < ARCH_X0 and x >= ARCH_X0 - ARCH_RUN:
		return lerpf(BANK_Y, end_y, (x - (ARCH_X0 - ARCH_RUN)) / ARCH_RUN)
	if x > ARCH_X1 and x <= ARCH_X1 + ARCH_RUN:
		return lerpf(BANK_Y, end_y, ((ARCH_X1 + ARCH_RUN) - x) / ARCH_RUN)
	return -INF


# The steepest the arch deck gets (at its ends), degrees.
static func arch_max_slope_deg() -> float:
	return rad_to_deg(atan(2.0 * ARCH_RISE / ARCH_HALF))


# ------------------------------------------------------------ setup

func setup(g) -> void:
	game = g
	name = "Bridges"
	body = StaticBody3D.new()
	body.name = "BridgeDecks"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	# the ground at the plank bridges' ends, before their own decks are in
	var feet := {}
	for b in PLANK_BRIDGES:
		feet[b.id] = _plank_frame(b)
	_arch()
	for b in PLANK_BRIDGES:
		_plank_bridge(b, feet[b.id])


func _arch() -> void:
	# the deck: convex slices of the parabola between the parapets
	for i in SEGMENTS:
		var xa := lerpf(ARCH_X0, ARCH_X1, float(i) / SEGMENTS)
		var xb := lerpf(ARCH_X0, ARCH_X1, float(i + 1) / SEGMENTS)
		_prism(xa, arch_deck(xa), xb, arch_deck(xb), DECK_Z.x - 0.01, DECK_Z.y + 0.01, 0.45)
		# the parapets, 0.9 m over the deck
		for pz in [[PARAPET_Z.x, DECK_Z.x], [DECK_Z.y, PARAPET_Z.y]]:
			_prism(xa, arch_deck(xa) + PARAPET_H, xb, arch_deck(xb) + PARAPET_H, pz[0], pz[1], PARAPET_H + 0.3)
	for pz in [[PARAPET_Z.x, DECK_Z.x], [DECK_Z.y, PARAPET_Z.y]]:
		var y0 := arch_deck(ARCH_X0) + PARAPET_H
		_prism(PARAPET_X.x, y0, ARCH_X0, y0, pz[0], pz[1], PARAPET_H + 0.6)
		_prism(ARCH_X1, y0, PARAPET_X.y, y0, pz[0], pz[1], PARAPET_H + 0.6)
	# approach ramps down to the bank, collided and drawn in the bridge's stone
	var end_y := arch_deck(ARCH_X0)
	var stone := _material_of("mesh_382")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for side in [-1.0, 1.0]:
		var top_x: float = ARCH_X0 if side < 0.0 else ARCH_X1
		var foot_x: float = top_x + side * ARCH_RUN
		var a := Vector3(foot_x, BANK_Y, 0.0)
		var c := Vector3(top_x, end_y, 0.0)
		_ramp_box(a, c, Vector2(DECK_Z.x - 0.02, DECK_Z.y + 0.02), 0.5, 0.4)
		ramps.append({"from": Vector3(foot_x, BANK_Y, (DECK_Z.x + DECK_Z.y) * 0.5), "to": Vector3(top_x, end_y, (DECK_Z.x + DECK_Z.y) * 0.5), "half_w": (DECK_Z.y - DECK_Z.x) * 0.5})
		_stone_ramp(st, foot_x, top_x, end_y)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "ArchApproaches"
	mi.mesh = st.commit()
	mi.material_override = stone
	add_child(mi)


# A convex slice: top edge from (xa, ya) to (xb, yb), `depth` deep, z0..z1.
func _prism(xa: float, ya: float, xb: float, yb: float, z0: float, z1: float, depth: float) -> void:
	var pts := PackedVector3Array()
	for z in [z0, z1]:
		pts.append(Vector3(xa, ya, z))
		pts.append(Vector3(xb, yb, z))
		pts.append(Vector3(xa, ya - depth, z))
		pts.append(Vector3(xb, yb - depth, z))
	var sh := ConvexPolygonShape3D.new()
	sh.points = pts
	var cs := CollisionShape3D.new()
	cs.shape = sh
	body.add_child(cs)


# A ramp box along x: its top face from a (foot) to c (top), across z span,
# `t` thick, reaching `extra` further out under the ground at the foot.
func _ramp_box(a: Vector3, c: Vector3, zs: Vector2, t: float, extra: float) -> void:
	var dir := Vector3(c.x - a.x, c.y - a.y, 0.0).normalized()
	a -= dir * extra
	var along := c - a
	along.z = 0.0
	var n := dir.cross(Vector3.BACK) if dir.x > 0.0 else Vector3.BACK.cross(dir)
	if n.y < 0.0:
		n = -n
	var basis := Basis(dir, n, dir.cross(n))
	var mid := Vector3((a.x + c.x) * 0.5, (a.y + c.y) * 0.5, (zs.x + zs.y) * 0.5)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(along.length(), t, zs.y - zs.x)
	cs.shape = bs
	cs.transform = Transform3D(basis, mid - n * (t * 0.5))
	body.add_child(cs)


# The drawn stone approach: a wedge of dressed stone slabs, a kerb each side.
func _stone_ramp(st: SurfaceTool, foot_x: float, top_x: float, end_y: float) -> void:
	var z0 := PARAPET_Z.x + 0.03
	var z1 := PARAPET_Z.y - 0.03
	var y_at := func(x: float) -> float: return lerpf(BANK_Y, end_y, (x - foot_x) / (top_x - foot_x))
	var slabs := 6
	for i in slabs:
		var xa := lerpf(foot_x, top_x, float(i) / slabs)
		var xb := lerpf(foot_x, top_x, float(i + 1) / slabs)
		var ya: float = y_at.call(xa)
		var yb: float = y_at.call(xb)
		var tint := Color(1, 1, 1) * (0.88 + 0.16 * _hash(xa, 3.0))
		st.set_color(tint)
		# the slab: top from (xa, ya) to (xb, yb) over the deck width, down to below the bank
		var gap := 0.012 * signf(xb - xa)
		_wedge(st, xa + gap, ya, xb - gap, yb, DECK_Z.x + 0.01, DECK_Z.y - 0.01, BANK_Y - 0.25)
		# the kerbs, 12 cm proud
		_wedge(st, xa, ya + 0.12, xb, yb + 0.12, z0, DECK_Z.x + 0.01, BANK_Y - 0.25)
		_wedge(st, xa, ya + 0.12, xb, yb + 0.12, DECK_Z.y - 0.01, z1, BANK_Y - 0.25)


# A solid whose top runs from (xa, ya) to (xb, yb), flat bottom at y_bot.
func _wedge(st: SurfaceTool, xa: float, ya: float, xb: float, yb: float, z0: float, z1: float, y_bot: float) -> void:
	if xa > xb:
		var t := xa
		xa = xb
		xb = t
		t = ya
		ya = yb
		yb = t
	var p := [Vector3(xa, ya, z0), Vector3(xb, yb, z0), Vector3(xb, yb, z1), Vector3(xa, ya, z1), Vector3(xa, y_bot, z0), Vector3(xb, y_bot, z0), Vector3(xb, y_bot, z1), Vector3(xa, y_bot, z1)]
	var c := Vector3((xa + xb) * 0.5, (ya + yb + 2.0 * y_bot) * 0.25, (z0 + z1) * 0.5)
	for f in [[0, 1, 2, 3], [4, 5, 6, 7], [0, 1, 5, 4], [3, 2, 6, 7], [0, 3, 7, 4], [1, 2, 6, 5]]:
		var q: Array = [p[f[0]], p[f[1]], p[f[2]], p[f[3]]]
		var out: Vector3 = (q[0] + q[1] + q[2] + q[3]) * 0.25 - c
		_tri(st, q[0], q[1], q[2], out)
		_tri(st, q[0], q[2], q[3], out)


# --- the plank bridges

# The bridge's frame (base box corners, from its drawn mesh): {centre, long
# (unit, flat), half_len, half_w, ends: [{top, foot}]} with each end's
# ground height found before any deck is in; {} if the mesh is missing.
func _plank_frame(b: Dictionary) -> Dictionary:
	var mi := _drawn(str(b.base))
	if mi == null or mi.mesh == null:
		return {}
	var faces: PackedVector3Array = mi.global_transform * mi.mesh.get_faces()
	var corners: Array = []
	for v in faces:
		var dup := false
		for c in corners:
			if (c as Vector3).distance_to(v) < 0.01:
				dup = true
				break
		if not dup:
			corners.append(v)
	if corners.size() != 8:
		return {}
	var top: Array = corners.duplicate()
	top.sort_custom(func(a, b): return a.y > b.y)
	top = top.slice(0, 4)
	var c0: Vector3 = top[0]
	var others: Array = top.slice(1)
	others.sort_custom(func(a, b): return c0.distance_to(a) < c0.distance_to(b))
	var e1: Vector3 = others[0] - c0
	var e2: Vector3 = others[1] - c0
	e1.y = 0.0
	e2.y = 0.0
	var long := e1 if e1.length() > e2.length() else e2
	var short := e2 if e1.length() > e2.length() else e1
	var centre := Vector3.ZERO
	for v in top:
		centre += v
	centre /= 4.0
	var frame := {"centre": Vector3(centre.x, float(b.top), centre.z), "long": long.normalized(), "half_len": long.length() * 0.5, "half_w": short.length() * 0.5, "bottom": corners.map(func(v): return v.y).min(), "ends": []}
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	for s in [-1.0, 1.0]:
		var edge: Vector3 = frame.centre + frame.long * (frame.half_len * s)
		var rise_guess: float = float(b.top) - BANK_Y
		var run: float = maxf(0.6, rise_guess / tan(deg_to_rad(RAMP_DEG)))
		var foot: Vector3 = edge + frame.long * (run * s)
		var gy := BANK_Y
		if space != null:
			var q := PhysicsRayQueryParameters3D.create(Vector3(foot.x, float(b.top) + 2.0, foot.z), Vector3(foot.x, -3.0, foot.z), 1)
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and float(hit.position.y) < float(b.top) - 0.05:
				gy = float(hit.position.y)
		foot.y = gy
		var wet := false
		for w in game.water_spots:
			if Vector2(foot.x - float(w[0]), foot.z - float(w[1])).length() < 1.6:
				wet = true
		frame.ends.append({"top": Vector3(edge.x, float(b.top), edge.z), "foot": foot, "wet": wet})
	return frame


func _plank_bridge(b: Dictionary, frame: Dictionary) -> void:
	if frame.is_empty():
		push_warning("Bridges: no frame for " + str(b.id))
		return
	var long: Vector3 = frame.long
	var side := Vector3(-long.z, 0.0, long.x)
	var basis := Basis(long, Vector3.UP, long.cross(Vector3.UP))
	# the deck: the frame box raised to the plank tops
	var top: float = frame.centre.y
	var bottom: float = frame.bottom
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(frame.half_len * 2.0, top - bottom, frame.half_w * 2.0)
	cs.shape = bs
	cs.transform = Transform3D(basis, Vector3(frame.centre.x, (top + bottom) * 0.5, frame.centre.z))
	body.add_child(cs)
	# rails: each drawn rail/post box as a convex collider
	for rn in b.rails:
		_mesh_boxes(str(rn))
	# gangways from the ends that stand on land
	var wood := _material_of(str(b.planks))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var any := false
	for e in frame.ends:
		if e.wet:
			continue
		var t: Vector3 = e.top
		var f: Vector3 = e.foot
		if t.y - f.y < 0.08:
			continue
		var out := (f - t)
		out.y = 0.0
		var run := out.length()
		out = out.normalized()
		var half_w: float = minf(frame.half_w, 0.75)
		# collider: a tilted box, top from the foot (just under the ground) to the deck edge
		var dir := Vector3(-out.x * run, t.y - f.y, -out.z * run).normalized() # up the gangway
		var n := dir.cross(out.cross(Vector3.UP)).normalized()
		if n.y < 0.0:
			n = -n
		var a := f - dir * 0.3
		var len := a.distance_to(t)
		var rb := Basis(dir, n, dir.cross(n)).orthonormalized()
		var rcs := CollisionShape3D.new()
		var rbs := BoxShape3D.new()
		rbs.size = Vector3(len, 0.25, half_w * 2.0)
		rcs.shape = rbs
		rcs.transform = Transform3D(rb, (a + t) * 0.5 - n * 0.125)
		body.add_child(rcs)
		ramps.append({"from": f, "to": t, "half_w": half_w})
		_gangway(st, f, t, half_w)
		any = true
	if any:
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.name = "Gangway_" + str(b.id)
		mi.mesh = st.commit()
		mi.material_override = wood
		add_child(mi)


# A plank gangway from foot f up to the deck edge t: two stringers and
# cross planks with gaps, each plank a little different.
func _gangway(st: SurfaceTool, f: Vector3, t: Vector3, half_w: float) -> void:
	var along := t - f
	var flat := Vector3(along.x, 0.0, along.z)
	var side := Vector3(-flat.z, 0.0, flat.x).normalized()
	var dir := along.normalized()
	var n := dir.cross(side)
	if n.y < 0.0:
		n = -n
	var basis := Basis(side, n, dir).orthonormalized()
	var len := along.length()
	for s in [-1.0, 1.0]:
		var c: Vector3 = f + along * 0.5 + side * (half_w - 0.05) * s - n * 0.09
		st.set_color(Color(0.8, 0.8, 0.8))
		_obox(st, c, Vector3(0.08, 0.14, len), basis)
	var count := maxi(3, int(len / 0.2))
	for i in count:
		var u := (float(i) + 0.5) / float(count)
		var c := f + along * u - n * 0.015
		st.set_color(Color(1, 1, 1) * (0.82 + 0.25 * _hash(c.x, c.z)))
		_obox(st, c, Vector3(half_w * 2.0 - 0.02 * _hash(c.z, c.x), 0.04, len / count - 0.025), basis)


# Convex colliders for every 12-triangle box of a drawn mesh (rails, posts).
func _mesh_boxes(n: String) -> void:
	var mi := _drawn(n)
	if mi == null or mi.mesh == null:
		return
	var faces: PackedVector3Array = mi.global_transform * mi.mesh.get_faces()
	if faces.size() % 36 != 0:
		return
	for k in range(0, faces.size(), 36):
		var pts := faces.slice(k, k + 36)
		var uniq: Array = []
		for v in pts:
			if uniq.all(func(u): return (u as Vector3).distance_to(v) > 0.005):
				uniq.append(v)
		if uniq.size() != 8:
			continue # not one box: the mesh's faces aren't grouped by box
		var sh := ConvexPolygonShape3D.new()
		sh.points = pts
		var cs := CollisionShape3D.new()
		cs.shape = sh
		body.add_child(cs)


# ------------------------------------------------------------ helpers

func _drawn(n: String) -> MeshInstance3D:
	var node: Node = game.scene_root.find_child(n, true, false)
	if node is MeshInstance3D:
		return node
	if node != null:
		for mi in node.find_children("", "MeshInstance3D", true, false):
			return mi
	return null


func _material_of(n: String) -> Material:
	if _mat_cache.has(n):
		return _mat_cache[n]
	var mi := _drawn(n)
	var m: Material = mi.get_active_material(0) if mi != null and mi.mesh != null else null
	if m == null:
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(0.55, 0.52, 0.47)
		m = sm
	_mat_cache[n] = m
	return m


func _obox(st: SurfaceTool, c: Vector3, s: Vector3, b: Basis) -> void:
	var ax := b.x * (s.x * 0.5)
	var ay := b.y * (s.y * 0.5)
	var az := b.z * (s.z * 0.5)
	for f in [[ax, ay, az], [-ax, ay, az], [ay, az, ax], [-ay, az, ax], [az, ax, ay], [-az, ax, ay]]:
		var nn: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		_tri(st, c + nn - u - v, c + nn + u - v, c + nn + u + v, nn)
		_tri(st, c + nn - u - v, c + nn + u + v, c + nn - u + v, nn)


static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	if (a - c).cross(a - b).dot(outward) < 0.0:
		var t := b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


static func _hash(a: float, b: float) -> float:
	var n := sin(a * 12.9898 + b * 78.233) * 43758.5453
	return n - floorf(n)

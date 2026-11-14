extends RefCounted
# The jungle round Hang Dơi (wave 4 cave polish): a dense, gloomy tropical
# forest within ~44 m of the mouth, moss over its rim and a curtain of
# hanging vines across it.
#
#  * plan() places everything from the heightfield and the cave's frame
#    alone (the unit tests run it headless): tall broadleaf trees with
#    buttress roots and lianas, bamboo clumps, fallen logs, understory
#    shrubs, elephant ears (alocasia), ferns, grass tufts along the side
#    trail, moss cushions on the cliff's ledges, vines hanging over the
#    mouth and creepers climbing the rock beside it.
#    Trunks, bamboo and logs keep TRUNK_TRAIL m off the side trail and the
#    footpath and stay off the apron; shrubs, ferns and elephant ears keep
#    PLANT_TRAIL m off the trails and off the apron; only tufts edge them.
#    Over the middle of the mouth the vines stop WALK_CLEAR m above the
#    floor, so the player walks in under them (they have no collision and
#    part around the player anyway).
#  * build() turns the plan into one MultiMesh per kind and variant (small
#    plants without shadows and with visibility ranges), trunk colliders
#    like the mountain's own trees, one mesh of vines, a low mist (a fog
#    volume whose density hugs the ground), mossy rim blocks, and a moss
#    blend on the terrain and the entrance rock round the mouth
#    (shaders/cave_moss.gdshaderinc). Cave.update_environment() dims the
#    ambient a little under the canopy (gloom_at()).

const Geo = preload("res://RealismGeo.gd")
const FoliageCards = preload("res://game/FoliageCards.gd")

const RADIUS := 44.0 # the jungle's reach from the mouth
const CORE := 27.0 # full density inside this
const TRUNK_TRAIL := 3.0
const PLANT_TRAIL := 1.7
const SINK := 0.35 # trunks go this far below the lowest ground under them
const WALK_CLEAR := 2.05 # m over the mouth's floor the vines leave free in its middle
const WALK_HALF := 1.1 # half width of that gap
# tree kinds: [height, crown spread, limbs, trunk radius]
const TREE_KINDS := [[21.0, 6.6, 6, 0.46], [16.5, 5.6, 5, 0.38], [12.5, 4.6, 4, 0.3], [7.5, 2.7, 3, 0.17]]
const TREE_ODDS := [0.2, 0.36, 0.26, 0.18]

var cave
var mtn
var game
var ok := false
var _rng := RandomNumberGenerator.new()
var _mr := RandomNumberGenerator.new() # mesh building
var _noise := FastNoiseLite.new()
var _trail_hash := {}
var _avoid: Array = [] # [Vector2, radius]: herbs, summits, chests
var _solid: Grid
var _plants: Grid
var _trunks: Grid

# ---- the plan
var trees: Array = [] # [base Vector3, scale, yaw, kind]
var bamboo: Array = [] # [base Vector3, scale, yaw, variant]
var logs: Array = [] # [end a Vector3, end b Vector3, radius]
var shrubs: Array = [] # [pos Vector3, scale, yaw, variant]
var ears: Array = []
var ferns: Array = []
var tufts: Array = []
var cushions: Array = [] # Transform3D
var vines: Array = [] # {"pts": Array[Vector3], "root_y", "phase", "leafy", "creeper", "nrm": Array[Vector3]}

# ---- the scene
var root: Node3D
var body: StaticBody3D
var vine_mesh: MeshInstance3D
var mist: FogVolume
var leaf_mat: Material
var vine_mat: ShaderMaterial
var ear_mat: ShaderMaterial
var fern_mat: ShaderMaterial
var rock_moss: ShaderMaterial
var log_moss: ShaderMaterial
var cushion_moss: ShaderMaterial


class Grid:
	var cell := 2.0
	var cells := {}

	func _init(c := 2.0) -> void:
		cell = c

	func add(p: Vector2, r: float) -> void:
		var k := Vector2i(floori(p.x / cell), floori(p.y / cell))
		if not cells.has(k):
			cells[k] = []
		cells[k].append(Vector3(p.x, p.y, r))

	func clear_of(p: Vector2, r: float) -> bool:
		var k := Vector2i(floori(p.x / cell), floori(p.y / cell))
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				for q in cells.get(k + Vector2i(dx, dz), []):
					if Vector2(q.x, q.y).distance_to(p) < r + q.z:
						return false
		return true


# The moss round the mouth (cave_moss.gdshaderinc) on any material that
# includes it: the terrain, the cave rock, the mossy rocks and logs.
static func apply_moss(m: ShaderMaterial, mouth: Vector3, bias := 0.0) -> void:
	if m == null:
		return
	m.set_shader_parameter("moss_centre", mouth)
	m.set_shader_parameter("moss_shape", Vector4(3.4, 9.5, 2.4, 1.0))
	m.set_shader_parameter("jungle_shape", Vector4(CORE, RADIUS, 0.85, 0.8))
	m.set_shader_parameter("moss_bias", bias)


# ---------------------------------------------------------------- queries

# (s along the cave's axis into the mountain, l to its right) of a point
func sl(x: float, z: float) -> Vector2:
	var d := Vector3(x - cave.mouth.x, 0.0, z - cave.mouth.z)
	return Vector2(d.dot(cave.fwd), d.dot(cave.right))


func trail_dist(x: float, z: float) -> float:
	var best := 5.0
	var c := Vector2i(floori(x / 2.0), floori(z / 2.0))
	var p := Vector2(x, z)
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			for q in _trail_hash.get(c + Vector2i(dx, dz), []):
				best = minf(best, p.distance_to(q))
	return best


# The apron, the mouth and the foot of the cliff round it (no trunks).
func on_apron(x: float, z: float, y: float, margin := 0.0) -> bool:
	var q := sl(x, z)
	return q.x > -8.0 - margin and q.x < 4.5 + margin and absf(q.y) < 6.5 + margin and y < cave.floor0 + 4.5


# Inside the mouth's opening (the cut through the cliff), grown by `grow`.
func in_hole(l: float, y: float, grow := 1.0) -> bool:
	var pr: Vector2 = cave.profile(0.0)
	var e := Vector2(l / (pr.x * grow), (y - cave.floor0 - cave.K_CUT * pr.y) / (pr.y * grow))
	return e.length() < 1.0


# 0 .. 1: how deep in the jungle p is (Cave dims the ambient by it)
func gloom_at(p: Vector3) -> float:
	if not ok:
		return 0.0
	var d := Vector2(p.x - cave.mouth.x, p.z - cave.mouth.z).length()
	var h: float = mtn.height(p.x, p.z)
	return (1.0 - smoothstep(CORE - 6.0, RADIUS - 4.0, d)) * (1.0 - smoothstep(6.0, 18.0, p.y - h))


func _ground_ok(x: float, z: float, max_slope: float) -> bool:
	if not mtn.in_zone(x, z):
		return false
	if mtn.height(x, z) < 2.0: # the valley floor and the river under the mountain
		return false
	return mtn.slope_at(x, z) <= max_slope


func _avoided(x: float, z: float) -> bool:
	for a in _avoid:
		if Vector2(x, z).distance_to(a[0]) < a[1]:
			return true
	return false


# The small plants: off the trails, off the apron (except right at the
# cliff's foot beside the mouth, off the trodden ground).
func _plant_ok(x: float, z: float, y: float, trail_min: float) -> bool:
	if trail_dist(x, z) < trail_min:
		return false
	if cave._keep_clear(x, z, y):
		var q := sl(x, z)
		if not (absf(q.y) >= 5.2 and q.x >= -1.5):
			return false
	return not _avoided(x, z)


func _density(d: float) -> float:
	return 1.0 if d < CORE else lerpf(1.0, 0.2, clampf((d - CORE) / (RADIUS - CORE), 0.0, 1.0))


func _random_point(reach: float) -> Vector3:
	var a := _rng.randf() * TAU
	var r := reach * sqrt(_rng.randf())
	return Vector3(cave.mouth.x + cos(a) * r, 0.0, cave.mouth.z + sin(a) * r)


# Where the rock begins along the cave's axis at (l, y): the cliff face.
func face_s(l: float, y: float, from := -3.0) -> float:
	var sa := from
	while sa < 8.0:
		var q: Vector3 = cave.mouth + cave.fwd * sa + cave.right * l
		if mtn.height(q.x, q.z) > y:
			return sa
		sa += 0.05
	return 8.0


# The top of the cliff over the mouth at l: (s, height)
func brink(l: float) -> Vector2:
	var s0 := face_s(l, cave.floor0 + 1.0)
	var s := s0
	var steep := false
	while s < s0 + 7.0:
		var q0: Vector3 = cave.mouth + cave.fwd * (s - 0.25) + cave.right * l
		var q1: Vector3 = cave.mouth + cave.fwd * (s + 0.25) + cave.right * l
		var g: float = (mtn.height(q1.x, q1.z) - mtn.height(q0.x, q0.z)) / 0.5
		if g > 1.4:
			steep = true
		elif steep and g < 1.0:
			break
		s += 0.1
	var q: Vector3 = cave.mouth + cave.fwd * s + cave.right * l
	return Vector2(s, mtn.height(q.x, q.z))


func _terrain_normal(x: float, z: float) -> Vector3:
	var gx: float = mtn.height(x + 0.3, z) - mtn.height(x - 0.3, z)
	var gz: float = mtn.height(x, z + 0.3) - mtn.height(x, z - 0.3)
	return Vector3(-gx, 0.6, -gz).normalized()


# ---------------------------------------------------------------- plan

func plan(c, avoid_points: Array = []) -> void:
	cave = c
	mtn = c.mtn
	ok = false
	if cave == null or not cave.ok:
		return
	_rng.seed = 60917
	_noise.seed = 3131
	_noise.frequency = 0.08
	_index_trails()
	_avoid = avoid_points.duplicate()
	for sp in mtn.summits:
		_avoid.append([Vector2(sp.x, sp.z), 8.0])
	_solid = Grid.new(2.0)
	_plants = Grid.new(2.0)
	_trunks = Grid.new(4.0)
	_plan_trees()
	_plan_bamboo()
	_plan_logs()
	_plan_understory()
	_plan_tufts()
	_plan_vines()
	_plan_creepers()
	_plan_cushions()
	ok = true


func _index_trails() -> void:
	_trail_hash.clear()
	for line in [cave.side_trail, mtn.trail]:
		for i in line.size():
			var a: Vector3 = line[i]
			var b: Vector3 = line[mini(i + 1, line.size() - 1)]
			var steps := maxi(1, int(ceil(Vector2(b.x - a.x, b.z - a.z).length() / 0.5)))
			for k in steps:
				var p := a.lerp(b, float(k) / steps)
				if Vector2(p.x - cave.mouth.x, p.z - cave.mouth.z).length() > RADIUS + 12.0:
					continue
				var key := Vector2i(floori(p.x / 2.0), floori(p.z / 2.0))
				if not _trail_hash.has(key):
					_trail_hash[key] = []
				_trail_hash[key].append(Vector2(p.x, p.z))


func _pick_kind(big: bool) -> int:
	if big:
		return 0 if _rng.randf() < 0.45 else 1
	var u := _rng.randf()
	for k in TREE_ODDS.size():
		u -= TREE_ODDS[k]
		if u <= 0.0:
			return k
	return TREE_ODDS.size() - 1


func _plan_trees() -> void:
	trees.clear()
	# framing trees first: over the cliff above the mouth, both sides of the
	# apron and below it, so their crowns shade the approach
	var keys := [[5.5, 2.5], [6.5, -2.5], [-2.5, 10.5], [-3.0, -10.5], [-9.0, 9.5], [-9.5, -9.5], [-14.5, 4.0], [-15.0, -4.5], [3.0, 10.0], [3.5, -9.5], [9.0, 6.5], [9.5, -6.0], [-6.0, 13.0], [-6.5, -13.0]]
	var cands: Array = []
	for ki in keys.size():
		for t in 10:
			var k: Array = keys[ki]
			cands.append([cave.mouth + cave.fwd * (k[0] + _rng.randf_range(-1.8, 1.8)) + cave.right * (k[1] + _rng.randf_range(-1.8, 1.8)), ki])
	for i in 2000:
		cands.append([_random_point(RADIUS), -1])
	var key_done := {}
	for cd in cands:
		var ki: int = cd[1]
		if ki >= 0 and key_done.has(ki):
			continue
		var p: Vector3 = cd[0]
		var d := Vector2(p.x - cave.mouth.x, p.z - cave.mouth.z).length()
		if d > RADIUS or (ki < 0 and _rng.randf() > _density(d)):
			continue
		var kind := _pick_kind(ki >= 0)
		if not _ground_ok(p.x, p.z, 0.92):
			continue
		var h: float = mtn.height(p.x, p.z)
		var r_trunk: float = TREE_KINDS[kind][3]
		var gm: float = mtn.ground_min(p.x, p.z, maxf(1.0, r_trunk * 2.6))
		if h - gm > 0.9: # at a cliff's edge
			continue
		if trail_dist(p.x, p.z) < TRUNK_TRAIL + r_trunk * 1.5 or on_apron(p.x, p.z, h, 1.5) or _avoided(p.x, p.z):
			continue
		if trees.size() >= 100:
			break
		var rad := 1.6 if kind == 3 else 2.8
		if not _trunks.clear_of(Vector2(p.x, p.z), rad):
			continue
		var yaw := _rng.randf() * TAU
		if d < 20.0:
			# lean toward the mouth: the crown reaches out over the apron
			var to := Vector2(cave.mouth.x - p.x, cave.mouth.z - p.z).normalized()
			yaw = atan2(-to.y, to.x) + _rng.randf_range(-0.45, 0.45)
		trees.append([Vector3(p.x, minf(gm, h) - SINK, p.z), _rng.randf_range(0.88, 1.12), yaw, kind])
		_trunks.add(Vector2(p.x, p.z), rad)
		_solid.add(Vector2(p.x, p.z), r_trunk * 2.6 + 0.3)
		if ki >= 0:
			key_done[ki] = true


func _plan_bamboo() -> void:
	bamboo.clear()
	for i in 600:
		if bamboo.size() >= 11:
			break
		var p := _random_point(RADIUS * 0.95)
		var d := Vector2(p.x - cave.mouth.x, p.z - cave.mouth.z).length()
		if d < 9.0 or _rng.randf() > _density(d) or not _ground_ok(p.x, p.z, 0.85):
			continue
		var h: float = mtn.height(p.x, p.z)
		var sc := _rng.randf_range(0.8, 1.15)
		var gm: float = mtn.ground_min(p.x, p.z, 0.7 * sc)
		if h - gm > 1.0 or trail_dist(p.x, p.z) < 3.6 or on_apron(p.x, p.z, h, 2.0) or _avoided(p.x, p.z):
			continue
		if not _trunks.clear_of(Vector2(p.x, p.z), 2.2):
			continue
		bamboo.append([Vector3(p.x, gm - SINK, p.z), sc, _rng.randf() * TAU, _rng.randi() % 2])
		_trunks.add(Vector2(p.x, p.z), 2.2)
		_solid.add(Vector2(p.x, p.z), 1.1 * sc)


func _plan_logs() -> void:
	logs.clear()
	for i in 500:
		if logs.size() >= 8:
			break
		var p := _random_point(RADIUS * 0.85)
		if not _ground_ok(p.x, p.z, 0.8):
			continue
		var gx: float = mtn.height(p.x + 0.7, p.z) - mtn.height(p.x - 0.7, p.z)
		var gz: float = mtn.height(p.x, p.z + 0.7) - mtn.height(p.x, p.z - 0.7)
		var dir := Vector2(-gz, gx)
		dir = dir.normalized() if dir.length() > 0.05 else Vector2.RIGHT
		dir = dir.rotated(_rng.randf_range(-0.45, 0.45))
		var length := _rng.randf_range(3.5, 7.0)
		var r := _rng.randf_range(0.22, 0.42)
		var a2 := Vector2(p.x, p.z) - dir * length * 0.5
		var b2 := Vector2(p.x, p.z) + dir * length * 0.5
		var ya: float = mtn.height(a2.x, a2.y) + r * 0.45
		var yb: float = mtn.height(b2.x, b2.y) + r * 0.45
		var good := absf(ya - yb) / length < 0.5
		for k in 7:
			if not good:
				break
			var t := float(k) / 6.0
			var q := a2.lerp(b2, t)
			var hq: float = mtn.height(q.x, q.y)
			var line := lerpf(ya, yb, t)
			if line - r > hq + 0.18 or line + r * 0.2 < hq:
				good = false # floating over a hollow, or buried in a hump
			elif not mtn.in_zone(q.x, q.y) or hq < 2.0 or trail_dist(q.x, q.y) < TRUNK_TRAIL or on_apron(q.x, q.y, hq, 1.0) or cave._keep_clear(q.x, q.y, hq) or _avoided(q.x, q.y):
				good = false
			elif not _solid.clear_of(q, r + 0.4):
				good = false
		if not good:
			continue
		logs.append([Vector3(a2.x, ya, a2.y), Vector3(b2.x, yb, b2.y), r])
		for k in 7:
			_solid.add(a2.lerp(b2, float(k) / 6.0), r + 0.3)


func _plan_understory() -> void:
	shrubs.clear()
	ears.clear()
	ferns.clear()
	# elephant ears framing the mouth: at the cliff's foot beside it and
	# along the apron's edges
	var ear_keys := [[-0.6, 5.6], [-0.4, -5.7], [-2.5, 7.0], [-2.8, -7.1], [-5.0, 7.2], [-5.4, -7.0], [-8.4, 5.2], [-8.6, -5.0], [0.3, 6.6], [0.2, -6.8], [-1.4, 8.4], [-1.6, -8.3]]
	var cands: Array = []
	for k in ear_keys:
		for t in 5:
			cands.append([cave.mouth + cave.fwd * (k[0] + _rng.randf_range(-0.7, 0.7)) + cave.right * (k[1] + _rng.randf_range(-0.6, 0.6)), 1, true])
	for i in 1400:
		cands.append([_random_point(RADIUS), 1, false])
	for i in 3400:
		cands.append([_random_point(RADIUS), 0, false])
	for i in 4200:
		cands.append([_random_point(RADIUS), 2, false])
	for cd in cands:
		var kind: int = cd[1] # 0 shrub, 1 elephant ear, 2 fern
		var p: Vector3 = cd[0]
		var d := Vector2(p.x - cave.mouth.x, p.z - cave.mouth.z).length()
		if d > RADIUS or (not cd[2] and _rng.randf() > _density(d)):
			continue
		var cap: int = [300, 120, 360][kind]
		var list: Array = [shrubs, ears, ferns][kind]
		if list.size() >= cap:
			continue
		if not _ground_ok(p.x, p.z, [1.0, 0.95, 1.08][kind]):
			continue
		var h: float = mtn.height(p.x, p.z)
		var sc: float
		var r: float
		match kind:
			0:
				sc = _rng.randf_range(1.1, 2.0)
				r = 0.7 * sc
			1:
				sc = _rng.randf_range(0.85, 1.45)
				r = 0.75 * sc
			_:
				sc = _rng.randf_range(0.8, 1.5)
				r = 0.5 * sc
		if not _plant_ok(p.x, p.z, h, PLANT_TRAIL + r * 0.3):
			continue
		if not _solid.clear_of(Vector2(p.x, p.z), 0.45) or not _plants.clear_of(Vector2(p.x, p.z), r * 0.75):
			continue
		# elephant ears like the damp: hollows, gullies, near logs and the cliff foot
		if kind == 1 and not cd[2]:
			var lush: float = mtn.mask_at(p.x, p.z).b
			if _rng.randf() > 0.35 + lush * 0.8:
				continue
		var y: float = mtn.ground_min(p.x, p.z, 0.25 * sc) - 0.06
		list.append([Vector3(p.x, y, p.z), sc, _rng.randf() * TAU, _rng.randi() % 3])
		_plants.add(Vector2(p.x, p.z), r * 0.75)


func _plan_tufts() -> void:
	tufts.clear()
	var trail: Array = cave.side_trail
	for i in trail.size():
		var a: Vector3 = trail[maxi(i - 1, 0)]
		var b: Vector3 = trail[mini(i + 1, trail.size() - 1)]
		var t := Vector2(b.x - a.x, b.z - a.z).normalized()
		var n := Vector2(-t.y, t.x)
		for sgn in [-1.0, 1.0]:
			if _rng.randf() > 0.75:
				continue
			var q: Vector2 = Vector2(trail[i].x, trail[i].z) + n * sgn * _rng.randf_range(1.05, 1.8) + t * _rng.randf_range(-0.4, 0.4)
			_add_tuft(q)
	# the apron's edges
	for i in 60:
		var s := _rng.randf_range(-8.5, 0.5)
		var l := _rng.randf_range(4.6, 6.6) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var q3: Vector3 = cave.mouth + cave.fwd * s + cave.right * l
		_add_tuft(Vector2(q3.x, q3.z))


func _add_tuft(q: Vector2) -> void:
	if not mtn.in_zone(q.x, q.y) or mtn.slope_at(q.x, q.y) > 1.1 or trail_dist(q.x, q.y) < 0.95:
		return
	var f := sl(q.x, q.y)
	if f.x > -1.5 and absf(f.y) < 3.6:
		return # not in the mouth
	var y: float = mtn.ground_min(q.x, q.y, 0.15) - 0.04
	tufts.append([Vector3(q.x, y, q.y), _rng.randf_range(0.8, 1.35), _rng.randf() * TAU, _rng.randi() % 2])


# Vines hanging over the mouth: from the cliff's brink above it, and from
# the rim round the opening. Each hangs straight down (draping over any
# rock that bulges out under it) to its own length; over the middle of the
# mouth none comes lower than WALK_CLEAR over the floor.
func _plan_vines() -> void:
	vines.clear()
	var pr: Vector2 = cave.profile(0.0)
	var roots: Array = [] # [l, y, s]
	var l := -7.2
	while l < 7.2:
		var dens := 0.95 if absf(l) < pr.x + 0.8 else lerpf(0.75, 0.25, clampf((absf(l) - pr.x - 0.8) / 4.0, 0.0, 1.0))
		if _rng.randf() < dens:
			var b := brink(l)
			var y := b.y - _rng.randf_range(0.05, 0.45)
			roots.append([l, y, face_s(l, y, b.x - 2.0) - 0.06])
		l += _rng.randf_range(0.11, 0.24)
	var th := 0.22
	while th < PI - 0.22:
		var e: float = cave.hole_factor(th)
		var lat: float = pr.x * e * cos(th) * 1.08
		var up: float = cave.K_CUT * pr.y + pr.y * e * sin(th) * 1.08 + 0.3
		roots.append([lat, cave.floor0 + up, face_s(lat, cave.floor0 + up) - 0.42])
		th += _rng.randf_range(0.06, 0.12)
	for r in roots:
		_hang_vine(r[0], r[1], r[2])


func _hang_vine(l0: float, y0: float, s0: float) -> void:
	var al := absf(l0)
	var ground_y: float = cave.floor0
	var yend: float
	if al < WALK_HALF:
		yend = cave.floor0 + _rng.randf_range(WALK_CLEAR + 0.1, 3.0)
	elif al < 2.3:
		yend = cave.floor0 + _rng.randf_range(1.25, 2.6)
	elif al < 4.8:
		yend = cave.floor0 + _rng.randf_range(1.1, 2.5) # over the fallen blocks at the jambs
	else:
		yend = ground_y + _rng.randf_range(-1.0, 1.6)
	if _rng.randf() < 0.3:
		yend += _rng.randf_range(0.4, 2.2)
	yend = minf(yend, y0 - 0.45)
	var ph := _rng.randf()
	var pts: Array[Vector3] = []
	var s := s0
	var y := y0
	var sprev := s0 - 2.0
	while y > yend:
		var lw := l0 + sin(y * 1.7 + ph * 9.0) * 0.05
		var face := face_s(lw, y, sprev - 1.0)
		sprev = face
		var clear := 0.1
		if in_hole(lw, y, 1.5) and not in_hole(lw, y, 0.98):
			clear = 0.45 # in front of the rim's blocks
		s = minf(s, face - clear)
		var p: Vector3 = cave.mouth + cave.fwd * s + cave.right * lw
		p.y = y
		if y < mtn.height(p.x, p.z) + 0.03:
			break # it reached the ground
		# never across the walkway into the mouth
		var q := sl(p.x, p.z)
		if absf(q.y) < WALK_HALF + 0.1 and q.x > -3.5 and q.x < 3.5 and y < cave.floor0 + WALK_CLEAR:
			break
		pts.append(p)
		y -= 0.14
	if pts.size() >= 3:
		vines.append({"pts": pts, "root_y": y0, "phase": ph, "leafy": 0.25 if _rng.randf() < 0.18 else _rng.randf_range(0.7, 1.0), "creeper": false})


# Creepers climbing the cliff beside the mouth, pressed to the rock.
func _plan_creepers() -> void:
	var pr: Vector2 = cave.profile(0.0)
	for i in 18:
		var sgn := 1.0 if i % 2 == 0 else -1.0
		var l0 := sgn * _rng.randf_range(pr.x + 0.9, 9.5)
		var top := brink(l0).y + _rng.randf_range(-1.5, 0.4)
		var y: float = cave.floor0 + _rng.randf_range(-0.2, 0.6)
		var ph := _rng.randf()
		var pts: Array[Vector3] = []
		var nrm: Array[Vector3] = []
		var sprev := -3.0
		while y < top:
			var lw := l0 + sin(y * 0.9 + ph * 7.0) * 0.45 + sin(y * 2.3 + ph * 3.0) * 0.12
			if in_hole(lw, y, 1.3):
				break
			var s := face_s(lw, y, sprev - 1.0)
			sprev = s
			if s > 7.5:
				break
			var p: Vector3 = cave.mouth + cave.fwd * (s - 0.03) + cave.right * lw
			p.y = y
			var n := _terrain_normal(p.x, p.z)
			if pts.size() > 0 and p.distance_to(pts[-1]) > 0.6:
				break # a jump across a ledge: stop there
			pts.append(p + n * 0.035)
			nrm.append(n)
			y += 0.1
		if pts.size() >= 6:
			vines.append({"pts": pts, "nrm": nrm, "root_y": pts[0].y, "phase": ph, "leafy": 1.0, "creeper": true})


# Moss cushions on the ledges of the cliff round the mouth and along its
# brink (the rim blocks and fallen rocks get theirs in build()).
func _plan_cushions() -> void:
	cushions.clear()
	var l := -8.5
	while l < 8.5:
		var b := brink(l)
		var y: float = cave.floor0 + 0.2
		var sprev := -3.0
		while y < b.y + 1.2:
			var lw := l + _rng.randf_range(-0.12, 0.12)
			var yy: float = y + _rng.randf_range(-0.1, 0.1)
			var s := face_s(lw, yy, sprev - 1.0)
			sprev = s
			y += 0.3
			if s > 7.5 or in_hole(lw, yy, 1.3):
				continue
			var p: Vector3 = cave.mouth + cave.fwd * s + cave.right * lw
			p.y = mtn.height(p.x, p.z)
			if absf(lw) < 3.4 and p.y < cave.floor0 + 0.5:
				continue # the walk in
			var n := _terrain_normal(p.x, p.z)
			if n.y < 0.38 or _rng.randf() > 0.5:
				continue
			cushions.append(_cushion_xf(p, n, _rng.randf_range(0.3, 0.75)))
		l += _rng.randf_range(0.3, 0.5)


func _cushion_xf(p: Vector3, n: Vector3, w: float) -> Transform3D:
	var up := n.normalized()
	var ref := Vector3.FORWARD if absf(up.z) < 0.9 else Vector3.RIGHT
	var x := ref.cross(up).normalized().rotated(up, _rng.randf() * TAU)
	var z := x.cross(up).normalized()
	var b := Basis(x * w * _rng.randf_range(0.8, 1.25), up * w * _rng.randf_range(0.28, 0.45), z * w)
	return Transform3D(b, p - up * 0.04)


# ---------------------------------------------------------------- build

func build(c) -> void:
	game = c.game
	var avoid: Array = []
	if game != null and game.get("herbs") != null:
		for list in [game.herbs.linh_chi, game.herbs.lan_rung]:
			for hb in list:
				avoid.append([Vector2(hb.pos.x, hb.pos.z), 3.2])
	avoid.append([Vector2(80.0, -326.5), 9.0]) # chest 3 on the summit ridge (Treasure.RIDGE_GUESS)
	plan(c, avoid)
	if not ok:
		return
	var t0 := Time.get_ticks_msec()
	root = Node3D.new()
	root.name = "Rừng quanh hang"
	cave.add_child(root)
	_materials()
	_clear_pines()
	_paint_floor()
	_build_trees()
	_build_understory()
	_build_logs()
	_build_cushions()
	_build_vines()
	_mossy_mouth()
	_build_mist()
	print("CAVE jungle: %d trees, %d bamboo, %d logs, %d shrubs, %d elephant ears, %d ferns, %d tufts, %d moss cushions, %d vines (%d creepers), built in %d ms" % [trees.size(), bamboo.size(), logs.size(), shrubs.size(), ears.size(), ferns.size(), tufts.size(), cushions.size(), vines.size(), vines.filter(func(v): return v.creeper).size(), Time.get_ticks_msec() - t0])


func _leaf_material(p: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/realism_jungle_leaf.gdshader")
	m.set_shader_parameter("noise_tex", game.realism.noise_tex if game.realism != null else load("res://assets/textures/noise_rgba.png"))
	m.set_shader_parameter("sway_axis_a", cave.right)
	m.set_shader_parameter("sway_axis_b", -cave.fwd)
	for k in p:
		m.set_shader_parameter(k, p[k])
	return m


func _moss_material(layer: int, colour: Color, bias: float, tile: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/realism_mossrock.gdshader")
	var realism = game.realism
	if realism != null:
		m.set_shader_parameter("albedo_layers", realism.albedo_layers)
		m.set_shader_parameter("pack_layers", realism.pack_layers)
		m.set_shader_parameter("noise_tex", realism.noise_tex)
		m.set_shader_parameter("luma_base", realism.layer_luma[layer])
	m.set_shader_parameter("layer_base", layer)
	m.set_shader_parameter("base_color", colour)
	m.set_shader_parameter("tile", tile)
	apply_moss(m, cave.mouth, bias)
	return m


func _materials() -> void:
	leaf_mat = game.foliage_material if game.foliage_material != null else FoliageCards.shader_material()
	vine_mat = _leaf_material({"sway": 0.022, "push_radius": 0.55, "gloss": 0.35, "translucency": 0.45, "flutter": 0.012})
	ear_mat = _leaf_material({"sway": 0.02, "gloss": 0.55, "veins": 1.0, "translucency": 0.6, "flutter": 0.02})
	fern_mat = _leaf_material({"sway": 0.03, "gloss": 0.12, "translucency": 0.5, "flutter": 0.016})
	rock_moss = _moss_material(8, Color(0.55, 0.5, 0.42), 0.0, 3.0) # Realism.ROCK
	log_moss = _moss_material(5, Color(0.32, 0.26, 0.2), 0.3, 0.8) # Realism.BARK
	cushion_moss = _moss_material(8, Color(0.4, 0.38, 0.3), 1.0, 3.0)


# The mountain's conifers don't belong in this jungle: the ones inside it go.
func _clear_pines() -> void:
	var veg: Node = mtn.root.get_node_or_null("Mountain vegetation") if mtn.root != null else null
	if veg == null:
		return
	var gone: Array = []
	for child in veg.get_children():
		if child is MultiMeshInstance3D and str(child.name).begins_with("Mountain pine"):
			var mm: MultiMesh = child.multimesh
			for i in mm.instance_count:
				var o := mm.get_instance_transform(i).origin
				if Vector2(o.x - cave.mouth.x, o.z - cave.mouth.z).length() < RADIUS - 2.0:
					mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), o - Vector3(0.0, 2.0, 0.0)))
					gone.append(Vector2(o.x, o.z))
	if gone.is_empty():
		return
	for child in veg.get_children():
		if child is StaticBody3D:
			for cs in child.get_children():
				var o2: Vector3 = cs.transform.origin
				for g in gone:
					if Vector2(o2.x, o2.z).distance_to(g) < 0.3:
						cs.queue_free()
						break


# The jungle floor: leaf litter in patches (no lawn grass there) and damp
# ground; the trails keep their own paint. Terrain and cave rock get the
# moss blend round the mouth.
func _paint_floor() -> void:
	var img: Image = mtn.mask_img
	var n := FastNoiseLite.new()
	n.seed = 717
	n.frequency = 0.11
	for gz in range(floori(cave.mouth.z - RADIUS - mtn.z0), ceili(cave.mouth.z + RADIUS - mtn.z0)):
		for gx in range(floori(cave.mouth.x - RADIUS - mtn.x0), ceili(cave.mouth.x + RADIUS - mtn.x0)):
			if gx < 1 or gz < 1 or gx >= mtn.n - 1 or gz >= mtn.n - 1:
				continue
			var x: float = mtn.x0 + gx
			var z: float = mtn.z0 + gz
			var d := Vector2(x - cave.mouth.x, z - cave.mouth.z).length()
			var w := 1.0 - smoothstep(CORE, RADIUS, d)
			if w <= 0.0:
				continue
			var m: Color = img.get_pixel(gx, gz)
			if m.a > 0.25:
				continue # the trails
			var litter := smoothstep(-0.1, 0.35, n.get_noise_2d(x, z)) * w
			m.g = maxf(m.g, 0.66 * litter)
			m.b = maxf(m.b, 0.85 * w)
			img.set_pixel(gx, gz, m)
	cave.upload_mask()
	var mats: Array = [mtn.material]
	var ground: Node = mtn.root.get_node_or_null("Mountain ground") if mtn.root != null else null
	if ground != null:
		for mi in ground.get_children():
			if mi.material_override is ShaderMaterial and not mats.has(mi.material_override):
				mats.append(mi.material_override)
	for m2 in mats:
		apply_moss(m2, cave.mouth)
	for mi2 in cave.find_children("", "MeshInstance3D", true, false):
		if mi2.material_override is ShaderMaterial and (mi2.material_override as ShaderMaterial).shader != null and (mi2.material_override as ShaderMaterial).shader.code.contains("cave_moss"):
			apply_moss(mi2.material_override, cave.mouth)


func _mm(label: String, mesh: Mesh, xforms: Array, range_end: float, shadows: bool, override: Material = null) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var holder := MultiMeshInstance3D.new()
	holder.name = label
	holder.multimesh = mm
	if override != null:
		holder.material_override = override
	if range_end > 0.0:
		holder.visibility_range_end = range_end
		holder.visibility_range_end_margin = 10.0
		holder.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	if not shadows:
		holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(holder)
	return holder


func _collider(shape: Shape3D, xf: Transform3D) -> void:
	if body == null:
		body = StaticBody3D.new()
		body.name = "Jungle obstacles"
		root.add_child(body)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xf
	body.add_child(cs)


func _build_trees() -> void:
	var bark: Material = game.realism._bark(Color(0.36, 0.31, 0.25)) if game.realism != null else StandardMaterial3D.new()
	# the kinds named like the mountain's own planted trees: VerifyGame
	# raycasts every one of their bases onto the ground
	for kind in TREE_KINDS.size():
		var xf: Array = []
		for t in trees:
			if t[3] != kind:
				continue
			var sc: float = t[1]
			xf.append(Transform3D(Basis(Vector3.UP, t[2]).scaled(Vector3(sc, sc * _rng.randf_range(0.93, 1.07), sc)), t[0]))
			var cyl := CylinderShape3D.new()
			cyl.radius = TREE_KINDS[kind][3] * sc * 1.15 + 0.1
			cyl.height = 4.0
			var g: float = mtn.height(t[0].x, t[0].z)
			_collider(cyl, Transform3D(Basis(), Vector3(t[0].x, g + 1.6, t[0].z)))
		if xf.is_empty():
			continue
		# drawn without shadows; a much lighter opaque proxy of the same tree
		# (trunk, limbs and a solid lobe per leaf cluster, so no alpha test in
		# the shadow maps) casts them: the canopy's shade for a fraction of the cost
		_mm("Mountain canopy jungle %d" % kind, _tree_mesh(kind, 811 + kind * 37, bark, false), xf, 700.0 if kind < 3 else 260.0, false)
		if kind < 3:
			var sh := _mm("Jungle tree shadow %d" % kind, _tree_mesh(kind, 811 + kind * 37, bark, true), xf, 700.0, true)
			sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	for v in 2:
		var xf2: Array = []
		for b in bamboo:
			if b[3] != v:
				continue
			var sc2: float = b[1]
			xf2.append(Transform3D(Basis(Vector3.UP, b[2]).scaled(Vector3(sc2, sc2, sc2)), b[0]))
			var cyl2 := CylinderShape3D.new()
			cyl2.radius = 0.5 * sc2
			cyl2.height = 4.0
			_collider(cyl2, Transform3D(Basis(), Vector3(b[0].x, mtn.height(b[0].x, b[0].z) + 1.6, b[0].z)))
		if not xf2.is_empty():
			_mm("Mountain bamboo jungle %d" % v, mtn._bamboo_mesh(151 + v * 2, game.realism, leaf_mat), xf2, 600.0, true)


func _build_understory() -> void:
	var sets := [[shrubs, "shrub", 130.0], [ears, "elephant ear", 110.0], [ferns, "fern", 80.0], [tufts, "tuft", 70.0]]
	for si in sets.size():
		var list: Array = sets[si][0]
		var variants := 2 if si == 3 else 3
		for v in variants:
			var xf: Array = []
			for p in list:
				if p[3] % variants != v:
					continue
				var sc: float = p[1]
				xf.append(Transform3D(Basis(Vector3.UP, p[2]).scaled(Vector3(sc, sc * _rng.randf_range(0.9, 1.1), sc)), p[0]))
			if xf.is_empty():
				continue
			var mesh: Mesh
			var mat: Material = null
			match si:
				0:
					mesh = _shrub_mesh(300.0 + v * 11.0)
					mat = leaf_mat
				1:
					mesh = _ear_mesh(400 + v * 13)
				2:
					mesh = _fern_mesh(500 + v * 17)
				_:
					mesh = mtn._tuft_mesh(31 + v * 6)
					mat = mtn._plant_material(game.realism, [Color(0.36, 0.48, 0.16), Color(0.42, 0.5, 0.2)][v], 0.8)
			_mm("Jungle %s %d" % [sets[si][1], v], mesh, xf, sets[si][2], false, mat)


func _build_logs() -> void:
	if logs.is_empty():
		return
	var xf: Array = []
	for lg in logs:
		var a: Vector3 = lg[0]
		var b: Vector3 = lg[1]
		var r: float = lg[2]
		var ax := (b - a).normalized()
		var side := ax.cross(Vector3.UP).normalized()
		var up := side.cross(ax).normalized()
		var roll := _rng.randf() * TAU
		var basis := Basis(ax * a.distance_to(b), up.rotated(ax, roll) * r, side.rotated(ax, roll) * r)
		xf.append(Transform3D(basis, a))
		var cap := CapsuleShape3D.new()
		cap.radius = r
		cap.height = a.distance_to(b)
		# a capsule stands along its Y axis
		_collider(cap, Transform3D(Basis(side, ax, up).orthonormalized(), (a + b) * 0.5))
	_mm("Jungle fallen log", _log_mesh(91), xf, 240.0, true, log_moss)


func _build_cushions() -> void:
	# on the rim blocks and the fallen rocks at the jamb feet: their up-facing parts
	for label in ["Cave mouth rim", "Cave mouth rocks"]:
		var mi: MeshInstance3D = cave.get_node_or_null(label)
		if mi == null or mi.mesh == null:
			continue
		var arr := mi.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nrms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for k in range(0, verts.size(), 7):
			if nrms[k].y < 0.55 or _rng.randf() > 0.3:
				continue
			var q := sl(verts[k].x, verts[k].z)
			if absf(q.y) < WALK_HALF + 0.4 and verts[k].y < cave.floor0 + WALK_CLEAR + 0.3:
				continue
			cushions.append(_cushion_xf(verts[k], nrms[k], _rng.randf_range(0.18, 0.42)))
	if cushions.is_empty():
		return
	var half := cushions.size() / 2
	_mm("Jungle moss cushion 0", _cushion_mesh(71), cushions.slice(0, half), 130.0, false, cushion_moss)
	_mm("Jungle moss cushion 1", _cushion_mesh(73), cushions.slice(half), 130.0, false, cushion_moss)


func _mossy_mouth() -> void:
	for label in ["Cave mouth rim", "Cave mouth rocks"]:
		var mi: MeshInstance3D = cave.get_node_or_null(label)
		if mi != null:
			mi.material_override = rock_moss


func _build_vines() -> void:
	var g := _g()
	for vn in vines:
		_vine_geometry(g, vn)
	if g.idx.is_empty():
		return
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(g))
	vine_mesh = MeshInstance3D.new()
	vine_mesh.name = "Cave vines"
	vine_mesh.mesh = mesh
	vine_mesh.material_override = vine_mat
	vine_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vine_mesh.visibility_range_end = 150.0
	vine_mesh.visibility_range_end_margin = 10.0
	vine_mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	root.add_child(vine_mesh)


# The mist: one fog volume over the jungle, its density hugging the ground.
func _build_mist() -> void:
	if mtn.material == null:
		return
	var lo := INF
	var hi := -INF
	for gz in range(-8, 9):
		for gx in range(-8, 9):
			var x: float = cave.mouth.x + gx * RADIUS / 8.0
			var z: float = cave.mouth.z + gz * RADIUS / 8.0
			if Vector2(x - cave.mouth.x, z - cave.mouth.z).length() > RADIUS:
				continue
			var h: float = mtn.height(x, z)
			lo = minf(lo, h)
			hi = maxf(hi, h)
	lo = maxf(lo, 0.0)
	mist = FogVolume.new()
	mist.name = "Sương rừng"
	mist.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	mist.size = Vector3(RADIUS * 2.0, hi - lo + 8.0, RADIUS * 2.0)
	root.add_child(mist)
	mist.global_position = Vector3(cave.mouth.x, (lo + hi) * 0.5 + 2.0, cave.mouth.z)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/realism_mist.gdshader")
	m.set_shader_parameter("height_tex", mtn.material.get_shader_parameter("height_tex"))
	m.set_shader_parameter("noise_tex", game.realism.noise_tex if game.realism != null else load("res://assets/textures/noise_rgba.png"))
	m.set_shader_parameter("grid_origin", Vector2(mtn.x0, mtn.z0))
	m.set_shader_parameter("grid_n", float(mtn.n))
	m.set_shader_parameter("centre", cave.mouth)
	m.set_shader_parameter("radius", Vector2(CORE * 0.7, RADIUS - 2.0))
	mist.material = m


# ---------------------------------------------------------------- meshes
# Plant geometry carries COLOR (tint, alpha = AO), UV (blade coordinates,
# stems UV.y = -1) and UV2 (x: sway weight in metres, y: phase) for
# realism_jungle_leaf.gdshader.

func _g() -> Dictionary:
	return {"pos": PackedVector3Array(), "nrm": PackedVector3Array(), "col": PackedColorArray(), "uv": PackedVector2Array(), "uv2": PackedVector2Array(), "idx": PackedInt32Array(), "href": 0.0, "hdir": -1.0, "ph": 0.0}


func _v(g: Dictionary, p: Vector3, n: Vector3, c: Color, uv: Vector2) -> int:
	var i: int = g.pos.size()
	g.pos.append(p)
	g.nrm.append(n)
	g.col.append(c)
	g.uv.append(uv)
	g.uv2.append(Vector2(maxf((g.href - p.y) * g.hdir, 0.0), g.ph))
	return i


func _arrays(g: Dictionary) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = g.pos
	arrays[Mesh.ARRAY_NORMAL] = g.nrm
	arrays[Mesh.ARRAY_COLOR] = g.col
	arrays[Mesh.ARRAY_TEX_UV] = g.uv
	arrays[Mesh.ARRAY_TEX_UV2] = g.uv2
	arrays[Mesh.ARRAY_INDEX] = g.idx
	return arrays


# A leaf blade from `base` along `axis`: rows along it, `cols` (3 or 5)
# across, cupped and drooping; heart widens the base into lobes, back
# starts the blade that far behind its stalk (peltate leaves).
func _blade(g: Dictionary, base: Vector3, axis: Vector3, up_hint: Vector3, length: float, width: float, col: Color, rows := 3, cols := 3, cup := 0.12, droop := 0.2, heart := 0.0, back := 0.0) -> void:
	var side := axis.cross(up_hint).normalized()
	if side.length_squared() < 0.5:
		side = axis.cross(Vector3.RIGHT).normalized()
	var up := side.cross(axis).normalized()
	var xs: Array = [-1.0, 0.0, 1.0] if cols == 3 else [-1.0, -0.5, 0.0, 0.5, 1.0]
	var start: int = g.pos.size()
	for i in rows + 1:
		var t := float(i) / rows
		var w := width * 0.5 * pow(sin(PI * clampf(t * 0.94 + 0.04, 0.0, 1.0)), 0.75) * (1.0 + heart * pow(1.0 - t, 3.0))
		var c := base + axis * (length * (t - back)) - up * (droop * length * t * t)
		for x in xs:
			var p: Vector3 = c + side * (w * x) + up * (cup * w * x * x)
			var n: Vector3 = (up - side * (x * cup * 1.5)).normalized()
			_v(g, p, n, col, Vector2(x, t))
	var nc := xs.size()
	for i in rows:
		for k in nc - 1:
			var a := start + i * nc + k
			g.idx.append_array([a, a + nc, a + 1, a + 1, a + nc, a + nc + 1])


# A narrow leaflet as one diamond: two triangles.
func _leaflet(g: Dictionary, base: Vector3, axis: Vector3, up_hint: Vector3, length: float, width: float, col: Color) -> void:
	var side := axis.cross(up_hint).normalized()
	var up := side.cross(axis).normalized()
	var mid := base + axis * length * 0.42 - up * length * 0.05
	var a := _v(g, base, up, col, Vector2(0.0, 0.0))
	var l := _v(g, mid - side * width * 0.5, up, col, Vector2(-1.0, 0.42))
	var tip := _v(g, base + axis * length - up * length * 0.18, up, col, Vector2(0.0, 1.0))
	var r := _v(g, mid + side * width * 0.5, up, col, Vector2(1.0, 0.42))
	g.idx.append_array([a, l, tip, a, tip, r])


# A cord (stem, vine, liana, stalk) as two crossed ribbons.
func _cord(g: Dictionary, pts: Array, radius: float, col: Color, taper := 0.5, ribbons := 2) -> void:
	if pts.size() < 2:
		return
	for pass_i in ribbons:
		var start: int = g.pos.size()
		for i in pts.size():
			var t: Vector3 = (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
			var ref := Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT
			var s1 := t.cross(ref).normalized()
			var s2 := t.cross(s1).normalized()
			var side := s1 if pass_i == 0 else s2
			var nrm := -s2 if pass_i == 0 else s1
			var r := radius * lerpf(1.0, taper, float(i) / float(pts.size() - 1))
			_v(g, pts[i] - side * r, nrm, col, Vector2(-1.0, -1.0))
			_v(g, pts[i] + side * r, nrm, col, Vector2(1.0, -1.0))
		for i in pts.size() - 1:
			var a := start + i * 2
			g.idx.append_array([a, a + 2, a + 1, a + 1, a + 2, a + 3])


func _leaf_green(u: float, dark := 0.0) -> Color:
	var c := Color(0.2, 0.36, 0.1).lerp(Color(0.34, 0.5, 0.16), u)
	return Color(c.r * (1.0 - dark), c.g * (1.0 - dark * 0.8), c.b * (1.0 - dark), 1.0)


func _vine_geometry(g: Dictionary, vn: Dictionary) -> void:
	var pts: Array = vn.pts
	g.ph = vn.phase
	g.href = vn.root_y
	g.hdir = 0.0 if vn.creeper else 1.0
	_mr.seed = int(vn.phase * 100000.0)
	var creeper: bool = vn.creeper
	var stem_col := Color(0.34, 0.3, 0.17, 0.8) if vn.leafy > 0.5 else Color(0.42, 0.33, 0.22, 0.75)
	_cord(g, pts, 0.016 if creeper else _mr.randf_range(0.011, 0.02), stem_col, 0.55)
	var d := 0.0
	var next := _mr.randf_range(0.02, 0.1)
	var side := 1.0
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i].distance_to(pts[i - 1])
	for i in range(1, pts.size()):
		var seg: float = pts[i].distance_to(pts[i - 1])
		d += seg
		while d > next:
			next += (_mr.randf_range(0.05, 0.1) if creeper else _mr.randf_range(0.07, 0.14)) / maxf(vn.leafy, 0.15)
			var p: Vector3 = pts[i]
			var along: float = d / maxf(total, 0.01)
			var size := (_mr.randf_range(0.06, 0.11) if creeper else _mr.randf_range(0.09, 0.17) * lerpf(1.1, 0.6, along))
			var col := _leaf_green(_mr.randf(), _mr.randf_range(0.0, 0.3))
			col.a = 0.9
			side = -side
			if creeper:
				var n: Vector3 = vn.nrm[i]
				var up := (Vector3.UP - n * n.y).normalized()
				var axis := up.rotated(n, side * _mr.randf_range(0.4, 1.3)).normalized()
				_blade(g, p + n * 0.01, axis, n, size, size * 0.8, col, 2, 3, 0.1, 0.05, 0.4, 0.0)
			else:
				var out: Vector3 = -cave.fwd
				var axis2: Vector3 = (out * 0.45 + Vector3.DOWN * 0.8 + cave.right * side * _mr.randf_range(0.2, 0.7)).normalized()
				var face: Vector3 = (out + cave.right * side * _mr.randf_range(-0.4, 0.4) + Vector3.UP * 0.3).normalized()
				_blade(g, p + cave.right * side * 0.012, axis2, face, size, size * 0.75, col, 2, 3, 0.14, 0.15, 0.5, 0.0)


# A jungle tree: a tall trunk flaring into buttress roots, limbs holding an
# umbrella of leaf-card lobes (the foliage material: wind, camera fade),
# and a few lianas hanging from the limbs. +X is the way it leans.
func _tree_mesh(kind: int, seed: int, bark: Material, proxy := false) -> ArrayMesh:
	_mr.seed = seed
	var H: float = TREE_KINDS[kind][0]
	var spread: float = TREE_KINDS[kind][1]
	var limbs: int = TREE_KINDS[kind][2]
	var r0: float = TREE_KINDS[kind][3]
	var trunk_h := H * (0.62 if kind < 3 else 0.55)
	var lean := Vector3(_mr.randf_range(0.04, 0.09) * H, 0.0, _mr.randf_range(-0.02, 0.02) * H)
	var geo := Geo.new()
	_buttress_trunk(geo, trunk_h, r0, lean, kind < 3 and not proxy, 10 if proxy else 20)
	var detail := 0.1 if proxy else 0.45
	var card := 2.0 if proxy else 0.9
	var leaves: Dictionary = FoliageCards.geo_new()
	var lianas := _g()
	var top := lean + Vector3(0.0, trunk_h, 0.0)
	var ends: Array = []
	for k in limbs:
		var a := TAU * float(k) / limbs + _mr.randf_range(-0.35, 0.35)
		var dir := Vector3(cos(a), 0.0, sin(a))
		var y0 := trunk_h * _mr.randf_range(0.8, 1.0)
		var tt := y0 / trunk_h
		var start := lean * tt * tt + Vector3(0.0, y0, 0.0)
		var reach := spread * _mr.randf_range(0.5, 0.85)
		var rise := H * _mr.randf_range(0.07, 0.15)
		var mid := start + dir * reach * 0.5 + Vector3(0.0, rise * 0.8, 0.0)
		var end := start + dir * reach + Vector3(0.0, rise, 0.0)
		var lr := r0 * 0.45
		var pts := [start - dir * r0 * 0.3, mid, end]
		var rings := []
		for i in pts.size():
			var tv: Vector3 = (pts[mini(i + 1, 2)] - pts[maxi(i - 1, 0)]).normalized()
			var ax := tv.cross(Vector3.UP).normalized()
			var bx := tv.cross(ax).normalized()
			var rr: float = lr * [1.0, 0.65, 0.3][i]
			rings.append([pts[i], ax * rr, bx * rr])
		geo.ring_loft(rings, false, true)
		ends.append(end)
		if proxy:
			geo.ellipsoid(end + Vector3(0.0, spread * 0.1, 0.0), Vector3(spread * 0.44, spread * 0.2, spread * 0.44))
		else:
			FoliageCards.grow(leaves, {"x": end.x, "y": end.y + spread * 0.1, "z": end.z, "sx": spread * 0.52, "sy": spread * 0.26, "sz": spread * 0.52}, float(seed * 13 + k), detail, card)
	if proxy:
		geo.ellipsoid(top + Vector3(0.0, spread * 0.32, 0.0), Vector3(spread * 0.46, spread * 0.24, spread * 0.46))
	else:
		FoliageCards.grow(leaves, {"x": top.x, "y": top.y + spread * 0.32, "z": top.z, "sx": spread * 0.55, "sy": spread * 0.3, "sz": spread * 0.55}, float(seed * 7), detail, card)
	# deep tropical greens, all in the dense round-leaf cell 0 (the long-leaf
	# and autumn cells read as stripes and yellow at canopy card sizes)
	for i in leaves.col.size():
		var c: Color = leaves.col[i]
		leaves.col[i] = Color(c.r * 0.8, c.g * 0.9, c.b * 0.74, c.a)
		var uv: Vector2 = leaves.uv[i]
		if uv.x >= 0.5:
			leaves.uv[i] = Vector2(uv.x - 0.5, uv.y if uv.y < 0.5 else uv.y - 0.5)
	# lianas
	if kind < 3 and not proxy:
		for k in mini(2 + (1 if kind == 0 else 0), ends.size()):
			var e: Vector3 = ends[(k * 2 + 1) % ends.size()]
			var bottom := _mr.randf_range(1.2, 4.5)
			var pts2: Array = []
			var y := e.y - 0.2
			var ph := _mr.randf()
			while y > bottom:
				var f := (e.y - y)
				pts2.append(Vector3(e.x * (1.0 - f * 0.012) + sin(f * 0.9 + ph * 6.0) * 0.07, y, e.z * (1.0 - f * 0.012) + cos(f * 0.7 + ph * 4.0) * 0.07))
				y -= 0.35
			lianas.href = e.y
			lianas.hdir = 1.0
			lianas.ph = ph
			_cord(lianas, pts2, 0.03, Color(0.36, 0.3, 0.2, 0.75), 0.7)
			for i in range(2, pts2.size(), 2):
				var col := _leaf_green(_mr.randf(), 0.2)
				col.a = 0.8
				var s := 1.0 if i % 4 == 0 else -1.0
				var axis := Vector3(s * 0.6, -0.8, _mr.randf_range(-0.5, 0.5)).normalized()
				_blade(lianas, pts2[i], axis, Vector3(0.0, 0.3, 1.0).rotated(Vector3.UP, _mr.randf() * TAU), 0.16, 0.12, col, 2, 3, 0.12, 0.1, 0.4)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, geo.to_arrays())
	mesh.surface_set_material(0, bark)
	var leaf_mesh: ArrayMesh = FoliageCards.build_leaf_mesh(leaves)
	if leaf_mesh != null:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, leaf_mesh.surface_get_arrays(0))
		mesh.surface_set_material(1, leaf_mat)
	if not lianas.idx.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(lianas))
		mesh.surface_set_material(mesh.get_surface_count() - 1, vine_mat)
	return mesh


# The trunk: a loft whose cross-section flares at the foot into 4-6 thin
# buttress roots (radial fins), buried 0.6 m.
func _buttress_trunk(geo, trunk_h: float, r0: float, lean: Vector3, fins: bool, segs := 20) -> void:
	var ys: Array[float] = [-0.6, -0.1, 0.2, 0.5, 0.9, 1.4, 2.1, 3.0]
	var y := 3.0
	while y < trunk_h - 0.01:
		y = minf(y + 2.4, trunk_h)
		ys.append(y)
	# (the random draws are the same with or without fins: the shadow proxy
	# must grow the same tree)
	var fa: Array[float] = []
	var nf := _mr.randi_range(4, 6)
	for k in nf:
		var ang := TAU * float(k) / nf + _mr.randf_range(-0.3, 0.3)
		if fins:
			fa.append(ang)
	var fh := _mr.randf_range(1.5, 2.4) * (r0 / 0.4)
	var fr := r0 * _mr.randf_range(1.7, 2.4)
	var base: int = geo.pos.size()
	for y2 in ys:
		var t := clampf(y2 / trunk_h, 0.0, 1.0)
		var r := lerpf(r0, r0 * 0.45, pow(t, 0.8)) * (1.0 + 0.3 * exp(-maxf(y2, 0.0) / 0.7))
		var c := lean * t * t + Vector3(0.0, y2, 0.0)
		var flare := fr * pow(1.0 - clampf(y2 / fh, 0.0, 1.0), 1.7) if y2 > 0.0 else fr * 1.08
		for i in segs:
			var th := TAU * float(i) / segs
			var bump := 0.0
			for a in fa:
				var d := wrapf(th - a, -PI, PI)
				bump += exp(-(d * d) / 0.07)
			var rr := r * (1.0 + 0.07 * sin(th * 3.0 + y2 * 1.3) + 0.04 * sin(th * 7.0 - y2 * 2.1)) + flare * bump
			geo.pos.append(c + Vector3(cos(th) * rr, 0.0, sin(th) * rr))
	for k in ys.size() - 1:
		for i in segs:
			var j := (i + 1) % segs
			var a := base + k * segs + i
			var b := base + k * segs + j
			var cc := base + (k + 1) * segs + i
			var d := base + (k + 1) * segs + j
			geo.idx.append_array([a, b, cc, b, d, cc])


func _shrub_mesh(seed: float) -> ArrayMesh:
	var g: Dictionary = FoliageCards.geo_new()
	FoliageCards.grow(g, {"x": 0.0, "y": 0.55, "z": 0.0, "sx": 0.9, "sy": 0.6, "sz": 0.85}, seed, 1.3)
	FoliageCards.grow(g, {"x": 0.4, "y": 0.4, "z": -0.3, "sx": 0.6, "sy": 0.45, "sz": 0.55}, seed + 3.0, 1.3)
	FoliageCards.grow(g, {"x": -0.35, "y": 0.35, "z": 0.35, "sx": 0.55, "sy": 0.4, "sz": 0.5}, seed + 5.0, 1.3)
	for i in g.col.size():
		var c: Color = g.col[i]
		g.col[i] = Color(c.r * 0.82, c.g * 0.92, c.b * 0.78, c.a)
	return FoliageCards.build_leaf_mesh(g)


# Elephant ear (alocasia / colocasia): long arching stalks, each holding a
# big glossy heart-shaped blade that hangs tip-down.
func _ear_mesh(seed: int) -> ArrayMesh:
	_mr.seed = seed
	var g := _g()
	var n := _mr.randi_range(5, 8)
	for k in n:
		var a := TAU * float(k) / n + _mr.randf_range(-0.4, 0.4)
		var dir := Vector3(cos(a), 0.0, sin(a))
		var ht := _mr.randf_range(0.45, 1.15)
		var reach := _mr.randf_range(0.15, 0.45) * (0.6 + ht * 0.5)
		var pts: Array = []
		for i in 7:
			var t := float(i) / 6.0
			pts.append(dir * (0.03 + reach * t * t) + Vector3(0.0, ht * sin(t * PI * 0.5), 0.0))
		g.ph = _mr.randf()
		_cord(g, pts, 0.016 * (0.7 + ht * 0.5), Color(0.45, 0.55, 0.26, 0.55), 0.6)
		var tilt := _mr.randf_range(0.35, 0.95)
		var axis := (dir * cos(tilt) - Vector3.UP * sin(tilt)).normalized()
		var up_hint := (dir * sin(tilt) + Vector3.UP * cos(tilt)).normalized()
		var L := _mr.randf_range(0.42, 0.85) * (0.7 + ht * 0.35)
		var col := Color(0.25, 0.42, 0.12).lerp(Color(0.36, 0.53, 0.18), _mr.randf())
		col.a = 0.95
		_blade(g, pts[6], axis, up_hint, L, L * _mr.randf_range(0.72, 0.86), col, 4, 3, 0.14, 0.22, 0.55, 0.22)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(g))
	mesh.surface_set_material(0, ear_mat)
	return mesh


# A fern: arching fronds of paired leaflets.
func _fern_mesh(seed: int) -> ArrayMesh:
	_mr.seed = seed
	var g := _g()
	var fronds := _mr.randi_range(7, 9)
	for f in fronds:
		var a := TAU * float(f) / fronds + _mr.randf_range(-0.3, 0.3)
		var dir := Vector3(cos(a), 0.0, sin(a))
		var side := dir.cross(Vector3.UP).normalized()
		var length := _mr.randf_range(0.65, 1.2)
		var lift := _mr.randf_range(0.3, 0.7)
		var pts: Array = []
		for i in 8:
			var t := float(i) / 7.0
			pts.append(dir * length * t + Vector3(0.0, lift * sin(t * PI * 0.85) * (1.0 - 0.4 * t), 0.0))
		g.ph = _mr.randf()
		var col_stem := Color(0.3, 0.38, 0.14, 0.6)
		_cord(g, pts, 0.007, col_stem, 0.4, 1)
		var col := _leaf_green(_mr.randf(), 0.1)
		for i in range(1, 8):
			var t := float(i) / 7.0
			var pl := length * 0.24 * pow(sin(PI * minf(t * 1.05, 1.0)), 0.8) + 0.015
			var c2 := col
			c2.a = lerpf(0.55, 1.0, t)
			for sgn in [-1.0, 1.0]:
				var axis: Vector3 = (side * sgn + dir * 0.45 - Vector3.UP * 0.2).normalized()
				_leaflet(g, pts[i], axis, Vector3.UP, pl * 1.15, pl * 0.34, c2)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(g))
	mesh.surface_set_material(0, fern_mat)
	return mesh


# A unit fallen log along +X (0 .. 1), radius 1, with broken ends.
func _log_mesh(seed: int) -> ArrayMesh:
	_mr.seed = seed
	var geo := Geo.new()
	var rings := []
	for i in 9:
		var t := float(i) / 8.0
		var r := 1.0 + 0.08 * sin(t * 11.0 + 1.3) + (0.12 if i == 0 else 0.0)
		var c := Vector3(t, sin(t * PI) * 0.06, 0.0)
		rings.append([c, Vector3(0.0, r, 0.0), Vector3(0.0, 0.0, r * _mr.randf_range(0.92, 1.05))])
	geo.ring_loft(rings, true, true)
	var arrays := geo.to_arrays()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# A moss cushion: a soft, lumpy, flat mound (unit width).
func _cushion_mesh(seed: int) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 12
	sphere.rings = 7
	var arr := sphere.get_mesh_arrays()
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 2.2
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for v in verts.size():
		var p := verts[v]
		p += p.normalized() * noise.get_noise_3dv(p * 3.0) * 0.12
		if p.y < 0.0:
			p.y *= 0.25
		verts[v] = p
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = null
	arr[Mesh.ARRAY_TANGENT] = null
	var st := SurfaceTool.new()
	st.create_from_arrays(arr)
	st.generate_normals()
	return st.commit()

extends Node3D
# game/world/PowerLines.gd — the electricity network ("thiếu hệ thống đường
# dây điện"): poles along every road, the wires sagging between them, and
# the service cables from the poles into the houses.
#
#  * village lanes: 7.5 m H-section concrete poles (cột chữ H) about every
#    30 m carrying the black low-voltage bundle (cáp vặn xoắn) and a phone
#    line under it; a drop cable from the nearest pole to each house;
#  * the roads out through the passes, the ring road, the hamlet and resort
#    roads: 10 m spun-concrete poles (cột ly tâm) about every 45 m, a steel
#    crossarm with three porcelain pin insulators and the three 22 kV
#    conductors; where there are houses, the low-voltage bundle below too,
#    a pole transformer now and then;
#  * city streets: 11 m spun poles on the sidewalk kerb about every 32 m with
#    the 22 kV crossarm, the low-voltage bundle and the tangle of telephone /
#    TV / internet cables every Vietnamese street has, spare coils hanging
#    off some poles, transformers, and drop cables into the tube houses.
#
# Poles stand off the roadway, out of houses, water, the railway and street
# trees (a spot that is taken moves along the road, or to the other side,
# and the wires cross over). Spans are shortened on bends so the wires keep
# near the road; a guy wire braces a pole where the line turns hard.
# Everything is laid out once at load (cheap); the meshes are built per
# 128 m tile only near the player (update()), a tile a frame.

const TILE := 128.0
const BUILD_R := 460.0
const FREE_R := 640.0
const VIS_END := 420.0
const WIRE_VIS_END := 300.0
const SEG := 8.0 # road segment grid for the clearance tests

const CONCRETE := Color(0.47, 0.465, 0.445)
const CONCRETE_DARK := Color(0.36, 0.355, 0.34)
const STEEL := Color(0.52, 0.54, 0.55)
const PORCELAIN := Color(0.86, 0.85, 0.8)
const CABLE := Color(0.06, 0.06, 0.065)
const ALU := Color(0.55, 0.56, 0.57)
const TELECOM := [Color(0.08, 0.08, 0.08), Color(0.12, 0.12, 0.13), Color(0.2, 0.2, 0.22), Color(0.72, 0.72, 0.7), Color(0.1, 0.1, 0.1)]

# per kind: pole height, spacing, road offset beyond the half width, and the
# wires as [across, height, radius, sag per metre of span, colour key]
const KINDS := {
	"village": {"h": 7.5, "spacing": 30.0, "off": 0.9, "pole": "h", "wires": [[0.28, 6.7, 0.024, 0.028, "cable"], [0.2, 5.7, 0.009, 0.034, "tel"]], "drops": true},
	"rural": {"h": 10.0, "spacing": 45.0, "off": 1.8, "pole": "spun", "wires": [[-0.95, 9.62, 0.011, 0.018, "alu"], [0.0, 9.95, 0.011, 0.018, "alu"], [0.95, 9.62, 0.011, 0.018, "alu"]], "drops": false},
	"rural_lv": {"h": 10.0, "spacing": 40.0, "off": 1.8, "pole": "spun", "wires": [[-0.95, 9.62, 0.011, 0.018, "alu"], [0.0, 9.95, 0.011, 0.018, "alu"], [0.95, 9.62, 0.011, 0.018, "alu"], [0.3, 7.2, 0.024, 0.026, "cable"], [0.25, 6.3, 0.009, 0.032, "tel"]], "drops": true},
	"city": {"h": 11.0, "spacing": 32.0, "off": 0.55, "pole": "spun", "wires": [[-0.95, 10.62, 0.012, 0.018, "alu"], [0.0, 10.95, 0.012, 0.018, "alu"], [0.95, 10.62, 0.012, 0.018, "alu"], [0.3, 8.3, 0.026, 0.024, "cable"], [0.34, 6.9, 0.011, 0.03, "tel"], [0.3, 6.75, 0.013, 0.036, "tel"], [0.38, 6.62, 0.009, 0.042, "tel"], [0.26, 6.5, 0.015, 0.033, "tel"], [0.42, 6.4, 0.008, 0.05, "tel"], [0.33, 6.3, 0.012, 0.045, "tel"], [0.24, 6.2, 0.01, 0.038, "tel"]], "drops": true},
}

var game
var ok := false
var poles: Array = [] # {pos: Vector3, across: Vector3, kind, tr: bool, coil: bool, guy: Vector3 or null}
var spans: Array = [] # [pole a, pole b]
var drops: Array = [] # [Vector3 from, Vector3 to]
var _tiles := {} # Vector2i -> {poles: [], spans: [], drops: []}
var _built := {} # Vector2i -> Node3D
var _segs := {} # Vector2i -> Array of [Vector2 a, Vector2 b, float half_w]
var _blocks := {} # Vector2i (8 m) -> Array of [Vector2 centre, Vector2 half, float yaw] (houses, solids)
var _wet := {} # Vector2i (8 m) -> Array of [Vector2 centre, float r] (village water)
var _houses := {} # Vector2i (16 m) -> Array of [Vector2 centre, Vector2 half, float yaw, float top]
var _trees := {} # Vector2i (8 m) -> Array of Vector2 (city street trees)
var _rail := {} # Vector2i (8 m) -> true where the railway runs
var _jn: Array = [] # [Vector2, r] road junctions to keep clear
var _mat: StandardMaterial3D
var _city_done := false
var _rng := RandomNumberGenerator.new()
var _time := 0.0


func setup(g) -> Node3D:
	game = g
	name = "PowerLines"
	_rng.seed = 22000
	return self


func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true
	_mat.roughness = 0.8
	_mat.metallic_specular = 0.35
	_index_obstacles()
	var n0 := poles.size()
	_lay_village()
	var nv := poles.size() - n0
	_lay_world()
	_brace_bends()
	ok = not poles.is_empty()
	print("POWER LINES: %d poles (%d village), %d spans, %d drop cables" % [poles.size(), nv, spans.size(), drops.size()])


# ------------------------------------------------------------ obstacles

func _key(p: Vector2, cell: float) -> Vector2i:
	return Vector2i(floori(p.x / cell), floori(p.y / cell))


func _add_seg(a: Vector2, b: Vector2, hw: float) -> void:
	var lo := _key(Vector2(minf(a.x, b.x) - hw, minf(a.y, b.y) - hw), SEG)
	var hi := _key(Vector2(maxf(a.x, b.x) + hw, maxf(a.y, b.y) + hw), SEG)
	for gx in range(lo.x, hi.x + 1):
		for gz in range(lo.y, hi.y + 1):
			var k := Vector2i(gx, gz)
			if not _segs.has(k):
				_segs[k] = []
			(_segs[k] as Array).append([a, b, hw])


func _add_road(pts: Array, hw: float) -> void:
	for i in pts.size() - 1:
		_add_seg(pts[i], pts[i + 1], hw)


func _add_block(c: Vector2, half: Vector2, yaw: float) -> void:
	var r := half.length()
	var lo := _key(c - Vector2(r, r), SEG)
	var hi := _key(c + Vector2(r, r), SEG)
	for gx in range(lo.x, hi.x + 1):
		for gz in range(lo.y, hi.y + 1):
			var k := Vector2i(gx, gz)
			if not _blocks.has(k):
				_blocks[k] = []
			(_blocks[k] as Array).append([c, half, yaw])


func _add_house(c: Vector2, half: Vector2, yaw: float, top: float) -> void:
	var k := _key(c, 16.0)
	if not _houses.has(k):
		_houses[k] = []
	(_houses[k] as Array).append([c, half, yaw, top])


func _index_obstacles() -> void:
	var VillageNav = preload("res://game/life/npc/VillageNav.gd")
	for road: Array in VillageNav.ROADS:
		_add_road(_v2s(road[2]), float(road[1]) * 0.5)
	var tr = game.transit
	if tr != null and tr.ok:
		for road: Dictionary in tr.data.get("pave", []):
			_add_road(_v2s(road.pts), 3.0)
		for jn: Dictionary in tr.junctions:
			_jn.append([jn.at, float(jn.r)])
	var wt = game.world_terrain
	if wt != null and wt.ok:
		for road: Dictionary in wt.meta.get("roads", []):
			_add_road(_v2s(road.pts), float(road.get("width", 6.0)) * 0.5)
		for lot: Dictionary in wt.meta.get("lots", []):
			var half := Vector2(float(lot.w), float(lot.d)) * 0.5
			var c := Vector2(float(lot.x), float(lot.z))
			_add_block(c, half + Vector2(0.4, 0.4), float(lot.yaw))
			if str(lot.get("kind", "")) == "house" and str(lot.get("zone", "")) != "city":
				_add_house(c, half, float(lot.yaw), float(lot.get("floors", 1)) * 3.0)
		var rail: Dictionary = wt.meta.get("rail", {})
		for q: Array in rail.get("pts", []):
			var p := Vector2(float(q[0]), float(q[1]))
			for dx in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					_rail[_key(p, SEG) + Vector2i(dx, dz)] = true
	# the village: houses, walls, trees, water from the scene's colliders
	var col: Array = game.scene_data.get("collision", [])
	for c: Dictionary in col:
		var k := str(c.get("kind", "solid"))
		var p := Vector2(float(c.x), float(c.z))
		var r := float(c.get("r", 0.5))
		var half := Vector2(float(c.get("rx", r)), float(c.get("rz", r)))
		if k == "gap":
			continue
		if k == "water" or k == "canal":
			var kk := _key(p, SEG)
			for dx in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					var key := kk + Vector2i(dx, dz)
					if not _wet.has(key):
						_wet[key] = []
					(_wet[key] as Array).append([p, maxf(half.x, half.y) + 1.2])
			continue
		_add_block(p, half + Vector2(0.35, 0.35), 0.0)
		if k == "house" or (k == "solid" and half.x > 2.2 and half.y > 2.2 and float(c.get("top", 0.0)) > 2.4):
			_add_house(p, half, 0.0, float(c.get("top", 3.0)))


static func _v2s(pts: Array) -> Array:
	var out: Array = []
	for q in pts:
		if q is Vector2:
			out.append(q)
		else:
			out.append(Vector2(float(q[0]), float(q[1])))
	return out


# Can a pole stand at p? (own road: the one it follows, skipped by width)
func _free(p: Vector2, clear_road: float) -> bool:
	var k := _key(p, SEG)
	for s: Array in _segs.get(k, []):
		var c := Geometry2D.get_closest_point_to_segment(p, s[0], s[1])
		if c.distance_to(p) < float(s[2]) + clear_road:
			return false
	for b: Array in _blocks.get(k, []):
		var local := (p - (b[0] as Vector2)).rotated(float(b[2]))
		var half: Vector2 = b[1]
		if absf(local.x) < half.x + 0.3 and absf(local.y) < half.y + 0.3:
			return false
	for w: Array in _wet.get(k, []):
		if p.distance_to(w[0]) < float(w[1]):
			return false
	if _rail.has(k):
		return false
	for t: Vector2 in _trees.get(k, []):
		if p.distance_to(t) < 1.4:
			return false
	for j: Array in _jn:
		if p.distance_to(j[0]) < float(j[1]) + 1.5:
			return false
	var wt = game.world_terrain
	if wt != null and wt.ok and wt.covers(p.x, p.y):
		if wt.height(p.x, p.y) < 0.6:
			return false # the sea, the beach, the river bed
		var town = game.world_town
		if town != null and town.plan_ready and town.plan != null and town.plan.ok and town.plan.contains(p.x, p.y):
			var m: int = town.plan.mark_at(p.x, p.y)
			if m != 0 and m != CityPlan.SIDEWALK_MARK:
				return false
	return true


# ------------------------------------------------------------ laying out

func _lay_village() -> void:
	var VillageNav = preload("res://game/life/npc/VillageNav.gd")
	for road: Array in VillageNav.ROADS:
		if float(road[1]) < 2.5:
			continue
		_lay_line(_v2s(road[2]), float(road[1]) * 0.5, "village", false)


func _lay_world() -> void:
	var tr = game.transit
	if tr != null and tr.ok:
		for road: Dictionary in tr.data.get("pave", []):
			_lay_line(_v2s(road.pts), 3.0, "rural", false)
	var wt = game.world_terrain
	if wt == null or not wt.ok:
		return
	for road: Dictionary in wt.meta.get("roads", []):
		var nm := str(road.name)
		if nm.begins_with("turn_") or nm.ends_with("_in"):
			continue
		if nm == "avenue" or nm.begins_with("street"):
			continue # the city plan's streets (_lay_city)
		var kind := "rural_lv" if nm.begins_with("hamlet") or nm.begins_with("resort") else "rural"
		_lay_line(_v2s(road.pts), float(road.get("width", 6.0)) * 0.5, kind, nm == "ring")


# The city waits for its plan (a worker thread); update() calls this.
func _lay_city() -> void:
	var town = game.world_town
	var plan = town.plan
	for i in plan.trees.size():
		var t: Array = plan.trees[i]
		var p := Vector2(float(t[0]), float(t[1]))
		var k := _key(p, SEG)
		if not _trees.has(k):
			_trees[k] = []
		(_trees[k] as Array).append(p)
	for b: Dictionary in plan.buildings:
		_add_house(Vector2(float(b.x), float(b.z)), Vector2(float(b.w), float(b.d)) * 0.5, float(b.yaw), minf(float(b.get("floors", 2)) * 3.2, 4.2))
	var n0 := poles.size()
	for s: Dictionary in plan.streets:
		if str(s.get("kind", "")) == "alley":
			continue
		var pts: Array = []
		for q: Vector2 in (s.pts as PackedVector2Array):
			pts.append(q)
		_lay_line(pts, float(s.w) * 0.5, "city", false)
	_brace_bends()
	print("POWER LINES city: %d poles" % (poles.size() - n0))
	_retile()


# Poles along one road polyline, on its right, their wires and drops.
func _lay_line(pts: Array, hw: float, kind: String, sparse: bool) -> void:
	if pts.size() < 2:
		return
	var spec: Dictionary = KINDS[kind]
	var spacing: float = float(spec.spacing) * (1.25 if sparse else 1.0)
	# dense resample (1 m) with arc length
	var dense: Array = [pts[0]]
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var n := maxi(1, int(ceil(a.distance_to(b))))
		for k in range(1, n + 1):
			dense.append(a.lerp(b, float(k) / float(n)))
	if dense.size() < 4:
		return
	var off: float = hw + float(spec.off)
	var prev := -1
	var i := 0
	var side := 1.0
	while i < dense.size() - 1:
		var placed := -1
		# the furthest spot within the spacing whose chord keeps near the road
		var hi := mini(i + int(spacing), dense.size() - 1)
		if prev < 0:
			hi = i
		var j := hi
		while j >= i + (0 if prev < 0 else 6):
			if prev >= 0 and not _chord_ok(dense, i, j, 2.2):
				j -= 1
				continue
			var got := _pole_at(dense, j, off, side, kind)
			if got < 0:
				got = _pole_at(dense, j, off, -side, kind)
				if got >= 0:
					side = -side
			if got >= 0:
				placed = got
				break
			j -= 2
		if placed < 0:
			# nowhere to stand for a whole span: the line breaks here
			prev = -1
			i = hi + 1 if hi > i else i + 1
			continue
		if prev >= 0:
			spans.append([prev, placed])
		prev = placed
		i = j if j > i else i + 1
		if i >= dense.size() - 2:
			break


func _chord_ok(dense: Array, i: int, j: int, dev: float) -> bool:
	var a: Vector2 = dense[i]
	var b: Vector2 = dense[j]
	for k in range(i + 1, j, 2):
		var c := Geometry2D.get_closest_point_to_segment(dense[k], a, b)
		if c.distance_to(dense[k]) > dev:
			return false
	return true


func _pole_at(dense: Array, j: int, off: float, side: float, kind: String) -> int:
	var p: Vector2 = dense[j]
	var t: Vector2 = ((dense[mini(j + 1, dense.size() - 1)] as Vector2) - (dense[maxi(j - 1, 0)] as Vector2)).normalized()
	var n := Vector2(-t.y, t.x) * side
	var q := p + n * off
	if not _near_poles(q, 6.0).is_empty():
		return -1
	if not _free(q, 0.35):
		return -1
	var y: float = game._ground_height(q.x, q.y)
	var across := Vector3(n.x, 0.0, n.y)
	var pole := {"pos": Vector3(q.x, y, q.y), "across": across, "kind": kind, "tr": false, "coil": false, "guy": null}
	var idx := poles.size()
	if kind == "city" or kind == "rural_lv":
		pole.tr = _rng.randf() < (0.12 if kind == "city" else 0.08)
		pole.coil = kind == "city" and _rng.randf() < 0.35
	poles.append(pole)
	_bucket_pole(idx)
	if bool(KINDS[kind].drops):
		_drops_for(idx)
	return idx


var _pole_grid := {} # Vector2i (16 m) -> Array of pole indices
func _bucket_pole(idx: int) -> void:
	var p: Vector3 = poles[idx].pos
	var k := _key(Vector2(p.x, p.z), 16.0)
	if not _pole_grid.has(k):
		_pole_grid[k] = []
	(_pole_grid[k] as Array).append(idx)


func _near_poles(q: Vector2, r: float) -> Array:
	var out: Array = []
	var k := _key(q, 16.0)
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for idx: int in _pole_grid.get(k + Vector2i(dx, dz), []):
				var p: Vector3 = poles[idx].pos
				if Vector2(p.x, p.z).distance_to(q) < r:
					out.append(poles[idx])
	return out


# A drop cable from this pole to each house within reach that has none yet.
var _served := {} # house key "x,z" -> true
func _drops_for(idx: int) -> void:
	var pole: Dictionary = poles[idx]
	var p: Vector3 = pole.pos
	var q := Vector2(p.x, p.z)
	var spec: Dictionary = KINDS[pole.kind]
	var lv: Array = spec.wires[0] if pole.kind == "village" else spec.wires[3]
	var from := _attach(pole, float(lv[0]), float(lv[1]) - 0.15)
	var k := _key(q, 16.0)
	var reach := 16.0 if pole.kind == "city" else 22.0
	var n := 0
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			for h: Array in _houses.get(k + Vector2i(dx, dz), []):
				var c: Vector2 = h[0]
				var hid := "%d,%d" % [int(c.x * 2.0), int(c.y * 2.0)]
				if _served.has(hid):
					continue
				# the nearest point of the house's footprint to the pole
				var local := (q - c).rotated(float(h[2]))
				var half: Vector2 = h[1]
				var near := Vector2(clampf(local.x, -half.x, half.x), clampf(local.y, -half.y, half.y))
				var w := c + near.rotated(-float(h[2]))
				if w.distance_to(q) > reach or w.distance_to(q) < 2.0:
					continue
				var gy: float = game._ground_height(w.x, w.y)
				var to := Vector3(w.x, gy + clampf(float(h[3]) - 0.6, 2.6, 3.6), w.y)
				to += (Vector3(q.x, 0.0, q.y) - Vector3(w.x, 0.0, w.y)).normalized() * 0.08
				_served[hid] = true
				drops.append([from, to])
				n += 1
				if n >= 4:
					return


# Where the pole's wire slot `across` / `height` is in the world.
static func _attach(pole: Dictionary, across: float, height: float) -> Vector3:
	return (pole.pos as Vector3) + (pole.across as Vector3) * across + Vector3(0.0, height, 0.0)


# A guy wire where the line turns by more than ~25 degrees, pulling against
# the bend.
func _brace_bends() -> void:
	var nb := {}
	for s: Array in spans:
		for e in [0, 1]:
			var a: int = s[e]
			if not nb.has(a):
				nb[a] = []
			(nb[a] as Array).append(s[1 - e])
	for a: int in nb:
		var ends: Array = nb[a]
		var p: Vector3 = poles[a].pos
		if poles[a].guy != null:
			continue
		var pull := Vector3.ZERO
		for b: int in ends:
			pull += ((poles[b].pos as Vector3) - p).normalized()
		pull.y = 0.0
		if ends.size() == 1 or pull.length() > 0.45:
			var dir := -pull.normalized() if pull.length() > 0.01 else Vector3.RIGHT
			var g := p + dir * 3.5
			var q := Vector2(g.x, g.z)
			if _free(q, 0.3):
				g.y = game._ground_height(q.x, q.y)
				poles[a].guy = g


# ------------------------------------------------------------ tiles

func _retile() -> void:
	_tiles.clear()
	for i in poles.size():
		var p: Vector3 = poles[i].pos
		_tile(Vector2(p.x, p.z)).poles.append(i)
	for s: Array in spans:
		var m: Vector3 = ((poles[s[0]].pos as Vector3) + (poles[s[1]].pos as Vector3)) * 0.5
		_tile(Vector2(m.x, m.z)).spans.append(s)
	for d: Array in drops:
		var m: Vector3 = d[0]
		_tile(Vector2(m.x, m.z)).drops.append(d)
	for k: Vector2i in _built.keys():
		(_built[k] as Node3D).queue_free()
	_built.clear()


func _tile(p: Vector2) -> Dictionary:
	var k := _key(p, TILE)
	if not _tiles.has(k):
		_tiles[k] = {"poles": [], "spans": [], "drops": []}
	return _tiles[k]


func _process(delta: float) -> void:
	if not ok:
		return
	if _tiles.is_empty():
		_retile()
	if not _city_done:
		var town = game.world_town
		if town != null and town.plan_ready and town.plan != null and town.plan.ok and _tile_jobs.is_empty():
			_city_done = true
			_lay_city() # (not while a worker reads the poles and tiles it adds to)
	_attach_tiles()
	_time += delta
	if _time < 0.1:
		return
	_time = 0.0
	var cam: Camera3D = game.get_viewport().get_camera_3d()
	if cam == null:
		return
	var c := Vector2(cam.global_position.x, cam.global_position.z)
	# free far tiles
	for k: Vector2i in _built.keys():
		var tc := (Vector2(k) + Vector2(0.5, 0.5)) * TILE
		if tc.distance_to(c) > FREE_R:
			(_built[k] as Node3D).queue_free()
			_built.erase(k)
	for k: Vector2i in _tile_jobs.keys():
		if ((Vector2(k) + Vector2(0.5, 0.5)) * TILE).distance_to(c) > FREE_R and WorkerThreadPool.is_task_completed(int(_tile_jobs[k].task)):
			WorkerThreadPool.wait_for_task_completion(int(_tile_jobs[k].task))
			_tile_jobs.erase(k) # gone out of reach before it was attached
	# build the nearest missing tile
	var best := Vector2i.ZERO
	var bd := INF
	var ck := _key(c, TILE)
	var rr := int(ceil(BUILD_R / TILE)) + 1
	for dx in range(-rr, rr + 1):
		for dz in range(-rr, rr + 1):
			var k := ck + Vector2i(dx, dz)
			if _built.has(k) or _tile_jobs.has(k) or not _tiles.has(k):
				continue
			var d := ((Vector2(k) + Vector2(0.5, 0.5)) * TILE).distance_to(c)
			if d < BUILD_R and d < bd:
				bd = d
				best = k
	if bd < INF:
		_build_tile(best)


# A tile's geometry is made on a worker (a city tile is ~80 ms of SurfaceTool
# work: a hitch every time one streamed in); the main thread adds the meshes
# and the pole colliders once it is done (_attach_tile, from _process).
var _tile_jobs := {} # Vector2i -> {task, ps, ws}


func _build_tile(k: Vector2i) -> void:
	if _tile_jobs.has(k):
		return
	var job := {"task": -1, "ps": [], "ws": []}
	_tile_jobs[k] = job
	job.task = WorkerThreadPool.add_task(_tile_arrays.bind(k, job), false, "power tile")


func _tile_arrays(k: Vector2i, job: Dictionary) -> void:
	var t: Dictionary = _tiles[k]
	var ps := SurfaceTool.new()
	ps.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ws := SurfaceTool.new()
	ws.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in t.poles:
		_pole_mesh(ps, ws, poles[i], i)
	for s: Array in t.spans:
		_span_mesh(ws, poles[s[0]], poles[s[1]])
	for d: Array in t.drops:
		_wire(ws, d[0], d[1], 0.008, 0.35, CABLE, 8)
		_tube(ws, (d[1] as Vector3) + Vector3(0.0, -0.04, 0.0), (d[1] as Vector3) + Vector3(0.0, 0.05, 0.0), 0.025, 0.025, PORCELAIN, 5)
	job.ps = ps.commit_to_arrays()
	job.ws = ws.commit_to_arrays()


func _attach_tiles() -> void:
	for k: Vector2i in _tile_jobs.keys():
		var job: Dictionary = _tile_jobs[k]
		if not WorkerThreadPool.is_task_completed(int(job.task)):
			continue
		WorkerThreadPool.wait_for_task_completion(int(job.task))
		_tile_jobs.erase(k)
		_attach_tile(k, job)
		return # one a frame


func _attach_tile(k: Vector2i, job: Dictionary) -> void:
	var t: Dictionary = _tiles[k]
	var node := Node3D.new()
	node.name = "Power tile %d,%d" % [k.x, k.y]
	add_child(node)
	_built[k] = node
	var body := StaticBody3D.new()
	body.name = "Pole colliders"
	node.add_child(body)
	for i: int in t.poles:
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.2
		cyl.height = 4.0
		cs.shape = cyl
		cs.position = (poles[i].pos as Vector3) + Vector3(0.0, 2.0, 0.0)
		body.add_child(cs)
	for pair: Array in [[job.ps, "Poles", VIS_END, true], [job.ws, "Wires", WIRE_VIS_END, false]]:
		var arrays: Array = pair[0]
		if arrays.is_empty() or not (arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array) or (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.name = str(pair[1])
		mi.mesh = mesh
		mi.material_override = _mat
		mi.visibility_range_end = float(pair[2])
		mi.visibility_range_end_margin = 30.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(pair[3]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)


# ------------------------------------------------------------ meshes

func _pole_mesh(ps: SurfaceTool, ws: SurfaceTool, pole: Dictionary, idx: int) -> void:
	var spec: Dictionary = KINDS[pole.kind]
	var base: Vector3 = pole.pos
	var across: Vector3 = pole.across
	var along := across.cross(Vector3.UP).normalized()
	var h: float = spec.h
	var top := base + Vector3(0.0, h, 0.0)
	if spec.pole == "h":
		# H-section: two flanges and the web, tapering; bolt holes up the web
		for s: float in [-1.0, 1.0]:
			_prism(ps, base - Vector3(0.0, 0.8, 0.0), top, across * 0.1 * s, along, Vector2(0.05, 0.13), Vector2(0.04, 0.085), CONCRETE)
		_prism(ps, base - Vector3(0.0, 0.8, 0.0), top, Vector3.ZERO, along, Vector2(0.1, 0.03), Vector2(0.07, 0.03), CONCRETE_DARK)
		_box(ps, top + Vector3(0.0, 0.03, 0.0), across, along, Vector3(0.26, 0.06, 0.16), CONCRETE)
	else:
		_tube(ps, base - Vector3(0.0, 1.0, 0.0), base + Vector3(0.0, 0.9, 0.0), 0.2, 0.19, CONCRETE_DARK, 10)
		_tube(ps, base + Vector3(0.0, 0.9, 0.0), top, 0.19, 0.11, CONCRETE.lerp(CONCRETE_DARK, _hash(base.x, base.z) * 0.5), 10)
		_tube(ps, top, top + Vector3(0.0, 0.04, 0.0), 0.11, 0.02, CONCRETE_DARK, 10)
		# a painted band and the number plate at eye height
		_tube(ps, base + Vector3(0.0, 1.9, 0.0), base + Vector3(0.0, 2.05, 0.0), 0.187, 0.186, Color(0.75, 0.12, 0.1), 10)
		_box(ps, base + Vector3(0.0, 2.4, 0.0) - across * 0.185, across, along, Vector3(0.012, 0.22, 0.16), Color(0.92, 0.9, 0.82))
	var wires: Array = spec.wires
	for w: Array in wires:
		var att := _attach(pole, float(w[0]), float(w[1]))
		match str(w[4]):
			"alu":
				_insulator(ps, att)
			"cable":
				# the bundle's suspension clamp on a bolt
				_tube(ps, att - across * float(w[0]), att, 0.018, 0.018, STEEL, 5)
				_box(ps, att, across, along, Vector3(0.07, 0.09, 0.14), Color(0.12, 0.12, 0.12))
			_:
				_tube(ps, att - across * float(w[0]), att, 0.01, 0.01, STEEL, 4)
	if str(spec.pole) == "spun":
		# the steel crossarm with its two braces
		var arm_y: float = float(wires[0][1]) - 0.14
		var ac := base + Vector3(0.0, arm_y, 0.0)
		_box(ps, ac, across, along, Vector3(2.3, 0.08, 0.08), STEEL)
		for s: float in [-1.0, 1.0]:
			_tube(ps, ac + across * 0.75 * s, base + Vector3(0.0, arm_y - 0.7, 0.0) + across * 0.12 * s, 0.018, 0.018, STEEL, 4)
		if pole.kind == "city" or pole.kind == "rural_lv":
			# the telecom cables' strap band
			_tube(ps, base + Vector3(0.0, 6.5, 0.0), base + Vector3(0.0, 6.6, 0.0), 0.158, 0.158, Color(0.25, 0.26, 0.27), 10)
	if pole.tr:
		_transformer(ps, ws, pole)
	if pole.coil:
		# a spare coil of fibre hanging off the pole (every street has them)
		var cc := base + Vector3(0.0, 5.4, 0.0) + across * 0.3
		var prev := Vector3.ZERO
		for k in 17:
			var a := TAU * float(k) / 16.0
			var q := cc + along * cos(a) * 0.32 + Vector3(0.0, sin(a) * 0.3, 0.0) + across * sin(a * 3.0) * 0.02
			if k > 0:
				_tube(ws, prev, q, 0.018, 0.018, TELECOM[idx % TELECOM.size()], 4)
			prev = q
	if pole.guy != null:
		var g: Vector3 = pole.guy
		_tube(ws, top - Vector3(0.0, 0.7, 0.0), g + Vector3(0.0, 0.1, 0.0), 0.008, 0.008, STEEL, 4)
		_tube(ps, g - Vector3(0.0, 0.2, 0.0), g + Vector3(0.0, 0.25, 0.0), 0.05, 0.03, CONCRETE_DARK, 5)
	# the down lead to the earth rod
	_tube(ws, base + Vector3(0.0, 0.2, 0.0) - across * 0.2, top - Vector3(0.0, 0.3, 0.0) - across * 0.12, 0.006, 0.006, Color(0.2, 0.2, 0.2), 3)


func _insulator(st: SurfaceTool, at: Vector3) -> void:
	# a porcelain pin insulator: the pin and three sheds
	_tube(st, at - Vector3(0.0, 0.2, 0.0), at - Vector3(0.0, 0.12, 0.0), 0.015, 0.015, STEEL, 4)
	for k in 3:
		var y := -0.12 + float(k) * 0.045
		_tube(st, at + Vector3(0.0, y, 0.0), at + Vector3(0.0, y + 0.035, 0.0), 0.065 - float(k) * 0.01, 0.03, PORCELAIN, 8)
	_tube(st, at - Vector3(0.0, 0.01, 0.0), at + Vector3(0.0, 0.02, 0.0), 0.03, 0.03, PORCELAIN, 8)


func _transformer(ps: SurfaceTool, ws: SurfaceTool, pole: Dictionary) -> void:
	var base: Vector3 = pole.pos
	var across: Vector3 = pole.across
	var along := across.cross(Vector3.UP).normalized()
	var y := 5.2 if pole.kind == "city" else 5.6
	var c := base + Vector3(0.0, y, 0.0) - across * 0.55
	# the bracket, the tank, its cooling fins, the lid and the three bushings
	_box(ps, base + Vector3(0.0, y - 0.05, 0.0) - across * 0.3, across, along, Vector3(0.7, 0.08, 0.5), STEEL)
	_tube(ps, c, c + Vector3(0.0, 0.95, 0.0), 0.34, 0.34, Color(0.6, 0.63, 0.62), 12)
	for k in 8:
		var a := TAU * float(k) / 8.0
		var d := across * cos(a) + along * sin(a)
		_box(ps, c + Vector3(0.0, 0.45, 0.0) + d * 0.37, d, Vector3.UP.cross(d), Vector3(0.08, 0.7, 0.015), Color(0.56, 0.59, 0.58))
	_tube(ps, c + Vector3(0.0, 0.95, 0.0), c + Vector3(0.0, 1.02, 0.0), 0.36, 0.3, Color(0.55, 0.57, 0.56), 12)
	var spec: Dictionary = KINDS[pole.kind]
	for k in 3:
		var b := c + Vector3(0.0, 1.02, 0.0) + along * (float(k) - 1.0) * 0.16
		_tube(ps, b, b + Vector3(0.0, 0.2, 0.0), 0.03, 0.02, Color(0.45, 0.3, 0.2), 6)
		# the jumper up to the line
		var w: Array = spec.wires[k]
		_wire(ws, b + Vector3(0.0, 0.2, 0.0), _attach(pole, float(w[0]), float(w[1])), 0.007, 0.15, ALU, 5)
		# fuse cutouts on the arm
		var f := _attach(pole, float(w[0]) * 0.6, float(w[1]) - 0.45)
		_tube(ps, f, f + Vector3(0.0, 0.3, 0.0), 0.02, 0.02, Color(0.4, 0.28, 0.2), 5)
	# the low-voltage tails down to the bundle
	_wire(ws, c + Vector3(0.0, 0.6, 0.0) - across * 0.34, _attach(pole, float(spec.wires[3][0]), float(spec.wires[3][1])), 0.015, 0.2, CABLE, 6)


func _span_mesh(ws: SurfaceTool, a: Dictionary, b: Dictionary) -> void:
	var wa: Array = KINDS[a.kind].wires
	var wb: Array = KINDS[b.kind].wires
	var n := mini(wa.size(), wb.size())
	for i in n:
		var w: Array = wa[i]
		var pa := _attach(a, float(w[0]), float(w[1]))
		var pb := _attach(b, float((wb[i] as Array)[0]), float((wb[i] as Array)[1]))
		var span := Vector2(pa.x, pa.z).distance_to(Vector2(pb.x, pb.z))
		var sag := span * float(w[3]) * (0.85 + _hash(pa.x + float(i), pa.z) * 0.35)
		var col: Color = CABLE
		match str(w[4]):
			"alu":
				col = ALU
			"tel":
				col = TELECOM[(i + int(absf(pa.x))) % TELECOM.size()]
		_wire(ws, pa, pb, float(w[2]), sag, col, clampi(int(span / 3.0), 6, 14))


# A sagging wire a -> b (a parabola, close enough to the catenary).
func _wire(st: SurfaceTool, a: Vector3, b: Vector3, r: float, sag: float, col: Color, segs: int) -> void:
	var prev := a
	for i in range(1, segs + 1):
		var t := float(i) / float(segs)
		var p := a.lerp(b, t)
		p.y -= sag * 4.0 * t * (1.0 - t)
		_tube(st, prev, p, r, r, col, 4 if r < 0.02 else 6)
		prev = p


static func _hash(x: float, z: float) -> float:
	return fposmod(sin(x * 12.9898 + z * 78.233) * 43758.5453, 1.0)


# A tube a -> b, radius r0 at a and r1 at b, `sides` facets, faces outward.
static func _tube(st: SurfaceTool, a: Vector3, b: Vector3, r0: float, r1: float, col: Color, sides: int) -> void:
	var d := b - a
	if d.length() < 0.0001:
		return
	var ax := d.normalized()
	var u := ax.cross(Vector3.UP if absf(ax.y) < 0.95 else Vector3.RIGHT).normalized()
	var v := ax.cross(u).normalized()
	st.set_color(col)
	for k in sides:
		var a0 := TAU * float(k) / float(sides)
		var a1 := TAU * float(k + 1) / float(sides)
		var n0 := u * cos(a0) + v * sin(a0)
		var n1 := u * cos(a1) + v * sin(a1)
		var p0 := a + n0 * r0
		var p1 := a + n1 * r0
		var q0 := b + n0 * r1
		var q1 := b + n1 * r1
		_tri(st, p0, q0, q1, n0, n0, n1)
		_tri(st, p0, q1, p1, n0, n1, n1)
	if r1 > 0.05:
		for k in sides:
			var a0 := TAU * float(k) / float(sides)
			var a1 := TAU * float(k + 1) / float(sides)
			_tri(st, b, b + (u * cos(a0) + v * sin(a0)) * r1, b + (u * cos(a1) + v * sin(a1)) * r1, ax, ax, ax)


# One triangle with its normals, wound so its front faces along the normals.
static func _tri(st: SurfaceTool, p: Vector3, q: Vector3, r: Vector3, np: Vector3, nq: Vector3, nr: Vector3) -> void:
	if (r - p).cross(q - p).dot(np + nq + nr) < 0.0:
		var t := q
		q = r
		r = t
		var tn := nq
		nq = nr
		nr = tn
	st.set_normal(np)
	st.add_vertex(p)
	st.set_normal(nq)
	st.add_vertex(q)
	st.set_normal(nr)
	st.add_vertex(r)


# A box centred at c with axes x (across), z (along) and up.
static func _box(st: SurfaceTool, c: Vector3, x: Vector3, z: Vector3, size: Vector3, col: Color) -> void:
	x = x.normalized()
	z = z.normalized()
	var y := Vector3.UP if absf(x.dot(Vector3.UP)) < 0.9 and absf(z.dot(Vector3.UP)) < 0.9 else x.cross(z).normalized()
	var ax := [x * size.x * 0.5, y * size.y * 0.5, z * size.z * 0.5]
	st.set_color(col)
	for i in 3:
		for s: float in [-1.0, 1.0]:
			var n: Vector3 = (ax[i] as Vector3).normalized() * s
			var o: Vector3 = c + (ax[i] as Vector3) * s
			var e1: Vector3 = ax[(i + 1) % 3]
			var e2: Vector3 = ax[(i + 2) % 3]
			_tri(st, o - e1 - e2, o + e1 - e2, o + e1 + e2, n, n, n)
			_tri(st, o - e1 - e2, o + e1 + e2, o - e1 + e2, n, n, n)


# A tapering rectangular shaft from a to b (vertical), offset sideways,
# half sizes (across, along) at the bottom and at the top.
static func _prism(st: SurfaceTool, a: Vector3, b: Vector3, off: Vector3, along: Vector3, h0: Vector2, h1: Vector2, col: Color) -> void:
	var across := along.cross(Vector3.UP).normalized() * -1.0
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	st.set_color(col)
	for k in 4:
		var c0: Vector2 = corners[k]
		var c1: Vector2 = corners[(k + 1) % 4]
		var p0 := a + off + across * c0.x * h0.x + along * c0.y * h0.y
		var p1 := a + off + across * c1.x * h0.x + along * c1.y * h0.y
		var q0 := b + off + across * c0.x * h1.x + along * c0.y * h1.y
		var q1 := b + off + across * c1.x * h1.x + along * c1.y * h1.y
		var mid := (c0 + c1) * 0.5
		var n := (across * mid.x + along * mid.y).normalized()
		_tri(st, p0, q0, q1, n, n, n)
		_tri(st, p0, q1, p1, n, n, n)

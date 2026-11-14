extends RefCounted
class_name CityPlan
# game/world/CityPlan.gd — the dense city layout in the north of the outer
# world, generated once (on a worker thread) from the baked road network.
#
# The bake (tools/gen_world.py) only gave the city its 5 east-west streets,
# the avenue and two north-south streets, with a single sparse row of lots
# along each: from the street the town read as detached boxes on a lawn.
# This plan fills the blocks the way a Vietnamese town grows:
#  * extra north-south streets every ~110 m and hẻm (4 m alleys) between
#    every pair of streets, so no block is deeper than ~60 m;
#  * along both sides of every street and alley, a continuous wall of tube
#    houses (nhà ống, 3.5–7 m frontage, 2–5 floors), with the odd wide
#    apartment / hotel / office block (6–12 floors) on the main streets and
#    near the centre;
#  * an occupancy grid keeps houses off the roads, sidewalks, the river, the
#    market and the station.
# Output is deterministic (seeded) and bucketed per streamer cell, so a cell
# rebuilt after unloading gets exactly the same houses.

const CELL_GRID := 1.0 # occupancy grid resolution, m
const ROAD_MARK := 1
const BUILDING_MARK := 2
const SIDEWALK_MARK := 3
const INSET := 0.45 # footprints test/claim this far inside their edges, so neighbours can share a wall
const SIDEWALK := 3.0 # main streets and streets
const SIDEWALK_ALLEY := 0.8
const RIVER_HALF := 15.0 + 6.0 # half the river plus a bank
const CENTRE := Vector2(-20.0, -900.0) # downtown: taller buildings near here

var ok := false
var rect := Rect2() # the city's bounding box, world XZ
var streets: Array = [] # {pts: PackedVector2Array, w: float, kind: "main"|"street"|"alley", name: String}
var buildings: Array = [] # {x, z, yaw, w, d, floors, style, seed, y}
var by_cell: Dictionary = {} # Vector2i -> Array of building indices
var streets_by_cell: Dictionary = {} # Vector2i -> Array of [street index, seg index]
var trees: Array = [] # [x, z, kind, scale, yaw]: street trees on the sidewalks (flora kinds 4 bàng, 5 sao, 6 phượng)
var trees_by_cell: Dictionary = {} # Vector2i -> Array of tree indices
var river: PackedVector2Array = PackedVector2Array()
var reserved: Array = [] # [Vector2 centre, float radius] (market, station, bridges)

var _grid := PackedByteArray()
var _gw := 0
var _gh := 0
var _extent: Array = [] # [z, x_min, x_max] rows from the E-W streets, sorted by z (north = more negative)
var _rail_cells := {} # Vector2i (32 m) -> PackedVector2Array of railway centreline points
const RAIL_CLEAR := 7.0 # m either side of the track kept free of houses


# Metres from (x, z) to the railway (INF far from it).
func rail_distance(p: Vector2) -> float:
	var best := INF
	var k := Vector2i(floori(p.x / 32.0), floori(p.y / 32.0))
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var list = _rail_cells.get(k + Vector2i(dx, dz))
			if list == null:
				continue
			for q: Vector2 in list:
				best = minf(best, q.distance_to(p))
	return best


# `terrain` is a WorldTerrain (only meta, cell_of and overview_height are
# used: all read-only after load, so this is safe on a worker thread).
func generate(terrain) -> void:
	var meta: Dictionary = terrain.meta
	var lots: Array = meta.get("lots", [])
	var xs: Array = []
	var zs: Array = []
	for lot: Dictionary in lots:
		if String(lot.get("zone", "")) != "city":
			continue
		xs.append(float(lot.x))
		zs.append(float(lot.z))
		var kind := String(lot.get("kind", "house"))
		if kind == "market" or kind == "station":
			reserved.append([Vector2(float(lot.x), float(lot.z)), 0.5 * Vector2(float(lot.w), float(lot.d)).length() + 4.0])
	if xs.is_empty():
		return
	rect = Rect2(float(xs.min()) - 40.0, float(zs.min()) - 20.0, 0.0, 0.0)
	rect.end = Vector2(float(xs.max()) + 40.0, float(zs.max()) + 12.0)
	for b: Dictionary in meta.get("bridges", []):
		var bm := Vector2((float(b.x0) + float(b.x1)) * 0.5, (float(b.z0) + float(b.z1)) * 0.5)
		reserved.append([bm, 36.0])
	for p: Array in meta.get("river", []):
		river.append(Vector2(float(p[0]), float(p[1])))
	# the railway loop (gen_world.py) runs along the city's south edge: its
	# corridor is kept clear, and no new street or alley crosses it
	for q: Array in meta.get("rail", {}).get("pts", []):
		var rp := Vector2(float(q[0]), float(q[1]))
		var rk := Vector2i(floori(rp.x / 32.0), floori(rp.y / 32.0))
		if not _rail_cells.has(rk):
			_rail_cells[rk] = PackedVector2Array()
		_rail_cells[rk].append(rp)
	for st: Dictionary in meta.get("rail", {}).get("stations", []):
		reserved.append([Vector2(float(st.x), float(st.z)), 66.0])
	_gw = int(ceil(rect.size.x / CELL_GRID))
	_gh = int(ceil(rect.size.y / CELL_GRID))
	_grid.resize(_gw * _gh)
	_grid.fill(0)

	_collect_streets(meta)
	_add_grid_streets()
	for s: Dictionary in streets:
		_mark_street(s)
	_mark_river()
	for cell in _rail_cells:
		for rp: Vector2 in _rail_cells[cell]:
			_mark_disc(rp, RAIL_CLEAR)
	for r: Array in reserved:
		_mark_disc(r[0], r[1])
	# densest first: main streets claim their frontage, then streets, then alleys
	var rng := RandomNumberGenerator.new()
	rng.seed = 91117
	for pass_kind in ["main", "street", "alley"]:
		for si in streets.size():
			if String(streets[si].kind) == pass_kind:
				_line_street(si, rng)
	_plant_street_trees(rng)
	for i in trees.size():
		var tk: Vector2i = terrain.cell_of(float(trees[i][0]), float(trees[i][1]))
		if not trees_by_cell.has(tk):
			trees_by_cell[tk] = []
		trees_by_cell[tk].append(i)
	for i in buildings.size():
		var bld: Dictionary = buildings[i]
		bld.y = terrain.overview_height(float(bld.x), float(bld.z))
		var key: Vector2i = terrain.cell_of(float(bld.x), float(bld.z))
		if not by_cell.has(key):
			by_cell[key] = []
		by_cell[key].append(i)
	for si in streets.size():
		var pts: PackedVector2Array = streets[si].pts
		for k in pts.size() - 1:
			var mid := (pts[k] + pts[k + 1]) * 0.5
			var key2: Vector2i = terrain.cell_of(mid.x, mid.y)
			if not streets_by_cell.has(key2):
				streets_by_cell[key2] = []
			streets_by_cell[key2].append([si, k])
	ok = true


# What the city has at this spot: 0 open ground (a courtyard / the edge), 1
# roadway, river or reserved, 2 a building, 3 a sidewalk. Read-only after
# generate(), so flora/grass workers may call it.
func mark_at(x: float, z: float) -> int:
	if not ok:
		return 0
	var k := _gi(Vector2(x, z))
	return _grid[k] if k >= 0 else 0


# Vegetation belongs on sidewalks (street trees) and courtyards, never on a
# roof or a roadway.
func allows_plant(x: float, z: float) -> bool:
	var m := mark_at(x, z)
	return m == 0 or m == SIDEWALK_MARK


func contains(x: float, z: float) -> bool:
	if not rect.has_point(Vector2(x, z)):
		return false
	var ex := _x_extent(z)
	return x >= ex.x and x <= ex.y


# ------------------------------------------------------------ streets

func _collect_streets(meta: Dictionary) -> void:
	var ew: Array = []
	for road: Dictionary in meta.get("roads", []):
		if String(road.get("kind", "")) != "asphalt":
			continue
		var name := String(road.get("name", ""))
		var pts := PackedVector2Array()
		for p: Array in road.get("pts", []):
			var v := Vector2(float(p[0]), float(p[1]))
			if rect.grow(6.0).has_point(v):
				pts.append(v)
			elif pts.size() >= 2:
				break # left the city: keep only the first run inside
		if pts.size() < 2:
			continue
		var kind := "main" if name in ["avenue", "street_1", "street_3"] else "street"
		streets.append({"pts": pts, "w": float(road.get("width", 7.0)), "kind": kind, "name": name, "baked": true})
		var span := pts[pts.size() - 1] - pts[0]
		if absf(span.x) > absf(span.y) * 3.0 and absf(span.x) > 300.0:
			ew.append([(pts[0].y + pts[pts.size() - 1].y) * 0.5, minf(pts[0].x, pts[pts.size() - 1].x), maxf(pts[0].x, pts[pts.size() - 1].x)])
	ew.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0])) # south (less negative z) first
	_extent = ew


# x range of the built-up area at this z: interpolated between the E-W
# streets' end points, shrinking a little past the first and last street.
func _x_extent(z: float) -> Vector2:
	if _extent.is_empty():
		return Vector2(rect.position.x, rect.end.x)
	if z >= float(_extent[0][0]):
		return Vector2(float(_extent[0][1]), float(_extent[0][2]))
	for i in _extent.size() - 1:
		var a: Array = _extent[i]
		var b: Array = _extent[i + 1]
		if z <= float(a[0]) and z >= float(b[0]):
			var t := (z - float(a[0])) / minf(float(b[0]) - float(a[0]), -0.001)
			return Vector2(lerpf(float(a[1]), float(b[1]), t), lerpf(float(a[2]), float(b[2]), t))
	var last: Array = _extent[_extent.size() - 1]
	var k := clampf((float(last[0]) - z) / 200.0, 0.0, 1.0)
	return Vector2(float(last[1]) * (1.0 - 0.25 * k), float(last[2]) * (1.0 - 0.25 * k))


func _river_z(x: float) -> float:
	if river.is_empty():
		return INF
	for i in river.size() - 1:
		if x >= river[i].x and x <= river[i + 1].x:
			var t := (x - river[i].x) / maxf(river[i + 1].x - river[i].x, 0.001)
			return lerpf(river[i].y, river[i + 1].y, t)
	return river[0].y


# New N-S streets every ~110 m (6 m wide) and hẻm midway between every pair
# of streets, both directions; each is cut at the river and at the city edge.
func _add_grid_streets() -> void:
	var ns_x: Array = []
	var x := rect.position.x + 60.0
	while x < rect.end.x - 40.0:
		ns_x.append(x)
		x += 110.0
	# don't double up next to the baked N-S streets
	var baked_ns: Array = []
	for s: Dictionary in streets:
		if String(s.name) in ["avenue", "street_w", "street_e"]:
			baked_ns.append(s)
	var new_ns: Array = []
	for nx: float in ns_x:
		var clash := false
		for s: Dictionary in baked_ns:
			var pts: PackedVector2Array = s.pts
			if absf(pts[pts.size() / 2].x - nx) < 45.0:
				clash = true
		if not clash:
			new_ns.append(nx)
			_add_ns(nx, 6.0, "street", "ns_%d" % int(nx))
	# every N-S line (baked + new), sorted, for the alleys between them
	var all_ns: Array = new_ns.duplicate()
	for s: Dictionary in baked_ns:
		var pts: PackedVector2Array = s.pts
		all_ns.append(pts[pts.size() / 2].x)
	all_ns.sort()
	for i in all_ns.size() - 1:
		var a: float = all_ns[i]
		var b: float = all_ns[i + 1]
		if b - a > 70.0:
			_add_ns((a + b) * 0.5, 4.0, "alley", "hem_ns_%d" % i)
	# E-W alleys midway between the E-W streets (and past the last one)
	var zs: Array = []
	for e: Array in _extent:
		zs.append(float(e[0]))
	zs.append(rect.position.y + 10.0)
	zs.push_front(rect.end.y - 6.0)
	for i in zs.size() - 1:
		var za: float = zs[i]
		var zb: float = zs[i + 1]
		var gap := za - zb
		if gap < 70.0:
			continue
		var parts := int(round(gap / 60.0))
		for k in range(1, parts):
			_add_ew(za - gap * float(k) / float(parts), 4.0, "alley", "hem_ew_%d_%d" % [i, k])


func _add_ns(x: float, w: float, kind: String, name: String) -> void:
	var run := PackedVector2Array()
	var z := rect.end.y - 4.0
	while z > rect.position.y + 4.0:
		var ex := _x_extent(z)
		var inside := x > ex.x + 8.0 and x < ex.y - 8.0 and absf(z - _river_z(x)) > RIVER_HALF + 2.0 and rail_distance(Vector2(x, z)) > RAIL_CLEAR + 4.0
		if inside:
			run.append(Vector2(x, z))
		elif run.size() >= 2:
			streets.append({"pts": run, "w": w, "kind": kind, "name": name})
			run = PackedVector2Array()
		else:
			run = PackedVector2Array()
		z -= 8.0
	if run.size() >= 2:
		streets.append({"pts": run, "w": w, "kind": kind, "name": name})


func _add_ew(z: float, w: float, kind: String, name: String) -> void:
	var ex := _x_extent(z)
	var run := PackedVector2Array()
	var x := ex.x + 6.0
	while x < ex.y - 6.0:
		if absf(z - _river_z(x)) > RIVER_HALF + 2.0 and rail_distance(Vector2(x, z)) > RAIL_CLEAR + 4.0:
			run.append(Vector2(x, z))
		elif run.size() >= 2:
			streets.append({"pts": run, "w": w, "kind": kind, "name": name})
			run = PackedVector2Array()
		else:
			run = PackedVector2Array()
		x += 8.0
	if run.size() >= 2:
		streets.append({"pts": run, "w": w, "kind": kind, "name": name})


# ------------------------------------------------------------ occupancy grid

func _gi(p: Vector2) -> int:
	var i := int((p.x - rect.position.x) / CELL_GRID)
	var j := int((p.y - rect.position.y) / CELL_GRID)
	if i < 0 or j < 0 or i >= _gw or j >= _gh:
		return -1
	return j * _gw + i


func _free(p: Vector2) -> bool:
	var k := _gi(p)
	return k >= 0 and _grid[k] == 0


func _mark_disc(c: Vector2, r: float, val: int = 1, only_free := false) -> void:
	var steps := int(ceil(r / CELL_GRID))
	for dj in range(-steps, steps + 1):
		for di in range(-steps, steps + 1):
			var p := c + Vector2(di, dj) * CELL_GRID
			if p.distance_to(c) <= r:
				var k := _gi(p)
				if k >= 0 and (not only_free or _grid[k] == 0):
					_grid[k] = val


func _mark_street(s: Dictionary) -> void:
	var pts: PackedVector2Array = s.pts
	var road: float = float(s.w) * 0.5
	var half: float = road + (SIDEWALK_ALLEY if String(s.kind) == "alley" else SIDEWALK) - 0.4
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		var n := int(ceil(a.distance_to(b) / 1.0))
		for i in n + 1:
			var p := a.lerp(b, float(i) / float(maxi(n, 1)))
			_mark_disc(p, half, SIDEWALK_MARK, true)
			_mark_disc(p, road, ROAD_MARK)


func _mark_river() -> void:
	var x := rect.position.x
	while x <= rect.end.x:
		var rz := _river_z(x)
		var z := rz - RIVER_HALF
		while z <= rz + RIVER_HALF:
			var k := _gi(Vector2(x, z))
			if k >= 0:
				_grid[k] = 1
			z += CELL_GRID
		x += CELL_GRID


# The footprint (local u along w, v along d, centre c, yaw) is free: every
# grid sample inside it.
func _fits(c: Vector2, yaw: float, w: float, d: float) -> bool:
	var u := Vector2(cos(yaw), -sin(yaw))
	var v := Vector2(sin(yaw), cos(yaw))
	var iw := w - 2.0 * INSET
	var id := d - 2.0 * INSET
	var nu := int(ceil(iw / 0.9))
	var nv := int(ceil(id / 0.9))
	for i in nu + 1:
		for j in nv + 1:
			var p := c + u * (iw * (float(i) / float(nu) - 0.5)) + v * (id * (float(j) / float(nv) - 0.5))
			if not _free(p) or not contains(p.x, p.y):
				return false
	return true


func _claim(c: Vector2, yaw: float, w: float, d: float) -> void:
	var u := Vector2(cos(yaw), -sin(yaw))
	var v := Vector2(sin(yaw), cos(yaw))
	var iw := w - 2.0 * INSET
	var id := d - 2.0 * INSET
	var nu := int(ceil(iw / 0.5))
	var nv := int(ceil(id / 0.5))
	for i in nu + 1:
		for j in nv + 1:
			var p := c + u * (iw * (float(i) / float(nu) - 0.5)) + v * (id * (float(j) / float(nv) - 0.5))
			var k := _gi(p)
			if k >= 0:
				_grid[k] = BUILDING_MARK


# ------------------------------------------------------------ houses along a street

func _line_street(si: int, rng: RandomNumberGenerator) -> void:
	var s: Dictionary = streets[si]
	var pts: PackedVector2Array = s.pts
	var kind := String(s.kind)
	var alley := kind == "alley"
	var off: float = float(s.w) * 0.5 + (SIDEWALK_ALLEY if alley else SIDEWALK)
	# arc length along the whole polyline: the baked streets are sampled
	# every few metres, so houses must span joints
	var cum := PackedFloat32Array([0.0])
	for k in pts.size() - 1:
		cum.append(cum[k] + pts[k].distance_to(pts[k + 1]))
	var total: float = cum[cum.size() - 1]
	for side: float in [-1.0, 1.0]:
		var cur := 0.5
		while cur < total:
			var big: bool = not alley and rng.randf() < (0.12 if kind == "main" else 0.05)
			var w: float = rng.randf_range(14.0, 24.0) if big else (rng.randf_range(3.5, 5.5) if alley else rng.randf_range(4.0, 7.0))
			var d: float = rng.randf_range(16.0, 24.0) if big else (rng.randf_range(8.0, 12.0) if alley else rng.randf_range(12.0, 19.0))
			if cur + w > total:
				break
			var mid := _at(pts, cum, cur + w * 0.5)
			var a0 := _at(pts, cum, cur)
			var a1 := _at(pts, cum, cur + w)
			var t: Vector2 = (a1 - a0).normalized()
			var n: Vector2 = Vector2(-t.y, t.x) * side # away from the street
			var yaw := atan2(n.x, n.y) # local +v (lot back) points away from the street
			var placed := false
			var dd := d
			while dd >= (6.0 if alley else 8.0):
				var c: Vector2 = mid + n * (off + dd * 0.5)
				if _fits(c, yaw, w, dd):
					_claim(c, yaw, w, dd)
					buildings.append(_make(c, yaw, w, dd, big, kind, rng))
					placed = true
					break
				dd -= 3.0
			if placed:
				cur += w
				if rng.randf() < 0.06:
					cur += rng.randf_range(1.8, 2.8) # a narrow passage between houses
			elif big:
				pass # retry the same spot as an ordinary house
			else:
				cur += 1.0


func _at(pts: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Vector2:
	var lo := 0
	var hi := cum.size() - 1
	while hi - lo > 1:
		var m := (lo + hi) / 2
		if cum[m] <= s:
			lo = m
		else:
			hi = m
	var seg: float = maxf(cum[hi] - cum[lo], 0.0001)
	return pts[lo].lerp(pts[hi], clampf((s - cum[lo]) / seg, 0.0, 1.0))


# A row of big shade trees along both sidewalks of every street: bàng and
# sao on the main streets, phượng mixed in elsewhere, every 13–17 m, kept
# off junctions (roadway within 4 m ahead or behind) and off doorways.
func _plant_street_trees(rng: RandomNumberGenerator) -> void:
	for s: Dictionary in streets:
		var kind := String(s.kind)
		if kind == "alley":
			continue
		var pts: PackedVector2Array = s.pts
		var cum := PackedFloat32Array([0.0])
		for k in pts.size() - 1:
			cum.append(cum[k] + pts[k].distance_to(pts[k + 1]))
		var total: float = cum[cum.size() - 1]
		var off: float = float(s.w) * 0.5 + SIDEWALK - 0.9
		for side: float in [-1.0, 1.0]:
			var cur := rng.randf_range(4.0, 10.0)
			while cur < total - 4.0:
				var p := _at(pts, cum, cur)
				var t: Vector2 = (_at(pts, cum, minf(cur + 1.0, total)) - p).normalized()
				var n: Vector2 = Vector2(-t.y, t.x) * side
				var q: Vector2 = p + n * off
				var ok_spot := mark_at(q.x, q.y) == SIDEWALK_MARK
				for d: float in [-4.0, 4.0]:
					var r: Vector2 = q + t * d
					if mark_at(r.x, r.y) == ROAD_MARK:
						ok_spot = false # a junction: the cross street runs through here
				if ok_spot:
					var x := rng.randf()
					var tk := (4 if x < 0.45 else 5) if kind == "main" else (4 if x < 0.4 else (6 if x < 0.75 else 5))
					trees.append([q.x, q.y, tk, rng.randf_range(0.85, 1.25), rng.randf() * TAU])
				cur += rng.randf_range(13.0, 17.0)


func _make(c: Vector2, yaw: float, w: float, d: float, big: bool, kind: String, rng: RandomNumberGenerator) -> Dictionary:
	var centre_k := clampf(1.0 - c.distance_to(CENTRE) / 700.0, 0.0, 1.0)
	var floors: int
	var style := 0
	if big:
		style = 1
		floors = rng.randi_range(5, 8) + int(round(centre_k * 5.0))
	elif kind == "alley":
		floors = rng.randi_range(2, 3) + (1 if rng.randf() < centre_k * 0.5 else 0)
	else:
		floors = rng.randi_range(2, 4) + (1 if rng.randf() < 0.25 + centre_k * 0.5 else 0)
	return {"x": c.x, "z": c.y, "yaw": yaw, "w": w, "d": d, "floors": floors, "style": style, "seed": rng.randi(), "y": 0.0, "kind": kind}

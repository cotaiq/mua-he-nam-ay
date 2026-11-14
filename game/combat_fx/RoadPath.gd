extends RefCounted
# Plan 5b V1: where the roads are, for a vehicle that may only drive on them
# (the police Minsk). Reads the road polylines the game already exposes:
#   - game.transit.data.pave           the three routes out of the village (open)
#   - game.transit.data.village_loops  the village's lane loops (closed)
#   - game.world_terrain.meta.roads    the outer world's asphalt and dirt roads
# The routes' own loops (Transit.routes) repeat the same roads, so they are
# not read again. VillageNav has no public lane accessor (its `edges()` are
# graph edges between yard nodes, not the roads), so the village lanes come
# from village_loops.
#
#   nearest_road(p, max_dist)  {point, dir} of the road nearest to p, {} if none
#                              (on the road's centreline)
#   route_to(target, from_dist) points <= STEP m apart that run along the road
#       from `from_dist` m before the target's nearest road point up to it, in
#       the RIGHT-HAND lane of the direction of travel (Vietnam drives on the
#       right), LANE m off the centreline like Transit's cars (Transit._lane_pt:
#       centre + Vector2(-t.y, t.x) * lane). The village loops are centrelines
#       too (Vehicles.gd offsets its own lanes from the same corners), so they
#       are offset the same way.
#
# The road lists are read when setup() runs and again on demand if a source
# was not ready then (transit data loaded or world_terrain.ok turning true
# later), so setup() may be called early. Nothing is cached per frame.

const STEP := 3.5 # m between route points (a bike never sees more than 4)
const SAMPLE := 1.5 # m between the centreline samples the lane offset is applied to
const MAX_DIST := 60.0
const LANE := 1.6 # m right of the centreline (Transit.LANE.car)
const LANE_FRACTION := 0.27 # of a narrow road's width, at most

var game
# {pts: PackedVector2Array, cum: PackedFloat32Array, closed: bool, total: float, lane: float}
var _lines: Array = []
var _sig := -1


func setup(g) -> RefCounted:
	game = g
	_load()
	return self


# Which road sources are ready right now (bit 0: transit data, bit 1: world roads).
func _sources() -> int:
	var sig := 0
	var tr = game.get("transit") if game != null else null
	if tr != null and tr.get("data") is Dictionary and not (tr.data as Dictionary).is_empty():
		sig |= 1
	var wt = game.get("world_terrain") if game != null else null
	if wt != null and bool(wt.get("ok")) and wt.get("meta") is Dictionary:
		sig |= 2
	return sig


func _load() -> void:
	_lines.clear()
	_sig = _sources()
	if _sig & 1:
		var data: Dictionary = game.transit.data
		for road: Dictionary in data.get("pave", []):
			_add(road.get("pts", []), false, LANE)
		var loops = data.get("village_loops", {})
		if loops is Dictionary:
			for key in loops:
				_add(loops[key], true, LANE)
	if _sig & 2:
		for road: Dictionary in (game.world_terrain.meta as Dictionary).get("roads", []):
			_add(road.get("pts", []), false, minf(LANE, LANE_FRACTION * float(road.get("width", 6.0))))


func _ensure() -> void:
	if game != null and _sources() != _sig:
		_load()


func _add(src: Array, closed: bool, lane: float) -> void:
	if src.size() < 2:
		return
	var pts := PackedVector2Array()
	for q: Array in src:
		var p := Vector2(float(q[0]), float(q[1]))
		if pts.is_empty() or pts[pts.size() - 1].distance_squared_to(p) > 0.0001:
			pts.append(p)
	if closed and pts.size() > 2 and pts[0].distance_to(pts[pts.size() - 1]) > 0.01:
		pts.append(pts[0]) # store a closed loop as a polyline that returns to its start
	if pts.size() < 2:
		return
	var cum := PackedFloat32Array([0.0])
	for k in pts.size() - 1:
		cum.append(cum[k] + pts[k].distance_to(pts[k + 1]))
	_lines.append({"pts": pts, "cum": cum, "closed": closed, "total": cum[cum.size() - 1], "lane": lane})


func _ground(x: float, z: float) -> float:
	if game != null and game.has_method("_ground_height"):
		var tr = game.get("transit")
		if tr != null and tr.has_method("drawn_y"):
			var y: float = tr.drawn_y(x, z)
			if y > -1.0e8:
				return y
		return float(game._ground_height(x, z))
	return 0.0


# The nearest road point over every line: {line, s, d2, point2, dir2} or {}.
func _closest(p: Vector2, max_dist: float) -> Dictionary:
	var best := {}
	var best_d2 := max_dist * max_dist
	for li in _lines.size():
		var pts: PackedVector2Array = _lines[li].pts
		var cum: PackedFloat32Array = _lines[li].cum
		for k in pts.size() - 1:
			var a := pts[k]
			var b := pts[k + 1]
			var ab := b - a
			var len2 := ab.length_squared()
			if len2 < 0.000001:
				continue
			var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
			var q := a + ab * t
			var d2 := q.distance_squared_to(p)
			if d2 < best_d2:
				best_d2 = d2
				best = {"line": li, "s": cum[k] + sqrt(len2) * t, "d2": d2, "point2": q, "dir2": ab.normalized()}
	return best


func nearest_road(p: Vector3, max_dist := MAX_DIST) -> Dictionary:
	_ensure()
	var c := _closest(Vector2(p.x, p.z), max_dist)
	if c.is_empty():
		return {}
	var q: Vector2 = c.point2
	var d: Vector2 = c.dir2
	return {"point": Vector3(q.x, _ground(q.x, q.y), q.y), "dir": Vector3(d.x, 0.0, d.y)}


# The point of a line at arc length s (a closed line wraps).
func _at(li: int, s: float) -> Vector2:
	var line: Dictionary = _lines[li]
	var total: float = line.total
	s = fposmod(s, total) if bool(line.closed) else clampf(s, 0.0, total)
	var cum: PackedFloat32Array = line.cum
	var pts: PackedVector2Array = line.pts
	var k := clampi(cum.bsearch(s, true) - 1, 0, pts.size() - 2)
	var seg := cum[k + 1] - cum[k]
	return pts[k].lerp(pts[k + 1], (s - cum[k]) / seg if seg > 0.0001 else 0.0)


# Points along the road of the target's nearest road point, ending there and
# starting `from_dist` m back (as far as the road allows; from the other end
# when there is more road that way). Empty when no road lies within MAX_DIST.
func route_to(target: Vector3, from_dist := 120.0) -> PackedVector3Array:
	_ensure()
	var out := PackedVector3Array()
	var c := _closest(Vector2(target.x, target.z), MAX_DIST)
	if c.is_empty():
		return out
	var li: int = c.line
	var line: Dictionary = _lines[li]
	var total: float = line.total
	var s: float = c.s
	var forward := 1.0 # +1: the bike drives toward growing arc length
	var room := from_dist
	if not bool(line.closed):
		# room behind the target when driving forward is s; driving the other way it is total - s
		var behind := s
		var ahead := total - s
		if behind < from_dist and ahead > behind:
			forward = -1.0
			room = minf(from_dist, ahead)
		else:
			room = minf(from_dist, behind)
	else:
		room = minf(from_dist, total * 0.9)
	# centreline samples from the start to the target, offset into the right-hand
	# lane of the way we drive, then thinned to at most STEP m between points
	var lane: float = line.lane
	var n := maxi(int(ceil(room / SAMPLE)), 1)
	var samples: Array = []
	for i in n + 1:
		var d := room * (1.0 - float(i) / float(n)) # distance still to go to the target
		var at := s - forward * d
		var q := _at(li, at)
		var t := (_at(li, at + forward * 0.75) - _at(li, at - forward * 0.75))
		if t.length() < 0.01:
			t = Vector2(1.0, 0.0)
		t = t.normalized()
		samples.append(q + Vector2(-t.y, t.x) * lane)
	var last := 0
	_emit(out, samples[0])
	for i in range(1, samples.size()):
		var reach: bool = i == samples.size() - 1
		if not reach and (samples[i + 1] as Vector2).distance_to(samples[last]) > STEP:
			_emit(out, samples[i])
			last = i
		elif reach:
			_emit(out, samples[i])
	return out


func _emit(out: PackedVector3Array, q: Vector2) -> void:
	out.append(Vector3(q.x, _ground(q.x, q.y), q.y))

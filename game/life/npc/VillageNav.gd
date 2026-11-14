extends RefCounted
# game/life/VillageNav.gd — the village's walkable road network for the NPCs
# (village life: NPC daily schedules). A waypoint graph over the drawn roads
# and paths, routed with AStar3D; pure data + maths, so the headless tests can
# build and route it without a scene. NpcLife optionally checks every edge
# against the scene's colliders (validate()) and drops the blocked ones.
#
# The centrelines are read off top-down orthographic renders of the village
# with a 10 m grid (tools/ProbeVillageMap.gd), plus the car routes and the
# race loop (Races.LOOP): the town's road grid (x -102 / -76 / -49.5,
# z -42.5 / -8.5 / 24 / 57), the top road past the shops (z ~ 23.7), the east
# road down to the bottom road (z ~ 56.8), the dirt road north along the
# canal (x ~ 0), the school road and the footpaths (school gate, the path west
# of the village houses, the field path east over the bridge).
#
# Every road has a half-width `w`: pedestrians keep to the right-hand edge of
# the way they walk (Vietnam keeps right), cyclists ride right of the centre.
# Places (house doors, shop fronts, the school gate and yard, field entries)
# are extra nodes joined to a road node.

# [name, half-width, [[x, z], ...]] — consecutive points are joined.
const ROADS := [
	["grid_x102", 3.5, [[-102.25, -40.25], [-102.25, -32.0], [-102.25, -16.0], [-102.25, -8.5], [-102.25, 0.0], [-102.25, 16.0], [-102.25, 23.9], [-102.25, 32.0], [-102.25, 48.0], [-102.25, 56.2]]],
	["grid_x76", 3.2, [[-76.0, -40.25], [-76.0, -32.0], [-76.0, -16.0], [-76.0, -8.5], [-76.0, 0.0], [-76.0, 16.0], [-76.0, 23.9], [-76.0, 32.0], [-76.0, 48.0], [-76.0, 56.2]]],
	["grid_x50", 3.5, [[-50.25, -40.25], [-50.25, -32.0], [-50.25, -16.0], [-50.25, -8.5], [-50.25, 0.0], [-50.25, 16.0], [-50.25, 23.9], [-50.25, 32.0], [-50.25, 40.0], [-50.25, 48.0], [-50.25, 56.3]]],
	["grid_z40", 3.5, [[-102.25, -40.25], [-89.0, -40.25], [-76.0, -40.25], [-63.0, -40.25], [-50.25, -40.25]]],
	["grid_z8", 3.2, [[-102.25, -8.5], [-89.0, -8.5], [-76.0, -8.5], [-63.0, -8.5], [-50.25, -8.5]]],
	["grid_z24", 3.2, [[-102.25, 23.9], [-89.0, 23.9], [-76.0, 23.9], [-63.0, 23.9], [-50.25, 23.9]]],
	["grid_z56", 3.5, [[-102.25, 56.2], [-89.0, 56.2], [-76.0, 56.2], [-63.0, 56.2], [-50.25, 56.3]]],
	["top_road", 3.0, [[-50.25, 23.9], [-44.0, 23.9], [-38.5, 23.9], [-32.0, 23.9], [-24.5, 23.9], [-18.0, 23.9], [-10.5, 23.9], [-6.0, 23.9], [-0.3, 23.9]]],
	["east_road", 3.0, [[-0.3, 23.9], [-0.4, 30.0], [-0.5, 40.0], [-0.5, 48.0], [-0.5, 50.7], [-2.3, 54.9], [-6.5, 56.7], [-14.0, 56.6], [-26.0, 56.5], [-36.0, 56.4], [-44.25, 56.3], [-50.25, 56.3]]],
	["dirt_north", 2.6, [[-0.3, 23.9], [-0.2, 16.0], [-0.2, 10.0], [-0.2, 0.0], [-0.2, -1.9], [-0.2, -9.0], [-0.2, -16.0], [-0.2, -23.0], [-0.2, -30.0], [-0.2, -35.0], [-0.2, -40.0], [-0.5, -43.0]]],
	["school_road", 2.8, [[-50.25, -40.25], [-44.0, -42.0], [-38.0, -44.6], [-32.0, -46.8], [-25.0, -49.4], [-20.4, -51.5]]],
	["school_path", 1.1, [[-20.4, -51.5], [-12.0, -47.6], [-4.0, -45.0], [-0.5, -43.0]]],
	# (the drawn path runs under the house at (-25, -25): round its south side)
	["west_path", 1.1, [[-50.25, -32.0], [-47.0, -29.5], [-38.0, -26.0], [-31.5, -24.2], [-29.8, -21.4], [-25.0, -21.3], [-20.5, -21.8], [-15.0, -22.7], [-6.0, -23.3], [-0.2, -23.0]]],
	["field_path", 1.1, [[-0.2, -23.0], [5.0, -23.1], [10.5, -23.0], [18.0, -22.8], [25.0, -22.5], [35.0, -22.2], [44.0, -22.0], [55.0, -18.0], [62.0, -10.0], [70.0, 1.0], [76.0, 13.0], [81.0, 25.6]]],
	["bridge_south", 1.1, [[-0.2, -1.9], [4.0, -1.9], [7.0, -1.9], [10.5, -1.9], [14.0, -3.0]]],
	# lanes to the houses between Nhà em and the dirt road
	["lane_hedge", 0.9, [[-0.2, -9.0], [-5.6, -9.2], [-5.6, 0.0], [-5.6, 8.0]]],
	["lane_shops", 0.9, [[-18.0, 23.9], [-18.2, 17.0], [-19.0, 14.0]]],
	["school_gate", 1.6, [[-20.4, -51.5], [-20.3, -54.5], [-20.3, -57.5]]],
]

# House doors: [key, door x, door z, road x, road z]. The door point is just
# outside the facade; it joins the road node nearest (road x, road z).
static func houses() -> Array:
	var out: Array = []
	# the town grid: 6 rows of 4 houses, each facing its nearer vertical road
	var cols := [[-95.0, -97.8, -102.25], [-83.0, -79.6, -76.0], [-69.0, -71.8, -76.0], [-57.0, -53.75, -50.25]]
	for c in cols:
		for hz in [-32.0, -16.0, 0.0, 16.0, 32.0, 48.0]:
			var door_x: float = c[1]
			if hz in [-16.0, 16.0, 48.0] and (c[0] == -95.0 or c[0] == -69.0):
				door_x -= 0.95 # the bigger houses (both face west): just off the facade
			out.append(["H%d_%d" % [int(-c[0]), int(hz + 100.0)], door_x, hz, c[2], hz])
	# the south block, facing the top road
	for hx in [-36.0, -23.0, -10.0]:
		out.append(["S%d" % int(-hx), hx, 31.3, hx, 23.9])
	# the houses east of Nhà em, between the grid and the dirt road
	out.append(["V10_35", -6.6, -35.0, -0.2, -35.0])
	out.append(["V12_16", -8.7, -16.0, -0.2, -16.0])
	out.append(["V40_14", -40.0, -10.5, -50.25, -8.5])
	out.append(["V27_7", -23.9, -7.0, -5.6, -9.2])
	out.append(["V10_4", -7.0, 8.3, -5.6, 8.0])
	out.append(["V25_45", -25.0, -47.2, -25.0, -49.4])
	out.append(["V25_25", -25.0, -22.0, -25.0, -21.3])
	out.append(["V39_35", -39.0, -32.6, -38.0, -26.0])
	out.append(["V23_12", -20.2, 12.0, -19.0, 14.0])
	return out


# The roads the motor traffic uses (Vehicles.ROUTES' measured centrelines):
# [half-width of the lanes' swept corridor, [[x, z], ...]]. Nobody stands
# about inside these (a villager chatting in the bus's lane would hold up the
# whole town route); walkers pass along the very edge.
const CAR_ROADS := [
	[3.45, [[-102.25, -40.25], [-50.25, -40.25], [-50.25, 56.2], [-102.25, 56.2], [-102.25, -40.25]]],
	[3.0, [[-50.25, 23.9], [-0.4, 23.9], [-0.5, 56.7], [-50.25, 56.3]]],
	[3.0, [[-0.2, 23.9], [-0.2, -40.0]]],
]


# `p` moved out of the motor traffic's corridors, to their edge.
static func off_traffic(p: Vector2) -> Vector2:
	var q := p
	for road in CAR_ROADS:
		var half: float = road[0]
		var pts: Array = road[1]
		for i in range(1, pts.size()):
			var a := Vector2(pts[i - 1][0], pts[i - 1][1])
			var b := Vector2(pts[i][0], pts[i][1])
			var c := Geometry2D.get_closest_point_to_segment(q, a, b)
			var d := q.distance_to(c)
			if d < half:
				var away := (q - c).normalized() if d > 0.01 else right_of((b - a).normalized())
				q = c + away * (half + 0.05)
	return q


static func in_traffic(p: Vector2) -> bool:
	return off_traffic(p).distance_to(p) > 0.01


# Shop i: the clerk's counter post and the customers' strip on the road side.
const SHOP_X := [-38.5, -24.5, -10.5]
const SHOP_FRONT_Z := 21.9
const SHOP_STAND_Z := [20.1, 20.7] # customers at the counter, clear of the road

# Field work areas: [key, Rect2(x, z, w, h), entry node x, z].
const FIELDS := [
	["field:0", Rect2(13.0, -19.0, 22.0, 12.0), 18.0, -22.8],
	["field:1", Rect2(14.0, -42.0, 26.0, 13.0), 25.0, -22.5],
	["field:2", Rect2(53.0, -9.0, 16.0, 14.0), 62.0, -10.0],
	["field:3", Rect2(16.0, 2.0, 22.0, 16.0), 14.0, -3.0],
	["field:4", Rect2(72.0, -30.0, 18.0, 12.0), 55.0, -18.0],
]

# The school: gate (outside, inside) and the yard rect pupils play in.
const SCHOOL_GATE_OUT := Vector2(-20.4, -51.5)
const SCHOOL_GATE_IN := Vector2(-20.3, -57.5)
const SCHOOL_YARD := Rect2(-31.0, -80.0, 21.0, 20.0)
# Classroom doors (lớp) off the yard's verandahs, from scene gameplay.classrooms.
# (lớp 3A is SchoolDay's own class: its pupils sit at their desks.)
const CLASS_DOORS := {
	"1C": Vector2(-36.0, -62.25), "2C": Vector2(-4.0, -62.25),
	"4A": Vector2(-36.75, -65.0), "5B": Vector2(-3.25, -65.0),
	"3B": Vector2(-36.75, -77.0), "5A": Vector2(-3.25, -77.0),
	"4B": Vector2(-3.25, -89.0),
}

var astar := AStar3D.new()
var pos := {} # id -> Vector2
var half_w := {} # id -> road half-width (0 for places)
var places := {} # key -> id
var place_area := {} # key -> Rect2 (fields, the school yard)
var blocked_edges: Array = [] # [[a, b], ...] dropped by validate()
var lane_caps := {} # Vector2i(a, b) -> the widest clear offset right of a -> b (validate()); < 0: walk on the left
var bike_caps := {} # the same for cyclists where it differs (the shop row)
var _next := 0


# The shop row (top road, x -48..-2): the shops open straight onto the road,
# so its north edge is their shopfronts. Walkers going west keep to the south
# verge like the eastbound ones (not through the shops); cyclists ride a
# little further out than elsewhere.
const SHOP_ROW := Rect2(-48.5, 23.0, 46.5, 1.8)

func _shop_row_rules() -> void:
	for e in edges():
		var a: Vector2 = pos[e[0]]
		var b: Vector2 = pos[e[1]]
		if not (SHOP_ROW.has_point(a) and SHOP_ROW.has_point(b)):
			continue
		var west: Array = [e[0], e[1]] if b.x < a.x else [e[1], e[0]]
		var w := minf(float(half_w[e[0]]), float(half_w[e[1]]))
		lane_caps[Vector2i(west[0], west[1])] = -(w - PED_GAP)
		bike_caps[Vector2i(west[0], west[1])] = 1.3


func build() -> void:
	for road in ROADS:
		var w: float = road[1]
		var prev := -1
		for p in road[2]:
			var id := _node(Vector2(p[0], p[1]), w)
			if prev >= 0 and prev != id:
				astar.connect_points(prev, id)
			prev = id
	for h in houses():
		var road_id := nearest_node(Vector2(h[3], h[4]), true)
		var door := _place(str(h[0]), Vector2(h[1], h[2]))
		astar.connect_points(door, road_id)
	for i in SHOP_X.size():
		var x: float = SHOP_X[i]
		var front := _place("market:%d" % i, Vector2(x, SHOP_FRONT_Z))
		astar.connect_points(front, nearest_node(Vector2(x, 23.9), true))
	for f in FIELDS:
		var id := _place(str(f[0]), (f[1] as Rect2).get_center())
		place_area[str(f[0])] = f[1]
		astar.connect_points(id, nearest_node(Vector2(f[2], f[3]), true))
	places["school_gate"] = nearest_node(SCHOOL_GATE_OUT, true)
	var inside := nearest_node(SCHOOL_GATE_IN, true)
	places["school_gate_in"] = inside
	var yard := _place("school_yard", SCHOOL_YARD.get_center())
	place_area["school_yard"] = SCHOOL_YARD
	astar.connect_points(yard, inside)
	for room in CLASS_DOORS:
		var d := _place("class:" + str(room), CLASS_DOORS[room])
		# by way of a spot out on the yard level with the door: a straight
		# line from the door to the yard's middle cuts across the stone
		# benches that stand along both verandahs
		var door: Vector2 = CLASS_DOORS[room]
		var wp := _place("class_wp:" + str(room), Vector2(-12.0 if door.x > -20.0 else -28.0, door.y))
		astar.connect_points(d, wp)
		astar.connect_points(wp, yard)
	_shop_row_rules()


# A node at p (reusing one within 0.6 m: roads meet at shared points).
func _node(p: Vector2, w: float) -> int:
	for id in pos:
		if (pos[id] as Vector2).distance_to(p) < 0.6 and float(half_w[id]) > 0.0:
			half_w[id] = maxf(float(half_w[id]), w)
			return id
	var id := _next
	_next += 1
	astar.add_point(id, Vector3(p.x, 0.0, p.y))
	pos[id] = p
	half_w[id] = w
	return id


func _place(key: String, p: Vector2) -> int:
	var id := _next
	_next += 1
	astar.add_point(id, Vector3(p.x, 0.0, p.y))
	pos[id] = p
	half_w[id] = 0.0
	places[key] = id
	return id


func has_place(key: String) -> bool:
	return places.has(key)


func place_pos(key: String) -> Vector2:
	return pos[places[key]] if places.has(key) else Vector2.ZERO


func house_keys() -> Array:
	var out: Array = []
	for h in houses():
		out.append(str(h[0]))
	return out


# The nearest node to p (roads only when `road`), skipping disabled ones.
func nearest_node(p: Vector2, road := false) -> int:
	var best := -1
	var best_d := INF
	for id in pos:
		if road and float(half_w[id]) <= 0.0:
			continue
		if astar.is_point_disabled(id):
			continue
		var d := (pos[id] as Vector2).distance_squared_to(p)
		if d < best_d:
			best_d = d
			best = id
	return best


# Node ids from the node nearest `from` to node `to_id`.
func route_ids(from: Vector2, to_id: int) -> PackedInt64Array:
	var start := nearest_node(from, true)
	if start < 0 or to_id < 0:
		return PackedInt64Array()
	var ids := astar.get_id_path(start, to_id)
	# already past the first node (between it and the second): skip it
	if ids.size() >= 2:
		var a: Vector2 = pos[ids[0]]
		var b: Vector2 = pos[ids[1]]
		if from.distance_to(b) < a.distance_to(b):
			ids = ids.slice(1)
	return ids


# The walking line from `from` to `to_id`: each road point pushed to the
# right of the way walked, `edge_gap` metres in from the road's edge (places
# stay on their point). `end` (optional) is appended as the final point (a
# spot inside a field, a stand in the market).
const PED_GAP := 0.1 # pedestrians: on the very edge of the road (clear of the traffic's lanes)
const BIKE_GAP := 0.95 # cyclists: a little further in

func route(from: Vector2, to_id: int, edge_gap: float, end := Vector2.INF) -> PackedVector2Array:
	return line_through(from, route_ids(from, to_id), edge_gap, end)


# The offset line from `from` through the node ids to `end` (INF: none).
# A road point's lane is its half-width less `edge_gap`, capped by what
# validate() found clear beside the road there (a tree or lamp post on the
# verge pulls the walkers in toward the middle).
func line_through(from: Vector2, ids: PackedInt64Array, edge_gap: float, end := Vector2.INF) -> PackedVector2Array:
	var pts: Array = [from]
	var lanes: Array = [0.0]
	for k in ids.size():
		var id: int = ids[k]
		pts.append(pos[id])
		var w := float(half_w[id])
		var lane := maxf(w - edge_gap, minf(0.25, w)) if w > 0.0 else 0.0
		var caps: Dictionary = bike_caps if edge_gap >= BIKE_GAP else lane_caps
		if lane > 0.0: # (a negative cap: the left-hand verge)
			if k > 0:
				lane = minf(lane, float(caps.get(Vector2i(ids[k - 1], id), lane_caps.get(Vector2i(ids[k - 1], id), INF))))
			if k + 1 < ids.size():
				lane = minf(lane, float(caps.get(Vector2i(id, ids[k + 1]), lane_caps.get(Vector2i(id, ids[k + 1]), INF))))
		lanes.append(lane)
	if end != Vector2.INF:
		pts.append(end)
		lanes.append(0.0)
	return offset_line(pts, lanes)


# Pushes each point of a polyline right of travel by its lane (mitred at the
# corners, the start and end of the line kept where they are).
static func offset_line(pts: Array, lanes: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	for i in n:
		var p: Vector2 = pts[i]
		var lane: float = lanes[i]
		if lane == 0.0 or n < 2 or i == 0 or i == n - 1:
			out.append(p)
			continue
		var d_in := ((pts[i] as Vector2) - (pts[i - 1] as Vector2)).normalized()
		var d_out := ((pts[i + 1] as Vector2) - (pts[i] as Vector2)).normalized()
		if d_in == Vector2.ZERO:
			d_in = d_out
		if d_out == Vector2.ZERO:
			d_out = d_in
		var r_in := right_of(d_in)
		var r := (r_in + right_of(d_out)).normalized()
		if r == Vector2.ZERO: # a U-turn: step out sideways
			r = r_in
		var k := 1.0 / maxf(0.5, r.dot(r_in))
		out.append(p + r * lane * k)
	return _drop_spikes(out)


# The right-hand side of a heading (x, z): +x -> +z, +z -> -x.
static func right_of(d: Vector2) -> Vector2:
	return Vector2(-d.y, d.x)


# Removes points that double back on a very short hop (mitre spikes at the
# first/last road node next to a place point).
static func _drop_spikes(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		if out.size() > 0 and out[out.size() - 1].distance_to(p) < 0.25:
			continue
		out.append(p)
	return out


static func length_of(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i - 1].distance_to(pts[i])
	return total


# The point `s` metres along a polyline (clamped).
static func point_along(pts: PackedVector2Array, s: float) -> Vector2:
	if pts.is_empty():
		return Vector2.ZERO
	var left := s
	for i in range(1, pts.size()):
		var seg := pts[i - 1].distance_to(pts[i])
		if left <= seg and seg > 0.0:
			return pts[i - 1].lerp(pts[i], left / seg)
		left -= seg
	return pts[pts.size() - 1]


# The flat distance from p to the nearest road segment (tests: routes stay on
# the roads). Only road-to-road edges count.
func dist_to_road(p: Vector2) -> float:
	var best := INF
	for a in pos:
		if float(half_w[a]) <= 0.0:
			continue
		for b in astar.get_point_connections(a):
			if float(half_w[b]) <= 0.0:
				continue
			best = minf(best, Geometry2D.get_closest_point_to_segment(p, pos[a], pos[b]).distance_to(p))
	return best


func edges() -> Array:
	var out: Array = []
	for a in pos:
		for b in astar.get_point_connections(a):
			if a < b:
				out.append([a, b])
	return out


# Drops every edge a solid collider crosses (rays at knee and chest height
# along the centreline and both edges of the way). `ground` is a Callable
# (x, z) -> ground y. Returns the dropped [a, b] pairs.
const STEP_EDGES := [[Vector2(-0.2, -23.0), Vector2(5.0, -23.1)], [Vector2(4.0, -1.9), Vector2(7.0, -1.9)]]

func validate(space: PhysicsDirectSpaceState3D, mask: int, ground: Callable, exclude: Array[RID] = []) -> Array:
	blocked_edges.clear()
	for e in edges():
		var a: Vector2 = pos[e[0]]
		var b: Vector2 = pos[e[1]]
		# onto a bridge: its deck's edge is a low step the walkers go up
		var step := false
		for se in STEP_EDGES:
			if (a.distance_to(se[0]) < 0.1 and b.distance_to(se[1]) < 0.1) or (a.distance_to(se[1]) < 0.1 and b.distance_to(se[0]) < 0.1):
				step = true
		if step:
			continue
		if _edge_blocked(space, mask, ground, a, b, exclude):
			astar.disconnect_points(e[0], e[1])
			blocked_edges.append(e)
			continue
		# the lanes each side: as far out as the verge is clear
		var w := minf(float(half_w[e[0]]), float(half_w[e[1]]))
		if w <= 0.0:
			continue
		for dirn in [[e[0], e[1]], [e[1], e[0]]]:
			var pa: Vector2 = pos[dirn[0]]
			var pb: Vector2 = pos[dirn[1]]
			var r := right_of((pb - pa).normalized())
			var want := w - PED_GAP
			var cap := 0.0
			for f in [1.0, 0.8, 0.6, 0.4, 0.2]:
				var off: Vector2 = r * want * f
				# shortened at the ends: the mitred corners are the next edge's business
				var d := (pb - pa).normalized() * minf(1.5, pa.distance_to(pb) * 0.25)
				if edge_hit(space, mask, ground, pa + off + d, pb + off - d, exclude).is_empty():
					cap = want * f
					break
			var key := Vector2i(dirn[0], dirn[1])
			lane_caps[key] = minf(cap, float(lane_caps.get(key, INF))) # (keeps the shop row's rule)
	return blocked_edges


static func _edge_blocked(space: PhysicsDirectSpaceState3D, mask: int, ground: Callable, a: Vector2, b: Vector2, exclude: Array[RID]) -> bool:
	return not edge_hit(space, mask, ground, a, b, exclude).is_empty()


# The first wall hit along an edge (centre and both sides, knee and chest
# height), {} if clear.
static func edge_hit(space: PhysicsDirectSpaceState3D, mask: int, ground: Callable, a: Vector2, b: Vector2, exclude: Array[RID]) -> Dictionary:
	var d := b - a
	if d.length() < 0.05:
		return {}
	var side := right_of(d.normalized()) * 0.25
	for off in [Vector2.ZERO, side, -side]:
		for h in [0.45, 1.2]:
			var pa: Vector2 = a + off
			var pb: Vector2 = b + off
			var from := Vector3(pa.x, float(ground.call(pa.x, pa.y)) + h, pa.y)
			var to := Vector3(pb.x, float(ground.call(pb.x, pb.y)) + h, pb.y)
			var q := PhysicsRayQueryParameters3D.create(from, to, mask)
			q.exclude = exclude
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and (hit.normal as Vector3).y < 0.6:
				return hit
	return {}


# Every place reachable from every other (tests / VerifyGame): the keys that
# cannot be reached from `from_key`.
func unreachable_from(from_key: String) -> Array:
	var out: Array = []
	var start: int = places.get(from_key, -1)
	for key in places:
		var id: int = places[key]
		if id == start:
			continue
		if astar.get_id_path(start, id).is_empty():
			out.append(key)
	return out

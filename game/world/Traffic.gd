extends RefCounted
# One registry of every moving vehicle in the world (traffic pass,
# 2026-09-29), so the separate traffic systems stop driving through each
# other: the village fleet (game/life/Vehicles.gd), the route buses, motos
# and cars (game/world/Transit.gd), the city's traffic (CityLife.gd) and
# the trains' level crossings (Railway.gd) all put their vehicles here each
# tick and ask it what stands in their lane.
#
#   put(id, sys, pos2, yaw, half_w, half_len)   a vehicle's footprint now
#   drop(id)                                    gone (hidden, recycled)
#   gap(id, lane_pts, front, half_w)            metres of lane free ahead,
#       lane_pts being the vehicle's own lane ahead from its centre, every
#       VehicleRules.GAP_STEP m (VehicleRules.gap_pts semantics)
#   overlaps(id, centre, yaw, half_w, half_len) would this pose touch anyone
#       (a hard rule: no exception, not even for the one let through)
#
# Two vehicles waiting on each other (a junction, a tight bend) would stall
# for good: the lower id is let through (it ignores the one waiting for it).

const VehicleRules = preload("res://game/life/vehicles/VehicleRules.gd")
const SIDE_MARGIN := 0.3

var entries := {} # id -> {sys, pos2, yaw, half_w, half_len}
# Junction boxes (junction pass, 2026-09-29): where lanes cross or turn
# across each other (the village loops' corners, where the route roads
# join them) one vehicle at a time may be inside, whatever system drives it.
# gap() makes every other one stop at the box's edge; the holder takes the
# box when it is ACQUIRE m from it and frees it once it has driven out
# (put()). Without it two turning vehicles cut into each other's path, both
# stopped, and the queues behind them locked the whole loop.
var zones: Array = [] # {c: Vector2, r: float, holder: int, entered: bool, t: float, skip: {id: until}}
const ACQUIRE := 8.0
# Gridlock breaker: vehicles waiting on each other in a ring (A for B, B for
# C, C for A: queues from two directions meeting on a narrow two-way lane,
# each head waiting on the other's tail) would stand there for good. Once
# everyone in such a ring has stood still for LOCK_AFTER s, the one that has
# waited longest gets PRIORITY_FOR s of right of way: gap() and overlaps()
# let it through (it squeezes past), the others keep waiting for it.
const LOCK_AFTER := 10.0
const PRIORITY_FOR := 6.0
const RAIL_IDS := 4000 # trains and crossing gates: waiting for them is never a lock
var still := {} # id -> [pos2, since]
var priority := {} # id -> until (s)
var _resolve_at := 0.0
var grants := 0 # how many gridlocks were broken (tests, probes)
const HOLD_IDLE := 8.0 # s a holder may sit outside its box before it lets it go
var waiting_on := {} # id -> id of what blocked it last tick (or absent)


func add_zone(c: Vector2, r: float) -> void:
	for z: Dictionary in zones:
		if (z.c as Vector2).distance_to(c) < 5.0:
			z.r = maxf(float(z.r), r)
			return
	zones.append({"c": c, "r": r, "holder": -1, "entered": false, "t": 0.0, "skip": {}})


func put(id: int, sys: String, pos2: Vector2, yaw: float, half_w: float, half_len: float) -> void:
	for z: Dictionary in zones:
		if int(z.holder) != id:
			continue
		var inside := pos2.distance_to(z.c) < float(z.r) + half_len * 0.5
		if inside:
			z.entered = true
		elif bool(z.entered) or _now() - float(z.t) > HOLD_IDLE or still_for(id) > 3.0:
			# (a holder that stopped short of its box for something else lets
			# the others have it meanwhile)
			if not bool(z.entered):
				(z.skip as Dictionary)[id] = _now() + 3.0 # let the next one have it
			z.holder = -1
			z.entered = false
	var st = still.get(id)
	if st == null or (st[0] as Vector2).distance_to(pos2) > 0.3:
		still[id] = [pos2, _now()]
	var e = entries.get(id)
	if e == null:
		entries[id] = {"sys": sys, "pos2": pos2, "yaw": yaw, "half_w": half_w, "half_len": half_len}
		return
	e.pos2 = pos2
	e.yaw = yaw
	e.half_w = half_w
	e.half_len = half_len


func drop(id: int) -> void:
	for z: Dictionary in zones:
		if int(z.holder) == id:
			z.holder = -1
			z.entered = false
	entries.erase(id)
	waiting_on.erase(id)
	still.erase(id)
	priority.erase(id)


# Circles along a footprint (radius half_w, overlapping), as Vector3(x, z, r).
static func circles(e: Dictionary) -> Array:
	var out: Array = []
	var fwd := Vector2(sin(float(e.yaw)), cos(float(e.yaw)))
	var r: float = e.half_w
	var hl: float = e.half_len
	var along := -hl + r
	while along < hl - r * 0.5:
		var q: Vector2 = (e.pos2 as Vector2) + fwd * along
		out.append(Vector3(q.x, q.y, r))
		along += r * 1.2
	var q2: Vector2 = (e.pos2 as Vector2) + fwd * (hl - r)
	out.append(Vector3(q2.x, q2.y, r))
	return out


func gap(id: int, lane_pts: PackedVector2Array, front: float, half_w: float, sys_filter := "", own_free := INF) -> float:
	if lane_pts.is_empty():
		return INF
	_resolve()
	if has_priority(id):
		waiting_on.erase(id)
		return INF
	var me = entries.get(id)
	var here: Vector2 = lane_pts[0]
	var reach := float(lane_pts.size()) * VehicleRules.GAP_STEP + 2.0
	var my_fwd := Vector2.ZERO
	if lane_pts.size() > 1:
		my_fwd = (lane_pts[mini(4, lane_pts.size() - 1)] - here).normalized()
	var best := INF
	var who := -1
	for oid in entries:
		if oid == id:
			continue
		var o: Dictionary = entries[oid]
		if sys_filter != "" and o.sys == sys_filter:
			continue # the caller checks its own system its own way
		if ((o.pos2 as Vector2) - here).length() > reach + float(o.half_len):
			continue
		if my_fwd != Vector2.ZERO and ((o.pos2 as Vector2) - here).dot(my_fwd) < 0.0:
			continue # behind me (a tailgater touching my back): not in my way
		if int(waiting_on.get(oid, -1)) == id and id < int(oid):
			continue # it waits for me and I have the lower id: I go
		var ofwd := Vector2(sin(float(o.yaw)), cos(float(o.yaw)))
		var head_on := my_fwd != Vector2.ZERO and ofwd.dot(my_fwd) < -0.5
		var g := VehicleRules.gap_pts(lane_pts, front, half_w, circles(o), -0.1 if head_on else SIDE_MARGIN)
		if g < best:
			best = g
			who = oid
	var zg := _zone_gap(id, lane_pts, front, minf(best, own_free))
	if zg < best:
		best = zg
		who = int(_zone_who)
	if who >= 0:
		waiting_on[id] = who
	else:
		waiting_on.erase(id)
	return best


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


var _zone_who := -1

# Metres to the edge of the first junction box ahead that someone else holds
# (INF if none); takes a free box once it is near.
func _zone_gap(id: int, lane_pts: PackedVector2Array, front: float, free: float) -> float:
	var best := INF
	var now := _now()
	for z: Dictionary in zones:
		var c: Vector2 = z.c
		var r: float = z.r
		if lane_pts[0].distance_to(c) > r + float(lane_pts.size()) * VehicleRules.GAP_STEP + 1.0:
			continue
		var k_in := -1
		for k in lane_pts.size():
			if lane_pts[k].distance_squared_to(c) < r * r:
				k_in = k
				break
		if k_in <= 0 or int(z.holder) == id:
			continue # not on my way, already in it, or mine
		var dist := float(k_in) * VehicleRules.GAP_STEP - front
		var holder := int(z.holder)
		if holder < 0 or not entries.has(holder):
			# only the first in line takes it (one queued behind another
			# vehicle would hold the box that one needs)
			if dist < ACQUIRE and free > dist and now > float((z.skip as Dictionary).get(id, 0.0)):
				z.holder = id
				z.entered = false
				z.t = now
			continue
		if dist < best:
			best = maxf(dist, 0.0)
			_zone_who = holder
	return best


func overlaps(id: int, centre: Vector2, yaw: float, half_w: float, half_len: float, sys_filter := "") -> bool:
	if has_priority(id):
		return false
	var me = entries.get(id)
	for oid in entries:
		if oid == id:
			continue
		var o: Dictionary = entries[oid]
		if sys_filter != "" and o.sys == sys_filter:
			continue
		if ((o.pos2 as Vector2) - centre).length_squared() > 400.0:
			continue
		if VehicleRules.footprints_overlap(centre, yaw, half_w, half_len, o.pos2, o.yaw, o.half_w, o.half_len):
			if me != null and int(oid) < RAIL_IDS and ((o.pos2 as Vector2) - (me.pos2 as Vector2)).dot(Vector2(sin(yaw), cos(yaw))) < 0.0 					and centre.distance_to(o.pos2) >= (me.pos2 as Vector2).distance_to(o.pos2):
				continue # it is behind me and I am pulling away from it
			if int(oid) < RAIL_IDS and ((o.pos2 as Vector2) - centre).dot(Vector2(sin(yaw), cos(yaw))) >= 0.0:
				waiting_on[id] = oid # held by it (the gridlock breaker follows this too)
			return true
	return false


func has_priority(id: int) -> bool:
	return priority.has(id) and _now() < float(priority[id])


func still_for(id: int) -> float:
	var st = still.get(id)
	return _now() - float(st[1]) if st != null else 0.0


# Finds rings of waiting vehicles that have all stood still LOCK_AFTER s and
# lets the longest waiter of each through (see LOCK_AFTER).
func _resolve() -> void:
	var now := _now()
	if now < _resolve_at:
		return
	_resolve_at = now + 0.5
	for id in waiting_on.keys():
		if has_priority(id) or still_for(id) < LOCK_AFTER:
			continue
		var chain: Array = [id]
		var cur: int = id
		var ring: Array = []
		for k in 24:
			var nxt := int(waiting_on.get(cur, -1))
			if nxt < 0 or nxt >= RAIL_IDS or not entries.has(nxt):
				break
			var at := chain.find(nxt)
			if at >= 0:
				ring = chain.slice(at)
				break
			chain.append(nxt)
			cur = nxt
		if ring.size() < 2:
			continue
		var pick := -1
		var longest := -1.0
		var all_still := true
		for m: int in ring:
			var t := still_for(m)
			if t < LOCK_AFTER or has_priority(m):
				all_still = false
				break
			if t > longest:
				longest = t
				pick = m
		if all_still and pick >= 0:
			priority[pick] = now + PRIORITY_FOR
			grants += 1
			waiting_on.erase(pick)

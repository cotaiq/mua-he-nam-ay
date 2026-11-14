extends Node
class_name Transit
# game/world/Transit.gd — the roads and buses between the village and the
# rest of the world.
#
# tools/gen_transit.py bakes assets/world/transit.json (v2): the paved roads
# from the village lanes out through the three passes, their junctions with
# the village lanes, and the bus routes. Every route is a closed circuit
# driven one way round (traffic pass, 2026-09-29): out of the village the
# way the bus arrived, on round the village loops, out through a pass, round
# a turnaround circle at the far end (or round a block in the city), and
# back — nobody turns round on the spot, so nothing piles up at the station.
# This node:
#   - paves the roads (asphalt, dashed centre, edge lines, gravel shoulders)
#     and their junctions with the village lanes as one outline, the corners
#     rounded (Geometry2D union + closing), the edge lines following the
#     curbs, a give-way line at each mouth;
#   - builds the bus stops beside the road on the right-hand side, shelters
#     facing the road, shared where routes stop at the same place;
#   - runs buses, motorbikes and cars round the circuits. Near the player
#     they get bodies (CityLife._build), put their footprints in the shared
#     game.traffic registry (Traffic.gd) and brake for anything in their lane
#     (the village fleet, the city traffic, each other, level crossings);
#     buses pull in at every stop;
#   - lets the player take a bus or a xe ôm: E at a stop, pick a destination
#     and pay, the vehicle pulls in, ride (E to hurry), get off there.

const CityLifeScript = preload("res://game/world/CityLife.gd")
const CityMeshes = preload("res://game/world/CityMeshes.gd")
const TownMeshes = preload("res://game/world/TownMeshes.gd")
const VehicleRules = preload("res://game/life/vehicles/VehicleRules.gd")
const SIGN_FONT = preload("res://ui/fonts/Baloo2.ttf")

const DATA := "res://assets/world/transit.json"
const VIS_R := 300.0 # vehicles get bodies inside this range of the player
const LANE := {"bus": 1.7, "car": 1.6, "moto": 2.3}
const HALF := {"bus": Vector2(1.25, 5.6), "car": Vector2(0.92, 2.25), "moto": Vector2(0.42, 0.95)} # half width, half length
const CRUISE := {"bus": 12.0, "moto": 10.5, "car": 13.0}
const DWELL := 12.0 # s a bus stands at a stop
const CURB_IN := 0.9 # m a bus pulls over towards the curb at a stop
const STOP_R := 6.0 # m from a stop's sign to use it
const ROAD_LIFT := 0.1
const PAVE_STEP := 2.0
const CHUNK := 60.0 # m of road per mesh (culling)
const JR := 12.0 # m of each road that belongs to its junction (the rest is a strip)
const JEXT := 6.0 # extra road length taken into the union so the fillets have room
const FILLET := 4.5 # corner radius where a road meets a village lane
const SHOULDER := 0.9 # gravel shoulder beside the asphalt
const VILLAGE_HALF := {"town": 3.5, "east": 3.0}
const TRAFFIC_ID := 2000
# Xe ôm (vehicles pass, 2026-09-28): a motorbike taxi on the same roads,
# dearer than the bus but it comes at once and rides faster; the player sits
# on the back, visible, in the Driving pose.
const XE_OM_EXTRA := 15 # xu on top of the bus fare
const XE_OM_BOOST := 1.35 # times the moto's cruise while carrying the player
const PILLION := Vector3(0.0, 0.62, -0.42) # player's seat behind the rider (moto local)

var game
var ok := false
var data: Dictionary = {}
var routes: Array = [] # {id, name, fare, color, pts, cum (closed), length, stops: [{name, s}]}
var stops: Array = [] # {name, pos: Vector3, yaw, side: Vector2, routes: [[route index, s]]}
var agents: Array = []
var bridges: Array = [] # {a, b: Vector2, half_w, y}
var junctions: Array = [] # {at: Vector2, polys: Array[PackedVector2Array], grown: Array, r}
var _rng := RandomNumberGenerator.new()

# the player's trip: "" | "pick" | "wait" | "ride"
var trip := ""
var trip_route := -1
var trip_from := -1 # stop index
var trip_to := -1 # stop index
var trip_from_s := 0.0
var trip_to_s := 0.0
var trip_bus: Dictionary = {}
var xe_om := false # the panel's choice: bus or xe ôm
var _saved_layers := Vector2i.ZERO
var panel: Control = null
var _pick_opts: Array = []


func setup(g) -> Transit:
	game = g
	name = "Transit"
	_rng.seed = 90210
	var f := FileAccess.open(DATA, FileAccess.READ)
	if f == null:
		push_warning("Transit: no " + DATA + " (run tools/gen_transit.py)")
		return self
	var parsed = JSON.parse_string(f.get_as_text())
	if not parsed is Dictionary or int(parsed.get("version", 1)) < 2:
		push_warning("Transit: " + DATA + " is not v2 (run tools/gen_transit.py)")
		return self
	data = parsed
	for b: Dictionary in data.get("bridges", []):
		var a := Vector2(float(b.a[0]), float(b.a[1]))
		var bb := Vector2(float(b.b[0]), float(b.b[1]))
		bridges.append({"a": a, "b": bb, "half_w": float(b.get("width", 7.0)) * 0.5, "y": -INF})
	for r: Dictionary in data.get("routes", []):
		var pts := PackedVector2Array()
		for q: Array in r.pts:
			pts.append(Vector2(float(q[0]), float(q[1])))
		var cum := PackedFloat32Array([0.0])
		for k in pts.size():
			cum.append(cum[k] + pts[k].distance_to(pts[(k + 1) % pts.size()]))
		routes.append({"id": String(r.id), "name": String(r.name), "fare": int(r.fare),
			"color": Color(float(r.color[0]), float(r.color[1]), float(r.color[2])),
			"pts": pts, "cum": cum, "length": cum[cum.size() - 1], "stops": r.get("stops", [])})
	ok = not routes.is_empty()
	_index_roads()
	return self


func _ready() -> void:
	if not ok:
		return
	_index_roads()
	_bridge_heights()
	_build_junctions()
	_pave()
	_clear_verges()
	_build_bridges()
	# the stops look for free ground with physics queries: the village's
	# colliders are only in the physics space from the next physics frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_build_stops()
	_spawn_agents()


# ------------------------------------------------------------ geometry helpers

# [centreline point, unit tangent] of route ri at arc length s (wraps round).
func _at(ri: int, s: float) -> Array:
	var r: Dictionary = routes[ri]
	var pts: PackedVector2Array = r.pts
	var cum: PackedFloat32Array = r.cum
	s = fposmod(s, float(r.length))
	var lo := 0
	var hi := cum.size() - 1
	while hi - lo > 1:
		var m := (lo + hi) / 2
		if cum[m] <= s:
			lo = m
		else:
			hi = m
	var a := pts[lo % pts.size()]
	var b := pts[hi % pts.size()]
	var seg: float = maxf(cum[hi] - cum[lo], 0.0001)
	return [a.lerp(b, clampf((s - cum[lo]) / seg, 0.0, 1.0)), (b - a) / seg]


# A point `lane` m to the right of route ri's centreline at s.
# The side direction comes from a chord LANE_CHORD m either way, not the
# segment under s: a segment's own normal flips at every polyline corner, so
# the lane point jumped sideways there and the vehicles twitched.
const LANE_CHORD := 2.5


func _lane_pt(ri: int, s: float, lane: float) -> Vector2:
	var c: Vector2 = _at(ri, s)[0]
	if lane == 0.0:
		return c
	var t := ((_at(ri, s + LANE_CHORD)[0] as Vector2) - (_at(ri, s - LANE_CHORD)[0] as Vector2)).normalized()
	return c + Vector2(-t.y, t.x) * lane


func _bridge_heights() -> void:
	for b: Dictionary in bridges:
		var a: Vector2 = b.a
		var bb: Vector2 = b.b
		b.y = maxf(game._ground_height(a.x, a.y), game._ground_height(bb.x, bb.y)) + 0.25


func _on_bridge(x: float, z: float) -> float:
	var p := Vector2(x, z)
	for b: Dictionary in bridges:
		var a: Vector2 = b.a
		var d: Vector2 = (b.b as Vector2) - a
		var t := clampf((p - a).dot(d) / maxf(d.length_squared(), 0.001), 0.0, 1.0)
		if (a + d * t).distance_to(p) <= float(b.half_w) and t > 0.0 and t < 1.0:
			return float(b.y)
	return -INF


# Where a wheel stands: the ground, or a bridge deck over the canal.
func surface_y(x: float, z: float) -> float:
	return maxf(game._ground_height(x, z), _on_bridge(x, z))


# Where a moving vehicle's wheels rest: the drawn asphalt sits ROAD_LIFT above
# the terrain under it, so on the road take drawn_y, else the ground/bridge.
func wheel_y(x: float, z: float) -> float:
	return maxf(surface_y(x, z), drawn_y(x, z))


# ------------------------------------------------------------ roads

const SEG_GRID := 8.0
var _segs := {} # Vector2i -> Array of [a, b, side normal at a, at b] (Vector2s)


func _index_roads() -> void:
	if not _segs.is_empty():
		return
	for road: Dictionary in data.get("pave", []):
		# the same 2 m points the road mesh is built on (_pave), so drawn_y
		# matches the asphalt that is drawn
		var pv := _road_pts(road)
		for k in pv.size() - 1:
			var a := pv[k]
			var b := pv[k + 1]
			var lo := Vector2i(floori(minf(a.x, b.x) / SEG_GRID) - 1, floori(minf(a.y, b.y) / SEG_GRID) - 1)
			var hi := Vector2i(floori(maxf(a.x, b.x) / SEG_GRID) + 1, floori(maxf(a.y, b.y) / SEG_GRID) + 1)
			for gx in range(lo.x, hi.x + 1):
				for gz in range(lo.y, hi.y + 1):
					var key := Vector2i(gx, gz)
					if not _segs.has(key):
						_segs[key] = []
					_segs[key].append([a, b, _side(pv, k), _side(pv, k + 1)])
	var vnav = preload("res://game/life/npc/VillageNav.gd")
	for r_def in vnav.ROADS:
		var hw: float = float(r_def[1])
		var pts: Array = r_def[2]
		for k in pts.size() - 1:
			var a := Vector2(float(pts[k][0]), float(pts[k][1]))
			var b := Vector2(float(pts[k + 1][0]), float(pts[k + 1][1]))
			var lo := Vector2i(floori((minf(a.x, b.x) - hw - 2.0) / SEG_GRID), floori((minf(a.y, b.y) - hw - 2.0) / SEG_GRID))
			var hi := Vector2i(floori((maxf(a.x, b.x) + hw + 2.0) / SEG_GRID), floori((maxf(a.y, b.y) + hw + 2.0) / SEG_GRID))
			for gx in range(lo.x, hi.x + 1):
				for gz in range(lo.y, hi.y + 1):
					var key := Vector2i(gx, gz)
					if not _segs.has(key):
						_segs[key] = []
					_segs[key].append([a, b, null, null, hw])


# True on the paved road or a junction (plus pad) at (x, z): no grass, no
# crops, no bushes there.
# The drawn asphalt's height at (x, z), or -INF off it (the village fleet's
# wheels roll on it where its lanes cross the transit roads).
func drawn_y(x: float, z: float) -> float:
	var p := Vector2(x, z)
	for jn: Dictionary in junctions:
		if p.distance_to(jn.at) < float(jn.r):
			for poly: PackedVector2Array in jn.polys:
				if Geometry2D.is_point_in_polygon(p, poly):
					return float(jn.get("y", -INF))
	var list = _segs.get(Vector2i(floori(x / SEG_GRID), floori(z / SEG_GRID)))
	if list == null:
		return -INF
	# the nearest segment, and its height blended between its two ends the way
	# the road mesh is (_road_quad): the first segment in reach used to win,
	# often the previous one clamped at its end, so the height went in steps
	# and the vehicles on it hopped
	var w: float = float(data.get("road_width", 6.0)) * 0.5
	var best: Array = []
	var best_t := 0.0
	var best_d := w * w
	for sg: Array in list:
		if sg.size() > 2 and sg[2] == null:
			continue
		var a: Vector2 = sg[0]
		var d: Vector2 = (sg[1] as Vector2) - a
		var t := clampf((p - a).dot(d) / maxf(d.length_squared(), 0.0001), 0.0, 1.0)
		var dd := (a + d * t).distance_squared_to(p)
		if dd < best_d:
			best_d = dd
			best = sg
			best_t = t
	if best.is_empty() or best[2] == null:
		return -INF
	return lerpf(_y(best[0], best[2], w), _y(best[1], best[3], w), best_t)


func on_road(x: float, z: float, pad := 0.6) -> bool:
	var p := Vector2(x, z)
	# Shopfront terrace and walkway along top_road (Tạp hóa Cô Lan, Quán nước, Nông sản quê)
	if x >= -48.0 - pad and x <= 2.0 + pad and z >= 18.5 - pad and z <= 26.5 + pad:
		return true
	for jn: Dictionary in junctions:
		if p.distance_to(jn.at) < float(jn.r):
			for poly: PackedVector2Array in jn.grown:
				if Geometry2D.is_point_in_polygon(p, poly):
					return true
	var list = _segs.get(Vector2i(floori(x / SEG_GRID), floori(z / SEG_GRID)))
	if list == null:
		return false
	var def_r: float = float(data.get("road_width", 6.0)) * 0.5 + SHOULDER
	for sg: Array in list:
		var a: Vector2 = sg[0]
		var d: Vector2 = (sg[1] as Vector2) - a
		var t := clampf((p - a).dot(d) / maxf(d.length_squared(), 0.0001), 0.0, 1.0)
		var hw: float = float(sg[4]) if sg.size() > 4 else def_r
		var r: float = hw + pad
		if (a + d * t).distance_squared_to(p) < r * r:
			return true
	return false


# Nothing grows on the new roads: the grass cover skips them, and any crop,
# flower or bush the village scene had planted there is taken away.
func _clear_verges() -> void:
	var rl = game.realism if "realism" in game else null
	if rl != null and rl.grass != null and "road_filter" in rl.grass:
		rl.grass.road_filter = on_road
		rl.grass.set_density(rl.grass.density) # rebuild any chunk already grown
	var removed := 0
	if game.scene_root == null:
		return
	for mmi in game.scene_root.find_children("", "MultiMeshInstance3D", true, false):
		var mm: MultiMesh = mmi.multimesh
		if mm == null or mm.mesh == null:
			continue
		var xfs: Array = mmi.get_meta("instance_xf", [])
		var from_meta := xfs.size() == mm.instance_count
		var n := mm.instance_count
		for i in n:
			# the scene's own groups keep their transforms in meta; the rest
			# (the mountain tufts, ferns, stones, bushes) are read from the multimesh
			var local: Transform3D = xfs[i] if from_meta else mm.get_instance_transform(i)
			if local.basis.get_scale().x < 0.001:
				continue # already cleared
			var o: Vector3 = (mmi.global_transform * local).origin
			var is_tall: bool = mm.mesh.get_aabb().size.y * local.basis.get_scale().y * mmi.global_transform.basis.get_scale().y > 2.0
			var pad: float = 0.2 if is_tall else 0.8
			if on_road(o.x, o.z, pad):
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(0.0001, 0.0001, 0.0001)), local.origin))
				removed += 1
	print("TRANSIT cleared %d plants off the roads" % removed)
	_cut_water()


func _road_pts(road: Dictionary) -> PackedVector2Array:
	var src := PackedVector2Array()
	for q: Array in road.pts:
		src.append(Vector2(float(q[0]), float(q[1])))
	return _resample(src, PAVE_STEP)


func _junction_of(road_name: String) -> int:
	for i in junctions.size():
		if road_name in (junctions[i].roads as Array):
			return i
	return -1


func _pave() -> void:
	var w: float = float(data.get("road_width", 6.0)) * 0.5
	var asphalt: Material = CityMeshes.mat("asphalt")
	var marks: Material = CityMeshes.mat("marks")
	var gravel: Material = _gravel_mat()
	for road: Dictionary in data.get("pave", []):
		var pts := _road_pts(road)
		if pts.size() < 2:
			continue
		# the first JR m belong to the junction outline (_build_junctions)
		var k0 := int(JR / PAVE_STEP) if _junction_of(String(road.name)) >= 0 else 0
		var chunk_start := k0
		while chunk_start < pts.size() - 1:
			var chunk_end := mini(chunk_start + int(CHUNK / PAVE_STEP), pts.size() - 1)
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var sm := SurfaceTool.new()
			sm.begin(Mesh.PRIMITIVE_TRIANGLES)
			var sg := SurfaceTool.new()
			sg.begin(Mesh.PRIMITIVE_TRIANGLES)
			for k in range(chunk_start, chunk_end):
				_road_quad(st, sm, sg, pts, k, w, k0)
			_add_mesh(st, asphalt, "Transit road " + String(road.name))
			_add_mesh(sm, marks, "Transit road marks")
			_add_mesh(sg, gravel, "Transit road shoulder")
			chunk_start = chunk_end
		if k0 > 0:
			_give_way(pts, k0, w)


func _gravel_mat() -> Material:
	var rl = game.realism if "realism" in game else null
	if rl != null and rl.has_method("_surface") and rl.albedo_layers != null:
		return rl._surface({"vertex": true, "top": 8, "side": 8, "tile": 0.9, "tint": 0.85, "normal": 1.4, "macro": 0.35, "grime": 0.3})
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	return m


func _resample(src: PackedVector2Array, step: float) -> PackedVector2Array:
	var out := PackedVector2Array([src[0]])
	var carry := 0.0
	for k in src.size() - 1:
		var a := src[k]
		var b := src[k + 1]
		var seg := a.distance_to(b)
		var t := step - carry
		while t <= seg:
			out.append(a.lerp(b, t / seg))
			t += step
		carry = fmod(carry + seg, step)
	if out[out.size() - 1].distance_to(src[src.size() - 1]) > 0.3:
		out.append(src[src.size() - 1])
	return out


func _side(pts: PackedVector2Array, k: int) -> Vector2:
	var a := pts[maxi(k - 1, 0)]
	var b := pts[mini(k + 1, pts.size() - 1)]
	var t := (b - a).normalized()
	return Vector2(-t.y, t.x)


# The road's surface across its width at point k: the highest ground under
# its left edge, centre and right edge (so no bump pokes through).
func _y(p: Vector2, n: Vector2, w: float) -> float:
	var y := surface_y(p.x, p.y)
	y = maxf(y, surface_y(p.x + n.x * w, p.y + n.y * w))
	y = maxf(y, surface_y(p.x - n.x * w, p.y - n.y * w))
	return y + ROAD_LIFT


func _road_quad(st: SurfaceTool, sm: SurfaceTool, sg: SurfaceTool, pts: PackedVector2Array, k: int, w: float, k0: int) -> void:
	var a := pts[k]
	var b := pts[k + 1]
	var na := _side(pts, k)
	var nb := _side(pts, k + 1)
	var ya := _y(a, na, w)
	var yb := _y(b, nb, w)
	var al := Vector3(a.x + na.x * w, ya, a.y + na.y * w)
	var ar := Vector3(a.x - na.x * w, ya, a.y - na.y * w)
	var bl := Vector3(b.x + nb.x * w, yb, b.y + nb.y * w)
	var br := Vector3(b.x - nb.x * w, yb, b.y - nb.y * w)
	_quad(st, al, bl, br, ar, Color(1, 1, 1))
	# gravel shoulders, a little lower than the asphalt
	var gc := Color(0.62, 0.58, 0.52)
	for s: float in [1.0, -1.0]:
		var ia := Vector3(a.x + na.x * w * s, ya - 0.03, a.y + na.y * w * s)
		var ib := Vector3(b.x + nb.x * w * s, yb - 0.03, b.y + nb.y * w * s)
		var oa := Vector3(a.x + na.x * (w + SHOULDER) * s, ya - 0.09, a.y + na.y * (w + SHOULDER) * s)
		var ob := Vector3(b.x + nb.x * (w + SHOULDER) * s, yb - 0.09, b.y + nb.y * (w + SHOULDER) * s)
		_quad(sg, ia, ib, ob, oa, gc)
	# dashed centre line: 4 m paint, 2 m gap; none in the first metres after a junction
	if (k - k0) % 3 != 2 and k >= k0 + 2:
		var cw := 0.07
		var ma := Vector3(a.x, ya + 0.012, a.y)
		var mb := Vector3(b.x, yb + 0.012, b.y)
		_quad(sm, ma + Vector3(na.x, 0.0, na.y) * cw, mb + Vector3(nb.x, 0.0, nb.y) * cw, mb - Vector3(nb.x, 0.0, nb.y) * cw, ma - Vector3(na.x, 0.0, na.y) * cw, Color(0.95, 0.93, 0.85))
	# white edge lines
	for s: float in [1.0, -1.0]:
		var ea := Vector3(a.x + na.x * (w - 0.25) * s, ya + 0.012, a.y + na.y * (w - 0.25) * s)
		var eb := Vector3(b.x + nb.x * (w - 0.25) * s, yb + 0.012, b.y + nb.y * (w - 0.25) * s)
		_quad(sm, ea + Vector3(na.x, 0.0, na.y) * 0.06, eb + Vector3(nb.x, 0.0, nb.y) * 0.06, eb - Vector3(nb.x, 0.0, nb.y) * 0.06, ea - Vector3(na.x, 0.0, na.y) * 0.06, Color(0.92, 0.92, 0.9))


# A give-way line across the lane that runs into the junction (the left
# half of the strip seen from the junction: traffic heading back towards
# it drives on the -side half), a little outside the junction outline.
func _give_way(pts: PackedVector2Array, k0: int, w: float) -> void:
	var k := mini(k0 + 1, pts.size() - 2)
	var p := pts[k]
	var n := _side(pts, k)
	var t := (pts[k + 1] - pts[k - 1]).normalized()
	var y := _y(p, n, w) + 0.013
	var sm := SurfaceTool.new()
	sm.begin(Mesh.PRIMITIVE_TRIANGLES)
	# dashes of a give-way line (0.6 m paint, 0.3 m gap), 0.3 m deep
	var off := -0.15
	while off > -w + 0.3:
		var a := p + n * off
		var b := p + n * maxf(off - 0.6, -w + 0.3)
		_quad(sm, Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), Vector3(b.x + t.x * 0.3, y, b.y + t.y * 0.3), Vector3(a.x + t.x * 0.3, y, a.y + t.y * 0.3), Color(0.95, 0.95, 0.92))
		off -= 0.9
	_add_mesh(sm, CityMeshes.mat("marks"), "Transit give-way line")


# An upward-facing quad, wound the way Godot draws as the front (a road
# written with the other winding was lit from below: pitch black).
func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var tri := [a, b, c, a, c, d]
	if (a - c).cross(a - b).dot(Vector3.UP) < 0.0:
		tri = [a, c, b, a, d, c]
	for v: Vector3 in tri:
		st.set_color(col)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(v.x, v.z))
		st.add_vertex(v)


func _add_mesh(st: SurfaceTool, mat: Material, nm: String) -> void:
	var arrays := st.commit_to_arrays()
	if not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array or (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		return
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ------------------------------------------------------------ junctions

# Each junction (a road leaving a village lane; two roads leaving the same
# corner) is paved as one outline: the roads' first JR m, joined to the
# village lanes with rounded corners. The union of the road strips and the
# lanes near the junction is closed (grown by FILLET, shrunk back: concave
# corners get round, convex ones stay) and the lanes themselves are taken
# out again, so the asphalt flares out to meet the lane's edge with curbs
# that turn the corner. Past each road's cut line the strip takes over.
func _build_junctions() -> void:
	var w: float = float(data.get("road_width", 6.0)) * 0.5
	var loops: Dictionary = data.get("village_loops", {})
	var pave_by_name := {}
	for road: Dictionary in data.get("pave", []):
		pave_by_name[String(road.name)] = road
	for jd: Dictionary in data.get("junctions", []):
		var at := Vector2(float(jd.at[0]), float(jd.at[1]))
		var region := _circle(at, JR + JEXT + FILLET + 6.0, 40)
		var parts: Array = []
		var cuts: Array = [] # [point, tangent (away from the junction)]
		for rn in jd.roads:
			if not pave_by_name.has(String(rn)):
				continue
			var pts := _road_pts(pave_by_name[String(rn)])
			var kmax := mini(int((JR + JEXT) / PAVE_STEP), pts.size() - 1)
			var left := PackedVector2Array()
			var right := PackedVector2Array()
			for k in kmax + 1:
				var n := _side(pts, k)
				left.append(pts[k] + n * w)
				right.append(pts[k] - n * w)
			right.reverse()
			var strip := left + right
			parts.append(strip)
			var kc := int(JR / PAVE_STEP)
			cuts.append([pts[kc], (pts[kc + 1] - pts[kc - 1]).normalized(), _side(pts, kc)])
		# the village lanes near the junction
		var lanes: Array = []
		for ln in loops:
			var corners: Array = loops[ln]
			var hw: float = float(VILLAGE_HALF.get(String(ln), 3.5))
			for i in corners.size():
				var a := Vector2(float(corners[i][0]), float(corners[i][1]))
				var b := Vector2(float(corners[(i + 1) % corners.size()][0]), float(corners[(i + 1) % corners.size()][1]))
				var d := (b - a).normalized()
				var n2 := Vector2(-d.y, d.x)
				var rect := PackedVector2Array([a - d * hw + n2 * hw, b + d * hw + n2 * hw, b + d * hw - n2 * hw, a - d * hw - n2 * hw])
				for piece: PackedVector2Array in Geometry2D.intersect_polygons(rect, region):
					if not Geometry2D.is_polygon_clockwise(piece):
						lanes.append(piece)
		var union := _union(parts + lanes)
		var closed: Array = []
		for poly: PackedVector2Array in union:
			for grown: PackedVector2Array in Geometry2D.offset_polygon(poly, FILLET, Geometry2D.JOIN_ROUND):
				if Geometry2D.is_polygon_clockwise(grown):
					continue
				for shrunk: PackedVector2Array in Geometry2D.offset_polygon(grown, -FILLET, Geometry2D.JOIN_ROUND):
					if not Geometry2D.is_polygon_clockwise(shrunk):
						closed.append(shrunk)
		# minus the lanes, minus everything past each road's cut line
		var knives: Array = lanes.duplicate()
		for c: Array in cuts:
			var p: Vector2 = c[0]
			var t: Vector2 = c[1]
			var n3: Vector2 = c[2]
			var wide := w + FILLET + 3.0
			knives.append(PackedVector2Array([p + n3 * wide, p + n3 * wide + t * 80.0, p - n3 * wide + t * 80.0, p - n3 * wide]))
		var patch := closed
		for knife: PackedVector2Array in knives:
			var next: Array = []
			for poly: PackedVector2Array in patch:
				for piece: PackedVector2Array in Geometry2D.clip_polygons(poly, knife):
					if not Geometry2D.is_polygon_clockwise(piece) and _area(piece) > 0.5:
						next.append(piece)
			patch = next
		var clipped: Array = []
		for poly: PackedVector2Array in patch:
			for piece: PackedVector2Array in Geometry2D.intersect_polygons(poly, region):
				if not Geometry2D.is_polygon_clockwise(piece) and _area(piece) > 0.5:
					clipped.append(piece)
		var own: Array = []
		for poly: PackedVector2Array in clipped:
			for strip: PackedVector2Array in parts:
				if not Geometry2D.intersect_polygons(poly, strip).is_empty():
					own.append(poly)
					break
		patch = own
		var grown_list: Array = []
		for poly: PackedVector2Array in patch:
			for g2: PackedVector2Array in Geometry2D.offset_polygon(poly, SHOULDER + 0.6, Geometry2D.JOIN_ROUND):
				if not Geometry2D.is_polygon_clockwise(g2):
					grown_list.append(g2)
		junctions.append({"at": at, "roads": jd.roads, "polys": patch, "grown": grown_list, "r": JR + JEXT + FILLET + 8.0})
		junctions[junctions.size() - 1]["y"] = _junction_mesh(patch, lanes, cuts, w)
		if game.get("traffic") != null:
			game.traffic.add_zone(at, JR) # one vehicle at a time where the route joins the lanes


func _junction_mesh(patch: Array, lanes: Array, cuts: Array, w: float) -> float:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sm := SurfaceTool.new()
	sm.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sg := SurfaceTool.new()
	sg.begin(Mesh.PRIMITIVE_TRIANGLES)
	# one level for the whole outline: the highest ground under it
	var y := -INF
	for poly: PackedVector2Array in patch:
		for p in poly:
			y = maxf(y, surface_y(p.x, p.y))
	y += ROAD_LIFT
	for poly: PackedVector2Array in patch:
		var idx := Geometry2D.triangulate_polygon(poly)
		for i in range(0, idx.size(), 3):
			var a := poly[idx[i]]
			var b := poly[idx[i + 1]]
			var c := poly[idx[i + 2]]
			_tri(st, Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), Vector3(c.x, y, c.y), Color(1, 1, 1))
		# the edge line and the shoulder follow every edge that is a real curb
		# (not where it meets a village lane, not across a road's cut line)
		var cw := Geometry2D.is_polygon_clockwise(poly)
		for i in poly.size():
			var a2 := poly[i]
			var b2 := poly[(i + 1) % poly.size()]
			var mid := (a2 + b2) * 0.5
			if _on_lane_edge(mid, lanes) or _on_cut(mid, cuts, w):
				continue
			var d := (b2 - a2).normalized()
			var inward := Vector2(-d.y, d.x) if not cw else Vector2(d.y, -d.x)
			var ia := a2 + inward * 0.25
			var ib := b2 + inward * 0.25
			_quad(sm, Vector3(ia.x + inward.x * 0.06, y + 0.012, ia.y + inward.y * 0.06), Vector3(ib.x + inward.x * 0.06, y + 0.012, ib.y + inward.y * 0.06),
				Vector3(ib.x - inward.x * 0.06, y + 0.012, ib.y - inward.y * 0.06), Vector3(ia.x - inward.x * 0.06, y + 0.012, ia.y - inward.y * 0.06), Color(0.92, 0.92, 0.9))
			var oa := a2 - inward * SHOULDER
			var ob := b2 - inward * SHOULDER
			_quad(sg, Vector3(a2.x, y - 0.03, a2.y), Vector3(b2.x, y - 0.03, b2.y), Vector3(ob.x, y - 0.09, ob.y), Vector3(oa.x, y - 0.09, oa.y), Color(0.62, 0.58, 0.52))
	_add_mesh(st, CityMeshes.mat("asphalt"), "Transit junction")
	_add_mesh(sm, CityMeshes.mat("marks"), "Transit junction marks")
	_add_mesh(sg, _gravel_mat(), "Transit junction shoulder")
	return y


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var tri := [a, b, c]
	if (b - a).cross(c - a).dot(Vector3.UP) > 0.0: # Godot's front face is clockwise seen from above
		tri = [a, c, b]
	for v: Vector3 in tri:
		st.set_color(col)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(v.x, v.z))
		st.add_vertex(v)


func _on_lane_edge(p: Vector2, lanes: Array) -> bool:
	for poly: PackedVector2Array in lanes:
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			if Geometry2D.get_closest_point_to_segment(p, a, b).distance_to(p) < 0.35:
				return true
	return false


func _on_cut(p: Vector2, cuts: Array, w: float) -> bool:
	for c: Array in cuts:
		var q: Vector2 = c[0]
		var t: Vector2 = c[1]
		if absf((p - q).dot(t)) < 0.3 and absf((p - q).dot(c[2] as Vector2)) < w + 0.5:
			return true
	return false


func _circle(c: Vector2, r: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		out.append(c + Vector2(cos(a), sin(a)) * r)
	return out


func _area(poly: PackedVector2Array) -> float:
	var s := 0.0
	for i in poly.size():
		s += poly[i].cross(poly[(i + 1) % poly.size()])
	return absf(s) * 0.5


# Union of simple polygons (outer outlines only; overlapping ones merged).
func _union(polys: Array) -> Array:
	var out: Array = []
	for p: PackedVector2Array in polys:
		if Geometry2D.is_polygon_clockwise(p):
			p = p.duplicate()
			p.reverse()
		out.append(p)
	var merged := true
	while merged:
		merged = false
		for i in out.size():
			for j in range(i + 1, out.size()):
				if Geometry2D.intersect_polygons(out[i], out[j]).is_empty():
					continue
				var res: Array = []
				for q: PackedVector2Array in Geometry2D.merge_polygons(out[i], out[j]):
					if not Geometry2D.is_polygon_clockwise(q):
						res.append(q)
				if res.size() != 1:
					continue
				out[i] = res[0]
				out.remove_at(j)
				merged = true
				break
			if merged:
				break
	return out


# Flat road bridges where a link crosses the canal: a deck, kerbs, railings
# and a collider to walk and drive on.
# Where a transit road crosses a village canal or stream it runs over a box
# culvert (cống hộp), the way village roads do: the road stays level, the
# water goes under it through the culvert, a concrete headwall with a coping
# and a steel railing stands at each road edge, wing walls along the banks.
# The water is not drawn under the road (shaders/realism_water.gdshader's
# cut rectangles, set by _cut_water()); a collider carries the player over.
var culverts: Array = [] # {c: Vector2, dir: Vector2, half_along, half_across, y}


func _build_bridges() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sr := SurfaceTool.new()
	sr.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := StaticBody3D.new()
	body.name = "TransitCulverts"
	add_child(body)
	var wet_src: Array = []
	for c: Dictionary in game.scene_data.get("collision", []):
		var k := str(c.get("kind", ""))
		if k == "water" or k == "canal":
			var r := float(c.get("r", 0.0))
			wet_src.append([Vector2(float(c.x), float(c.z)), Vector2(float(c.get("rx", r)), float(c.get("rz", r)))])
	for b: Dictionary in bridges:
		var a: Vector2 = b.a
		var bb: Vector2 = b.b
		var len := a.distance_to(bb)
		var dir := (bb - a) / maxf(len, 0.001)
		var hw: float = float(b.half_w)
		# the wet runs along the road's axis
		var runs: Array = []
		var u := 0.0
		var r0 := -1.0
		while u <= len:
			var p := a + dir * u
			var wet := false
			for w: Array in wet_src:
				var d: Vector2 = (p - (w[0] as Vector2)).abs()
				var h: Vector2 = w[1]
				if d.x < h.x + 0.2 and d.y < h.y + 0.2:
					wet = true
					break
			if wet and r0 < 0.0:
				r0 = u
			elif not wet and r0 >= 0.0:
				runs.append(Vector2(r0, u))
				r0 = -1.0
			u += 0.25
		if r0 >= 0.0:
			runs.append(Vector2(r0, len))
		if runs.is_empty():
			runs.append(Vector2(len * 0.35, len * 0.65))
		var yaw := atan2(dir.x, dir.y)
		var basis := Basis(Vector3.UP, yaw)
		var y: float = float(b.y)
		for run: Vector2 in runs:
			var span: float = run.y - run.x
			var c := a + dir * (run.x + run.y) * 0.5
			var base := Vector3(c.x, y, c.y)
			var lw := span + 1.6 # the headwall's length along the road
			culverts.append({"c": c, "dir": dir, "half_along": span * 0.5 + 0.05, "half_across": hw + 0.15, "y": y})
			for s: float in [-1.0, 1.0]:
				var x := s * (hw + 0.15)
				TownMeshes._lbox(st, base, basis, Vector3(x, -0.62, 0.0), Vector3(0.3, 1.94, lw), Color(0.66, 0.65, 0.61))
				TownMeshes._lbox(st, base, basis, Vector3(x, 0.38, 0.0), Vector3(0.42, 0.07, lw + 0.12), Color(0.74, 0.73, 0.7))
				# the culvert's mouth, dark inside
				TownMeshes._lbox(st, base, basis, Vector3(x + s * 0.155, -0.72, 0.0), Vector3(0.02, 0.95, maxf(span - 0.5, 0.6)), Color(0.035, 0.04, 0.04))
				TownMeshes._lbox(st, base, basis, Vector3(x + s * 0.17, -0.2, 0.0), Vector3(0.05, 0.1, maxf(span - 0.3, 0.8)), Color(0.58, 0.57, 0.53))
				for e: float in [-1.0, 1.0]:
					# wing walls down the banks
					TownMeshes._lbox(st, base, basis, Vector3(s * (hw + 1.0), -0.85, e * (lw * 0.5 - 0.15)), Vector3(1.6, 1.3, 0.3), Color(0.63, 0.62, 0.58))
				# the railing on the coping
				var n := maxi(2, int(ceil(lw / 1.2)))
				for i in n + 1:
					var z := -lw * 0.5 + 0.1 + (lw - 0.2) * float(i) / float(n)
					TownMeshes._lbox(sr, base, basis, Vector3(x, 0.86, z), Vector3(0.05, 0.9, 0.05), Color(0.2, 0.22, 0.22))
				TownMeshes._lbox(sr, base, basis, Vector3(x, 1.3, 0.0), Vector3(0.06, 0.06, lw - 0.1), Color(0.2, 0.22, 0.22))
				TownMeshes._lbox(sr, base, basis, Vector3(x, 0.86, 0.0), Vector3(0.04, 0.04, lw - 0.1), Color(0.2, 0.22, 0.22))
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(hw * 2.0, 0.6, span + 2.4)
			cs.shape = box
			cs.transform = Transform3D(basis, base + Vector3(0.0, -0.3, 0.0))
			body.add_child(cs)
			for s: float in [-1.0, 1.0]:
				var ws := CollisionShape3D.new()
				var wb := BoxShape3D.new()
				wb.size = Vector3(0.3, 1.4, lw)
				ws.shape = wb
				ws.transform = Transform3D(basis, base + basis * Vector3(s * (hw + 0.15), 0.6, 0.0))
				body.add_child(ws)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "TransitCulvertMesh"
	mi.mesh = st.commit()
	mi.material_override = TownMeshes.mat_facade()
	add_child(mi)
	sr.generate_normals()
	var rail := StandardMaterial3D.new()
	rail.vertex_color_use_as_albedo = true
	rail.vertex_color_is_srgb = true
	rail.metallic = 0.6
	rail.roughness = 0.45
	var ri := MeshInstance3D.new()
	ri.name = "TransitCulvertRailings"
	ri.mesh = sr.commit()
	ri.material_override = rail
	add_child(ri)


# The village water isn't drawn under a culverted road.
func _cut_water() -> void:
	if culverts.is_empty() or game.scene_root == null:
		return
	var rl = game.realism
	var shader: Shader = rl.water_shader if rl != null else null
	var rects: Array = []
	var dirs: Array = []
	for cv: Dictionary in culverts.slice(0, 4):
		var c: Vector2 = cv.c
		rects.append(Vector4(c.x, c.y, float(cv.half_along), float(cv.half_across)))
		dirs.append(cv.dir)
	var n := 0
	for mi in game.scene_root.find_children("", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		for si in m.mesh.get_surface_count():
			var mat := m.get_active_material(si) as ShaderMaterial
			if mat == null or mat.shader != shader:
				continue
			mat.set_shader_parameter("cut_count", rects.size())
			mat.set_shader_parameter("cut_rect", rects)
			mat.set_shader_parameter("cut_dir", dirs)
			n += 1
	# the canal's own layers (its bed, banks, the lawn beside it) lie a few
	# centimetres over the road there: cut them out under the road too
	var clipped := 0
	for cv: Dictionary in culverts:
		for mi in game.scene_root.find_children("", "MeshInstance3D", true, false):
			if _clip_under(mi as MeshInstance3D, cv):
				clipped += 1
	print("TRANSIT culverts: %d, water surfaces cut under the road: %d, meshes clipped: %d" % [culverts.size(), n, clipped])


# Removes the part of a flat scene mesh that lies under the road over a
# culvert (the rectangle `cv`), splitting the triangles that cross its edge.
func _clip_under(mi: MeshInstance3D, cv: Dictionary) -> bool:
	if mi == null or not (mi.mesh is ArrayMesh) or not mi.is_visible_in_tree():
		return false
	var c: Vector2 = cv.c
	var u: Vector2 = cv.dir
	var hx: float = float(cv.half_along) + 0.3
	var hy: float = float(data.get("road_width", 6.0)) * 0.5 + SHOULDER * 0.6
	var y: float = float(cv.y)
	var xf := mi.global_transform
	var ab: AABB = xf * mi.get_aabb()
	var r := Vector2(hx, hy).length()
	if ab.position.x > c.x + r or ab.end.x < c.x - r or ab.position.z > c.y + r or ab.end.z < c.y - r:
		return false
	if ab.size.y > 0.8 or ab.end.y > y + 0.45 or ab.position.y < -1.2:
		return false
	var am: ArrayMesh = mi.mesh
	var inv := xf.affine_inverse()
	var out := ArrayMesh.new()
	var changed := false
	# the rectangle's local frame: l.x along the road, l.y across it
	var to_local := func(w: Vector3) -> Vector2:
		var d := Vector2(w.x, w.z) - c
		return Vector2(d.dot(u), d.dot(Vector2(-u.y, u.x)))
	# the outside of the rectangle as four convex pieces (half planes / slabs)
	var regions: Array = [
		[Vector3(-1, 0, -hx)], [Vector3(1, 0, -hx)],
		[Vector3(0, -1, -hy), Vector3(1, 0, hx), Vector3(-1, 0, hx)],
		[Vector3(0, 1, -hy), Vector3(1, 0, hx), Vector3(-1, 0, hx)],
	] # each plane: (a, b, d) keeps a*x + b*y + d >= 0 ... written as n.l >= -d
	for si in am.get_surface_count():
		var arr := am.surface_get_arrays(si)
		var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var nrm = arr[Mesh.ARRAY_NORMAL]
		var uv = arr[Mesh.ARRAY_TEX_UV]
		var col = arr[Mesh.ARRAY_COLOR]
		var idx = arr[Mesh.ARRAY_INDEX]
		var tri_n: int = (idx as PackedInt32Array).size() / 3 if idx is PackedInt32Array else v.size() / 3
		var nv := PackedVector3Array()
		var nn := PackedVector3Array()
		var nu := PackedVector2Array()
		var nc := PackedColorArray()
		var cut_here := false
		for t in tri_n:
			var ids := [t * 3, t * 3 + 1, t * 3 + 2]
			if idx is PackedInt32Array:
				ids = [(idx as PackedInt32Array)[t * 3], (idx as PackedInt32Array)[t * 3 + 1], (idx as PackedInt32Array)[t * 3 + 2]]
			var w := [xf * v[ids[0]], xf * v[ids[1]], xf * v[ids[2]]]
			var l := [to_local.call(w[0]), to_local.call(w[1]), to_local.call(w[2])]
			var lo := (l[0] as Vector2).min(l[1]).min(l[2])
			var hi := (l[0] as Vector2).max(l[1]).max(l[2])
			var keep_all := lo.x >= hx or hi.x <= -hx or lo.y >= hy or hi.y <= -hy
			var area := ((l[1] as Vector2) - (l[0] as Vector2)).cross((l[2] as Vector2) - (l[0] as Vector2))
			if keep_all:
				for k in 3:
					_clip_emit(nv, nn, nu, nc, v, nrm, uv, col, ids, Vector3(1.0 if k == 0 else 0.0, 1.0 if k == 1 else 0.0, 1.0 if k == 2 else 0.0))
				continue
			cut_here = true
			if absf(area) < 1e-6:
				continue # an edge-on (wall) triangle over the road: dropped
			for reg: Array in regions:
				# Sutherland-Hodgman in barycentric space
				var poly: Array = [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)]
				for pl: Vector3 in reg:
					var nxt: Array = []
					for k in poly.size():
						var pa: Vector3 = poly[k]
						var pb: Vector3 = poly[(k + 1) % poly.size()]
						var qa: Vector2 = (l[0] as Vector2) * pa.x + (l[1] as Vector2) * pa.y + (l[2] as Vector2) * pa.z
						var qb: Vector2 = (l[0] as Vector2) * pb.x + (l[1] as Vector2) * pb.y + (l[2] as Vector2) * pb.z
						var da := pl.x * qa.x + pl.y * qa.y + pl.z
						var db := pl.x * qb.x + pl.y * qb.y + pl.z
						if da >= 0.0:
							nxt.append(pa)
						if (da >= 0.0) != (db >= 0.0):
							nxt.append(pa.lerp(pb, da / (da - db)))
					poly = nxt
					if poly.size() < 3:
						break
				if poly.size() < 3:
					continue
				for k in range(1, poly.size() - 1):
					for bc: Vector3 in [poly[0], poly[k], poly[k + 1]]:
						_clip_emit(nv, nn, nu, nc, v, nrm, uv, col, ids, bc)
		if not cut_here:
			out.add_surface_from_arrays(am.surface_get_primitive_type(si), arr)
		else:
			changed = true
			var na := []
			na.resize(Mesh.ARRAY_MAX)
			na[Mesh.ARRAY_VERTEX] = nv
			if nrm is PackedVector3Array and (nrm as PackedVector3Array).size() == v.size():
				na[Mesh.ARRAY_NORMAL] = nn
			if uv is PackedVector2Array and (uv as PackedVector2Array).size() == v.size():
				na[Mesh.ARRAY_TEX_UV] = nu
			if col is PackedColorArray and (col as PackedColorArray).size() == v.size():
				na[Mesh.ARRAY_COLOR] = nc
			if nv.is_empty():
				na[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
				if na[Mesh.ARRAY_NORMAL] != null:
					na[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
				if na[Mesh.ARRAY_TEX_UV] != null:
					na[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
				if na[Mesh.ARRAY_COLOR] != null:
					na[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, na)
		out.surface_set_material(si, am.surface_get_material(si))
	if not changed:
		return false
	var overrides: Array = []
	for si in am.get_surface_count():
		overrides.append(mi.get_surface_override_material(si))
	mi.mesh = out
	for si in overrides.size():
		if overrides[si] != null:
			mi.set_surface_override_material(si, overrides[si])
	return true


# One vertex of a clipped triangle, interpolated at barycentric bc.
static func _clip_emit(nv: PackedVector3Array, nn: PackedVector3Array, nu: PackedVector2Array, nc: PackedColorArray, v: PackedVector3Array, nrm, uv, col, ids: Array, bc: Vector3) -> void:
	nv.append(v[ids[0]] * bc.x + v[ids[1]] * bc.y + v[ids[2]] * bc.z)
	if nrm is PackedVector3Array and (nrm as PackedVector3Array).size() == v.size():
		var na: PackedVector3Array = nrm
		nn.append((na[ids[0]] * bc.x + na[ids[1]] * bc.y + na[ids[2]] * bc.z).normalized())
	if uv is PackedVector2Array and (uv as PackedVector2Array).size() == v.size():
		var ua: PackedVector2Array = uv
		nu.append(ua[ids[0]] * bc.x + ua[ids[1]] * bc.y + ua[ids[2]] * bc.z)
	if col is PackedColorArray and (col as PackedColorArray).size() == v.size():
		var ca: PackedColorArray = col
		nc.append(ca[ids[0]] * bc.x + ca[ids[1]] * bc.y + ca[ids[2]] * bc.z)


# ------------------------------------------------------------ stops

# Every route stop sits on the right of the way the route passes it; routes
# stopping at the same place on the same side share one shelter.
func _build_stops() -> void:
	for ri in routes.size():
		for sd: Dictionary in routes[ri].stops:
			var s := float(sd.s)
			var at0 := _at(ri, s)
			var t0: Vector2 = (at0[1] as Vector2).normalized()
			var p0: Vector2 = (at0[0] as Vector2) + Vector2(-t0.y, t0.x) * 4.9
			var shared := -1
			for i in stops.size():
				if String(stops[i].name) == String(sd.name) and Vector2(stops[i].pos.x, stops[i].pos.z).distance_to(p0) < 50.0 and (stops[i].side as Vector2).dot(Vector2(-t0.y, t0.x)) > 0.5:
					shared = i
			if shared >= 0:
				# another route already has a shelter here: stop at it
				var sp: Vector3 = stops[shared].pos
				s = _nearest_s(ri, Vector2(sp.x, sp.z), s, 60.0)
			else:
				s = _free_stop_s(ri, s)
			sd.s = s
			var at := _at(ri, s)
			var t: Vector2 = (at[1] as Vector2).normalized()
			var right := Vector2(-t.y, t.x)
			var road_half := 3.6
			var p: Vector2 = (at[0] as Vector2) + right * (road_half + 1.3)
			var found := -1
			for i in stops.size():
				var st: Dictionary = stops[i]
				if String(st.name) == String(sd.name) and Vector2(st.pos.x, st.pos.z).distance_to(p) < 30.0 and (st.side as Vector2).dot(right) > 0.5:
					found = i
					break
			if found < 0:
				var y: float = surface_y(p.x, p.y)
				var yaw := atan2(right.x, right.y) # back wall away from the road, bench facing it
				stops.append({"name": String(sd.name), "pos": Vector3(p.x, y, p.y), "yaw": yaw, "side": right, "routes": []})
				found = stops.size() - 1
				_shelter(Vector3(p.x, y, p.y), yaw, String(sd.name))
			stops[found].routes.append([ri, s])


# The arc length of route ri within `span` of s0 closest to point p.
func _nearest_s(ri: int, p: Vector2, s0: float, span: float) -> float:
	var best := s0
	var bd := INF
	var u := s0 - span
	while u <= s0 + span:
		var d := (_at(ri, u)[0] as Vector2).distance_to(p)
		if d < bd:
			bd = d
			best = u
		u += 0.5
	return fposmod(best, float(routes[ri].length))


# The nearest arc length to s (within 45 m either way) where a shelter on
# the right of the road stands clear of houses, fences, trees and walls (a
# physics query on the village/world colliders) and off the junctions.
func _free_stop_s(ri: int, s0: float) -> float:
	var space := get_viewport().world_3d.direct_space_state if get_viewport() != null else null
	if space == null:
		return s0
	var shape := BoxShape3D.new()
	shape.size = Vector3(4.6, 2.0, 2.6)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1
	for k in 31:
		var off := (float((k + 1) / 2) * 3.0) * (1.0 if k % 2 == 0 else -1.0) if k > 0 else 0.0
		var s := s0 + off
		var at := _at(ri, s)
		var t: Vector2 = (at[1] as Vector2).normalized()
		var right := Vector2(-t.y, t.x)
		var p: Vector2 = (at[0] as Vector2) + right * (3.6 + 1.3)
		var bad := false
		for jn: Dictionary in junctions:
			if p.distance_to(jn.at) < float(jn.r) + 4.0:
				bad = true
		if bad:
			continue
		var y: float = surface_y(p.x, p.y)
		q.transform = Transform3D(Basis(Vector3.UP, atan2(right.x, right.y)), Vector3(p.x, y + 1.2, p.y))
		if space.intersect_shape(q, 1).is_empty():
			return fposmod(s, float(routes[ri].length))
	return s0


func _shelter(pos: Vector3, yaw: float, nm: String) -> void:
	# local +Z points away from the road (the back wall), -Z to the curb
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var basis := Basis(Vector3.UP, yaw)
	var steel := Color(0.28, 0.42, 0.62)
	# floor slab, back wall, roof, posts, bench, the sign pole with its plate
	TownMeshes._lbox(st, pos, basis, Vector3(0.0, 0.06, 0.0), Vector3(4.2, 0.12, 2.0), Color(0.7, 0.68, 0.64))
	TownMeshes._lbox(st, pos, basis, Vector3(0.0, 1.25, 0.9), Vector3(4.0, 2.2, 0.08), Color(0.55, 0.7, 0.78))
	TownMeshes._lbox(st, pos, basis, Vector3(0.0, 2.45, 0.1), Vector3(4.4, 0.12, 2.3), steel)
	for sx: float in [-1.95, 1.95]:
		TownMeshes._lbox(st, pos, basis, Vector3(sx, 1.25, 0.85), Vector3(0.1, 2.4, 0.1), steel)
		TownMeshes._lbox(st, pos, basis, Vector3(sx, 1.25, -0.9), Vector3(0.1, 2.4, 0.1), steel)
	TownMeshes._lbox(st, pos, basis, Vector3(0.0, 0.48, 0.55), Vector3(3.2, 0.08, 0.45), Color(0.55, 0.36, 0.22))
	for sx: float in [-1.4, 1.4]:
		TownMeshes._lbox(st, pos, basis, Vector3(sx, 0.24, 0.55), Vector3(0.08, 0.48, 0.4), Color(0.3, 0.3, 0.3))
	TownMeshes._lbox(st, pos, basis, Vector3(2.6, 1.4, -0.9), Vector3(0.08, 2.8, 0.08), Color(0.6, 0.6, 0.62))
	TownMeshes._lbox(st, pos, basis, Vector3(2.6, 2.55, -0.9), Vector3(0.7, 0.7, 0.05), Color(0.1, 0.35, 0.72))
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "BusStop " + nm
	mi.mesh = st.commit()
	mi.material_override = TownMeshes.mat_trim()
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = "BusStopCollision"
	add_child(body)
	for c: Array in [[Vector3(0.0, 1.25, 0.9), Vector3(4.0, 2.5, 0.1)], [Vector3(0.0, 0.25, 0.55), Vector3(3.2, 0.5, 0.45)], [Vector3(2.6, 1.4, -0.9), Vector3(0.15, 2.8, 0.15)]]:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = c[1]
		cs.shape = box
		cs.transform = Transform3D(basis, pos + basis * (c[0] as Vector3))
		body.add_child(cs)
	# the signs face the road (local -Z): the name on the inside of the back
	# wall, "BUS" on both faces of the plate by the curb
	for spec: Array in [[Vector3(0.0, 2.05, 0.84), "TRẠM XE BUÝT", 0.009, Color(1, 1, 1), PI], [Vector3(0.0, 1.6, 0.84), nm, 0.0065, Color(1.0, 0.95, 0.75), PI],
			[Vector3(2.6, 2.55, -0.93), "BUS", 0.011, Color(1, 1, 1), PI], [Vector3(2.6, 2.55, -0.87), "BUS", 0.011, Color(1, 1, 1), 0.0]]:
		var lab := Label3D.new()
		lab.text = spec[1]
		lab.font = SIGN_FONT
		lab.font_size = 64
		lab.outline_size = 10
		lab.pixel_size = float(spec[2])
		lab.modulate = spec[3]
		lab.outline_modulate = Color(0.05, 0.1, 0.2)
		lab.position = pos + basis * (spec[0] as Vector3)
		lab.rotation = Vector3(0.0, yaw + float(spec[4]), 0.0)
		lab.double_sided = false # the plate carries one label per face
		lab.visibility_range_end = 60.0
		add_child(lab)


# ------------------------------------------------------------ traffic

func _spawn_agents() -> void:
	for ri in routes.size():
		var L: float = routes[ri].length
		var col: Color = routes[ri].color
		for b in 2:
			agents.append({"kind": "bus", "route": ri, "s": L * (0.1 + 0.5 * b), "paint": col})
		# two motos a route: every route runs through the village's 3.5 m
		# lanes, and four each jammed them (traffic probe, 2026-09-29)
		for m in 2:
			agents.append({"kind": "moto", "route": ri, "s": L * (0.3 + 0.5 * m + _rng.randf_range(-0.05, 0.05))})
		agents.append({"kind": "car", "route": ri, "s": L * _rng.randf_range(0.0, 1.0)})
	for a: Dictionary in agents:
		a.built = false
		a.node = null
		a.speed = 0.0
		a.wait = 0.0
		a.yaw = NAN
		a.lat = 0.0
		a.cruise = float(CRUISE[a.kind]) * _rng.randf_range(0.9, 1.1)
		a.next_stop = _next_stop_index(int(a.route), float(a.s))


func _next_stop_index(ri: int, s: float) -> int:
	var st: Array = routes[ri].stops
	var L: float = routes[ri].length
	var best := 0
	var bd := INF
	for i in st.size():
		var d := fposmod(float(st[i].s) - s, L)
		if d > 0.5 and d < bd:
			bd = d
			best = i
	return best


var update_usec := 0 # the last tick's cost (perf probes)


# Kinematic only (no bodies to slide): once per drawn frame, not once per
# physics tick (at 20 fps a frame ran 3-8 ticks of every vehicle).
func _process(delta: float) -> void:
	if not ok or game == null or game.player == null:
		return
	delta = minf(delta, 0.1)
	var t0 := Time.get_ticks_usec()
	var pp: Vector3 = game.player.global_position
	for i in agents.size():
		_step(agents[i], i, delta, pp)
	_trip_step(delta)
	update_usec = Time.get_ticks_usec() - t0


func _wants_stop(a: Dictionary) -> bool:
	if a.kind == "bus":
		return true
	return a == trip_bus and trip != "" # a xe ôm stops only for its passenger


func _step(a: Dictionary, i: int, delta: float, pp: Vector3) -> void:
	var ri: int = a.route
	var L: float = routes[ri].length
	var riding: bool = trip == "ride" and a == trip_bus
	var hl: float = (HALF[a.kind] as Vector2).y
	var hw: float = (HALF[a.kind] as Vector2).x
	var lane: float = LANE[a.kind]
	var near: bool = a.get("node") != null and (a.node as Node3D).visible
	# ---- the stop ahead
	var st: Dictionary = routes[ri].stops[int(a.next_stop)]
	var to_stop := fposmod(float(st.s) - float(a.s), L)
	var stopping: bool = _wants_stop(a) and (a.kind == "bus" or float(st.s) == trip_from_s or float(st.s) == trip_to_s)
	# ---- speed: cruise, the stop, whatever is in the lane, the player
	var target: float = a.cruise
	if float(a.wait) > 0.0:
		a.wait = float(a.wait) - delta
		target = 0.0
		if float(a.wait) <= 0.0:
			a.next_stop = (int(a.next_stop) + 1) % (routes[ri].stops as Array).size()
	else:
		if stopping:
			target = minf(target, maxf(0.0, sqrt(2.0 * 1.4 * maxf(to_stop - 0.3, 0.0))))
			if to_stop < 0.4:
				a.s = float(st.s)
				target = 0.0
				a.speed = 0.0
				a.wait = DWELL if a.kind == "bus" else 1.5
				if a == trip_bus and trip == "wait" and float(st.s) == trip_from_s:
					a.wait = 3600.0 # holds until the passenger is on (_board clears it)
		elif to_stop < 0.4:
			a.next_stop = (int(a.next_stop) + 1) % (routes[ri].stops as Array).size()
		# the rest of the route's own vehicles, one after another (far or near)
		var gap := INF
		for o: Dictionary in agents:
			if o == a or int(o.route) != ri:
				continue
			var ds := fposmod(float(o.s) - float(a.s), L)
			if ds > 0.0 and ds < gap and ds < 60.0 and (not near or o.get("node") == null or not (o.node as Node3D).visible):
				gap = ds - hl - float((HALF[o.kind] as Vector2).y)
		if near and not riding:
			# everything with a footprint in the lane ahead (Traffic.gd),
			# looked at ten times a second (the gap shrinks by the distance
			# driven in between)
			a.look_t = float(a.get("look_t", 0.0)) - delta
			if float(a.look_t) <= 0.0:
				a.look_t = 0.1
				var reach := hl + 8.0 + float(a.speed) * 1.5
				var pts := PackedVector2Array()
				var d := 0.0
				while d <= reach:
					pts.append(_lane_pt(ri, float(a.s) + d, lane + float(a.lat)))
					d += VehicleRules.GAP_STEP
				a.tgap = game.traffic.gap(TRAFFIC_ID + i, pts, hl, hw)
			else:
				a.tgap = float(a.get("tgap", INF)) - float(a.speed) * delta
			gap = minf(gap, float(a.tgap))
			# the player
			var here: Vector3 = (a.node as Node3D).global_position
			var fwd := Vector3(sin(float(a.yaw)), 0.0, cos(float(a.yaw))) if not is_nan(float(a.yaw)) else Vector3.ZERO
			var to_p := pp - here
			to_p.y = 0.0
			var along := to_p.dot(fwd)
			if along > 0.0 and along < hl + 8.0 and absf(to_p.cross(fwd).y) < hw + 1.0:
				gap = minf(gap, along - hl)
		if gap < INF:
			target = minf(target, VehicleRules.target_speed(gap, float(a.cruise)))
	a.speed = move_toward(float(a.speed), target, (6.0 if target < float(a.speed) else 1.8) * delta)
	var s_new := float(a.s) + float(a.speed) * delta
	# pull over at a stop, back out after
	var want_lat := CURB_IN if (a.kind == "bus" and (float(a.wait) > 0.0 or (stopping and to_stop < 25.0))) else 0.0
	a.lat = move_toward(float(a.lat), want_lat, delta * 0.6)
	# ---- body: only near the player
	var p2 := _lane_pt(ri, s_new, lane + float(a.lat))
	var dist := Vector2(pp.x, pp.z).distance_to(p2)
	if dist > VIS_R and not riding and a != trip_bus:
		a.s = fposmod(s_new, L)
		if a.get("node") != null and (a.node as Node3D).visible:
			game.city_life._hide(a)
			a.yaw = NAN
			game.traffic.drop(TRAFFIC_ID + i)
		return
	if not a.built:
		if game.city_life == null:
			a.s = fposmod(s_new, L)
			return
		a.built = true
		game.city_life._build(a, 5000 + i)
	if a.get("node") == null:
		a.s = fposmod(s_new, L)
		return
	# pose from the axles: the front on the lane ahead, the rear behind
	var wb := hl * 1.15
	var pf := _lane_pt(ri, s_new + wb * 0.5, lane + float(a.lat))
	var pr := _lane_pt(ri, s_new - wb * 0.5, lane + float(a.lat))
	var centre := (pf + pr) * 0.5
	var yaw := atan2(pf.x - pr.x, pf.y - pr.y)
	# never step into another footprint (a stopped vehicle, a crossing gate)
	if not riding and s_new != float(a.s) and game.traffic.overlaps(TRAFFIC_ID + i, centre, yaw, hw + 0.05, hl + 0.1):
		a.speed = 0.0
		pf = _lane_pt(ri, float(a.s) + wb * 0.5, lane + float(a.lat))
		pr = _lane_pt(ri, float(a.s) - wb * 0.5, lane + float(a.lat))
		centre = (pf + pr) * 0.5
		yaw = atan2(pf.x - pr.x, pf.y - pr.y)
	else:
		a.s = fposmod(s_new, L)
	var y := wheel_y(centre.x, centre.y)
	var yf := wheel_y(pf.x, pf.y)
	var yr := wheel_y(pr.x, pr.y)
	var pitch := atan2(yf - yr, wb)
	if is_nan(float(a.yaw)):
		a.yaw = yaw
	a.yaw = lerp_angle(float(a.yaw), yaw, minf(1.0, delta * 10.0))
	var node: Node3D = a.node
	node.visible = true
	node.global_transform = Transform3D(Basis(Vector3.UP, float(a.yaw)) * Basis(Vector3.RIGHT, -pitch), Vector3(centre.x, maxf(y, (yf + yr) * 0.5), centre.y))
	game.traffic.put(TRAFFIC_ID + i, "transit", centre, float(a.yaw), hw, hl)
	game.city_life.spin_wheels(a, delta)
	game.city_life.vehicle_fx(a, delta, Vector2(pp.x, pp.z))
	if a.get("hull") != null:
		(a.hull as Node3D).global_transform = node.global_transform
	if a.get("pose_mod") != null:
		game.city_life._bake_rider(a)


# ------------------------------------------------------------ the player's trip

func _stop_near() -> int:
	var pp: Vector3 = game.player.global_position
	var best := -1
	var bd := STOP_R
	for i in stops.size():
		var d := (stops[i].pos as Vector3).distance_to(pp)
		if d < bd:
			bd = d
			best = i
	return best


func _dest_stop() -> int:
	return trip_to


func prompt() -> String:
	if not ok:
		return ""
	match trip:
		"wait":
			return "Đang chờ %s tuyến %s…" % ["xe ôm" if trip_bus.get("kind") == "moto" else "xe buýt", routes[trip_route].name]
		"ride":
			var left := fposmod(trip_to_s - float(trip_bus.s), float(routes[trip_route].length))
			return "Đang đi tới %s · còn %d m · E: đi nhanh tới nơi" % [stops[trip_to].name, int(left)]
	var si := _stop_near()
	if si >= 0:
		return "E · Trạm xe buýt %s — mua vé" % stops[si].name
	return ""


func interact() -> bool:
	if not ok:
		return false
	if trip == "ride":
		_hurry()
		return true
	if trip == "wait":
		return true
	var si := _stop_near()
	if si < 0:
		return false
	_open_panel(si)
	return true


# The trips from stop si: [route index, s here, destination stop index,
# fare, "bus" | "moto"], by route, nearest first. The fare grows with the
# distance round the circuit (the route's full fare from half way).
func _options(si: int, kind := "") -> Array:
	var out: Array = []
	var k := kind if kind != "" else ("moto" if xe_om else "bus")
	for rr: Array in stops[si].routes:
		var ri: int = rr[0]
		var s_here: float = rr[1]
		var L: float = routes[ri].length
		var seen := {}
		var rows: Array = []
		for j in stops.size():
			if j == si or String(stops[j].name) == String(stops[si].name):
				continue
			for r2: Array in stops[j].routes:
				if int(r2[0]) != ri or seen.has(String(stops[j].name)):
					continue
				seen[String(stops[j].name)] = true
				var d := fposmod(float(r2[1]) - s_here, L)
				var fare := clampi(int(round(float(routes[ri].fare) * d / (L * 0.5))), 5, int(routes[ri].fare))
				if k == "moto":
					fare += XE_OM_EXTRA
				rows.append([ri, s_here, j, fare, k, d, float(r2[1])])
		rows.sort_custom(func(x, y): return float(x[5]) < float(y[5]))
		out.append_array(rows)
	return out


func _open_panel(si: int) -> void:
	_close_panel()
	trip = "pick"
	trip_from = si
	var Ui = preload("res://game/life/UiKit.gd")
	var hud: Node = game.get_node_or_null("HUD")
	var root: Control = hud.root if hud != null and "root" in hud else null
	var pc := PanelContainer.new()
	pc.name = "BusPanel"
	pc.add_theme_stylebox_override("panel", Ui.glass(hud, 16, Color(0.06, 0.08, 0.1, 0.9), 22, 18))
	pc.set_anchors_preset(Control.PRESET_CENTER)
	pc.position = Vector2(-280, -250)
	pc.custom_minimum_size = Vector2(560, 0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	pc.add_child(vb)
	vb.add_child(Ui.label(hud, "🚏 " + String(stops[si].name), 24, Color(1, 0.92, 0.7), 700))
	vb.add_child(Ui.label(hud, "Bạn có %d xu · chọn nơi muốn đi (phím số) · X: %s" % [int(game.inventory.coins), "đổi sang xe buýt" if xe_om else "gọi xe ôm (+%d xu)" % XE_OM_EXTRA], 15, Color(0.85, 0.88, 0.9)))
	var mode := Button.new()
	mode.text = "🛵 Đang chọn: XE ÔM (đi ngay, nhanh)" if xe_om else "🚌 Đang chọn: XE BUÝT"
	mode.focus_mode = Control.FOCUS_NONE
	Ui.skin(hud, mode, 10)
	mode.pressed.connect(func():
		xe_om = not xe_om
		_open_panel(si))
	vb.add_child(mode)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 330)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)
	_pick_opts = _options(si)
	var last_route := -1
	for k in _pick_opts.size():
		var opt: Array = _pick_opts[k]
		if int(opt[0]) != last_route:
			last_route = int(opt[0])
			list.add_child(Ui.label(hud, "Tuyến %s" % routes[last_route].name, 15, routes[last_route].color.lightened(0.3), 700))
		var b := Button.new()
		b.text = "%s · %s — %d xu (%.1f km)" % [str(k + 1) if k < 9 else " ", stops[int(opt[2])].name, int(opt[3]), float(opt[5]) / 1000.0]
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 40)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		Ui.skin(hud, b, 10)
		var o := opt
		b.pressed.connect(func(): _buy(o))
		list.add_child(b)
	var close := Button.new()
	close.text = "Thôi (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	Ui.skin(hud, close, 10)
	close.pressed.connect(func():
		_close_panel()
		trip = "")
	vb.add_child(close)
	if root != null:
		root.add_child(pc)
	else:
		game.add_child(pc)
	panel = pc


func _close_panel() -> void:
	if panel != null and is_instance_valid(panel):
		panel.queue_free()
	panel = null


func _unhandled_input(event: InputEvent) -> void:
	if trip != "pick" or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		_close_panel()
		trip = ""
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_X:
		xe_om = not xe_om
		_open_panel(trip_from)
		get_viewport().set_input_as_handled()
		return
	var n: int = int(event.keycode) - KEY_1
	if n >= 0 and n < mini(9, _pick_opts.size()):
		_buy(_pick_opts[n])
		get_viewport().set_input_as_handled()


func _buy(opt: Array) -> void:
	var fare: int = opt[3]
	var dest: int = opt[2]
	if not game.inventory.spend_coins(fare):
		game._toast("Không đủ tiền — vé đi %s là %d xu" % [stops[dest].name, fare], true)
		return
	_close_panel()
	trip = "wait"
	trip_route = opt[0]
	trip_from_s = float(opt[1])
	trip_to_s = float(opt[6])
	trip_to = dest
	var kind := String(opt[4])
	var L: float = routes[trip_route].length
	# the route's vehicle of that kind soonest to come by here
	var best: Dictionary = {}
	var bd := INF
	for a: Dictionary in agents:
		if a.kind != kind or int(a.route) != trip_route:
			continue
		var behind := fposmod(trip_from_s - float(a.s), L)
		if behind < bd:
			bd = behind
			best = a
	if best.is_empty():
		trip = ""
		return
	# far away: it comes round the bend out of sight instead of making the
	# player wait minutes (a xe ôm is always called close)
	var bring := 45.0 if kind == "moto" else 260.0
	if bd > bring:
		best.s = fposmod(trip_from_s - bring, L)
		best.speed = float(best.cruise) * 0.7
		best.yaw = NAN
		best.wait = 0.0
	best.next_stop = _stop_index_at(trip_route, trip_from_s)
	trip_bus = best
	game._toast(("Đã mua vé đi %s (%d xu). Xe buýt sắp tới…" if kind == "bus" else "Gọi xe ôm đi %s (%d xu). Bác xe ôm tới ngay…") % [stops[dest].name, fare], true)
	if game.audio != null:
		game.audio.play_sfx("coin", game.player)


func _stop_index_at(ri: int, s: float) -> int:
	var st: Array = routes[ri].stops
	for i in st.size():
		if absf(float(st[i].s) - s) < 0.5:
			return i
	return _next_stop_index(ri, s - 1.0)


func _trip_step(_delta: float) -> void:
	match trip:
		"wait":
			var bus := trip_bus
			if bus.is_empty():
				trip = ""
				return
			if absf(float(bus.s) - trip_from_s) <= 0.5 and float(bus.speed) < 0.3 and float(bus.wait) > 0.0:
				_board()
		"ride":
			# (the player is movement-locked on the bus, so E never reaches
			# SceneRebuilder._interact: read it here)
			if Input.is_action_just_pressed("act_interact"):
				_hurry()
			var bus2 := trip_bus
			if bus2.get("node") != null:
				var bn := bus2.node as Node3D
				if bus2.kind == "moto": # riding pillion, in view
					game.player.global_position = bn.global_transform * PILLION
					if game.player_visual != null:
						game.player_visual.rotation = Vector3(0.0, float(bus2.yaw), 0.0)
						game.heading_angle = float(bus2.yaw)
					if game.realism != null:
						game.realism.animate(game.player_rig, "Driving")
				else:
					game.player.global_position = bn.global_position + Vector3(0.0, 1.3, 0.0)
				game.player.velocity = Vector3.ZERO
			if absf(float(bus2.s) - trip_to_s) <= 0.5 and float(bus2.speed) < 0.3 and float(bus2.wait) > 0.0:
				_alight()


func _board() -> void:
	var bus := trip_bus
	bus.wait = 1.5
	bus.next_stop = _stop_index_at(trip_route, trip_to_s)
	trip = "ride"
	game.movement_locked = true
	game.player.visible = bus.kind == "moto"
	if bus.kind == "moto":
		bus.cruise0 = float(bus.cruise)
		bus.cruise = float(bus.cruise) * XE_OM_BOOST
	_saved_layers = Vector2i(game.player.collision_layer, game.player.collision_mask)
	game.player.collision_layer = 0
	game.player.collision_mask = 0
	if bus.get("hull") != null:
		(bus.hull as CollisionObject3D).collision_layer = 0 # the camera must not bump the bus we sit in
	game._toast(("Lên xe buýt đi %s · E để đi nhanh" if bus.kind == "bus" else "Ngồi sau xe ôm đi %s · bám chắc nhé! · E để đi nhanh") % stops[trip_to].name, true)
	if game.audio != null:
		game.audio.play_sfx("bus_horn" if bus.kind == "bus" else "moto_horn", bus.node)
	_honk(bus)


# E on the bus: the trip jumps ahead to the last stretch before the stop.
func _hurry() -> void:
	var bus := trip_bus
	var L: float = routes[trip_route].length
	var left := fposmod(trip_to_s - float(bus.s), L)
	if left < 90.0:
		return
	bus.s = fposmod(trip_to_s - 80.0, L)
	bus.yaw = NAN
	bus.wait = 0.0
	bus.next_stop = _stop_index_at(trip_route, trip_to_s)
	game.notify_teleport()
	game._toast("…ít phút sau", true)


func _alight() -> void:
	var bus := trip_bus
	bus.wait = 2.0 if bus.kind == "moto" else DWELL
	if bus.has("cruise0"):
		bus.cruise = float(bus.cruise0)
		bus.erase("cruise0")
	var si := trip_to
	var sp: Vector3 = stops[si].pos
	game.player.global_position = sp + Basis(Vector3.UP, float(stops[si].yaw)) * Vector3(0.0, 0.3, -1.4)
	game.player.visible = true
	game.player.collision_layer = _saved_layers.x
	game.player.collision_mask = _saved_layers.y
	game.movement_locked = false
	game.last_safe_pos = game.player.global_position
	if bus.get("hull") != null:
		(bus.hull as CollisionObject3D).collision_layer = CityLifeScript.Vehicles.VEHICLE_LAYER
	game.notify_teleport()
	game._toast("Đã tới %s" % stops[si].name, true)
	trip = ""
	trip_bus = {}


# The vehicle's own generated horn (Vehicles._horn: "bíp bíp"), from its body.
func _honk(a: Dictionary) -> void:
	if game.vehicles == null or a.get("node") == null:
		return
	var st = game.vehicles._horn("bus" if a.kind == "bus" else "moto")
	if st == null:
		return
	var sp := AudioStreamPlayer3D.new()
	sp.stream = st
	sp.unit_size = 8.0
	(a.node as Node3D).add_child(sp)
	sp.play()
	sp.finished.connect(sp.queue_free)

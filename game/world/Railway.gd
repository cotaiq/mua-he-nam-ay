extends Node
class_name Railway
# game/world/Railway.gd — the railway round the valley (rail pass,
# 2026-09-29): "thêm các tuyến đường xe tàu hỏa để đi khắp nơi, có đoàn tàu
# hỏa luôn chạy, có hành khách, và có thể mua vé để lên xe giống như xe buýt".
#
# tools/gen_world.py lays one single-track metre-gauge loop (3.9 km) round
# the core, 120 m outside the ring road, graded to 1.5 % and carved into the
# terrain like a road (cuttings, embankments, a bridge over the river), with
# five stations and a level crossing wherever a road crosses it
# (meta.rail: pts [x, z, formation y] every 2 m, stations, bridges,
# crossings). This node builds and runs it:
#   - the track: ballast, concrete sleepers, the two rails, in chunks with
#     draw ranges; a steel girder bridge over the river;
#   - the stations: platform with a yellow edge line, canopy, the yellow
#     colonial station building with its name, benches, lamps, a ticket
#     window;
#   - the level crossings: concrete crossing panels, red-and-white barrier
#     arms that come down (bell, flashing lights) while a train is near, a
#     keeper's hut; closed barriers stop road traffic (game.traffic);
#   - two trains (a D12E-style diesel and four coaches) running round
#     clockwise, stopping at every station; their footprints are in
#     game.traffic, so road vehicles wait at the crossings;
#   - passengers: people waiting on the platforms who board when a train
#     stops (and some who get off), seated passengers at the windows;
#   - the player's ticket: E at a station's ticket window, pick a station,
#     pay, board when the train stops, ride (E to hurry), get off there.

const TrainMeshes = preload("res://game/world/TrainMeshes.gd")
const MeshyFit = preload("res://game/world/MeshyFit.gd")
const TownMeshes = preload("res://game/world/TownMeshes.gd")
const VehicleRules = preload("res://game/life/vehicles/VehicleRules.gd")
const SIGN_FONT = preload("res://ui/fonts/Baloo2.ttf")

const GAUGE := 1.0
const RAIL_Y := 0.47 # rail top above the formation
const SLEEPER_STEP := 0.62
const CHUNK := 100.0
const BALLAST_TOP := 1.35 # half widths
const BALLAST_FOOT := 2.1
const BALLAST_H := 0.28
const PLATFORM_OFF := 1.62 # platform edge from the track centre (coach half width 1.42 + gap)
const PLATFORM_W := 4.6
const PLATFORM_H := 0.38 # platform top above the rail top
const N_TRAINS := 2
const N_COACHES := 4
const COUPLE_GAP := 0.9
const CRUISE := 16.0 # m/s (58 km/h)
const ACCEL := 0.45
const DECEL := 0.75
const DWELL := 24.0
const HEADWAY := 450.0 # m a train keeps from the one ahead
const GATE_NEAR := 260.0 # a crossing closes this far ahead of a train
const GATE_AFTER := 25.0 # ...and opens once the train's tail is this far past
const TRAFFIC_ID := 4000
const TICKET_R := 3.0
const BOARD_R := 30.0 # the player on the platform within this of the train boards it

var game
var ok := false
var meta: Dictionary = {}
var pts := PackedVector3Array() # centreline x, formation y, z
var cum := PackedFloat32Array()
var length := 0.0
var stations: Array = [] # {name, s, side, pos, ticket: Vector3, platform: [s0, s1], people: []}
var crossings: Array = [] # {s, pos, road_dir, width, arms: [Node3D], lights: [...], closed, bell}
var bridges: Array = []
var trains: Array = [] # {s (head), speed, state, next, dwell, cars: [{node, len, bogies...}]}
var mats := {}
var _rng := RandomNumberGenerator.new()
var _t := 0.0

# the player's trip: "" | "pick" | "wait" | "ride"
var trip := ""
var trip_from := -1
var trip_to := -1
var trip_train: Dictionary = {}
var panel: Control = null
var _pick: Array = []
var _saved_layers := Vector2i.ZERO


func setup(g) -> Railway:
	game = g
	name = "Railway"
	_rng.seed = 1991
	var wt = game.world_terrain
	if wt == null or not wt.ok:
		return self
	meta = wt.meta.get("rail", {})
	if meta.is_empty():
		return self
	for q: Array in meta.pts:
		pts.append(Vector3(float(q[0]), float(q[2]), float(q[1])))
	cum.append(0.0)
	for k in pts.size():
		var a := pts[k]
		var b := pts[(k + 1) % pts.size()]
		cum.append(cum[k] + Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)))
	length = cum[cum.size() - 1]
	ok = length > 100.0
	return self


func _ready() -> void:
	if not ok:
		return
	_make_mats()
	for b: Dictionary in meta.get("bridges", []):
		bridges.append({"s0": float(b.s0), "s1": float(b.s1), "y0": float(b.y0), "y1": float(b.y1)})
	_build_track()
	_build_bridges()
	for st: Dictionary in meta.get("stations", []):
		_build_station(st)
	for c: Dictionary in meta.get("crossings", []):
		_build_crossing(c)
	_spawn_trains()
	game.register_interactable(self)
	print("RAILWAY %.0f m, %d stations, %d crossings, %d bridges, %d trains" % [length, stations.size(), crossings.size(), bridges.size(), trains.size()])


# ------------------------------------------------------------ the line

# [position on the track centreline at rail-top height, unit tangent (3D)] at s.
func at(s: float) -> Array:
	s = fposmod(s, length)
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
	var t := clampf((s - cum[lo]) / maxf(cum[hi] - cum[lo], 0.0001), 0.0, 1.0)
	var p := a.lerp(b, t)
	p.y = _rail_y(s, p)
	return [p, (b - a).normalized()]


# Rail top height at s: the formation + RAIL_Y, but on a bridge the deck line.
func _rail_y(s: float, p: Vector3) -> float:
	for b: Dictionary in bridges:
		if s >= float(b.s0) and s <= float(b.s1):
			var t := (s - float(b.s0)) / maxf(float(b.s1) - float(b.s0), 1.0)
			return lerpf(float(b.y0), float(b.y1), t) + RAIL_Y + 0.35
	return p.y + RAIL_Y


func _right(t: Vector3) -> Vector3:
	return Vector3(-t.z, 0.0, t.x).normalized()


func _on_bridge(s: float) -> bool:
	for b: Dictionary in bridges:
		if s >= float(b.s0) - 2.0 and s <= float(b.s1) + 2.0:
			return true
	return false


func _crossing_at(s: float, pad: float) -> bool:
	for c: Dictionary in meta.get("crossings", []):
		var d := absf(fposmod(s - float(c.s) + length * 0.5, length) - length * 0.5)
		if d < float(c.width) * 0.5 + pad:
			return true
	return false


func _make_mats() -> void:
	var rl = game.realism if "realism" in game else null
	var surf := func(p: Dictionary, fallback: Color) -> Material:
		if rl != null and rl.has_method("_surface") and rl.albedo_layers != null:
			return rl._surface(p)
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.albedo_color = fallback
		return m
	mats.ballast = surf.call({"vertex": true, "top": 8, "side": 8, "tile": 0.45, "tint": 0.75, "normal": 1.8, "macro": 0.3, "grime": 0.4}, Color(0.5, 0.48, 0.45))
	mats.sleeper = surf.call({"vertex": true, "top": 6, "side": 6, "tile": 1.1, "tint": 0.8, "grime": 0.7, "normal": 1.1}, Color(0.6, 0.6, 0.58))
	mats.concrete = surf.call({"vertex": true, "top": 6, "side": 6, "tile": 2.0, "tint": 0.85, "grime": 0.6}, Color(0.65, 0.64, 0.6))
	mats.tiles = surf.call({"vertex": true, "top": 3, "side": 3, "tile": 1.6, "tint": 0.9, "grime": 0.5, "normal": 1.3, "slope": true}, Color(0.62, 0.28, 0.18))
	var rail := StandardMaterial3D.new()
	rail.vertex_color_use_as_albedo = true
	rail.vertex_color_is_srgb = true
	rail.metallic = 0.85
	rail.roughness = 0.38
	mats.rail = rail
	var steel := StandardMaterial3D.new()
	steel.vertex_color_use_as_albedo = true
	steel.vertex_color_is_srgb = true
	steel.metallic = 0.6
	steel.roughness = 0.55
	steel.cull_mode = BaseMaterial3D.CULL_DISABLED
	mats.steel = steel
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	paint.roughness = 0.5
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	mats.paint = paint
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.9, 0.1, 0.05)
	red.emission_enabled = true
	red.emission = Color(1.0, 0.12, 0.05)
	red.emission_energy_multiplier = 0.0
	mats.red_on = red


# ------------------------------------------------------------ oriented faces
# The realism materials are single-sided: Godot draws a triangle's front
# when it winds clockwise seen from the viewer. These put the front where
# it belongs whatever order the corners come in.

# A quad facing up.
static func _up(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	for tri: Array in [[a, b, c], [a, c, d]]:
		var p: Vector3 = tri[0]
		var q: Vector3 = tri[1]
		var r: Vector3 = tri[2]
		if (p - r).cross(p - q).dot(Vector3.UP) < 0.0:
			var t := q
			q = r
			r = t
		TrainMeshes._tri3(st, p, q, r, col)


# A quad facing `out` (a direction).
static func _face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, out: Vector3) -> void:
	for tri: Array in [[a, b, c], [a, c, d]]:
		var p: Vector3 = tri[0]
		var q: Vector3 = tri[1]
		var r: Vector3 = tri[2]
		if (r - p).cross(q - p).dot(out) < 0.0:
			var t := q
			q = r
			r = t
		TrainMeshes._tri3(st, p, q, r, col)


# An upright cylinder standing on `foot`, capped, with its own normals.
static func _pole(st: SurfaceTool, foot: Vector3, r: float, h: float, col: Color, seg: int) -> void:
	TrainMeshes._cyl(st, foot + Vector3(0, h * 0.5, 0), Vector3.UP, r, h, col, seg, true)


# ------------------------------------------------------------ track

func _build_track() -> void:
	var sleeper := _sleeper_mesh()
	var s := 0.0
	while s < length:
		var s1 := minf(s + CHUNK, length)
		var holder := Node3D.new()
		holder.name = "Track %d" % int(s)
		add_child(holder)
		var bal := SurfaceTool.new()
		bal.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rails := SurfaceTool.new()
		rails.begin(Mesh.PRIMITIVE_TRIANGLES)
		var xfs: Array = []
		var step := 2.0
		var u := s
		while u < s1 - 0.01:
			var v := minf(u + step, s1)
			var cross := _crossing_at(u, 1.0) or _crossing_at(v, 1.0)
			var bridge := _on_bridge(u) or _on_bridge(v)
			if not bridge:
				_ballast_seg(bal, u, v, cross)
			_rail_seg(rails, u, v)
			u = v
		var w := s
		while w < s1:
			if not _crossing_at(w, 0.5):
				var a := at(w)
				var p: Vector3 = a[0]
				var t: Vector3 = a[1]
				var yaw := atan2(t.x, t.z)
				var pitch := asin(clampf(t.y, -1.0, 1.0))
				var jitter := _rng.randf_range(-0.012, 0.012)
				xfs.append(Transform3D(Basis(Vector3.UP, yaw + jitter) * Basis(Vector3.RIGHT, -pitch), p - Vector3(0, 0.16, 0)))
			w += SLEEPER_STEP
		_mesh_into(holder, bal, mats.ballast, "Ballast", 1100.0)
		_mesh_into(holder, rails, mats.rail, "Rails", 420.0)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = sleeper
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, xfs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Sleepers"
		mmi.multimesh = mm
		mmi.material_override = mats.sleeper
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 220.0
		mmi.visibility_range_end_margin = 40.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		holder.add_child(mmi)
		s = s1


# A concrete monoblock sleeper: tapered ends, a waist, raised rail seats.
func _sleeper_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var col := Color(0.72, 0.7, 0.66)
	var L := 1.9
	var prof := [[-L * 0.5, 0.2, 0.1], [-L * 0.3, 0.26, 0.16], [0.0, 0.2, 0.12], [L * 0.3, 0.26, 0.16], [L * 0.5, 0.2, 0.1]] # x, width, height
	for i in prof.size() - 1:
		var a: Array = prof[i]
		var b: Array = prof[i + 1]
		var ax := float(a[0])
		var bx := float(b[0])
		var aw := float(a[1]) * 0.5
		var bw := float(b[1]) * 0.5
		var ah := float(a[2])
		var bh := float(b[2])
		_up(st, Vector3(ax, ah, -aw * 0.8), Vector3(bx, bh, -bw * 0.8), Vector3(bx, bh, bw * 0.8), Vector3(ax, ah, aw * 0.8), col)
		_face(st, Vector3(ax, 0, aw), Vector3(bx, 0, bw), Vector3(bx, bh, bw * 0.8), Vector3(ax, ah, aw * 0.8), col, Vector3(0, 0, 1))
		_face(st, Vector3(ax, 0, -aw), Vector3(ax, ah, -aw * 0.8), Vector3(bx, bh, -bw * 0.8), Vector3(bx, 0, -bw), col, Vector3(0, 0, -1))
	for e: float in [-1.0, 1.0]: # the end faces
		var a0: Array = prof[0] if e < 0 else prof[prof.size() - 1]
		var ex := float(a0[0])
		var ew := float(a0[1]) * 0.5
		var eh := float(a0[2])
		_face(st, Vector3(ex, 0, -ew), Vector3(ex, 0, ew), Vector3(ex, eh, ew * 0.8), Vector3(ex, eh, -ew * 0.8), col, Vector3(e, 0, 0))
	for x: float in [-GAUGE * 0.5, GAUGE * 0.5]: # rubber rail pads with the clips on top
		_up(st, Vector3(x - 0.1, 0.171, -0.09), Vector3(x + 0.1, 0.171, -0.09), Vector3(x + 0.1, 0.171, 0.09), Vector3(x - 0.1, 0.171, 0.09), Color(0.15, 0.15, 0.15))
	return st.commit()


# A ballast shoulder section between u and v: the top between the sleepers
# a little below their tops, the sloped flanks down to the formation. At a
# crossing the ballast is covered by the crossing panels (built there).
func _ballast_seg(st: SurfaceTool, u: float, v: float, cross: bool) -> void:
	if cross:
		return
	var au := at(u)
	var av := at(v)
	var pu: Vector3 = au[0]
	var pv: Vector3 = av[0]
	var ru := _right(au[1])
	var rv := _right(av[1])
	var fu := pu.y - RAIL_Y
	var fv := pv.y - RAIL_Y
	var top_u := fu + BALLAST_H
	var top_v := fv + BALLAST_H
	var col := Color(0.58, 0.56, 0.53)
	var cu := Vector3(pu.x, top_u, pu.z)
	var cv := Vector3(pv.x, top_v, pv.z)
	_up(st, cu - ru * BALLAST_TOP, cv - rv * BALLAST_TOP, cv + rv * BALLAST_TOP, cu + ru * BALLAST_TOP, col)
	for side: float in [1.0, -1.0]:
		var tu := cu + ru * BALLAST_TOP * side
		var tv := cv + rv * BALLAST_TOP * side
		var bu := Vector3(pu.x, fu - 0.12, pu.z) + ru * BALLAST_FOOT * side
		var bv := Vector3(pv.x, fv - 0.12, pv.z) + rv * BALLAST_FOOT * side
		_face(st, tu, tv, bv, bu, col.darkened(0.08), ru * side + Vector3(0, 0.5, 0))


# Two rails: a flat-bottomed profile (foot, web, head) swept from u to v.
func _rail_seg(st: SurfaceTool, u: float, v: float) -> void:
	var au := at(u)
	var av := at(v)
	var pu: Vector3 = au[0]
	var pv: Vector3 = av[0]
	var ru := _right(au[1])
	var rv := _right(av[1])
	# half profile, x from the rail's centre, y down from the top
	var prof := [[0.05, -0.12], [0.008, -0.1], [0.008, -0.04], [0.03, -0.03], [0.03, 0.0], [-0.03, 0.0], [-0.03, -0.03], [-0.008, -0.04], [-0.008, -0.1], [-0.05, -0.12]]
	for side: float in [1.0, -1.0]:
		var ou := pu + ru * GAUGE * 0.5 * side
		var ov := pv + rv * GAUGE * 0.5 * side
		for i in prof.size() - 1:
			var a: Array = prof[i]
			var b: Array = prof[i + 1]
			var head := float(a[1]) >= -0.001 and float(b[1]) >= -0.001
			var col := Color(0.82, 0.82, 0.84) if head else Color(0.4, 0.3, 0.24)
			var a0 := ou + ru * float(a[0]) + Vector3(0, float(a[1]), 0)
			var b0 := ou + ru * float(b[0]) + Vector3(0, float(b[1]), 0)
			var a1 := ov + rv * float(a[0]) + Vector3(0, float(a[1]), 0)
			var b1 := ov + rv * float(b[0]) + Vector3(0, float(b[1]), 0)
			TrainMeshes._quad(st, a0, b0, b1, a1, col)


func _mesh_into(holder: Node, st: SurfaceTool, mat: Material, nm: String, range_end: float) -> MeshInstance3D:
	var arrays := st.commit_to_arrays()
	if not arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array or (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
		return null
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = nm
	mi.mesh = mesh
	mi.material_override = mat
	mi.visibility_range_end = range_end
	mi.visibility_range_end_margin = 50.0
	if nm in ["Ballast", "Rails", "Platform line", "Crossing panels"]:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	holder.add_child(mi)
	return mi


# ------------------------------------------------------------ bridges

# A through girder bridge: two riveted plate girders either side of the
# track on concrete piers every ~20 m, a deck of sleepers on cross girders.
func _build_bridges() -> void:
	for b: Dictionary in bridges:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var sc := SurfaceTool.new()
		sc.begin(Mesh.PRIMITIVE_TRIANGLES)
		var s0 := float(b.s0)
		var s1 := float(b.s1)
		var u := s0
		var girder := Color(0.24, 0.3, 0.3)
		while u < s1 - 0.01:
			var v := minf(u + 2.0, s1)
			var au := at(u)
			var av := at(v)
			var pu: Vector3 = au[0]
			var pv: Vector3 = av[0]
			var ru := _right(au[1])
			var rv := _right(av[1])
			for side: float in [1.0, -1.0]:
				var gu := pu + ru * 1.55 * side
				var gv := pv + rv * 1.55 * side
				# web from below the deck to 1.4 m above the rails, flanges top and bottom
				TrainMeshes._quad(st, gu + Vector3(0, -0.9, 0), gv + Vector3(0, -0.9, 0), gv + Vector3(0, 1.4, 0), gu + Vector3(0, 1.4, 0), girder)
				TrainMeshes._quad(st, gu + Vector3(0, 1.4, 0) - ru * 0.2, gv + Vector3(0, 1.4, 0) - rv * 0.2, gv + Vector3(0, 1.4, 0) + rv * 0.2, gu + Vector3(0, 1.4, 0) + ru * 0.2, girder.darkened(0.1))
				TrainMeshes._quad(st, gu + Vector3(0, -0.9, 0) - ru * 0.2, gv + Vector3(0, -0.9, 0) - rv * 0.2, gv + Vector3(0, -0.9, 0) + rv * 0.2, gu + Vector3(0, -0.9, 0) + ru * 0.2, girder.darkened(0.1))
				# stiffeners every 2 m
				TrainMeshes._box(st, gu + Vector3(0, 0.25, 0) + ru * 0.08 * side, Vector3(0.05, 2.3, 0.05), girder.darkened(0.2))
			# cross girder + a walkway plank at the deck
			TrainMeshes._quad(st, pu + Vector3(0, -0.42, 0) - ru * 1.55, pu + Vector3(0, -0.42, 0) + ru * 1.55, pv + Vector3(0, -0.42, 0) + rv * 1.55, pv + Vector3(0, -0.42, 0) - rv * 1.55, Color(0.32, 0.26, 0.2))
			u = v
		# piers every ~20 m down to the river bed / ground
		var n := maxi(1, int((s1 - s0) / 20.0))
		for i in range(1, n):
			var sp := s0 + (s1 - s0) * float(i) / float(n)
			var a := at(sp)
			var p: Vector3 = a[0]
			var t: Vector3 = a[1]
			var ground: float = game._ground_height(p.x, p.z)
			var h := p.y - 1.0 - ground + 1.5
			var basis := Basis(Vector3.UP, atan2(t.x, t.z))
			TownMeshes._lbox(sc, Vector3(p.x, ground - 1.5, p.z), basis, Vector3(0, h * 0.5, 0), Vector3(4.2, h, 1.8), Color(0.62, 0.6, 0.56))
		st.generate_normals()
		_mesh_into(self, st, mats.steel, "Rail bridge girders", 1400.0)
		sc.generate_normals()
		var mi := _mesh_into(self, sc, TownMeshes.mat_facade(), "Rail bridge piers", 1400.0)
		# sleepers across the deck (the track mesh has no ballast here)
		var xfs: Array = []
		var w := s0
		while w < s1:
			var a2 := at(w)
			var t2: Vector3 = a2[1]
			xfs.append(Transform3D(Basis(Vector3.UP, atan2(t2.x, t2.z)), (a2[0] as Vector3) - Vector3(0, 0.16, 0)))
			w += 0.5
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _sleeper_mesh()
		mm.instance_count = xfs.size()
		for i in xfs.size():
			mm.set_instance_transform(i, xfs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = mats.sleeper
		add_child(mmi)
		# a deck to walk on
		var body := StaticBody3D.new()
		add_child(body)
		var mid := at((s0 + s1) * 0.5)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(3.0, 0.3, s1 - s0)
		cs.shape = box
		var tm: Vector3 = mid[1]
		cs.transform = Transform3D(Basis(Vector3.UP, atan2(tm.x, tm.z)), (mid[0] as Vector3) - Vector3(0, 0.3, 0))
		body.add_child(cs)


# ------------------------------------------------------------ stations

func _build_station(sd: Dictionary) -> void:
	var s_mid := float(sd.s)
	var side := float(sd.get("side", 1))
	var half := 60.0
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pl := SurfaceTool.new()
	pl.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mk := SurfaceTool.new()
	mk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var body := StaticBody3D.new()
	body.name = "Station " + String(sd.name)
	add_child(body)
	# the platform: a raised slab along the track, its edge 1.62 m from the
	# centre, a yellow safety line, a brick face towards the rails
	var u := s_mid - half
	var top_y := 0.0
	while u < s_mid + half - 0.01:
		var v := minf(u + 2.0, s_mid + half)
		var au := at(u)
		var av := at(v)
		var pu: Vector3 = au[0]
		var pv: Vector3 = av[0]
		var ru := _right(au[1]) * side
		var rv := _right(av[1]) * side
		var yu := pu.y + PLATFORM_H
		var yv := pv.y + PLATFORM_H
		top_y = maxf(top_y, yu)
		var eu := pu + ru * PLATFORM_OFF
		var ev := pv + rv * PLATFORM_OFF
		var ou := pu + ru * (PLATFORM_OFF + PLATFORM_W)
		var ov := pv + rv * (PLATFORM_OFF + PLATFORM_W)
		_up(pl, Vector3(eu.x, yu, eu.z), Vector3(ev.x, yv, ev.z), Vector3(ov.x, yv, ov.z), Vector3(ou.x, yu, ou.z), Color(0.74, 0.72, 0.68))
		_face(pl, Vector3(eu.x, yu, eu.z), Vector3(eu.x, pu.y - RAIL_Y - 0.1, eu.z), Vector3(ev.x, pv.y - RAIL_Y - 0.1, ev.z), Vector3(ev.x, yv, ev.z), Color(0.56, 0.36, 0.28), -ru)
		_face(pl, Vector3(ou.x, yu, ou.z), Vector3(ou.x, pu.y - RAIL_Y - 0.1, ou.z), Vector3(ov.x, pv.y - RAIL_Y - 0.1, ov.z), Vector3(ov.x, yv, ov.z), Color(0.6, 0.58, 0.55), ru)
		var lu := eu + ru * 0.35
		var lv := ev + rv * 0.35
		_up(mk, Vector3(lu.x, yu + 0.01, lu.z), Vector3(lv.x, yv + 0.01, lv.z), Vector3(lv.x + rv.x * 0.12, yv + 0.01, lv.z + rv.z * 0.12), Vector3(lu.x + ru.x * 0.12, yu + 0.01, lu.z + ru.z * 0.12), Color(0.95, 0.78, 0.1))
		u = v
	var am := at(s_mid)
	var pm: Vector3 = am[0]
	var tm: Vector3 = am[1]
	var rm := _right(tm) * side
	var yaw := atan2(tm.x, tm.z)
	var basis := Basis(Vector3.UP, yaw)
	# platform collision (a long box)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(PLATFORM_W, PLATFORM_H + RAIL_Y + 0.1, half * 2.0)
	cs.shape = box
	cs.transform = Transform3D(basis, pm + rm * (PLATFORM_OFF + PLATFORM_W * 0.5) + Vector3(0, PLATFORM_H - box.size.y * 0.5, 0))
	body.add_child(cs)
	# the canopy: columns down the middle, a pitched roof over 40 m
	var cz := -20.0
	var ctr := pm + rm * (PLATFORM_OFF + PLATFORM_W * 0.5)
	var floor_y := pm.y + PLATFORM_H
	var roof_col := Color(0.5, 0.2, 0.14)
	while cz <= 20.01:
		var cpos := ctr + tm * cz
		_pole(st, Vector3(cpos.x, floor_y, cpos.z), 0.09, 3.3, Color(0.3, 0.35, 0.3), 8)
		cz += 6.0
	var roof_c := Vector3(ctr.x, floor_y + 3.45, ctr.z)
	var cr := SurfaceTool.new()
	cr.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sgn: float in [1.0, -1.0]:
		var outer := roof_c + rm * 2.7 * sgn + Vector3(0, -0.45, 0)
		_face(cr, roof_c - tm * 21.0, roof_c + tm * 21.0, outer + tm * 21.0, outer - tm * 21.0, roof_col, rm * sgn * 0.3 + Vector3.UP)
		_face(st, roof_c - tm * 21.0 - Vector3(0, 0.06, 0), roof_c + tm * 21.0 - Vector3(0, 0.06, 0), outer + tm * 21.0 - Vector3(0, 0.06, 0), outer - tm * 21.0 - Vector3(0, 0.06, 0), Color(0.55, 0.5, 0.42), -Vector3.UP)
	cr.generate_normals()
	_mesh_into(self, cr, mats.tiles, "Station canopy roof", 900.0)
	# the station building behind the platform: two storeys in the middle,
	# single-storey wings, ochre plaster with white trim, a tiled hip roof
	var bctr := pm + rm * (PLATFORM_OFF + PLATFORM_W + 5.5)
	var by := floor_y
	var ochre := Color(0.86, 0.68, 0.3)
	var bst := SurfaceTool.new()
	bst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rst := SurfaceTool.new()
	rst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tst := SurfaceTool.new()
	tst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bb := Basis(Vector3.UP, yaw)
	for part: Array in [[0.0, 12.0, 8.5, 7.0], [-11.0, 10.0, 7.0, 4.0], [11.0, 10.0, 7.0, 4.0]]: # along, length, depth, height
		var c := bctr + tm * float(part[0])
		var L := float(part[1])
		var D := float(part[2])
		var H := float(part[3])
		TownMeshes._lbox(bst, Vector3(c.x, by, c.z), bb, Vector3(0, H * 0.5, 0), Vector3(D, H, L), ochre)
		TownMeshes._lbox(tst, Vector3(c.x, by, c.z), bb, Vector3(0, H - 0.15, 0), Vector3(D + 0.3, 0.3, L + 0.3), Color(0.95, 0.94, 0.9))
		TownMeshes._lbox(tst, Vector3(c.x, by, c.z), bb, Vector3(0, 0.3, 0), Vector3(D + 0.12, 0.6, L + 0.12), Color(0.55, 0.52, 0.48))
		_hip_roof(rst, Vector3(c.x, by + H, c.z), bb, D + 0.9, L + 0.9, 2.2 if H > 5.0 else 1.6, Color(0.62, 0.28, 0.18))
		# windows and doors on the platform face (green shutters) and the far face
		var n_win := int(L / 2.4)
		for i in n_win:
			var zz := -L * 0.5 + (float(i) + 0.5) * L / n_win
			for face: float in [-1.0, 1.0]:
				var fx := (D * 0.5 + 0.02) * face * side * -1.0
				var is_door := (i == n_win / 2) and absf(float(part[0])) < 0.1
				var hgt := 2.4 if is_door else 1.5
				var y0 := 0.05 if is_door else 1.1
				TownMeshes._lbox(tst, Vector3(c.x, by, c.z), bb, Vector3(fx, y0 + hgt * 0.5, zz), Vector3(0.06, hgt + 0.2, 1.35), Color(0.95, 0.94, 0.9))
				TownMeshes._lbox(tst, Vector3(c.x, by, c.z), bb, Vector3(fx + 0.02 * face * side * -1.0, y0 + hgt * 0.5, zz), Vector3(0.05, hgt, 1.05), Color(0.16, 0.36, 0.26) if not is_door else Color(0.35, 0.22, 0.14))
				if H > 5.0:
					TownMeshes._lbox(tst, Vector3(c.x, by, c.z), bb, Vector3(fx, 4.4, zz), Vector3(0.06, 1.5, 1.2), Color(0.95, 0.94, 0.9))
					TownMeshes._lbox(tst, Vector3(c.x, by, c.z), bb, Vector3(fx + 0.02 * face * side * -1.0, 4.4, zz), Vector3(0.05, 1.3, 0.95), Color(0.16, 0.36, 0.26))
		var bcs := CollisionShape3D.new()
		var bbox := BoxShape3D.new()
		bbox.size = Vector3(D, H, L)
		bcs.shape = bbox
		bcs.transform = Transform3D(bb, Vector3(c.x, by + H * 0.5, c.z))
		body.add_child(bcs)
	bst.generate_normals()
	rst.generate_normals()
	tst.generate_normals()
	for pair: Array in [[bst, TownMeshes.mat_facade(), "Station walls"], [rst, mats.tiles, "Station roof"], [tst, TownMeshes.mat_trim(), "Station trim"]]:
		_mesh_into(self, pair[0], pair[1], pair[2], 1300.0)
	st.generate_normals()
	_mesh_into(self, st, mats.paint, "Station canopy", 900.0)
	_mesh_into(self, pl, mats.concrete, "Platform", 1100.0)
	_mesh_into(self, mk, mats.paint, "Platform line", 250.0)
	# the name: on the building's platform face and at both platform ends
	var face_yaw := atan2(-rm.x, -rm.z) # Label3D reads from its +Z: towards the track
	for spec: Array in [[bctr - rm * 4.3 + Vector3(0, 6.2, 0), 0.02, 0.0], [ctr + tm * 55.0 + Vector3(0, 2.3, 0) - rm * 0.05, 0.0055, 0.0], [ctr - tm * 55.0 + Vector3(0, 2.3, 0) - rm * 0.05, 0.0055, 0.0],
			[ctr + tm * 55.0 + Vector3(0, 2.3, 0) + rm * 0.05, 0.0055, PI], [ctr - tm * 55.0 + Vector3(0, 2.3, 0) + rm * 0.05, 0.0055, PI]]:
		var lab := Label3D.new()
		lab.text = String(sd.name).to_upper()
		lab.font = SIGN_FONT
		lab.font_size = 96
		lab.pixel_size = float(spec[1])
		lab.outline_size = 14
		lab.modulate = Color(0.12, 0.2, 0.45) if spec[1] == 0.02 else Color(1, 1, 1)
		lab.outline_modulate = Color(1, 1, 1, 0.9) if spec[1] == 0.02 else Color(0.08, 0.2, 0.45)
		lab.position = spec[0]
		lab.rotation = Vector3(0, face_yaw + float(spec[2]), 0)
		lab.double_sided = false
		lab.visibility_range_end = 220.0
		add_child(lab)
	# the end name boards on posts, benches, lamps along the platform
	var ps := SurfaceTool.new()
	ps.begin(Mesh.PRIMITIVE_TRIANGLES)
	for e: float in [55.0, -55.0]:
		var bp := ctr + tm * e
		for dz: float in [-1.2, 1.2]:
			_pole(ps, Vector3(bp.x, floor_y, bp.z) + tm * dz, 0.05, 2.6, Color(0.3, 0.3, 0.3), 6)
		TownMeshes._lbox(ps, Vector3(bp.x, floor_y, bp.z), bb, Vector3(0, 2.3, 0), Vector3(0.08, 0.6, 2.8), Color(0.08, 0.2, 0.45))
	var k := -45.0
	while k <= 45.0:
		var lp := ctr + tm * k + rm * 1.4
		_pole(ps, Vector3(lp.x, floor_y, lp.z), 0.06, 4.2, Color(0.22, 0.25, 0.22), 6)
		TownMeshes._lbox(ps, Vector3(lp.x, floor_y, lp.z), bb, Vector3(0, 4.25, 0), Vector3(0.5, 0.2, 0.5), Color(0.22, 0.25, 0.22))
		if absf(k) > 22.0 and int(k) % 30 == 0:
			var bp2 := ctr + tm * (k + 3.0) + rm * 1.6
			TownMeshes._lbox(ps, Vector3(bp2.x, floor_y, bp2.z), bb, Vector3(0, 0.45, 0), Vector3(0.45, 0.07, 1.8), Color(0.5, 0.33, 0.2))
			TownMeshes._lbox(ps, Vector3(bp2.x, floor_y, bp2.z), bb, Vector3(0.2, 0.75, 0), Vector3(0.05, 0.55, 1.8), Color(0.5, 0.33, 0.2))
		k += 15.0
	ps.generate_normals()
	_mesh_into(self, ps, mats.paint, "Platform furniture", 400.0)
	# the ticket window: on the building's platform face, by the door
	var ticket := bctr - rm * 4.4 + tm * 2.2
	var tlab := Label3D.new()
	tlab.text = "BÁN VÉ"
	tlab.font = SIGN_FONT
	tlab.font_size = 64
	tlab.pixel_size = 0.008
	tlab.outline_size = 10
	tlab.modulate = Color(1, 0.95, 0.7)
	tlab.outline_modulate = Color(0.3, 0.1, 0.05)
	tlab.position = ticket + Vector3(0, floor_y - ticket.y + 2.55, 0)
	tlab.rotation = Vector3(0, face_yaw, 0)
	tlab.visibility_range_end = 40.0
	add_child(tlab)
	stations.append({"name": String(sd.name), "s": s_mid, "side": side, "pos": Vector3(ctr.x, floor_y, ctr.z),
		"ticket": Vector3(ticket.x, floor_y, ticket.z), "platform": [s_mid - half, s_mid + half], "people": [], "built_people": false})


func _hip_roof(st: SurfaceTool, base: Vector3, basis: Basis, w: float, l: float, h: float, col: Color) -> void:
	var hw := w * 0.5
	var hl := l * 0.5
	var ridge := maxf(hl - hw, 0.2)
	var c := [basis * Vector3(-hw, 0, -hl), basis * Vector3(hw, 0, -hl), basis * Vector3(hw, 0, hl), basis * Vector3(-hw, 0, hl)]
	var r0 := basis * Vector3(0, h, -ridge)
	var r1 := basis * Vector3(0, h, ridge)
	for i in 4:
		c[i] += base
	r0 += base
	r1 += base
	var mid := base + Vector3(0, h * 0.3, 0)
	_tri_out(st, c[0], c[1], r0, col, mid)
	_tri_out(st, c[2], c[3], r1, col, mid)
	_tri_out(st, c[1], c[2], r1, col, mid)
	_tri_out(st, c[1], r1, r0, col, mid)
	_tri_out(st, c[3], c[0], r0, col, mid)
	_tri_out(st, c[3], r0, r1, col, mid)


# A triangle wound clockwise seen from outside (away from `inside`), for the
# single-sided building materials.
func _tri_out(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, col: Color, inside: Vector3) -> void:
	var n := (c - a).cross(b - a)
	var centre := (a + b + c) / 3.0
	if n.dot(centre - inside) < 0.0:
		var tmp := b
		b = c
		c = tmp
	TrainMeshes._tri3(st, a, b, c, col)


# ------------------------------------------------------------ level crossings

func _build_crossing(cd: Dictionary) -> void:
	var s := float(cd.s)
	var a := at(s)
	var p: Vector3 = a[0]
	var t: Vector3 = a[1]
	var rd := Vector3(float(cd.road_dir[0]), 0.0, float(cd.road_dir[1])).normalized()
	var road_w := float(cd.width)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := _right(t)
	var form_y := p.y - RAIL_Y
	# concrete crossing panels flush with the rail tops across the road's
	# width, and short ramps up from the road either side
	var half_len := road_w * 0.5 + 1.0
	for side: float in [-1.0, 1.0]:
		for k in 3:
			var x0: float = [-1.9, -0.44, 0.56][k]
			var x1: float = [-0.56, 0.44, 1.9][k]
			var c0 := p + r * x0
			var c1 := p + r * x1
			var y := p.y - 0.005
			_up(st, Vector3(c0.x, y, c0.z) + t * half_len * side, Vector3(c1.x, y, c1.z) + t * half_len * side, Vector3(c1.x, y, c1.z), Vector3(c0.x, y, c0.z), Color(0.62, 0.61, 0.58))
		var e0 := p + r * 1.9 * side
		var e1 := p + r * 4.2 * side
		_up(st, Vector3(e0.x, p.y - 0.005, e0.z) - t * half_len, Vector3(e0.x, p.y - 0.005, e0.z) + t * half_len, Vector3(e1.x, form_y + 0.08, e1.z) + t * half_len, Vector3(e1.x, form_y + 0.08, e1.z) - t * half_len, Color(0.2, 0.2, 0.21))
	st.generate_normals()
	_mesh_into(self, st, mats.concrete, "Crossing panels", 400.0)
	# a barrier each side of the track on the road's right-hand side
	var arms: Array = []
	var lights: Array = []
	var gates: Array = []
	for side: float in [-1.0, 1.0]:
		var approach := -rd * side # the way traffic comes from on this side
		var road_right := Vector3(-approach.z, 0, approach.x).normalized() * -1.0
		var post := p + approach * 5.5 + road_right * (road_w * 0.5 + 0.9)
		var gy: float = game._ground_height(post.x, post.z)
		var holder := Node3D.new()
		holder.name = "Barrier"
		add_child(holder)
		holder.global_position = Vector3(post.x, gy, post.z)
		holder.rotation.y = atan2(-road_right.x, -road_right.z)
		var ps := SurfaceTool.new()
		ps.begin(Mesh.PRIMITIVE_TRIANGLES)
		_pole(ps, Vector3.ZERO, 0.12, 1.1, Color(0.9, 0.9, 0.88), 10)
		TrainMeshes._box(ps, Vector3(0, 1.0, 0), Vector3(0.36, 0.5, 0.3), Color(0.2, 0.2, 0.2))
		# warning post with a crossbuck and two red lamps, facing the traffic
		_pole(ps, Vector3(0.9, 0, -0.1), 0.05, 3.0, Color(0.9, 0.9, 0.9), 8)
		ps.generate_normals()
		var pm := MeshInstance3D.new()
		pm.mesh = ps.commit()
		pm.material_override = mats.paint
		holder.add_child(pm)
		var cb := Label3D.new()
		cb.text = "✕"
		cb.font_size = 120
		cb.pixel_size = 0.009
		cb.modulate = Color(0.9, 0.1, 0.1)
		cb.outline_size = 18
		cb.outline_modulate = Color(1, 1, 1)
		cb.position = Vector3(0.9, 2.8, -0.08)
		cb.rotation.y = PI * 0.5
		holder.add_child(cb)
		for lx: float in [-0.18, 0.18]:
			var lamp := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.1
			sm.height = 0.2
			lamp.mesh = sm
			lamp.material_override = (mats.red_on as StandardMaterial3D).duplicate()
			lamp.position = Vector3(0.9 - 0.03, 2.2, -0.1 + lx)
			holder.add_child(lamp)
			lights.append(lamp)
		# the arm: a red-and-white striped boom pivoting up
		var arm := Node3D.new()
		arm.position = Vector3(0, 1.05, 0)
		holder.add_child(arm)
		var ast := SurfaceTool.new()
		ast.begin(Mesh.PRIMITIVE_TRIANGLES)
		var alen := road_w * 0.5 + 0.6
		var n_band := int(alen / 0.6)
		for i in n_band:
			TrainMeshes._box(ast, Vector3(0, 0, -0.2 - (float(i) + 0.5) * alen / n_band), Vector3(0.09, 0.1, alen / n_band), Color(0.85, 0.1, 0.08) if i % 2 == 0 else Color(0.95, 0.95, 0.95))
		var am := MeshInstance3D.new()
		am.mesh = ast.commit()
		am.material_override = mats.paint
		arm.add_child(am)
		arm.rotation.x = deg_to_rad(85.0) # raised
		arms.append(arm)
		# where the closed arm blocks the road (for game.traffic)
		gates.append({"centre": Vector2(post.x, post.z) - Vector2(road_right.x, road_right.z) * (alen * 0.5 + 0.2), "yaw": atan2(road_right.x, road_right.z), "half_len": alen * 0.5})
	# the keeper's hut
	var hut := SurfaceTool.new()
	hut.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hp := p + t * (road_w * 0.5 + 4.0) * (1.0 if (t.dot(rd) >= 0.0) else -1.0) + r * 3.5
	var hy: float = game._ground_height(hp.x, hp.z)
	TownMeshes._lbox(hut, Vector3(hp.x, hy, hp.z), Basis(Vector3.UP, atan2(rd.x, rd.z)), Vector3(0, 1.2, 0), Vector3(2.2, 2.4, 2.2), Color(0.86, 0.68, 0.3))
	var hut_roof := SurfaceTool.new()
	hut_roof.begin(Mesh.PRIMITIVE_TRIANGLES)
	_hip_roof(hut_roof, Vector3(hp.x, hy + 2.4, hp.z), Basis(Vector3.UP, atan2(rd.x, rd.z)), 2.8, 2.8, 1.0, Color(0.62, 0.28, 0.18))
	hut.generate_normals()
	hut_roof.generate_normals()
	_mesh_into(self, hut, TownMeshes.mat_facade(), "Crossing keeper hut", 500.0)
	_mesh_into(self, hut_roof, mats.tiles, "Crossing keeper hut roof", 500.0)
	var bell := AudioStreamPlayer3D.new()
	bell.stream = _bell_stream()
	bell.unit_size = 10.0
	bell.max_distance = 120.0
	add_child(bell)
	bell.global_position = p + Vector3(0, 2.5, 0)
	crossings.append({"s": s, "pos": p, "arms": arms, "lights": lights, "gates": gates, "closed": 0.0, "want": false, "bell": bell, "id": crossings.size()})


# A crossing bell: a bright struck tone, ringing twice a second.
func _bell_stream() -> AudioStreamWAV:
	var rate := 22050
	var data := PackedByteArray()
	var n := int(rate * 0.5)
	for i in n:
		var tt := float(i) / rate
		var env := exp(-tt * 9.0)
		var x := (sin(TAU * 1180.0 * tt) * 0.6 + sin(TAU * 2950.0 * tt) * 0.25 + sin(TAU * 4400.0 * tt) * 0.1) * env
		var v := int(clampf(x * 0.5, -1.0, 1.0) * 32000.0)
		data.append(v & 0xFF)
		data.append((v >> 8) & 0xFF)
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.data = data
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = n
	return s


# ------------------------------------------------------------ trains

func _spawn_trains() -> void:
	var loco: Dictionary = TrainMeshes.loco()
	var coach: Dictionary = TrainMeshes.coach()
	var tm: Dictionary = TrainMeshes.mats()
	for ti in N_TRAINS:
		var root := Node3D.new()
		root.name = "Train %d" % ti
		add_child(root)
		var cars: Array = []
		var offset := 0.0
		for ci in N_COACHES + 1:
			var is_loco := ci == 0
			var kit: Dictionary = loco if is_loco else coach
			var clen := TrainMeshes.LOCO_LEN if is_loco else TrainMeshes.COACH_LEN
			var car := Node3D.new()
			car.name = "Loco" if is_loco else "Coach %d" % ci
			root.add_child(car)
			# the Meshy body (tools/meshy_assets.py) is what is seen; the procedural
			# body stays for the coach the child rides in (its windows, seats and
			# passengers: _show_inside)
			var shell_name := "train_loco" if is_loco else ("train_coach_a" if ci % 2 == 1 else "train_coach_b")
			var shell: MeshInstance3D = MeshyFit.instance(shell_name)
			var proc: Array = []
			for part: Array in [["body", tm.paint], ["glass", tm.glass], ["steel", tm.steel], ["inside", tm.inside], ["lamps", tm.lamp]]:
				if not kit.has(part[0]):
					continue
				var mi := MeshInstance3D.new()
				mi.mesh = kit[part[0]]
				mi.material_override = part[1]
				mi.visibility_range_end = {"body": 1600.0, "steel": 380.0, "glass": 500.0}.get(part[0], 160.0)
				if part[0] != "body":
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.visible = shell == null
				car.add_child(mi)
				proc.append(mi)
			# past TRAIN_NEAR the decimated shell (its bogies drawn in) takes over
			var far_lods := shell != null and MeshyFit.add_lods(shell_name, car, TRAIN_NEAR, TRAIN_MID)
			if shell != null:
				shell.visibility_range_end = TRAIN_NEAR if far_lods else 1600.0
				shell.visibility_range_end_margin = 5.0 if far_lods else 0.0
				shell.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
				car.add_child(shell)
			var spacing := TrainMeshes.BOGIE_SPACING_LOCO if is_loco else TrainMeshes.BOGIE_SPACING_COACH
			var bkit: Dictionary = TrainMeshes.bogie(is_loco)
			var bogies: Array = []
			var pieces: Array = MeshyFit.fitted(shell_name).get("pieces", []) if shell != null else []
			for bz: float in [spacing * 0.5, -spacing * 0.5]:
				var bn := Node3D.new()
				add_child(bn)
				# the Meshy body's own bogie (cut out of it, MeshyFit pieces), turning on
				# the track like the procedural one; its wheels are solid discs, so no spin
				var piece: Dictionary = _piece_for(pieces, bz)
				if not piece.is_empty():
					var pmi := MeshInstance3D.new()
					pmi.mesh = piece.mesh
					pmi.position = Vector3(0, (piece.centre as Vector3).y, 0)
					pmi.visibility_range_end = TRAIN_NEAR if far_lods else 300.0
					pmi.set_meta("realism_keep", true)
					bn.add_child(pmi)
					bogies.append({"node": bn, "z": bz, "wheels": []})
					continue
				var fmi := MeshInstance3D.new()
				fmi.mesh = bkit.frame
				fmi.material_override = tm.steel
				fmi.visibility_range_end = 300.0
				fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				bn.add_child(fmi)
				var wheels: Array = []
				for az: float in bkit.axles:
					var wmi := MeshInstance3D.new()
					wmi.mesh = bkit.wheelset
					wmi.material_override = tm.steel
					wmi.position = Vector3(0, TrainMeshes.WHEEL_R, az)
					wmi.visibility_range_end = 220.0
					wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					bn.add_child(wmi)
					wheels.append(wmi)
				bogies.append({"node": bn, "z": bz, "wheels": wheels})
			var hull := AnimatableBody3D.new()
			hull.sync_to_physics = false
			hull.collision_layer = preload("res://game/life/vehicles/Vehicles.gd").VEHICLE_LAYER
			hull.collision_mask = 0
			for hb: Array in _hull_of(shell_name if shell != null else "", clen, spacing, bkit):
				var cs := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = hb[1]
				cs.shape = box
				cs.position = hb[0]
				hull.add_child(cs)
			add_child(hull)
			cars.append({"node": car, "len": clen, "offset": offset, "bogies": bogies, "spacing": spacing, "hull": hull, "loco": is_loco, "seats": kit.get("seats", []), "people": [], "built_people": false, "shell": shell, "proc": proc})
			offset += clen + COUPLE_GAP
		var head_light := SpotLight3D.new()
		head_light.spot_range = 90.0
		head_light.spot_angle = 22.0
		head_light.light_energy = 0.0
		head_light.light_color = Color(1.0, 0.93, 0.78)
		(cars[0].node as Node3D).add_child(head_light)
		head_light.position = (loco.heads[0] as Vector3) + Vector3(0, 0, 0.3)
		var engine := AudioStreamPlayer3D.new()
		engine.unit_size = 14.0
		engine.max_distance = 400.0
		(cars[0].node as Node3D).add_child(engine)
		trains.append({"root": root, "cars": cars, "s": length * float(ti) / N_TRAINS + 30.0, "speed": 0.0, "state": "run", "dwell": 0.0,
			"next": 0, "total": offset - COUPLE_GAP, "light": head_light, "engine": engine, "horn_t": 0.0, "clack": 0.0})
	for tr: Dictionary in trains:
		tr.next = _next_station(float(tr.s))
		_place_train(tr, 0.0)


const TRAIN_NEAR := 90.0 # m: the full Meshy shell and its own bogies; then MeshyFit.add_lods
const TRAIN_MID := 260.0


# The car's collider boxes ([centre, size], car-local): the Meshy body's own
# slices (MeshyFit.hull_boxes: the cab, the hoods, the roof line) plus a solid
# box over each bogie (the Meshy bogies are cut away and the body sits on the
# game's turning bogies, so nothing can be walked through under the frame);
# without the model, the old single box.
func _hull_of(shell_name: String, clen: float, spacing: float, bkit: Dictionary) -> Array:
	if shell_name == "":
		return [[Vector3(0, 2.0, 0), Vector3(2.8, 3.4, clen - 0.4)]]
	var out: Array = MeshyFit.hull_boxes(shell_name, 10, 3)
	var axles: Array = bkit.axles
	var blen := absf(float(axles[1]) - float(axles[0])) + TrainMeshes.WHEEL_R * 2.0 + 0.3
	for bz: float in [spacing * 0.5, -spacing * 0.5]:
		out.append([Vector3(0, 0.62, bz), Vector3(TrainMeshes.GAUGE + 0.7, 1.24, blen)])
	return out


# The cut-out bogie nearest a bogie's place (front: centre z > 0), {} for none.
func _piece_for(pieces: Array, bz: float) -> Dictionary:
	for pc in pieces:
		if pc is Dictionary and not (pc as Dictionary).is_empty() and signf((pc.centre as Vector3).z) == signf(bz):
			return pc
	return {}


# The coach the child rides in shows the procedural body (windows, seats, the
# other passengers) instead of the Meshy shell, whose inside is solid.
func _show_inside(car: Dictionary, inside: bool) -> void:
	if car.get("shell") == null:
		return
	(car.shell as Node3D).visible = not inside
	for mi: Node3D in car.proc:
		mi.visible = inside


func _ride_car(tr: Dictionary) -> Dictionary:
	return tr.cars[2] if (tr.cars as Array).size() > 2 else tr.cars[1]


# The next station a train's head reaches (its stop point: the train
# centred on the platform).
func _next_station(s: float) -> int:
	var best := 0
	var bd := INF
	for i in stations.size():
		var d := fposmod(_stop_s(i, trains[0].total if not trains.is_empty() else 100.0) - s, length)
		if d > 1.0 and d < bd:
			bd = d
			best = i
	return best


func _stop_s(si: int, total: float) -> float:
	return fposmod(float(stations[si].s) + total * 0.5, length)


var update_usec := 0 # the last tick's cost (perf probes)


# Kinematic only (no bodies to slide): once per drawn frame, not once per
# physics tick (at 20 fps a frame ran 3-8 ticks of every vehicle).
func _process(delta: float) -> void:
	if not ok or game == null or game.player == null:
		return
	delta = minf(delta, 0.1)
	var t0 := Time.get_ticks_usec()
	_t += delta
	for ti in trains.size():
		_run_train(ti, delta)
	_gates(delta)
	_trip_step()
	_passengers(delta)
	update_usec = Time.get_ticks_usec() - t0


func _run_train(ti: int, delta: float) -> void:
	var tr: Dictionary = trains[ti]
	var total: float = tr.total
	var stop := _stop_s(int(tr.next), total)
	var to_stop := fposmod(stop - float(tr.s), length)
	var target := CRUISE
	match String(tr.state):
		"dwell":
			tr.dwell = float(tr.dwell) - delta
			target = 0.0
			var hold: bool = trip == "wait" and trip_train == tr and int(tr.next) == trip_from and _player_on_platform(trip_from)
			if float(tr.dwell) <= 0.0 and not hold:
				tr.state = "run"
				tr.next = (int(tr.next) + 1) % stations.size()
				_horn(tr, 1)
				_depart_people(int(tr.next) - 1 if int(tr.next) > 0 else stations.size() - 1)
		_:
			target = minf(target, sqrt(2.0 * DECEL * maxf(to_stop - 0.5, 0.0)))
			if to_stop < 0.6 and float(tr.speed) < 1.0:
				tr.s = stop
				tr.speed = 0.0
				tr.state = "dwell"
				tr.dwell = DWELL
				_arrive_people(int(tr.next), tr)
	# keep the headway to the train ahead (single track, same direction)
	for o: Dictionary in trains:
		if o == tr:
			continue
		var gap := fposmod(float(o.s) - float(o.total) - float(tr.s), length)
		if gap < HEADWAY:
			target = minf(target, sqrt(2.0 * DECEL * maxf(gap - 80.0, 0.0)))
	var acc := ACCEL if target > float(tr.speed) else DECEL
	tr.speed = move_toward(float(tr.speed), target, acc * delta)
	if String(tr.state) != "dwell":
		tr.s = fposmod(float(tr.s) + float(tr.speed) * delta, length)
	_place_train(tr, delta)
	# the horn before a crossing, the clatter over the rail joints
	for c: Dictionary in crossings:
		var ahead := fposmod(float(c.s) - float(tr.s), length)
		if ahead < 140.0 and ahead > 120.0 and float(tr.horn_t) < _t - 6.0 and float(tr.speed) > 5.0:
			_horn(tr, 2)
	_sounds(tr, delta)


func _place_train(tr: Dictionary, delta: float) -> void:
	var pp: Vector3 = game.player.global_position if game.player != null else Vector3.ZERO
	var head := float(tr.s)
	var near := (at(head)[0] as Vector3).distance_to(pp) < 1800.0
	(tr.root as Node3D).visible = near
	for ci in (tr.cars as Array).size():
		var car: Dictionary = tr.cars[ci]
		var mid := head - float(car.offset) - float(car.len) * 0.5
		var sf := mid + float(car.spacing) * 0.5
		var sr := mid - float(car.spacing) * 0.5
		var af := at(sf)
		var ar := at(sr)
		var pf: Vector3 = af[0]
		var pr: Vector3 = ar[0]
		var fwd := (pf - pr).normalized()
		var basis := Basis.looking_at(-fwd, Vector3.UP)
		var centre := (pf + pr) * 0.5
		var node: Node3D = car.node
		node.global_transform = Transform3D(basis, centre)
		(car.hull as Node3D).global_transform = node.global_transform
		# bogies turn with the track under them, wheels roll
		var spin := float(tr.speed) * delta / TrainMeshes.WHEEL_R
		for bg: Dictionary in car.bogies:
			var ab := at(mid + float(bg.z))
			var tb: Vector3 = ab[1]
			(bg.node as Node3D).global_transform = Transform3D(Basis.looking_at(-tb, Vector3.UP), ab[0] as Vector3)
			(bg.node as Node3D).visible = near
			for w: MeshInstance3D in bg.wheels:
				w.rotate_object_local(Vector3.RIGHT, spin)
		if near:
			game.traffic.put(TRAFFIC_ID + int(trains.find(tr)) * 10 + ci, "rail", Vector2(centre.x, centre.z), atan2(fwd.x, fwd.z), 1.45, float(car.len) * 0.5)
	var nb: float = game.realism.night_blend if game.realism != null and game.realism.get("night_blend") != null else (1.0 if game.night else 0.0)
	(tr.light as SpotLight3D).light_energy = float(nb) * 6.0
	(TrainMeshes.mats().lamp as StandardMaterial3D).emission_energy_multiplier = 0.4 + float(nb) * 4.0


func _horn(tr: Dictionary, blasts: int) -> void:
	tr.horn_t = _t
	var loco_node: Node3D = tr.cars[0].node
	if loco_node.global_position.distance_to(game.player.global_position) > 900.0:
		return
	if not _cache_horn.has(blasts):
		var pattern: Array = [[0.9, 0.25], [1.4, 0.0]] if blasts == 2 else [[1.1, 0.0]]
		_cache_horn[blasts] = preload("res://game/life/vehicles/Vehicles.gd").make_horn(196.0, 247.0, pattern)
	var sp := AudioStreamPlayer3D.new()
	sp.stream = _cache_horn[blasts]
	sp.unit_size = 30.0
	sp.max_distance = 1200.0
	loco_node.add_child(sp)
	sp.position = Vector3(0, 4.0, 5.0)
	sp.play()
	sp.finished.connect(sp.queue_free)


var _cache_horn := {}
var _clack_stream: AudioStreamWAV


func _sounds(tr: Dictionary, delta: float) -> void:
	var loco_node: Node3D = tr.cars[0].node
	var d := loco_node.global_position.distance_to(game.player.global_position)
	var eng: AudioStreamPlayer3D = tr.engine
	if d < 400.0:
		if game.audio != null and not eng.playing:
			var st = game.audio._get_stream("truck_engine_loop") if game.audio.has_method("_get_stream") else null
			if st != null:
				eng.stream = st
				eng.pitch_scale = 0.62
				eng.play()
		eng.volume_db = -4.0 + clampf(float(tr.speed) / CRUISE, 0.0, 1.0) * 5.0
	elif eng.playing:
		eng.stop()
	# rail joints every 12.5 m: each bogie clacks as it passes one
	if d < 250.0 and float(tr.speed) > 1.0:
		tr.clack = float(tr.clack) + float(tr.speed) * delta
		if float(tr.clack) >= 12.5:
			tr.clack = 0.0
			if _clack_stream == null:
				_clack_stream = _make_clack()
			for ci in [0, 2, 4]:
				if ci >= (tr.cars as Array).size():
					continue
				var sp := AudioStreamPlayer3D.new()
				sp.stream = _clack_stream
				sp.unit_size = 8.0
				sp.volume_db = -6.0
				(tr.cars[ci].node as Node3D).add_child(sp)
				sp.play()
				sp.finished.connect(sp.queue_free)


func _make_clack() -> AudioStreamWAV:
	var rate := 22050
	var data := PackedByteArray()
	for hit in 2:
		for i in int(rate * 0.09):
			var tt := float(i) / rate
			var env := exp(-tt * 45.0)
			var x := (_rng.randf_range(-1.0, 1.0) * 0.5 + sin(TAU * 180.0 * tt) * 0.5) * env
			var v := int(clampf(x * 0.6, -1.0, 1.0) * 32000.0)
			data.append(v & 0xFF)
			data.append((v >> 8) & 0xFF)
		for i in int(rate * 0.07):
			data.append(0)
			data.append(0)
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.data = data
	return s


# ------------------------------------------------------------ crossing gates

func _gates(delta: float) -> void:
	for c: Dictionary in crossings:
		var want := false
		for tr: Dictionary in trains:
			var ahead := fposmod(float(c.s) - float(tr.s), length)
			var behind := fposmod(float(tr.s) - float(tr.total) - float(c.s), length)
			if ahead < GATE_NEAR or (fposmod(float(tr.s) - float(c.s), length) < float(tr.total) + GATE_AFTER):
				want = true
			if behind < GATE_AFTER:
				want = true
		c.closed = move_toward(float(c.closed), 1.0 if want else 0.0, delta / 5.0)
		var k: float = c.closed
		for arm: Node3D in c.arms:
			arm.rotation.x = deg_to_rad(85.0 * (1.0 - smoothstep(0.25, 1.0, k)))
		var flash := want or k > 0.02
		var on := flash and fmod(_t, 1.0) < 0.5
		for i in (c.lights as Array).size():
			var lm: MeshInstance3D = c.lights[i]
			var lit := on if i % 2 == 0 else (flash and not on)
			(lm.material_override as StandardMaterial3D).emission_energy_multiplier = 6.0 if lit else 0.0
		var bell: AudioStreamPlayer3D = c.bell
		var near := (c.pos as Vector3).distance_to(game.player.global_position) < 150.0
		if want and near and not bell.playing:
			bell.play()
		elif (not want or not near) and bell.playing:
			bell.stop()
		# closed arms stop the road traffic (Traffic.gd footprints)
		for gi in (c.gates as Array).size():
			var g: Dictionary = c.gates[gi]
			var gid := TRAFFIC_ID + 500 + int(c.id) * 2 + gi
			if k > 0.15:
				game.traffic.put(gid, "rail", g.centre, float(g.yaw), 0.3, float(g.half_len))
			else:
				game.traffic.drop(gid)


# ------------------------------------------------------------ passengers

const ADULTS := ["00001_Person_001", "00002_Person_002", "00004_Person_004", "00005_Person_005", "00006_Person_006", "00008_Person_008", "00010_Person_010", "00026_Person_037", "00029_Person_040", "00030_Person_041"]
const SHIRTS := ["#e8e4da", "#3e4a6a", "#8a2b2b", "#d9d4c4", "#4f6378", "#6b7457", "#c9a23a", "#2f5d50"]


func _person(seed_i: int, anim: String) -> Dictionary:
	var glb: String = ADULTS[seed_i % ADULTS.size()]
	var path := "res://assets/models/%s.glb" % glb
	if not ResourceLoader.exists(path) or game.realism == null or game.realism.characters == null:
		return {}
	var wrapper := (load(path) as PackedScene).instantiate() as Node3D
	add_child(wrapper)
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		return {"node": wrapper}
	var female := seed_i % 2 == 0
	var outfit := {"scarf": false, "female": female, "shirt": Color(SHIRTS[seed_i % SHIRTS.size()]), "sleeve": 1.0 if seed_i % 3 else 0.3, "pants": Color("#2f2f33"), "pants_len": 1.0}
	if female:
		outfit["hair_style"] = "Hair_Buns"
		outfit["hair"] = Color("#1b1714")
	var body := legs[0].get_parent() as Node3D
	var info: Dictionary = game.realism.characters.build(body, false, 3000 + seed_i, outfit)
	body.set_meta("retargeted", true)
	game.realism.characters.play(info, anim)
	return {"node": wrapper, "info": info}


# Station crowds and seated passengers exist only while the player is near
# (they are full characters): a handful waiting on each platform, three
# seated at the windows of each coach.
func _passengers(delta: float) -> void:
	var pp: Vector3 = game.player.global_position
	for si in stations.size():
		var st: Dictionary = stations[si]
		var near := (st.pos as Vector3).distance_to(pp) < 160.0
		if near and not st.built_people:
			st.built_people = true
			var am := at(float(st.s))
			var t: Vector3 = am[1]
			var r := _right(t) * float(st.side)
			for k in 7:
				var p: Dictionary = _person(si * 17 + k, "Idle" if k % 3 else "Idle_Talking")
				if p.is_empty():
					continue
				var along := _rng.randf_range(-40.0, 40.0)
				var spot: Vector3 = (st.pos as Vector3) + t * along + r * _rng.randf_range(-1.2, 1.2)
				(p.node as Node3D).global_position = spot
				(p.node as Node3D).rotation.y = atan2(-r.x, -r.z) + _rng.randf_range(-0.6, 0.6)
				p.home = spot
				p.state = "wait"
				st.people.append(p)
		for p: Dictionary in st.people:
			(p.node as Node3D).visible = near and String(p.state) != "gone"
			if not near:
				continue
			if String(p.state) == "walk" or String(p.state) == "leave":
				var goal: Vector3 = p.goal
				var n: Node3D = p.node
				var d := goal - n.global_position
				d.y = 0.0
				if d.length() < 0.3:
					p.state = "gone" if String(p.state) == "walk" else "wait"
					if p.has("info"):
						game.realism.characters.play(p.info, "Idle")
				else:
					n.global_position += d.normalized() * minf(1.3 * delta, d.length())
					n.rotation.y = lerp_angle(n.rotation.y, atan2(d.x, d.z), minf(1.0, delta * 6.0))
	# seated passengers in the coaches near the player
	for tr: Dictionary in trains:
		for car: Dictionary in tr.cars:
			if bool(car.loco):
				continue
			var near2 := (car.node as Node3D).global_position.distance_to(pp) < 90.0
			if near2 and not car.built_people:
				car.built_people = true
				var seats: Array = car.seats
				for k in 3:
					var p: Dictionary = _person(int(trains.find(tr)) * 31 + int(car.offset) + k * 7, "Sitting_Idle")
					if p.is_empty():
						continue
					var seat: Vector3 = seats[(k * 13 + int(car.offset)) % seats.size()]
					(p.node as Node3D).reparent(car.node, false)
					(p.node as Node3D).position = seat + Vector3(0, -0.46, 0.05)
					(p.node as Node3D).rotation = Vector3(0, PI, 0)
					car.people.append(p)
			for p: Dictionary in car.people:
				(p.node as Node3D).visible = near2


# When a train stops: those waiting walk to the nearest door and are gone;
# a couple of others step off and stand about. When it leaves, the platform
# fills up again for the next one.
func _arrive_people(si: int, tr: Dictionary) -> void:
	if si < 0 or si >= stations.size():
		return
	var st: Dictionary = stations[si]
	var doors: Array = []
	for car: Dictionary in tr.cars:
		if bool(car.loco):
			continue
		var n: Node3D = car.node
		for sgn: float in [1.0, -1.0]:
			var local := Vector3(TrainMeshes.COACH_HW * float(st.side) * -1.0 if false else TrainMeshes.COACH_HW, 0, (TrainMeshes.COACH_LEN * 0.5 - 0.45) * sgn)
			var w := n.global_transform * Vector3(TrainMeshes.COACH_HW * _door_sign(st, n), TrainMeshes.FLOOR_Y, local.z)
			doors.append(w)
	var k := 0
	for p: Dictionary in st.people:
		if String(p.state) != "wait":
			continue
		k += 1
		if k % 3 == 0:
			continue # some wait for another train
		var best := Vector3.ZERO
		var bd := INF
		for d: Vector3 in doors:
			var dd := d.distance_to((p.node as Node3D).global_position)
			if dd < bd:
				bd = dd
				best = d
		if bd < 35.0:
			p.goal = Vector3(best.x, (p.node as Node3D).global_position.y, best.z)
			p.state = "walk"
			if p.has("info"):
				game.realism.characters.play(p.info, "Walk")


func _door_sign(st: Dictionary, car_node: Node3D) -> float:
	# the car's local +x in the world vs. the platform side
	var am := at(float(st.s))
	var r := _right(am[1] as Vector3) * float(st.side)
	return 1.0 if car_node.global_transform.basis.x.dot(r) > 0.0 else -1.0


func _depart_people(si: int) -> void:
	if si < 0 or si >= stations.size():
		return
	var st: Dictionary = stations[si]
	for p: Dictionary in st.people:
		if String(p.state) == "gone":
			p.state = "wait"
			(p.node as Node3D).global_position = p.home
			if p.has("info"):
				game.realism.characters.play(p.info, "Idle")


# ------------------------------------------------------------ the player's ticket

func _station_near_ticket() -> int:
	var pp: Vector3 = game.player.global_position
	for i in stations.size():
		if (stations[i].ticket as Vector3).distance_to(pp) < TICKET_R + 1.0:
			return i
	return -1


func _player_on_platform(si: int) -> bool:
	return (stations[si].pos as Vector3).distance_to(game.player.global_position) < 65.0


func prompt() -> String:
	if not ok:
		return ""
	match trip:
		"wait":
			return "Chờ tàu tới %s ở sân ga…" % stations[trip_to].name
		"ride":
			var left := fposmod(_stop_s(trip_to, float(trip_train.total)) - float(trip_train.s), length)
			return "Đang đi tàu tới %s · còn %.1f km · E: đi nhanh tới nơi" % [stations[trip_to].name, left / 1000.0]
	var si := _station_near_ticket()
	if si >= 0:
		return "E · Quầy bán vé %s" % stations[si].name
	return ""


func interact() -> bool:
	if not ok:
		return false
	if trip == "ride":
		_hurry()
		return true
	if trip == "wait":
		return false
	var si := _station_near_ticket()
	if si < 0:
		return false
	_open_panel(si)
	return true


# Tickets from station si to every other station, clockwise (the way the
# trains run): [destination index, fare, metres].
func options(si: int) -> Array:
	var out: Array = []
	for j in stations.size():
		if j == si:
			continue
		var d := fposmod(float(stations[j].s) - float(stations[si].s), length)
		out.append([j, clampi(int(round(8.0 + d / 100.0)), 10, 45), d])
	out.sort_custom(func(a, b): return float(a[2]) < float(b[2]))
	return out


func _open_panel(si: int) -> void:
	_close_panel()
	trip = "pick"
	trip_from = si
	var Ui = preload("res://game/life/UiKit.gd")
	var hud: Node = game.get_node_or_null("HUD")
	var root: Control = hud.root if hud != null and "root" in hud else null
	var pc := PanelContainer.new()
	pc.name = "TrainPanel"
	pc.add_theme_stylebox_override("panel", Ui.glass(hud, 16, Color(0.06, 0.08, 0.1, 0.9), 22, 18))
	pc.set_anchors_preset(Control.PRESET_CENTER)
	pc.position = Vector2(-260, -200)
	pc.custom_minimum_size = Vector2(520, 0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	pc.add_child(vb)
	vb.add_child(Ui.label(hud, "🚆 " + String(stations[si].name), 24, Color(1, 0.92, 0.7), 700))
	vb.add_child(Ui.label(hud, "Bạn có %d xu · tàu chạy vòng theo chiều kim đồng hồ · chọn ga đến" % int(game.inventory.coins), 15, Color(0.85, 0.88, 0.9)))
	_pick = options(si)
	for k in _pick.size():
		var o: Array = _pick[k]
		var b := Button.new()
		b.text = "%d · %s — %d xu (%.1f km)" % [k + 1, stations[int(o[0])].name, int(o[1]), float(o[2]) / 1000.0]
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 42)
		Ui.skin(hud, b, 10)
		var oo := o
		b.pressed.connect(func(): _buy(oo))
		vb.add_child(b)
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
	var n: int = int(event.keycode) - KEY_1
	if n >= 0 and n < _pick.size():
		_buy(_pick[n])
		get_viewport().set_input_as_handled()


func _buy(o: Array) -> void:
	var fare: int = o[1]
	if not game.inventory.spend_coins(fare):
		game._toast("Không đủ tiền — vé tàu đi %s là %d xu" % [stations[int(o[0])].name, fare], true)
		return
	_close_panel()
	trip = "wait"
	trip_to = int(o[0])
	# the next train to stop here
	var best: Dictionary = {}
	var bd := INF
	for tr: Dictionary in trains:
		var d := fposmod(_stop_s(trip_from, float(tr.total)) - float(tr.s), length)
		if String(tr.state) == "dwell" and int(tr.next) == trip_from:
			d = 0.0
		if d < bd:
			bd = d
			best = tr
	trip_train = best
	# a train minutes away comes round out of sight instead: it is put 350 m
	# short of this station (if the other train isn't in that stretch)
	var stop := _stop_s(trip_from, float(best.total))
	var far := (at(float(best.s))[0] as Vector3).distance_to(game.player.global_position) > 400.0
	if bd > 600.0 and far:
		var put := fposmod(stop - 350.0, length)
		var clear := true
		for other: Dictionary in trains:
			if other == best:
				continue
			var ahead := fposmod(float(other.s) - put, length)
			var behind := fposmod(put - float(other.s), length)
			if ahead < 350.0 + float(other.total) + 60.0 or behind < float(best.total) + 120.0:
				clear = false
		if clear:
			best.s = put
			best.state = "run"
			best.next = trip_from
			best.speed = CRUISE
			bd = 350.0
	var eta := bd / CRUISE + 20.0
	game._toast("Đã mua vé tàu đi %s (%d xu). Tàu tới sau khoảng %d giây — ra sân ga chờ nhé." % [stations[trip_to].name, fare, int(eta)], true)
	if game.audio != null:
		game.audio.play_sfx("coin", game.player)


func _trip_step() -> void:
	match trip:
		"wait":
			var tr := trip_train
			if tr.is_empty():
				trip = ""
				return
			if String(tr.state) == "dwell" and int(tr.next) == trip_from and _player_on_platform(trip_from):
				_board()
			elif (stations[trip_from].pos as Vector3).distance_to(game.player.global_position) > 400.0:
				trip = "" # walked away: the ticket is wasted
				game._toast("Bạn đã rời ga — vé tàu bị bỏ lỡ.", true)
		"ride":
			if Input.is_action_just_pressed("act_interact"):
				_hurry()
			var car: Dictionary = _ride_car(trip_train)
			var seat: Vector3 = (car.seats as Array)[5]
			var n: Node3D = car.node
			game.player.global_position = n.global_transform * (seat + Vector3(0, -0.46, 0))
			game.player.velocity = Vector3.ZERO
			if game.player_visual != null:
				game.player_visual.global_rotation = Vector3(0, n.global_rotation.y + PI, 0)
			if game.realism != null:
				game.realism.animate(game.player_rig, "Sitting_Idle")
			if String(trip_train.state) == "dwell" and int(trip_train.next) == trip_to:
				_alight()


func _board() -> void:
	trip = "ride"
	trip_train.dwell = 3.0
	game.movement_locked = true
	_saved_layers = Vector2i(game.player.collision_layer, game.player.collision_mask)
	game.player.collision_layer = 0
	game.player.collision_mask = 0
	for car: Dictionary in trip_train.cars:
		(car.hull as CollisionObject3D).collision_layer = 0 # the camera must not bump the train we sit in
	_show_inside(_ride_car(trip_train), true)
	game._toast("Lên tàu đi %s · E để đi nhanh" % stations[trip_to].name, true)


func _hurry() -> void:
	var tr := trip_train
	var stop := _stop_s(trip_to, float(tr.total))
	var left := fposmod(stop - float(tr.s), length)
	if left < 300.0:
		return
	tr.s = fposmod(stop - 250.0, length)
	tr.state = "run"
	tr.next = trip_to
	tr.speed = CRUISE * 0.8
	game.notify_teleport()
	game._toast("…ít phút sau", true)


func _alight() -> void:
	var st: Dictionary = stations[trip_to]
	var am := at(float(st.s))
	var r := _right(am[1] as Vector3) * float(st.side)
	game.player.global_position = (st.pos as Vector3) + r * 0.5 + Vector3(0, 0.3, 0) + (am[1] as Vector3) * 3.0
	game.player.collision_layer = _saved_layers.x
	game.player.collision_mask = _saved_layers.y
	game.movement_locked = false
	game.last_safe_pos = game.player.global_position
	for car: Dictionary in trip_train.cars:
		(car.hull as CollisionObject3D).collision_layer = preload("res://game/life/vehicles/Vehicles.gd").VEHICLE_LAYER
	_show_inside(_ride_car(trip_train), false)
	game.notify_teleport()
	game._toast("Đã tới %s" % st.name, true)
	trip = ""
	trip_train = {}

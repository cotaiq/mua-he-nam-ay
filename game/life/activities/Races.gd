extends Node3D
# game/life/Races.gd — the race courses (wave 4 Task 2):
#   "Đổ đèo"          by bike, from the main summit down the footpath to the
#                     village edge, through 12 bamboo arches with red banners;
#   "Vòng quanh làng" by bike, 2 laps of the village road loop north-east of
#                     Nhà em, against 2 pupils on their own bicycles;
#   "Leo đỉnh"        on foot, from the trail start up the footpath through
#                     small cloth markers to the summit flag.
# Each course has a start board: E there starts it ("E · Đua: Đổ đèo (kỷ
# lục 01:02.3)"), the player (and their bicycle, brought to the line) is put
# on the start, a 3-2-1 countdown, "Xuất phát!". Only the gates in order
# count ("Bỏ lỡ cổng!" otherwise, turn back for it). The finish records the
# time and pays out (RaceRules). Moving 40 m off the course, getting off the
# bike, fainting, flying on the climb, or E at the start board cancels.
#
# RaceRules does the rules; RaceHUD the panel. SceneRebuilder's hooks are
# its _race_* functions; SaveGame keeps `race_records`.
#
# The village loop is hand-placed along the roads seen in a top-down render
# (the bottom road z ≈ 56.8, the east road x ≈ -0.8, the top road z ≈ 23.7,
# the west road x ≈ -50.2), with every point checked for >= 1 m clearance
# from the scene's colliders. The mountain courses follow the baked footpath
# (RealismMountains.trail).

const RaceRules = preload("res://game/life/activities/RaceRules.gd")
const BikeRules = preload("res://game/life/vehicles/BikeRules.gd")
const BikePose = preload("res://game/life/vehicles/BikePose.gd")
const Bicycle = preload("res://game/life/vehicles/Bicycle.gd")
const RaceHUD = preload("res://game/life/activities/RaceHUD.gd")

# Village loop control points (x, z) in riding order: east along the bottom
# road from the start line, north up the east road, west along the top road,
# south down the west road. A closed Catmull-Rom through them, ~156 m.
const LOOP := [
	[-26.0, 56.8], [-14.0, 56.8], [-6.0, 56.4], [-2.2, 53.8], [-0.8, 48.0], [-0.8, 40.0],
	[-0.7, 33.0], [-1.0, 28.2], [-2.6, 25.4], [-6.0, 24.2], [-12.0, 23.8], [-26.0, 23.7],
	[-38.0, 23.6], [-44.0, 23.5], [-48.4, 23.6], [-50.6, 26.2], [-50.6, 31.0], [-50.2, 40.0],
	[-50.2, 50.5], [-48.8, 55.3], [-44.5, 56.8], [-36.0, 56.8],
]
const LOOP_GATES := 6
const DOWNHILL_GATES := 12
const CLIMB_GATES := 11
const BOARD_RANGE := 2.4
const START_BACK := 3.0 # the grid is this far behind the loop's start line
const NPC_MODELS := ["00014_Person_025", "00016_Person_027"]
const NPC_SEEDS := [25, 27]
const NPC_PAINT := [Color(0.06, 0.13, 0.34), Color(0.36, 0.06, 0.05)]
const NPC_BASE := [6.6, 6.95] # m/s cruising
const NPC_LANE := [1.7, -1.7]
const JUMP := 12.0 # a move longer than this in one tick is a teleport: no gates

var game
var courses := {} # id -> course (see _course())
var records := {} # RaceRules.record() dict: {id: {best, runs, medal}}
var run := {} # RaceRules run, {} when idle
var course := {} # the running course
var hud # RaceHUD
var riders: Array = [] # the loop's NPC pupils: {bike, body, s, speed, ...}
var autopilot := false # test hook: steers/pedals the bike race (VerifyGame, captures)
var autopilot_sprint := false
var last_result := {} # the last finish (VerifyGame): {course, time, medal, place, first, improved, coins, xp}
var last_cancel := "" # why the last run was cancelled
var player_s := 0.0 # the player's distance along the course (unwrapped on the loop)

var _prev := Vector2.ZERO
var _idx := 0 # nearest course point to the player (projection search window)
var _hold := {} # the bike input override during the countdown
var _locked := false # we hold game.movement_locked (the climb's countdown)
var _marker: Node3D
var _boards := {} # id -> Label3D pair on the start board
var _off_timer := 0.0
var _reset_in := -1.0 # seconds until the NPC riders go back to their spots
var _t := 0.0


func setup(g) -> void:
	game = g
	name = "Races"
	var m = game.mountains
	if m != null and m.ok and m.trail.size() > 40:
		_make_downhill(m)
		_make_climb(m)
	_make_loop()
	for id in courses:
		_build_course(courses[id])
	_build_marker()
	_make_riders()
	var layer := CanvasLayer.new()
	layer.name = "RaceLayer"
	game.add_child(layer)
	hud = RaceHUD.new()
	layer.add_child(hud)
	if game.combat != null and game.combat.has_signal("fainted"):
		game.combat.fainted.connect(func(): cancel("Ngất xỉu — cuộc đua bị hủy."))
	print("RACES: %s" % [courses.keys().map(func(k): return "%s %.0f m, %d gates" % [k, courses[k].len, courses[k].gates.size()])])


# --- courses ---------------------------------------------------------------------

func _course(id: String, pts: PackedVector3Array, closed: bool) -> Dictionary:
	var def: Dictionary = RaceRules.COURSES[id]
	var cum := PackedFloat32Array()
	cum.resize(pts.size())
	var total := 0.0
	for i in pts.size():
		if i > 0:
			total += _flat(pts[i] - pts[i - 1]).length()
		cum[i] = total
	var length := total + (_flat(pts[0] - pts[pts.size() - 1]).length() if closed else 0.0)
	var c := {
		"id": id, "name": def.name, "bike": def.bike, "laps": def.laps,
		"pts": pts, "cum": cum, "closed": closed, "len": length,
		"kappa": PackedFloat32Array(), "gates": [], "visual": [],
	}
	c.kappa = _curvatures(c)
	return c


# Resamples a polyline to ~1 m spacing on the ground.
func _resample(src: Array, closed: bool, step := 1.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	var n := src.size()
	var segs := n if closed else n - 1
	for i in segs:
		var a: Vector3 = src[i]
		var b: Vector3 = src[(i + 1) % n]
		var d := _flat(b - a).length()
		var k := maxi(1, int(ceil(d / step)))
		for j in k:
			out.append(a.lerp(b, float(j) / float(k)))
	if not closed:
		out.append(src[n - 1])
	for i in out.size():
		var p := out[i]
		out[i] = Vector3(p.x, game._ground_height(p.x, p.z, p.y + 1.0), p.z)
	return out


func _make_downhill(m) -> void:
	# summit -> village edge: the footpath reversed, lightly smoothed
	var src: Array = []
	for i in range(m.trail.size() - 1, -1, -1):
		src.append(m.trail[i])
	src = _cut_spurs(src)
	src = _smooth(src, 1) # light: the switchback hairpins must stay on the path
	var c := _course("do_deo", _resample(src, false), false)
	# The path from the summit dips into a saddle and climbs a steep 6 m
	# knob (up to 38 %) before the long descent: no bike climbs that. The
	# race starts on top of that knob, the ridge crest just below the main
	# summit, where the path only falls away (the highest point 25..80 m
	# down the path).
	var start_s := 30.0
	var top_y := -INF
	var t := 25.0
	while t < 80.0:
		var y := _pos_at(c, t).y
		if y > top_y:
			top_y = y
			start_s = t
		t += 1.0
	c["start_s"] = start_s
	var gates: Array = []
	for k in DOWNHILL_GATES:
		var s: float = lerpf(start_s + 26.0, c.len - 6.0, float(k) / float(DOWNHILL_GATES - 1))
		if k < DOWNHILL_GATES - 1:
			s = _straightest(c, s, 7.0)
		gates.append(_gate_at(c, s, 2.4, 0.0, 2.15))
	c.gates = gates
	_set_start(c, start_s + 3.0, 2.8)
	courses["do_deo"] = c


func _make_climb(m) -> void:
	var src: Array = _smooth(m.trail.duplicate(), 2)
	var top := _summit_pos(m)
	var c := _course("leo_dinh", _resample(src, false), false)
	var gates: Array = []
	for k in CLIMB_GATES:
		var s: float = lerpf(22.0, c.len - 22.0, float(k) / float(CLIMB_GATES - 1))
		gates.append(_gate_at(c, _straightest(c, s, 6.0), 2.2, 0.0, 1.45))
	var goal := RaceRules.gate(Vector2(top.x, top.z), Vector2(0.0, 1.0), 0.0, 3.0)
	goal["pos"] = top
	goal["yaw"] = 0.0
	goal["half"] = 0.0
	gates.append(goal)
	c.gates = gates
	_set_start(c, 2.0, 2.6)
	courses["leo_dinh"] = c


func _make_loop() -> void:
	var src: Array = []
	var n := LOOP.size()
	for i in n:
		for k in 8:
			var q := _catmull(LOOP[(i - 1 + n) % n], LOOP[i], LOOP[(i + 1) % n], LOOP[(i + 2) % n], float(k) / 8.0)
			src.append(Vector3(q.x, 0.0, q.y))
	var c := _course("vong_lang", _resample(src, true), true)
	var gates: Array = []
	for k in LOOP_GATES:
		var s: float = float(c.len) * float(k + 1) / float(LOOP_GATES) # the last one is the start/finish line
		if k < LOOP_GATES - 1:
			s = _straightest(c, s, 8.0)
		gates.append(_gate_at(c, fposmod(s, c.len), 3.8, 0.0, 3.55))
	c.gates = gates
	# the grid: START_BACK m behind the line, the player in the middle
	var s0: float = c.len - START_BACK
	c.start = _pos_at(c, s0)
	c.yaw = _yaw_at(c, s0)
	var t := _dir_at(c, 0.0)
	var left := Vector3(t.z, 0.0, -t.x) # heading left of the course
	var line := _pos_at(c, 0.0)
	c.board = _ground(line - left * 4.6 + t * 2.0)
	c.board_yaw = atan2(left.x, left.z)
	courses["vong_lang"] = c


# The player's start and the start board beside it (right of the course).
func _set_start(c: Dictionary, s: float, side: float) -> void:
	c.start = _pos_at(c, s)
	c.yaw = _yaw_at(c, s + 2.0)
	var t := _dir_at(c, s)
	var left := Vector3(t.z, 0.0, -t.x)
	c.board = _ground(c.start - left * side + t * 0.8)
	c.board_yaw = atan2(left.x, left.z) # the board faces the course


func _summit_pos(m) -> Vector3:
	var s = game.get("summits")
	if s != null and "points" in s and not s.points.is_empty():
		return s.points[0].pos
	var top := Vector3(57.0, 61.9, -331.0)
	if not m.goals.is_empty():
		top = m.goals[m.goals.size() - 1]
	return Vector3(top.x, m.height(top.x, top.z), top.z)


func _gate_at(c: Dictionary, s: float, w: float, r: float, half: float) -> Dictionary:
	var p := _pos_at(c, s)
	var t := _dir_at(c, s)
	var g := RaceRules.gate(Vector2(p.x, p.z), Vector2(t.x, t.z), w, r)
	g["pos"] = p
	g["yaw"] = atan2(t.x, t.z)
	g["half"] = half
	g["s"] = s
	return g


# --- geometry on a course ----------------------------------------------------------

static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _ground(p: Vector3) -> Vector3:
	return Vector3(p.x, game._ground_height(p.x, p.z, p.y + 1.0), p.z)


static func _catmull(p0: Array, p1: Array, p2: Array, p3: Array, t: float) -> Vector2:
	var a := Vector2(p0[0], p0[1])
	var b := Vector2(p1[0], p1[1])
	var c := Vector2(p2[0], p2[1])
	var d := Vector2(p3[0], p3[1])
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t2 + (3.0 * b - a - 3.0 * c + d) * t3)


# Drops out-and-back spurs: the footpath climbs to a viewpoint knob (the
# generator's waypoint at (9, -219)) and comes back the same way. Where the
# path comes back within 2.5 m of where it left, the bike line skips the loop.
static func _cut_spurs(src: Array) -> Array:
	var out: Array = []
	var i := 0
	while i < src.size():
		out.append(src[i])
		var jump := -1
		for j in range(src.size() - 1, i + 4, -1):
			var a: Vector3 = src[i]
			var b: Vector3 = src[j]
			if Vector2(a.x - b.x, a.z - b.z).length() < 2.5:
				jump = j
				break
		i = jump if jump > 0 else i + 1
	return out


static func _smooth(src: Array, passes: int) -> Array:
	var out := src.duplicate()
	for p in passes:
		var nxt := out.duplicate()
		for i in range(1, out.size() - 1):
			nxt[i] = (out[i - 1] + out[i] * 2.0 + out[i + 1]) * 0.25
		out = nxt
	return out


func _index_at(c: Dictionary, s: float) -> int:
	var cum: PackedFloat32Array = c.cum
	if c.closed:
		s = fposmod(s, float(c.len))
	s = clampf(s, 0.0, cum[cum.size() - 1])
	var lo := 0
	var hi := cum.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if cum[mid] <= s:
			lo = mid
		else:
			hi = mid
	return lo


func _pos_at(c: Dictionary, s: float) -> Vector3:
	var pts: PackedVector3Array = c.pts
	var cum: PackedFloat32Array = c.cum
	if c.closed:
		s = fposmod(s, float(c.len))
	var i := _index_at(c, s)
	var j := i + 1
	var seg_end: float
	if j >= pts.size():
		if not c.closed:
			return pts[pts.size() - 1]
		j = 0
		seg_end = float(c.len)
	else:
		seg_end = cum[j]
	var f := clampf((s - cum[i]) / maxf(seg_end - cum[i], 1e-4), 0.0, 1.0)
	return pts[i].lerp(pts[j], f)


func _dir_at(c: Dictionary, s: float) -> Vector3:
	var a := _pos_at(c, s - 1.5)
	var b := _pos_at(c, s + 1.5)
	var d := _flat(b - a)
	return d.normalized() if d.length() > 1e-4 else Vector3(0.0, 0.0, 1.0)


func _yaw_at(c: Dictionary, s: float) -> float:
	var d := _dir_at(c, s)
	return atan2(d.x, d.z)


# Signed curvature (1/m, + turning left) per course point, from the heading
# change over ±3 m.
func _curvatures(c: Dictionary) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var cum: PackedFloat32Array = c.cum
	out.resize(cum.size())
	for i in cum.size():
		var s := cum[i]
		var h0 := _yaw_at(c, s - 3.0)
		var h1 := _yaw_at(c, s + 3.0)
		out[i] = wrapf(h1 - h0, -PI, PI) / 6.0
	return out


func _kappa_at(c: Dictionary, s: float) -> float:
	var k: PackedFloat32Array = c.kappa
	return k[_index_at(c, s)]


func _max_kappa(c: Dictionary, s0: float, s1: float) -> float:
	var best := 0.0
	var s := s0
	while s <= s1:
		if not c.closed and (s < 0.0 or s > float(c.len)):
			break
		best = maxf(best, absf(_kappa_at(c, s)))
		s += 1.0
	return best


# The straightest spot within ±span of s (gates on the straights, not in
# the switchback bends).
func _straightest(c: Dictionary, s: float, span: float) -> float:
	var best_s := s
	var best := INF
	var t := s - span
	while t <= s + span:
		var k := _max_kappa(c, t - 3.0, t + 3.0) + absf(t - s) * 0.002
		if k < best:
			best = k
			best_s = t
		t += 1.0
	return best_s


# Distance along the course of the point nearest p (searching near the last
# answer first), and the lateral distance to it.
func project(c: Dictionary, p: Vector3, hint := -1) -> Array:
	var pts: PackedVector3Array = c.pts
	var n := pts.size()
	var best := INF
	var best_i := 0
	var lo := 0
	var hi := n - 1
	if hint >= 0:
		lo = hint - 25
		hi = hint + 25
	for k in range(lo, hi + 1):
		var i := k
		if c.closed:
			i = posmod(k, n)
		elif i < 0 or i >= n:
			continue
		var d := _flat(pts[i] - p).length_squared()
		if d < best:
			best = d
			best_i = i
	if hint >= 0 and sqrt(best) > 6.0:
		return project(c, p, -1)
	# refine on the neighbouring segments
	var s: float = c.cum[best_i]
	var dist := sqrt(best)
	for j in [best_i - 1, best_i]:
		var a_i: int = j
		var b_i: int = j + 1
		if c.closed:
			a_i = posmod(a_i, n)
			b_i = posmod(b_i, n)
		elif a_i < 0 or b_i >= n:
			continue
		var a := _flat(pts[a_i])
		var b := _flat(pts[b_i])
		var ab := b - a
		var f := clampf((_flat(p) - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var q := a + ab * f
		var d := q.distance_to(_flat(p))
		if d < dist:
			dist = d
			s = float(c.cum[a_i]) + ab.length() * f
	return [s, dist, best_i]


# --- visuals -------------------------------------------------------------------------

var _mats := {}

func _mat(key: String) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	match key:
		"bamboo":
			m.albedo_color = Color(0.64, 0.6, 0.36)
			m.roughness = 0.62
		"bamboo_node":
			m.albedo_color = Color(0.45, 0.42, 0.24)
			m.roughness = 0.7
		"cloth":
			m.albedo_color = Color(0.56, 0.07, 0.05)
			m.roughness = 0.92
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"cloth_gold":
			m.albedo_color = Color(0.93, 0.72, 0.18)
			m.roughness = 0.9
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		"wood":
			m.albedo_color = Color(0.36, 0.24, 0.14)
			m.roughness = 0.85
		"panel":
			m.albedo_color = Color(0.86, 0.8, 0.66)
			m.roughness = 0.9
		"marker":
			m.albedo_color = Color(1.0, 0.8, 0.3)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.68, 0.2)
			m.emission_energy_multiplier = 1.4
			m.metallic = 0.3
			m.roughness = 0.35
	_mats[key] = m
	return m


func _cyl(parent: Node3D, a: Vector3, b: Vector3, r: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r
	cm.bottom_radius = r * 1.08
	cm.height = a.distance_to(b)
	cm.radial_segments = 10
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	# coincident ends: an upright default instead of a zero basis (wave 4
	# final fix I2)
	var up := (b - a).normalized() if a.distance_squared_to(b) > 1e-10 else Vector3.UP
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	mi.transform = Transform3D(Basis(side, up, side.cross(up)).orthonormalized(), (a + b) * 0.5)
	parent.add_child(mi)
	return mi


# A bamboo pole a -> b with its nodes (the rings between the culms).
func _bamboo(parent: Node3D, a: Vector3, b: Vector3, r: float) -> void:
	_cyl(parent, a, b, r, _mat("bamboo"))
	var n := int(a.distance_to(b) / 0.42)
	for i in range(1, n):
		var q := a.lerp(b, float(i) / float(n))
		var dir := (b - a).normalized()
		_cyl(parent, q - dir * 0.012, q + dir * 0.012, r * 1.22, _mat("bamboo_node"))


# A cloth banner hanging under the crossbar (local x across, sagging a
# little at the bottom), both faces lit (double-sided cloth).
func _banner(parent: Node3D, top_y: float, half_w: float, h: float, mat: Material) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := 12
	var rows := 3
	var grid: Array = []
	for j in rows + 1:
		var row: Array = []
		for i in cols + 1:
			var u := float(i) / float(cols)
			var v := float(j) / float(rows)
			var x := lerpf(-half_w, half_w, u)
			var sag := 0.07 * sin(u * PI) * v
			var sway := 0.03 * sin(u * PI * 2.0 + 0.6) * v
			row.append(Vector3(x, top_y - v * h - sag, sway))
		grid.append(row)
	for j in rows:
		for i in cols:
			var a: Vector3 = grid[j][i]
			var b: Vector3 = grid[j][i + 1]
			var c: Vector3 = grid[j + 1][i + 1]
			var d: Vector3 = grid[j + 1][i]
			# clockwise seen from -z (the approach side)
			st.add_vertex(a)
			st.add_vertex(b)
			st.add_vertex(c)
			st.add_vertex(a)
			st.add_vertex(c)
			st.add_vertex(d)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _text(parent: Node3D, text: String, pos: Vector3, yaw: float, size: int, colour: Color, outline: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.005
	l.outline_size = 6
	l.modulate = colour
	l.outline_modulate = outline
	l.double_sided = false
	l.shaded = true
	l.position = pos
	l.rotation = Vector3(0.0, yaw, 0.0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l


func _build_course(c: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "Course_" + str(c.id)
	add_child(root)
	var gates: Array = c.gates
	for k in gates.size():
		var g: Dictionary = gates[k]
		if float(g.get("r", 0.0)) > 0.0:
			continue # the climb's goal is the summit flag itself
		if c.bike:
			var last := k == gates.size() - 1
			var label := "ĐÍCH" if last else str(c.name).to_upper() + " · " + str(k + 1)
			if c.id == "vong_lang" and last:
				label = "XUẤT PHÁT · ĐÍCH"
			_arch(root, g, label, last)
		else:
			_marker_pair(root, g, k)
	if c.bike and c.id == "do_deo":
		# a start arch at the summit (decorative: the timer starts on "Xuất phát!")
		var sg := _gate_at(c, float(c.start_s) + 5.5, 2.4, 0.0, 2.15)
		_arch(root, sg, "XUẤT PHÁT", true)
	_board(root, c)


func _arch(root: Node3D, g: Dictionary, label: String, special: bool) -> void:
	var node := Node3D.new()
	node.name = "Gate"
	var p: Vector3 = g.pos
	node.position = p
	node.rotation = Vector3(0.0, float(g.yaw), 0.0)
	root.add_child(node)
	var half := float(g.half)
	var xb := Basis(Vector3.UP, float(g.yaw)).x
	var yl: float = game._ground_height(p.x + xb.x * half, p.z + xb.z * half, p.y + 1.0) - p.y
	var yr: float = game._ground_height(p.x - xb.x * half, p.z - xb.z * half, p.y + 1.0) - p.y
	var top := maxf(yl, yr) + 3.05
	for side in [[1.0, yl], [-1.0, yr]]:
		var x: float = side[0] * half
		_bamboo(node, Vector3(x, float(side[1]) - 0.3, 0.0), Vector3(x, top + 0.18, 0.0), 0.055)
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = 0.07
		shape.height = top + 0.5 - float(side[1])
		cs.shape = shape
		cs.position = Vector3(x, (top + float(side[1])) * 0.5, 0.0)
		body.add_child(cs)
		node.add_child(body)
	_bamboo(node, Vector3(-half - 0.2, top, 0.0), Vector3(half + 0.2, top, 0.0), 0.045)
	var cloth := _mat("cloth_gold") if special and label != "XUẤT PHÁT" and label.begins_with("ĐÍCH") else _mat("cloth")
	_banner(node, top - 0.05, half - 0.22, 0.56, cloth)
	var ink := Color(0.99, 0.88, 0.45) if cloth == _mat("cloth") else Color(0.45, 0.06, 0.04)
	var edge := Color(0.3, 0.03, 0.02) if cloth == _mat("cloth") else Color(1.0, 0.92, 0.7)
	# one label per face (a double-sided Label3D reads mirrored from behind)
	_text(node, label, Vector3(0.0, top - 0.33, -0.05), PI, 64, ink, edge)
	_text(node, label, Vector3(0.0, top - 0.33, 0.05), 0.0, 64, ink, edge)


func _marker_pair(root: Node3D, g: Dictionary, k: int) -> void:
	var node := Node3D.new()
	node.name = "Marker"
	var p: Vector3 = g.pos
	node.position = p
	node.rotation = Vector3(0.0, float(g.yaw), 0.0)
	root.add_child(node)
	var half := float(g.half)
	var xb := Basis(Vector3.UP, float(g.yaw)).x
	var cloth := _mat("cloth") if k % 2 == 0 else _mat("cloth_gold")
	for sgn in [1.0, -1.0]:
		var gy: float = game._ground_height(p.x + xb.x * half * sgn, p.z + xb.z * half * sgn, p.y + 1.0) - p.y
		var x: float = half * sgn
		_bamboo(node, Vector3(x, gy - 0.2, 0.0), Vector3(x, gy + 1.25, 0.0), 0.028)
		# a small triangular pennant at the top, streaming along the path
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var a := Vector3(x, gy + 1.2, 0.0)
		var b := Vector3(x, gy + 0.93, 0.0)
		var c := Vector3(x - sgn * 0.03, gy + 1.06, 0.36)
		st.add_vertex(a)
		st.add_vertex(c)
		st.add_vertex(b)
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = cloth
		node.add_child(mi)


func _board(root: Node3D, c: Dictionary) -> void:
	var node := Node3D.new()
	node.name = "StartBoard"
	node.position = c.board
	node.rotation = Vector3(0.0, float(c.board_yaw), 0.0)
	root.add_child(node)
	for x in [-0.62, 0.62]:
		var post := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.08, 1.75, 0.08)
		post.mesh = bm
		post.material_override = _mat("wood")
		post.position = Vector3(x, 0.8, 0.0)
		node.add_child(post)
	var board := MeshInstance3D.new()
	var bx := BoxMesh.new()
	bx.size = Vector3(1.42, 0.86, 0.06)
	board.mesh = bx
	board.material_override = _mat("wood")
	board.position = Vector3(0.0, 1.3, 0.0)
	node.add_child(board)
	for z in [0.035, -0.035]:
		var face := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(1.3, 0.74, 0.01)
		face.mesh = fm
		face.material_override = _mat("panel")
		face.position = Vector3(0.0, 1.3, z)
		node.add_child(face)
	var kind := "ĐUA XE ĐẠP" if c.bike else "THI LEO NÚI"
	var labels: Array = []
	for f in [[0.045, 0.0], [-0.045, PI]]:
		var l := _text(node, "", Vector3(0.0, 1.3, float(f[0])), float(f[1]), 40, Color(0.25, 0.12, 0.05), Color(0.98, 0.94, 0.84, 0.0))
		l.outline_size = 0
		l.pixel_size = 0.0042
		l.width = 300.0
		l.set_meta("kind", kind)
		labels.append(l)
	_boards[c.id] = labels
	_refresh_board(str(c.id))


func _refresh_board(id: String) -> void:
	if not _boards.has(id) or not courses.has(id):
		return
	var best := RaceRules.best(records, id)
	for l in _boards[id]:
		var rec := "Kỷ lục " + RaceRules.fmt(best) if best > 0.0 else "Chưa có kỷ lục"
		l.text = "%s\n%s\n%s" % [l.get_meta("kind"), courses[id].name, rec]


func _build_marker() -> void:
	_marker = Node3D.new()
	_marker.name = "NextGate"
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new() # 4 x 2 segments: a diamond
	sm.radius = 0.22
	sm.height = 0.62
	sm.radial_segments = 4
	sm.rings = 2
	mi.mesh = sm
	mi.material_override = _mat("marker")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.add_child(mi)
	_marker.visible = false
	add_child(_marker)


# --- the village loop's NPC riders -------------------------------------------------

func _make_riders() -> void:
	if not courses.has("vong_lang"):
		return
	for i in 2:
		var b = Bicycle.new()
		b.setup(null)
		b.name = "RaceBike_%d" % i
		b.scale = Vector3.ONE * b.rider_scale(false)
		add_child(b)
		b._mat("paint").albedo_color = NPC_PAINT[i]
		var r := {"bike": b, "body": null, "s": 0.0, "speed": 0.0, "base": NPC_BASE[i], "lane": NPC_LANE[i], "phase": float(i) * 2.1, "finish": -1.0, "i": i}
		var path := "res://assets/models/%s.glb" % NPC_MODELS[i]
		if ResourceLoader.exists(path) and game.realism != null and game.realism.characters != null:
			var wrapper := (load(path) as PackedScene).instantiate() as Node3D
			wrapper.name = "RacePupil_%d" % i
			add_child(wrapper)
			var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
			if not legs.is_empty():
				var body := legs[0].get_parent() as Node3D
				var info: Dictionary = game.realism.characters.build(body, true, int(NPC_SEEDS[i]), {})
				body.set_meta("retargeted", true)
				if not info.is_empty():
					r["info"] = info
					var skels: Array = (info.model as Node).find_children("", "Skeleton3D", true, false)
					if not skels.is_empty() and info.get("anim") != null:
						var mod = BikePose.new()
						mod.name = "BikePose"
						mod.bike = b
						mod.setup(skels[0], info.anim)
						mod.active = false
						mod.influence = 0.0
						skels[0].add_child(mod)
						b.modifier = mod
			wrapper.scale = Vector3.ONE * 0.94
			if b.modifier != null:
				var skel: Skeleton3D = b.modifier.get_parent() as Skeleton3D
				b.scale = Vector3.ONE * b.fit_leg(b.modifier.leg_length(skel), false) # sized to this pupil's legs
			r["body"] = wrapper
		riders.append(r)
	_park_riders()


# Idle: each bike on its stand by the start board, its pupil beside it.
func _park_riders() -> void:
	var c: Dictionary = courses["vong_lang"]
	var t := _dir_at(c, 0.0)
	var left := Vector3(t.z, 0.0, -t.x)
	for r in riders:
		var i: int = r.i
		var at: Vector3 = _ground(c.board + t * (1.6 + 1.3 * float(i)) + left * 0.9)
		var yaw := atan2(t.x, t.z)
		r.bike.place(at, yaw)
		r.speed = 0.0
		r.finish = -1.0
		var body: Node3D = r.body
		if body != null:
			var stand := _ground(at + left * 0.6 - t * 0.1)
			body.global_transform = Transform3D(Basis(Vector3.UP, yaw + PI * 0.5).scaled(Vector3.ONE * 0.94), stand)
			if r.has("info"):
				game.realism.characters.play(r.info, "Idle")


func _grid_riders() -> void:
	var c: Dictionary = courses["vong_lang"]
	for r in riders:
		r.s = -START_BACK - 0.6
		r.speed = 0.0
		r.finish = -1.0
		r.bike.state = Bicycle.State.RIDING
		r.bike.steer = 0.0
		# on the line with a foot down: the first pupil's left, the second's right
		r.bike.foot_side = 1.0 if r.i == 0 else -1.0
		r.bike.foot_down = 1.0
		r.bike.lean = r.bike.foot_tilt()
		r.bike.crank = PI * 0.38 if r.i == 0 else PI * 1.38
		_pose_rider(r, c, 0.0)


func _update_riders(delta: float) -> void:
	if riders.is_empty() or course.get("id", "") != "vong_lang":
		return
	var c: Dictionary = courses["vong_lang"]
	var L: float = c.len
	var finish_s: float = L * float(c.laps)
	for r in riders:
		if run.state == "running" or run.state == "done" or float(r.finish) > 0.0:
			var s: float = r.s
			var target: float = float(r.base) * (1.0 + 0.035 * sin(_t * 0.55 + float(r.phase)))
			if run.state == "running":
				target *= RaceRules.rubber(s - player_s)
			if finish_s - s < 45.0 and s < finish_s:
				target *= 1.09 # the sprint for the line
			var k := _max_kappa(c, s, s + 3.0 + float(r.speed) * 1.1)
			target = minf(target, sqrt(4.4 / maxf(k, 0.004)))
			if s >= finish_s:
				target = 0.0
				if float(r.finish) < 0.0:
					r.finish = float(run.get("time", 0.0))
			var rate := 2.2 if r.speed < target else 4.5
			r.speed = move_toward(float(r.speed), target, rate * delta)
			r.s = s + float(r.speed) * delta
		_pose_rider(r, c, delta)


# Puts an NPC bike on the course at its distance s: heading along the
# course, steering and leaning with the curvature, the wheels and crank
# turning with the speed, and the pupil's model in the bike frame. Stopped
# (the countdown, past the finish) the pupil has a foot down, the bike
# tilted onto it (Bicycle.foot_down).
func _pose_rider(r: Dictionary, c: Dictionary, delta: float) -> void:
	var b = r.bike
	var s: float = r.s
	var v: float = r.speed
	var kappa := _kappa_at(c, s)
	var t := _dir_at(c, s)
	var left := Vector3(t.z, 0.0, -t.x)
	var lane: float = float(r.lane) * (1.0 - clampf(absf(kappa) * 6.0, 0.0, 0.7))
	var p := _pos_at(c, s) + left * lane
	var yaw := atan2(t.x, t.z)
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var rear: float = game._ground_height(p.x - fwd.x * 0.45, p.z - fwd.z * 0.45, p.y + 1.0)
	var front: float = game._ground_height(p.x + fwd.x * 0.45, p.z + fwd.z * 0.45, p.y + 1.0)
	b.speed = v
	b.heading = yaw
	b.steer = lerpf(float(b.steer), atan(kappa * BikeRules.WHEELBASE) * 1.2, minf(1.0, delta * 6.0))
	var throttle := 1.0 if run.state == "running" and float(r.finish) < 0.0 else 0.0
	var stopped: bool = v < Bicycle.FOOT_DOWN_SPEED and throttle <= 0.0
	b.foot_down = move_toward(float(b.foot_down), 1.0 if stopped else 0.0, delta * Bicycle.FOOT_DOWN_RATE)
	b.lean = lerpf(float(b.lean), BikeRules.lean(v, kappa) + float(b.foot_tilt()), minf(1.0, delta * 5.0))
	b.pitch = atan2(front - rear, BikeRules.WHEELBASE)
	b.wheel_angle = wrapf(float(b.wheel_angle) + b.spin_rate(v) * delta, 0.0, TAU)
	var rpm := BikeRules.crank_rpm(v, throttle)
	b.pedalling = rpm > 0.0
	if b.pedalling:
		b.crank = wrapf(float(b.crank) + rpm / 60.0 * TAU * delta, 0.0, TAU)
	elif float(b.foot_down) > 0.05:
		# the other pedal forward and up, ready to push off
		var park := PI * 0.38 if float(b.foot_side) > 0.0 else PI * 1.38
		b.crank = wrapf(float(b.crank) + clampf(wrapf(park - float(b.crank), -PI, PI), -delta * 3.0, delta * 3.0), 0.0, TAU)
	elif v > 0.2:
		var level := PI * 0.5 if absf(wrapf(float(b.crank) - PI * 0.5, -PI, PI)) < PI * 0.5 else PI * 1.5
		b.crank = move_toward(float(b.crank), level, delta * 3.0)
	var sprinting: bool = b.pedalling and c.len * float(c.laps) - s < 45.0
	b.stand = move_toward(float(b.stand), 1.0 if sprinting else 0.0, delta * 3.0)
	b.rock = sin(float(b.crank)) * deg_to_rad(7.0) * float(b.stand)
	b.global_position = Vector3(p.x, (rear + front) * 0.5, p.z)
	b.rotation = Vector3(0.0, yaw, 0.0)
	b._apply_visuals()
	var body: Node3D = r.body
	if body != null:
		var ft: Transform3D = b.frame.global_transform
		body.global_transform = Transform3D(ft.basis.orthonormalized().scaled(Vector3.ONE * 0.94), ft.origin)


# Progress (m along the loop, laps included) of each NPC rider.
func rider_progress() -> Array:
	var out: Array = []
	for r in riders:
		out.append(float(r.s))
	return out


# --- the player's run ------------------------------------------------------------------

func _player_free() -> bool:
	if game.player == null or (game.stats != null and game.stats.dead):
		return false
	if game.movement_locked or game.flying or not game.climbing.is_empty() or not game.activity.is_empty():
		return false
	if game.fishing != null and game.fishing.active():
		return false
	return not (game.kame_charge > 0.0 or game.kame_beam_left > 0.0 or game.roll_left > 0.0)


func _near_board(c: Dictionary) -> bool:
	var p: Vector3 = game.player.global_position
	var b: Vector3 = c.board
	return Vector2(p.x - b.x, p.z - b.z).length() < BOARD_RANGE and absf(p.y - b.y) < 3.0


# The course whose board the player can start from here, or {}.
func _board_course() -> Dictionary:
	if game.player == null:
		return {}
	for id in courses:
		var c: Dictionary = courses[id]
		if not _near_board(c):
			continue
		var riding: bool = game.bike != null and game.bike.riding_or_mounting()
		if not c.bike and riding:
			continue # the climb is on foot
		if c.bike and game.bike == null:
			continue
		if not riding and not _player_free():
			continue
		return c
	return {}


# The E action here ("" when none): the prompt text and the action agree.
func e_action() -> String:
	if RaceRules.active(run):
		return "E · Hủy cuộc đua: " + str(course.name) if _near_board(course) and run.state == "running" else ""
	var c := _board_course()
	if c.is_empty():
		return ""
	var best := RaceRules.best(records, str(c.id))
	var rec := "kỷ lục " + RaceRules.fmt(best) if best > 0.0 else "chưa có kỷ lục"
	return "E · Đua: %s (%s)" % [c.name, rec]


func interact() -> bool:
	if e_action() == "":
		return false
	if RaceRules.active(run):
		cancel("Đã hủy cuộc đua.")
		return true
	start(str(_board_course().id))
	return true


func racing() -> bool:
	return RaceRules.active(run)


# Test hook and the E action: puts the player on the start and counts down.
func start(id: String) -> bool:
	if not courses.has(id) or RaceRules.active(run):
		return false
	course = courses[id]
	run = RaceRules.new_run(id, course.gates.size(), int(course.laps))
	last_cancel = ""
	var start_p: Vector3 = course.start
	var yaw: float = course.yaw
	var left := Vector3(cos(yaw), 0.0, -sin(yaw))
	if course.bike:
		var b = game.bike
		if b.riding_or_mounting():
			b.dismount(true)
		b.place(start_p, yaw)
		game.player.global_position = start_p + left * 0.6 + Vector3(0.0, 0.3, 0.0)
		game.player.velocity = Vector3.ZERO
		game.notify_teleport()
		b.mount()
		_hold = {"throttle": 0.0, "brake": 1.0, "hard": true}
		b.input_override = _hold
	else:
		game.player.global_position = start_p + Vector3(0.0, 0.3, 0.0)
		game.player.velocity = Vector3.ZERO
		game.heading_angle = yaw
		if game.player_visual != null:
			game.player_visual.rotation = Vector3(0.0, yaw, 0.0)
		game.notify_teleport()
		game.movement_locked = true
		_locked = true
	game.cam_yaw = yaw
	_prev = Vector2(start_p.x, start_p.z)
	var pr := project(course, start_p)
	_idx = int(pr[2])
	player_s = float(pr[0])
	if course.closed:
		player_s = -START_BACK
		_grid_riders()
	_reset_in = -1.0
	var best := RaceRules.best(records, id)
	var thr: Array = RaceRules.COURSES[id].medals
	hud.begin(str(course.name), ("Kỷ lục " + RaceRules.fmt(best) if best > 0.0 else "Chưa có kỷ lục") + " · Vàng ≤ " + RaceRules.fmt(float(thr[0])))
	if game.audio != null:
		game.audio.play_sfx("race_countdown")
	hud.countdown("3")
	_update_hud()
	_update_marker()
	return true


func cancel(why: String) -> void:
	if not RaceRules.active(run):
		return
	RaceRules.cancel(run)
	last_cancel = why
	_release()
	game._toast(why, true)
	hud.show_result(RaceRules.fmt(float(run.time)), ["ĐÃ HỦY", why], Color(0.95, 0.42, 0.32), 3.0)
	_marker.visible = false
	_reset_in = 3.0


func _release() -> void:
	var b = game.bike
	if b != null and autopilot and course.get("bike", false):
		b.input_override = {} # the test autopilot lets go of the bike too
	if b != null and not _hold.is_empty() and is_same(b.input_override, _hold):
		b.input_override = {}
	_hold = {}
	if _locked:
		game.movement_locked = false
		_locked = false


func update(delta: float) -> void:
	_t += delta
	if _marker.visible:
		_marker.rotation.y += delta * 2.2
	if _reset_in > 0.0:
		_reset_in -= delta
		if _reset_in <= 0.0 and not RaceRules.active(run):
			if riders.size() > 0:
				for r in riders:
					r.bike.state = Bicycle.State.PARKED
				_park_riders()
			course = {}
	if run.is_empty():
		return
	if run.state == "done" or run.state == "cancelled":
		_update_riders(delta)
		return
	if run.state == "countdown" and course.bike and game.bike != null:
		game.bike.speed = 0.0 # on the line, feet down, until "Xuất phát!"
	var ev := RaceRules.tick(run, delta)
	if ev == "go":
		_release()
		hud.countdown("Xuất phát!")
		game._toast("Xuất phát!", true)
	elif ev != "":
		hud.countdown(ev)
	if autopilot and course.bike and run.state == "running":
		_autopilot()
	_update_riders(delta)
	if run.state == "running":
		_check_player(delta)
	_update_hud()


func _check_player(delta: float) -> void:
	var p: Vector3 = game.player.global_position
	var cur := Vector2(p.x, p.z)
	# cancels
	if game.stats != null and game.stats.dead:
		cancel("Ngất xỉu — cuộc đua bị hủy.")
		return
	if course.bike:
		var b = game.bike
		if b.is_fallen():
			cancel("Ngã xe — cuộc đua bị hủy.")
			return
		if not b.riding_or_mounting():
			cancel("Xuống xe — cuộc đua bị hủy.")
			return
	elif game.flying:
		cancel("Không được bay khi thi leo núi!")
		return
	elif game.bike != null and game.bike.riding_or_mounting():
		cancel("Không được đi xe đạp khi thi leo núi!") # the climb is on foot
		return
	var pr := project(course, p, _idx)
	_idx = int(pr[2])
	if float(pr[1]) > RaceRules.OFF_COURSE:
		cancel("Đi quá xa đường đua — cuộc đua bị hủy.")
		return
	var s: float = pr[0]
	if course.closed:
		var L: float = course.len
		player_s += wrapf(s - fposmod(player_s, L), -L * 0.5, L * 0.5)
	else:
		player_s = s
	# gates (a teleport-length jump never counts)
	if cur.distance_to(_prev) < JUMP:
		var e := RaceRules.advance(run, course.gates, _prev, cur)
		match e:
			"gate":
				_update_marker()
			"lap":
				_update_marker()
				game._toast("Vòng %d/%d!" % [RaceRules.lap(run), int(run.laps)], true)
			"miss":
				game._toast("Bỏ lỡ cổng! Quay lại cổng %d." % (RaceRules.next_gate(run) + 1), true)
				hud.flash_miss("BỎ LỠ CỔNG!")
			"finish":
				_prev = cur
				_finish()
				return
	_prev = cur


func _finish() -> void:
	var id: String = run.course
	var t: float = run.time
	var def: Dictionary = RaceRules.COURSES[id]
	var medal := RaceRules.medal(t, def.medals)
	var place := 0
	if course.closed:
		var ahead := 0
		for r in riders:
			if float(r.finish) > 0.0 and float(r.finish) <= t:
				ahead += 1
		place = ahead + 1
	var rec := RaceRules.record(records, id, t, medal)
	var rw := RaceRules.rewards(id, rec.first, rec.improved, medal)
	var gains: Array[String] = []
	if int(rw.coins) > 0:
		game.inventory.add_coins(int(rw.coins))
		gains.append("+%d xu" % int(rw.coins))
	if int(rw.xp) > 0 and game.stats != null:
		game.stats.add_xp(int(rw.xp))
		gains.append("+%d KN" % int(rw.xp))
	var item: Array = rw.item
	if item.size() == 2:
		var got: int = game.give_item(str(item[0]), int(item[1]), false)
		if got > 0:
			var Items = preload("res://game/life/shops/Items.gd")
			gains.append("+%d %s" % [got, Items.name_of(str(item[0]))])
	last_result = {"course": id, "time": t, "medal": medal, "place": place, "first": rec.first, "improved": rec.improved, "record": rec.record, "coins": int(rw.coins), "xp": int(rw.xp)}
	if game.audio != null and place <= 1:
		game.audio.play_sfx("race_win")
	var head := "Về đích! " + RaceRules.fmt(t)
	if place > 0:
		head += " · " + ["", "Về nhất", "Về nhì", "Về ba"][clampi(place, 1, 3)]
	var lines: Array = []
	lines.append("VỀ ĐÍCH" if place == 0 else ["", "VỀ NHẤT", "VỀ NHÌ", "VỀ BA"][clampi(place, 1, 3)] + " / 3")
	lines.append("Huy chương " + RaceRules.medal_name(medal) if medal > 0 else "Chưa đạt huy chương")
	if rec.record:
		lines.append("Kỷ lục mới!" if not rec.first else "Kỷ lục đầu tiên!")
	if not gains.is_empty():
		lines.append(" ".join(gains))
	var toast := head
	if medal > 0:
		toast += " · HC " + RaceRules.medal_name(medal)
	if rec.improved:
		toast += " · Kỷ lục mới!"
	if not gains.is_empty():
		toast += " · " + " ".join(gains)
	game._toast(toast, true)
	hud.show_result(RaceRules.fmt(t), lines, Color(0.93, 0.8, 0.55) if medal == 3 else Color(0.55, 0.85, 0.55), 7.0)
	_marker.visible = false
	_refresh_board(id)
	_release()
	_reset_in = 8.0
	if game.has_method("save_now"):
		game.save_now()


func _update_marker() -> void:
	if not RaceRules.active(run):
		_marker.visible = false
		return
	var g: Dictionary = course.gates[RaceRules.next_gate(run)]
	var p: Vector3 = g.pos
	var h := 4.0 if course.bike else (2.2 if float(g.get("r", 0.0)) <= 0.0 else 4.6)
	_marker.global_position = p + Vector3(0.0, h, 0.0)
	_marker.visible = true


func _update_hud() -> void:
	if run.is_empty() or hud == null:
		return
	var gates_n: int = int(run.n)
	var gate_text := "CỔNG %d/%d" % [RaceRules.gate_in_lap(run), gates_n]
	if int(run.laps) > 1:
		gate_text = "VÒNG %d/%d · CỔNG %d/%d" % [RaceRules.lap(run), int(run.laps), RaceRules.gate_in_lap(run), gates_n]
	var place_text := ""
	if course.get("closed", false):
		place_text = "HẠNG %d/%d" % [race_place(), riders.size() + 1]
	if run.state == "countdown" or run.state == "running":
		hud.set_status(RaceRules.fmt(float(run.time)), gate_text, place_text)


# The player's current place in the loop race (1-based).
func race_place() -> int:
	return RaceRules.place(player_s, rider_progress())


# --- the test autopilot ------------------------------------------------------------------

# Steers the bike along the course (a look-ahead point), pedals, and brakes
# for the bends: the ride VerifyGame and the captures use. It only sets
# Bicycle.input_override, so the bike's own physics does the riding.
func _autopilot() -> void:
	var b = game.bike
	if b == null or not b.riding():
		return
	var p: Vector3 = game.player.global_position
	var pr := project(course, p, _idx)
	var s: float = pr[0]
	var look := _pos_at(course, s + clampf(b.speed * 0.6, 1.5, 7.0))
	var want := atan2(look.x - p.x, look.z - p.z)
	var err := wrapf(want - float(b.heading), -PI, PI)
	var k := _max_kappa(course, s, s + 4.0 + float(b.speed) * 1.3)
	var vmax := sqrt((3.6 if course.closed else 2.0) / maxf(k, 0.004))
	var over: float = float(b.speed) - vmax
	b.input_override = {
		"throttle": 1.0 if over < -0.4 else 0.0,
		"steer": clampf(err * 3.0, -1.0, 1.0),
		"brake": 1.0 if over > 0.3 else 0.0,
		"hard": over > (2.0 if course.closed else 0.6),
		"sprint": autopilot_sprint and over < -2.0,
	}


# --- save ---------------------------------------------------------------------------

func to_dict() -> Dictionary:
	return records.duplicate(true)


func from_dict(d: Dictionary) -> void:
	records = {}
	for id in d:
		var r = d[id]
		if r is Dictionary and RaceRules.COURSES.has(str(id)):
			records[str(id)] = {"best": float(r.get("best", -1.0)), "runs": int(r.get("runs", 0)), "medal": int(r.get("medal", 0))}
	for id in courses:
		_refresh_board(str(id))

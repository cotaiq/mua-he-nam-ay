extends Node3D
# Wave 4, Task 4: Hang Dơi, a limestone cave in the north face of the main
# summit. Everything is procedural and built from the baked mountain
# heightfield (RealismMountains.gd):
#
#  * the mouth sits at the foot of a 6 m cliff band (a strata riser) north of
#    the main summit; a small side trail, found with a grade-limited search
#    on the heightfield, leads down to it from the footpath's end;
#  * the tunnel is a sweep along a Catmull-Rom centreline (about 88 m) of a
#    noisy elliptic cross-section cut flat at the floor: a small chamber with
#    a puddle, a winding passage, the big chamber (about 19 m across, flat
#    floor: Sói đầu đàn's den, see big_chamber_center()) and an end alcove
#    holding the first treasure chest. Normals face inward (the walls are
#    seen from inside), the collision is a trimesh of the same triangles;
#  * the heightfield can't have holes, so around the mouth three things
#    happen together: the terrain chunks there draw with a copy of the
#    terrain shader that discards the tunnel's entrance volume, a thick rock
#    lip (an outer shell around the first metres of the tube) closes the gap
#    between the cut and the tunnel, and the colliders of those chunks become
#    trimeshes without the cells that would block the entrance;
#  * inside it is black: the cave shader fades the ambient (sky + GI) term
#    with depth, the deep part is not lit by the sun at all, and while the
#    camera is inside, the environment's ambient/GI/fog contribution is
#    dimmed (so the player is not lit by the sky either). The flashlight
#    (den_pin) is the only light, apart from faintly glowing moss.
#
# Hooked into SceneRebuilder.gd only through its `_cave_*` functions.

const Items = preload("res://game/life/shops/Items.gd")
const CHUNK: int = preload("res://RealismMountains.gd").CHUNK

const MOUTH_GUESS := Vector2(68.0, -377.5)
const INTO := Vector2(-0.268, 0.964) # into the mountain, square to the cliff band
const SEG := 48 # vertices around the cross-section
const STEP := 0.5 # m between cross-sections
const K_CUT := 0.55 # floor plane: this many half-heights below the ellipse centre
const S_START := -1.4 # the tube starts this far in front of the face (its walls are pushed into the rock)
const HOLE_START := -1.3 # the terrain is cut from here...
const HOLE_END := 3.5 # ...to here
const HOLE_WOBBLE := 0.1 # the cut's edge wobbles by this fraction of the radius
const DARK_LAYER := 1 << 19 # render layer 20: deep cave rock, which the sun never lights
const CAVE_LAYER := 1 << 10 # physics layer 11: cave rock (camera rays)
const DEEP_S := 8.5
# centreline control points in the mouth frame: (along INTO, to the right)
const PATH := [Vector2(-3.0, 0.0), Vector2(0.0, 0.0), Vector2(8.0, 0.0), Vector2(15.0, -1.5), Vector2(22.0, -3.5), Vector2(29.0, -3.0), Vector2(36.0, 0.5), Vector2(43.0, 4.5), Vector2(50.0, 6.0), Vector2(60.0, 6.5), Vector2(70.0, 7.0), Vector2(76.0, 5.5), Vector2(82.0, 3.0), Vector2(87.5, 1.5)]
const SMALL_CHAMBER := Vector3(19.5, 28.5, 4.0) # plateau start, end, ramp (s)
const BIG_CHAMBER := Vector3(54.0, 70.0, 5.5)
const ALCOVE := Vector3(82.0, 86.0, 2.5)
const POTHOLE := Vector3(24.5, -0.8, 0.3) # s, l, depth: the puddle's hollow
const NAME := "Hang Dơi"

var game
var mtn
var ok := false
var mouth := Vector3.ZERO # centre of the mouth at the foot of the cliff, floor level
var fwd := Vector3.FORWARD # horizontal, into the mountain
var right := Vector3.RIGHT
var floor0 := 0.0 # floor height at the mouth
var end_s := 0.0
# cross-sections every STEP metres of centreline
var ring_s := PackedFloat32Array()
var ring_c := PackedVector3Array() # centreline at floor height
var ring_t := PackedVector3Array() # horizontal tangent
var ring_r := PackedVector3Array() # horizontal right
var ring_a := PackedFloat32Array() # half width
var ring_b := PackedFloat32Array() # half height
var ring_f := PackedFloat32Array() # floor height
var bbox := Rect2()
var y_range := Vector2.ZERO
var side_trail: Array = [] # Vector3, footpath end -> mouth apron
var removed_cells := {} # Vector2i heightfield cell -> true (no terrain collision)
var cover_min := INF # least rock between the tunnel's crown and the surface past the mouth
var cover_at := 0.0
var body: StaticBody3D
var tube_meshes: Array = []
var _noise := FastNoiseLite.new()
var _noise2 := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
# darkness / environment override
var darkness := 0.0 # 0 outside .. 1 deep inside (camera)
var extra_darkness := 0.0 # set each frame by SceneRebuilder: the secret cave's darkness (game/cave2/SecretCave.gd)
var _env_base := {}
var _motes: Node3D
var _hint_cool := 0.0
var _was_at_mouth := false
# flashlight
var flashlight_on := false
var spot: SpotLight3D
var spot_glow: OmniLight3D
var mouth_light: SpotLight3D # the sky's light spilling in through the mouth
var jungle # game/mountain/CaveJungle.gd: the forest, moss and vines round the mouth


func _init() -> void:
	name = "Cave"
	_noise.seed = 4417
	_noise.frequency = 0.22
	_noise.fractal_octaves = 3
	_noise2.seed = 991
	_noise2.frequency = 0.9
	_noise2.fractal_octaves = 2


# ---------------------------------------------------------------- plan
# Pure data from the heightfield: the mouth, the centreline and the
# cross-sections. Used by the scene build and by the unit tests.

func plan(m) -> bool:
	mtn = m
	if mtn == null or not mtn.ok:
		return false
	fwd = Vector3(INTO.x, 0.0, INTO.y).normalized()
	right = Vector3(-fwd.z, 0.0, fwd.x)
	var g := Vector3(MOUTH_GUESS.x, 0.0, MOUTH_GUESS.y)
	# the apron: flat ground in front of the cliff
	var samples: Array[float] = []
	for s in [-2.0, -3.0, -4.0]:
		for l in [-1.2, 0.0, 1.2]:
			var q: Vector3 = g + fwd * s + right * l
			samples.append(mtn.height(q.x, q.z))
	samples.sort()
	floor0 = samples[samples.size() / 2] + 0.02
	# the foot of the cliff face: where the ground rises a metre above the apron
	var face := 0.0
	var s2 := -3.0
	while s2 < 5.0:
		var q2: Vector3 = g + fwd * s2
		if mtn.height(q2.x, q2.z) > floor0 + 1.0:
			face = s2
			break
		s2 += 0.05
	mouth = Vector3(g.x, floor0, g.z) + fwd * (face - 0.35)
	_build_rings()
	_measure_cover()
	ok = ring_s.size() > 10
	return ok


func _world(p: Vector2) -> Vector3:
	return mouth + fwd * p.x + right * p.y


func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _plateau(s: float, a: float, b: float, ramp: float) -> float:
	return smoothstep(a - ramp, a, s) * (1.0 - smoothstep(b, b + ramp, s))


# Nominal half width / half height of the cross-section at s.
func profile(s: float) -> Vector2:
	var o := profile_open(s)
	var e := closing(s)
	return Vector2(lerpf(o.x, 0.05, e), lerpf(o.y, 0.05, e))


# The same before the far end's dome closes it.
func profile_open(s: float) -> Vector2:
	var a := 2.35
	var b := 1.95
	var m := 1.0 - smoothstep(5.0, 10.0, s)
	a = lerpf(a, 2.6, m)
	b = lerpf(b, 2.1, m)
	var c1 := _plateau(s, SMALL_CHAMBER.x, SMALL_CHAMBER.y, SMALL_CHAMBER.z)
	a = lerpf(a, 5.4, c1)
	b = lerpf(b, 3.0, c1)
	var c2 := _plateau(s, BIG_CHAMBER.x, BIG_CHAMBER.y, BIG_CHAMBER.z)
	a = lerpf(a, 9.8, c2)
	b = lerpf(b, 4.5, c2)
	var c3 := _plateau(s, ALCOVE.x, ALCOVE.y, ALCOVE.z)
	a = lerpf(a, 3.0, c3)
	b = lerpf(b, 2.35, c3)
	return Vector2(a, b)


# 0 .. 1 over the last metres: the far end closes as a rounded dome.
func closing(s: float) -> float:
	var e := smoothstep(end_s - 4.5, end_s, s)
	return 1.0 - sqrt(maxf(0.0, 1.0 - e * e))


# The cross-section's centre height above the floor: it stays put while the
# far end closes (so the dome rounds off at mid height, floor and all).
func centre_height(s: float) -> float:
	return K_CUT * profile_open(s).y


# Floor height along the centreline: a gentle drop into the mountain, flat
# through the big chamber.
func floor_s(s: float) -> float:
	return floor0 - 1.5 * smoothstep(4.0, 34.0, s) - 0.35 * smoothstep(42.0, 52.0, s)


# Hollows in the floor (the puddle), metres below floor_s.
func dip(s: float, l: float) -> float:
	var ds := s - POTHOLE.x
	var dl := l - POTHOLE.y
	return POTHOLE.z * exp(-(ds * ds) / 5.0 - (dl * dl) / 4.0)


func floor_half_width(s: float) -> float:
	return profile(s).x * sqrt(1.0 - K_CUT * K_CUT)


func _build_rings() -> void:
	# dense samples of the spline, with arc length
	var pts: Array[Vector2] = []
	var n := PATH.size()
	for i in range(n - 1):
		var p0: Vector2 = PATH[maxi(i - 1, 0)]
		var p1: Vector2 = PATH[i]
		var p2: Vector2 = PATH[i + 1]
		var p3: Vector2 = PATH[mini(i + 2, n - 1)]
		for k in 40:
			pts.append(_catmull(p0, p1, p2, p3, float(k) / 40.0))
	pts.append(PATH[n - 1])
	var arc: Array[float] = [0.0]
	for i in range(1, pts.size()):
		arc.append(arc[i - 1] + pts[i].distance_to(pts[i - 1]))
	# s = 0 at the face (the second control point)
	var s0 := arc[40]
	end_s = arc[arc.size() - 1] - s0 - 0.6
	ring_s.clear()
	ring_c.clear()
	ring_t.clear()
	ring_r.clear()
	ring_a.clear()
	ring_b.clear()
	ring_f.clear()
	var s := S_START
	var k2 := 0
	while s <= end_s + 0.001:
		var target := s + s0
		while k2 < arc.size() - 2 and arc[k2 + 1] < target:
			k2 += 1
		var span := maxf(arc[k2 + 1] - arc[k2], 0.0001)
		var u := clampf((target - arc[k2]) / span, 0.0, 1.0)
		var p2d: Vector2 = pts[k2].lerp(pts[k2 + 1], u)
		var tan2d: Vector2 = (pts[k2 + 1] - pts[k2]).normalized()
		var c := _world(p2d)
		var t3 := (fwd * tan2d.x + right * tan2d.y).normalized()
		var fl := floor_s(s)
		c.y = fl
		ring_s.append(s)
		ring_c.append(c)
		ring_t.append(t3)
		ring_r.append(Vector3(-t3.z, 0.0, t3.x))
		var pr := profile(s)
		ring_a.append(pr.x)
		ring_b.append(pr.y)
		ring_f.append(fl)
		s += STEP * (0.5 if s < HOLE_END + 1.0 else 1.0)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var ylo := INF
	var yhi := -INF
	for i in ring_s.size():
		var c: Vector3 = ring_c[i]
		var reach := ring_a[i] * 1.3 + 2.0
		lo = Vector2(minf(lo.x, c.x - reach), minf(lo.y, c.z - reach))
		hi = Vector2(maxf(hi.x, c.x + reach), maxf(hi.y, c.z + reach))
		ylo = minf(ylo, ring_f[i])
		yhi = maxf(yhi, ring_f[i] + ring_b[i] * (1.0 + K_CUT) * 1.2)
	bbox = Rect2(lo, hi - lo)
	y_range = Vector2(ylo - 2.0, yhi + 1.0)


# The rock over the tunnel's crown, past the cut at the mouth (the tube must
# never break the surface where the terrain isn't cut).
func _measure_cover() -> void:
	cover_min = INF
	for i in ring_s.size():
		if ring_s[i] < HOLE_END + 0.5:
			continue
		var top := ring_f[i] + ring_b[i] * (1.0 + K_CUT) * 1.16
		for l in [-0.9, -0.5, 0.0, 0.5, 0.9]:
			var w: Vector3 = ring_c[i] + ring_r[i] * ring_a[i] * l
			var yl: float = ring_f[i] + ring_b[i] * (K_CUT + sqrt(1.0 - l * l)) * 1.16
			var c: float = mtn.height(w.x, w.z) - (yl if absf(l) > 0.01 else top)
			if c < cover_min:
				cover_min = c
				cover_at = ring_s[i]


# ---------------------------------------------------------------- queries

func nearest_ring(x: float, z: float) -> int:
	var best := -1
	var best_d := INF
	for i in ring_s.size():
		var c: Vector3 = ring_c[i]
		var d := (c.x - x) * (c.x - x) + (c.z - z) * (c.z - z)
		if d < best_d:
			best_d = d
			best = i
	return best


# (s, l, height above the floor) of a world point, in the frame of the
# nearest cross-section.
func local(p: Vector3) -> Vector3:
	var i := nearest_ring(p.x, p.z)
	if i < 0:
		return Vector3(-INF, 0.0, 0.0)
	var d: Vector3 = p - ring_c[i]
	var s: float = ring_s[i] + d.x * ring_t[i].x + d.z * ring_t[i].z
	var l: float = d.x * ring_r[i].x + d.z * ring_r[i].z
	return Vector3(s, l, p.y - ring_f[i])


func _near_box(x: float, z: float) -> bool:
	return ok and bbox.has_point(Vector2(x, z))


# Inside the tunnel's (nominal) volume, grown by `margin` metres.
func inside(p: Vector3, margin := 0.0) -> bool:
	if not _near_box(p.x, p.z) or p.y < y_range.x or p.y > y_range.y:
		return false
	var q := local(p)
	if q.x < S_START or q.x > end_s:
		return false
	var pr := profile(q.x)
	var yc := centre_height(q.x)
	if q.z < -0.3 - margin:
		return false
	var e := Vector2(q.y / (pr.x + margin), (q.z - yc) / (pr.y + margin))
	return e.length_squared() < 1.0


# Where the player stands inside the tunnel, or -INF when (x, ref_y, z) is
# not in it (SceneRebuilder._ground_height asks through _cave_ground).
func ground_at(x: float, z: float, ref_y: float) -> float:
	if not _near_box(x, z) or ref_y < y_range.x or ref_y > y_range.y:
		return -INF
	var q := local(Vector3(x, ref_y, z))
	if q.x < -0.3 or q.x > end_s:
		return -INF
	var pr := profile(q.x)
	if absf(q.y) > pr.x * sqrt(1.0 - K_CUT * K_CUT) + 0.5:
		return -INF
	if q.z < -1.6 or q.z > pr.y * (1.0 + K_CUT) + 0.6:
		return -INF
	return floor_s(q.x) - dip(q.x, q.y)


# 0 outside .. 1 deep inside: how dark it is at p.
func darkness_at(p: Vector3) -> float:
	if not inside(p, 0.6):
		return 0.0
	return smoothstep(1.5, 11.0, local(p).x)


func big_chamber_center() -> Vector3:
	var s := (BIG_CHAMBER.x + BIG_CHAMBER.y) * 0.5
	return point_at(s, 0.0)


# World point on the floor at (s, l).
func _ring_at(s: float) -> int:
	return clampi(ring_s.bsearch(s), 0, ring_s.size() - 1)


func point_at(s: float, l: float) -> Vector3:
	var i := _ring_at(s)
	var p: Vector3 = ring_c[i] + ring_r[i] * l
	p.y = floor_s(ring_s[i]) - dip(ring_s[i], l)
	return p


func tangent_at(s: float) -> Vector3:
	var i := _ring_at(s)
	return ring_t[i]


# The flat floor of the big chamber: (width across, length along) in metres.
func big_chamber_floor() -> Vector2:
	var s := (BIG_CHAMBER.x + BIG_CHAMBER.y) * 0.5
	var across := floor_half_width(s) * 2.0
	var along := 0.0
	var t := BIG_CHAMBER.x - BIG_CHAMBER.z
	while t < BIG_CHAMBER.y + BIG_CHAMBER.z:
		if floor_half_width(t) * 2.0 >= 14.0:
			along += 0.25
		t += 0.25
	return Vector2(across, along)


func apron_point() -> Vector3:
	var p := mouth - fwd * 5.0
	p.y = mtn.height(p.x, p.z)
	return p


func chest_spot() -> Dictionary:
	var s := (ALCOVE.x + ALCOVE.y) * 0.5 + 0.8
	return {"pos": point_at(s, 0.3), "facing": -tangent_at(s)}


# A walking route from the apron to the chest: the centreline every 3 m.
func walk_route() -> Array:
	var out: Array = [apron_point(), point_at(-1.0, 0.0)]
	var s := 2.0
	var stop: float = (ALCOVE.x + ALCOVE.y) * 0.5 - 0.6
	while s < stop:
		out.append(point_at(s, 0.0))
		s += 3.0
	out.append(point_at(stop, 0.0))
	return out


func at_mouth(p: Vector3) -> bool:
	if not ok:
		return false
	var d := p - mouth
	var s := d.dot(fwd)
	var l := d.dot(right)
	return s > -4.5 and s < 4.0 and absf(l) < 4.0 and absf(p.y - floor0) < 3.0


# ---------------------------------------------------------------- build

func setup(g) -> void:
	game = g
	if not plan(g.mountains):
		push_warning("Cave: no mountain heightfield, no cave")
		return
	g.scene_root.add_child(self)
	var realism = g.realism
	_sculpt_apron()
	var mat := _rock_material(realism)
	_build_tube(mat)
	_build_formations(mat)
	_build_puddle(realism)
	_build_mouth_rocks(mat)
	_build_mouth_rim()
	_build_mouth_light()
	_cut_terrain()
	_paint_ground()
	_clear_vegetation()
	# the dense, gloomy jungle round the mouth, its moss and its vines
	jungle = preload("res://game/mountain/CaveJungle.gd").new()
	jungle.build(self)
	if realism != null and realism.sun != null:
		realism.sun.light_cull_mask &= ~DARK_LAYER
	_build_flashlight()
	# fainting puts the torch out: the player wakes at the road, in daylight
	if g.combat != null and g.combat.has_signal("fainted"):
		g.combat.fainted.connect(func(): flashlight_on = false)
	print("CAVE %s: mouth %s, %d m of tunnel, big chamber at %s (floor %.1f x %.1f m), %d terrain cells opened, rock cover >= %.1f m (at s %.1f), side trail %d pts" % [NAME, mouth, int(end_s), big_chamber_center(), big_chamber_floor().x, big_chamber_floor().y, removed_cells.size(), cover_min, cover_at, side_trail.size()])


func _rock_material(realism) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/realism_cave.gdshader")
	if realism != null:
		m.set_shader_parameter("albedo_layers", realism.albedo_layers)
		m.set_shader_parameter("pack_layers", realism.pack_layers)
		m.set_shader_parameter("noise_tex", realism.noise_tex)
		m.set_shader_parameter("luma_rock", realism.layer_luma[8])
		m.set_shader_parameter("luma_dirt", realism.layer_luma[1])
	return m


# Vertex of cross-section i at angle index j (inner surface).
func _inner_vertex(i: int, j: int) -> Vector3:
	var s: float = ring_s[i]
	var a: float = ring_a[i]
	var b: float = ring_b[i]
	var th := TAU * float(j) / float(SEG)
	var c: Vector3 = ring_c[i]
	var yc := centre_height(s)
	var base := c + ring_r[i] * (a * cos(th)) + Vector3(0.0, yc + b * sin(th), 0.0)
	var chamber := maxf(_plateau(s, SMALL_CHAMBER.x, SMALL_CHAMBER.y, SMALL_CHAMBER.z), _plateau(s, BIG_CHAMBER.x, BIG_CHAMBER.y, BIG_CHAMBER.z))
	var e := _noise.get_noise_3dv(base * 0.9) * lerpf(0.13, 0.17, chamber) + _noise2.get_noise_3dv(base) * 0.045
	if sin(th) > 0.25:
		e += _noise2.get_noise_3dv(base * 2.3 + Vector3(7, 3, 1)) * 0.03 # knobbly roof
	# Through the cliff the wall starts exactly on the edge of the terrain's
	# cut (same wobble texel as the terrain shader), so rock meets rock with
	# no gap or flap, then the passage opens up behind the lip.
	var mouth_w := 1.0 - smoothstep(HOLE_END + 0.5, HOLE_END + 3.0, s)
	var lip := hole_factor(th) - 1.0 + 0.012
	var e_open := maxf(lip, 0.2 + 0.1 * clampf(_noise.get_noise_3dv(base * 1.4 + Vector3(3, 9, 2)) * 1.6, -1.0, 1.0))
	var e_mouth := lerpf(lip, e_open, smoothstep(2.0, 3.5, s))
	e = lerpf(e, e_mouth, mouth_w)
	var fade := smoothstep(end_s - 5.0, end_s - 2.0, s)
	e *= 1.0 - fade
	var lat := a * cos(th) * (1.0 + e)
	var up := yc + b * sin(th) * (1.0 + e)
	var v := c + ring_r[i] * lat
	if up < 0.0:
		up = -dip(s, lat) + _noise2.get_noise_3dv(base * 1.7) * 0.03
		if s < 1.5:
			# at the mouth the floor tucks just under the apron's ground
			up = minf(up, mtn.height(v.x, v.z) - 0.04 - c.y)
	return v + Vector3(0.0, up, 0.0)


# True when point v is inside the rock: under the terrain surface, and that
# bit of surface is not cut away by the mouth's hole (realism_mountain's
# CAVE_HOLE test, reproduced).
func _covered(v: Vector3) -> bool:
	var h: float = mtn.height(v.x, v.z)
	if v.y > h - 0.03:
		return false
	var d := Vector3(v.x, h, v.z) - mouth
	var sa := d.dot(fwd)
	if sa < HOLE_START or sa > HOLE_END:
		return true
	var pr := profile(0.0)
	var ce := Vector2(d.dot(right) / pr.x, (d.y - K_CUT * pr.y) / pr.y)
	var cut := ce.length() < hole_factor(atan2(ce.y, ce.x)) and (d.y > 0.06 or sa > 0.0)
	return not cut


# The terrain cut's radius factor at cross-section angle th: 1 +- HOLE_WOBBLE,
# read from the same noise texel realism_mountain.gdshader uses (mip 0).
var _hole_noise: Image


func hole_factor(th: float) -> float:
	if _hole_noise == null:
		var tex: Texture2D = game.realism.noise_tex if game != null and game.realism != null else load("res://assets/textures/noise_rgba.png")
		_hole_noise = tex.get_image()
		if _hole_noise.is_compressed():
			_hole_noise.decompress()
	var uv := Vector2(cos(th), sin(th)) * 0.23 + Vector2(0.61, 0.41)
	var w := _hole_noise.get_width()
	var h := _hole_noise.get_height()
	var fx := uv.x * w - 0.5
	var fy := uv.y * h - 0.5
	var x0 := floori(fx)
	var y0 := floori(fy)
	var tx := fx - x0
	var ty := fy - y0
	var c00 := _hole_noise.get_pixel(posmod(x0, w), posmod(y0, h)).r
	var c10 := _hole_noise.get_pixel(posmod(x0 + 1, w), posmod(y0, h)).r
	var c01 := _hole_noise.get_pixel(posmod(x0, w), posmod(y0 + 1, h)).r
	var c11 := _hole_noise.get_pixel(posmod(x0 + 1, w), posmod(y0 + 1, h)).r
	var r := lerpf(lerpf(c00, c10, tx), lerpf(c01, c11, tx), ty)
	return 1.0 + HOLE_WOBBLE * (r * 2.0 - 1.0)


var _open_air := {} # tube vertex index -> true: in front of the cliff, in the open


func _build_tube(mat: Material) -> void:
	_open_air.clear()
	var count := ring_s.size()
	var inner := PackedVector3Array()
	var colors := PackedColorArray()
	inner.resize(count * SEG)
	colors.resize(count * SEG)
	for i in count:
		var s: float = ring_s[i]
		var depth := smoothstep(1.5, 13.0, s)
		for j in SEG:
			var v := _inner_vertex(i, j)
			var th := TAU * float(j) / float(SEG)
			var sn := sin(th)
			# through the cliff face nothing of the tube may stand out in the
			# open: its wall triangles in front of the cut are left out (the
			# collar behind shows through the ragged edge)
			if s < HOLE_END + 1.0 and sn > -K_CUT * 0.98 and not _covered(v):
				_open_air[i * SEG + j] = true
			inner[i * SEG + j] = v
			var wet := 0.18 if sn < -0.35 else 0.0
			var q := local(v)
			wet = maxf(wet, clampf(dip(s, q.y) / POTHOLE.z * 1.6, 0.0, 0.85))
			var moss := 0.0
			if s > 12.0 and sn > -0.55 and sn < 0.4:
				moss = smoothstep(0.5, 0.65, _noise.get_noise_3dv(v * 0.8 + Vector3(40, 0, 0))) * 0.8
			colors[i * SEG + j] = Color(depth, wet, moss)
	# two meshes: the entrance (lit by the sun through the mouth, drawn
	# double-sided where its edge meets the cliff) and the deep tunnel
	# (render layer 20, which the sun skips)
	var split := 0
	while split < count - 1 and ring_s[split] < DEEP_S:
		split += 1
	_tube_part(inner, colors, 0, split, mat, 1)
	_tube_part(inner, colors, split, count - 1, mat, DARK_LAYER)
	_build_collar(mat)


# A hidden collar of rock just behind the cliff around the mouth: wherever
# the 1 m heightfield's cut leaves a crack between the terrain and the tube,
# the crack shows this stone instead of the sky. Its vertices are pushed
# into the rock like the tube's, so nothing of it stands out in the open.
func _build_collar(mat: Material) -> void:
	var mat2: ShaderMaterial = (mat as ShaderMaterial).duplicate()
	var sh := Shader.new()
	sh.code = (mat as ShaderMaterial).shader.code.replace("cull_back", "cull_disabled")
	mat2.shader = sh
	var rings: Array = []
	for i in ring_s.size():
		if ring_s[i] > HOLE_END + 0.4:
			break
		rings.append(i)
	if rings.size() < 2:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in rings:
		var a: float = ring_a[i]
		var b: float = ring_b[i]
		var c: Vector3 = ring_c[i]
		for j in SEG:
			var th := TAU * float(j) / float(SEG)
			var f := hole_factor(th) + 0.3
			var v: Vector3 = c + ring_r[i] * (a * f * cos(th)) + Vector3(0.0, K_CUT * b + b * f * sin(th), 0.0)
			var guard := 0
			while not _covered(v) and guard < 140:
				v += fwd * 0.05
				guard += 1
			st.set_color(Color(0.1, 0.0, 0.0))
			st.add_vertex(v)
	for k in rings.size() - 1:
		for j in SEG:
			var j2 := (j + 1) % SEG
			var a2 := k * SEG + j
			var b2 := k * SEG + j2
			var c2 := (k + 1) * SEG + j
			var d2 := (k + 1) * SEG + j2
			for idx in [a2, c2, b2, b2, c2, d2]:
				st.add_index(idx)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Cave mouth collar"
	mi.mesh = st.commit()
	mi.material_override = mat2
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	add_child(mi)


func _tube_part(inner: PackedVector3Array, colors: PackedColorArray, from_ring: int, to_ring: int, mat: Material, layers: int) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	for i in range(from_ring, to_ring + 1):
		for j in SEG:
			var k := i * SEG + j
			st.set_color(colors[k])
			st.add_vertex(inner[k])
	var o := from_ring * SEG
	for i in range(0, to_ring - from_ring):
		for j in SEG:
			var j2 := (j + 1) % SEG
			var a := i * SEG + j
			var b := i * SEG + j2
			var c := (i + 1) * SEG + j
			var d := (i + 1) * SEG + j2
			# inward-facing: seen from inside the tube these are clockwise
			for tri in [[a, c, b], [b, c, d]]:
				if _open_air.has(o + tri[0]) or _open_air.has(o + tri[1]) or _open_air.has(o + tri[2]):
					continue
				for idx in tri:
					st.add_index(idx)
				faces.append_array([inner[o + tri[0]], inner[o + tri[1]], inner[o + tri[2]]])
	if to_ring == ring_s.size() - 1:
		# the far end: the last cross-section is closed with a fan to its
		# centre (same winding as the walls, facing back into the tunnel)
		var tip: Vector3 = ring_c[to_ring] + Vector3(0.0, centre_height(ring_s[to_ring]), 0.0) + ring_t[to_ring] * 0.05
		var ci := (to_ring - from_ring + 1) * SEG
		st.set_color(colors[to_ring * SEG])
		st.add_vertex(tip)
		var last := (to_ring - from_ring) * SEG
		for j in SEG:
			var j2 := (j + 1) % SEG
			for idx in [last + j, ci, last + j2]:
				st.add_index(idx)
			faces.append_array([inner[o + last + j], tip, inner[o + last + j2]])
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Cave tunnel %d-%d" % [from_ring, to_ring]
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.layers = layers
	# the walls are seen from inside: both sides must block the sun
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	add_child(mi)
	tube_meshes.append(mi)
	_add_collision(faces, "Cave collision %d" % from_ring)


func _add_collision(faces: PackedVector3Array, label: String) -> void:
	if body == null:
		body = StaticBody3D.new()
		body.name = "Cave rock"
		body.collision_layer = 1 | CAVE_LAYER
		add_child(body)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var cs := CollisionShape3D.new()
	cs.name = label
	cs.shape = shape
	body.add_child(cs)


# Stalactites from the roof, a few stalagmites along the chamber walls.
func _build_formations(mat: Material) -> void:
	_rng.seed = 7071
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_tites := 0
	var n_mites := 0
	for i in ring_s.size():
		var s: float = ring_s[i]
		if s < 6.0 or s > end_s - 3.5:
			continue
		var chamber := maxf(_plateau(s, SMALL_CHAMBER.x, SMALL_CHAMBER.y, SMALL_CHAMBER.z), _plateau(s, BIG_CHAMBER.x, BIG_CHAMBER.y, BIG_CHAMBER.z) * 1.2)
		var depth := smoothstep(0.5, 10.0, s)
		var tries := 1 + int(chamber * 3.0)
		for k in tries:
			if _rng.randf() > lerpf(0.12, 0.55, clampf(chamber, 0.0, 1.0)):
				continue
			var j := int(SEG * 0.25 + _rng.randf_range(-0.2, 0.2) * SEG) % SEG
			var root := _inner_vertex(i, j)
			var length := _rng.randf_range(0.25, 0.8) + chamber * _rng.randf_range(0.2, 1.3)
			_cone(st, root + Vector3(0.0, 0.3, 0.0), Vector3(0.0, -1.0, 0.0), length + 0.3, 0.05 + length * 0.13, Color(depth, 0.65, 0.0))
			n_tites += 1
		if chamber > 0.5 and _rng.randf() < 0.32:
			var side := 1.0 if _rng.randf() < 0.5 else -1.0
			var hw := floor_half_width(s)
			var l := side * hw * _rng.randf_range(0.72, 0.9)
			var p: Vector3 = ring_c[i] + ring_r[i] * l
			p.y = floor_s(s) - dip(s, l) - 0.15
			var hgt := _rng.randf_range(0.3, 0.95)
			_cone(st, p, Vector3.UP, hgt + 0.15, 0.1 + hgt * 0.2, Color(depth, 0.4, 0.0))
			n_mites += 1
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Cave formations"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.layers = DARK_LAYER
	add_child(mi)
	print("CAVE formations: %d stalactites, %d stalagmites" % [n_tites, n_mites])


# A lumpy tapering cone from `root` along `dir` (unit), `length` long.
func _cone(st: SurfaceTool, root: Vector3, dir: Vector3, length: float, radius: float, col: Color) -> void:
	var sides := 7
	var rows := 5
	var side := dir.cross(Vector3.RIGHT).normalized()
	if side.length() < 0.1:
		side = dir.cross(Vector3.FORWARD).normalized()
	var side2 := dir.cross(side).normalized()
	var bend := Vector3(_rng.randf_range(-0.06, 0.06), 0.0, _rng.randf_range(-0.06, 0.06)) * length
	var verts: Array = []
	for r in rows:
		var t := float(r) / float(rows - 1)
		var rad := radius * pow(1.0 - t, 1.35) + 0.004
		var c := root + dir * length * t + bend * t * t
		var ring: Array = []
		for k in sides:
			var a := TAU * float(k) / float(sides)
			var wob := 1.0 + 0.18 * sin(a * 3.0 + r * 1.7 + root.x)
			ring.append(c + (side * cos(a) + side2 * sin(a)) * rad * wob)
		verts.append(ring)
	var tip := root + dir * (length + radius * 0.3) + bend
	# outward faces: probe the winding with the first quad and flip if needed
	var flip := false
	var a0: Vector3 = verts[0][0]
	var b0: Vector3 = verts[0][1]
	var c0: Vector3 = verts[1][0]
	var nrm := (b0 - a0).cross(c0 - a0) # front normal of (a, c, b) order
	var out := (a0 - root).normalized()
	flip = nrm.dot(out) < 0.0
	for r in rows - 1:
		for k in sides:
			var k2 := (k + 1) % sides
			var a: Vector3 = verts[r][k]
			var b: Vector3 = verts[r][k2]
			var c: Vector3 = verts[r + 1][k]
			var d: Vector3 = verts[r + 1][k2]
			var tris := [a, c, b, b, c, d] if not flip else [a, b, c, b, d, c]
			for v in tris:
				st.set_color(col)
				st.add_vertex(v)
	for k in sides:
		var k2 := (k + 1) % sides
		var a: Vector3 = verts[rows - 1][k]
		var b: Vector3 = verts[rows - 1][k2]
		var tris2 := [a, tip, b] if not flip else [a, b, tip]
		for v in tris2:
			st.set_color(col)
			st.add_vertex(v)


# A still, black puddle in the small chamber's hollow.
func _build_puddle(realism) -> void:
	var c := point_at(POTHOLE.x, POTHOLE.y)
	var level := floor_s(POTHOLE.x) - POTHOLE.z * 0.45
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 28
	var rad := 2.6
	var t := tangent_at(POTHOLE.x)
	var r := Vector3(-t.z, 0.0, t.x)
	var centre := Vector3(c.x, level, c.z)
	for k in sides:
		var a0 := TAU * float(k) / sides
		var a1 := TAU * float(k + 1) / sides
		var p0 := centre + (t * cos(a0) * rad * 1.1 + r * sin(a0) * rad)
		var p1 := centre + (t * cos(a1) * rad * 1.1 + r * sin(a1) * rad)
		st.set_normal(Vector3.UP)
		st.add_vertex(centre)
		st.set_normal(Vector3.UP)
		st.add_vertex(p0)
		st.set_normal(Vector3.UP)
		st.add_vertex(p1)
	var mesh := st.commit()
	# face up: check the winding against Godot's clockwise front faces
	var mi := MeshInstance3D.new()
	mi.name = "Cave puddle"
	mi.mesh = mesh
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
void fragment() {
	vec3 w = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 r = texture(noise_tex, w.xz * 0.35 + TIME * 0.004).rg - 0.5;
	ALBEDO = vec3(0.015, 0.017, 0.016);
	ROUGHNESS = 0.03;
	SPECULAR = 0.7;
	AO = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(r.x * 0.05, 1.0, r.y * 0.05, 0.0)).xyz);
}
"""
	m.shader = sh
	if realism != null:
		m.set_shader_parameter("noise_tex", realism.noise_tex)
	mi.material_override = m
	mi.layers = DARK_LAYER
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# Fallen blocks at the foot of the cliff, beside the mouth, in the same
# stone as the mountain's own boulders.
func _build_mouth_rocks(_mat: Material) -> void:
	_rng.seed = 313
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pr := profile(0.0)
	# (along the cliff, to the right of the opening, size)
	var jamb := pr.x * sqrt(1.0 - K_CUT * K_CUT)
	var spots := [Vector3(-0.1, jamb + 0.35, 1.05), Vector3(-0.2, -jamb - 0.3, 1.15), Vector3(0.5, jamb + 0.2, 0.8), Vector3(0.45, -jamb - 0.15, 0.85), Vector3(-0.9, jamb + 1.3, 0.75), Vector3(-0.8, -jamb - 1.4, 0.8), Vector3(0.2, jamb + 1.6, 0.9), Vector3(0.1, -jamb - 1.7, 0.95), Vector3(-2.3, -jamb + 0.6, 0.35), Vector3(-1.9, jamb - 0.4, 0.3)]
	for sp in spots:
		var p: Vector3 = mouth + fwd * sp.x + right * sp.y
		# on the floor at the foot of the cliff, not up on its face
		p.y = minf(mtn.ground_min(p.x, p.z, sp.z * 0.5), floor0 + 0.05) - sp.z * 0.22
		_boulder(st, p, sp.z, Color(0.0, 0.0, 0.0))
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Cave mouth rocks"
	mi.mesh = st.commit()
	mi.material_override = mtn._rock_material(game.realism if game != null else null, Color(0.55, 0.5, 0.42))
	add_child(mi)
	var shapes := PackedVector3Array()
	var arrays := mi.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx = arrays[Mesh.ARRAY_INDEX]
	if idx == null or (idx as PackedInt32Array).is_empty():
		shapes = verts
	else:
		for k in idx:
			shapes.append(verts[k])
	_add_collision(shapes, "Cave mouth rocks collision")


# The mouth's rim: a ragged arch of weathered blocks bedded in the cliff
# round the upper edge of the opening (over its jambs and across its top),
# standing proud of the face and overhanging it a little, so the edge of
# the cut reads as broken rock with its own shadow rather than a clean hole.
# Up out of reach, so they need no collision.
func _build_mouth_rim() -> void:
	_rng.seed = 919
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pr := profile(0.0)
	var th := -0.3
	while th < PI + 0.3:
		var e := hole_factor(th)
		var size := _rng.randf_range(0.8, 1.7)
		var jit := _rng.randf_range(-0.12, 0.2)
		var radial := Vector2(cos(th) * pr.y, sin(th) * pr.x).normalized() # the ellipse's outward normal
		# the slab's inner edge overhangs the cut's edge a hand's width
		var lat := pr.x * e * cos(th) + radial.x * (size * 0.5 - 0.12 + jit)
		var up := K_CUT * pr.y + pr.y * e * sin(th) + radial.y * (size * 0.5 - 0.12 + jit)
		if up < 0.35:
			th += 0.2
			continue
		# find the cliff face at that point: where the rock begins along fwd
		var sa := -1.5
		while sa < 3.0:
			var q := mouth + fwd * sa + right * lat
			if mtn.height(q.x, q.z) > floor0 + up + 0.1:
				break
			sa += 0.05
		var thick := _rng.randf_range(0.14, 0.32) * (0.8 + 0.4 * maxf(0.0, sin(th)))
		var c := mouth + fwd * (sa + thick * 0.35) + right * lat + Vector3(0.0, up, 0.0)
		var ax_r := (right * radial.x + Vector3.UP * radial.y).normalized()
		var ax_t := (right * -radial.y + Vector3.UP * radial.x).normalized()
		var tilt := Basis(ax_t, _rng.randf_range(-0.35, 0.35)) * Basis(ax_r, _rng.randf_range(-0.25, 0.25))
		_slab(st, c, tilt * (ax_r * (size * 0.5)), tilt * (ax_t * (size * _rng.randf_range(0.55, 0.9))), tilt * (-fwd * thick))
		th += _rng.randf_range(0.3, 0.5) * (0.6 + 0.4 * size)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Cave mouth rim"
	mi.mesh = st.commit()
	mi.material_override = mtn._rock_material(game.realism if game != null else null, Color(0.55, 0.5, 0.42))
	add_child(mi)


# A weathered slab of rock: a noise-pushed sphere stretched along three
# axes (half extents), its back half flattened so it beds into the face.
func _slab(st: SurfaceTool, centre: Vector3, ax: Vector3, ay: Vector3, az: Vector3) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 9
	sphere.rings = 6
	var arr := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var out: Array[Vector3] = []
	for v in verts:
		var d := _noise.get_noise_3dv(v * 2.6 + centre) * 0.42 + _noise2.get_noise_3dv(v * 6.0 + centre) * 0.1
		var p := (v + v.normalized() * d) * 2.0 # -1..1 per axis
		# SphereMesh's poles are on its Y axis: map X -> ax, Y -> az (out of
		# the face), Z -> ay, keeping the winding (a proper rotation)
		if p.y < 0.0:
			p.y *= 0.35 # the back beds flat into the cliff
		out.append(centre + ax * p.x + az * p.y + ay * p.z)
	var flip := ax.cross(az).dot(ay) < 0.0
	for k in range(0, ids.size(), 3):
		var tri := [ids[k], ids[k + 1], ids[k + 2]] if not flip else [ids[k], ids[k + 2], ids[k + 1]]
		for m in tri:
			st.set_color(Color(0.0, 0.0, 0.0))
			st.add_vertex(out[m])


# The sky's light entering the mouth: a soft, shadowless fill aimed into the
# tunnel that falls off over its first ten metres, so the entrance walls
# and floor fade from daylit rock into the dark instead of the opening
# reading as a flat black cutout. Its strength follows the day
# (update_environment): moonlight is a small fraction of it.
func _build_mouth_light() -> void:
	var pr := profile(0.0)
	mouth_light = SpotLight3D.new()
	mouth_light.name = "Cave mouth skylight"
	mouth_light.light_color = Color(0.78, 0.84, 0.95)
	mouth_light.light_energy = MOUTH_LIGHT_DAY
	mouth_light.spot_range = 13.0
	mouth_light.spot_angle = 62.0
	mouth_light.spot_angle_attenuation = 0.7
	mouth_light.spot_attenuation = 1.6
	mouth_light.light_specular = 0.15
	mouth_light.shadow_enabled = false
	mouth_light.light_cull_mask = 0xFFFFF # the deep rock's render layer too
	add_child(mouth_light)
	var from := mouth - fwd * 1.2 + Vector3(0.0, pr.y * 1.1, 0.0)
	mouth_light.global_position = from
	mouth_light.look_at(mouth + fwd * 8.0 + Vector3(0.0, 0.2, 0.0), Vector3.UP)


const MOUTH_LIGHT_DAY := 1.6
const MOUTH_LIGHT_NIGHT := 0.12


func _boulder(st: SurfaceTool, centre: Vector3, size: float, col: Color) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 12
	sphere.rings = 8
	var arr := sphere.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var sq := Vector3(_rng.randf_range(1.0, 1.5), _rng.randf_range(0.6, 0.85), _rng.randf_range(0.8, 1.2))
	var yaw := _rng.randf() * TAU
	var out: Array[Vector3] = []
	for v in verts:
		var d := _noise.get_noise_3dv(v * 3.0 + centre) * 0.28 + _noise2.get_noise_3dv(v * 5.0) * 0.06
		var p := v + v.normalized() * d
		out.append(centre + Basis(Vector3.UP, yaw) * (p * sq * size))
	for k in range(0, ids.size(), 3):
		# SphereMesh triangles are already front-facing outward
		for m in [ids[k], ids[k + 1], ids[k + 2]]:
			st.set_color(col)
			st.add_vertex(out[m])


# ---------------------------------------------------------------- terrain

# The ground in front of the mouth: levelled into a flat apron (a hump of
# the heightfield sat right before the opening). This edits the shared
# heightfield itself (RealismMountains.heights, which _ground_height reads)
# and re-uploads the region into its height and normal textures; the chunk
# colliders there are rebuilt from the same heights in _cut_terrain().
var sculpt_box := Rect2i()


func _apron_weight(x: float, z: float) -> float:
	var d := Vector3(x, 0.0, z) - Vector3(mouth.x, 0.0, mouth.z)
	var s := d.dot(fwd)
	var l := absf(d.dot(right))
	if s > -0.15:
		# the threshold: the ground runs on level into the mouth for its
		# first metre, so the apron and the cave floor meet in the shade
		# inside, not in a line of sunlight at the foot of the cliff
		if s > 0.9 or l > 1.95:
			return 0.0
		return 1.0 - smoothstep(1.6, 1.95, l)
	if s < -9.0 or l > 5.8:
		return 0.0
	return (1.0 - smoothstep(3.6, 5.8, l)) * smoothstep(-9.0, -6.2, s)


func _sculpt_apron() -> void:
	var lo := Vector2i(int(floor(mouth.x - 11.0 - mtn.x0)), int(floor(mouth.z - 11.0 - mtn.z0)))
	var hi := Vector2i(int(ceil(mouth.x + 11.0 - mtn.x0)), int(ceil(mouth.z + 11.0 - mtn.z0)))
	sculpt_box = Rect2i(lo, hi - lo)
	var changed := 0
	for gz in range(lo.y, hi.y + 1):
		for gx in range(lo.x, hi.x + 1):
			var x: float = mtn.x0 + gx
			var z: float = mtn.z0 + gz
			var w := _apron_weight(x, z)
			if w <= 0.0:
				continue
			var k: int = gz * mtn.n + gx
			var h: float = mtn.heights[k]
			var target := floor0 - 0.02 + _noise2.get_noise_2d(x * 2.0, z * 2.0) * 0.04
			var nh := lerpf(h, target, w)
			if absf(nh - h) > 0.001:
				mtn.heights[k] = nh
				changed += 1
	if changed == 0 or mtn.material == null:
		return
	var htex: ImageTexture = mtn.material.get_shader_parameter("height_tex")
	var ntex: ImageTexture = mtn.material.get_shader_parameter("normal_tex")
	if htex != null:
		var himg := htex.get_image()
		for gz in range(lo.y, hi.y + 1):
			for gx in range(lo.x, hi.x + 1):
				himg.set_pixel(gx, gz, Color(mtn.heights[gz * mtn.n + gx], 0.0, 0.0))
		htex.update(himg)
	if ntex != null:
		var nimg := ntex.get_image()
		for gz in range(lo.y, hi.y + 1):
			for gx in range(lo.x, hi.x + 1):
				var gxn: float = (mtn.heights[gz * mtn.n + gx + 1] - mtn.heights[gz * mtn.n + gx - 1]) * 0.5
				var gzn: float = (mtn.heights[(gz + 1) * mtn.n + gx] - mtn.heights[(gz - 1) * mtn.n + gx]) * 0.5
				var nv := Vector3(-gxn, 1.0, -gzn).normalized()
				nimg.set_pixel(gx, gz, Color(nv.x * 0.5 + 0.5, nv.y * 0.5 + 0.5, nv.z * 0.5 + 0.5))
		ntex.update(nimg)
	print("CAVE apron levelled: %d heightfield samples" % changed)


# The chunks around the mouth: draw with the hole-cutting terrain shader,
# and collide as trimeshes without the cells the entrance passes through.
func _cut_terrain() -> void:
	var root: Node = mtn.root
	if root == null:
		return
	# terrain cells whose surface enters the tunnel's walkable volume
	removed_cells.clear()
	for i in ring_s.size():
		if ring_s[i] > HOLE_END + 1.0:
			break
		var c: Vector3 = ring_c[i]
		var reach := ring_a[i] * 1.25 + 1.0
		for gz in range(floori(c.z - reach - mtn.z0), ceili(c.z + reach - mtn.z0) + 1):
			for gx in range(floori(c.x - reach - mtn.x0), ceili(c.x + reach - mtn.x0) + 1):
				var cell := Vector2i(gx, gz)
				if removed_cells.has(cell):
					continue
				if _cell_blocks(gx, gz):
					removed_cells[cell] = true
	# visuals
	var hole_mat: ShaderMaterial = mtn.material.duplicate()
	var sh := Shader.new()
	# double-sided: from inside the mouth the cliff's rim is seen from behind
	sh.code = mtn.material.shader.code.replace("shader_type spatial;", "shader_type spatial;\n#define CAVE_HOLE").replace("depth_draw_opaque;", "depth_draw_opaque, cull_disabled;")
	hole_mat.shader = sh
	var pr := profile(0.0)
	hole_mat.set_shader_parameter("cave_origin", mouth)
	hole_mat.set_shader_parameter("cave_dir", Vector2(fwd.x, fwd.z))
	hole_mat.set_shader_parameter("cave_hole", Vector3(pr.x, pr.y, K_CUT * pr.y))
	hole_mat.set_shader_parameter("cave_wobble", HOLE_WOBBLE)
	hole_mat.set_shader_parameter("cave_span", Vector2(HOLE_START, HOLE_END))
	var hole_box := Rect2(Vector2(mouth.x, mouth.z), Vector2.ZERO)
	for s in [HOLE_START, HOLE_END]:
		for l in [-pr.x - 2.0, pr.x + 2.0]:
			var q: Vector3 = mouth + fwd * s + right * l
			hole_box = hole_box.expand(Vector2(q.x, q.z))
	var ground: Node = root.get_node_or_null("Mountain ground")
	var chunk := float(CHUNK)
	if ground != null:
		for mi in ground.get_children():
			var o: Vector3 = mi.position
			if Rect2(Vector2(o.x, o.z), Vector2(chunk, chunk)).intersects(hole_box):
				mi.material_override = hole_mat
	var bodies: Node = root.get_node_or_null("Mountain collision")
	if bodies == null:
		return
	var touched := {}
	for cell in removed_cells:
		touched[Vector2i(int(cell.x) / CHUNK, int(cell.y) / CHUNK)] = true
	if sculpt_box.size != Vector2i.ZERO:
		for gz in [sculpt_box.position.y, sculpt_box.end.y]:
			for gx in [sculpt_box.position.x, sculpt_box.end.x]:
				touched[Vector2i(gx / CHUNK, gz / CHUNK)] = true
	for ck in touched:
		var node := bodies.get_node_or_null("Mountain body %d,%d" % [ck.x, ck.y])
		if node == null or node.get_child_count() == 0:
			continue
		var cs: CollisionShape3D = node.get_child(0)
		var faces := PackedVector3Array()
		var off: Vector3 = cs.position
		for j in CHUNK:
			for i in CHUNK:
				var gx: int = ck.x * CHUNK + i
				var gz: int = ck.y * CHUNK + j
				if removed_cells.has(Vector2i(gx, gz)):
					continue
				var h00: float = mtn.heights[gz * mtn.n + gx]
				var h10: float = mtn.heights[gz * mtn.n + gx + 1]
				var h01: float = mtn.heights[(gz + 1) * mtn.n + gx]
				var h11: float = mtn.heights[(gz + 1) * mtn.n + gx + 1]
				var x: float = mtn.x0 + gx
				var z: float = mtn.z0 + gz
				var p00 := Vector3(x, h00, z) - off
				var p10 := Vector3(x + 1.0, h10, z) - off
				var p01 := Vector3(x, h01, z + 1.0) - off
				var p11 := Vector3(x + 1.0, h11, z + 1.0) - off
				faces.append_array([p00, p10, p01, p10, p11, p01])
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		cs.shape = shape


# True when the terrain surface in heightfield cell (gx, gz) rises into the
# tunnel's walkable volume (it would block the entrance).
func _cell_blocks(gx: int, gz: int) -> bool:
	for sj in 5:
		for si in 5:
			var x: float = mtn.x0 + gx + float(si) * 0.25
			var z: float = mtn.z0 + gz + float(sj) * 0.25
			var p := Vector3(x, mtn.height(x, z), z)
			var q := local(p)
			if q.x < S_START + 0.2 or q.x > end_s:
				continue
			if q.z < 0.35:
				continue # at floor level: harmless, the tunnel floor lies over it
			if inside(p, 0.25):
				return true
	return false


# The mouth's apron is trodden dirt (no lawn grass), and the side trail from
# the footpath's end is painted into the trail mask.
func _paint_ground() -> void:
	side_trail = find_side_trail()
	var img: Image = mtn.mask_img
	var touched := false
	for gz in range(floori(mouth.z - 9.0 - mtn.z0), ceili(mouth.z + 9.0 - mtn.z0)):
		for gx in range(floori(mouth.x - 9.0 - mtn.x0), ceili(mouth.x + 9.0 - mtn.x0)):
			var x: float = mtn.x0 + gx
			var z: float = mtn.z0 + gz
			var d := Vector3(x, 0.0, z) - Vector3(mouth.x, 0.0, mouth.z)
			var s := d.dot(fwd)
			var l := d.dot(right)
			if s > 0.6 or s < -7.5 or absf(l) > 5.5:
				continue
			var w := (1.0 - smoothstep(3.0, 5.5, absf(l))) * smoothstep(-7.5, -5.0, s)
			if w <= 0.0:
				continue
			var m: Color = img.get_pixel(gx, gz)
			m.g = maxf(m.g, 0.75 * w)
			m.a = maxf(m.a, 0.45 * w * (1.0 - smoothstep(1.0, 3.0, absf(l))))
			m.b = maxf(m.b, 0.3 * w)
			img.set_pixel(gx, gz, m)
			touched = true
	for p in side_trail:
		for dz in range(-2, 3):
			for dx in range(-2, 3):
				var gx := int(round(p.x - mtn.x0)) + dx
				var gz := int(round(p.z - mtn.z0)) + dz
				if gx < 0 or gz < 0 or gx >= mtn.n or gz >= mtn.n:
					continue
				var dd := Vector2(mtn.x0 + gx - p.x, mtn.z0 + gz - p.z).length()
				var w := 1.0 - smoothstep(0.55, 1.6, dd)
				if w <= 0.0:
					continue
				var m: Color = img.get_pixel(gx, gz)
				m.a = maxf(m.a, 0.78 * w)
				img.set_pixel(gx, gz, m)
				touched = true
	if touched:
		upload_mask()


# Re-uploads the mountain's surface masks (RealismMountains.mask_img) to the
# terrain shader, the mouth chunks' copy included.
func upload_mask() -> void:
	if mtn.material == null:
		return
	var tex := ImageTexture.create_from_image(mtn.mask_img)
	mtn.material.set_shader_parameter("mask_tex", tex)
	var ground: Node = mtn.root.get_node_or_null("Mountain ground") if mtn.root != null else null
	if ground != null:
		for mi in ground.get_children():
			if mi.material_override != mtn.material and mi.material_override is ShaderMaterial:
				mi.material_override.set_shader_parameter("mask_tex", tex)


# A walkable route from the footpath's end (the main summit) down to the
# mouth's apron: Dijkstra on the 1 m grid, steps steeper than ~40 degrees
# forbidden, bare rock and steep ground dearer. Deterministic.
func find_side_trail(max_grade := 0.8) -> Array:
	if mtn.trail.is_empty():
		return []
	var goal := apron_point()
	var lo := Vector2i(int(minf(goal.x, 40.0) - 12.0 - mtn.x0), int(goal.z - 12.0 - mtn.z0))
	var hi := Vector2i(int(maxf(goal.x, 95.0) + 12.0 - mtn.x0), int(-318.0 - mtn.z0))
	var w := hi.x - lo.x + 1
	var hgt := hi.y - lo.y + 1
	if w <= 2 or hgt <= 2:
		return []
	var dist := PackedFloat64Array()
	dist.resize(w * hgt)
	dist.fill(INF)
	var prev := PackedInt32Array()
	prev.resize(w * hgt)
	prev.fill(-1)
	var heap: Array = [] # [cost, index] binary heap
	for tp in mtn.trail:
		var gx := int(round(tp.x - mtn.x0)) - lo.x
		var gz := int(round(tp.z - mtn.z0)) - lo.y
		if gx < 0 or gz < 0 or gx >= w or gz >= hgt:
			continue
		var id := gz * w + gx
		if dist[id] > 0.0:
			dist[id] = 0.0
			_heap_push(heap, 0.0, id)
	var goal_id := (int(round(goal.z - mtn.z0)) - lo.y) * w + (int(round(goal.x - mtn.x0)) - lo.x)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]
	while not heap.is_empty():
		var top: Array = _heap_pop(heap)
		var cost: float = top[0]
		var id: int = top[1]
		if cost > dist[id]:
			continue
		if id == goal_id:
			break
		var cx := id % w
		var cz := id / w
		var h0: float = mtn.heights[(cz + lo.y) * mtn.n + cx + lo.x]
		for dv in dirs:
			var nx: int = cx + dv.x
			var nz: int = cz + dv.y
			if nx < 0 or nz < 0 or nx >= w or nz >= hgt:
				continue
			var step := 1.4142 if dv.x != 0 and dv.y != 0 else 1.0
			var h1: float = mtn.heights[(nz + lo.y) * mtn.n + nx + lo.x]
			# the steepest bit between the two cells
			var mid: float = mtn.height(mtn.x0 + lo.x + (cx + nx) * 0.5, mtn.z0 + lo.y + (cz + nz) * 0.5)
			var grade := maxf(absf(h1 - h0) / step, maxf(absf(mid - h0), absf(h1 - mid)) / (step * 0.5))
			if grade > max_grade:
				continue
			var rock: float = mtn.mask_img.get_pixel(nx + lo.x, nz + lo.y).r
			var ncost: float = cost + step * (1.0 + 3.5 * grade * grade + rock * 1.5)
			var nid: int = nz * w + nx
			if ncost < dist[nid]:
				dist[nid] = ncost
				prev[nid] = id
				_heap_push(heap, ncost, nid)
	if prev[goal_id] == -1:
		push_warning("Cave: no walkable side trail found")
		return []
	var cells: Array[Vector2] = []
	var cur := goal_id
	while cur != -1:
		cells.push_front(Vector2(mtn.x0 + lo.x + cur % w, mtn.z0 + lo.y + cur / w))
		cur = prev[cur]
	# smooth the grid staircase a little (Chaikin once) and set heights
	var out: Array = []
	for k in cells.size():
		var p: Vector2 = cells[k]
		if k > 0 and k < cells.size() - 1:
			p = cells[k - 1] * 0.25 + cells[k] * 0.5 + cells[k + 1] * 0.25
		out.append(Vector3(p.x, mtn.height(p.x, p.y), p.y))
	return out


func _heap_push(heap: Array, cost: float, id: int) -> void:
	heap.append([cost, id])
	var i := heap.size() - 1
	while i > 0:
		var parent := (i - 1) / 2
		if heap[parent][0] <= heap[i][0]:
			break
		var tmp = heap[parent]
		heap[parent] = heap[i]
		heap[i] = tmp
		i = parent


func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i := 0
	var n := heap.size()
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < n and heap[l][0] < heap[m][0]:
			m = l
		if r < n and heap[r][0] < heap[m][0]:
			m = r
		if m == i:
			break
		var tmp = heap[m]
		heap[m] = heap[i]
		heap[i] = tmp
		i = m
	return top


# No boulders, shrubs or trees on the apron, in the mouth or on the side trail.
func _keep_clear(x: float, z: float, y: float) -> bool:
	var d := Vector3(x, 0.0, z) - Vector3(mouth.x, 0.0, mouth.z)
	var s := d.dot(fwd)
	var l := d.dot(right)
	if s > -8.0 and s < 4.5 and absf(l) < 6.5 and y < floor0 + 4.5:
		return true
	for p in side_trail:
		if absf(p.x - x) < 1.6 and absf(p.z - z) < 1.6:
			return true
	return false


func _clear_vegetation() -> void:
	if mtn.root == null:
		return
	var veg: Node = mtn.root.get_node_or_null("Mountain vegetation")
	if veg == null:
		return
	var cleared := 0
	var area := bbox.grow(10.0)
	for p in side_trail:
		area = area.expand(Vector2(p.x, p.z))
	for child in veg.get_children():
		if child is MultiMeshInstance3D:
			var mm: MultiMesh = child.multimesh
			for i in mm.instance_count:
				var t := mm.get_instance_transform(i)
				var o := t.origin
				if area.has_point(Vector2(o.x, o.z)) and _keep_clear(o.x, o.z, o.y):
					mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), o - Vector3(0.0, 2.0, 0.0)))
					cleared += 1
		elif child is StaticBody3D:
			for cs in child.get_children():
				var o2: Vector3 = cs.transform.origin
				if area.has_point(Vector2(o2.x, o2.z)) and _keep_clear(o2.x, o2.z, o2.y - 1.6):
					cs.queue_free()
	print("CAVE cleared %d plants and rocks off the apron and the side trail" % cleared)


# ---------------------------------------------------------------- darkness

# Called every frame after Realism.update_world() has set the day's values:
# while the camera is inside, the sky/GI ambient, screen-space GI and the
# ambient-lit fog fade out, so only real lights show anything.
func update_environment(env: Environment, cam_pos: Vector3, delta: float) -> void:
	if env == null or not ok:
		return
	if mouth_light != null:
		var want_e: float = MOUTH_LIGHT_NIGHT if game != null and game.night else MOUTH_LIGHT_DAY
		mouth_light.light_energy = move_toward(mouth_light.light_energy, want_e, delta * 2.0)
	var target := maxf(darkness_at(cam_pos), extra_darkness)
	darkness = move_toward(darkness, target, delta * 1.6) if absf(target - darkness) < 0.5 else target
	if _env_base.is_empty():
		_env_base = {"sdfgi": env.sdfgi_energy, "ssil": env.ssil_intensity, "vgi": env.volumetric_fog_gi_inject, "vamb": env.volumetric_fog_ambient_inject, "ssao": env.ssao_intensity}
	# Inside, the rock over the tunnel must cast the sun's shadow: with the
	# default 20 m shadow pancake a low sun's casters (the mountain 20-40 m
	# above along the light) fall out of the near split and the sun shines
	# straight through the rock onto the player. Deepen it while in the cave.
	var sun: DirectionalLight3D = game.realism.sun if game != null and game.realism != null else null
	var in_cave := inside(cam_pos, 1.0)
	if sun != null:
		if _env_base.get("pancake", -1.0) < 0.0:
			_env_base["pancake"] = sun.directional_shadow_pancake_size
		var want: float = 90.0 if in_cave else float(_env_base.pancake)
		if sun.directional_shadow_pancake_size != want:
			sun.directional_shadow_pancake_size = want
	# the sunlit dust motes that drift around the player have no place here
	if _motes == null and game != null and game.scene_root != null:
		_motes = game.scene_root.get_node_or_null("Bụi nắng")
	if _motes != null:
		_motes.visible = not in_cave
	# under the jungle's canopy by the mouth: a shadier, moister air
	if jungle != null:
		var gl: float = jungle.gloom_at(cam_pos) * (1.0 - darkness)
		if gl > 0.001:
			env.ambient_light_energy *= 1.0 - 0.15 * gl
			env.volumetric_fog_density += 0.0022 * gl
	var k := darkness
	if k <= 0.0001:
		if env.sdfgi_energy != float(_env_base.sdfgi):
			env.sdfgi_energy = _env_base.sdfgi
			env.ssil_intensity = _env_base.ssil
			env.volumetric_fog_gi_inject = _env_base.vgi
			env.volumetric_fog_ambient_inject = _env_base.vamb
			env.ssao_intensity = _env_base.ssao
		return
	env.ambient_light_energy *= 1.0 - 0.985 * k
	env.sdfgi_energy = lerpf(_env_base.sdfgi, 0.02, k)
	env.ssil_intensity = lerpf(_env_base.ssil, 0.25, k)
	env.volumetric_fog_gi_inject = lerpf(_env_base.vgi, 0.0, k)
	env.volumetric_fog_ambient_inject = lerpf(_env_base.vamb, 0.0, k)
	env.ssao_intensity = lerpf(_env_base.ssao, 1.0, k)
	env.fog_density *= 1.0 - k
	# a little dust in the air, lit only by the torch beam
	env.volumetric_fog_density = lerpf(env.volumetric_fog_density, 0.012, k)


# The mouth hint: toasted once each time the player walks up to the mouth
# without a lit flashlight.
func update_hint(player_pos: Vector3, delta: float) -> String:
	_hint_cool -= delta
	var at := at_mouth(player_pos)
	var msg := ""
	if at and not _was_at_mouth and not flashlight_lit() and _hint_cool <= 0.0:
		_hint_cool = 8.0
		msg = hint_text()
	_was_at_mouth = at
	return msg


func hint_text() -> String:
	var has_torch: bool = game != null and game.inventory != null and game.inventory.has("den_pin")
	if has_torch:
		return "Trong hang tối om, cần đèn pin. Cầm đèn (phím 1 / 2) rồi bấm F để bật."
	return "Trong hang tối om, cần đèn pin. Tạp hóa Cô Lan có bán."


# ---------------------------------------------------------------- flashlight
# den_pin: a torch in the right hand (the held mesh), and a warm SpotLight3D
# carried at chest height along the way the player faces, with shadows.

func _build_flashlight() -> void:
	spot = SpotLight3D.new()
	spot.name = "Flashlight beam"
	spot.light_color = Color(1.0, 0.87, 0.68)
	spot.light_energy = 22.0
	spot.spot_range = 34.0
	spot.spot_angle = 30.0
	spot.spot_angle_attenuation = 0.85
	spot.spot_attenuation = 1.35
	spot.shadow_enabled = true
	spot.shadow_bias = 0.03
	spot.light_volumetric_fog_energy = 0.8
	spot.light_specular = 0.6
	spot.visible = false
	game.add_child(spot)
	# the lens itself, and a faint spill around the player
	spot_glow = OmniLight3D.new()
	spot_glow.name = "Flashlight spill"
	spot_glow.light_color = Color(1.0, 0.85, 0.65)
	spot_glow.light_energy = 0.35
	spot_glow.omni_range = 3.0
	spot_glow.shadow_enabled = false
	spot_glow.visible = false
	game.add_child(spot_glow)


func flashlight_lit() -> bool:
	return flashlight_on and game != null and str(game.equipped) == "den_pin"


func toggle_flashlight() -> bool:
	if game == null or str(game.equipped) != "den_pin":
		return false
	flashlight_on = not flashlight_on
	if game.audio != null:
		game.audio.play_sfx("flashlight_click")
	game._toast("Bật đèn pin." if flashlight_on else "Tắt đèn pin.")
	return true


func flashlight_prompt() -> String:
	if game == null or str(game.equipped) != "den_pin":
		return ""
	return "F · Tắt đèn pin" if flashlight_on else "F · Bật đèn pin"


func update_flashlight() -> void:
	if spot == null or game.player == null:
		return
	var lit := flashlight_lit()
	if game.bike != null and game.bike.has_method("riding_or_mounting") and game.bike.riding_or_mounting():
		lit = false # the torch is put away on the bike
	spot.visible = lit
	spot_glow.visible = lit
	var torch: Node3D = game.held_tool_meshes.get("den_pin", null)
	if torch != null and torch.has_meta("lens"):
		var lens: MeshInstance3D = torch.get_meta("lens")
		var lm: StandardMaterial3D = lens.material_override
		lm.emission_energy_multiplier = 3.0 if lit else 0.0
	if not lit:
		return
	var h: float = game.heading_angle
	var f := Vector3(sin(h), 0.0, cos(h))
	var p: Vector3 = game.player.global_position
	var pitch := -0.12 + clampf(game.cam_pitch - 0.24, -0.4, 0.4) * -0.35
	var aim := (f * cos(pitch) + Vector3(0.0, sin(pitch), 0.0)).normalized()
	var origin := p + Vector3(0.0, 0.92, 0.0) + f * 0.28
	spot.global_position = origin
	spot.look_at(origin + aim, Vector3.UP)
	spot_glow.global_position = origin + f * 0.35 + Vector3(0.0, 0.1, 0.0)


# The torch held in hand_r (built by SceneRebuilder._build_held_tool).
func torch_mesh() -> Node3D:
	var root := Node3D.new()
	root.name = "Den pin"
	var body_m := StandardMaterial3D.new()
	body_m.albedo_color = Color(0.16, 0.3, 0.2)
	body_m.metallic = 0.3
	body_m.roughness = 0.45
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.72, 0.72, 0.7)
	metal.metallic = 0.9
	metal.roughness = 0.3
	var tube := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.018
	cyl.bottom_radius = 0.018
	cyl.height = 0.15
	cyl.radial_segments = 12
	tube.mesh = cyl
	tube.material_override = body_m
	var head := MeshInstance3D.new()
	var hc := CylinderMesh.new()
	hc.top_radius = 0.028
	hc.bottom_radius = 0.019
	hc.height = 0.045
	hc.radial_segments = 14
	head.mesh = hc
	head.material_override = metal
	head.position = Vector3(0.0, 0.095, 0.0)
	var lens := MeshInstance3D.new()
	var lc := CylinderMesh.new()
	lc.top_radius = 0.024
	lc.bottom_radius = 0.024
	lc.height = 0.004
	lens.mesh = lc
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(1.0, 0.95, 0.8)
	lm.emission_enabled = true
	lm.emission = Color(1.0, 0.88, 0.62)
	lm.emission_energy_multiplier = 0.0
	lens.material_override = lm
	lens.position = Vector3(0.0, 0.119, 0.0)
	var axis := Node3D.new()
	# point the torch forward out of the fist, like the hoe handle
	axis.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	axis.position = Vector3(0.0, -0.02, 0.03)
	axis.add_child(tube)
	axis.add_child(head)
	axis.add_child(lens)
	root.add_child(axis)
	root.set_meta("lens", lens)
	return root

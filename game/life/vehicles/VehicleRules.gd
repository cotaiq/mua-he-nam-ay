extends RefCounted
# Pure traffic rules for game/life/Vehicles.gd (no scene access, headless
# testable, tests/test_vehicles.gd): building a lane path from road corners
# (right-hand traffic, filleted corners), arc-length sampling, the look-ahead
# gap to the nearest obstacle in the lane, the braking curve, wheel spin and
# the start spacing of vehicles sharing a route.
#
# Coordinates are world (x, z) as Vector2. Heading +z has its right side at
# -x (Godot: right = forward x up), so right(d) = Vector2(-d.y, d.x).

const SAMPLE := 1.0 # m between path samples
const STOP_GAP := 2.2 # m left between a stopped bumper and the obstacle
const DECEL := 3.2 # m/s^2 comfortable braking
const HARD_DECEL := 7.0 # m/s^2 emergency braking
const ACCEL := 1.6 # m/s^2 pulling away (a loaded 1990s engine)
const LOOK := 10.0 # m of lane checked ahead of the front bumper
const SIDE_MARGIN := 0.35 # m of clearance wanted beside the vehicle
const HONK_AFTER := 1.5 # s blocked before the horn
const HONK_EVERY := 4.0 # s between horns while still blocked
const HONK_MAX := 3 # horns in a row before a long pause
const HONK_PAUSE := 20.0
const DODGE_MARGIN := 0.12 # m kept beside someone a vehicle creeps round
const HIT_SPEED := 3.0 # m/s: slower contact is a nudge, not a hit


static func right_of(d: Vector2) -> Vector2:
	return Vector2(-d.y, d.x)


# Road centre corners -> the lane polyline `lane` metres to the right of the
# travel direction. A U-turn corner (the road doubles back) becomes a squared
# end the fillet rounds into a half circle of radius `lane`.
static func offset_corners(corners: Array, lane: float, closed: bool) -> Array:
	var n := corners.size()
	var out: Array = []
	for i in n:
		var p: Vector2 = corners[i]
		var has_prev := closed or i > 0
		var has_next := closed or i < n - 1
		var d_in := Vector2.ZERO
		var d_out := Vector2.ZERO
		if has_prev:
			d_in = (p - (corners[(i - 1 + n) % n] as Vector2)).normalized()
		if has_next:
			d_out = ((corners[(i + 1) % n] as Vector2) - p).normalized()
		if not has_prev:
			d_in = d_out
		if not has_next:
			d_out = d_in
		var n1 := right_of(d_in)
		var n2 := right_of(d_out)
		var c := n1.dot(n2)
		if c < -0.9: # doubling back
			out.append(p + n1 * lane + d_in * lane)
			out.append(p + n2 * lane + d_in * lane)
		else:
			out.append(p + (n1 + n2) * lane / (1.0 + c))
	return out


# A polyline with each interior corner replaced by a circular arc of up to
# `radius` (clamped to half of each adjacent edge), resampled every SAMPLE m.
# right_radius (< 0: same as radius) is used for right turns — the inner,
# tight corner in right-hand traffic; left turns swing wide.
static func fillet(points: Array, radius: float, closed: bool, right_radius := -1.0) -> PackedVector2Array:
	var n := points.size()
	var dense: Array = []
	for i in n:
		var p: Vector2 = points[i]
		if not closed and (i == 0 or i == n - 1):
			dense.append(p)
			continue
		var a: Vector2 = points[(i - 1 + n) % n]
		var b: Vector2 = points[(i + 1) % n]
		var d_in := (p - a)
		var d_out := (b - p)
		var turn := absf(d_in.angle_to(d_out))
		if turn < 0.01:
			dense.append(p)
			continue
		var r := radius
		if right_radius >= 0.0 and d_in.cross(d_out) > 0.0: # right turn (see right_of)
			r = right_radius
		var cut := r * tan(turn * 0.5)
		var max_cut := minf(d_in.length(), d_out.length()) * 0.5
		if cut > max_cut:
			cut = max_cut
			r = cut / tan(turn * 0.5)
		var p0 := p - d_in.normalized() * cut
		var p1 := p + d_out.normalized() * cut
		# the arc centre sits r along the inside normal of the incoming edge
		var side := signf(d_in.cross(d_out))
		var centre := p0 + Vector2(-d_in.normalized().y, d_in.normalized().x) * r * side
		var a0 := (p0 - centre).angle()
		var sweep := turn * side
		var steps := maxi(2, int(ceil(absf(sweep) * r / (SAMPLE * 0.5))))
		for k in steps + 1:
			dense.append(centre + Vector2.from_angle(a0 + sweep * float(k) / float(steps)) * r)
	return resample(dense, closed)


# Even SAMPLE spacing along a polyline (closed: the last point doesn't repeat the first).
static func resample(pts: Array, closed: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	if pts.is_empty():
		return out
	var seq: Array = pts.duplicate()
	if closed:
		seq.append(pts[0])
	out.append(seq[0])
	var carry := 0.0
	for i in range(1, seq.size()):
		var a: Vector2 = seq[i - 1]
		var b: Vector2 = seq[i]
		var seg_len := a.distance_to(b)
		var t := SAMPLE - carry
		while t <= seg_len:
			out.append(a.lerp(b, t / seg_len))
			t += SAMPLE
		carry = seg_len - (t - SAMPLE)
	if closed and out.size() > 1 and out[out.size() - 1].distance_to(out[0]) < SAMPLE * 0.5:
		out.remove_at(out.size() - 1)
	elif not closed and out[out.size() - 1].distance_to(seq[seq.size() - 1]) > 0.01:
		out.append(seq[seq.size() - 1])
	return out


static func build_route(corners: Array, lane: float, radius: float, closed := true, right_radius := -1.0) -> PackedVector2Array:
	return fillet(offset_corners(corners, lane, closed), radius, closed, right_radius)


# Lateral lane offsets that keep a vehicle clear of static things standing in
# the road (posts, a bamboo clump): blocked[i] -> the offset found for sample
# i (0 = clear). Each needed offset is held for `hold` samples either side and
# then eased over `ease` samples, so the vehicle swerves early and smoothly.
static func smooth_offsets(raw: PackedFloat32Array, closed: bool, hold := 5, ease := 3) -> PackedFloat32Array:
	var n := raw.size()
	var dil := PackedFloat32Array()
	dil.resize(n)
	for i in n:
		var best := 0.0
		for k in range(-hold, hold + 1):
			var j := i + k
			if closed:
				j = (j + n) % n
			elif j < 0 or j >= n:
				continue
			if absf(raw[j]) > absf(best):
				best = raw[j]
		dil[i] = best
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var sum := 0.0
		var cnt := 0
		for k in range(-ease, ease + 1):
			var j := i + k
			if closed:
				j = (j + n) % n
			elif j < 0 or j >= n:
				continue
			sum += dil[j]
			cnt += 1
		out[i] = sum / float(maxi(cnt, 1))
	return out


static func shift_path(path: PackedVector2Array, offsets: PackedFloat32Array) -> PackedVector2Array:
	var n := path.size()
	var out := PackedVector2Array()
	out.resize(n)
	for i in n:
		var d := (path[(i + 1) % n] - path[(i - 1 + n) % n]).normalized()
		out[i] = path[i] - right_of(d) * offsets[i] # + offset: toward the left (the road's centre)
	return out


# Cumulative arc length at each sample; the last entry is the full length
# (for a closed path it includes the closing edge).
static func cumulative(path: PackedVector2Array, closed := true) -> PackedFloat32Array:
	var cum := PackedFloat32Array()
	var total := 0.0
	cum.append(0.0)
	for i in range(1, path.size()):
		total += path[i - 1].distance_to(path[i])
		cum.append(total)
	if closed and path.size() > 1:
		total += path[path.size() - 1].distance_to(path[0])
		cum.append(total)
	return cum


static func length_of(cum: PackedFloat32Array) -> float:
	return cum[cum.size() - 1] if cum.size() > 0 else 0.0


# Point on the (closed) path at arc length s (wrapped).
static func point_at(path: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Vector2:
	var n := path.size()
	if n == 0:
		return Vector2.ZERO
	if n == 1:
		return path[0]
	var total := length_of(cum)
	s = fposmod(s, total)
	var i := cum.bsearch(s, true) - 1
	i = clampi(i, 0, n - 1)
	var a := path[i]
	var b := path[(i + 1) % n]
	var seg := cum[i + 1] - cum[i]
	return a.lerp(b, (s - cum[i]) / seg if seg > 0.0001 else 0.0)


static func dir_at(path: PackedVector2Array, cum: PackedFloat32Array, s: float) -> Vector2:
	var d := point_at(path, cum, s + 0.8) - point_at(path, cum, s - 0.8)
	return d.normalized() if d.length() > 0.0001 else Vector2(0.0, 1.0)


# Arc length of the path sample nearest to p (to start a vehicle where it stands).
static func nearest_s(path: PackedVector2Array, cum: PackedFloat32Array, p: Vector2) -> float:
	var best := 0
	var bd := INF
	for i in path.size():
		var d := path[i].distance_squared_to(p)
		if d < bd:
			bd = d
			best = i
	return cum[best]


# Body pose from the two axles on the path (a bicycle model: the body points
# from the rear axle to the front one, so it swings smoothly through corners
# instead of snapping to each segment). Returns {pos, yaw, steer}.
static func pose(path: PackedVector2Array, cum: PackedFloat32Array, s: float, wheelbase: float) -> Dictionary:
	var front := point_at(path, cum, s + wheelbase * 0.5)
	var rear := point_at(path, cum, s - wheelbase * 0.5)
	var body := front - rear
	var yaw := atan2(body.x, body.y)
	var ahead := dir_at(path, cum, s + wheelbase * 0.5)
	var steer := wrapf(atan2(ahead.x, ahead.y) - yaw, -PI, PI)
	return {"pos": (front + rear) * 0.5, "yaw": yaw, "steer": clampf(steer, -0.6, 0.6)}


# Free lane ahead of the front bumper: walks the path from the vehicle centre
# to half_len + LOOK ahead and returns the distance from the front bumper to
# the first obstacle that comes within half_w + its radius + SIDE_MARGIN of
# the lane line (negative: it is already beside the body), or INF if clear.
# obstacles: Array of Vector3(x, z, radius).
static func gap_ahead(path: PackedVector2Array, cum: PackedFloat32Array, s: float, half_len: float, half_w: float, obstacles: Array, look := LOOK, margin := SIDE_MARGIN) -> float:
	if obstacles.is_empty():
		return INF
	return gap_pts(lane_points(path, cum, s, half_len + look), half_len, half_w, obstacles, margin)


const GAP_STEP := 0.5


# The lane ahead of arc length s as points GAP_STEP apart (computed once a
# tick per vehicle and shared by every gap test).
static func lane_points(path: PackedVector2Array, cum: PackedFloat32Array, s: float, reach: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var d := 0.0
	while d <= reach:
		out.append(point_at(path, cum, s + d))
		d += GAP_STEP
	return out


static func gap_pts(pts: PackedVector2Array, half_len: float, half_w: float, obstacles: Array, margin := SIDE_MARGIN) -> float:
	if obstacles.is_empty():
		return INF
	for k in pts.size():
		var q := pts[k]
		for o in obstacles:
			var ob: Vector3 = o
			var lim := half_w + ob.z + margin
			if Vector2(ob.x - q.x, ob.y - q.y).length_squared() < lim * lim:
				return float(k) * GAP_STEP - half_len - ob.z
	return INF


# Speed the vehicle may have with `free` metres of lane before the obstacle:
# a stop STOP_GAP short of it along a comfortable DECEL curve, never above cruise.
static func target_speed(free: float, cruise: float) -> float:
	if free == INF:
		return cruise
	var room := free - STOP_GAP
	if room <= 0.0:
		return 0.0
	return minf(cruise, sqrt(2.0 * DECEL * room))


static func step_speed(v: float, target: float, dt: float) -> float:
	if target > v:
		return minf(target, v + ACCEL * dt)
	# braking harder the further over the curve we are
	var over := v - target
	var decel := HARD_DECEL if over > 2.0 else DECEL * 1.5
	return maxf(target, v - decel * dt)


static func wheel_spin(angle: float, dist: float, radius: float) -> float:
	return wrapf(angle + dist / maxf(radius, 0.01), 0.0, TAU)


# Evenly spaced start positions for `count` vehicles sharing a route.
static func spacing(total: float, count: int, index: int, offset := 0.0) -> float:
	if count <= 0:
		return 0.0
	return fposmod(offset + total * float(index) / float(count), total)


# Horn: after HONK_AFTER s blocked, then every HONK_EVERY s while still blocked.
static func honk_due(blocked_for: float, last_honk: float, honked := 0) -> bool:
	if blocked_for < HONK_AFTER:
		return false
	if honked >= HONK_MAX: # then a long pause before trying again
		return blocked_for - last_honk >= HONK_PAUSE
	return last_honk < 0.0 or blocked_for - last_honk >= HONK_EVERY


# Is p (x, z) inside the vehicle footprint (centre c, yaw, half extents) grown by r?
static func in_footprint(p: Vector2, c: Vector2, yaw: float, half_w: float, half_len: float, r: float) -> bool:
	var fwd := Vector2(sin(yaw), cos(yaw))
	var rel := p - c
	var along := rel.dot(fwd)
	var side := rel.dot(right_of(fwd))
	return absf(along) <= half_len + r and absf(side) <= half_w + r


# Separating-axis overlap of two vehicle footprints (oriented rectangles).
static func footprints_overlap(c1: Vector2, yaw1: float, hw1: float, hl1: float, c2: Vector2, yaw2: float, hw2: float, hl2: float) -> bool:
	var axes := [Vector2(sin(yaw1), cos(yaw1)), right_of(Vector2(sin(yaw1), cos(yaw1))), Vector2(sin(yaw2), cos(yaw2)), right_of(Vector2(sin(yaw2), cos(yaw2)))]
	var d := c2 - c1
	for ax in axes:
		var a: Vector2 = ax
		var f1 := Vector2(sin(yaw1), cos(yaw1))
		var f2 := Vector2(sin(yaw2), cos(yaw2))
		var r1 := absf(f1.dot(a)) * hl1 + absf(right_of(f1).dot(a)) * hw1
		var r2 := absf(f2.dot(a)) * hl2 + absf(right_of(f2).dot(a)) * hw2
		if absf(d.dot(a)) > r1 + r2:
			return false
	return true


const LAT_ACCEL := 2.2 # m/s^2 comfortable cornering


# Speed limit at each path sample from the local curvature (heading change
# over +-3 samples), propagated backward along the DECEL curve so a vehicle
# slows before the corner, not in it. Closed paths wrap.
static func curve_limits(path: PackedVector2Array, top: float) -> PackedFloat32Array:
	var n := path.size()
	var lim := PackedFloat32Array()
	lim.resize(n)
	for i in n:
		var a := path[(i - 3 + n) % n]
		var b := path[i]
		var c := path[(i + 3) % n]
		var turn := absf((b - a).angle_to(c - b))
		var span := a.distance_to(b) + b.distance_to(c)
		var v := top
		if turn > 0.02:
			v = minf(top, sqrt(LAT_ACCEL * span * 0.5 / turn)) # chord midpoints are span/2 apart
		lim[i] = v
	for pass_i in 2:
		for k in n:
			var i := n - 1 - k
			var nxt := lim[(i + 1) % n]
			var ds := path[i].distance_to(path[(i + 1) % n])
			lim[i] = minf(lim[i], sqrt(nxt * nxt + 2.0 * DECEL * ds))
	return lim


static func limit_at(lim: PackedFloat32Array, cum: PackedFloat32Array, s: float) -> float:
	if lim.is_empty():
		return INF
	var total := length_of(cum)
	s = fposmod(s, total)
	var i := clampi(cum.bsearch(s, true) - 1, 0, lim.size() - 1)
	var j := (i + 1) % lim.size()
	var seg := cum[i + 1] - cum[i]
	return lerpf(lim[i], lim[j], (s - cum[i]) / seg if seg > 0.0001 else 0.0)

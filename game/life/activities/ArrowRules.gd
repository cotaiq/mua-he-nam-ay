extends RefCounted
# game/life/ArrowRules.gd — pure archery rules (wave 3b Task 5, spec B2):
# draw strength, arrow speed, the ballistic step, segment-vs-sphere hits and
# the bird respawn clock. No scene access, so tests can run headless.

const SPEED_MIN := 18.0 # m/s at zero draw
const SPEED_GAIN := 24.0 # + this × draw → 42 m/s at full draw
const GRAVITY := 9.8
const DRAW_TIME := 0.8 # seconds from 0 to full draw (the Bow_Draw clip)
const MIN_SHOT_DRAW := 0.04 # a flick of the string below this is no shot
const BIRD_RADIUS := 0.45
const PICKUP_RANGE := 1.5
const STUCK_LIFETIME := 60.0
const SCATTER_RADIUS := 20.0
const SCATTER_TIME := 3.0
const RESPAWN_MINUTES := 5.0
const FREE_RATE := 0.55 # GameClock.FREE_RATE: in-game minutes per real second


static func speed_for(draw: float) -> float:
	return SPEED_MIN + SPEED_GAIN * clampf(draw, 0.0, 1.0)


# Draw strength after holding for `held` seconds (0 → 1 over DRAW_TIME).
static func draw_after(held: float) -> float:
	return clampf(held / DRAW_TIME, 0.0, 1.0)


# One exact constant-gravity step: returns [new_pos, new_vel]. Horizontal
# velocity is untouched; the vertical drop is v·dt + ½·g·dt² whatever the
# step size, so the path doesn't depend on the frame rate.
static func step(pos: Vector3, vel: Vector3, dt: float, g := GRAVITY) -> Array:
	var new_pos := pos + vel * dt + Vector3(0.0, -0.5 * g * dt * dt, 0.0)
	var new_vel := vel + Vector3(0.0, -g * dt, 0.0)
	return [new_pos, new_vel]


# Closest point to p on the segment a→b.
static func closest_on_segment(p: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 1e-12:
		return a
	var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return a + ab * t


static func segment_distance(p: Vector3, a: Vector3, b: Vector3) -> float:
	return p.distance_to(closest_on_segment(p, a, b))


# True if the segment from→to passes within r of centre (touching counts).
static func hits_sphere(from: Vector3, to: Vector3, centre: Vector3, r: float) -> bool:
	return segment_distance(centre, from, to) <= r


# --- arrows into enemies (foxes, stags, dogs, crooks, Bồn cầu nhảy) ----------
const DMG_MIN := 12.0 # a light draw
const DMG_FULL := 34.0 # a full draw: a fox in two arrows, a stag in three
const HEAD_FRAC := 0.72 # a hit above this share of the body's height is a head shot
const HEAD_MULT := 1.6
const FOE_PAD := 0.12 # m added to an enemy's hit radius: the shaft and fletching are not a line


static func damage(draw: float, mult := 1.0) -> float:
	return lerpf(DMG_MIN, DMG_FULL, clampf(draw, 0.0, 1.0)) * mult


# Where (0..1 along from→to) the segment first comes within r of the
# vertical body axis base..base+height (a capsule), or -1.0 if it never does.
static func capsule_hit_t(from: Vector3, to: Vector3, base: Vector3, height: float, r: float) -> float:
	var top := base + Vector3(0.0, maxf(height, 0.01), 0.0)
	# closest points between the two segments (Ericson, Real-Time Collision Detection 5.1.9)
	var d1 := to - from
	var d2 := top - base
	var rr := from - base
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(rr)
	if a < 1e-12:
		return 0.0 if segment_distance(from, base, top) <= r else -1.0
	var c := d1.dot(rr)
	var b := d1.dot(d2)
	var den := a * e - b * b
	var s := clampf((b * f - c * e) / den, 0.0, 1.0) if den > 1e-12 else 0.0
	var t := (b * s + f) / e
	if t < 0.0:
		t = 0.0
		s = clampf(-c / a, 0.0, 1.0)
	elif t > 1.0:
		t = 1.0
		s = clampf((b - c) / a, 0.0, 1.0)
	var p1 := from + d1 * s
	var p2 := base + d2 * t
	var dist := p1.distance_to(p2)
	if dist > r:
		return -1.0
	# step back from the closest point to where the shaft enters the capsule
	var back := sqrt(maxf(r * r - dist * dist, 0.0)) / sqrt(a)
	return clampf(s - back, 0.0, 1.0)


# True when a hit at world height y on a body standing at base_y, height h, is a head shot.
static func is_head_shot(y: float, base_y: float, h: float) -> bool:
	return h > 0.3 and (y - base_y) >= h * HEAD_FRAC


# Flee velocity for a scattered bird: away from the arrow's path, plus up.
static func flee_velocity(bird: Vector3, a: Vector3, b: Vector3, speed := 7.0) -> Vector3:
	var away := bird - closest_on_segment(bird, a, b)
	away.y = 0.0
	if away.length() < 0.01:
		away = Vector3(1.0, 0.0, 0.0)
	return away.normalized() * speed + Vector3(0.0, speed * 0.6, 0.0)


# In-game minutes that pass in `delta` real seconds: the free clock runs at
# FREE_RATE; the system clock is real time (1 minute per 60 s).
static func clock_minutes(delta: float, mode: String) -> float:
	return delta * FREE_RATE if mode == "free" else delta / 60.0


# Feathers from a downed bird: 1–3.
static func feathers(rng: RandomNumberGenerator) -> int:
	return rng.randi_range(1, 3)


# Launch direction that lands an arrow of `speed` on `target` from `from`
# (the low, flat arc). Out of range: 45° toward the target.
static func aim_for(from: Vector3, target: Vector3, speed: float, g := GRAVITY) -> Vector3:
	var d := target - from
	var flat := Vector3(d.x, 0.0, d.z)
	var x := flat.length()
	if x < 0.001:
		return d.normalized() if d.length() > 0.001 else Vector3.FORWARD
	var y := d.y
	var v2 := speed * speed
	var disc := v2 * v2 - g * (g * x * x + 2.0 * y * v2)
	var angle := PI * 0.25
	if disc >= 0.0:
		angle = atan((v2 - sqrt(disc)) / (g * x))
	var h := flat / x
	return (h * cos(angle) + Vector3.UP * sin(angle)).normalized()

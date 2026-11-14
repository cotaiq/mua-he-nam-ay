extends RefCounted
# game/life/RatRules.gd — the rules of "Cầm rổ bắt chuột" (rat hunt fix,
# 2026-09-27): pure maths, headless tested (tests/test_rat_rules.gd).
#
# A rat notices the player inside a scare radius that grows with how fast
# the player moves: running is heard from 5 m, walking from 3.5 m, creeping
# (holding Z, or any slow approach) only from 1.5 m. A scared rat flees
# away from the player, probing ±30/60/90° to the sides when the straight
# line is blocked (water, walls, the edge of the yard). After a few flights
# it dashes to a burrow and hides. The basket slam catches a rat inside a
# cone in front of the player.

const SCARE_RUN := 5.0 # m: the player runs
const SCARE_WALK := 3.5 # m: the player walks
const SCARE_SNEAK := 1.5 # m: the player creeps or stands still
const SNEAK_MAX := 2.0 # m/s: at or under this the player counts as creeping
const WALK_MAX := 4.5 # m/s: over this the player counts as running
const SNEAK_SPEED := 1.4 # m/s: walking speed while Z is held

const CONE_REACH := 1.2 # m of basket reach...
const CONE_FORWARD := 0.6 # ...beyond this forward offset: a rat up to 1.8 m out
const CONE_HALF_DEG := 35.0 # half-angle of the catch cone
const COOLDOWN := 0.8 # s between slams
const MISS_SCARE := 4.0 # m: a missed slam scares every rat this close
const FLIGHTS_TO_HIDE := 3 # after this many flights a rat runs to a burrow
const HIDE_S := 5.0 # s a rat stays in its burrow
const WIN := 5 # rats to catch
const PROBE := 1.2 # m ahead a flee direction is probed

const SCURRY_SPEED := 2.5 # m/s
const FLEE_SPEED := 3.2 # m/s
const RUN_CLIP_REF := 1.6 # m/s at which the Rat Run clip plays at speed 1 (no foot slide)


# How far away a rat notices a player moving at `speed` m/s.
static func scare_radius(speed: float, sneaking := false) -> float:
	if sneaking or speed <= SNEAK_MAX:
		return SCARE_SNEAK
	if speed <= WALK_MAX:
		return SCARE_WALK
	return SCARE_RUN


static func is_scared(rat: Vector2, player: Vector2, speed: float, sneaking := false) -> bool:
	return rat.distance_to(player) < scare_radius(speed, sneaking)


# The direction a scared rat at `rat` runs from the player at `player`:
# straight away if `blocked` (a Callable(Vector2) -> bool) lets it through
# PROBE m ahead, else the first free side probe (±30, ±60, ±90, ±120°,
# alternating, the side nearer to straight away first). Vector2.ZERO when
# every probe is blocked (a cornered rat).
static func flee_dir(rat: Vector2, player: Vector2, blocked: Callable) -> Vector2:
	var away := rat - player
	if away.length() < 0.001:
		away = Vector2(0.0, 1.0)
	away = away.normalized()
	for deg in [0.0, 30.0, -30.0, 60.0, -60.0, 90.0, -90.0, 120.0, -120.0]:
		var d := away.rotated(deg_to_rad(deg))
		if not blocked.call(rat + d * PROBE) and not blocked.call(rat + d * PROBE * 0.5):
			return d
	return Vector2.ZERO


# The burrow a rat heads for once it has fled FLIGHTS_TO_HIDE times: the
# nearest one it can reach without running at the player (its direction
# from the rat less than ~100° off straight away), else simply the nearest.
static func pick_burrow(rat: Vector2, player: Vector2, burrows: Array) -> Vector2:
	var away := (rat - player).normalized() if rat.distance_to(player) > 0.001 else Vector2.ZERO
	var best := Vector2.INF
	var best_d := INF
	var any := Vector2.INF
	var any_d := INF
	for b in burrows:
		var bp: Vector2 = b
		var d := rat.distance_to(bp)
		if d < any_d:
			any_d = d
			any = bp
		var to := (bp - rat).normalized() if d > 0.001 else away
		if away == Vector2.ZERO or to.dot(away) > -0.17:
			if d < best_d:
				best_d = d
				best = bp
	return best if best_d < INF else any


# True when a rat at `rat` is under a basket slammed by a player at
# `player` facing `heading` (radians, atan2(x, z) as SceneRebuilder uses):
# within CONE_REACH + CONE_FORWARD in front and CONE_HALF_DEG off the
# facing.
static func in_catch_cone(player: Vector2, heading: float, rat: Vector2) -> bool:
	var to := rat - player
	var d := to.length()
	if d > CONE_REACH + CONE_FORWARD:
		return false
	if d < 0.05:
		return true
	var fwd := Vector2(sin(heading), cos(heading))
	return absf(rad_to_deg(fwd.angle_to(to))) <= CONE_HALF_DEG


# The Rat Run clip's speed_scale for a rat moving at `speed` m/s, so its
# paws don't slide.
static func run_rate(speed: float) -> float:
	return clampf(speed / RUN_CLIP_REF, 0.4, 2.6)


# Yaw (atan2(x, z)) of a velocity; `fallback` when standing still.
static func yaw_of(v: Vector2, fallback: float) -> float:
	return atan2(v.x, v.y) if v.length() > 0.001 else fallback


# How far (degrees, 0..180) a rat's facing is off its velocity.
static func facing_error_deg(yaw: float, v: Vector2) -> float:
	if v.length() < 0.001:
		return 0.0
	return absf(rad_to_deg(angle_difference(yaw, atan2(v.x, v.y))))

extends RefCounted
# game/life/BikeRules.gd — pure bicycle rules (wave 4 Task 1): speed under
# pedalling, slope gravity, rolling resistance, air drag and brakes; the
# speed-dependent steering limit; the lean into a turn; and the crank
# cadence from the wheel speed through the gear. No scene access, so the
# headless tests can run it.
#
# Units: metres, seconds, radians. Speeds are along the ground. A positive
# slope_sin is uphill. Steer and curvature are positive to the rider's left.

const G := 9.8
const WHEEL_R := 0.28 # a child's 22-inch Phượng Hoàng wheel, metres
const WHEELBASE := 0.9
const GEAR := 2.5 # wheel turns per crank turn
const CADENCE_MAX := 160.0 # crank rpm a child's legs can still follow
const PEDAL_MIN := 0.05 # throttle below this is coasting

const CAP_FLAT := 7.0 # m/s pedalling on the flat
const CAP_SPRINT := 11.0 # m/s standing on the pedals (Shift)
const CAP_DOWNHILL := 16.0 # m/s: the rider rides the brakes above this
const POWER := 4.0 # pedal power per kg (rider + bike), m²/s³
const POWER_SPRINT := 7.0
const PEDAL_ACCEL_MAX := 2.0 # m/s² from a standing start
const PEDAL_ACCEL_SPRINT := 3.0
const ROLL_RES := 0.1 # m/s² rolling resistance on a road
const ROLL_RES_ROUGH := 0.45 # off the road: grass, scree
const AIR_DRAG := 0.003 # per metre (a = k v²)
const BRAKE := 4.0 # m/s², S
const BRAKE_HARD := 10.0 # m/s², Space — must beat the steepest slope gravity
# can add (G * sin(atan(1.5)) ≈ 8.15 m/s², the clamp in Bicycle._move), so a
# race-start hold (brake:1, hard:true) on a steep downhill can never creep

const STEER_MAX := 0.6 # rad at the fork at walking pace
const LAT_ACCEL_MAX := 5.6 # m/s²: a child's tightest safe turn at speed
const STEER_RATE := 4.0 # rad/s the fork turns toward the wanted angle
const PIVOT_SPEED := 1.2 # m/s: effective roll for steering while pedalling at a crawl (heading += yaw_speed * kappa * dt)
const LEAN_MAX := deg_to_rad(30.0)

# Walking the bike back (S from a stop): the child pushes it backward with
# both feet on the ground, at a slow walk.
const REVERSE_FROM := 0.25 # m/s: S below this walks the bike back instead of braking
const REVERSE_MAX := 1.0 # m/s backward
const REVERSE_ACCEL := 1.5 # m/s²
const REVERSE_STOP := 3.0 # m/s²: letting go of S (or W) stops the walk


# One step of the speed along the ground. throttle/brake are 0..1, hard is
# the Space brake, sprint the Shift pedal (only when stamina allows it).
static func step_speed(v: float, throttle: float, brake: float, hard: bool, sprint: bool, slope_sin: float, dt: float, rough := false) -> float:
	var a := -G * slope_sin
	var rr := ROLL_RES_ROUGH if rough else ROLL_RES
	# resistance only ever slows the bike down to a stop, never backward
	var res := rr + AIR_DRAG * v * v
	v += a * dt
	v = maxf(0.0, v - res * dt) if v > 0.0 else minf(0.0, v + res * dt)
	var cap := CAP_SPRINT if sprint else CAP_FLAT
	if throttle > PEDAL_MIN and v < cap:
		var p := POWER_SPRINT if sprint else POWER
		var amax := PEDAL_ACCEL_SPRINT if sprint else PEDAL_ACCEL_MAX
		var drive := minf(amax, p / maxf(v, 0.5)) * clampf(throttle, 0.0, 1.0)
		v = minf(cap, v + drive * dt)
	var decel := 0.0
	if brake > 0.0:
		decel = BRAKE * clampf(brake, 0.0, 1.0)
	if hard:
		decel = maxf(decel, BRAKE_HARD)
	if decel > 0.0:
		v = move_toward(v, 0.0, decel * dt)
	# no reverse gear: rolling back down a hill stops at 0 (the rider puts
	# a foot down), and the downhill brake cap
	return clampf(v, 0.0, CAP_DOWNHILL)


# One step of the speed while walking the bike back (the speed is <= 0
# here; step_speed never goes below 0). back = S held: the speed builds
# toward -REVERSE_MAX; otherwise it returns to a stop. A bike still rolling
# forward is braked to 0 first. Slopes and resistance don't matter at a
# walk: the feet hold the bike.
static func step_reverse(v: float, back: bool, dt: float) -> float:
	if v > 0.0:
		return maxf(0.0, v - BRAKE * dt)
	if back:
		return move_toward(v, -REVERSE_MAX, REVERSE_ACCEL * dt)
	return move_toward(v, 0.0, REVERSE_STOP * dt)


# Tightest path curvature (1/m) the rider will steer at speed v: the fork
# limit at walking pace, then a lateral-acceleration limit, so the steering
# falls with speed.
static func max_curvature(v: float) -> float:
	var fork := tan(STEER_MAX) / WHEELBASE
	if v < 0.1:
		return fork
	return minf(fork, LAT_ACCEL_MAX / (v * v))


# The fork angle for that curvature (kinematic bicycle).
static func max_steer(v: float) -> float:
	return atan(max_curvature(v) * WHEELBASE)


static func curvature(steer: float) -> float:
	return tan(steer) / WHEELBASE


# Heading change per second for the fork angle at speed v.
static func yaw_rate(v: float, steer: float) -> float:
	return v * curvature(steer)


# The balance lean into a turn: atan(v² κ / g), clamped at 30°.
static func lean(v: float, kappa: float) -> float:
	return clampf(atan(v * v * kappa / G), -LEAN_MAX, LEAN_MAX)


# Crank cadence the legs turn at: the wheel's rpm through the gear while
# pedalling, 0 when coasting (freewheel) or when the wheel is too fast for
# the legs to follow (a fast downhill: the crank stops, the feet stay level).
static func crank_rpm(v: float, throttle: float) -> float:
	if throttle <= PEDAL_MIN:
		return 0.0
	var rpm := wheel_rpm(v) / GEAR
	return 0.0 if rpm > CADENCE_MAX else rpm


static func wheel_rpm(v: float) -> float:
	return v / (TAU * WHEEL_R) * 60.0


# Wheel spin rate, rad/s.
static func wheel_rate(v: float) -> float:
	return v / WHEEL_R



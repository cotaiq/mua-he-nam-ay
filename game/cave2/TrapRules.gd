extends RefCounted
# Pure rules of the secret cave's four traps (plan 4a, K3): when one goes
# off, how long it rests, where the rolling boulder is, when a net lets go.
# Traps.gd (the scene side) reads these; no node is needed here.

const COOLDOWN := {"darts": 6.0, "boulder": 20.0, "net": 15.0, "bats": 25.0}
const TRIGGER_DY := 1.8
const BOULDER_SPEED := 6.0
const BOULDER_HIT := 1.25
const NET_PRESSES := 8
const DART_TIMES := [0.35, 0.55, 0.75]


static func _v(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


# The player stands on the trap's plate: within `r` on the ground plane and
# less than 1.8 m off its height (a ledge above does not spring it).
static func triggered(trap: Dictionary, p: Vector3) -> bool:
	var t := _v(trap.trigger)
	var d := Vector2(p.x - t.x, p.z - t.z).length()
	return d < float(trap.r) and absf(p.y - t.y) < TRIGGER_DY


static func ready(last_fire: float, now: float, kind: String) -> bool:
	return now - last_fire >= float(COOLDOWN.get(kind, 10.0))


# Along the straight line from start to end, t seconds after it started
# rolling; it stops at end.
static func boulder_pos(start: Vector3, end: Vector3, t: float, speed := BOULDER_SPEED) -> Vector3:
	return start.move_toward(end, speed * t)


static func boulder_hits(bpos: Vector3, p: Vector3) -> bool:
	return bpos.distance_to(p) < BOULDER_HIT


static func net_escaped(presses: int) -> bool:
	return presses >= NET_PRESSES


# Seconds after the trap goes off at which each dart leaves the wall.
static func dart_times() -> Array:
	return DART_TIMES.duplicate()

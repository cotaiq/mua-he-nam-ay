extends RefCounted
# One bottom-right thumb cluster (mobile ARPG layout): the big attack orb in
# the corner and every technique as a wedge on two rings fanned round it, from
# its left (160 deg) over the top to up-right (285 deg). Nothing is hidden or
# paged: the inner ring holds the everyday skills, the outer ring the rest.
const SIDE := 280.0
const CENTER := Vector2(110, 110) # (old movement ring; kept for the hidden Jump / Run / Dodge buttons)
const RADIUS := 84.0
const BUTTON := 88.0 # W1.8: 88 logical px = 44 dp at the 0.5 touch scale; ring_position() centres on it
const ATTACK := 112.0
const MARGIN := 12.0
const ATTACK_CENTER := Vector2(218, 210)
const A_FROM := 160.0 # degrees, screen space (0 = right, 90 = down, 180 = left, 270 = up)
const A_TO := 285.0
const RINGS := [[64.0, 124.0, 5], [130.0, 196.0, 9]] # [inner radius, outer radius, wedges]

static func ring_position(index: int) -> Vector2:
	var angle := deg_to_rad(180.0 + index * 45.0)
	return CENTER + Vector2(cos(angle), sin(angle)) * RADIUS - Vector2.ONE * BUTTON * 0.5

## Top-left corner of the attack orb.
static func attack_position() -> Vector2:
	return ATTACK_CENTER - Vector2.ONE * ATTACK * 0.5

static func wedge_count() -> int:
	var n := 0
	for ring in RINGS:
		n += int(ring[2])
	return n

## Wedge `index` (0.. wedge_count()-1, inner ring first, left to right over the top):
## {c: centre in cluster space, r0, r1: radii, a0, a1: degrees}.
static func wedge(index: int) -> Dictionary:
	var i := index
	for ring in RINGS:
		var n := int(ring[2])
		if i < n:
			var step := (A_TO - A_FROM) / float(n)
			return {"c": ATTACK_CENTER, "r0": ring[0], "r1": ring[1], "a0": A_FROM + step * i, "a1": A_FROM + step * (i + 1)}
		i -= n
	return {}

## The wedge's bounding box in cluster space.
static func wedge_rect(w: Dictionary) -> Rect2:
	var c: Vector2 = w.c
	var r := Rect2(c + Vector2.from_angle(deg_to_rad(w.a0)) * w.r0, Vector2.ZERO)
	for k in 9:
		var a := deg_to_rad(lerpf(w.a0, w.a1, k / 8.0))
		r = r.expand(c + Vector2.from_angle(a) * w.r0).expand(c + Vector2.from_angle(a) * w.r1)
	return r.grow(2.0)

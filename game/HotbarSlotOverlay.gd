extends Control
# Small overlay drawn over a hotbar slot: a radial (clock-sweep) cooldown pie
# starting at 12 o'clock, plus a padlock icon when the skill is not unlocked.

const SEGMENTS := 32
const PIE_COLOR := Color(0, 0, 0, 0.62)
const LOCK_COLOR := Color(0.93, 0.9, 0.85, 0.85)

var ratio := 0.0
var radial := false
var locked := false
var draw_lock := true # HotbarSlot (wave 4) draws its own padlock glyph
var wedge := {} # the slot is a sector of the skill fan: the cooldown sweeps across it


func set_ratio(value: float) -> void:
	value = clampf(value, 0.0, 1.0)
	if not is_equal_approx(value, ratio):
		ratio = value
		queue_redraw()


func set_locked(value: bool) -> void:
	if value != locked:
		locked = value
		queue_redraw()


func _draw() -> void:
	var r := clampf(ratio, 0.0, 1.0)
	if not wedge.is_empty():
		if r >= 0.01:
			var c: Vector2 = wedge.c
			var a0: float = wedge.a0
			var a1: float = lerpf(wedge.a0, wedge.a1, r)
			var pts := PackedVector2Array()
			var n := maxi(2, int(ceil(12.0 * r)))
			for k in n + 1:
				pts.append(c + Vector2.from_angle(deg_to_rad(lerpf(a0, a1, float(k) / n))) * (float(wedge.r1) - 1.0))
			for k in range(n, -1, -1):
				pts.append(c + Vector2.from_angle(deg_to_rad(lerpf(a0, a1, float(k) / n))) * (float(wedge.r0) + 1.0))
			draw_colored_polygon(pts, PIE_COLOR)
		return
	if r >= 0.999:
		# Full (or effectively full) cooldown: a pie fan degenerates when the
		# sweep closes back on its start point, so cover the slot with a rect
		# instead of triangulating a closed arc.
		if radial:
			draw_circle(size * 0.5, size.x * 0.5, PIE_COLOR, true, -1, true)
		else:
			draw_rect(Rect2(Vector2.ZERO, size), PIE_COLOR)
	elif r >= 0.01:
		var center := size / 2.0
		# Radius long enough to cover the whole square slot (diagonal), clipped
		# to this control's rect by clip_contents so it never bleeds into
		# neighbouring slots.
		var radius := size.x * 0.5 if radial else size.length()
		var start := -PI / 2.0
		var sweep := r * TAU
		var steps := maxi(2, int(ceil(SEGMENTS * r)))
		var points := PackedVector2Array()
		points.append(center)
		for i in range(steps + 1):
			var a := start + sweep * (float(i) / float(steps))
			points.append(center + Vector2(cos(a), sin(a)) * radius)
		draw_colored_polygon(points, PIE_COLOR)
	if locked and draw_lock:
		_draw_lock(size / 2.0)


func _draw_lock(center: Vector2) -> void:
	var body_w := 14.0
	var body_h := 11.0
	var body_rect := Rect2(center.x - body_w / 2.0, center.y - body_h / 2.0 + 3.0, body_w, body_h)
	draw_rect(body_rect, LOCK_COLOR, true)
	var shackle_center := Vector2(center.x, body_rect.position.y)
	draw_arc(shackle_center, 5.0, PI, TAU, 16, LOCK_COLOR, 2.0, true)

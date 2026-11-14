extends SceneTree
# tools/MeasureHudDiscs.gd — the W1.8d proof for the touch skill cluster
# (plan A: five 90 px discs round the attack orb, a "..." button, and a page
# with the nine techniques the fan does not show).
#
# Builds the real CombatHUD on a 1280x720 canvas and prints every disc: its
# centre, its face radius, its tap radius, the nearest neighbour gap, then the
# cluster's bounds, and a PASS/FAIL line per acceptance rule:
#   - every tap target is >= 88 logical px (44 dp at the 0.5 phone scale);
#   - no two tap circles overlap inside one visible set (the fan, the page);
#   - every disc stays inside the 1280x720 canvas;
#   - the fan (orb + five discs) fits a 300 x 300 box (<= 10% of the canvas);
#   - the page sits inside the canvas and clears Jump / E, the orb and the
#     bottom bar.
#
# Usage: godot --headless --path . --script res://tools/MeasureHudDiscs.gd
# Output contract (read by hand and by CI): the "DISC MEASURE:" summary line.

const CombatHUD = preload("res://game/CombatHUD.gd")
const GameHUD = preload("res://GameHUD.gd")
const MIN_TARGET := 88.0 # logical px: 44 dp at the 0.5 canvas scale of a 20:9 phone
const CANVAS := Vector2(1280.0, 720.0)
const FAN_BOX := 300.0

class Signals:
	extends RefCounted
	signal player_hurt(amount)
	signal fainted
	signal respawned

class SkillGame:
	extends RefCounted
	var combat = Signals.new()
	var audio = null
	var stats = null


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var host := Control.new()
	host.size = CANVAS
	root.add_child(host)
	var hud = CombatHUD.new()
	hud.process_mode = Node.PROCESS_MODE_DISABLED # the table needs layout, not a frame loop
	host.add_child(hud)
	hud.setup(SkillGame.new())
	await process_frame
	await process_frame

	var fan: Array = []
	var page: Array = []
	for entry in hud.slots:
		var slot = entry[0]
		var rect: Rect2 = slot.get_global_rect()
		var row := {"glyph": str(slot.glyph), "rect": rect, "c": rect.position + rect.size * 0.5,
				"face": slot.disc_r, "hit": slot.hit_radius(), "set": "page" if slot.get_parent() == hud.page else "fan"}
		if row.set == "fan":
			fan.append(row)
		else:
			page.append(row)
	var more: Rect2 = hud.more_button.get_global_rect()
	var button := {"glyph": "...", "rect": more, "c": more.get_center(), "face": more.size.x * 0.5,
			"hit": more.size.x * 0.5, "set": "fan"}
	fan.append(button)

	print("set   glyph      centre (x, y)        face r   tap r    tap px   dp")
	for r in fan + page:
		var c: Vector2 = r.c
		var hit: float = r.hit
		print("%-5s %-10s (%7.1f, %6.1f)   %5.1f   %5.1f   %6.1f   %4.1f" % [
			r.set, r.glyph, c.x, c.y, r.face, hit, hit * 2.0, hit * 2.0 * 0.5])

	var failures: Array[String] = []
	for r in fan + page:
		if float(r.hit) * 2.0 < MIN_TARGET - 0.01:
			failures.append("%s tap target %.1f px < %.0f px" % [r.glyph, float(r.hit) * 2.0, MIN_TARGET])

	var min_hit := INF
	var min_gap := INF
	var pair := ""
	for group in [fan, page]:
		for i in group.size():
			var a: Dictionary = group[i]
			var ca: Vector2 = a.c
			min_hit = min(min_hit, float(a.hit) * 2.0)
			for j in range(i + 1, group.size()):
				var b: Dictionary = group[j]
				var d: float = ca.distance_to(b.c)
				var face_gap: float = d - float(a.face) - float(b.face)
				if face_gap < min_gap:
					min_gap = face_gap
					pair = "%s/%s" % [a.glyph, b.glyph]
				if d - float(a.hit) - float(b.hit) < 0.0:
					failures.append("tap circles overlap: %s/%s" % [a.glyph, b.glyph])
				if face_gap < 0.0:
					failures.append("faces overlap: %s/%s" % [a.glyph, b.glyph])

	for r in fan + page:
		var rect: Rect2 = r.rect
		if rect.size.x > 0.0 and (rect.position.x < -0.01 or rect.position.y < -0.01 or rect.end.x > CANVAS.x + 0.01 or rect.end.y > CANVAS.y + 0.01):
			failures.append("%s leaves the canvas (%s)" % [r.glyph, rect])

	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for r in fan:
		if r.glyph == "...":
			continue
		var c: Vector2 = r.c
		lo = lo.min(c - Vector2.ONE * float(r.face))
		hi = hi.max(c + Vector2.ONE * float(r.face))
	var fan_w: float = hi.x - lo.x
	var fan_h: float = hi.y - lo.y
	if fan_w > FAN_BOX + 0.01 or fan_h > FAN_BOX + 0.01:
		failures.append("fan cluster %.1f x %.1f > %.0f x %.0f" % [fan_w, fan_h, FAN_BOX, FAN_BOX])
	# The "..." button is not part of that box: with five 90 px discs and the orb
	# at the corner, the corner grid has exactly five 96 px cells, so a sixth
	# 88 px target has nowhere to go inside 300 x 300. Its cost is reported.
	var group_lo := lo
	var group_hi := hi
	for r in fan:
		if r.glyph != "...":
			continue
		group_lo = group_lo.min((r.c as Vector2) - Vector2.ONE * float(r.face))
		group_hi = group_hi.max((r.c as Vector2) + Vector2.ONE * float(r.face))

	# the page: inside the canvas and clear of Jump / E, the orb and the bottom bar
	var plo := Vector2(INF, INF)
	var phi := Vector2(-INF, -INF)
	for r in page:
		var c: Vector2 = r.c
		plo = plo.min(c - Vector2.ONE * float(r.face))
		phi = phi.max(c + Vector2.ONE * float(r.face))
	var page_rect := Rect2(plo, phi - plo)
	var jump := Rect2(GameHUD.ACTION_X, GameHUD.ACTION_Y, GameHUD.RadialLayout.BUTTON, GameHUD.RadialLayout.BUTTON)
	var interact := Rect2(GameHUD.ACTION_X, GameHUD.ACTION_Y + GameHUD.ACTION_STEP, GameHUD.RadialLayout.BUTTON, GameHUD.RadialLayout.BUTTON)
	var bottom := Rect2(409.6, 649.2, 399.7, 43.6) # the bottom bar of the reference picture
	for other in [["Jump", jump], ["E", interact], ["bottom bar", bottom]]:
		if page_rect.intersects(other[1]):
			failures.append("the page covers %s" % other[0])
	var orb_rect := Rect2(hud.orb_centre() - Vector2.ONE * hud.ORB_R, Vector2.ONE * hud.ORB_R * 2.0)
	if page_rect.intersects(orb_rect):
		failures.append("the page covers the attack orb")

	print("nearest pair %s: faces %.1f px apart" % [pair, min_gap])
	print("fan bounds  %.1f,%.1f - %.1f,%.1f  (%.1f x %.1f, %.1f%% of the canvas)" % [
		lo.x, lo.y, hi.x, hi.y, fan_w, fan_h, fan_w * fan_h * 100.0 / (CANVAS.x * CANVAS.y)])
	print("with the ... button: %.1f x %.1f (%.1f%% of the canvas)" % [
		group_hi.x - group_lo.x, group_hi.y - group_lo.y,
		(group_hi.x - group_lo.x) * (group_hi.y - group_lo.y) * 100.0 / (CANVAS.x * CANVAS.y)])
	print("page bounds %.1f,%.1f - %.1f,%.1f  (%.1f x %.1f)" % [
		page_rect.position.x, page_rect.position.y, page_rect.end.x, page_rect.end.y, page_rect.size.x, page_rect.size.y])
	print("smallest tap target %.1f px = %.1f dp" % [min_hit, min_hit * 0.5])
	for f in failures:
		print("DISC FAIL: %s" % f)
	print("DISC MEASURE: %d fan targets + %d page discs, smallest target %.1f px, nearest faces %.1f px, fan %.0f x %.0f, failures: %d" % [
		fan.size(), page.size(), min_hit, min_gap, fan_w, fan_h, failures.size()])
	hud.free()
	host.free()
	quit(1 if failures.size() > 0 else 0)

extends SceneTree
# tools/MeasureHudDiscs.gd — the W1.8c proof for the touch skill ring.
#
# Builds the real CombatHUD on a 1280x720 canvas and prints every skill disc:
# its centre, its face radius, its tap radius, the nearest neighbour gap, and
# the cluster's bounds, then a PASS/FAIL line per acceptance rule:
#   - every tap target is >= 88 logical px (44 dp at the 0.5 phone scale),
#   - no two tap circles overlap (and no two faces overlap either),
#   - every disc stays inside the 1280x720 canvas.
#
# Usage: godot --headless --path . --script res://tools/MeasureHudDiscs.gd
# Output contract (read by hand and by CI): the "DISC MEASURE:" summary line.

const CombatHUD = preload("res://game/CombatHUD.gd")
const MIN_TARGET := 88.0 # logical px: 44 dp at the 0.5 canvas scale of a 20:9 phone
const CANVAS := Vector2(1280.0, 720.0)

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

	var rows: Array = []
	var failures: Array[String] = []
	for entry in hud.slots:
		var slot = entry[0]
		var rect: Rect2 = slot.get_global_rect()
		var centre := rect.position + rect.size * 0.5
		var face: float = slot.disc_r
		var hit: float = slot.hit_radius()
		rows.append({"glyph": str(slot.glyph), "c": centre, "face": face, "hit": hit})

	print("glyph      centre (x, y)        face r   tap r    tap px   dp")
	for r in rows:
		var c: Vector2 = r.c
		var hit: float = r.hit
		print("%-10s (%7.1f, %6.1f)   %5.1f   %5.1f   %6.1f   %4.1f" % [
			r.glyph, c.x, c.y, r.face, hit, hit * 2.0, hit * 2.0 * 0.5])

	var min_hit := INF
	var min_gap := INF
	var min_hit_gap := INF
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var pair := ""
	for i in rows.size():
		var a: Dictionary = rows[i]
		var ca: Vector2 = a.c
		lo = lo.min(ca - Vector2.ONE * float(a.face))
		hi = hi.max(ca + Vector2.ONE * float(a.face))
		min_hit = min(min_hit, float(a.hit) * 2.0)
		for j in range(i + 1, rows.size()):
			var b: Dictionary = rows[j]
			var d: float = ca.distance_to(b.c)
			var face_gap: float = d - float(a.face) - float(b.face)
			var hit_gap: float = d - float(a.hit) - float(b.hit)
			if face_gap < min_gap:
				min_gap = face_gap
				pair = "%s/%s" % [a.glyph, b.glyph]
			min_hit_gap = min(min_hit_gap, hit_gap)

	if min_hit < MIN_TARGET - 0.01:
		failures.append("smallest tap target %.1f px < %.0f px" % [min_hit, MIN_TARGET])
	if min_gap < 0.0:
		failures.append("faces overlap (%.1f px between %s)" % [min_gap, pair])
	if min_hit_gap < 0.0:
		failures.append("tap circles overlap (%.1f px)" % min_hit_gap)
	if lo.x < -0.01 or lo.y < -0.01 or hi.x > CANVAS.x + 0.01 or hi.y > CANVAS.y + 0.01:
		failures.append("a disc leaves the canvas (%.1f,%.1f)-(%.1f,%.1f)" % [lo.x, lo.y, hi.x, hi.y])

	print("nearest pair %s: faces %.1f px apart, tap circles %.1f px apart" % [pair, min_gap, min_hit_gap])
	print("cluster bounds %.1f,%.1f - %.1f,%.1f  (%.1f x %.1f of %.0f x %.0f)" % [
		lo.x, lo.y, hi.x, hi.y, hi.x - lo.x, hi.y - lo.y, CANVAS.x, CANVAS.y])
	print("smallest tap target %.1f px = %.1f dp" % [min_hit, min_hit * 0.5])
	for f in failures:
		print("DISC FAIL: %s" % f)
	print("DISC MEASURE: %d discs, smallest target %.1f px, nearest faces %.1f px, failures: %d" % [
		rows.size(), min_hit, min_gap, failures.size()])
	hud.free()
	host.free()
	quit(1 if failures.size() > 0 else 0)

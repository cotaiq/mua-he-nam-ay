extends SceneTree
# tools/MeasureHudDiscs.gd — the W1.8c proof for the touch skill ring, re-aimed
# at the UI-HUD-CORNER honeycomb lattice (R1, 15/11).
#
# Builds the real CombatHUD on a 1280x720 canvas and prints every skill disc:
# its centre, its face radius, its tap radius, the nearest neighbour gap, and
# the cluster's bounds, then a PASS/FAIL line per acceptance rule:
#   - every tap target is >= 88 logical px (44 dp at the 0.5 phone scale),
#   - no two tap circles overlap (and no two faces overlap either), with at
#     least 12 px of air between faces and 2 px between tap circles,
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
	# --res=1920x1080 (optional): resize the window and re-check the same
	# logical-canvas rules — with stretch canvas_items the layout must not
	# move when the window is not 1280x720. UI-HUD-CORNER §5.
	var res := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--res="):
			res = a.substr(6)
	if res != "":
		var parts := res.split("x")
		if parts.size() == 2:
			root.size = Vector2i(int(parts[0]), int(parts[1]))
		var scale := minf(root.size.x / CANVAS.x, root.size.y / CANVAS.y)
		print("RES window %dx%d, canvas %.0fx%.0f, scale %.2f" % [root.size.x, root.size.y, CANVAS.x, CANVAS.y, scale])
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
	if min_gap < 12.0:
		failures.append("nearest faces %.1f px apart (< 12 px, %s)" % [min_gap, pair])
	if min_hit_gap < 0.0:
		failures.append("tap circles overlap (%.1f px)" % min_hit_gap)
	elif min_hit_gap < 2.0:
		failures.append("nearest tap circles %.1f px apart (< 2 px)" % min_hit_gap)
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

	# --- AC-03B.4: the real rects of the bottom action cluster and the joystick ---
	# The pair and the stick must keep 96 logical px (48 dp at the 0.5 canvas
	# scale) off the screen edges, clear of the Android gesture bar, and the
	# pair must not sit on a disc or the orb (AC-03B.5's file list built them).

	const EDGE_MIN := 96.0
	var ghud = preload("res://GameHUD.gd").new()
	ghud.process_mode = Node.PROCESS_MODE_DISABLED
	host.add_child(ghud)
	await process_frame
	await process_frame
	# A CanvasLayer's root anchors to the viewport, so pin it to the canvas.
	ghud.root.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	ghud.root.size = CANVAS
	await process_frame

	var edge_failures: Array[String] = []
	var controls := [
		["joystick", ghud.joystick.get_global_rect()],
		["jump", ghud.jump_button.get_global_rect()],
		["interact", ghud.interact_button.get_global_rect()],
	]
	print("")
	print("AC-03B.4   rect                     right   bottom    dp")
	for entry in controls:
		var who: String = entry[0]
		var r: Rect2 = entry[1]
		var right: float = CANVAS.x - r.end.x
		var bottom: float = CANVAS.y - r.end.y
		print("%-10s (%6.1f,%6.1f) %3.0fx%-3.0f  %6.1f  %6.1f  %5.1f" % [
			who, r.position.x, r.position.y, r.size.x, r.size.y, right, bottom, bottom * 0.5])
		if right < EDGE_MIN - 0.01:
			edge_failures.append("%s is %.1f px from the right edge (< %.0f)" % [who, right, EDGE_MIN])
		if bottom < EDGE_MIN - 0.01:
			edge_failures.append("%s is %.1f px from the bottom edge (< %.0f)" % [who, bottom, EDGE_MIN])
		if who == "joystick" and r.position.x < EDGE_MIN - 0.01:
			edge_failures.append("joystick is %.1f px from the left edge (< %.0f)" % [r.position.x, EDGE_MIN])
		if r.position.x < -0.01 or r.position.y < -0.01 or r.end.x > CANVAS.x + 0.01 or r.end.y > CANVAS.y + 0.01:
			edge_failures.append("%s leaves the canvas (%s)" % [who, r])
		for d in rows:
			var gap: float = _rect_circle_gap(r, d.c, float(d.face))
			if gap < 0.0:
				edge_failures.append("%s overlaps %s by %.1f px" % [who, d.glyph, -gap])

	var jump: Rect2 = controls[1][1]
	var interact: Rect2 = controls[2][1]
	var pair_gap: float = interact.position.y - jump.end.y
	if pair_gap < 0.0:
		edge_failures.append("jump/interact overlap by %.1f px" % -pair_gap)
	var nearest := INF
	var nearest_pair := ""
	for entry in controls:
		if entry[0] == "joystick":
			continue # the stick lives on the other side; shown for the record
		for d in rows:
			var gap: float = _rect_circle_gap(entry[1], d.c, float(d.face))
			if gap < nearest:
				nearest = gap
				nearest_pair = "%s/%s" % [entry[0], d.glyph]

	print("action cluster (%.1f,%.1f) %.0fx%.0f; jump/interact gap %.1f px" % [
		ghud.action_cluster.get_global_rect().position.x,
		ghud.action_cluster.get_global_rect().position.y,
		ghud.action_cluster.get_global_rect().size.x,
		ghud.action_cluster.get_global_rect().size.y, pair_gap])
	print("nearest button/disc pair %s: %.1f px apart" % [nearest_pair, nearest])
	for f in edge_failures:
		print("EDGE FAIL: %s" % f)
	print("EDGE MEASURE: jump %.1f/%.1f px, interact %.1f/%.1f px, joystick %.1f left, nearest disc %.1f px, failures: %d" % [
		CANVAS.x - jump.end.x, CANVAS.y - jump.end.y,
		CANVAS.x - interact.end.x, CANVAS.y - interact.end.y,
		controls[0][1].position.x, nearest, edge_failures.size()])
	ghud.free()
	host.free()
	quit(1 if failures.size() + edge_failures.size() > 0 else 0)


## Signed gap between a rect and a circle: < 0 means they overlap.
static func _rect_circle_gap(r: Rect2, c: Vector2, radius: float) -> float:
	var p := Vector2(clampf(c.x, r.position.x, r.end.x), clampf(c.y, r.position.y, r.end.y))
	return p.distance_to(c) - radius

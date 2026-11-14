extends "res://tests/TestCase.gd"
# Wave 4, Task 3: the 5 summit flags (game/mountain/Summits.gd). Reuses the
# same flood-fill proof as tests/test_mountains.gd to show all 5 chosen
# summits are walkable, not just that the generator's own 21 summits are.

const Mountains = preload("res://RealismMountains.gd")
const Summits = preload("res://game/mountain/Summits.gd")
const WALK_MAX := 1.19175 # tan(50 deg): the player's floor_max_angle


func _load_mountains() -> RefCounted:
	var m = Mountains.new(null)
	check(m.load_data(), "mountain data loads")
	return m


func test_five_summits_are_chosen_and_well_separated() -> void:
	var m = _load_mountains()
	if not m.ok:
		return
	var s = Summits.new()
	var picks: Array = s._pick_summits(m)
	check(picks.size() == 5, "5 summit flags are chosen (%d)" % picks.size())
	var worst := INF
	for i in picks.size():
		for j in range(i + 1, picks.size()):
			var d: float = Vector2(picks[i].x - picks[j].x, picks[i].z - picks[j].z).length()
			worst = minf(worst, d)
	check(worst > 150.0, "the 5 summits are well separated (closest pair %.0f m)" % worst)
	# The main summit at the footpath's end is always one of the 5.
	var main: Vector3 = m.goals[m.goals.size() - 1]
	var has_main := false
	for p in picks:
		if Vector2(p.x - main.x, p.z - main.z).length() < 4.0:
			has_main = true
	check(has_main, "the main summit (footpath's end) is one of the 5 flags")


# Flood fill over the walkable 1 m cells (same method as
# test_mountains.gd's test_every_summit_is_reachable_on_foot): every one of
# the 5 chosen summit flags is reachable on foot from the village.
func test_five_summits_are_reachable_on_foot() -> void:
	var m = _load_mountains()
	if not m.ok:
		return
	var s = Summits.new()
	var picks: Array = s._pick_summits(m)
	var n: int = m.n
	var hs: PackedFloat32Array = m.heights
	var walk := PackedByteArray()
	walk.resize((n - 1) * (n - 1))
	for iz in n - 1:
		var row := iz * n
		for ix in n - 1:
			var h00 := maxf(hs[row + ix], 0.0)
			var h10 := maxf(hs[row + ix + 1], 0.0)
			var h01 := maxf(hs[row + n + ix], 0.0)
			var h11 := maxf(hs[row + n + ix + 1], 0.0)
			var g1 := Vector2(h10 - h00, h01 - h00).length()
			var g2 := Vector2(h11 - h01, h11 - h10).length()
			walk[iz * (n - 1) + ix] = 1 if maxf(g1, g2) <= WALK_MAX else 0
	var start: Vector3 = m.trail[0]
	var st0: int = int(round(start.z - m.z0)) * (n - 1) + int(round(start.x - m.x0))
	var seen := PackedByteArray()
	seen.resize(walk.size())
	var stack := PackedInt32Array([st0])
	seen[st0] = 1
	var w := n - 1
	while not stack.is_empty():
		var c := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		var cx := c % w
		var cz := c / w
		for d in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var nx: int = cx + d[0]
			var nz: int = cz + d[1]
			if nx < 0 or nz < 0 or nx >= w or nz >= w:
				continue
			var ni := nz * w + nx
			if seen[ni] == 0 and walk[ni] == 1:
				seen[ni] = 1
				stack.append(ni)
	var unreached := []
	for sm in picks:
		var sx: int = int(round(sm.x - m.x0))
		var sz: int = int(round(sm.z - m.z0))
		var found := false
		for dz in range(-3, 4):
			for dx in range(-3, 4):
				var i := clampi(sz + dz, 0, w - 1) * w + clampi(sx + dx, 0, w - 1)
				found = found or seen[i] == 1
		if not found:
			unreached.append(sm)
	check(unreached.is_empty(), "every one of the 5 summit flags is reachable on foot, unreached: %s" % [unreached])


# --- Journal line + save dict, without a running game ---

func test_quest_lines_show_progress_out_of_five() -> void:
	var s = Summits.new()
	s.points = [
		{"name": "Đỉnh Mây", "pos": Vector3.ZERO, "reached": true},
		{"name": "Đỉnh Gió", "pos": Vector3.ZERO, "reached": false},
		{"name": "Đỉnh Thông", "pos": Vector3.ZERO, "reached": false},
		{"name": "Đỉnh Đá", "pos": Vector3.ZERO, "reached": false},
		{"name": "Đỉnh Chim", "pos": Vector3.ZERO, "reached": false},
	]
	var lines := s.quest_lines()
	check(lines.size() == 1, "one journal line for the summits")
	check("1/5" in lines[0], "the journal shows 1/5 summits (%s)" % lines[0])


func test_save_and_load_round_trip() -> void:
	var s = Summits.new()
	s.points = [
		{"name": "Đỉnh Mây", "pos": Vector3.ZERO, "reached": true},
		{"name": "Đỉnh Gió", "pos": Vector3.ZERO, "reached": true},
		{"name": "Đỉnh Thông", "pos": Vector3.ZERO, "reached": false},
	]
	s.title_given = false
	var d := s.to_dict()
	check(d.get("reached", []).size() == 2, "to_dict records the 2 reached summits")
	var loaded = Summits.new()
	loaded.points = [
		{"name": "Đỉnh Mây", "pos": Vector3.ZERO, "reached": false},
		{"name": "Đỉnh Gió", "pos": Vector3.ZERO, "reached": false},
		{"name": "Đỉnh Thông", "pos": Vector3.ZERO, "reached": false},
	]
	loaded.from_dict(d)
	check(loaded.reached_count() == 2, "from_dict restores the 2 reached summits (%d)" % loaded.reached_count())
	check(not loaded.title_given, "the title flag round-trips as false")


# Loading a save over a session that already reached summits: the save is
# the truth, so a summit it doesn't list goes back to unreached (wave 4
# Task 7: from_dict used to only ever set reached = true).
func test_load_clears_summits_the_save_does_not_list() -> void:
	var s = Summits.new()
	s.points = [
		{"name": "Đỉnh Mây", "pos": Vector3.ZERO, "reached": true},
		{"name": "Đỉnh Gió", "pos": Vector3.ZERO, "reached": true},
	]
	s.from_dict({"reached": ["Đỉnh Gió"], "title": false})
	check(not s.points[0].reached and s.points[1].reached, "only the saved summit stays reached")
	s.from_dict({})
	check(s.reached_count() == 0, "an older save without summits leaves none reached (%d)" % s.reached_count())

extends RefCounted
# Khóa ổ canh nhịp: a timing lock-pick. A bar sweeps back and forth; for each
# pin the player stops it inside the gold mark. This is a game of skill, not of
# guessing, so the marks are public (`marks`); `_targets` is the same numbers
# kept for verify. Marks are at least 2 windows apart.
# The answer is the bar position (0..1) at each stop.

const MIN_POS := 0.15
const MAX_POS := 0.85


static func generate(p: Dictionary, rng) -> Dictionary:
	var n: int = int(p["pins"])
	var w := float(p["window"])
	# Marks are whole thousandths, at least 2 windows apart so no two gold marks
	# overlap: draw n sorted offsets in the room left after the gaps, add the
	# gaps back, then shuffle the order (all with the seeded rng).
	var lo: int = roundi(MIN_POS * 1000.0)
	var span: int = roundi(MAX_POS * 1000.0) - lo
	var gap: int = int(ceil(2.0 * w * 1000.0 - 0.000001))
	var room: int = span - (n - 1) * gap
	if room < 0:
		push_error("CanhNhip: no room for %d marks with window %f" % [n, w])
		return {}
	var offs: Array = []
	for i in n:
		offs.append(rng.randi_range(0, room))
	offs.sort()
	var targets: Array = []
	for i in n:
		targets.append(float(lo + int(offs[i]) + i * gap) / 1000.0)
	for i in range(n - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t = targets[i]
		targets[i] = targets[j]
		targets[j] = t
	return {
		"pins": n,
		"speed": float(p["speed"]),
		"window": w,
		"marks": targets.duplicate(),
		"_targets": targets,
	}


static func verify(puzzle: Dictionary, answer) -> bool:
	if not (answer is Array):
		return false
	var t = puzzle.get("_targets")
	if not (t is Array) or (answer as Array).size() != (t as Array).size() or (t as Array).is_empty():
		return false
	var w := float(puzzle.get("window", 0.0))
	for i in (t as Array).size():
		var a = answer[i]
		if not (a is float or a is int) or not is_finite(float(a)):
			return false
		# written so that NaN fails too
		if not (absf(float(a) - float(t[i])) <= w):
			return false
	return true

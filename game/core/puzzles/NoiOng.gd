extends RefCounted
# Nối ống dẫn nước: a grid of pipe pieces; turn them until water runs from the
# source (west edge, row `src`) to the destination (east edge, row `dst`).
# A piece is {"shape": "I"|"L"|"T"|"X"|"-", "rot": 0..3}. Ports at rot 0 (bits
# N=1 E=2 S=4 W=8): I = N|S, L = N|E, T = N|E|S, X = all, "-" = a stone with none.
# One turn is a quarter turn clockwise. The public `grid` is the scrambled start;
# the answer is, per cell (row-major), how many extra turns (0..3) to give it.
# `_solution` (private) is one answer that works, found by undoing the scramble.
# Water enters the source cell through its west port and must leave the
# destination cell through its east port.
# Generation: a seeded self-avoiding walk from source to destination lays the
# right pieces; every other cell gets a random piece; then everything is turned
# at random. Every loop is capped, with a fixed fallback path.

const N := 1
const E := 2
const S := 4
const W := 8
const BASE := {"I": 5, "L": 3, "T": 7, "X": 15, "-": 0}
const FILLERS := ["I", "I", "L", "L", "T", "-", "X"]
const MIN_SIZE := 2
const MAX_SIZE := 12
const WALK_TRIES := 64
const SCRAMBLE_TRIES := 24


static func _turn(mask: int, times: int) -> int:
	var m := mask
	for i in (times % 4 + 4) % 4:
		m = ((m << 1) | (m >> 3)) & 15
	return m


static func _opposite(bit: int) -> int:
	return ((bit << 2) | (bit >> 2)) & 15


# row/column step of a port bit
static func _step(bit: int) -> Vector2i:
	match bit:
		N:
			return Vector2i(-1, 0)
		E:
			return Vector2i(0, 1)
		S:
			return Vector2i(1, 0)
	return Vector2i(0, -1)


# The port bit of `from` that faces the neighbouring cell `to`.
static func _bit_between(from: Vector2i, to: Vector2i) -> int:
	var d: Vector2i = to - from
	if d.x < 0:
		return N
	if d.x > 0:
		return S
	return E if d.y > 0 else W


# The cells of a self-avoiding path from (src, 0) to (dst, n-1) as (row, col).
static func _walk(n: int, src: int, dst: int, rng) -> Array:
	var bits := [N, E, E, S, W]   # east twice: the walk tends to go across
	var goal := Vector2i(dst, n - 1)
	for attempt in WALK_TRIES:
		var path: Array = [Vector2i(src, 0)]
		var seen := {Vector2i(src, 0): true}
		var cur := Vector2i(src, 0)
		while cur != goal:
			var options: Array = []
			for b in bits:
				var nx: Vector2i = cur + _step(b)
				if nx.x >= 0 and nx.x < n and nx.y >= 0 and nx.y < n and not seen.has(nx):
					options.append(nx)
			if options.is_empty():
				break
			cur = options[rng.randi_range(0, options.size() - 1)]
			seen[cur] = true
			path.append(cur)
		if cur == goal:
			return path
	# fallback: along the west column to the destination row, then east
	var fixed: Array = [Vector2i(src, 0)]
	var r := src
	while r != dst:
		r += 1 if dst > r else -1
		fixed.append(Vector2i(r, 0))
	for c in range(1, n):
		fixed.append(Vector2i(dst, c))
	return fixed


# The water: every cell the source's water reaches, as {cell index (row * n +
# col): steps from the source cell}. `masks` are the ports per cell, row-major.
# Water enters the source cell through its west port; it passes from a cell to a
# neighbour when both have the ports that face each other. Empty when the source
# cell has no west port.
static func wet_depths(masks: Array, n: int, src: int) -> Dictionary:
	var depth := {}
	if not (int(masks[src * n]) & W):
		return depth
	depth[src * n] = 0
	var todo: Array = [Vector2i(src, 0)]
	while not todo.is_empty():
		var cur: Vector2i = todo.pop_front()
		var d: int = depth[cur.x * n + cur.y]
		var m: int = masks[cur.x * n + cur.y]
		for b in [N, E, S, W]:
			if not (m & b):
				continue
			var nx: Vector2i = cur + _step(b)
			if nx.x < 0 or nx.x >= n or nx.y < 0 or nx.y >= n or depth.has(nx.x * n + nx.y):
				continue
			if int(masks[nx.x * n + nx.y]) & _opposite(b):
				depth[nx.x * n + nx.y] = d + 1
				todo.append(nx)
	return depth


# The wet cells (row-major indices, ascending) of a public puzzle
# ({size, src, grid:[{shape, rot}]}) after cell i has been given rots[i] extra
# quarter turns clockwise.
static func wet_cells(puzzle: Dictionary, rots: Array) -> Array:
	var n: int = int(puzzle.get("size", 0))
	var out: Array = wet_depths(_masks(puzzle.grid, rots), n, int(puzzle.src)).keys()
	out.sort()
	return out


# Does the water reach the destination? The destination cell is wet and its east
# port is open. `masks` are the ports per cell, row-major.
static func _flows(masks: Array, n: int, src: int, dst: int) -> bool:
	var idx := dst * n + n - 1
	return wet_depths(masks, n, src).has(idx) and (int(masks[idx]) & E) != 0


# Ports per cell after each cell has been given turns[i] extra quarter turns.
static func _masks(grid: Array, turns: Array) -> Array:
	var out: Array = []
	for i in grid.size():
		out.append(_turn(int(BASE[grid[i].shape]), int(grid[i].rot) + int(turns[i])))
	return out


static func _zeros(count: int) -> Array:
	var out: Array = []
	for i in count:
		out.append(0)
	return out


static func _scrambled(solved: Array, turns: Array) -> Array:
	var out: Array = []
	for i in solved.size():
		out.append({"shape": solved[i].shape, "rot": (int(solved[i].rot) + int(turns[i])) % 4})
	return out


static func generate(p: Dictionary, rng) -> Dictionary:
	var n: int = int(p["size"])
	if n < MIN_SIZE or n > MAX_SIZE:
		push_error("NoiOng: bad size %d" % n)
		return {}
	var src: int = rng.randi_range(0, n - 1)
	var dst: int = rng.randi_range(0, n - 1)
	var path := _walk(n, src, dst, rng)
	# the pieces of the solved grid: fillers everywhere, the path's pieces over them
	var solved: Array = []
	for i in n * n:
		solved.append({"shape": FILLERS[rng.randi_range(0, FILLERS.size() - 1)], "rot": rng.randi_range(0, 3)})
	var on_path: Array = []
	for i in path.size():
		var cell: Vector2i = path[i]
		var into: int = W if i == 0 else _bit_between(cell, path[i - 1])
		var out_of: int = E if i == path.size() - 1 else _bit_between(cell, path[i + 1])
		var need: int = into | out_of
		var shape := "I" if (need == 5 or need == 10) else "L"
		var rot := 0
		for r in 4:
			if _turn(int(BASE[shape]), r) == need:
				rot = r
				break
		solved[cell.x * n + cell.y] = {"shape": shape, "rot": rot}
		on_path.append(cell.x * n + cell.y)
	# scramble: cell i is given turns[i] extra quarter turns, the answer undoes them
	var zeros := _zeros(n * n)
	var turns: Array = []
	var start_ok := false
	for attempt in SCRAMBLE_TRIES:
		turns = []
		for i in n * n:
			turns.append(rng.randi_range(0, 3))
		if not _flows(_masks(_scrambled(solved, turns), zeros), n, src, dst):
			start_ok = true
			break
	if not start_ok:
		# fixed fallback: turn one path pipe once (an I or L changes its ports
		# with any single turn), trying each until the start does not flow
		for idx in on_path:
			turns = _zeros(n * n)
			turns[idx] = 1
			if not _flows(_masks(_scrambled(solved, turns), zeros), n, src, dst):
				break
	var solution: Array = []
	for i in n * n:
		solution.append((4 - int(turns[i])) % 4)
	return {"size": n, "src": src, "dst": dst, "grid": _scrambled(solved, turns), "_solution": solution}


static func verify(puzzle: Dictionary, answer) -> bool:
	if not (answer is Array):
		return false
	var n = puzzle.get("size")
	if not (n is int) or n < MIN_SIZE or n > MAX_SIZE:
		return false
	var src = puzzle.get("src")
	var dst = puzzle.get("dst")
	if not (src is int) or not (dst is int) or src < 0 or src >= n or dst < 0 or dst >= n:
		return false
	var grid = puzzle.get("grid")
	if not (grid is Array) or (grid as Array).size() != n * n or (answer as Array).size() != n * n:
		return false
	var turns: Array = []
	var norm: Array = []
	for i in n * n:
		var cell = grid[i]
		if not (cell is Dictionary) or not (cell as Dictionary).has("shape") or not (cell as Dictionary).has("rot"):
			return false
		var shape = cell.shape
		if not (shape is String) or not BASE.has(shape):
			return false
		var rot = cell.rot
		if not (rot is int or (rot is float and is_finite(rot) and rot == floorf(rot))) or rot < 0 or rot > 3:
			return false
		var a = answer[i]
		if not (a is int or (a is float and is_finite(a) and a == floorf(a))) or a < 0 or a > 3:
			return false
		turns.append(int(a))
		norm.append({"shape": shape, "rot": int(rot)})
	return _flows(_masks(norm, turns), n, src, dst)

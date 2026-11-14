extends "res://tests/TestCase.gd"
# Chuông đá nhớ nhịp and Nối ống dẫn nước (plan 4b, task M2).

const PuzzleRules = preload("res://game/core/PuzzleRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")


func test_registered() -> void:
	check("chuong_da" in PuzzleRules.kinds() and "noi_ong" in PuzzleRules.kinds(), "both kinds listed")


func test_deterministic() -> void:
	for kind in ["chuong_da", "noi_ong"]:
		var a := PuzzleRules.generate(kind, "tot", [7, "c1", 0])
		var b := PuzzleRules.generate(kind, "tot", [7, "c1", 0])
		var c := PuzzleRules.generate(kind, "tot", [7, "c1", 1])
		check(not a.is_empty(), "%s generates" % kind)
		check(a == b, "%s same seed same puzzle" % kind)
		check(a != c, "%s new attempt new puzzle" % kind)
		check(a.kind == kind and a.tier == "tot", "%s kind and tier added" % kind)


func test_chuong_da() -> void:
	for tier in ["thuong", "tot", "hiem"]:
		var par := PuzzleRules.params("chuong_da", tier)
		for i in 100:
			var p := PuzzleRules.generate("chuong_da", tier, [3, "cd", i])
			check(int(p.length) == int(par.length) and p._sequence.size() == int(par.length), "%s length by tier" % tier)
			check(int(p.bells) == int(par.bells), "%s bells by tier" % tier)
			check(p.sequence == p._sequence, "%s public sequence is a copy" % tier)
			var probe: Array = p.sequence
			probe.append(99)
			check(p._sequence.size() == int(par.length), "%s public sequence is not the private array" % tier)
			for k in p._sequence.size():
				var v = p._sequence[k]
				check(v is int and v >= 0 and v < int(p.bells), "%s bell index in range" % tier)
				if k >= 2:
					check(not (v == p._sequence[k - 1] and v == p._sequence[k - 2]), "%s no bell three times in a row" % tier)
	check(int(PuzzleRules.params("chuong_da", "hiem").length) > int(PuzzleRules.params("chuong_da", "tot").length)
		and int(PuzzleRules.params("chuong_da", "tot").length) > int(PuzzleRules.params("chuong_da", "thuong").length), "chuong_da grows with tier")
	check(int(PuzzleRules.params("noi_ong", "hiem").size) > int(PuzzleRules.params("noi_ong", "tot").size)
		and int(PuzzleRules.params("noi_ong", "tot").size) > int(PuzzleRules.params("noi_ong", "thuong").size), "noi_ong grows with tier")


func test_chuong_da_verify() -> void:
	var p := PuzzleRules.generate("chuong_da", "tot", [5, "cd", 0])
	check(PuzzleRules.verify(p, p._sequence.duplicate()), "the sequence repeats")
	var wrong: Array = p._sequence.duplicate()
	wrong[2] = (int(wrong[2]) + 1) % int(p.bells)
	check(not PuzzleRules.verify(p, wrong), "one wrong bell")
	var short: Array = p._sequence.slice(0, 3)
	var long: Array = p._sequence.duplicate()
	long.append(0)
	check(not PuzzleRules.verify(p, short), "too short")
	check(not PuzzleRules.verify(p, long), "too long")
	check(not PuzzleRules.verify(p, []), "empty")
	check(not PuzzleRules.verify(p, null), "null")
	check(not PuzzleRules.verify(p, "012"), "string")
	var text: Array = []
	var nan: Array = []
	var inf: Array = []
	for i in p._sequence.size():
		text.append("x")
		nan.append(NAN)
		inf.append(INF)
	check(not PuzzleRules.verify(p, text), "non-numeric")
	check(not PuzzleRules.verify(p, nan), "NaN")
	check(not PuzzleRules.verify(p, inf), "INF")
	var as_floats: Array = []
	for v in p._sequence:
		as_floats.append(float(v))
	check(PuzzleRules.verify(p, as_floats), "whole floats (from JSON) pass")
	as_floats[0] = float(p._sequence[0]) + 0.5
	check(not PuzzleRules.verify(p, as_floats), "fractional bell")
	check(not PuzzleRules.verify({"kind": "chuong_da"}, [0, 1]), "puzzle without a sequence")
	check(not PuzzleRules.verify({"kind": "chuong_da", "_sequence": []}, []), "empty puzzle sequence")


# --- noi_ong ---

func _solved_start(p: Dictionary) -> bool:
	var zero: Array = []
	for i in int(p.size) * int(p.size):
		zero.append(0)
	return PuzzleRules.verify(p, zero)


func test_noi_ong_public_shape() -> void:
	for tier in ["thuong", "tot", "hiem"]:
		var n: int = int(PuzzleRules.params("noi_ong", tier).size)
		var p := PuzzleRules.generate("noi_ong", tier, [2, "no", 0])
		check(int(p.size) == n and p.grid.size() == n * n, "%s grid n*n" % tier)
		check(int(p.src) >= 0 and int(p.src) < n and int(p.dst) >= 0 and int(p.dst) < n, "%s src/dst rows in range" % tier)
		check(p._solution.size() == n * n, "%s private solution size" % tier)
		for cell in p.grid:
			check(str(cell.shape) in ["I", "L", "T", "X", "-"] and int(cell.rot) >= 0 and int(cell.rot) <= 3, "%s cell is a piece" % tier)
		for key in p.keys():
			check(not (str(key).begins_with("_") and key != "_solution"), "only _solution is private")
		check(not p.grid.has("_solution"), "grid holds no solution")


func test_noi_ong_solves() -> void:
	var unsolved_start := 0
	for i in 30:
		for tier in ["thuong", "tot", "hiem"]:
			var p := PuzzleRules.generate("noi_ong", tier, [11, "no", i])
			check(PuzzleRules.verify(p, p._solution.duplicate()), "%s seed %d: the stored solution flows" % [tier, i])
			if tier == "tot" and not _solved_start(p):
				unsolved_start += 1
			check(not _solved_start(p), "%s seed %d: start is not already solved" % [tier, i])
	check(unsolved_start >= 28, "at least 28 of 30 start unsolved (got %d)" % unsolved_start)


func test_noi_ong_verify_edges() -> void:
	var p := PuzzleRules.generate("noi_ong", "tot", [4, "no", 0])
	var n2: int = int(p.size) * int(p.size)
	var sol: Array = p._solution.duplicate()
	var short: Array = sol.slice(0, n2 - 1)
	var long: Array = sol.duplicate()
	long.append(0)
	check(PuzzleRules.verify(p, sol), "baseline")
	check(not PuzzleRules.verify(p, short), "too short")
	check(not PuzzleRules.verify(p, long), "too long")
	check(not PuzzleRules.verify(p, []), "empty")
	check(not PuzzleRules.verify(p, null), "null")
	check(not PuzzleRules.verify(p, "abc"), "string")
	var bad: Array = sol.duplicate()
	bad[0] = NAN
	check(not PuzzleRules.verify(p, bad), "NaN")
	bad[0] = INF
	check(not PuzzleRules.verify(p, bad), "INF")
	bad[0] = "x"
	check(not PuzzleRules.verify(p, bad), "text")
	bad[0] = 0.5
	check(not PuzzleRules.verify(p, bad), "fractional")
	bad[0] = 4
	check(not PuzzleRules.verify(p, bad), "4 is out of 0..3")
	bad[0] = -1
	check(not PuzzleRules.verify(p, bad), "negative")
	var as_floats: Array = []
	for v in sol:
		as_floats.append(float(v))
	check(PuzzleRules.verify(p, as_floats), "whole floats (from JSON) pass")
	# a broken puzzle never errors
	check(not PuzzleRules.verify({"kind": "noi_ong"}, []), "no grid")
	check(not PuzzleRules.verify({"kind": "noi_ong", "size": 3, "src": 0, "dst": 0, "grid": [1, 2, 3]}, [0, 0, 0]), "bad grid")
	check(not PuzzleRules.verify({"kind": "noi_ong", "size": 2, "src": 5, "dst": 0, "grid": [{"shape": "I", "rot": 0}, {"shape": "I", "rot": 0}, {"shape": "I", "rot": 0}, {"shape": "I", "rot": 0}]}, [0, 0, 0, 0]), "src out of range")
	check(not PuzzleRules.verify({"kind": "noi_ong", "size": 2, "src": 0, "dst": 0, "grid": [{"shape": "Q", "rot": 0}, {"shape": "I", "rot": 0}, {"shape": "I", "rot": 0}, {"shape": "I", "rot": 0}]}, [0, 0, 0, 0]), "unknown shape")


func test_noi_ong_flow_rules() -> void:
	# a hand-made 2x2: water enters (0,0) from the west and must leave (0,1) east
	var I := {"shape": "I", "rot": 1}   # E-W
	var stone := {"shape": "-", "rot": 0}
	var p := {"kind": "noi_ong", "size": 2, "src": 0, "dst": 0, "grid": [I, I, stone, stone]}
	check(PuzzleRules.verify(p, [0, 0, 0, 0]), "straight run flows")
	check(not PuzzleRules.verify(p, [1, 0, 0, 0]), "a turned first pipe stops it")
	check(PuzzleRules.verify(p, [2, 2, 3, 1]), "two quarter turns keep an I horizontal; stones ignore turns")
	check(not PuzzleRules.verify(p, [0, 1, 0, 0]), "a turned last pipe stops it")
	# an L has two neighbouring ports, so it can never join west to east
	var L := {"shape": "L", "rot": 0}
	var q := {"kind": "noi_ong", "size": 2, "src": 0, "dst": 0, "grid": [I, L, stone, stone]}
	for r in 4:
		check(not PuzzleRules.verify(q, [0, r, 0, 0]), "L at the end never flows (rot %d)" % r)
	# a T turned once (E-S-W) joins west to east
	var t := {"kind": "noi_ong", "size": 2, "src": 0, "dst": 0, "grid": [I, {"shape": "T", "rot": 0}, stone, stone]}
	check(not PuzzleRules.verify(t, [0, 0, 0, 0]), "T N-E-S has no west port")
	check(PuzzleRules.verify(t, [0, 1, 0, 0]), "T turned once flows")
	# a bend through the second row: (0,0) I west-east is not needed, L turns south
	var bend := {"kind": "noi_ong", "size": 2, "src": 0, "dst": 1, "grid": [
		{"shape": "L", "rot": 0}, {"shape": "-", "rot": 0},
		{"shape": "L", "rot": 0}, {"shape": "I", "rot": 0}]}
	# (0,0) needs W+S = L rot 2 (S-W); (1,0) needs N+E = L rot 0; (1,1) needs W+E = I rot 1
	check(PuzzleRules.verify(bend, [2, 0, 0, 1]), "a path down and across flows")
	check(not PuzzleRules.verify(bend, [0, 0, 0, 1]), "a wrong first bend stops it")

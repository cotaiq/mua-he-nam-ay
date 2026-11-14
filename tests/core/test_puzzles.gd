extends "res://tests/TestCase.gd"

const PuzzleRules = preload("res://game/core/PuzzleRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")


func test_deterministic() -> void:
	for kind in ["khoa_so", "canh_nhip"]:
		var a := PuzzleRules.generate(kind, "tot", [7, "c1", 0])
		var b := PuzzleRules.generate(kind, "tot", [7, "c1", 0])
		var c := PuzzleRules.generate(kind, "tot", [7, "c1", 1])
		check(a == b, "%s same seed same puzzle" % kind)
		check(a != c, "%s new attempt new puzzle" % kind)


func test_khoa_so() -> void:
	var p := PuzzleRules.generate("khoa_so", "tot", [1, "c2", 0])
	check(int(p.digits) == 4 and p._solution.size() == 4, "4 digits at tot")
	var truth := 0
	# controller ruling: the full clue records are private (_clues); the public
	# clues carry only the wording
	for c in p._clues:
		if c["true"]:
			truth += 1
	check(truth == 4 and p.clues.size() == 5 and p._clues.size() == 5, "4 true clues + 1 false")
	for c in p.clues:
		check(c.keys() == ["text"], "a public clue has only its text")
	check(PuzzleRules.verify(p, p._solution.duplicate()), "solution opens")
	var wrong: Array = p._solution.duplicate()
	wrong[0] = (int(wrong[0]) + 1) % 10
	check(not PuzzleRules.verify(p, wrong), "wrong code")
	check(not PuzzleRules.verify(p, "1234"), "wrong type does not crash")


func test_canh_nhip() -> void:
	var p := PuzzleRules.generate("canh_nhip", "thuong", [3, "c1", 0])
	check(int(p.pins) == 3 and p._targets.size() == 3, "3 pins")
	var near: Array = []
	var far: Array = []
	for t in p._targets:
		near.append(float(t) + float(p.window) * 0.5)
		far.append(float(t) + float(p.window) * 2.0)
	check(PuzzleRules.verify(p, near), "within window")
	check(not PuzzleRules.verify(p, far), "outside window")
	check(not PuzzleRules.verify(p, [0.5]), "too few answers")


func test_harder_tiers() -> void:
	check(int(PuzzleRules.params("khoa_so", "hiem").digits) > int(PuzzleRules.params("khoa_so", "thuong").digits), "hiem longer")
	check(float(PuzzleRules.params("canh_nhip", "hiem").window) < float(PuzzleRules.params("canh_nhip", "thuong").window), "hiem tighter")
	check(not PuzzleRules.verify({"kind": "khong_co"}, []), "unknown kind")
	var d_t := int(PuzzleRules.params("khoa_so", "thuong").digits)
	var d_g := int(PuzzleRules.params("khoa_so", "tot").digits)
	var d_h := int(PuzzleRules.params("khoa_so", "hiem").digits)
	check(d_t < d_g and d_g < d_h, "khoa_so digits grow thuong < tot < hiem")
	var w_t := float(PuzzleRules.params("canh_nhip", "thuong").window)
	var w_g := float(PuzzleRules.params("canh_nhip", "tot").window)
	var w_h := float(PuzzleRules.params("canh_nhip", "hiem").window)
	check(w_t > w_g and w_g > w_h, "canh_nhip window shrinks thuong > tot > hiem")
	var s_t := float(PuzzleRules.params("canh_nhip", "thuong").speed)
	var s_g := float(PuzzleRules.params("canh_nhip", "tot").speed)
	var s_h := float(PuzzleRules.params("canh_nhip", "hiem").speed)
	check(s_t < s_g and s_g < s_h, "canh_nhip speed grows thuong < tot < hiem")


func test_khoa_so_clue_data() -> void:
	for tier in ["thuong", "tot", "hiem"]:
		var p := PuzzleRules.generate("khoa_so", tier, [5, "cx", 2])
		var seen_orders := {}
		var props := ["bat", "drip", "notch", "pebble"]
		check(p.clues.size() == p._clues.size(), "%s public and private clues line up" % tier)
		for i in p._clues.size():
			var c: Dictionary = p._clues[i]
			check(str(c.text) != "" and c.has("prop") and str(c.prop) in props, "%s clue has text and prop" % tier)
			check(c.text == p.clues[i].text, "%s same order in both lists" % tier)
			check(int(c.count) >= 1 and int(c.count) <= 9, "%s clue count is 1..9" % tier)
			if c["true"]:
				var o := int(c.order)
				check(not seen_orders.has(o) and o >= 0 and o < int(p.digits), "%s true clue order unique" % tier)
				seen_orders[o] = true
				check(int(c.count) == int(p._solution[o]), "%s true clue matches digit" % tier)
			else:
				check(int(c.order) >= int(p.digits), "%s decoy order is past the code" % tier)
		check(seen_orders.size() == int(p.digits), "%s every digit has a true clue" % tier)
		check(p.clues.size() == int(p.digits) + int(PuzzleRules.params("khoa_so", tier).false_clues), "%s clue count" % tier)
		var texts := {}
		for c in p.clues:
			texts[c.text] = true
		check(texts.size() == p.clues.size(), "%s no two clues share a wording" % tier)
	for i in 100:
		var p := PuzzleRules.generate("khoa_so", "hiem", [11, "cz", i])
		for d in p._solution:
			check(int(d) >= 1 and int(d) <= 9, "no zero digit")


func test_khoa_so_verify_edges() -> void:
	var p := PuzzleRules.generate("khoa_so", "thuong", [2, "c1", 0])
	var sol: Array = p._solution.duplicate()
	var short: Array = sol.slice(0, 2)
	var long: Array = sol.duplicate()
	long.append(1)
	check(not PuzzleRules.verify(p, short), "too few digits")
	check(not PuzzleRules.verify(p, long), "too many digits")
	check(not PuzzleRules.verify(p, ["a", "b", "c"]), "non-numeric")
	check(not PuzzleRules.verify(p, [NAN, NAN, NAN]), "NaN")
	check(not PuzzleRules.verify(p, [INF, INF, INF]), "INF")
	check(not PuzzleRules.verify(p, [float(sol[0]) + 0.5, sol[1], sol[2]]), "fractional digit")
	var as_floats: Array = []
	for d in sol:
		as_floats.append(float(d))
	check(PuzzleRules.verify(p, as_floats), "whole floats (from JSON) open it")
	check(not PuzzleRules.verify(p, null), "null answer")


func test_canh_nhip_targets_in_range() -> void:
	for tier in ["thuong", "tot", "hiem"]:
		for i in 200:
			var p := PuzzleRules.generate("canh_nhip", tier, [9, "cy", i])
			check(p.marks == p._targets, "%s marks are the public targets" % tier)
			var w := float(p.window)
			for a in p._targets.size():
				var t: float = p._targets[a]
				check(t >= 0.15 - 0.000001 and t <= 0.85 + 0.000001, "%s target in range" % tier)
				for b in range(a + 1, p._targets.size()):
					check(absf(t - float(p._targets[b])) >= 2.0 * w - 0.000001, "%s marks 2 windows apart" % tier)


func test_canh_nhip_verify_edges() -> void:
	var p := PuzzleRules.generate("canh_nhip", "tot", [4, "c1", 0])
	var nan_answer: Array = []
	var inf_answer: Array = []
	var text_answer: Array = []
	for i in int(p.pins):
		nan_answer.append(NAN)
		inf_answer.append(INF)
		text_answer.append("x")
	check(not PuzzleRules.verify(p, nan_answer), "NaN never opens the lock")
	check(not PuzzleRules.verify(p, inf_answer), "INF never opens the lock")
	check(not PuzzleRules.verify(p, text_answer), "non-numeric answers")
	check(not PuzzleRules.verify(p, null), "null answer")
	var exact: Array = p._targets.duplicate()
	check(PuzzleRules.verify(p, exact), "exact stops open it")
	exact[1] = NAN
	check(not PuzzleRules.verify(p, exact), "one NaN among good stops")


func test_params_and_registry() -> void:
	check(PuzzleRules.params("khoa_so", "khong_co_tier") == PuzzleRules.params("khoa_so", "thuong"), "missing tier falls back to lowest")
	check(PuzzleRules.params("khong_co", "thuong").is_empty(), "unknown kind has no params")
	check("khoa_so" in PuzzleRules.kinds() and "canh_nhip" in PuzzleRules.kinds(), "kinds listed")
	var p := PuzzleRules.generate("khoa_so", "hiem", [1])
	check(p.kind == "khoa_so" and p.tier == "hiem", "kind and tier added")
	check(p.has("_solution"), "private keys kept by generate")
	check(PuzzleRules.generate("khong_co", "thuong", [1]).is_empty(), "unknown kind generates nothing")
	check(not PuzzleRules.verify(PuzzleRules.generate("canh_nhip", "tot", [1]), "abc"), "canh_nhip wrong type")
	# the resolved tier is what the puzzle reports
	check(PuzzleRules.generate("khoa_so", "khong_co_tier", [1]).tier == "thuong", "unknown tier resolves to thuong")
	check(PuzzleRules.resolved_tier("khoa_so", "tot") == "tot" and PuzzleRules.resolved_tier("khong_co", "tot") == "", "resolved_tier")


func test_generate_refuses_a_table_without_its_keys() -> void:
	DataStore._cache["puzzles"] = {"kinds": {"khoa_so": {"name": "x", "tiers": {"thuong": {"digits": 3}}}}}
	var p := PuzzleRules.generate("khoa_so", "thuong", [1])
	DataStore.clear_cache()
	check(p.is_empty(), "missing false_clues: no puzzle")

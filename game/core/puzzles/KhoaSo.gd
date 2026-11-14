extends RefCounted
# Khóa số xoay: a combination lock. Every digit of the code is the count of some
# object in the cave room; a clue says which object and where. Clues are data:
# CaveChests places `count` props of kind `prop`, `order` says which digit.
# False clues describe other counts in the room that open nothing.
# The public `clues` hold only {"text"}; `_clues` (private) has the full records.
# Digits are 1..9, so every true clue places at least one prop.

# Clue wordings, two per prop: the count of that prop in the room is the digit.
const PROPS := ["bat", "drip", "notch", "pebble"]
const TEMPLATES := [
	{"prop": "bat", "text": "Số con dơi trên vách phía đông"},
	{"prop": "bat", "text": "Số con dơi treo dưới trần gần cửa hang"},
	{"prop": "drip", "text": "Số giọt nước rơi giữa hai tiếng chuông"},
	{"prop": "drip", "text": "Số giọt nước nhỏ xuống vũng bên trái"},
	{"prop": "notch", "text": "Số vết khắc trên cột đá giữa phòng"},
	{"prop": "notch", "text": "Số vạch khắc cạnh chiếc hòm"},
	{"prop": "pebble", "text": "Số viên sỏi xếp thành hàng dưới chân vách"},
	{"prop": "pebble", "text": "Số viên sỏi trắng nằm cạnh lối vào"},
]


static func generate(p: Dictionary, rng) -> Dictionary:
	var n: int = int(p["digits"])
	var solution: Array = []
	for i in n:
		# 1..9: a digit 0 would place no prop, which reads like a missing clue
		solution.append(rng.randi_range(1, 9))
	# templates in a seeded shuffle: each digit gets its own, and while there are
	# enough of them no two clues share a wording
	var order: Array = []
	for i in TEMPLATES.size():
		order.append(i)
	for i in range(order.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t = order[i]
		order[i] = order[j]
		order[j] = t
	var clues: Array = []
	for i in n:
		var tpl: Dictionary = TEMPLATES[order[i % order.size()]]
		clues.append({"text": tpl.text, "true": true, "prop": tpl.prop, "count": solution[i], "order": i})
	for k in int(p["false_clues"]):
		var tpl: Dictionary = TEMPLATES[order[(n + k) % order.size()]]
		var digit: int = rng.randi_range(1, 9)
		# a decoy: it reads like the others but its order is past the code, so no digit uses it
		clues.append({"text": tpl.text, "true": false, "prop": tpl.prop, "count": digit, "order": n + k})
	# clues are shown in a seeded shuffled order, so the false one is not always last
	for i in range(clues.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var t = clues[i]
		clues[i] = clues[j]
		clues[j] = t
	# the UI gets only the wordings; the full records (true / prop / count / order)
	# stay in _clues, same order, for CaveChests to place the props
	var shown: Array = []
	for c in clues:
		shown.append({"text": c.text})
	return {"digits": n, "clues": shown, "_clues": clues, "_solution": solution}


static func verify(puzzle: Dictionary, answer) -> bool:
	if not (answer is Array):
		return false
	var sol = puzzle.get("_solution")
	if not (sol is Array) or (answer as Array).size() != (sol as Array).size():
		return false
	for i in (sol as Array).size():
		var a = answer[i]
		if not (a is int or (a is float and is_finite(a) and a == floorf(a))):
			return false
		if int(a) != int(sol[i]):
			return false
	return true

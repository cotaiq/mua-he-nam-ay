extends RefCounted
# Chuông đá nhớ nhịp: a memory game. The bells ring in a sequence and the player
# rings them back. It is not a secret, the UI has to play it, so `sequence` is
# public; `_sequence` is the copy verify uses. No bell rings three times in a row.
# The answer is the array of bell indices, 0..bells-1.

const MAX_BELLS := 12
const MAX_LENGTH := 32


static func generate(p: Dictionary, rng) -> Dictionary:
	var b: int = int(p["bells"])
	var n: int = int(p["length"])
	if b < 2 or b > MAX_BELLS or n < 1 or n > MAX_LENGTH:
		push_error("ChuongDa: bad bells %d / length %d" % [b, n])
		return {}
	var seq: Array = []
	for i in n:
		var v: int = rng.randi_range(0, b - 1)
		# a third equal bell in a row is drawn again from the other bells
		if i >= 2 and v == seq[i - 1] and v == seq[i - 2]:
			var other: int = rng.randi_range(0, b - 2)
			v = other if other < v else other + 1
		seq.append(v)
	return {"bells": b, "length": n, "sequence": seq.duplicate(), "_sequence": seq}


static func verify(puzzle: Dictionary, answer) -> bool:
	if not (answer is Array):
		return false
	var seq = puzzle.get("_sequence")
	if not (seq is Array) or (seq as Array).is_empty() or (answer as Array).size() != (seq as Array).size():
		return false
	for i in (seq as Array).size():
		var a = answer[i]
		if not (a is int or (a is float and is_finite(a) and a == floorf(a))):
			return false
		if int(a) != int(seq[i]):
			return false
	return true

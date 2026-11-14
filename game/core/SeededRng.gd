extends RefCounted
# game/core/SeededRng.gd: deterministic randomness (spec §2). The same parts
# give the same numbers on every machine and on a future server. Never use
# hash() for this: it is not guaranteed stable across engine versions.
# Parts should be Strings and ints (floats print differently per locale).


static func fnv1a(s: String) -> int:
	var h := 2166136261
	for b in s.to_utf8_buffer():
		h = ((h ^ b) * 16777619) & 0xFFFFFFFF
	return h


static func seed_of(parts: Array) -> int:
	var keys := PackedStringArray()
	for p in parts:
		# a whole float (an int that went through JSON) prints as the int
		if p is float and p == floorf(p):
			keys.append(str(int(p)))
		else:
			keys.append(str(p))
	return fnv1a("|".join(keys))


static func rng(parts: Array) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_of(parts)
	return r


# Index picked with probability weight / total; -1 when nothing has weight.
static func pick_weighted(r: RandomNumberGenerator, weights: Array) -> int:
	var total := 0.0
	for w in weights:
		total += maxf(float(w), 0.0)
	if total <= 0.0:
		return -1
	var x := r.randf() * total
	for i in weights.size():
		x -= maxf(float(weights[i]), 0.0)
		if x < 0.0:
			return i
	return weights.size() - 1

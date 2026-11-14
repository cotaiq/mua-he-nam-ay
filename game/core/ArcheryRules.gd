extends RefCounted
# game/core/ArcheryRules.gd — pure rules of the archery range (Bãi tập cung):
# ring scores, medals (thresholds in assets/data/archery.json) and the wind
# drift of the "gio" challenge. No scene access; the reward handler is
# game/core/actions/ArcheryActions.gd.

const DataStore = preload("res://game/core/DataStore.gd")

const CHALLENGES := ["tinh", "lac", "bong", "gio"]
const RINGS := [10, 8, 6, 4, 2]
const WIND_K := 0.35 # m/s of drift per m/s of wind


static func table() -> Dictionary:
	return DataStore.table("archery")


static func challenge(id: String) -> Dictionary:
	return table().get("challenges", {}).get(id, {})


# Five equal rings across the face: 10 in the gold down to 2 at the rim.
static func ring_score(dist: float, radius: float) -> int:
	if radius <= 0.0 or dist > radius:
		return 0
	return RINGS[mini(int(dist / radius * 5.0), 4)]


static func max_score(id: String) -> int:
	return int(challenge(id).get("max", 0))


static func medal(id: String, score: int) -> String:
	var th: Array = challenge(id).get("medals", [])
	if th.size() < 3:
		return ""
	if score >= int(th[2]):
		return "vang"
	if score >= int(th[1]):
		return "bac"
	if score >= int(th[0]):
		return "dong"
	return ""


# How far a crosswind has pushed an arrow after t seconds of flight.
static func wind_push(wind: Vector3, t: float) -> Vector3:
	return wind * WIND_K * t

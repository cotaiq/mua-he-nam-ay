extends RefCounted
# Pure fishing rules (spec B1): species table, spot detection, bite/weight
# rolls and the reel fight simulation. No scene nodes; deterministic given a
# passed-in RandomNumberGenerator.

const GameClock = preload("res://game/life/GameClock.gd")

const FALLS_BASE := Vector2(43.0, -212.0)
const FALLS_RADIUS := 12.0

const MORNING_START := 300.0 # 5:00
const MORNING_END := 540.0 # 9:00
const EVENING_START := 960.0 # 16:00
const EVENING_END := 1140.0 # 19:00

const HOOK_WINDOW := 0.6

# id -> {name, spots: Array[String], time: String, weight_min, weight_max, rarity, price}
# time: "all" | "day" | "night" | "morning_evening"
const SPECIES := {
	"ca_ro": {"name": "Cá rô", "spots": ["pond", "canal"], "time": "all", "weight_min": 0.1, "weight_max": 0.3, "rarity": 1.0, "price": 8},
	"ca_diec": {"name": "Cá diếc", "spots": ["pond", "canal"], "time": "day", "weight_min": 0.2, "weight_max": 0.5, "rarity": 1.0, "price": 10},
	"ca_tre": {"name": "Cá trê", "spots": ["pond"], "time": "night", "weight_min": 0.4, "weight_max": 1.2, "rarity": 1.0, "price": 18},
	"ca_chep": {"name": "Cá chép", "spots": ["pond", "falls"], "time": "morning_evening", "weight_min": 0.8, "weight_max": 2.5, "rarity": 1.0, "price": 30},
	"ca_loc": {"name": "Cá lóc", "spots": ["canal", "falls"], "time": "all", "weight_min": 1.0, "weight_max": 3.0, "rarity": 0.08, "price": 40},
	# W1.11 (R1-ALBUM-DIARY-SPEC §1.10): three canal-only species so the album's
	# Cá tab has 8. Never at pond/falls, so test_fishing_rules' spot sets hold.
	"ca_bong": {"name": "Cá bống", "spots": ["canal"], "time": "night", "weight_min": 0.1, "weight_max": 0.4, "rarity": 1.0, "price": 12},
	"ca_thia": {"name": "Cá thia", "spots": ["canal"], "time": "day", "weight_min": 0.1, "weight_max": 0.4, "rarity": 1.0, "price": 14},
	"ca_linh": {"name": "Cá linh", "spots": ["canal"], "time": "morning_evening", "weight_min": 0.2, "weight_max": 0.4, "rarity": 0.1, "price": 16},
}


static func _is_night(minute: float) -> bool:
	return minute >= GameClock.NIGHT_START or minute < GameClock.NIGHT_END


static func _is_morning_or_evening(minute: float) -> bool:
	return (minute >= MORNING_START and minute < MORNING_END) or (minute >= EVENING_START and minute < EVENING_END)


static func _time_matches(time_key: String, minute: float) -> bool:
	match time_key:
		"all":
			return true
		"day":
			return not _is_night(minute)
		"night":
			return _is_night(minute)
		"morning_evening":
			return _is_morning_or_evening(minute)
	return false


# pos: Vector2(world_x, world_z). game_like: any object exposing `scene_data`
# (a Dictionary with a "collision" array of {kind, x, z, r} or {kind, x, z, rx, rz}).
static func spot_type(pos: Vector2, game_like) -> String:
	if pos.distance_to(FALLS_BASE) <= FALLS_RADIUS:
		return "falls"
	var collision: Array = game_like.scene_data.get("collision", [])
	for data in collision:
		var kind := str(data.get("kind", ""))
		if kind != "water" and kind != "canal":
			continue
		var cx := float(data.get("x", 0.0))
		var cz := float(data.get("z", 0.0))
		var inside: bool
		if data.has("r"):
			inside = pos.distance_to(Vector2(cx, cz)) <= float(data.get("r", 1.0))
		else:
			var rx := float(data.get("rx", 1.0))
			var rz := float(data.get("rz", 1.0))
			inside = absf(pos.x - cx) <= rx and absf(pos.y - cz) <= rz
		if inside:
			return "pond" if kind == "water" else "canal"
	return ""


static func pick_species(spot: String, minute: float, rng: RandomNumberGenerator) -> String:
	var eligible: Array[String] = []
	var total_weight := 0.0
	for id in SPECIES:
		var def: Dictionary = SPECIES[id]
		var spots: Array = def.spots
		if not spots.has(spot):
			continue
		if not _time_matches(str(def.time), minute):
			continue
		eligible.append(id)
		total_weight += float(def.rarity)
	if eligible.is_empty():
		return ""
	var roll := rng.randf() * total_weight
	var acc := 0.0
	for id in eligible:
		acc += float(SPECIES[id].rarity)
		if roll <= acc:
			return id
	return eligible[eligible.size() - 1]


static func roll_weight(id: String, rng: RandomNumberGenerator) -> float:
	if not SPECIES.has(id):
		return 0.0
	var def: Dictionary = SPECIES[id]
	return rng.randf_range(float(def.weight_min), float(def.weight_max))


static func bite_delay(rng: RandomNumberGenerator) -> float:
	return rng.randf_range(3.0, 12.0)


static func xp_for(id: String) -> int:
	if not SPECIES.has(id):
		return 12
	var price := float(SPECIES[id].price)
	var frac := clampf((price - 8.0) / (40.0 - 8.0), 0.0, 1.0)
	return int(round(lerpf(12.0, 40.0, frac)))


# Tension bar (0-100) and reel distance fight simulation. `weight` is the
# rolled fish weight in kg (0-3ish); heavier fish start with more distance
# to reel in.
class FightSim:
	var tension: float = 50.0
	var distance: float
	var snapped: bool = false
	var landed: bool = false

	var _rng: RandomNumberGenerator
	var _time: float = 0.0
	var _out_of_band_time: float = 0.0

	func _init(weight: float, rng: RandomNumberGenerator) -> void:
		_rng = rng
		var frac := clampf(weight / 3.0, 0.0, 1.0)
		distance = lerpf(10.0, 18.0, frac)

	func step(delta: float, reeling: bool) -> void:
		if snapped or landed or delta <= 0.0:
			return
		_time += delta
		if reeling:
			tension += 40.0 * delta
			distance -= 2.2 * delta
		else:
			tension -= 30.0 * delta
		# The fish pulls periodically: a smooth sine tug plus random bursts.
		var pull := sin(_time * 3.0) * 6.0 * delta + _rng.randf_range(-8.0, 8.0) * delta
		tension += pull
		tension = clampf(tension, 0.0, 100.0)
		distance = maxf(distance, 0.0)
		if tension < 15.0 or tension > 90.0:
			_out_of_band_time += delta
		else:
			_out_of_band_time = 0.0
		if _out_of_band_time > 1.2:
			snapped = true
		elif distance <= 0.0:
			landed = true

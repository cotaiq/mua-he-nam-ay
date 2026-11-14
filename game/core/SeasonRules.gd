extends RefCounted
# game/core/SeasonRules.gd: which season and which day of it a real day is
# (spec §3), and that day's calendar: the market days, the full moon, the
# one storm day (seeded per season), the festival week and the weather.
# The same for every player on the same real day.

const SeededRng = preload("res://game/core/SeededRng.gd")
const PATH := "res://assets/data/seasons.json"
const WEATHERS := ["nang", "mua", "nom"]


static func load_config(path := PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var p = JSON.parse_string(FileAccess.get_file_as_string(path))
	return p if p is Dictionary else {}


static func _ints(a) -> Array[int]:
	var out: Array[int] = []
	if a is Array:
		for v in a:
			out.append(int(v))
	return out


static func info(cfg: Dictionary, real_day: int) -> Dictionary:
	var length := maxi(1, int(cfg.get("length_days", 35)))
	var rot: Array = cfg.get("rotation", [])
	var since := maxi(0, real_day - int(cfg.get("epoch_day", 0)))
	var index := since / length
	var day := since % length + 1
	var entry: Dictionary = rot[index % rot.size()] if not rot.is_empty() else {"id": "mua_he", "name": "Mùa hè năm ấy"}
	var storm := storm_day(cfg, index)
	return {
		"index": index,
		"cycle": index / maxi(rot.size(), 1),
		"id": str(entry.get("id", "")),
		"name": str(entry.get("name", "")),
		"day": day,
		"length": length,
		"festival": day >= int(cfg.get("festival_from_day", 29)),
		"market": day in _ints(cfg.get("market_days", [])),
		"full_moon": day == int(cfg.get("full_moon_day", 15)),
		"storm": day == storm,
		"weather": weather(cfg, index, day, storm),
	}


# The season's storm day: seeded, inside storm_window, never on a market day
# or the full moon.
static func storm_day(cfg: Dictionary, index: int) -> int:
	var win := _ints(cfg.get("storm_window", [6, 26]))
	var lo := win[0] if win.size() > 0 else 6
	var hi := win[1] if win.size() > 1 else 26
	var busy := _ints(cfg.get("market_days", []))
	busy.append(int(cfg.get("full_moon_day", 15)))
	var r := SeededRng.rng(["storm", index])
	var d := r.randi_range(lo, hi)
	for i in hi - lo + 1:
		if not (d in busy):
			return d
		d = lo + (d - lo + 1) % (hi - lo + 1)
	return d


static func weather(cfg: Dictionary, index: int, day: int, storm: int) -> String:
	if day == storm:
		return "bao"
	var w: Dictionary = cfg.get("weather_weights", {"nang": 6, "mua": 3, "nom": 1})
	var weights: Array = []
	for k in WEATHERS:
		weights.append(float(w.get(k, 0)))
	var pick := SeededRng.pick_weighted(SeededRng.rng(["weather", index, day]), weights)
	return WEATHERS[maxi(pick, 0)]

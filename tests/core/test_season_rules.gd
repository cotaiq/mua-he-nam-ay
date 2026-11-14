extends "res://tests/TestCase.gd"

const SeasonRules = preload("res://game/core/SeasonRules.gd")
const Clock = preload("res://game/life/GameClock.gd")

const CFG := {
	"epoch_day": 100, "length_days": 35, "festival_from_day": 29,
	"market_days": [5, 10, 15, 20, 25], "full_moon_day": 15, "storm_window": [6, 26],
	"weather_weights": {"nang": 6, "mua": 3, "nom": 1},
	"rotation": [{"id": "a", "name": "A"}, {"id": "b", "name": "B"}, {"id": "c", "name": "C"}],
}


func test_first_day_and_rotation() -> void:
	var i := SeasonRules.info(CFG, 100)
	check(i.index == 0 and i.day == 1 and i.id == "a", "epoch is season 0 day 1")
	var last := SeasonRules.info(CFG, 134)
	check(last.day == 35 and last.festival, "day 35 is in the festival week")
	check(not SeasonRules.info(CFG, 127).festival and SeasonRules.info(CFG, 128).festival, "festival from day 29")
	var next := SeasonRules.info(CFG, 135)
	check(next.index == 1 and next.day == 1 and next.id == "b", "next season")
	var wrap := SeasonRules.info(CFG, 100 + 35 * 3)
	check(wrap.id == "a" and wrap.cycle == 1, "rotation wraps, cycle counts")


func test_before_epoch_is_first_day() -> void:
	var i := SeasonRules.info(CFG, 40)
	check(i.index == 0 and i.day == 1, "clamped to the start")


func test_markets_and_full_moon() -> void:
	check(SeasonRules.info(CFG, 104).market, "day 5 market")
	check(not SeasonRules.info(CFG, 105).market, "day 6 no market")
	check(SeasonRules.info(CFG, 114).full_moon, "day 15 full moon")


func test_one_storm_per_season() -> void:
	for s in 3:
		var storms := 0
		var storm_day := -1
		for d in 35:
			var i := SeasonRules.info(CFG, 100 + s * 35 + d)
			if i.storm:
				storms += 1
				storm_day = i.day
				check(i.weather == "bao", "storm weather")
			else:
				check(i.weather in ["nang", "mua", "nom"], "weather known (%s)" % i.weather)
		check(storms == 1, "exactly one storm (season %d)" % s)
		check(storm_day >= 6 and storm_day <= 26, "inside the window")
		check(not (storm_day in [5, 10, 15, 20, 25]), "not on a market or full moon")


func test_deterministic() -> void:
	check(SeasonRules.info(CFG, 150) == SeasonRules.info(CFG, 150), "same day, same info")


func test_real_config_and_clock() -> void:
	var cfg := SeasonRules.load_config()
	check(int(cfg.get("length_days", 0)) == 35, "seasons.json loads")
	var c = Clock.new()
	c.override_unix = Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 9, "day": 29, "hour": 10, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	var i: Dictionary = c.season_info()
	check(i.id == "mua_he" and i.day == 1, "2026-09-29 is Mùa hè day 1 (got %s day %s)" % [i.id, i.day])

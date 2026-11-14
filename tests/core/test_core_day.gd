extends "res://tests/TestCase.gd"
# F5: the gameplay day starts at 6:00 local (spec section 3).

const Clock = preload("res://game/life/GameClock.gd")


# unix seconds for a local date/time on the machine zone
func _at(y: int, mo: int, d: int, h: int, mi: int) -> float:
	var utc := Time.get_unix_time_from_datetime_dict({"year": y, "month": mo, "day": d, "hour": h, "minute": mi, "second": 0})
	return float(utc) - Time.get_time_zone_from_system().bias * 60.0


func test_day_starts_at_six() -> void:
	var c := Clock.new()
	c.override_unix = _at(2026, 9, 29, 5, 59)
	check(c.core_day_index() == 270, "05:59 is still the previous day (%d)" % c.core_day_index())
	c.override_unix = _at(2026, 9, 29, 6, 0)
	check(c.core_day_index() == 271, "06:00 starts the day (%d)" % c.core_day_index())
	c.override_unix = _at(2026, 9, 29, 23, 59)
	check(c.core_day_index() == 271, "23:59 same day")
	c.override_unix = _at(2026, 9, 30, 5, 59)
	check(c.core_day_index() == 271, "next 05:59 same day")
	check(c.real_day_index() == 272, "real_day_index unchanged (midnight)")


func test_season_uses_core_day() -> void:
	var c := Clock.new()
	c.override_unix = _at(2026, 10, 5, 5, 59)
	var a: Dictionary = c.season_info()
	c.override_unix = _at(2026, 10, 5, 6, 0)
	var b: Dictionary = c.season_info()
	var n := int(c.season_cfg.get("length_days", 35))
	check(int(b.day) == int(a.day) % n + 1, "season day advances at 06:00 (%d -> %d)" % [int(a.day), int(b.day)])

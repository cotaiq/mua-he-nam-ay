extends "res://tests/TestCase.gd"

const Clock = preload("res://game/life/GameClock.gd")

# 2026-09-25 local 08:15:30 → unix for that local time
func _at(h: int, m: int, s: int = 0) -> float:
	return Time.get_unix_time_from_datetime_dict({"year": 2026, "month": 9, "day": 25, "hour": h, "minute": m, "second": s}) - Time.get_time_zone_from_system().bias * 60.0

func test_system_minute_follows_wall_clock() -> void:
	var c = Clock.new()
	c.override_unix = _at(8, 15, 30)
	near(c.minute(), 8 * 60 + 15.5, "08:15:30", 0.02)
	c.override_unix = _at(21, 23)
	check(c.is_night(), "21:23 is night")
	c.override_unix = _at(12, 0)
	check(not c.is_night(), "noon is day")
	c.override_unix = _at(5, 0)
	check(c.is_night(), "05:00 is night")

func test_free_mode_advances() -> void:
	var c = Clock.new()
	c.set_mode("free")
	c.free_minute = 600.0
	c.tick(10.0)
	near(c.minute(), 605.5, "0.55 min/s")

func test_preview_lasts_until_next_hour() -> void:
	var c = Clock.new()
	c.override_unix = _at(10, 20)
	c.preview_night(true)
	check(c.is_night(), "preview night at 10:20")
	c.override_unix = _at(10, 59)
	check(c.is_night(), "still previewing")
	c.override_unix = _at(11, 0, 5)
	c.tick(0.016)
	check(not c.is_night(), "preview ends at the hour")

func test_day_index_changes_at_midnight() -> void:
	var c = Clock.new()
	c.override_unix = _at(23, 59)
	var a: int = c.day_index()
	c.override_unix = _at(23, 59) + 120.0
	check(c.day_index() == a + 1, "next day")

func test_free_day_advances() -> void:
	var c = Clock.new()
	c.set_mode("free")
	c.free_minute = 1439.0
	var day_before: int = c.day_index()
	c.tick(10.0)
	check(c.day_index() == day_before + 1, "free mode day advances on wrap")

func test_round_trip() -> void:
	var c = Clock.new()
	c.set_mode("free")
	c.free_minute = 900.0
	var d = Clock.new()
	d.from_dict(c.to_dict())
	check(d.mode == "free" and is_equal_approx(d.free_minute, 900.0), "round trip")

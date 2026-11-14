extends RefCounted
# In-game time. "system" follows the computer's local clock; "free" is the
# old accelerated clock. A day/night preview (N key) lasts until the next
# hour boundary of the underlying clock.

const NIGHT_START := 1110.0
const NIGHT_END := 330.0
const FREE_RATE := 0.55
const EPOCH := 1767225600.0 # 2026-01-01 00:00 UTC
const SeasonRules = preload("res://game/core/SeasonRules.gd")

var mode := "system"
var free_minute := 435.0
var override_unix := -1.0
var preview := -1
var preview_hour := -1
var free_day := 0
var season_cfg: Dictionary = {} # assets/data/seasons.json, loaded on first use


func unix() -> float:
	return override_unix if override_unix >= 0.0 else Time.get_unix_time_from_system()


func _local_seconds() -> float:
	return unix() + Time.get_time_zone_from_system().bias * 60.0


func _raw_minute() -> float:
	if mode == "free":
		return free_minute
	return fmod(_local_seconds(), 86400.0) / 60.0


func minute() -> float:
	return _raw_minute()


func is_night() -> bool:
	if preview >= 0:
		return preview == 1
	var m := _raw_minute()
	return m >= NIGHT_START or m < NIGHT_END


func day_index() -> int:
	if mode == "free":
		return free_day
	return real_day_index()


# Days since 2026-01-01 local, from the real (system/injected) clock — always
# by the system formula, regardless of `mode`. Anything that must not be
# gameable by switching to free mode (e.g. Mẹ's once-a-day pocket money)
# gates on this instead of day_index().
func real_day_index() -> int:
	return int(floor((_local_seconds() - EPOCH) / 86400.0))


# The gameplay day (daily caps, seasons, the new-day event) starts at 6:00
# local, not at midnight (spec section 3). real_day_index stays midnight-based.
const DAY_START_HOUR := 6


func core_day_index() -> int:
	return int(floor((_local_seconds() - DAY_START_HOUR * 3600.0 - EPOCH) / 86400.0))


func tick(delta: float) -> void:
	if mode == "free":
		var old_free_minute := free_minute
		free_minute = fmod(free_minute + delta * FREE_RATE, 1440.0)
		if free_minute < old_free_minute:
			free_day += 1
	if preview >= 0 and int(_raw_minute() / 60.0) != preview_hour:
		preview = -1


func set_mode(m: String) -> void:
	mode = "free" if m == "free" else "system"
	preview = -1


func preview_night(on: bool) -> void:
	preview = 1 if on else 0
	preview_hour = int(_raw_minute() / 60.0)


func to_dict() -> Dictionary:
	return {"mode": mode, "free_minute": free_minute, "free_day": free_day}


func from_dict(d: Dictionary) -> void:
	set_mode(str(d.get("mode", "system")))
	free_minute = float(d.get("free_minute", 435.0))
	free_day = int(d.get("free_day", 0))


# The season and its calendar for today's real date (spec §3): always the
# gameplay day (6:00 start), whatever the clock mode, so switching modes gains nothing.
func season_info() -> Dictionary:
	if season_cfg.is_empty():
		season_cfg = SeasonRules.load_config()
	return SeasonRules.info(season_cfg, core_day_index())

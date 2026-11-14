extends RefCounted
# game/core/DailyRules.gd: daily caps on repeatable income (spec §4: 3 board
# jobs, 1 pocket money, 5 bounties a day). Works on CoreState.data["daily"]
# ({day, counters}); the day is the core day (it rolls at 6:00 game time,
# GameClock.core_day_index), not the real date. LocalService rolls the day before
# every handler; handlers only read used/remaining and return an "add" event
# (Events.add("daily/counters/<key>", n)). try_consume is for non-service callers.


static func roll(daily: Dictionary, today: int) -> bool:
	if int(daily.get("day", -1)) == today:
		return false
	daily["day"] = today
	daily["counters"] = {}
	return true


static func used(daily: Dictionary, key: String) -> int:
	var c = daily.get("counters", {})
	return int(c.get(key, 0)) if c is Dictionary else 0


static func remaining(daily: Dictionary, today: int, key: String, cap: int) -> int:
	roll(daily, today)
	return maxi(0, cap - used(daily, key))


static func try_consume(daily: Dictionary, today: int, key: String, cap: int, n := 1) -> bool:
	if n <= 0:
		return false
	roll(daily, today)
	var u := used(daily, key)
	if u + n > cap:
		return false
	if not (daily.get("counters") is Dictionary):
		daily["counters"] = {}
	daily["counters"][key] = u + n
	return true

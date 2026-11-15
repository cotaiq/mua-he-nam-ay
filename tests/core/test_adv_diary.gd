extends "res://tests/TestCase.gd"
# QA adversarial (W1.14): the diary under hostile input — the 6:00 rollover
# boundary on the real clock (5:59 vs 6:01), keep-30 over 40 days with
# duplicate / noisy days, junk in a corrupted save's buffer and history, and
# diary_note with empty / huge / strange args.

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const DiaryActions = preload("res://game/core/actions/DiaryActions.gd")
const DiaryRules = preload("res://game/core/DiaryRules.gd")
const Clock = preload("res://game/life/GameClock.gd")


func _svc(day := 812):
	var s = LocalService.new().setup(CoreState.new(), null)
	s.today = func() -> int: return day
	DiaryActions.register(s)
	return s


func _note(s, key: String, args):
	return s.request_now("diary_note", {"key": key, "args": args})


func _buffer(s) -> Dictionary:
	var v = s.state.get_at("profile/diary_day", null)
	return v if v is Dictionary else {}


func _history(s) -> Array:
	var v = s.state.get_at("profile/diary", [])
	return v if v is Array else []


# The rollover follows the core day, and the core day turns at 6:00 local
# (GameClock.DAY_START_HOUR). 5:59:59 still belongs to yesterday, 6:00:01 to
# the new day, and only then does diary_write close yesterday's buffer.
func test_rollover_boundary_is_6_oclock_on_the_real_clock() -> void:
	var bias: float = Time.get_time_zone_from_system().bias
	var clock := Clock.new()
	var day := 320
	# local 05:59:59 = the last second of core day `day - 1`
	clock.override_unix = Clock.EPOCH + day * 86400.0 + 21599.0 - bias * 60.0
	check(clock.core_day_index() == day - 1, "5:59:59 still belongs to yesterday (%d)" % clock.core_day_index())
	# local 06:00:01 = the first seconds of core day `day`
	clock.override_unix = Clock.EPOCH + day * 86400.0 + 21601.0 - bias * 60.0
	check(clock.core_day_index() == day, "6:00:01 is the new day (%d)" % clock.core_day_index())
	# the diary service wired to that real clock
	var s = LocalService.new().setup(CoreState.new(), null)
	s.today = func() -> int: return clock.core_day_index()
	DiaryActions.register(s)
	clock.override_unix = Clock.EPOCH + day * 86400.0 + 21599.0 - bias * 60.0
	_note(s, "caught_fish", {"n": 1, "fish": "ca_loc", "kg": 1.2})
	var before: Dictionary = s.request_now("diary_write")
	check(before.ok and not bool(before.get("added", true)), "at 5:59 yesterday is still open, nothing is written")
	clock.override_unix = Clock.EPOCH + day * 86400.0 + 21601.0 - bias * 60.0
	var after: Dictionary = s.request_now("diary_write")
	check(bool(after.get("added", false)), "at 6:01 the rollover closes yesterday's line")
	var lines := _history(s)
	check(lines.size() == 1 and int(lines[0].day) == day - 1, "the line carries yesterday's day (%s)" % str(lines))


func test_keep_30_over_40_days_with_duplicate_writes() -> void:
	var s = _svc(800)
	var noisy_added := true
	for d in 40:
		var day := 800 + d
		s.today = func() -> int: return day
		_note(s, "caught_fish", {"n": 1, "fish": "ca_ro", "kg": 0.3})
		if d == 20: # a noisy day: two more notes and a duplicate same-day write
			_note(s, "caught_fish", {"n": 1, "fish": "ca_chep", "kg": 2.0})
			_note(s, "harvested", {"n": 2, "crop": "cai"})
			var noisy: Dictionary = s.request_now("diary_write")
			noisy_added = not bool(noisy.get("added", true))
		var next_day := day + 1
		s.today = func() -> int: return next_day
		s.request_now("diary_write")
	check(noisy_added, "the duplicate write on day 820 added nothing")
	var lines := _history(s)
	check(lines.size() == 30, "exactly 30 lines kept after 40 days (%d)" % lines.size())
	check(int(lines[0].day) == 810, "the oldest ten were pushed out (first kept day %d)" % int(lines[0].day))
	check(int(lines[-1].day) == 839, "the newest stays (%d)" % int(lines[-1].day))
	var per_day := {}
	for l in lines:
		per_day[int(l.day)] = int(per_day.get(int(l.day), 0)) + 1
	check(per_day.size() == 30, "no day appears twice (%d distinct days)" % per_day.size())
	for l in lines:
		if int(l.day) == 820:
			check(int(l.args.n) == 2 and absf(float(l.args.kg) - 2.0) < 0.01 and str(l.args.fish) == "ca_chep", "the noisy day merged into one line (%s)" % str(l.args))


# A corrupted save can leave anything in the day buffer. Its day and key
# are valid, so the rollover must still close the line (with safe args if
# it has to) — DiaryRules.line_of reads args with .duplicate() and errors
# out on a non-Dictionary, silently dropping the day (probe with args of
# every wrong type).
func test_write_survives_a_junk_buffer_from_a_corrupt_save() -> void:
	for junk in ["junk", [1, 2], 5, true]:
		var s = _svc(812)
		s.state.set_at("profile/diary_day", {"day": 810, "key": "caught_fish", "args": junk})
		var r: Dictionary = s.request_now("diary_write")
		check(r.ok, "a junk buffer (%s) never crashes the request (%s)" % [str(junk), str(r.get("error", ""))])
		check(bool(r.get("added", false)), "junk args must not lose a valid day's line (args=%s, added=%s)" % [str(junk), str(r.get("added", ""))])
	# a non-string key is simply not a line: graceful, nothing written
	var s2 = _svc(812)
	s2.state.set_at("profile/diary_day", {"day": 810, "key": 5, "args": {"n": 1}})
	var rk: Dictionary = s2.request_now("diary_write")
	check(rk.ok and not bool(rk.get("added", true)), "a buffer with a non-string key adds nothing")
	# the game heals: today's note replaces the junk buffer, the next morning closes
	var s3 = _svc(812)
	s3.state.set_at("profile/diary_day", {"day": 810, "key": "caught_fish", "args": "junk"})
	check(_note(s3, "fainted", {"enemy": "x"}).ok, "today's note still works over a junk buffer")
	s3.today = func() -> int: return 813
	var w: Dictionary = s3.request_now("diary_write")
	check(bool(w.get("added", false)), "the healed buffer closes the next morning")
	check(_history(s3).size() == 1, "the day is not lost")


# A corrupted save can leave the history itself as junk. The rollover must
# not error and must leave a clean array behind.
func test_write_survives_a_junk_history_from_a_corrupt_save() -> void:
	for junk in ["junk history", {"a": 1}, 5]:
		var s = _svc(812)
		s.state.set_at("profile/diary", junk)
		s.state.set_at("profile/diary_day", {"day": 811, "key": "fainted", "args": {"enemy": "Chó dữ"}})
		var r: Dictionary = s.request_now("diary_write")
		check(r.ok, "junk history (%s) does not break the rollover (%s)" % [str(junk), str(r.get("error", ""))])
		var lines = s.state.get_at("profile/diary", null)
		check(lines is Array and (lines as Array).size() == 1, "the history is rewritten clean (%s)" % str(typeof(lines)))


func test_note_takes_empty_huge_and_strange_args() -> void:
	var s = _svc(812)
	check(_note(s, "opened_chest", {"loot": ""}).ok, "an empty text arg buffers fine")
	var long := "x".repeat(10000)
	check(_note(s, "opened_chest", {"loot": long}).ok, "a 10k text arg does not blow up")
	check(str(_buffer(s).get("args", {}).get("loot", "")).length() == 10000, "it is stored as-is")
	check(_note(s, "opened_chest", {"loot": "\n\t<script>x</script>\u2028🎣"}).ok, "strange characters are fine")
	var text: String = DiaryRules.render(_buffer(s))
	check(text.length() > 0, "the strange line still renders (%s)" % text.substr(0, 40))
	check(_note(s, "caught_fish", {"n": -3, "fish": "ca_loc", "kg": 1e18}).ok, "negative / huge numbers do not crash")


# A buffer from the future (a rolled-back clock, a tampered save) never
# closes, and today's note still wins the day back.
func test_future_buffer_waits_and_a_note_heals_it() -> void:
	var s = _svc(812)
	s.state.set_at("profile/diary_day", {"day": 900, "key": "caught_fish", "args": {"n": 1, "fish": "ca_loc", "kg": 1.0}})
	var w: Dictionary = s.request_now("diary_write")
	check(w.ok and not bool(w.get("added", true)), "a buffer from the future never closes")
	check(_note(s, "fainted", {"enemy": "Ong chúa"}).ok, "today's note still works")
	check(int(_buffer(s).get("day", -1)) == 812, "the note replaced the future buffer with today's")

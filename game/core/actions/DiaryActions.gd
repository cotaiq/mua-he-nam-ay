extends RefCounted
# game/core/actions/DiaryActions.gd (W1.14): the diary's two handlers
# (D-ALB-3). diary_note {key, args} writes the DAY BUFFER profile/diary_day —
# a new day or a higher priority replaces it, the same key merges, anything
# else loses silently (AC-08.1); it never touches the history. diary_write {}
# is the 6:00 rollover: yesterday's buffer becomes one line of profile/diary
# (at most 30, the oldest cut — AC-08.3) and the buffer is emptied. This is
# the only file that names those paths.

const Events = preload("res://game/core/Events.gd")
const DiaryRules = preload("res://game/core/DiaryRules.gd")


static func register(service) -> void:
	service.register("diary_note", _note)
	service.register("diary_write", _write)


# The day buffer, read defensively: {} = today has nothing yet (missing, an
# empty dict left by the last rollover, or junk).
static func _buffer(svc) -> Dictionary:
	var v = svc.state.get_at("profile/diary_day", null)
	return v if v is Dictionary else {}


static func _note(svc, p: Dictionary) -> Dictionary:
	var key := str(p.get("key", ""))
	if not DiaryRules.has(key):
		return {"ok": false, "error": "bad_key"}
	var args = p.get("args", {})
	if not (args is Dictionary):
		return {"ok": false, "error": "bad_args"}
	var today: int = svc.day()
	var merged := DiaryRules.merge(today, key, args, _buffer(svc))
	if merged.is_empty():
		return {"ok": true, "stored": false, "key": key} # the earlier arrival keeps the day
	return {"ok": true, "stored": true, "key": key,
		"events": [Events.put("profile/diary_day", merged)]}


# The 6:00 rollover (WorldPulse._on_new_day): the buffer of a PAST day becomes
# a history line; today's buffer waits, an empty day adds nothing (AC-08.2).
# Calling it twice the same morning adds nothing the second time.
static func _write(svc, _p: Dictionary) -> Dictionary:
	var buf := _buffer(svc)
	if int(buf.get("day", -1)) >= svc.day():
		return {"ok": true, "added": false, "day": svc.day()}
	var line := DiaryRules.line_of(buf)
	if line.is_empty():
		return {"ok": true, "added": false, "day": svc.day()}
	var history = svc.state.get_at("profile/diary", [])
	var kept := DiaryRules.appended(history, line)
	return {"ok": true, "added": true, "day": int(line.day),
		"events": [Events.put("profile/diary", kept), Events.put("profile/diary_day", {})]}

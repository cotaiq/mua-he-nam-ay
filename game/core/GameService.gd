extends RefCounted
# game/core/GameService.gd: the one door every valuable change goes through
# (spec §2). LocalService runs the rules on this machine; a NetService will
# send the same requests to a server (a headless Godot running the same
# Rules). Callers always write
#     var r: Dictionary = await service.request("open_chest", {"id": "c1"})
# and get {ok: bool, events: Array, error: String}; UI shows a waiting state
# until it returns and handles ok == false.

signal events_emitted(events: Array)

var state # game/core/CoreState.gd
var inventory # game/life/Inventory.gd, or null
var on_xp: Callable # (amount: int, reason: String) -> void
var today: Callable # () -> int: the core day (rolls at 6:00, GameClock.core_day_index), not the real date
var level: Callable = func() -> int: return 1 # the player's level (PlayerStats), set by SceneRebuilder
var now: Callable = func() -> int: return int(Time.get_unix_time_from_system()) # unix seconds; tests fake it (chest locks)


func request_now(_action: String, _params := {}) -> Dictionary:
	return result(false, [], "not_supported")


func request(action: String, params := {}) -> Dictionary:
	return request_now(action, params)


func can_afford(_kind: String, _id: String, _n: int) -> bool:
	return false


func day() -> int:
	return int(today.call()) if today.is_valid() else 0


static func result(ok: bool, events: Array = [], error := "") -> Dictionary:
	return {"ok": ok, "events": events, "error": error}

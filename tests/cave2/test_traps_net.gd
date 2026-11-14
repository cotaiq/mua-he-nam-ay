extends "res://tests/TestCase.gd"
# The net trap's lock lifecycle (Traps.gd) against a fake game: Space frees
# the player, a lock held by someone else is never taken or cleared, and a
# Traps freed while netted lets the player go.

const Traps = preload("res://game/cave2/Traps.gd")


class FakeStats:
	var dead := false
	var stamina := 100.0
	var since_stamina := 99.0


class FakePlayer:
	var global_position := Vector3.ZERO


class FakeCave:
	func ceil_at(_x: float, _z: float) -> float:
		return NAN


class FakeGame:
	var movement_locked := false
	var player := FakePlayer.new()
	var stats := FakeStats.new()
	var combat = null
	var fx = null
	var audio = null
	var camera = null
	var cave = null
	var cam_shake := 0.0

	func _toast(_m: String, _p := false) -> void:
		pass


func _rig(locked_by_other := false) -> Dictionary:
	var g := FakeGame.new()
	g.movement_locked = locked_by_other
	var t = Traps.new()
	t.setup(g, FakeCave.new(), [{"id": "luoi", "kind": "net", "trigger": [0.0, 0.0, 0.0], "r": 1.3}])
	return {"g": g, "t": t}


func _drop(rig: Dictionary) -> void:
	if is_instance_valid(rig.t):
		rig.t.free()


func _net_down(t) -> void:
	t.update(0.1) # steps on the plate
	t.update(0.2)
	t.update(0.2) # 0.3 s after: the net has landed


func _press_space(t, n: int) -> void:
	for i in n:
		var ev := InputEventAction.new()
		ev.action = "move_jump"
		ev.pressed = true
		t._unhandled_input(ev)


func test_escape_by_presses_releases_the_lock() -> void:
	var r := _rig()
	var t = r.t
	var g = r.g
	_net_down(t)
	check(g.movement_locked, "the net holds the player")
	check(t.recs[0].state == "held", "held (%s)" % t.recs[0].state)
	check(g.stats.stamina < 100.0 and g.stats.since_stamina == 0.0, "the net costs stamina and pauses its regen")
	_press_space(t, 7)
	t.update(0.1)
	check(g.movement_locked, "7 presses are not enough")
	_press_space(t, 1)
	t.update(0.1)
	check(not g.movement_locked, "the 8th press frees the player")
	check(t.recs[0].state == "off", "the net flies off (%s)" % t.recs[0].state)
	t.update(0.7)
	check(t.recs[0].state == "idle" and t._net.is_empty(), "the trap is over and the net gone")
	_drop(r)


func test_lock_held_by_someone_else_is_left_alone() -> void:
	var r := _rig(true)
	var t = r.t
	var g = r.g
	_net_down(t)
	check(g.movement_locked, "their lock is still on")
	check(not t._net_locked, "the net did not take it")
	check(g.stats.stamina == 100.0, "no cost for a net that cannot hold")
	t.update(0.1)
	check(t.recs[0].state == "off", "the net lets go at once (%s)" % t.recs[0].state)
	check(g.movement_locked, "and does not clear the other system's lock")
	t.update(0.7)
	check(t.recs[0].state == "idle" and t._net.is_empty(), "the trap ends")
	_drop(r)


func test_lock_cleared_by_another_system_ends_the_net() -> void:
	var r := _rig()
	var t = r.t
	var g = r.g
	_net_down(t)
	check(g.movement_locked, "held")
	g.movement_locked = false # a cutscene, a faint... let the player go
	t.update(0.1)
	t.update(0.1)
	check(t.recs[0].state == "off" or t.recs[0].state == "idle", "the net is not stuck (%s)" % t.recs[0].state)
	check(not g.movement_locked, "still free")
	_drop(r)


func test_freeing_while_netted_releases_the_lock() -> void:
	var r := _rig()
	var t = r.t
	var g = r.g
	_net_down(t)
	check(g.movement_locked, "held")
	t.free() # scene reload, cave torn down
	check(not g.movement_locked, "the player is not left locked")

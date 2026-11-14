extends "res://tests/TestCase.gd"
# RaceRules (wave 4 Task 2): gates only count in order, the countdown and
# timer, lap counting, records only on improvement, medal thresholds,
# rewards, time format, race position and the NPC rubber band.

const RaceRules = preload("res://game/life/activities/RaceRules.gd")


# Three gates on a straight course up +z, 20 m apart, 3 m half-width.
func _line() -> Array:
	return [
		RaceRules.gate(Vector2(0.0, 20.0), Vector2(0.0, 1.0), 3.0),
		RaceRules.gate(Vector2(0.0, 40.0), Vector2(0.0, 1.0), 3.0),
		RaceRules.gate(Vector2(0.0, 60.0), Vector2(0.0, 1.0), 3.0),
	]


func _running(course: String, n: int, laps := 1) -> Dictionary:
	var run := RaceRules.new_run(course, n, laps)
	RaceRules.tick(run, RaceRules.COUNTDOWN + 0.01)
	return run


# Rides a straight line a -> b in 0.5 m steps, returning the events.
func _ride(run: Dictionary, gates: Array, a: Vector2, b: Vector2) -> Array:
	var out: Array = []
	var steps := int(ceil(a.distance_to(b) / 0.5))
	var prev := a
	for i in range(1, steps + 1):
		var q := a.lerp(b, float(i) / float(steps))
		var e := RaceRules.advance(run, gates, prev, q)
		if e != "":
			out.append(e)
		prev = q
	return out


func test_gate_crossing() -> void:
	var g := RaceRules.gate(Vector2(0.0, 10.0), Vector2(0.0, 1.0), 3.0)
	check(RaceRules.cross(g, Vector2(0.0, 9.0), Vector2(0.5, 11.0)) == RaceRules.Cross.PASS, "straight through the middle passes")
	check(RaceRules.cross(g, Vector2(2.9, 9.8), Vector2(2.9, 10.2)) == RaceRules.Cross.PASS, "just inside the pole passes")
	check(RaceRules.cross(g, Vector2(5.0, 9.8), Vector2(5.0, 10.2)) == RaceRules.Cross.MISS, "beside the gate is a miss")
	check(RaceRules.cross(g, Vector2(40.0, 9.8), Vector2(40.0, 10.2)) == RaceRules.Cross.NONE, "far beside it is nothing")
	check(RaceRules.cross(g, Vector2(0.0, 11.0), Vector2(0.0, 9.0)) == RaceRules.Cross.NONE, "backwards through it does not count")
	check(RaceRules.cross(g, Vector2(0.0, 8.0), Vector2(0.0, 9.5)) == RaceRules.Cross.NONE, "short of it does not count")
	var goal := RaceRules.gate(Vector2(5.0, 5.0), Vector2(1.0, 0.0), 0.0, 3.0)
	check(RaceRules.cross(goal, Vector2(0.0, 0.0), Vector2(4.0, 4.0)) == RaceRules.Cross.PASS, "reaching a goal's radius counts")
	check(RaceRules.cross(goal, Vector2(0.0, 0.0), Vector2(1.0, 1.0)) == RaceRules.Cross.NONE, "outside the radius does not")


func test_gates_count_only_in_order() -> void:
	var gates := _line()
	var run := _running("do_deo", gates.size())
	# around gate 0 (beside it), then through gate 1: neither counts
	var ev := _ride(run, gates, Vector2(0.0, 0.0), Vector2(8.0, 15.0))
	ev.append_array(_ride(run, gates, Vector2(8.0, 15.0), Vector2(8.0, 30.0)))
	check("miss" in ev, "riding beside gate 1 is a miss (%s)" % [ev])
	ev = _ride(run, gates, Vector2(8.0, 30.0), Vector2(0.0, 45.0))
	check("miss" in ev, "through gate 2 before gate 1 is a miss too (%s)" % [ev])
	check(int(run.passed) == 0 and RaceRules.next_gate(run) == 0, "no gate counted out of order (passed %d)" % int(run.passed))
	# go back and take gate 1, then the rest in order
	ev = _ride(run, gates, Vector2(0.0, 45.0), Vector2(0.0, 10.0)) # riding back is harmless
	check(ev.is_empty(), "riding back through gates backwards does nothing (%s)" % [ev])
	ev = _ride(run, gates, Vector2(0.0, 10.0), Vector2(0.0, 70.0))
	check(ev == ["gate", "gate", "finish"], "then all three in order, the last one finishes (%s)" % [ev])
	check(run.state == "done" and int(run.misses) == 2, "the run is done with 2 misses (%s, %d)" % [run.state, int(run.misses)])
	check(RaceRules.advance(run, gates, Vector2(0.0, 19.0), Vector2(0.0, 21.0)) == "", "nothing counts after the finish")


func test_countdown_and_timer() -> void:
	var run := RaceRules.new_run("vong_lang", 4, 2)
	check(run.state == "countdown" and RaceRules.countdown_text(run) == "3", "the run starts on the countdown at 3")
	var events: Array = []
	for i in 185: # 3.08 s at 60 Hz
		var e := RaceRules.tick(run, 1.0 / 60.0)
		if e != "":
			events.append(e)
	check(events == ["2", "1", "go"], "the countdown shows 2, 1 then starts (%s)" % [events])
	check(run.state == "running", "running after the countdown")
	near(float(run.time), 185.0 / 60.0 - 3.0, "the timer starts at the go, carrying the tick", 0.001)
	check(RaceRules.advance(RaceRules.new_run("x", 3), _line(), Vector2(0.0, 19.0), Vector2(0.0, 21.0)) == "", "no gate counts during the countdown")
	var t0 := float(run.time)
	for i in 600:
		RaceRules.tick(run, 0.05)
	near(float(run.time), t0 + 30.0, "the timer runs in real seconds", 0.001)
	RaceRules.cancel(run)
	RaceRules.tick(run, 1.0)
	check(run.state == "cancelled" and not RaceRules.active(run), "a cancelled run is no longer active")
	near(float(run.time), t0 + 30.0, "and its timer stops", 0.001)


func test_lap_counting() -> void:
	# a square loop of 4 gates, 2 laps; gate 3 is the start/finish line
	var gates := [
		RaceRules.gate(Vector2(10.0, 0.0), Vector2(1.0, 0.0), 3.0),
		RaceRules.gate(Vector2(20.0, 10.0), Vector2(0.0, 1.0), 3.0),
		RaceRules.gate(Vector2(10.0, 20.0), Vector2(-1.0, 0.0), 3.0),
		RaceRules.gate(Vector2(0.0, 10.0), Vector2(0.0, -1.0), 3.0),
	]
	var run := _running("vong_lang", gates.size(), 2)
	var corners := [Vector2(0.0, 0.0), Vector2(20.0, 0.0), Vector2(20.0, 20.0), Vector2(0.0, 20.0)]
	var events: Array = []
	check(RaceRules.lap(run) == 1, "lap 1 at the start")
	for lap_i in 2:
		for k in 4:
			events.append_array(_ride(run, gates, corners[k], corners[(k + 1) % 4]))
		if lap_i == 0:
			check(RaceRules.lap(run) == 2 and RaceRules.gate_in_lap(run) == 0, "lap 2 after one loop (lap %d, gate %d)" % [RaceRules.lap(run), RaceRules.gate_in_lap(run)])
	check(events == ["gate", "gate", "gate", "lap", "gate", "gate", "gate", "finish"], "gates, a lap, gates and the finish (%s)" % [events])
	check(RaceRules.lap(run) == 2 and RaceRules.gate_in_lap(run) == 4, "finished on lap 2 with 4/4 gates")


func test_record_only_on_improvement() -> void:
	var records := {}
	check(RaceRules.best(records, "do_deo") < 0.0, "no record at first")
	var r1 := RaceRules.record(records, "do_deo", 70.0, 2)
	check(r1.first and r1.record and not r1.improved, "the first finish sets the record but is not an improvement bonus")
	near(RaceRules.best(records, "do_deo"), 70.0, "best is the first time")
	var r2 := RaceRules.record(records, "do_deo", 75.0, 1)
	check(not r2.first and not r2.record and not r2.improved, "a slower run keeps the old record")
	near(RaceRules.best(records, "do_deo"), 70.0, "best unchanged by a slower run")
	var r3 := RaceRules.record(records, "do_deo", 70.0, 2)
	check(not r3.record, "an equal time is not a new record")
	var r4 := RaceRules.record(records, "do_deo", 64.5, 2)
	check(r4.record and r4.improved, "a faster run is a new record")
	near(RaceRules.best(records, "do_deo"), 64.5, "best improves")
	check(int(records.do_deo.runs) == 4 and int(records.do_deo.medal) == 2, "runs are counted and the best medal is kept")
	check(RaceRules.best(records, "leo_dinh") < 0.0, "other courses are untouched")


func test_medal_thresholds() -> void:
	var thr := [60.0, 75.0, 90.0]
	check(RaceRules.medal(59.9, thr) == 3, "under the gold time is Vàng")
	check(RaceRules.medal(60.0, thr) == 3, "exactly the gold time is Vàng")
	check(RaceRules.medal(60.1, thr) == 2, "just over gold is Bạc")
	check(RaceRules.medal(75.0, thr) == 2, "the silver time is Bạc")
	check(RaceRules.medal(89.0, thr) == 1, "under bronze is Đồng")
	check(RaceRules.medal(90.5, thr) == 0, "too slow is no medal")
	check(RaceRules.medal_name(3) == "Vàng" and RaceRules.medal_name(2) == "Bạc" and RaceRules.medal_name(1) == "Đồng", "medal names")
	for id in RaceRules.COURSES:
		var m: Array = RaceRules.COURSES[id].medals
		check(m.size() == 3 and m[0] < m[1] and m[1] < m[2], "%s thresholds rise gold < silver < bronze" % id)


func test_rewards() -> void:
	var first := RaceRules.rewards("do_deo", true, false, 0)
	check(first.coins == 30 and first.xp == 50 and first.item.is_empty(), "the first finish pays 30 xu + 50 KN")
	var rec := RaceRules.rewards("do_deo", false, true, 2)
	check(rec.coins == 20 and rec.xp == 0 and rec.item.is_empty(), "a new record pays 20 xu")
	var gold := RaceRules.rewards("leo_dinh", false, false, 3)
	check(gold.coins == 0 and gold.item.size() == 2, "gold gives the course item")
	var none := RaceRules.rewards("vong_lang", false, false, 1)
	check(none.coins == 0 and none.xp == 0 and none.item.is_empty(), "a plain repeat pays nothing")


func test_time_format() -> void:
	check(RaceRules.fmt(0.0) == "00:00.0", "zero (%s)" % RaceRules.fmt(0.0))
	check(RaceRules.fmt(65.47) == "01:05.4", "65.47 s (%s)" % RaceRules.fmt(65.47))
	check(RaceRules.fmt(9.99) == "00:09.9", "tenths are cut, not rounded up (%s)" % RaceRules.fmt(9.99))
	check(RaceRules.fmt(-1.0) == "--:--.-", "no record")


func test_place_and_rubber_band() -> void:
	check(RaceRules.place(100.0, [80.0, 90.0]) == 1, "ahead of both is first")
	check(RaceRules.place(85.0, [80.0, 90.0]) == 2, "between is second")
	check(RaceRules.place(10.0, [80.0, 90.0]) == 3, "behind both is third")
	check(RaceRules.loop_progress(1, 20.0, 150.0) > RaceRules.loop_progress(0, 140.0, 150.0), "a lap ahead beats far along the lap before")
	near(RaceRules.rubber(0.0), 1.0, "level with the player: no change")
	near(RaceRules.rubber(-100.0), 1.08, "far behind: +8 %")
	near(RaceRules.rubber(100.0), 0.92, "far ahead: -8 %")
	check(RaceRules.rubber(-10.0) > 1.0 and RaceRules.rubber(-10.0) < 1.08, "a little behind: a little faster")

extends "res://tests/TestCase.gd"
# Task 7: WorldStreamer ring selection/hysteresis and prefetch ordering,
# against the real baked world in assets/world/.

const WorldTerrain = preload("res://game/world/WorldTerrain.gd")
const WorldStreamer = preload("res://game/world/WorldStreamer.gd")


func _make_streamer() -> Dictionary:
	var t = WorldTerrain.new()
	if not t.load_meta():
		return {}
	var s = WorldStreamer.new()
	s.setup(null, t, null)
	return {"terrain": t, "streamer": s}


# Runs update() once and drains all pending jobs/attach stages synchronously
# (polling WorkerThreadPool + calling update() again) so the test doesn't
# depend on real frame timing.
func _settle(s, pos: Vector3, vel: Vector3, max_iters := 400) -> void:
	s._last_eval = -100000
	s.update(pos, vel)
	var i := 0
	while s.busy() and i < max_iters:
		s._last_eval = -100000 # force _evaluate every call so hysteresis logic still runs
		s.update(pos, vel)
		i += 1


func test_near_cells_within_near_in_are_wanted() -> void:
	var made := _make_streamer()
	if made.is_empty():
		return
	var t = made.terrain
	var s = made.streamer
	# a point at a 4-cell corner, well inside the square and away from the core
	var corner: Vector2 = t.cell_origin(Vector2i(12, 3))
	var pos := Vector3(corner.x, 0.0, corner.y)
	s._last_eval = -100000
	s.update(pos, Vector3.ZERO)
	var want_near := 0
	for key: Vector2i in s._want.keys():
		if int(s._want[key]) == 0:
			var d: float = t.cell_centre(key).distance_to(Vector2(pos.x, pos.z))
			check(d <= WorldStreamer.NEAR_IN + 1.0, "a near-ring cell %s is within NEAR_IN of the player" % key)
			want_near += 1
	check(want_near > 0, "at least one cell went to the near ring at a 4-cell corner")
	s._exit_tree()
	s.free()


func test_prefetch_orders_nearest_first() -> void:
	var made := _make_streamer()
	if made.is_empty():
		return
	var s = made.streamer
	var t = made.terrain
	var pos := Vector3(t.cell_origin(Vector2i(8, 8)).x, 0.0, t.cell_origin(Vector2i(8, 8)).y)
	s._last_eval = -100000
	s.update(pos, Vector3.ZERO)
	var last_d := -1.0
	var last_ring := -1
	for e: Array in s._queue:
		var d: float = e[0]
		var ring: int = e[2]
		if ring == last_ring:
			check(d >= last_d - 0.001, "the dispatch queue is sorted nearest-first within a ring")
		last_d = d
		last_ring = ring
	s._exit_tree()
	s.free()


# Hysteresis: a cell already near (ring 0) should stay wanted out to NEAR_OUT,
# not drop the instant it crosses NEAR_IN.
func test_hysteresis_keeps_a_leaving_near_cell_until_near_out() -> void:
	var made := _make_streamer()
	if made.is_empty():
		return
	var t = made.terrain
	var s = made.streamer
	var key := Vector2i(6, 6)
	if t.cell_in_core(key):
		return
	var c: Vector2 = t.cell_centre(key)
	# start close enough to be near
	var close_pos := Vector3(c.x, 0.0, c.y)
	s._last_eval = -100000
	s.update(close_pos, Vector3.ZERO)
	check(int(s._want.get(key, -1)) == 0, "starts in the near ring")
	# step out past NEAR_IN but still inside NEAR_OUT
	var mid_d := (WorldStreamer.NEAR_IN + WorldStreamer.NEAR_OUT) * 0.5
	var mid_pos := Vector3(c.x + mid_d, 0.0, c.y)
	s._last_eval = -100000
	s.update(mid_pos, Vector3.ZERO)
	check(int(s._want.get(key, -1)) == 0, "stays in the near ring between NEAR_IN and NEAR_OUT (hysteresis)")
	# step out past NEAR_OUT entirely
	var far_pos := Vector3(c.x + WorldStreamer.NEAR_OUT + 50.0, 0.0, c.y)
	s._last_eval = -100000
	s.update(far_pos, Vector3.ZERO)
	check(int(s._want.get(key, -1)) != 0, "drops out of the near ring once past NEAR_OUT")
	s._exit_tree()
	s.free()


func test_cells_fully_in_core_are_never_wanted() -> void:
	var made := _make_streamer()
	if made.is_empty():
		return
	var t = made.terrain
	var s = made.streamer
	var core_key: Vector2i = t.cell_of(t.core.position.x + t.core.size.x * 0.5, t.core.position.y + t.core.size.y * 0.5)
	check(t.cell_in_core(core_key), "sanity: this cell is fully in the core")
	s._last_eval = -100000
	s.update(Vector3(t.core.position.x + t.core.size.x * 0.5, 0.0, t.core.position.y + t.core.size.y * 0.5), Vector3.ZERO)
	check(not s._want.has(core_key), "a cell fully inside the core is never wanted by the streamer")
	s._exit_tree()
	s.free()


# register_builder before the first update() should not trip the "registered
# late" assertion (assert() only fires in debug builds, but this also
# documents that the normal setup order is safe).
func test_register_builder_before_first_update_is_fine() -> void:
	var made := _make_streamer()
	if made.is_empty():
		return
	var s = made.streamer
	var b := Object.new()
	s.register_builder(b) # before any update() call: must not assert/crash
	check(s.builders.has(b), "builder registered before the first update() is kept")
	s._exit_tree()
	s.free()
	b.free()

extends "res://tests/TestCase.gd"
# Waking up after a faint: the toast says where (home or the secret cave's
# camp), and the faint spot is forgotten once used (F1 "Làng" must not
# depend on an old faint).

const CombatScript = preload("res://game/Combat.gd")


class FakeStats:
	var difficulty := 1
	var revived := 0
	func revive() -> void:
		revived += 1


class FakePlayer:
	var position := Vector3(43.0, 1.0, -250.0)
	var velocity := Vector3(1.0, 2.0, 3.0)
	var global_position := Vector3(43.0, 1.0, -250.0)


class FakeGame:
	var player := FakePlayer.new()
	var climbing := {}
	var kame_charge := 0.0
	var kame_beam_left := 0.0
	var kame_ball = null
	var kame_light = null
	var kame_beam_root = null
	var player_skills = null
	var flying := false
	var enemies = null
	var toasts: Array = []
	var camp := false
	var pouch := {}
	func respawn_is_camp() -> bool:
		return camp
	func respawn_point() -> Vector3:
		return Vector3(43.0, 1.3, -232.0) if camp else Vector3(3.0, 0.0, -20.0)
	func pouch_data() -> Dictionary:
		return pouch
	func notify_teleport() -> void:
		pass
	func _toast(text: String, _priority := false) -> void:
		toasts.append(text)


func _combat(g: FakeGame) -> Node:
	var c = CombatScript.new()
	c.game = g
	c.stats = FakeStats.new()
	return c


func test_camp_respawn_says_camp_not_home() -> void:
	var g := FakeGame.new()
	g.camp = true
	var c = _combat(g)
	c._faint_pos = Vector3(43.0, 1.0, -250.0)
	c._respawn()
	check(g.player.position == Vector3(43.0, 1.3, -232.0), "placed at the camp")
	check(g.toasts.size() == 1 and "trại" in g.toasts[0] and not ("nhà" in g.toasts[0]), "camp toast (%s)" % [g.toasts])
	g.pouch = {"x": 1}
	c._respawn()
	check("Túi xu" in g.toasts[1] and "trại" in g.toasts[1], "camp toast with the pouch (%s)" % [g.toasts[1]])
	c.free()


func test_home_respawn_says_home() -> void:
	var g := FakeGame.new()
	var c = _combat(g)
	c._respawn()
	check(g.toasts.size() == 1 and g.toasts[0] == "Tỉnh dậy ở nhà. Mẹ dặn con cẩn thận hơn.", "home toast (%s)" % [g.toasts])
	g.pouch = {"x": 1}
	c._respawn()
	check(g.toasts[1] == "Tỉnh dậy ở nhà. Mẹ lo lắm đấy! Túi xu con làm rơi còn ở chỗ con ngất.", "home pouch toast")
	c.free()


func test_faint_spot_is_forgotten_after_respawn() -> void:
	var g := FakeGame.new()
	var c = _combat(g)
	c._faint_pos = Vector3(43.0, 1.0, -250.0)
	c._respawn()
	check(c._faint_pos == Vector3.ZERO, "faint position cleared (%s)" % c._faint_pos)
	c.free()

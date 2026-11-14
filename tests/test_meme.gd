extends "res://tests/TestCase.gd"
# Bồn cầu nhảy (game/meme/Toilet.gd) and Chú Camera (game/meme/CameraCrew.gd):
# the toilet's type and outcome, being flushed at 0 Lì, and the camera man
# coming in when one gives chase — he only films, never attacks — then walking
# off. Built on a minimal fake game, processing off: the tests step them by hand.

const Types = preload("res://game/EnemyTypes.gd")
const SubdueRules = preload("res://game/core/SubdueRules.gd")
const EnemyScript = preload("res://game/Enemy.gd")
const ToiletScript = preload("res://game/meme/Toilet.gd")
const CrewScript = preload("res://game/meme/CameraCrew.gd")


class FakeStats:
	extends RefCounted
	var dead := false

	func enemy_hp(v: float) -> float:
		return v


class FakePlayer:
	extends RefCounted
	var global_position := Vector3.ZERO
	var velocity := Vector3.ZERO


class FakeSpawner:
	extends RefCounted
	var enemies: Array = []


class FakeCombat:
	extends Node
	signal enemy_killed(e)
	var hittables: Array = []
	var texts: Array = []

	func register(h) -> void:
		if not h in hittables:
			hittables.append(h)

	func unregister(h) -> void:
		hittables.erase(h)

	func _float_text(_pos: Vector3, text: String, _c: Color) -> Label3D:
		texts.append(text)
		return null


class FakeGame:
	extends Node
	var stats := FakeStats.new()
	var scene_root: Node3D
	var realism = null
	var audio = null
	var player = null
	var enemies = null
	var combat = null

	func give_item(_id: String, n: int, _toast := true) -> int:
		return n

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.0


var _root: Node3D
var _game: FakeGame
var _combat: FakeCombat


func _world() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	_root = Node3D.new()
	tree.root.add_child(_root)
	_game = FakeGame.new()
	_game.scene_root = _root
	_game.player = FakePlayer.new()
	_game.enemies = FakeSpawner.new()
	_root.add_child(_game)
	_combat = FakeCombat.new()
	_root.add_child(_combat)
	_game.combat = _combat


func _done() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.remove_child(_root)
	_root.free()


func _toilet(at: Vector3):
	var e = ToiletScript.new()
	e.setup(_game, _combat, "toilet", at)
	e.set_physics_process(false)
	_game.enemies.enemies.append(e)
	return e


func test_toilet_type() -> void:
	check(Types.DATA.has("toilet"), "the toilet is an enemy type")
	check(SubdueRules.outcome("toilet") == "flush" and "flush" in SubdueRules.OUTCOMES, "it is flushed, a known outcome")
	var ids: Array = []
	for a in Types.DATA.toilet.attacks:
		ids.append(a.id)
	check("bite" in ids and "sing" in ids, "it bites and sings (%s)" % [ids])


func test_flushed_at_zero_li() -> void:
	_world()
	await (Engine.get_main_loop() as SceneTree).process_frame # the root is in the tree only after a frame
	var e = _toilet(Vector3(3, 0, 0))
	check(e in _combat.hittables and e.visual != null, "registered, with a visual")
	e.take_hit(1000.0, Vector3.ZERO, {})
	check(not e.is_alive() and e.state == EnemyScript.State.DEAD, "0 Lì: down")
	check(not e in _combat.hittables, "no longer hittable")
	check("XẢ NƯỚC!" in _combat.texts, "it says XẢ NƯỚC! (%s)" % [_combat.texts])
	for i in 40:
		e.state_time += 0.05
		e._defeated_tick(0.05)
	check(not e.visible, "spun down out of sight after %.1f s" % ToiletScript.FLUSH_TIME)
	_done()


func test_camera_man_comes_films_and_leaves() -> void:
	_world()
	await (Engine.get_main_loop() as SceneTree).process_frame
	var crew = CrewScript.new()
	crew.setup(_game)
	crew.set_process(false)
	var e = _toilet(Vector3(6, 0, 0))
	e._set_state(EnemyScript.State.IDLE)
	check(crew.engaged_toilets().is_empty(), "a calm toilet calls nobody")
	e._set_state(EnemyScript.State.CHASE)
	check(crew.engaged_toilets() == [e], "a chasing toilet near the child is engaged")
	crew.call_in(e)
	check(crew.active(), "Chú Camera is called in")
	var node: Node3D = crew.agent.node
	crew.call_in(e)
	check(crew.agent.node == node and _root.find_children("Chú Camera*", "", true, false).size() == 1, "a second call brings no second one")
	check(node.global_position.distance_to(Vector3.ZERO) > 10.0, "he arrives from a way off (%.1f m)" % node.global_position.length())
	check(not node in _combat.hittables, "the child's blows never touch him")
	var hp0: float = e.hp
	var t := 0.0
	while crew.agent.get("state", "") != "film" and t < 40.0:
		crew.step(0.05)
		t += 0.05
	check(crew.agent.get("state", "") == "film", "he stops at a distance and films (%.1f s)" % t)
	# He never attacks: filming alone must not dent the toilet.
	for i in 60:
		crew.step(0.05)
	check(e.is_alive() and e.hp == hp0, "filming never hurts the toilet (%.1f Lì of %.1f)" % [e.hp, hp0])
	# Nothing left to film: he walks off.
	e._set_state(EnemyScript.State.DEAD)
	e.take_hit(1000.0, Vector3.ZERO, {})
	t = 0.0
	while crew.active() and t < 30.0:
		crew.step(0.05)
		t += 0.05
	check(not crew.active(), "then he walks off and is gone (%.1f s)" % t)
	_done()

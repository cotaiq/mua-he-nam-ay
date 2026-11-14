extends "res://tests/TestCase.gd"
# The base Enemy's senses and mind in a scene (systemic pass 2026-10-28): it
# hears a footstep and goes to look where it was (not at the child), a crash
# draws it away, a big enough blast routs a dog without a blow (it counts as
# driven off: enemy_killed, half KN, no loot), its mates hear its call, a calm
# animal only sees ahead, and a stag lets a child pass outside its ground.
# Built on a minimal fake game with the real Stimuli node; processing is off
# and the tests step _sense / _think by hand.

const EnemyScript = preload("res://game/Enemy.gd")
const Stimuli = preload("res://game/world/Stimuli.gd")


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
	var kn: Array = []

	func register(h) -> void:
		if not h in hittables:
			hittables.append(h)

	func unregister(h) -> void:
		hittables.erase(h)

	func award_kn(h, _pos: Vector3) -> void:
		kn.append(int(h.xp))

	func _float_text(_pos: Vector3, _text: String, _c: Color) -> Label3D:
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
	var stimuli = null
	var dropped: Array = []

	func give_item(id: String, n: int, _toast := true) -> int:
		dropped.append(id)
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
	_game.stimuli = Stimuli.new().setup(_game)
	_root.add_child(_game.stimuli)
	await tree.process_frame # the root is in the tree only after a frame (global positions, rays)


func _done() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.remove_child(_root)
	_root.free()


func _enemy(kind: String, at: Vector3):
	var e = EnemyScript.new()
	e.setup(_game, _combat, kind, at)
	e.set_physics_process(false)
	e.spawner = _game.enemies
	_game.enemies.enemies.append(e)
	e._set_state(EnemyScript.State.PATROL)
	return e


# One sense tick and one choice (as _physics_process does every SEE_EVERY s).
func _tick(e, n := 1) -> void:
	for i in n:
		e._see_t = 0.0
		var rel: Vector3 = _game.player.global_position - e.global_position
		var dist: float = EnemyScript._reach_dist(rel)
		if e._sense(0.25, dist, true):
			e._think(dist, true)
		_game.stimuli.field.advance(0.25)


func test_a_footstep_gives_a_place_to_look_not_the_child() -> void:
	await _world()
	var dog = _enemy("dog", Vector3(0, 0, 0))
	dog.rotation.y = 0.0 # looking +z
	_game.player.global_position = Vector3(0, 0, -30) # behind it, out of its sight
	_tick(dog)
	check(dog.state == EnemyScript.State.PATROL, "nothing heard: patrols")
	_game.stimuli.emit("step", Vector3(0, 0, -10), 13.0, "player")
	_tick(dog)
	check(dog.state == EnemyScript.State.INVESTIGATE, "a sprinting step 10 m behind: goes to look")
	check(dog.suspect_pos.distance_to(Vector3(0, 0, -10)) < 0.01, "to where the step was heard, not where the child is")
	check(not dog.sees_player, "hearing is not seeing")
	_done()


func test_a_noise_draws_a_crook_away() -> void:
	await _world()
	var e = _enemy("thief", Vector3(0, 0, 0))
	_game.player.global_position = Vector3(0, 0, -40)
	_game.stimuli.emit("crash", Vector3(12, 0, 0), 14.0, "player")
	_tick(e)
	check(e.state == EnemyScript.State.INVESTIGATE and e.suspect_pos.x > 11.0, "a jar breaking over there: it goes to see (a distraction)")
	_done()


func test_calm_animals_see_only_ahead_and_far_ones_take_a_moment() -> void:
	await _world()
	var fox = _enemy("fox", Vector3(0, 0, 0))
	fox.rotation.y = 0.0
	_game.player.global_position = Vector3(0, 0, -10) # straight behind, 10 m, inside its sight
	_tick(fox, 4)
	check(not fox.sees_player, "behind a calm fox: unseen")
	_game.player.global_position = Vector3(0, 0, 11) # ahead, near the edge of its 13 m sight
	_tick(fox)
	check(not fox.sees_player and fox.awareness > 0.0, "ahead and far: noticed only after a moment")
	_tick(fox, 4)
	check(fox.sees_player, "then seen")
	_done()


func test_a_blast_routs_a_dog_without_a_blow() -> void:
	await _world()
	var dog = _enemy("dog", Vector3(0, 0, 0))
	_game.player.global_position = Vector3(0, 0, 8)
	var killed: Array = []
	_combat.enemy_killed.connect(func(e): killed.append(e))
	for i in 3:
		_game.stimuli.emit("blast", Vector3(0, 0, 3), 22.0, "player", {"power": 1.3})
		_tick(dog)
	check(dog.fear > 1.3, "three blasts close by: terrified (fear %.2f)" % dog.fear)
	check(dog.state == EnemyScript.State.FLEE, "it runs")
	check(str(dog.last_decision.get("act", "")) == "flee", "and says why (last_decision)")
	dog._flee_from = _game.player.global_position
	dog.state_time = EnemyScript.ROUT_TIME + 0.1
	dog._flee(0.1)
	check(not dog.is_alive() and dog.routed, "still afraid after the rout time: gone for good")
	check(killed.size() == 1, "it counts as driven off (quests, the zone)")
	check(_combat.kn.size() == 1 and _combat.kn[0] == 20, "half its KN")
	check(_game.dropped.is_empty(), "no loot from a routed animal")
	_done()


func test_a_call_brings_the_pack_to_where_the_child_was_seen() -> void:
	await _world()
	var a = _enemy("dog", Vector3(0, 0, 0))
	var b = _enemy("dog", Vector3(15, 0, 0))
	b.rotation.y = PI # looking away
	_game.player.global_position = Vector3(0, 0, 1.0) # touching a
	_tick(a)
	check(a.state == EnemyScript.State.ALERT, "a sees the child")
	_tick(b)
	check(b.allies_t > 0.0 and b.suspect_pos.distance_to(Vector3(0, 0, 1.0)) < 0.5, "b heard a's bark and knows where to go")
	check(b.state in [EnemyScript.State.INVESTIGATE, EnemyScript.State.HOLD, EnemyScript.State.ALERT], "b is on its way")
	_done()


func test_a_mates_panic_spreads() -> void:
	await _world()
	var a = _enemy("stray", Vector3(0, 0, 0))
	var b = _enemy("stray", Vector3(3, 0, 0))
	_game.player.global_position = Vector3(0, 0, 1.0)
	_tick(b)
	var before: float = b.fear
	a.take_hit(999.0, Vector3.ZERO, {})
	_tick(b)
	check(b.fear >= before + 0.3, "a mate beaten beside it frightens it (%.2f -> %.2f)" % [before, b.fear])
	_done()


func test_a_stag_lets_a_child_pass_but_defends_its_ground() -> void:
	await _world()
	var stag = _enemy("stag", Vector3(0, 0, 0))
	stag.rotation.y = 0.0
	_game.player.global_position = Vector3(0, 0, 12.0) # ahead, outside its 9 m ground
	_tick(stag, 6)
	check(stag.sees_player and stag.state == EnemyScript.State.HOLD and stag._hold_r < 0.0, "sees the child and only watches")
	_game.player.global_position = Vector3(0, 0, 6.0)
	_tick(stag)
	check(stag.state == EnemyScript.State.ALERT, "inside its ground: it charges")
	_done()


func test_a_fox_that_only_kept_away_is_not_counted_as_driven_off() -> void:
	await _world()
	var fox = _enemy("fox", Vector3(0, 0, 0))
	fox.rotation.y = 0.0
	_game.player.global_position = Vector3(0, 0, 5.0)
	_game.player.velocity = Vector3(0, 0, -5.0) # running at it
	var killed: Array = []
	_combat.enemy_killed.connect(func(e): killed.append(e))
	_tick(fox, 4)
	check(fox.state == EnemyScript.State.FLEE, "a running child: the fox bolts")
	fox.global_position = Vector3(0, 0, -40.0) # run far past its 32 m leash
	fox.state_time = EnemyScript.ROUT_TIME + 1.0
	fox._flee(0.1)
	check(fox.is_alive() and not fox.routed and killed.is_empty(), "calm, only far away: not routed, not counted")
	_game.player.velocity = Vector3.ZERO
	_tick(fox)
	check(fox.state == EnemyScript.State.PATROL and fox.patrol_to.distance_to(Vector3.ZERO) < 0.01, "it heads home")
	_done()


func test_one_looking_into_a_noise_is_put_back_out_of_its_hours() -> void:
	await _world()
	var spawner = preload("res://game/Enemies.gd").new()
	var e = _enemy("ghost", Vector3(0, 0, 0))
	_game.player.global_position = Vector3(0, 0, -60)
	_game.stimuli.emit("crash", Vector3(0, 0, -15), 20.0, "player")
	_tick(e)
	check(e.state == EnemyScript.State.INVESTIGATE, "a night ghost goes to look at a noise")
	check(spawner._calm(e), "not after the child: when the night ends the spawner may put it back")
	e.sees_player = true
	check(not spawner._calm(e), "one that sees the child stays")
	spawner.free()
	_done()

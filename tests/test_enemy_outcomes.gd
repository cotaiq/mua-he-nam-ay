extends "res://tests/TestCase.gd"
# Plan 5 Task P2 (playful combat): the shared "Lì" bar (game/EnemyBar.gd) and
# what happens when an opponent's Lì runs out (game/Enemy.gd _defeat): a
# pickpocket is dazed for arrest, a crab is caught, a ghost is unmasked into
# a crook, a dog is scared off. Enemies are built on a minimal fake game.

const EnemyBar = preload("res://game/EnemyBar.gd")
const Types = preload("res://game/EnemyTypes.gd")
const SubdueRules = preload("res://game/core/SubdueRules.gd")
const EnemyScript = preload("res://game/Enemy.gd")
const ThiefScript = preload("res://game/Thief.gd")


class FakeStats:
	extends RefCounted
	var dead := false

	func enemy_hp(v: float) -> float:
		return v


class FakeFauna:
	extends RefCounted
	var clips: Array = []

	func add(_node, _model, _len, _tint, _ref) -> void:
		pass

	func play_once(_node, key: String, _s: float) -> void:
		clips.append(key)

	func remove(_node) -> void:
		pass


class FakeRealism:
	extends RefCounted
	var fauna := FakeFauna.new()
	var characters = null


# The runner builds suites before the SceneTree is up, so nothing here is
# inside the tree: the player is a plain object with a position.
class FakePlayer:
	extends RefCounted
	var global_position := Vector3.ZERO


class FakeGame:
	extends Node
	var stats := FakeStats.new()
	var scene_root: Node3D
	var realism = null
	var audio = null
	var player = null
	var world_terrain = null
	var inventory = null
	var given: Dictionary = {}
	var toasts: Array = []

	func give_item(id: String, n: int, _toast := true) -> int:
		given[id] = int(given.get(id, 0)) + n
		return n

	func _toast(text: String, _big := false) -> void:
		toasts.append(text)

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.0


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


class FakeSpawner:
	extends Node
	var game
	var combat
	var enemies: Array = []
	var slots: Array = []
	var spawned: Array = []

	func spawn(type_id: String, pos: Vector3) -> Node:
		var e = (ThiefScript if type_id in ["thief", "ghost_crook"] else EnemyScript).new()
		e.setup(game, combat, type_id, pos)
		e.spawner = self
		enemies.append(e)
		spawned.append(type_id)
		return e


var _root: Node3D
var _game: FakeGame
var _combat: FakeCombat
var _spawner: FakeSpawner


func _world() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	_root = Node3D.new()
	tree.root.add_child(_root)
	_game = FakeGame.new()
	_game.scene_root = _root
	_game.player = FakePlayer.new()
	_root.add_child(_game)
	_combat = FakeCombat.new()
	_root.add_child(_combat)
	_spawner = FakeSpawner.new()
	_spawner.game = _game
	_spawner.combat = _combat
	_root.add_child(_spawner)


func _done() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.remove_child(_root)
	_root.free()


func test_bar() -> void:
	var host := Node3D.new()
	var bar := EnemyBar.build(host, 1.6)
	EnemyBar.update(bar, 0.5, true)
	check(bar.fill.text.length() == 6 and bar.fill.visible, "half of 12 blocks, shown")
	EnemyBar.update(bar, 1.0, true)
	check(bar.fill.text.length() == 12 and bar.back.visible, "full bar, shown")
	check(bar.fill.modulate.is_equal_approx(Color(1.0, 0.72, 0.2)), "orange-yellow fill")
	var tag_found := false
	for l in host.find_children("", "Label3D", true, false):
		if (l as Label3D).text == "LÌ":
			tag_found = true
	check(tag_found, "a small LÌ tag")
	EnemyBar.update(bar, 0.0, false)
	check(not bar.fill.visible and not bar.back.visible, "hidden")
	host.free()


func test_every_type_has_an_outcome_and_no_death_words() -> void:
	for id in Types.DATA:
		check(SubdueRules.outcome(id) in SubdueRules.OUTCOMES, "%s outcome" % id)
	check(Types.DATA.has("ghost_crook") and Types.DATA.ghost_crook.outcome == "arrest", "the ghost's crook")


func test_new_states_come_after_dead() -> void:
	check(EnemyScript.State.STUNNED > EnemyScript.State.DEAD and EnemyScript.State.TIED > EnemyScript.State.STUNNED, "STUNNED, TIED appended after DEAD")


func test_thief_is_stunned_tied_and_led_away() -> void:
	_world()
	var t = _spawner.spawn("thief", Vector3(3.0, 0.0, 0.0))
	check(t.outcome == "arrest", "a pickpocket is arrested")
	var seen := {"died": 0, "stunned": 0, "tied": 0, "killed": 0}
	t.died.connect(func(_e): seen.died += 1)
	t.stunned.connect(func(_e): seen.stunned += 1)
	t.tied.connect(func(_e): seen.tied += 1)
	_combat.enemy_killed.connect(func(_e): seen.killed += 1)
	t.stolen = 20
	t.take_hit(999.0, Vector3.ZERO, {})
	check(t.state == EnemyScript.State.STUNNED, "Lì out: dazed")
	check(not t.is_alive(), "no longer a target")
	check(not t in _combat.hittables, "unregistered from combat")
	check(seen.stunned == 1 and seen.died == 0, "stunned, not died")
	check(t.stolen == 20, "the stolen coins wait for the arrest reward")
	check(t.take_hit(10.0, Vector3.ZERO, {}) == 0.0, "no more hits while dazed")
	t.tie()
	check(t.state == EnemyScript.State.TIED and seen.tied == 1, "tied up")
	t.release_arrested()
	check(t.state == EnemyScript.State.DEAD and seen.died == 1 and seen.killed == 1, "led away: died + enemy_killed once")
	_done()


func test_stunned_thief_recovers_and_flees() -> void:
	_world()
	var t = _spawner.spawn("thief", Vector3(3.0, 0.0, 0.0))
	t.take_hit(999.0, Vector3.ZERO, {})
	t.recover()
	near(float(t.hp), float(t.max_hp) * SubdueRules.RECOVER_LI, "wakes with 40 % Lì")
	check(t.is_alive() and t in _combat.hittables, "back in the fight")
	check(t.fleeing, "and runs for it")
	_done()


func test_crab_is_caught_into_the_bag() -> void:
	_world()
	var c = _spawner.spawn("crab", Vector3(3.0, 0.0, 0.0))
	var died := [0]
	c.died.connect(func(_e): died[0] += 1)
	c.take_hit(999.0, Vector3.ZERO, {})
	check(c.state == EnemyScript.State.DEAD and died[0] == 1, "caught: done")
	check(int(_game.given.get("cua", 0)) == 1, "a crab in the bag")
	check("BẮT ĐƯỢC!" in _combat.texts, "BẮT ĐƯỢC! shown")
	_done()


func test_ghost_is_unmasked_into_a_dazed_crook() -> void:
	_world()
	var g = _spawner.spawn("ghost", Vector3(3.0, 0.0, 0.0))
	g.take_hit(999.0, Vector3.ZERO, {})
	check(g.state == EnemyScript.State.DEAD, "the ghost sheet is gone")
	check(int(_game.given.get("tinh_hon", 0)) == 0, "no loot from a fake ghost")
	check("LỘ MẶT!" in _combat.texts, "LỘ MẶT! shown")
	check("ghost_crook" in _spawner.spawned, "a crook under the sheet")
	var crook = _spawner.enemies[_spawner.enemies.size() - 1]
	check(crook.kind == "ghost_crook" and crook.state == EnemyScript.State.STUNNED, "the crook is dazed")
	_done()


func test_dog_is_scared_off() -> void:
	_world()
	_game.realism = FakeRealism.new()
	var d = _spawner.spawn("dog", Vector3(3.0, 0.0, 0.0))
	var died := [0]
	d.died.connect(func(_e): died[0] += 1)
	d.take_hit(999.0, Vector3.ZERO, {})
	check(d.state == EnemyScript.State.DEAD and died[0] == 1, "scared off: done")
	check("CHẠY MẤT!" in _combat.texts, "CHẠY MẤT! shown")
	var fauna: FakeFauna = _game.realism.fauna
	check("Gallop" in fauna.clips and not "Death" in fauna.clips, "gallops away, no death clip")
	check(_game.given.is_empty(), "no loot")
	_done()

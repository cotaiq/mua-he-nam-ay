extends "res://tests/TestCase.gd"
# Plan 4b final fix C3: the leaf fan on a REAL mountain wolf (game/mountain/Wolf.gd).
# The first version stunned every lifted animal. A stunned wolf left Combat.hittables
# for good, kept biting and never woke up. Now an animal is staggered while it flies
# (still hittable, its brain waits) and takes its own outcome when it lands: a wolf is
# scared off, exactly as when its Li bar runs out. The cave's guardian is not lifted.

const CombatScript = preload("res://game/Combat.gd")
const Stats = preload("res://game/PlayerStats.gd")
const WolfScript = preload("res://game/mountain/Wolf.gd")
const AlphaScript = preload("res://game/mountain/WolfAlpha.gd")
const EnemyScript = preload("res://game/Enemy.gd")


class FakeFx:
	extends RefCounted

	func dust(_p, _k = 1.0) -> void:
		pass

	func confetti(_p, _k = 1.0) -> void:
		pass

	func leaf_whirl(_p, _d, _k = 1.0) -> void:
		pass

	func burst(_a, _b = null, _c = 1.0) -> void:
		pass

	func splash(_a, _b = 1.0) -> void:
		pass

	func ring(_a, _b = 1.0, _c = null, _d = 1.0) -> void:
		pass


class FakeCombat:
	extends "res://game/Combat.gd"
	var words: Array = []

	func _float_text(_pos: Vector3, text: String, _color: Color, _size := 40) -> Label3D:
		words.append(text)
		return null

	func _spark(_pos: Vector3) -> void:
		pass

	func _hitstop(_seconds: float) -> void:
		pass # would slow the whole test run down


# Enough of the game for a wolf and the combat: a Node3D in the tree.
class World:
	extends Node3D
	var stats := Stats.new()
	var scene_root: Node3D
	var realism = null
	var audio = null
	var player: CharacterBody3D
	var world_terrain = null
	var fx = FakeFx.new()
	var cam_shake := 0.0
	var valley_dressing = null
	var fishing = null
	var home = null
	var camera = null
	var cave = null

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.0


func _world() -> Dictionary:
	var w := World.new()
	w.scene_root = Node3D.new()
	w.add_child(w.scene_root)
	w.player = CharacterBody3D.new()
	w.add_child(w.player)
	var c := FakeCombat.new()
	c.game = w
	c.stats = w.stats
	c.skills = null
	w.add_child(c)
	Engine.get_main_loop().root.add_child(w)
	await Engine.get_main_loop().process_frame # in the tree now
	return {"w": w, "c": c}


func _wolf(rig: Dictionary, script: GDScript, kind: String, pos: Vector3):
	var e = script.new()
	e.set_physics_process(false) # the test ticks it by hand
	e.setup(rig.w, rig.c, kind, pos)
	# RealismAnimals hangs the model on a fauna enemy as a child named "Realistic ...":
	# that is what flies (no model: the animal would come down at once)
	var model := Node3D.new()
	model.name = "Realistic wolf"
	e.add_child(model)
	return e


func _tick(e, seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		e._physics_process(0.05)
		t += 0.05


func test_a_lifted_wolf_is_dazed_not_stunned_and_flees_when_it_lands() -> void:
	var rig: Dictionary = await _world()
	var w: Node3D = rig.w
	var c = rig.c
	var killed: Array = []
	c.enemy_killed.connect(func(e): killed.append(e))
	var xp0: int = w.stats.xp
	var wolf = _wolf(rig, WolfScript, "wolf", Vector3(0, 0, 4))
	var hp0: float = wolf.hp
	check(wolf in c.hittables, "the wolf is a target")
	var n: int = c.fan_gust(Vector3.ZERO, Vector3(0, 0, 1), 6.0, 35.0, 6.0, 1.6)
	check(n == 1, "the gust lifts the wolf (%d)" % n)
	check(wolf.state == EnemyScript.State.STAGGER, "staggered for the flight, not stunned (state %d)" % wolf.state)
	check(wolf.state != EnemyScript.State.STUNNED, "never STUNNED")
	check(wolf in c.hittables and wolf.is_alive(), "still hittable in the air")
	near(wolf.hp, hp0, "no free cut of its Li")
	# the flight: it does not bite the player
	var hurt0: float = w.stats.hp
	_tick(wolf, 1.0)
	check(wolf.bites_landed == 0 and is_equal_approx(w.stats.hp, hurt0), "no bite while it flies")
	check(wolf in c.hittables, "still hittable half-way")
	# it lands: its own outcome
	c._finisher._step_fly(2.0)
	check(wolf.state == EnemyScript.State.DEAD, "scared off on landing (state %d)" % wolf.state)
	check(wolf.role == "flee", "fleeing (%s)" % wolf.role)
	check(not (wolf in c.hittables), "out of the fight like any scared wolf")
	check(killed.size() == 1 and killed[0] == wolf, "counted as beaten for the quests and the pack")
	check(w.stats.xp > xp0 or w.stats.level > 1, "its KN was given")
	# and it runs away from the player
	var d0 := Vector2(wolf.global_position.x, wolf.global_position.z).length()
	_tick(wolf, 1.0)
	var d1 := Vector2(wolf.global_position.x, wolf.global_position.z).length()
	check(d1 > d0 + 0.5, "it gallops off (%.2f -> %.2f)" % [d0, d1])
	check(wolf.bites_landed == 0, "it never bit")
	wolf.free()
	w.free()


func test_a_wolf_beaten_during_the_flight_is_not_scared_twice() -> void:
	var rig: Dictionary = await _world()
	var w: Node3D = rig.w
	var c = rig.c
	var killed: Array = []
	c.enemy_killed.connect(func(e): killed.append(e))
	var wolf = _wolf(rig, WolfScript, "wolf", Vector3(0, 0, 3))
	c.fan_gust(Vector3.ZERO, Vector3(0, 0, 1), 6.0, 35.0, 6.0, 1.6)
	c._apply(wolf, 9999.0, Vector3.ZERO, {}) # the player hits it in mid-air: its Li runs out
	check(wolf.state == EnemyScript.State.DEAD, "beaten in the air")
	var count: int = killed.size()
	c._finisher._step_fly(2.0)
	check(killed.size() == count, "the landing adds nothing (%d vs %d)" % [killed.size(), count])
	wolf.free()
	w.free()


func test_the_guardian_of_the_cave_is_not_lifted() -> void:
	var rig: Dictionary = await _world()
	var w: Node3D = rig.w
	var c = rig.c
	var alpha = _wolf(rig, AlphaScript, "wolf_alpha", Vector3(0, 0, 4))
	check(alpha.is_guardian(), "the alpha guards the cave")
	check(c.fan_gust(Vector3.ZERO, Vector3(0, 0, 1), 6.0, 35.0, 6.0, 1.6) == 0, "the gust does not move it")
	check(alpha.state != EnemyScript.State.STAGGER and alpha in c.hittables, "untouched")
	alpha.free()
	w.free()

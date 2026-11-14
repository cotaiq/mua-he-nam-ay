extends "res://tests/TestCase.gd"
# Regression: forest entries used to spawn an invisible base Enemy, the
# rooted plant could be launched, and its outcome/loot had no data contract.
const Fixture = preload("res://tests/test_enemy_outcomes.gd")
const Spawner = preload("res://game/Enemies.gd")
const Types = preload("res://game/EnemyTypes.gd")
const Items = preload("res://game/life/shops/Items.gd")
const Subdue = preload("res://game/core/SubdueRules.gd")
const Mind = preload("res://game/core/EnemyMind.gd")

class ForestGame:
	extends Fixture.FakeGame
	var cam_shake := 0.0

class ForestCombat:
	extends Fixture.FakeCombat
	var hits: Array = []
	func hurt_player(dmg: float, _pos: Vector3, _source, _blockable: bool) -> void:
		hits.append(dmg)

var root: Node3D
var game: ForestGame
var combat: ForestCombat
var spawner

func world() -> void:
	root = Node3D.new()
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(root)
	await tree.process_frame
	game = ForestGame.new()
	game.scene_root = root
	game.player = Fixture.FakePlayer.new()
	root.add_child(game)
	combat = ForestCombat.new()
	root.add_child(combat)
	spawner = Spawner.new()
	spawner.game = game
	spawner.combat = combat
	root.add_child(spawner)
	spawner.set_process(false)

func done() -> void:
	root.free()

func test_forest_data_has_supported_outcomes_loot_and_temperaments() -> void:
	var temps: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/data/temperaments.json"))
	for id in ["treant", "boar", "snap_jaw"]:
		check(Types.DATA.has(id), "%s exists" % id)
		check(Subdue.outcome(id) in Subdue.OUTCOMES, "%s supported outcome" % id)
		for item in Types.DATA[id].get("loot", {}):
			check(Items.DATA.has(item), "%s loot %s is an item" % [id, item])
		check(temps.get("kinds", {}).has(id), "%s has authored temperament" % id)

func test_factory_builds_articulated_forest_creatures() -> void:
	await world()
	for id in ["treant", "snap_jaw"]:
		var e = spawner.spawn(id, Vector3(3, 0, 0))
		e.set_physics_process(false)
		check(e.visual != null, "%s has a visible model" % id)
		check(not e.find_children("", "Skeleton3D", true, false).is_empty(), "%s has articulated bones" % id)
	done()

func test_plant_cannot_be_pushed_or_launched() -> void:
	await world()
	var p = spawner.spawn("snap_jaw", Vector3(3, 0, 0))
	p.set_physics_process(false)
	p.take_hit(1, Vector3(8, 0, 0), {"launch": true})
	near(p.knock.length(), 0, "roots reject horizontal impulse")
	near(p.velocity.y, 0, "roots reject launch")
	p._move_toward(Vector3(20, 0, 20), 8, 0.1)
	near(Vector2(p.velocity.x, p.velocity.z).length(), 0, "investigation cannot uproot the plant")
	done()

func test_plant_defeat_grants_loot_once_and_wilts_in_place() -> void:
	await world()
	var p = spawner.spawn("snap_jaw", Vector3(3, 0, 0))
	p.set_physics_process(false)
	p.take_hit(999, Vector3.ZERO, {})
	p.take_hit(999, Vector3.ZERO, {})
	check(not p.is_alive() and not p in combat.hittables, "wilted plant leaves combat")
	check(int(game.given.get("canh_hoa", 0)) == 1, "petal paid once through normal loot")
	p.state_time = 1.2
	p._defeated_tick(0.1)
	near(p.global_position.x, 3, "wilt keeps its roots planted")
	if p.visual != null:
		check(p.visual.scale.y > 0.9, "wilting bends the rig, not whole-mesh shrinking")
	done()

extends "res://tests/TestCase.gd"
# Plan 4b M6: Quạt Ba Tiêu, the giant banana-leaf fan. Its gust lifts crooks and
# wild animals 6 m into the air, drops them dazed 1.6 s later (a parabola, no
# physics), into a pond or haystack when one lies that way. It never touches
# villagers, ghosts or flyers; the fan reaches the bag through the service.

const Weapons = preload("res://game/Weapons.gd")
const WeaponMeshes = preload("res://game/WeaponMeshes.gd")
const Items = preload("res://game/life/shops/Items.gd")
const Tools = preload("res://game/life/Tools.gd")
const CombatScript = preload("res://game/Combat.gd")
const Finisher = preload("res://game/combat_fx/Finisher.gd")
const EnemyScript = preload("res://game/Enemy.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const ChestActions = preload("res://game/core/actions/ChestActions.gd")
const PlayerSkillsScript = preload("res://game/PlayerSkills.gd")
const Stats = preload("res://game/PlayerStats.gd")
const SkillsScript = preload("res://game/Skills.gd")


class FakeDressing:
	extends RefCounted
	var water_from_x := 1000.0

	func is_water(x: float, _z: float) -> bool:
		return x >= water_from_x


class FakeFx:
	extends RefCounted
	var whirls: Array = []
	var dusts := 0
	var slashes := 0
	var confettis := 0

	func confetti(_p, _k = 1.0) -> void:
		confettis += 1

	func leaf_whirl(pos: Vector3, dir: Vector3, k := 1.0) -> void:
		whirls.append({"pos": pos, "dir": dir, "k": k})

	func dust(_p, _k = 1.0) -> void:
		dusts += 1

	func burst(_a, _b = null, _c = 1.0) -> void:
		pass

	func splash(_a, _b = 1.0) -> void:
		pass

	func slash(_o, _y, _r, _c = null, _l = 0.3) -> void:
		slashes += 1


class FakeGame:
	extends RefCounted
	var valley_dressing = FakeDressing.new()
	var home = null
	var camera = null
	var player = null
	var fishing = null
	var fx = FakeFx.new()
	var cam_shake := 0.0

	func soft_ray_blocked(_a: Vector3, _b: Vector3) -> bool:
		return false

	func _ground_height(_x: float, _z: float, _ref: float = 0.0) -> float:
		return 0.0


class FakeCombat:
	extends "res://game/Combat.gd"
	var words: Array = []
	var walls: Array = [] # positions of enemies behind a wall (line_clear says no)

	func _float_text(_pos: Vector3, text: String, _color: Color, _size := 40) -> Label3D:
		words.append(text)
		return null

	func line_clear(_a: Vector3, b: Vector3) -> bool:
		for w in walls:
			if (w as Vector3).distance_to(b - Vector3(0.0, 1.0, 0.0)) < 0.01:
				return false
		return true


class SwingCombat:
	extends "res://game/Combat.gd"

	func _float_text(_pos: Vector3, _text: String, _color: Color, _size := 40) -> Label3D:
		return null

	func nearest_target(_o: Vector3, _f: Vector3, _m := 8.0, _c := 60.0) -> Node3D:
		return null


class Liftable:
	extends Node3D
	var visual := Node3D.new()
	var outcome := "arrest"
	var cfg := {}
	var state := 0
	var state_time := 3.0
	var stars_on := true # a dazed enemy shows its stars
	var stun_calls := 0
	var stagger_calls := 0
	var stagger_for := 0.0
	var outcome_calls := 0
	var gone := false
	var guardian := false
	var xp := 12

	func _init() -> void:
		add_child(visual)

	func is_alive() -> bool:
		return state != int(EnemyScript.State.STUNNED) and not gone

	func is_guardian() -> bool:
		return guardian

	func stun() -> void:
		state = int(EnemyScript.State.STUNNED)
		stun_calls += 1

	func stagger(seconds: float) -> void:
		state = int(EnemyScript.State.STAGGER)
		stagger_calls += 1
		stagger_for = seconds

	func fan_outcome() -> void:
		gone = true
		outcome_calls += 1

	func _show_stars(on: bool) -> void:
		stars_on = on


# A fauna animal (dog, wolf): no `visual`, the model RealismAnimals hung on it
# is a child named "Realistic ..." with an offset of its own.
class Animal:
	extends Node3D
	var outcome := "scare"
	var cfg := {}
	var state := 0
	var state_time := 3.0
	var model := Node3D.new()
	var staggered := 0
	var outcomes := 0
	var gone := false

	func _init() -> void:
		model.name = "Realistic dog"
		model.position = Vector3(0.1, 0.35, -0.2)
		add_child(model)

	func is_alive() -> bool:
		return not gone

	# no stun(): an animal must never be stunned (the call would fail the test)
	func stagger(_s: float) -> void:
		staggered += 1

	func fan_outcome() -> void:
		gone = true
		outcomes += 1

	func _show_stars(_on: bool) -> void:
		pass


func _root() -> Node:
	return Engine.get_main_loop().root


func _rig() -> Dictionary:
	var g := FakeGame.new()
	var c := FakeCombat.new()
	c.game = g
	return {"g": g, "c": c, "made": []}


func _enemy(rig: Dictionary, pos: Vector3, outcome := "arrest") -> Liftable:
	var e := Liftable.new()
	e.outcome = outcome
	e.position = pos
	rig.c.hittables.append(e)
	rig.made.append(e)
	return e


func _done(rig: Dictionary) -> void:
	for e in rig.made:
		if is_instance_valid(e):
			e.free()
	rig.c.free()


func _gust(rig: Dictionary, forward := Vector3(0, 0, 1)) -> int:
	return rig.c.fan_gust(Vector3.ZERO, forward, 6.0, 35.0, 6.0, 1.6)


func test_the_weapon_is_a_melee_fan() -> void:
	var w := Weapons.of("quat_ba_tieu")
	check(Weapons.DATA.has("quat_ba_tieu") and Weapons.is_melee("quat_ba_tieu"), "melee weapon")
	near(float(w.reach), 6.0, "reaches 6 m")
	near(float(w.arc), 70.0, "cone of 70 degrees")
	near(float(w.lift), 6.0, "lifts 6 m")
	near(float(w.air_time), 1.6, "for 1.6 s")
	check(Items.has("quat_ba_tieu") and str(Items.DATA.quat_ba_tieu.kind) == "tool", "an item in the bag table")
	check(not bool(Items.DATA.quat_ba_tieu.get("sellable", true)), "not for sale")
	check("quat_ba_tieu" in Tools.CYCLE and "quat_ba_tieu" in Tools.BAG_TOOLS, "in the held-tool cycle")
	check(Tools.name_of("quat_ba_tieu") == "Quạt Ba Tiêu", "named")


func test_the_leaf_fan_mesh() -> void:
	var n := WeaponMeshes.quat_ba_tieu()
	check(n is Node3D and n.name == "QuatBaTieu", "a node")
	var meshes := 0
	var top := 0.0
	var wide := 0.0
	for c in n.get_children():
		if c is MeshInstance3D:
			meshes += 1
			var bb: AABB = (c as MeshInstance3D).mesh.get_aabb()
			top = maxf(top, bb.end.y)
			wide = maxf(wide, bb.size.x)
	check(meshes >= 2, "a stalk and a leaf")
	check(top >= 0.8, "a big fan, near a metre long (%.2f)" % top)
	check(wide >= 0.4, "and broad (%.2f)" % wide)
	n.free()


func test_the_service_puts_the_fan_in_the_bag_once() -> void:
	var inv := Inventory.new()
	var s = LocalService.new().setup(CoreState.new(), inv)
	var ev: Array = ChestActions.unlock_events("weapon_quat_ba_tieu", "Quạt Ba Tiêu")
	var kinds: Array = []
	for e in ev:
		kinds.append(str(e.type))
	check("unlock" in kinds and "grant" in kinds and "toast" in kinds, "unlock, grant, toast (%s)" % str(kinds))
	s.apply(ev)
	check(inv.count("quat_ba_tieu") == 1, "one fan in the bag")
	check((s.state.get_at("profile/unlocks") as Array).has("weapon_quat_ba_tieu"), "unlock recorded")
	var learnt: Array = ev.filter(func(e): return str(e.type) == "toast")
	check(learnt.size() == 1 and bool(learnt[0].get("big", false)), "the unlock toast is a priority one")
	var other: Array = ChestActions.unlock_events("skill_dinh_than", "Định thân pháp")
	for e in other:
		check(str(e.type) != "grant", "a skill unlock grants no item")


func test_gust_lifts_crooks_and_animals_in_the_cone() -> void:
	var r := _rig()
	var crook := _enemy(r, Vector3(0, 0, 4))
	var dog := _enemy(r, Vector3(1.0, 0, 3), "scare")
	var crab := _enemy(r, Vector3(-1.0, 0, 5), "catch")
	var killed: Array = []
	r.c.enemy_killed.connect(func(e): killed.append(e))
	check(_gust(r) == 3, "three lifted")
	check(crook.stun_calls == 1 and crook.state == int(EnemyScript.State.STUNNED), "the crook is dazed")
	for e in [dog, crab]:
		check(e.stun_calls == 0 and e.stagger_calls == 1 and e.state == int(EnemyScript.State.STAGGER), "an animal is staggered, never stunned")
		check(e.stagger_for > 1.6, "for a little longer than the flight (%.2f)" % e.stagger_for)
		check(e.outcome_calls == 0 and e.is_alive(), "nothing happens to it in the air")
	check(r.c.words.count("VÙUU!") == 1, "one VÙUU! for the whole gust (%s)" % str(r.c.words))
	check(killed.is_empty(), "nobody counted as beaten yet")
	var f: Node = r.c._finisher
	check(f != null and f._flights.size() == 3, "three flights registered")
	for fl in f._flights:
		near(float(fl.time), 1.6, "flight lasts 1.6 s")
		near(float(fl.peak), 6.0, "peaks at 6 m")
	f._step_fly(0.8)
	check(not crook.stars_on, "no stars while it flies")
	near(crook.visual.position.y, 6.0, "6 m up at the half-way point", 0.05)
	f._step_fly(0.4)
	check(crook.visual.position.y > 0.5 and crook.visual.position.y < 6.0, "coming down")
	f._step_fly(0.5)
	check(f._flights.is_empty(), "all landed after 1.6 s")
	near(crook.visual.position.length(), 0.0, "visual settled on the body")
	check(crook.position.is_equal_approx(Vector3(0, 0, 4)), "landed where it stood (no soft spot)")
	check(crook.stars_on, "the dazed stars are back after the fall")
	near(crook.state_time, 0.0, "the daze clock starts at the landing")
	for e in [dog, crab]:
		check(e.outcome_calls == 1 and not e.is_alive(), "an animal takes its own outcome when it lands")
	check(crook.outcome_calls == 0, "the crook does not")
	check(killed.size() == 2 and dog in killed and crab in killed, "the two animals count as beaten for the quests")
	check(crook.has_meta("xp_given") and dog.has_meta("xp_given"), "each gives its KN once")
	_done(r)


func test_an_animal_flies_by_its_model_and_gets_it_back() -> void:
	var r := _rig()
	var dog := Animal.new()
	dog.position = Vector3(0, 0, 3)
	r.c.hittables.append(dog)
	r.made.append(dog)
	check(_gust(r) == 1, "the dog is lifted")
	var f: Node = r.c._finisher
	check(f._flights.size() == 1, "its model is in flight (%d flights)" % f._flights.size())
	f._step_fly(0.8)
	near(dog.model.position.y, 0.35 + 6.0, "6 m above where the model sat", 0.05)
	f._step_fly(1.0)
	check(f._flights.is_empty(), "landed")
	check(dog.model.position.is_equal_approx(Vector3(0.1, 0.35, -0.2)), "the model is back at its own offset (%s)" % str(dog.model.position))
	near(dog.model.rotation.x, 0.0, "and upright")
	check(dog.staggered == 1 and dog.outcomes == 1, "staggered in the air, its outcome on landing")
	_done(r)


func test_gust_ignores_what_is_not_a_crook_or_an_animal() -> void:
	var r := _rig()
	var ghost := _enemy(r, Vector3(0, 0, 3), "unmask")
	var wisp := _enemy(r, Vector3(0.5, 0, 3), "release")
	var boss := _enemy(r, Vector3(0.2, 0, 4), "free")
	var bird := _enemy(r, Vector3(0, 0, 2), "scare")
	bird.cfg = {"fly": true}
	var bees := _enemy(r, Vector3(0, 0, 2.5), "disperse")
	var villager := _enemy(r, Vector3(0, 0, 3.5), "")
	check(_gust(r) == 0, "nothing lifted")
	for e in [ghost, wisp, boss, bird, bees, villager]:
		check(e.stun_calls == 0, "untouched")
	check(r.c._finisher == null or r.c._finisher._flights.is_empty(), "no flights")
	_done(r)


func test_the_guardian_is_left_alone() -> void:
	var r := _rig()
	var guard := _enemy(r, Vector3(0, 0, 3), "scare")
	guard.guardian = true
	var wolf := _enemy(r, Vector3(0.5, 0, 4), "scare")
	check(_gust(r) == 1 and guard.stagger_calls == 0 and wolf.stagger_calls == 1, "only the wolf, not the cave's guardian")
	_done(r)


func test_a_wall_between_stops_the_gust() -> void:
	var r := _rig()
	var behind_wall := _enemy(r, Vector3(0, 0, 4))
	var clear := _enemy(r, Vector3(0.5, 0, 5))
	r.c.walls.append(Vector3(0, 0, 4))
	check(_gust(r) == 1, "one lifted")
	check(behind_wall.stun_calls == 0 and clear.stun_calls == 1, "the crook behind the wall is left")
	_done(r)


func test_gust_respects_the_cone_and_the_reach() -> void:
	var r := _rig()
	var ahead := _enemy(r, Vector3(0, 0, 5.5))
	var beyond := _enemy(r, Vector3(0, 0, 8.0))
	var side := _enemy(r, Vector3(4.0, 0, 3.0)) # 53 degrees off
	var behind := _enemy(r, Vector3(0, 0, -3.0))
	var edge := _enemy(r, Vector3(2.0, 0, 4.0)) # 26.6 degrees: inside 35
	var high := _enemy(r, Vector3(0, 6.0, 3.0)) # one storey up
	check(_gust(r) == 2, "only the two inside the cone and the reach")
	check(ahead.stun_calls == 1 and edge.stun_calls == 1, "the right two")
	for e in [beyond, side, behind, high]:
		check(e.stun_calls == 0, "left standing")
	_done(r)


func test_gust_carries_a_crook_into_a_pond_that_way() -> void:
	var r := _rig()
	r.g.valley_dressing.water_from_x = 8.0
	var crook := _enemy(r, Vector3(3, 0, 0))
	check(r.c.fan_gust(Vector3.ZERO, Vector3(1, 0, 0), 6.0, 35.0, 6.0, 1.6) == 1, "lifted")
	check(crook.position.x > 7.5, "the logical body is already over by the water (%s)" % str(crook.position))
	var f: Node = r.c._finisher
	check(f._flights.size() == 1 and str(f._flights[0].kind) == "ao", "an arc into the pond")
	f._step_fly(2.0)
	check(crook.stars_on, "dazed on landing")
	_done(r)


func test_a_gust_that_hits_nothing_costs_no_lift() -> void:
	var r := _rig()
	check(_gust(r) == 0, "empty air")
	check(r.c._finisher == null or r.c._finisher._flights.is_empty(), "no flights")
	_done(r)


# ---- PlayerSkills: Q with the fan in hand is a gust, with its own rest time

class SwingGame:
	extends FakeGame
	var heading_angle := 0.0
	var equipped := "quat_ba_tieu"
	var toasts: Array = []

	func _toast(text: String, _b := false) -> void:
		toasts.append(text)

	func _stick_swing() -> void:
		pass


class SwingPlayer:
	extends RefCounted
	var global_position := Vector3.ZERO


func test_the_swing_is_a_gust_and_costs_stamina_and_rest() -> void:
	var g := SwingGame.new()
	g.player = SwingPlayer.new()
	var c := SwingCombat.new()
	c.game = g
	var stats := Stats.new()
	var ps: Node = PlayerSkillsScript.new()
	ps.setup(g, stats, SkillsScript.new(), c)
	var e := Liftable.new()
	e.position = Vector3(0, 0, 4)
	c.hittables.append(e)
	var lifted: int = ps.fan_swing()
	check(lifted == 1, "the swing lifts the crook (%d)" % lifted)
	check(stats.stamina < stats.max_stamina(), "it costs stamina")
	check(g.fx.whirls.size() >= 1, "the leaf whirl is thrown")
	var stamina: float = stats.stamina
	check(ps.fan_swing() == -1, "the next swing is too soon")
	near(stats.stamina, stamina, "a swing on rest costs nothing")
	ps._tick_fan(2.0)
	check(ps.fan_swing() == -1, "still resting after 2 s (cooldown 3.5 s)")
	ps._tick_fan(2.0)
	check(ps.fan_swing() >= 0, "swings again after the rest")
	e.free()
	ps.free()
	c.free()

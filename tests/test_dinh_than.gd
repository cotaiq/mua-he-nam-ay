extends "res://tests/TestCase.gd"
# Plan 4b M6: Định thân pháp (key Y, the cave's technique pages). Frozen and
# tied on the spot: the nearest crook within 8 m and 45 degrees in front.
# Villagers, friends and pets are never in Combat.hittables, and animals are
# skipped (only "arrest" crooks), so none of them can be tied.

const PlayerSkillsScript = preload("res://game/PlayerSkills.gd")
const CombatScript = preload("res://game/Combat.gd")
const CoreState = preload("res://game/core/CoreState.gd")
const Stats = preload("res://game/PlayerStats.gd")
const SkillsScript = preload("res://game/Skills.gd")
const HudIcons = preload("res://game/HudIcons.gd")
const CombatHUD = preload("res://game/CombatHUD.gd")
const Police = preload("res://game/life/village/Police.gd")


class FakeCombat:
	extends "res://game/Combat.gd"
	var words: Array = []
	var kn: Array = []

	func _float_text(_pos: Vector3, text: String, _color: Color, _size := 40) -> Label3D:
		words.append(text)
		return null

	func award_kn(h, _pos: Vector3) -> void:
		kn.append(h)


class FakePlayer:
	extends RefCounted
	var global_position := Vector3.ZERO


class FakeFx:
	extends RefCounted
	var rings: Array = []

	func ring(pos: Vector3, radius: float, color := Color.WHITE, _life := 0.5) -> void:
		rings.append({"pos": pos, "r": radius, "color": color})


class FakeGame:
	extends RefCounted
	var heading_angle := 0.0
	var player = FakePlayer.new()
	var core = CoreState.new()
	var fx = FakeFx.new()
	var toasts: Array = []
	var cam_shake := 0.0
	var police = null # a real Police (with its own game) in the arrest test

	func _toast(text: String, _big := false) -> void:
		toasts.append(text)


class FakeCrook:
	extends RefCounted
	var outcome := "arrest"
	var cfg := {}
	var global_position := Vector3.ZERO
	var alive := true
	var stunned := false
	var tied := false
	var order: Array = []

	func is_alive() -> bool:
		return alive and not stunned

	func stun() -> void:
		stunned = true
		order.append("stun")

	func tie() -> void:
		tied = true
		order.append("tie")


func _rig(unlocked := true) -> Dictionary:
	var g := FakeGame.new()
	if unlocked:
		g.core.data.profile.unlocks.append("skill_dinh_than")
	var c := FakeCombat.new()
	var stats := Stats.new()
	var ps: Node = PlayerSkillsScript.new()
	ps.setup(g, stats, SkillsScript.new(), c)
	return {"g": g, "c": c, "stats": stats, "ps": ps}


func _crook(rig: Dictionary, pos: Vector3, outcome := "arrest") -> FakeCrook:
	var k := FakeCrook.new()
	k.global_position = pos
	k.outcome = outcome
	rig.c.hittables.append(k)
	return k


func _free(rig: Dictionary) -> void:
	rig.ps.free()
	rig.c.free()


func test_locked_until_the_pages_are_learnt() -> void:
	var r := _rig(false)
	var k := _crook(r, Vector3(0, 0, 4))
	check(not r.ps.dinh_than_unlocked(), "not unlocked")
	check(r.ps.try_dinh_than() == "locked", "refused while locked")
	check(not k.stunned and not k.tied, "the crook is untouched")
	near(r.stats.stamina, r.stats.max_stamina(), "no stamina spent")
	near(r.ps.dinh_than_left, 0.0, "no cooldown started")
	check(r.g.toasts.size() == 1, "a hint is shown")
	_free(r)


func test_unlocked_ties_the_nearest_crook_in_front() -> void:
	var r := _rig()
	var far := _crook(r, Vector3(0.5, 0, 7))
	var near_k := _crook(r, Vector3(1, 0, 4))
	check(r.ps.dinh_than_unlocked(), "unlocked")
	var res: String = r.ps.try_dinh_than()
	check(res == "", "cast (%s)" % res)
	check(near_k.stunned and near_k.tied, "nearest crook stunned and tied")
	check(near_k.order == ["stun", "tie"], "stun first, then tie at once (%s)" % str(near_k.order))
	check(not far.stunned and not far.tied, "the further crook is left")
	near(r.stats.stamina, r.stats.max_stamina() - 30.0, "30 stamina")
	near(r.ps.dinh_than_left, 20.0, "20 s cooldown")
	check("ĐỨNG IM!" in r.c.words, "the word pops (%s)" % str(r.c.words))
	check(r.g.fx.rings.size() >= 1, "a ring under its feet")
	var col: Color = r.g.fx.rings[0].color
	check(col.r > 0.8 and col.g > 0.6 and col.b < 0.4, "the ring is gold (%s)" % str(col))
	_free(r)


func test_skips_villagers_animals_and_the_wrong_side() -> void:
	var r := _rig()
	var villager := _crook(r, Vector3(0, 0, 2), "")
	var dog := _crook(r, Vector3(0, 0, 3), "scare")
	var behind := _crook(r, Vector3(0, 0, -3))
	var side := _crook(r, Vector3(5, 0, 2)) # 68 degrees off the heading
	var too_far := _crook(r, Vector3(0, 0, 9))
	var down := _crook(r, Vector3(0, 0, 5))
	down.alive = false
	check(r.ps.try_dinh_than() == "no_target", "nobody valid in front")
	for k in [villager, dog, behind, side, too_far, down]:
		check(not k.stunned and not k.tied, "left alone")
	near(r.stats.stamina, r.stats.max_stamina(), "nothing spent when there is no target")
	near(r.ps.dinh_than_left, 0.0, "no cooldown when there is no target")
	var ok := _crook(r, Vector3(0, 0, 7.5))
	check(r.ps.try_dinh_than() == "", "a crook at 7.5 m works")
	check(ok.tied and not villager.stunned and not dog.stunned, "only the crook")
	_free(r)


func test_heading_decides_the_front() -> void:
	var r := _rig()
	r.g.heading_angle = PI * 0.5 # facing +X
	var k := _crook(r, Vector3(5, 0, 0.5))
	var other := _crook(r, Vector3(0.5, 0, 5))
	check(r.ps.try_dinh_than() == "", "cast facing +X")
	check(k.tied and not other.tied, "the crook in front, not the one at the side")
	_free(r)


func test_cooldown_blocks_the_second_cast() -> void:
	var r := _rig()
	var a := _crook(r, Vector3(0, 0, 4))
	var b := _crook(r, Vector3(0, 0, 5))
	check(r.ps.try_dinh_than() == "", "first cast")
	var stamina_after: float = r.stats.stamina
	check(r.ps.try_dinh_than() == "cooldown", "second cast is on cooldown")
	check(not b.tied, "the second crook is not touched")
	near(r.stats.stamina, stamina_after, "no second charge")
	near(r.ps.dinh_than_ratio(), 1.0, "the slot shows a full sweep")
	r.ps._tick_dinh_than(10.0)
	near(r.ps.dinh_than_ratio(), 0.5, "half-way")
	check(r.ps.try_dinh_than() == "cooldown", "still cooling")
	r.ps._tick_dinh_than(10.0)
	near(r.ps.dinh_than_ratio(), 0.0, "ready again")
	r.stats.stamina = r.stats.max_stamina()
	check(r.ps.try_dinh_than() == "", "castable again after 20 s")
	check(a.tied and b.tied, "both tied in the end")
	_free(r)


func test_too_tired_does_nothing() -> void:
	var r := _rig()
	var k := _crook(r, Vector3(0, 0, 4))
	r.stats.stamina = 10.0
	check(r.ps.try_dinh_than() == "tired", "10 stamina is not enough")
	check(not k.stunned, "untouched")
	near(r.ps.dinh_than_left, 0.0, "no cooldown for a failed cast")
	_free(r)


# ---- plan 4b final fix C2: the same arrest path as tying with E

class PoliceGame:
	extends RefCounted
	var valley_dressing = null
	var transit = null
	var world_terrain = null
	var traffic = null
	var service = FakeService.new()
	var scene_root := Node3D.new()
	var camera = null
	var cave = null
	var realism = null
	var player := Node3D.new()
	var toasts: Array = []

	func _ground_height(_x: float, _z: float, _ref := 0.0) -> float:
		return 0.0

	func _toast(t: String, _big := false) -> void:
		toasts.append(t)


class FakeService:
	extends RefCounted
	var paid: Array = []

	func request(action: String, params: Dictionary) -> void:
		paid.append([action, params])


# A crook that lives in the tree (Police and PlayerSkills both read its
# global_position) and behaves like Enemy.stun / tie / release_arrested.
class TreeCrook:
	extends Node3D
	var outcome := "arrest"
	var kind := "thief"
	var stolen := 9
	var cfg := {}
	var stunned := false
	var tied := false
	var released := 0

	func is_alive() -> bool:
		return not stunned

	func stun() -> void:
		stunned = true

	func tie() -> void:
		if stunned:
			tied = true

	func release_arrested() -> void:
		released += 1


func test_the_spell_sends_the_police_and_pays_once() -> void:
	var r := _rig()
	var pg := PoliceGame.new()
	var root: Node = Engine.get_main_loop().root
	root.add_child(pg.scene_root)
	root.add_child(pg.player)
	var pol := Police.new()
	pol.setup(pg)
	r.g.police = pol
	var k := TreeCrook.new()
	pg.scene_root.add_child(k)
	k.position = Vector3(0, 0, 4)
	r.c.hittables.append(k)
	check(r.ps.try_dinh_than() == "", "cast on a thief")
	check(k.stunned and k.tied, "stopped and tied")
	check(pol._jobs.size() == 1 and pol._jobs[0].enemy == k, "the officer is sent for it (%d jobs)" % pol._jobs.size())
	check(pg.toasts.has("Đã trói! Công an đang tới."), "the same toast as tying with E (%s)" % str(pg.toasts))
	check(r.c.kn.has(k), "its KN is given")
	# a second cast, an E next to it, or the same crook again: still one officer
	pol.arrest(k)
	check(pol._jobs.size() == 1, "never two officers for one crook")
	var t := 0.0
	while t < 240.0 and not pol._jobs.is_empty():
		pol._process(1.0 / 30.0)
		t += 1.0 / 30.0
	check(pol._jobs.is_empty(), "the officer led it away")
	check(k.released == 1, "the crook counts as gone once (%d)" % k.released)
	check(pg.service.paid.size() == 1 and pg.service.paid[0][0] == "arrest_reward", "the bounty is paid once (%s)" % str(pg.service.paid))
	if pg.service.paid.size() == 1:
		check(int(pg.service.paid[0][1].stolen) == 9, "with the stolen coins")
	pol._process(1.0)
	check(pg.service.paid.size() == 1, "and not again")
	k.free()
	pol.free()
	pg.scene_root.free()
	pg.player.free()
	_free(r)


func test_the_key_and_the_slot_exist() -> void:
	check(InputMap.has_action("act_dinh_than"), "act_dinh_than is in the input map")
	var keys := 0
	for e in InputMap.action_get_events("act_dinh_than"):
		if e is InputEventKey:
			keys += 1
			check((e as InputEventKey).physical_keycode == KEY_Y, "bound to Y (G is the shield)")
	check(keys == 1, "one key")
	for other in ["act_shield", "act_quake", "act_kick", "act_meditate", "act_parry", "act_dive", "act_kame", "act_attack"]:
		for e in InputMap.action_get_events(other):
			if e is InputEventKey:
				check((e as InputEventKey).physical_keycode != KEY_Y, "%s does not use Y" % other)
	check(HudIcons.has("dinh_than"), "the slot glyph exists")
	var found := false
	for s in CombatHUD.SLOTS:
		if s[1] == "dinh_than":
			found = true
			check(s[0] == "Y" and s[4] == "act_dinh_than" and HudIcons.has(s[3]), "hotbar slot row")
	check(found, "the skill bar has a Định thân slot")

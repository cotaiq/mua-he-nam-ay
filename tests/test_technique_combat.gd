extends "res://tests/TestCase.gd"

const Skills = preload("res://game/Skills.gd")
const PlayerSkills = preload("res://game/PlayerSkills.gd")
const Base = preload("res://tests/test_quat_wolf.gd")

class World:
	extends Node3D
	var stats = preload("res://game/PlayerStats.gd").new()
	var skills = Skills.new()
	var inventory = preload("res://game/life/shops/Inventory.gd").new()
	var scene_root: Node3D
	var player: CharacterBody3D
	var player_skills: Node
	var realism = null
	var audio = null
	var fx = null
	var valley_dressing = null
	var camera = null
	var fishing = null
	var home = null
	var cave = null
	var heading_angle := 0.0
	var cam_shake := 0.0
	var flying := false
	var roll_left := 0.0
	var roll_speed := 0.0
	const ROLL_TIME := 0.32
	var equipped := "tay_khong"
	func _ground_height(_x, _z, _ref = 0.0) -> float:
		return 0.0
	func _toast(_message, _urgent = false) -> void:
		pass

class Target:
	extends "res://game/Enemy.gd"
	# Actual HP/resistance/death code, without the expensive decorative model.
	func _build_visual() -> void:
		pass
	func _build_ring() -> void:
		ring = MeshInstance3D.new()
		add_child(ring)
	func _build_bar() -> void:
		pass
	func _ghost_out() -> void:
		pass
	func _unmask() -> void:
		pass
	func _drop_loot() -> void:
		pass

class KameWorld:
	extends "res://SceneRebuilder.gd"
	# Exercise the real beam/damage method without building the world/VFX twice.
	func _kame_vfx_spawn(_dir: Vector3, _charging := false) -> void:
		pass
	func _toast(_message: String, _urgent := false) -> void:
		pass

func _rig() -> Dictionary:
	var w := World.new()
	w.scene_root = w
	w.player = CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.position.y = 1.0
	w.player.add_child(shape)
	w.add_child(w.player)
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.5
	w.add_child(floor_body)
	var c = Base.FakeCombat.new()
	c.game = w
	c.stats = w.stats
	c.skills = w.skills
	w.add_child(c)
	w.player_skills = PlayerSkills.new()
	w.player_skills.setup(w, w.stats, w.skills, c)
	w.add_child(w.player_skills)
	for id in Skills.DEFS:
		w.skills.ranks[id] = 3
	w.stats.level = 20
	w.stats.chi = w.stats.max_chi()
	w.stats.stamina = w.stats.max_stamina()
	Engine.get_main_loop().root.add_child(w)
	for i in 4:
		await Engine.get_main_loop().physics_frame
		w.player.velocity = Vector3.DOWN
		w.player.move_and_slide()
	return {"w": w, "c": c, "ps": w.player_skills}

func _target(rig: Dictionary, pos: Vector3) -> Target:
	var enemy := Target.new()
	enemy.setup(rig.w, rig.c, "ghost", pos)
	enemy.set_physics_process(false)
	return enemy

func test_water_hits_and_kills_a_real_enemy_but_not_beside_or_behind() -> void:
	var r = await _rig()
	var enemy = _target(r, Vector3(0, 0, 4))
	var beside = _target(r, Vector3(5, 0, 4))
	var behind = _target(r, Vector3(0, 0, -3))
	r.ps._water_bridge()
	check(enemy.hp < enemy.max_hp, "Cầu Nước actually reduces monster HP")
	near(beside.hp, beside.max_hp, "outside beam width")
	near(behind.hp, behind.max_hp, "behind the cast")
	r.w.skills.cooldowns.clear()
	r.ps._water_bridge()
	check(not enemy.is_alive(), "repeated water casts defeat monster")
	r.w.free()

func test_water_cannot_damage_through_a_wall() -> void:
	var r = await _rig()
	var enemy = _target(r, Vector3(0, 0, 5))
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8, 4, 0.5)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector3(0, 1.5, 2.5)
	r.w.add_child(wall)
	await Engine.get_main_loop().physics_frame
	r.ps._water_bridge()
	near(enemy.hp, enemy.max_hp, "solid wall blocks skill damage as well as VFX")
	r.w.free()

func test_whirlwind_and_star_landing_damage_and_defeat_monsters() -> void:
	for technique in ["whirlwind", "star_leap"]:
		var r = await _rig()
		var enemy = _target(r, Vector3(0, 0, 1))
		if technique == "whirlwind":
			r.ps._whirlwind()
			for i in 12:
				r.ps._tick_whirl(0.5)
		else:
			for i in 3:
				r.ps._leap_pending = true
				r.ps._leap_air = 0.3
				r.ps._tick_leap(0.05)
		check(not enemy.is_alive(), "%s impact damages and defeats real monster" % technique)
		r.w.free()

func test_fireflies_collision_damages_real_monster() -> void:
	var r = await _rig()
	var enemy = _target(r, Vector3(0, 0, 3))
	r.ps._fireflies()
	for i in 200:
		r.ps._tick_fireflies(0.05)
	check(enemy.hp < enemy.max_hp, "swarm flight/impact signal actually applies damage")
	check(not enemy.is_alive(), "swarm defeats a monster")
	r.w.free()

func test_heal_and_shield_have_actual_support_effects() -> void:
	var r = await _rig()
	r.w.stats.hp = 30.0
	r.ps._heal_aura()
	r.ps._tick_heal(1.0)
	check(r.w.stats.hp > 30, "aura heals actual player HP")
	check(r.ps.dmg_buff > 1, "aura buffs actual damage")
	r.ps._shield()
	check(r.c.shield_left > 0 and r.c.shield_until > r.c.clock, "shield activates combat absorption")
	var hp: float = r.w.stats.hp
	var shield: float = r.c.shield_left
	r.c.hurt_player(20.0, Vector3(0, 0, 1), null, false)
	near(r.w.stats.hp, hp, "shield actually absorbs an enemy hit")
	check(r.c.shield_left < shield, "absorption consumes shield strength")
	r.w.free()

func test_charged_kame_reaches_real_beam_damage_and_defeat_signal() -> void:
	var r = await _rig()
	var enemy = _target(r, Vector3(0, 0, 6))
	var outside = _target(r, Vector3(8, 0, 6))
	var killed: Array = []
	r.c.enemy_killed.connect(func(e): killed.append(e))
	var scene := KameWorld.new()
	scene.heading_angle = 0.0
	scene.player = r.w.player
	scene.scene_root = r.w
	scene.combat = r.c
	r.ps.game = scene
	check(r.ps.release_kame(1.9), "holding/releasing K triggers Kame")
	check(not enemy.is_alive(), "charged Kame actually defeats monster")
	check(killed.has(enemy), "defeat is reported to enemy/quest systems")
	near(outside.hp, outside.max_hp, "Kame misses outside its width")
	scene.free()
	r.w.free()

func test_quake_and_kick_also_apply_real_damage() -> void:
	for technique in ["quake", "kick"]:
		var r = await _rig()
		var enemy = _target(r, Vector3(0, 0, 1))
		var far = _target(r, Vector3(0, 0, 20))
		if technique == "quake":
			r.ps._quake()
		else:
			r.ps._kick()
			r.ps._kick_land()
		check(enemy.hp < enemy.max_hp, "%s causes actual damage" % technique)
		near(far.hp, far.max_hp, "out-of-range monster is unaffected")
		r.w.free()

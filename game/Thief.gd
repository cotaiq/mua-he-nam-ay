extends "res://game/Enemy.gd"
# Kẻ móc túi (enemy zones pass, 2026-09-28): a pickpocket working the city's
# streets at night. It strolls, sidles up once it spots the player, snatches
# cfg.steal[0..1] xu on a hit and bolts. Lose it past 40 m and the money is
# gone. It is a person (one of CityLife's adult models, dressed dark).
# Plan 5 P2: when its Lì runs out it is dazed (outcome "arrest", Enemy.stun),
# sits down with stars round its head and waits to be tied up; the stolen
# coins come back through the arrest reward (CombatActions arrest_reward),
# which reads `stolen`. Untied for SubdueRules.STUN_TIME, it wakes and runs.
# Kẻ giả ma (ghost_crook, the man under an unmasked Ma sheet) uses this
# script too; it has no cfg.steal, so its snatch is only a shove.

const FLEE_GONE := 40.0 # m from the player: escaped with the money
const ADULTS := ["00003_Person_003", "00007_Person_007", "00009_Person_009", "00028_Person_039"]

var stolen := 0
var fleeing := false
var rig := {}


func _build_visual() -> void:
	var glb: String = ADULTS[rng.randi() % ADULTS.size()]
	var path := "res://assets/models/%s.glb" % glb
	if not ResourceLoader.exists(path) or game.realism == null or game.realism.characters == null:
		return
	visual = (load(path) as PackedScene).instantiate() as Node3D
	add_child(visual)
	var legs: Array = visual.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		return
	var outfit := {"npc": "thief", "scarf": false, "female": false, "shirt": Color("#26262b"), "sleeve": 1.0, "pants": Color("#1a1a1d"), "pants_len": 1.0}
	var body := legs[0].get_parent() as Node3D
	rig = game.realism.characters.build(body, false, 900 + rng.randi() % 100, outfit)
	body.set_meta("retargeted", true)


func _perform(a: Dictionary) -> void:
	if String(a.id) != "snatch" or fleeing:
		return
	if _reach_dist(_player_pos() - global_position) > float(a.range) + 0.4:
		return
	combat.hurt_player(float(a.dmg), global_position, self, true)
	if not cfg.has("steal"): # the ghost's crook only shoves
		return
	var inv = game.inventory
	var want: int = rng.randi_range(int(cfg.steal[0]), int(cfg.steal[1]))
	var take := mini(want, int(inv.coins)) if inv != null else 0
	if take > 0 and inv.spend_coins(take):
		stolen += take
		game._toast("Kẻ móc túi giật mất %d xu! Đuổi theo mau!" % take, true)
	fleeing = true
	_set_state(State.CHASE)


func take_hit(dmg: float, push_dir: Vector3, tags: Dictionary) -> float:
	var dealt := super.take_hit(dmg, push_dir, tags)
	if dealt > 0.0 and is_alive() and stolen == 0:
		fleeing = false # caught before it grabbed anything: it fights back
	return dealt


# Woke up untied: it runs for it (the flee branch below; gone past 40 m).
func recover() -> void:
	var was_dazed := state == State.STUNNED
	super.recover()
	if was_dazed:
		fleeing = true


func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	if not fleeing or not is_alive():
		super._physics_process(delta)
		_pose()
		return
	age += delta
	var away := global_position - _player_pos()
	away.y = 0.0
	if away.length() > FLEE_GONE:
		if stolen > 0:
			game._toast("Kẻ móc túi đã trốn mất cùng %d xu…" % stolen, true)
		stolen = 0
		if spawner != null:
			for s in spawner.slots: # its beat stays quiet for a while
				if s.enemy == self:
					s.ready_at = spawner._abs_minute() + spawner.RESPAWN_MINUTES
					s.enemy = null
			spawner.enemies.erase(self)
		despawn()
		return
	_move_toward(global_position + away.normalized() * 6.0, float(cfg.run) * 1.05, delta)
	_apply_motion(delta)
	_pose()
	_tick_bar(delta)


func _has_clip(clip: String) -> bool:
	var p: AnimationPlayer = rig.get("anim")
	return p != null and p.has_animation(clip)


func _pose() -> void:
	if rig.is_empty() or game.realism == null:
		return
	if state == State.STUNNED or state == State.TIED:
		game.realism.characters.play(rig, "Sitting_Idle" if _has_clip("Sitting_Idle") else "Idle", 1.0) # sat down, dazed
		return
	if not is_alive(): # led away by the police (release_arrested)
		game.realism.characters.play(rig, "Idle", 1.0)
		return
	var sp := Vector2(velocity.x, velocity.z).length()
	if state == State.WINDUP or state == State.ATTACK:
		game.realism.characters.play(rig, "Idle", 1.0)
	elif sp > 3.0:
		game.realism.characters.play(rig, "Sprint", sp / 6.0)
	elif sp > 0.2:
		game.realism.characters.play(rig, "Walk", sp / 1.3)
	else:
		game.realism.characters.play(rig, "Idle", 1.0)


# Sitting on the ground the rope loops go round its chest and arms lower down.
func _rope_heights() -> Array:
	if _has_clip("Sitting_Idle"):
		return [0.38, 0.70]
	return [0.85, 1.25]


func _update_visual(delta: float) -> void:
	pass # a person: no shrinking fade (base Enemy scales its visual down on defeat)

extends "res://game/mountain/Wolf.gd"
# Wave 4, Task 5: Sói đầu đàn, the guardian of Hang Dơi's big chamber (day
# and night). A big dark wolf with three moves, picked by
# WolfRules.alpha_move():
#   leap   crouch, then a leap slam onto where the player stood (AOE ring)
#   combo  three quick bites up close
#   howl   calls two wolves from the tunnel (never more than two alive)
# Below half HP it enters phase 2: faster, and its cooldowns shorten.
# It never leaves the chamber. WolfPack.gd pays out and records the defeat
# (3 real days before it is back).
# Plan 6 S8 (the story "Sói đầu đàn"): once the story is done the alpha is a
# friend (`friendly`). WolfPack.gd then spawns one out on the mountain now and
# then; it is not a target (it leaves Combat.hittables), never attacks and
# never takes a hit. It trots ahead along the footpath as a guide when the
# player walks it, else it keeps its distance and follows from afar.

var phase := 1
var arena := Vector3.ZERO
var summons: Array = []
var bite_left := 0
var leap_target := Vector3.ZERO
var noticed := false
var moves: Array = [] # moves started, in order (VerifyGame)
var friendly := false # the story's friend: no fight, see make_friendly()
var friend_goal := Vector3.INF # where WolfPack wants it to stand (INF: by the player)
var friend_leaving := false # walking away for good (its visit is over)

const FRIEND_KEEP := 8.0 # m: it will not come closer to the player than this
const FRIEND_WALK := 2.2
const FRIEND_TROT := 5.2


func _model_length() -> float:
	return 2.35


func _tint() -> Color:
	return Color(0.74, 0.72, 0.76) # darker than its pack, charcoal grey


func _build_visual() -> void:
	super._build_visual()
	arena = home
	role = "guard"
	_set_state(State.IDLE)


func is_guardian() -> bool:
	return true


# The story is done: this wolf is the child's friend. Out of the fight for good
# (Combat no longer lists it), so nothing can hurt it and it hurts nobody.
func make_friendly() -> void:
	friendly = true
	role = "friend"
	phase = 1
	ring.visible = false
	combat.unregister(self)
	_set_state(State.PATROL)


func take_hit(dmg: float, push_dir: Vector3, tags: Dictionary) -> float:
	if friendly:
		return 0.0
	var dealt := super.take_hit(dmg, push_dir * 0.3, tags)
	if phase == 1 and is_alive() and hp <= max_hp * 0.5:
		phase = 2
		game._toast("Sói đầu đàn nổi điên! Nó lao nhanh hơn!", true)
		stagger(0.8)
	return dealt


func alive_summons() -> int:
	summons = summons.filter(func(s): return is_instance_valid(s) and s.is_alive())
	return summons.size()


func _die() -> void:
	super._die()
	ring.visible = false


func _cool(id: String) -> void:
	var a := _attack(id)
	cooldowns[id] = float(a.get("cooldown", 3.0)) * (0.7 if phase == 2 else 1.0)


func _player_in_cave() -> bool:
	return game.cave != null and game.cave.inside(_player_pos(), 0.5)


func _brain(delta: float, to_player: Vector3, dist: float) -> void:
	if friendly:
		_friend_brain(delta, to_player, dist)
		return
	var player_ok: bool = not game.stats.dead
	var engaged: bool = player_ok and _player_in_cave() and dist < Rules.ALPHA_AGGRO + 6.0 and absf(to_player.y) < 6.0
	match role:
		"guard", "return":
			howling = 0.0
			var back := arena - global_position
			back.y = 0.0
			if back.length() > 0.8:
				_move_toward(arena, float(cfg.speed), delta)
			else:
				velocity.x = 0.0
				velocity.z = 0.0
				role = "guard"
			if engaged and dist < Rules.ALPHA_AGGRO or alerted:
				alerted = false
				if not noticed:
					noticed = true
					game._toast("Sói đầu đàn gầm gừ, nó canh giữ hang này!", true)
					if game.audio != null:
						game.audio.play_sfx("wolf_growl", self)
					cooldowns["leap"] = 2.5 # a growl and a few steps before the first leap
					cooldowns["combo"] = 1.0
				set_role("stalk")
		"stalk":
			howling = 0.0
			if not engaged:
				set_role("return")
				return
			var move := Rules.alpha_move(dist, cooldowns, hp / max_hp, alive_summons())
			if move != "":
				_begin(move)
				return
			var want := _in_arena(_player_pos())
			var speed := float(cfg.run) * (1.25 if phase == 2 else 1.0) if dist > 5.0 else float(cfg.speed) * 1.6
			if dist > 2.3:
				_move_toward(want, speed, delta)
			elif dist < 1.9:
				# too close for its long body: give ground, still facing the player
				_face(to_player, delta)
				var back_off := -Vector3(to_player.x, 0.0, to_player.z).normalized() * 1.0
				velocity.x = back_off.x
				velocity.z = back_off.z
			else:
				velocity.x = 0.0
				velocity.z = 0.0
				_face(to_player, delta)
		"leap":
			_leap(delta, to_player, dist, player_ok)
		"combo":
			_combo(delta, to_player, dist, player_ok)
		"howl":
			velocity.x = 0.0
			velocity.z = 0.0
			_face(to_player, delta)
			howling = 1.0 if role_time < Rules.HOWL_S - 0.3 else 0.0
			if role_time >= 0.9 and not bool(attack.get("_called", false)):
				attack["_called"] = true
				_call_pack()
			if role_time >= Rules.HOWL_S:
				set_role("stalk")
		"withdraw":
			var out := Vector3(-to_player.x, 0.0, -to_player.z)
			if dist > 5.5 or role_time > 1.3:
				set_role("stalk")
			elif out.length() > 0.01:
				var goal := _in_arena(global_position + out.normalized() * 3.0)
				var d := goal - global_position
				d.y = 0.0
				if d.length() < 0.5: # backed against the chamber's edge: sidestep instead
					d = out.normalized().cross(Vector3.UP)
				_move_toward(global_position + d.normalized() * 2.0, float(cfg.run) * 0.8, delta) # turns and lopes off
		"recover":
			velocity.x = move_toward(velocity.x, 0.0, delta * 20.0)
			velocity.z = move_toward(velocity.z, 0.0, delta * 20.0)
			_face(to_player, delta)
			if role_time > (0.5 if phase == 2 else 0.8):
				set_role("stalk")
		_:
			set_role("stalk")
	_hold_arena(delta)


# The friend: never a fight. It goes to friend_goal (WolfPack: the footpath ahead of the
# player, or a spot 16 m off), trotting when it is far from it, and otherwise stands and
# looks at the child. It does not come nearer than FRIEND_KEEP.
func _friend_brain(delta: float, to_player: Vector3, dist: float) -> void:
	howling = 0.0
	var goal := friend_goal
	if not goal.is_finite():
		goal = _player_pos()
	var to_goal := goal - global_position
	to_goal.y = 0.0
	if not friend_leaving and dist < FRIEND_KEEP:
		var back := Vector3(-to_player.x, 0.0, -to_player.z)
		if back.length() < 0.01:
			back = Vector3.RIGHT
		_move_toward(global_position + back.normalized() * 3.0, FRIEND_WALK, delta)
		return
	if to_goal.length() > 1.6:
		var far := to_goal.length() > 7.0 or friend_leaving
		_move_toward(goal, FRIEND_TROT if far else FRIEND_WALK, delta)
	else:
		velocity.x = 0.0
		velocity.z = 0.0
		_face(to_player, delta * 0.6)


func _begin(move: String) -> void:
	moves.append(move)
	attack = _attack(move)
	_cool(move)
	role = move
	role_time = 0.0
	lunge_phase = 0
	match move:
		"howl":
			_set_state(State.CHASE)
			game._toast("Sói đầu đàn tru lên gọi bầy!", true)
			if game.audio != null:
				game.audio.play_sfx("wolf_howl", self)
		_:
			_set_state(State.WINDUP)
	if move == "combo":
		bite_left = int(attack.get("bites", 3))


func _in_arena(p: Vector3) -> Vector3:
	var d := p - arena
	d.y = 0.0
	if d.length() > Rules.ALPHA_LEASH:
		d = d.normalized() * Rules.ALPHA_LEASH
	var q := arena + d
	q.y = global_position.y
	return q


func _hold_arena(delta: float) -> void:
	var d := global_position - arena
	d.y = 0.0
	if d.length() > Rules.ALPHA_LEASH + 1.0:
		global_position -= d.normalized() * delta * 4.0


func _leap(delta: float, to_player: Vector3, dist: float, player_ok: bool) -> void:
	var w: float = float(attack.get("windup", 0.7)) * (0.8 if phase == 2 else 1.0)
	var r: float = float(attack.get("aoe", 3.5))
	if lunge_phase == 0:
		velocity.x = 0.0
		velocity.z = 0.0
		_face(to_player, delta * 1.5)
		var pp := _player_pos()
		var short := Vector3(global_position.x - pp.x, 0.0, global_position.z - pp.z)
		# it lands just short of where the player stands, jaws first
		leap_target = _in_arena(pp + (short.normalized() * 1.7 if short.length() > 0.1 else Vector3.ZERO))
		# the telegraph ring grows where it is going to land
		var t := clampf(role_time / maxf(w, 0.01), 0.0, 1.0)
		ring.visible = true
		ring.global_position = Vector3(leap_target.x, _ground_y(leap_target.x, leap_target.z) + 0.03, leap_target.z)
		ring.scale = Vector3(r * (0.3 + 0.7 * t), 1.0, r * (0.3 + 0.7 * t))
		ring_mat.albedo_color.a = 0.15 + 0.35 * t
		if role_time >= w:
			lunge_phase = 1
			role_time = 0.0
			_set_state(State.ATTACK)
			var d := leap_target - global_position
			d.y = 0.0
			if d.length() > 0.01:
				rotation.y = atan2(d.x, d.z)
			var air := 0.72
			velocity = Vector3(d.x / air, 5.8, d.z / air)
			_clip("Gallop_Jump", 0.9)
		return
	if lunge_phase == 1 and role_time > 0.25 and (is_on_floor() or role_time > 1.3):
		lunge_phase = 2
		ring.visible = false
		velocity.x = 0.0
		velocity.z = 0.0
		game.cam_shake = maxf(game.cam_shake, 0.35)
		combat._spark(global_position + Vector3(0.0, 0.3, 0.0))
		if player_ok and dist <= r + 0.8: # measured from its middle; the ring is round its jaws' landing
			if combat.hurt_player(float(attack.dmg), global_position, self, true) > 0.0:
				bites_landed += 1
				if game.audio != null:
					game.audio.play_sfx("wolf_bite", self)
		set_role("recover")


func _combo(delta: float, to_player: Vector3, dist: float, player_ok: bool) -> void:
	_face(to_player, delta * 1.5)
	var w: float = float(attack.get("windup", 0.35))
	if lunge_phase == 0:
		velocity.x = 0.0
		velocity.z = 0.0
		_show_ring(clampf(role_time / maxf(w, 0.01), 0.0, 1.0))
		if role_time >= w:
			ring.visible = false
			lunge_phase = 1
			role_time = 0.42 # first bite at once
			_set_state(State.ATTACK)
		return
	# a step in with every bite
	var f := Vector3(sin(rotation.y), 0.0, cos(rotation.y))
	var step := 3.0 if dist > 2.3 else 0.0
	velocity.x = f.x * step
	velocity.z = f.z * step
	if role_time >= 0.42:
		role_time = 0.0
		if bite_left <= 0:
			set_role("withdraw") # spring back out of reach, to leap in again
			return
		bite_left -= 1
		_clip("Attack", 0.4)
		if player_ok and dist <= float(attack.range) + 0.3:
			if combat.hurt_player(float(attack.dmg), global_position, self, true) > 0.0:
				bites_landed += 1
				if game.audio != null:
					game.audio.play_sfx("wolf_bite", self)


# The summon howl: up to two wolves come running out of the tunnel's sides of
# the chamber and join a pack that circles the player with the alpha.
func _call_pack() -> void:
	if spawner == null or game.cave == null:
		return
	var n := Rules.summon_count(alive_summons())
	var c = game.cave
	var s_mid: float = (c.BIG_CHAMBER.x + c.BIG_CHAMBER.y) * 0.5
	var called: Array = []
	for i in n:
		var s: float = s_mid + (-7.0 if i % 2 == 0 else 7.0)
		var p: Vector3 = c.point_at(s, randf_range(-2.5, 2.5))
		var w = spawner.spawn("wolf", p + Vector3(0.0, 0.1, 0.0))
		summons.append(w)
		called.append(w)
	var pack_node = game.get("wolf_pack")
	if pack_node != null and not called.is_empty():
		pack_node.adopt_summons(self, called)

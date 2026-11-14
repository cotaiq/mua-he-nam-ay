extends "res://game/Enemy.gd"
# Wave 4, Task 5: a mountain wolf (Quaternius Wolf.glb). It keeps the Enemy
# base's hit, stagger, knockback, bar and motion code, but its moves come
# from its pack (game/mountain/WolfPack.gd), which sets `role`:
#   roam    trot about the den until someone comes near
#   howl    stop, raise the head and howl (the pack's opening)
#   circle  hold a slot on the ring 6-8 m round the player; snap if the
#           player walks right up to it
#   lunge   crouch (telegraph ring), then dash in from the flank and bite
#   flee    run away from the player
# Plan 5 P2: when its Lì runs out it is scared off (outcome "scare"): it
# turns tail and gallops away for Enemy.SCARE_TIME, then is gone; it stays
# DEAD (out of the fight) for the pack's count and the spawner's timer.
# The model hangs on a pivot (`body`) that is pitched and rolled to the
# ground under it and lowered onto it, so all four feet stand on the slope.

const Rules = preload("res://game/life/WolfRules.gd")

var body: Node3D
var skel: Skeleton3D
var howl_pose: HowlPose
var pack = null # the WolfPack pack record (Dictionary) this wolf belongs to
var role := "roam"
var role_time := 0.0
var slot_target := Vector3.ZERO
var lunge_done := false # set when a lunge (or the snap that ended it) is over
var lunge_phase := 0
var lunge_dir := Vector3.FORWARD
var flee_from := Vector3.ZERO
var alerted := false # hit or spotted while roaming: the pack wakes up
var dead_time := 0.0
var howling := 0.0 # howl pose weight target
var lunges := 0 # lunges started (VerifyGame)
var bites_landed := 0


# Head-up howl pose on top of whatever clip is playing: the neck and head
# bones pitch up about the body's side axis.
class HowlPose:
	extends SkeletonModifier3D
	var weight := 0.0
	var pivot: Node3D
	const BONES := ["Neck1", "Neck2", "Neck3", "Head"]
	const ANGLE := 0.95 # rad in total, nose to the sky

	func _process_modification_with_delta(_delta: float) -> void:
		var sk := get_skeleton()
		if sk == null or pivot == null or weight < 0.01:
			return
		var inv := sk.global_basis.inverse()
		var fwd := (inv * pivot.global_basis.z).normalized()
		var up := (inv * Vector3.UP).normalized()
		var axis := fwd.cross(up).normalized()
		if axis.length() < 0.5:
			return
		var share := ANGLE * weight / float(BONES.size())
		for bone_name in BONES:
			var b := sk.find_bone(bone_name)
			if b < 0:
				continue
			var parent := sk.get_bone_parent(b)
			var pb := Basis.IDENTITY if parent < 0 else sk.get_bone_global_pose(parent).basis.orthonormalized()
			var gb := sk.get_bone_global_pose(b).basis.orthonormalized()
			var want := Basis(axis, share) * gb
			sk.set_bone_pose_rotation(b, (pb.inverse() * want).get_rotation_quaternion())


func _model_length() -> float:
	return 1.55


func _tint() -> Color:
	return Color(1.3, 1.26, 1.2) # Wolf.glb's greys are near black: a grey-tan mountain wolf


func _build_visual() -> void:
	body = Node3D.new()
	body.name = "WolfBody"
	add_child(body)
	skel = game.realism.fauna.add_wolf(body, _model_length(), _tint(), 1.4) if game.realism != null else null
	_eye_shine_setup()
	if skel != null:
		howl_pose = HowlPose.new()
		howl_pose.name = "HowlPose"
		howl_pose.pivot = body
		skel.add_child(howl_pose)


# Eye-shine: a wolf's eyes throw back the moon and the torch (the tapetum
# behind the retina), so at night the pair glints green-gold out of the
# dark before the body reads. Only the Eyes_Black surface, only at night.
var _eye_mat: StandardMaterial3D = null


func _eye_shine_setup() -> void:
	if body == null:
		return
	for mi in body.find_children("", "MeshInstance3D", true, false):
		var mesh: Mesh = (mi as MeshInstance3D).mesh
		if mesh == null:
			continue
		for i in mesh.get_surface_count():
			if str(mesh.surface_get_name(i)) == "Eyes_Black":
				if _eye_mat == null:
					_eye_mat = StandardMaterial3D.new()
					_eye_mat.albedo_color = Color(0.05, 0.05, 0.04)
					_eye_mat.roughness = 0.15
					_eye_mat.emission_enabled = true
					_eye_mat.emission = Color(0.78, 0.9, 0.42)
					_eye_mat.emission_energy_multiplier = 0.0
				(mi as MeshInstance3D).set_surface_override_material(i, _eye_mat)


func _eye_shine_update() -> void:
	if _eye_mat == null or game.realism == null:
		return
	var alive := 1.0 if visible else 0.0 # still glinting as a scared wolf runs off
	var dark := float(game.realism.night_blend)
	var cave = game.get("cave")
	if cave != null and cave.ok and cave.flashlight_lit():
		dark = maxf(dark, float(cave.darkness)) # in Hang Dơi the torch lights them
	_eye_mat.emission_energy_multiplier = 3.5 * dark * alive


# Wolves carry their own height as the reference, so in Hang Dơi the ground
# is the tunnel floor, not the mountain above it.
func _ground_y(x: float, z: float) -> float:
	return game._ground_height(x, z, global_position.y + 0.6)


func set_role(r: String) -> void:
	if r == role:
		return
	if role == "lunge" and r != "recover":
		lunge_done = true
	role = r
	role_time = 0.0
	match r:
		"roam":
			_set_state(State.PATROL)
		"lunge", "bite":
			_set_state(State.WINDUP)
			lunge_phase = 0
		"recover":
			_set_state(State.RECOVER)
		_:
			_set_state(State.CHASE)


func start_lunge() -> void:
	lunge_done = false
	lunges += 1
	attack = _attack("lunge")
	set_role("lunge")


func _attack(id: String) -> Dictionary:
	for a in cfg.attacks:
		if a.id == id:
			return (a as Dictionary).duplicate()
	return {}


func _clip(key: String, seconds: float) -> void:
	if body != null and game.realism != null:
		game.realism.fauna.play_once(body, key, seconds)


func _die() -> void:
	super._die()
	howling = 0.0
	lunge_done = true
	# the "flee" role without set_role(), which would put it back in CHASE
	role = "flee"
	role_time = 0.0
	flee_from = _player_pos()
	_clip("Gallop", SCARE_TIME)


func despawn() -> void:
	if body != null and game.realism != null:
		game.realism.fauna.remove(body)
	super.despawn()


func take_hit(dmg: float, push_dir: Vector3, tags: Dictionary) -> float:
	var was_alive := is_alive()
	var dealt := super.take_hit(dmg, push_dir, tags)
	if was_alive and is_alive() and dealt > 0.0:
		alerted = true
		if game.audio != null:
			game.audio.play_sfx("wolf_yelp", self)
		if state == State.ALERT:
			_set_state(State.CHASE) # the pack, not the base class, decides what comes next
		if state != State.STAGGER and role in ["roam", "circle"]:
			_clip("Idle_HitReact_Left", 0.4)
	return dealt


func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	delta = _lod_delta(delta, role == "roam" and not alerted and state != State.DEAD) # Enemy's distance LOD
	if delta < 0.0:
		return
	age += delta
	state_time += delta
	role_time += delta
	for k in cooldowns.keys():
		cooldowns[k] = maxf(0.0, float(cooldowns[k]) - delta)
	var to_player := _player_pos() - global_position
	var dist := Vector2(to_player.x, to_player.z).length()
	if state == State.DEAD:
		dead_time += delta
		_defeated_tick(delta) # scared off: gallops to Enemy._flee_to, then hidden
	elif state == State.STAGGER:
		stagger_left -= delta
		if stagger_left <= 0.0:
			if role == "lunge":
				lunge_done = true
			role = "recover"
			role_time = 0.0
			_set_state(State.RECOVER)
	else:
		_brain(delta, to_player, dist)
	if not (state == State.ATTACK and role == "lunge"):
		_apply_motion(delta)
	_wolf_visual(delta)
	_wolf_bar(delta)


func _brain(delta: float, to_player: Vector3, dist: float) -> void:
	var player_ok: bool = not game.stats.dead
	match role:
		"roam":
			if Vector2(patrol_to.x - global_position.x, patrol_to.z - global_position.z).length() < 1.0 or state_time > 9.0:
				patrol_to = home + Vector3(rng.randf_range(-5, 5), 0, rng.randf_range(-5, 5))
				state_time = 0.0
			_move_toward(patrol_to, float(cfg.speed), delta)
			if player_ok and dist < float(cfg.sight):
				alerted = true
			if alerted and pack == null:
				set_role("circle") # a lone wolf (no pack) just comes for the player
		"howl":
			velocity.x = 0.0
			velocity.z = 0.0
			_face(to_player, delta)
			howling = 1.0 if role_time > 0.25 and role_time < Rules.HOWL_S - 0.3 else 0.0
		"circle":
			howling = 0.0
			if pack == null:
				slot_target = _player_pos()
			var d := slot_target - global_position
			d.y = 0.0
			if d.length() > 0.7:
				var speed := clampf(d.length() * 1.2, 1.2, float(cfg.run))
				_move_toward(slot_target, speed, delta)
			else:
				velocity.x = 0.0
				velocity.z = 0.0
				_face(to_player, delta)
			if player_ok and dist < 1.8 and float(cooldowns.get("bite", 0.0)) <= 0.0:
				attack = _attack("bite")
				set_role("bite")
		"bite":
			_face(to_player, delta)
			var w: float = attack.get("windup", 0.3)
			_show_ring(clampf(role_time / maxf(w, 0.01), 0.0, 1.0))
			if role_time >= w:
				ring.visible = false
				_clip("Attack", 0.6)
				if dist <= float(attack.range) + 0.4 and player_ok:
					if combat.hurt_player(float(attack.dmg), global_position, self, true) > 0.0:
						bites_landed += 1
						if game.audio != null:
							game.audio.play_sfx("wolf_bite", self)
				cooldowns["bite"] = float(attack.cooldown)
				set_role("recover")
		"lunge":
			_lunge(delta, to_player, dist, player_ok)
		"recover":
			velocity.x = move_toward(velocity.x, 0.0, delta * 20.0)
			velocity.z = move_toward(velocity.z, 0.0, delta * 20.0)
			_face(to_player, delta)
			if role_time > 0.55:
				lunge_done = true
				set_role("circle")
		"flee":
			howling = 0.0
			var away := global_position - flee_from
			away.y = 0.0
			if away.length() < 0.1:
				away = Vector3(1, 0, 0)
			_move_toward(global_position + away.normalized() * 6.0, float(cfg.run), delta)


func _lunge(delta: float, to_player: Vector3, dist: float, player_ok: bool) -> void:
	if lunge_phase == 0:
		# crouch and aim: the red ring grows under the wolf
		velocity.x = 0.0
		velocity.z = 0.0
		_face(to_player, delta * 1.5)
		var w: float = attack.get("windup", 0.45)
		_show_ring(clampf(role_time / maxf(w, 0.01), 0.0, 1.0))
		if role_time >= w:
			ring.visible = false
			lunge_phase = 1
			role_time = 0.0
			_set_state(State.ATTACK)
			var d := to_player
			d.y = 0.0
			lunge_dir = d.normalized() if d.length() > 0.01 else Vector3(sin(rotation.y), 0.0, cos(rotation.y))
			rotation.y = atan2(lunge_dir.x, lunge_dir.z)
			_clip("Attack", 0.7)
			attack["_hit"] = false
			attack["_run"] = clampf((dist - 0.9) / float(attack.dash) + 0.08, 0.15, 0.8) # ends at the player's feet
		return
	# the dash: straight along the aimed line, past the player if it missed
	if role_time < float(attack.get("_run", 0.6)):
		velocity.x = lunge_dir.x * float(attack.dash)
		velocity.z = lunge_dir.z * float(attack.dash)
		_apply_motion(delta)
		if dist < 1.5 and not bool(attack.get("_hit", false)) and player_ok:
			attack["_hit"] = true
			if combat.hurt_player(float(attack.dmg), global_position, self, true) > 0.0:
				bites_landed += 1
				if game.audio != null:
					game.audio.play_sfx("wolf_bite", self)
			velocity.x = 0.0
			velocity.z = 0.0
			set_role("recover") # bit: it springs off, back to the ring
	else:
		velocity.x = 0.0
		velocity.z = 0.0
		set_role("recover")


# The body pivot follows the ground: lowered onto it and tipped to its slope
# along and across the heading, so the paws stand on the hillside.
func _wolf_visual(delta: float) -> void:
	if body == null:
		return
	if howl_pose != null:
		howl_pose.weight = move_toward(howl_pose.weight, howling, delta * 2.5)
	_eye_shine_update()
	if not visible:
		return
	var p := global_position
	var f := Vector3(sin(rotation.y), 0.0, cos(rotation.y))
	var r := Vector3(f.z, 0.0, -f.x)
	var half := _model_length() * 0.36
	var g0 := _ground_y(p.x, p.z)
	var gf := _ground_y(p.x + f.x * half, p.z + f.z * half)
	var gb := _ground_y(p.x - f.x * half, p.z - f.z * half)
	var side := 0.22 * _model_length() / 1.55
	var gr := _ground_y(p.x + r.x * side, p.z + r.z * side)
	var gl := _ground_y(p.x - r.x * side, p.z - r.z * side)
	var pitch := 0.0
	var roll := 0.0
	var drop := 0.0
	if g0 > -1e6 and gf > -1e6 and gb > -1e6 and gr > -1e6 and gl > -1e6:
		pitch = clampf(-atan2(gf - gb, half * 2.0), -0.6, 0.6)
		roll = clampf(atan2(gr - gl, side * 2.0), -0.35, 0.35)
		var gap := g0 - p.y
		if gap > -0.4 and gap < 0.2:
			drop = gap # standing: put the pivot exactly on the ground
	var k := minf(1.0, delta * 10.0)
	body.rotation.x = lerp_angle(body.rotation.x, pitch, k)
	body.rotation.z = lerp_angle(body.rotation.z, roll, k)
	body.position.y = lerpf(body.position.y, drop, k)


func _wolf_bar(delta: float) -> void:
	_tick_bar(delta)

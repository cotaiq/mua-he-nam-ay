extends RefCounted
# The player's movement, one mode at a time (player controller split,
# 2026-09-28). This used to be SceneRebuilder._update_player, one 220-line
# function where climbing, rolling, flying, the pond, the sea and walking
# were tangled if/else branches. The state still lives on SceneRebuilder
# (flying, roll_left, climbing, activity... are read by the HUD, save,
# skills and VerifyGame), this class owns the per-frame logic:
#
#   mode()    which mode this frame is in, in priority order
#   update()  input -> intent (direction, speed), then the mode's step, then
#             the shared tail (world bounds, animation, body squash, arms)
#
# Adding a mode (a ladder, a boat...) is a new enum value, a line in mode()
# and a _step_* function, not another branch threaded through the rest.

enum Mode { BIKE, LOCKED, FAINTED, CLIMB, ROLL, FLY, POND_SWIM, SEA_SWIM, WALK }
const MODE_NAMES := ["bike", "locked", "fainted", "climb", "roll", "fly", "pond_swim", "sea_swim", "walk"]

var g # SceneRebuilder
var mode := Mode.WALK
var _stroke := 0.0


func _init(scene) -> void:
	g = scene


func mode_name() -> String:
	return MODE_NAMES[mode]


# This frame's mode. The bike is decided by g._bike_drive() itself (it moves
# the player when it owns them), so it is checked in update().
func mode_for(sea_deep: bool) -> int:
	if g.movement_locked:
		return Mode.LOCKED
	if g.stats != null and g.stats.dead:
		return Mode.FAINTED
	if not (g.climbing as Dictionary).is_empty():
		return Mode.CLIMB
	if float(g.roll_left) > 0.0:
		return Mode.ROLL
	if g.flying:
		return Mode.FLY
	if (g.activity as Dictionary).get("id") == "swim":
		return Mode.POND_SWIM
	if sea_deep:
		return Mode.SEA_SWIM
	return Mode.WALK


func update(delta: float) -> void:
	if g._bike_drive(delta):
		# riding still needs the outer world's soft bounds (square + deep
		# water push-back); the LoadGuard runs in _physics_process anyway
		mode = Mode.BIKE
		g._apply_world_bounds(delta)
		return
	var player: CharacterBody3D = g.player
	var p := player.position
	var sea_depth: float = g._sea_depth(p.x, p.z)
	var sea_deep: bool = not g.flying and sea_depth > g.SEA_SWIM_DEPTH and p.y < g._sea_surface(p.x, p.z) + 0.6
	g.sea_swimming = sea_deep and not g.movement_locked
	if sea_depth < g.SEA_SWIM_DEPTH * 0.8:
		g.sea_tired = false
	mode = mode_for(sea_deep)
	match mode:
		Mode.LOCKED, Mode.FAINTED:
			_settle(delta) # sleep fade / school seat / fainted: no input, just settle onto the ground
			return
		Mode.CLIMB:
			_step_climb(delta)
			return
	# ---- intent: where the stick points, how fast
	var intent := _intent(delta)
	var dir: Vector3 = intent.dir
	var moving: bool = intent.moving
	var sprint: bool = intent.sprint
	var ground: float = g._walk_ground(p.x, p.z, p.y)
	if sea_depth > g.SEA_SWIM_DEPTH:
		ground = maxf(ground, g._sea_level() - g.SEA_SWIM_FLOAT) # a flight over the sea lands in it, swimming
	if mode == Mode.ROLL:
		_step_roll(delta, p.y)
	else:
		# Bước Nhảy Sao: mid-leap the flight is ballistic — input turns neither
		# the heading nor the horizontal velocity (gravity still applies).
		var leaping: bool = g.player_skills != null and g.player_skills.leaping()
		if g.cam_angle == "first":
			g.heading_angle = g.cam_yaw
		elif moving and not leaping:
			dir = dir.normalized()
			g.heading_angle = atan2(dir.x, dir.z)
		var aim_src = g.aim_source()
		if aim_src != null:
			aim_src.steer_body(moving, dir) # the bow / marker up: side-on standing, backward walking
		if not leaping:
			var push: Vector3 = intent.push
			player.velocity.x = dir.x * float(intent.speed) + push.x
			player.velocity.z = dir.z * float(intent.speed) + push.z
		match mode:
			Mode.FLY:
				_step_fly(delta, ground, moving, bool(intent.fly_boost))
			Mode.POND_SWIM:
				_step_pond(delta)
			Mode.SEA_SWIM:
				_step_sea(delta, moving)
			_:
				_step_walk(delta, ground)
		_turn_body(delta)
	g._apply_world_bounds(delta)
	_animate(delta, moving, sprint)


# ------------------------------------------------------------ intent
func _intent(delta: float) -> Dictionary:
	var right := preload("res://game/MovementInput.gd").axis("move_left", "move_right")
	var forward := preload("res://game/MovementInput.gd").axis("move_back", "move_forward")
	var len := Vector2(right, forward).length()
	if len > 1.0:
		right /= len
		forward /= len
	var act: Dictionary = g.activity
	if act.get("id") == "dog": # the dog on its lead pulls ahead
		forward += 1.0
		right *= 1.35
	var cy: float = g.cam_yaw
	var dir := Vector3(-cos(cy) * right + sin(cy) * forward, 0.0, sin(cy) * right + cos(cy) * forward)
	var push := Vector3.ZERO
	if float(g.kame_charge) > 0.0 or float(g.kame_beam_left) > 0.0 or float(g.kame_pose_left) > 0.0:
		# feet planted for the whole charge and push (Kame_Push)
		dir = Vector3.ZERO
		# the cast keeps the child's own heading (the beam goes where he
		# faces, not where the camera looks) so it stays lined up with
		# _fire_kame's damage
		if float(g.kame_charge) <= 0.0:
			# the recoil: the beam shoves the child back a step, easing off;
			# added to the velocity so the heading doesn't turn round
			var since: float = g.KAME_POSE_TIME - float(g.kame_pose_left)
			if since < g.KAME_RECOIL_TIME:
				var h: float = g.heading_angle
				push = -Vector3(sin(h), 0.0, cos(h)) * g.KAME_RECOIL_SPEED * (1.0 - since / g.KAME_RECOIL_TIME)
	if g.player_skills != null and float(g.player_skills.cast_lock) > 0.0:
		dir = Vector3.ZERO # a skill's cast pose (SkillPoses): feet planted
	var moving := dir.length() > 0.05
	# in flight Shift is a small boost paid by flight_tick, not the ground sprint drain
	var fly_boost: bool = g.flying and moving and Input.is_action_pressed("move_run")
	var sprint: bool = not g.flying and Input.is_action_pressed("move_run") and (g.player_skills == null or g.player_skills.sprint_ok(delta, moving))
	var speed: float = g.WALK_SPEED
	if act.get("id") == "dog":
		speed = g.DOG_WALK_SPEED
	elif g.flying:
		speed = g.FLY_SPEED * (g.skills.FLIGHT_BOOST_SPEED if fly_boost else 1.0)
	elif mode == Mode.SEA_SWIM:
		speed = g.SEA_SWIM_SPRINT if sprint else g.SEA_SWIM_SPEED
	elif sprint or act.get("id") == "bees":
		speed = g.RUN_SPEED
	if g.rat_hunt != null and act.get("id") == "rats":
		speed = g.rat_hunt.move_speed(speed) # Z creeps; held still under a basket slam
	return {"dir": dir, "moving": moving, "sprint": sprint, "fly_boost": fly_boost, "speed": speed, "push": push}


# ------------------------------------------------------------ modes
func _settle(delta: float) -> void:
	var player: CharacterBody3D = g.player
	if player.is_on_floor():
		player.velocity.x = 0.0
		player.velocity.z = 0.0
		player.velocity.y = -0.5
	else:
		player.velocity.x = move_toward(player.velocity.x, 0.0, delta * 10.0)
		player.velocity.z = move_toward(player.velocity.z, 0.0, delta * 10.0)
		player.velocity.y -= g.GRAVITY * delta
	player.move_and_slide()


func _step_climb(delta: float) -> void:
	var climbing: Dictionary = g.climbing
	var tree: Dictionary = climbing.tree
	var c_right := preload("res://game/MovementInput.gd").axis("move_left", "move_right")
	var c_forward := preload("res://game/MovementInput.gd").axis("move_back", "move_forward")
	climbing.angle += c_right * delta * 1.9
	var climb := (2.5 if Input.is_action_pressed("move_jump") else 0.0) + (-2.7 if Input.is_action_pressed("act_dive") else 0.0) - c_forward * 2.1
	var rate: float = g.player_skills.climb_speed() if g.player_skills != null else 1.0
	climbing.height = clampf(float(climbing.height) + climb * delta * rate, 1.05, float(tree.crownY) - 0.45)
	if tree.kind != "bamboo" and g.player_skills != null and not g.player_skills.climb_tick(delta):
		g._toast("Mỏi tay quá — tụt xuống!")
		g._drop_from_tree()
		return
	var r := 0.55 * (0.7 if tree.kind == "palm" else 1.0)
	g.player.position = Vector3(float(tree.x) + sin(float(climbing.angle)) * r, float(tree.ground) + float(climbing.height), float(tree.z) + cos(float(climbing.angle)) * r)
	g.heading_angle = float(climbing.angle)
	if g.player_visual != null:
		g.player_visual.rotation = Vector3(0.0, float(g.heading_angle), 0.0)
	var busy := absf(climb) > 0.05 or absf(c_right) > 0.05
	g._animate_character(g.player_rig, g.elapsed, busy)
	if g.realism != null:
		g.realism.animate(g.player_rig, "Crouch_Fwd" if busy else "Crouch_Idle")
	if float(climbing.height) > float(tree.crownY) - 0.85 and not g.climb_done:
		g.climb_done = true
		g._toast("Nhìn cả làng từ trên tán cây!")


# The dash / flying-kick somersault: a fixed-speed hop along the heading.
func _step_roll(delta: float, ref_y: float) -> void:
	var player: CharacterBody3D = g.player
	g.roll_left = float(g.roll_left) - delta
	var t: float = 1.0 - maxf(0.0, float(g.roll_left)) / g.ROLL_TIME
	var h: float = g.heading_angle
	player.velocity = Vector3(sin(h) * float(g.roll_speed), 0.0, cos(h) * float(g.roll_speed))
	player.move_and_slide()
	var pivot := 0.9 * (1.0 - 0.2 * sin(t * PI))
	var roll_ground: float = g._walk_ground(player.position.x, player.position.z, ref_y)
	player.position.y = roll_ground + pivot * (1.0 - cos(t * PI * 2.0))
	g.player_visual.quaternion = Quaternion(Vector3.UP, h) * Quaternion(Vector3.RIGHT, t * TAU)
	if float(g.roll_left) <= 0.0:
		g.player_visual.rotation = Vector3(0.0, h, 0.0)


func _step_fly(delta: float, ground: float, moving: bool, fly_boost: bool) -> void:
	var player: CharacterBody3D = g.player
	var rising := Input.is_action_pressed("move_jump")
	var diving: bool = Input.is_action_pressed("act_dive")
	g.fly_idle = 0.0 if (rising or diving or moving) else float(g.fly_idle) + delta
	var tired := false
	if g.player_skills != null and not g.player_skills.flight_tick(delta, rising, fly_boost):
		# out of stamina: no more climbing, glide down gently to land
		tired = true
		rising = false
		if not g._stamina_fall_toasted:
			g._toast("Mệt quá, phải hạ cánh!")
			g._stamina_fall_toasted = true
	var skill_dive: bool = g.player_skills != null and g.player_skills.diving
	if skill_dive:
		diving = true
	var lift := 5.0 if rising and not diving else (-4.8 if diving else (-2.6 if tired else (0.0 if float(g.fly_idle) < 0.45 else -2.2)))
	if skill_dive:
		lift = -18.0
	g.fall_speed = lerpf(float(g.fall_speed), lift, minf(1.0, delta * 5.0))
	player.velocity.y = g.fall_speed
	player.move_and_slide()
	if player.position.y <= ground + 0.42 and float(g.fall_speed) < 0.0:
		player.position.y = ground
		g._land_from_flight()
	elif player.position.y > ground + g.FLY_CEILING:
		player.position.y = ground + g.FLY_CEILING
	var flap := sin(float(g.elapsed) * (13.0 if rising else 8.0)) * (40.0 if rising else 30.0)
	if g.wing_l:
		g.wing_l.rotation_degrees.z = -16.0 - flap
	if g.wing_r:
		g.wing_r.rotation_degrees.z = 16.0 + flap
	if g.audio != null:
		g.audio.play_loop("player_glide", "wings_glide_loop", player, -6.0)


# The village pond ("Bơi ở ao", an activity): a fixed water line.
func _step_pond(delta: float) -> void:
	var player: CharacterBody3D = g.player
	player.velocity.y = 0.0
	player.move_and_slide()
	player.position.y = -0.22 + sin(float(g.elapsed) * 3.0) * 0.08
	if g.audio != null and fmod(float(g.elapsed), 0.5) < delta:
		g.audio.play_sfx("swim_stroke", player)


# The sea: head above the surface, a slow bob, stamina drains while
# stroking; at zero the swimmer is carried ashore (SceneRebuilder._world_bounds)
# until they stand up in the shallows.
func _step_sea(delta: float, moving: bool) -> void:
	var player: CharacterBody3D = g.player
	player.velocity.y = 0.0
	player.move_and_slide()
	var want: float = g._sea_surface(player.position.x, player.position.z) - g.SEA_SWIM_FLOAT
	player.position.y = lerpf(player.position.y, want, minf(1.0, delta * 6.0)) # rides the swell
	if g.stats != null and moving and not g.sea_tired:
		g.stats.drain_stamina(g.SEA_SWIM_DRAIN, delta)
		if g.stats.stamina <= 0.0:
			g.sea_tired = true
			g._toast("Đuối sức rồi — sóng đưa bạn vào bờ!", true)
	_stroke -= delta
	if moving and _stroke <= 0.0:
		_stroke = 0.55
		if g.audio != null:
			g.audio.play_sfx("swim_stroke", player)
		if g.fx != null:
			g.fx.splash(player.global_position + Vector3(0.0, g.SEA_SWIM_FLOAT, 0.0), 0.6)


func _step_walk(delta: float, ground: float) -> void:
	var player: CharacterBody3D = g.player
	if player.is_on_floor():
		if not g.prev_on_floor:
			g.land_impact = minf(1.0, absf(float(g.prev_fall_speed)) / 10.0)
			if g.fx != null and float(g.land_impact) > 0.25:
				g.fx.dust(player.global_position, g.land_impact)
			g.land_squash = 0.2
			g.fov_punch = minf(10.0, float(g.fov_punch) + 2.0 + float(g.land_impact) * 4.0)
			if g.audio != null and absf(float(g.prev_fall_speed)) > 1.0:
				g.audio.play_sfx("land", player)
		if player.velocity.y <= 0.0: # keep a jump / Bước Nhảy Sao impulse set this frame
			player.velocity.y = -0.5
	else:
		player.velocity.y -= g.GRAVITY * delta
	g.prev_fall_speed = player.velocity.y if not player.is_on_floor() else 0.0
	g.prev_on_floor = player.is_on_floor()
	var pre_h := Vector3(player.velocity.x, 0.0, player.velocity.z)
	player.move_and_slide()
	if g.prev_on_floor and player.is_on_wall() and pre_h.length() > 0.6:
		g._try_step_up(pre_h, delta)
	if player.position.y < ground - 4.0:
		player.position.y = ground
	_bump_people()
	_unstick(delta, pre_h)


# ------------------------------------------------------------ stuck
# Some props leave pockets a child can squeeze into but not out of (a lamp
# post, fence posts and shrub boxes in a flower bed). Pushing the stick for
# STUCK_TIME without getting anywhere, while at least 6 of 8 ways out are
# blocked (a plain wall blocks about 3), puts the child back on the latest
# spot it walked over freely.
const STUCK_TIME := 1.2
const STUCK_PROBE := 0.35 # m: how far each of the 8 test moves reaches
var _safe: Array[Vector3] = []
var _stuck_t := 0.0
var _last_pos := Vector3.INF


func _unstick(delta: float, wanted: Vector3) -> void:
	var player: CharacterBody3D = g.player
	var p := player.global_position
	var moved := 1.0 if _last_pos == Vector3.INF else Vector2(p.x - _last_pos.x, p.z - _last_pos.z).length()
	_last_pos = p
	if moved > 8.0:
		_safe.clear() # a teleport (quick travel, a bus, a test): the spots behind are not "just back there"
	# held by the LoadGuard over a cell still loading: waiting, not stuck
	var ws = g.get("world_streamer")
	var wt = g.get("world_terrain")
	if ws != null and wt != null and wt.covers(p.x, p.z) and not ws.is_ready_at(p.x, p.z):
		_stuck_t = 0.0
		return
	var speed := wanted.length()
	if speed > 0.6 and moved < speed * delta * 0.15 and not g.movement_locked:
		_stuck_t += delta
	else:
		_stuck_t = maxf(0.0, _stuck_t - delta * 2.0)
		if player.is_on_floor() and speed > 0.6 and moved > speed * delta * 0.6 and (_safe.is_empty() or p.distance_to(_safe[_safe.size() - 1]) > 0.8):
			_safe.append(p)
			if _safe.size() > 24:
				_safe.pop_front()
	if _stuck_t < STUCK_TIME:
		return
	_stuck_t = 0.0
	if trapped_ways(player) < 6:
		return # just leaning on a wall
	for i in range(_safe.size() - 1, -1, -1):
		if _safe[i].distance_to(p) > 1.5 and _safe[i].distance_to(p) < 30.0:
			player.global_position = _safe[i] + Vector3(0.0, 0.1, 0.0)
			player.velocity = Vector3.ZERO
			_last_pos = Vector3.INF
			if g.has_method("notify_teleport"):
				g.notify_teleport()
			if g.has_method("_toast"):
				g._toast("Thoát khỏi chỗ kẹt")
			return


# How many of 8 short moves (along the ground) the body can't make from here.
static func trapped_ways(player: CharacterBody3D) -> int:
	var blocked := 0
	for k in 8:
		var a := TAU * float(k) / 8.0
		var motion := Vector3(sin(a), 0.0, cos(a)) * STUCK_PROBE + Vector3(0.0, 0.05, 0.0)
		if player.test_move(player.global_transform, motion):
			blocked += 1
	return blocked


# ------------------------------------------------------------ crowding
# People have no physics hulls: the city walkers get one (CityLife's
# AnimatableBody on the vehicle layer) but the village's, the station crowds'
# and the friends' bodies are bare nodes — the child used to walk straight
# through them. On foot the child instead gets a gentle shoulder nudge out of
# anyone within arm's reach: a nudge, not a wall, so people can never trap the
# child, and a body that's hidden (indoors, boarded a train) or invisible is
# skipped. NPC↔NPC spacing is their own business (NpcLife._avoid).
const BUMP_R := 0.55 # m: the child and an adult, shoulders together
const BUMP_DY := 1.8 # m: another floor doesn't count

func _bump_people() -> void:
	var player: CharacterBody3D = g.player
	for person in g.people: # the village's walkers, riders and wanderers
		_bump_node(player, person)
	var rw = g.get("railway")
	if rw != null:
		for st: Dictionary in rw.stations:
			for pp: Dictionary in st.get("people", []):
				_bump_node(player, pp.get("node"))
		for tr: Dictionary in rw.trains:
			for car: Dictionary in tr.get("cars", []):
				for pp: Dictionary in car.get("people", []):
					_bump_node(player, pp.get("node"))
	var fb = g.get("football")
	if fb != null:
		for k: Dictionary in fb.kids:
			_bump_node(player, k.get("node"))
	var fr = g.get("friends")
	if fr != null:
		for k: Dictionary in fr.kids:
			_bump_node(player, k.get("node"))


func _bump_node(player: CharacterBody3D, n) -> void:
	if not (n is Node3D) or not n.visible:
		return
	var p: Vector3 = player.global_position
	var q: Vector3 = n.global_position
	var dy: float = q.y - p.y
	if dy < -1.0 or dy > BUMP_DY:
		return
	var dx: float = p.x - q.x
	var dz: float = p.z - q.z
	var d2 := dx * dx + dz * dz
	if d2 >= BUMP_R * BUMP_R:
		return
	if d2 < 1e-6: # dead-on overlap: pick any way out, full push
		player.global_position += Vector3(BUMP_R, 0.0, 0.0)
		return
	var d := sqrt(d2)
	player.global_position += Vector3(dx / d * (BUMP_R - d), 0.0, dz / d * (BUMP_R - d))


func _turn_body(delta: float) -> void:
	var vis: Node3D = g.player_visual
	if vis == null:
		return
	var pitch := 12.0 if g.flying else 0.0
	vis.rotation = Vector3(deg_to_rad(pitch), lerp_angle(vis.rotation.y, float(g.heading_angle), minf(1.0, delta * 12.0)), 0.0)


# ------------------------------------------------------------ the shared tail
func _animate(delta: float, moving: bool, sprint: bool) -> void:
	var rig: Dictionary = g.player_rig
	var vis: Node3D = g.player_visual
	g._animate_character(rig, g.elapsed, moving)
	if g.realism != null:
		var aim_src = g.aim_source()
		var backward: bool = moving and aim_src != null and aim_src.aiming() and aim_src.backpedal
		g.realism.animate(rig, g._player_anim(moving, sprint), -1.0 if backward else 1.0)
	if float(g.roll_left) > 0.0 and vis != null:
		var tuck: float = sin((1.0 - maxf(0.0, float(g.roll_left)) / g.ROLL_TIME) * PI)
		for leg in rig.get("legs", []):
			if leg != null:
				leg.rotation_degrees.x = -105.0 * tuck
		var side := 0
		for arm in rig.get("arms", []):
			if arm != null:
				arm.rotation_degrees = Vector3(-80.0 * tuck, 0.0, -22.0 if side else 22.0)
			side += 1
		vis.scale = Vector3(0.94 * (1.0 - 0.08 * tuck), 0.94 * (1.0 - 0.2 * tuck), 0.94 * (1.0 - 0.08 * tuck))
	elif float(g.land_squash) > 0.0 and vis != null:
		g.land_squash = float(g.land_squash) - delta
		var t := 1.0 - maxf(0.0, float(g.land_squash)) / 0.2
		var y := 0.88 + 0.12 * _ease_out_back(t)
		var xz := 1.0 / sqrt(y)
		vis.scale = Vector3(0.94 * xz, 0.94 * y, 0.94 * xz)
	elif vis != null and vis.scale.y != 0.94:
		vis.scale = Vector3(0.94, 0.94, 0.94)
	var arms: Array = rig.get("arms", [])
	if float(g.attack_left) > 0.0:
		g.attack_left = float(g.attack_left) - delta
		var t2: float = 1.0 - maxf(0.0, float(g.attack_left)) / g.ATTACK_TIME
		if arms.size() > 1 and arms[1] != null:
			arms[1].rotation_degrees = Vector3(-155.0 + t2 * 195.0, 0.0, -26.0)
	if float(g.kame_charge) > 0.0 or float(g.kame_beam_left) > 0.0 or float(g.kame_pose_left) > 0.0:
		if arms.size() > 1 and arms[0] != null and arms[1] != null:
			if float(g.kame_beam_left) > 0.0 or float(g.kame_pose_left) > 0.0:
				arms[0].rotation_degrees = Vector3(-95.0, 22.0, 0.0)
				arms[1].rotation_degrees = Vector3(-95.0, -22.0, 0.0)
			else:
				var cup := -40.0 - float(g.kame_charge) * 30.0
				arms[0].rotation_degrees = Vector3(cup, -32.0, 18.0)
				arms[1].rotation_degrees = Vector3(cup, 32.0, -18.0)


static func _ease_out_back(t: float) -> float:
	var c1 := 1.70158
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(t - 1.0, 3.0) + c1 * pow(t - 1.0, 2.0)

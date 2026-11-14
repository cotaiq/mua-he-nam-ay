extends RefCounted
# game/life/activities/paintball/PaintballBot.gd — one child on the paintball
# field (Cu Tí, Cái Hoa, Thằng Tèo for the red team, four village kids for
# the blue). Its body is a CharacterBody3D (layer BOT_LAYER) that walks the
# arena's navmesh paths with move_and_slide, so it climbs the tower stair and
# the manor's flights, stops at walls, props and the other children. The
# arena calls tick(dt) every physics frame and think() a few times a second.
# States:
#   MOVE   follow a path to `goal` (a spot's hiding place, the flag, the ring,
#          a carrier, a base); shoots on the run at a close foe in the open
#   HOLD   in cover: crouched behind a low wall, or stepped back from a window
#          / the edge of a haystack or fence
#   PEEK   up / out: reaction delay, then a burst at the foe in sight; with
#          nobody in sight, a couple of balls at where the team last saw one
#   OUT    hit: hands up, walk off to the bench
#   WAIT   out in Giữ đồi, back in at the base after 5 s
#   END    the match is over: the winners cheer
# The arena answers the geometry and the team's knowledge: visible_foes (real
# sight lines), intel (where the team last saw each foe), pick_spot (cover
# that hides from the known foes and sees them), objective_for (the mode),
# nav_path.

enum S { MOVE, HOLD, PEEK, OUT, WAIT, END }

const JOG := 3.4
const SPRINT := 4.5
const CARRY := 2.4 # the flag is heavy and flaps: the carrier jogs
const OUT_WALK := 1.5
const EYE := 1.08
const CROUCH_EYE := 0.68
const RANGE := 36.0
const ACCEL := 18.0
const GRAVITY := 22.0
const BOT_LAYER := 1 << 21
const RAMP_LAYER := 1 << 12
const ARRIVE := 0.4
const STEP_UP := 0.38 # the highest step a bot walks up (the navmesh's climb is 0.35)

var arena
var id := ""
var team := 0
var name := ""
var role := "mid" # anchor | mid | flank_n | flank_s
var body: CharacterBody3D
var node: Node3D # the drawn child (a bare Node3D in tests), under the body
var anim: AnimationPlayer
var pos := Vector3.ZERO # the feet
var vel := Vector3.ZERO
var yaw := 0.0
var state := S.HOLD
var goal := Vector3.ZERO
var spot: Dictionary = {} # the cover being used (arena spot)
var foe: String = "" # the opponent being aimed at
var foe_at := Vector3.ZERO # the point of it in sight
var crouch := false
var rng := RandomNumberGenerator.new()
var stuck_events := 0 # for the checks
var shots_fired := 0

var path := PackedVector3Array()
var path_i := 0
var _path_goal := Vector3(INF, INF, INF)
var _path_t := 0.0
var _t := 0.0 # time in this state
var _hold_for := 1.0
var _react := 0.0
var _burst := 0
var _shot_cool := 0.0
var _track_t := 0.0 # aiming at the same foe this long (the aim settles)
var _track_id := ""
var _pressed := 0.0 # balls that whizzed past lately
var _stuck_clock := 0.0
var _stuck_ref := Vector3.ZERO
var _stuck_t := 0.0
var _clip := ""
var _spot_t := 0.0 # time at this spot
var _empty_peeks := 0
var _suppress_cool := 0.0
var _carry_flag := false
var _on_floor := false
var spot_shots := 0 # balls fired from this spot
var spot_hits := 0 # and how many broke on someone


func _init(a, bot_id: String, bot_team: int, display: String, seed: int) -> void:
	arena = a
	id = bot_id
	team = bot_team
	name = display
	rng.seed = seed


# The body: a capsule on its own layer, colliding with the world, the manor's
# stair ramps and the other children.
func make_body(parent: Node3D, at: Vector3) -> void:
	body = CharacterBody3D.new()
	body.name = "PaintBot_" + id
	body.collision_layer = BOT_LAYER
	body.collision_mask = 1 | RAMP_LAYER | BOT_LAYER
	body.floor_max_angle = deg_to_rad(42.0)
	body.floor_snap_length = 0.45
	body.safe_margin = 0.02
	body.max_slides = 5
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.24
	cap.height = 1.22
	cs.shape = cap
	cs.position = Vector3(0.0, 0.61, 0.0)
	body.add_child(cs)
	parent.add_child(body)
	body.global_position = at
	pos = at


func alive() -> bool:
	return state != S.OUT and state != S.WAIT


# Where the paint must hit: the body capsule's height (lower when crouched).
func height() -> float:
	return 0.85 if crouch else 1.3


func eye() -> Vector3:
	return pos + Vector3(0.0, CROUCH_EYE if crouch else EYE, 0.0)


# The eye it would have when it peeks from its spot (stood up at the spot's
# peek point).
func peek_eye() -> Vector3:
	if spot.is_empty():
		return pos + Vector3(0.0, EYE, 0.0)
	return (spot.p as Vector3) + Vector3(0.0, EYE, 0.0)


func set_state(s: int) -> void:
	state = s
	_t = 0.0


# --- the arena's calls ---------------------------------------------------------

func hit() -> void:
	crouch = false
	foe = ""
	spot = {}
	set_state(S.OUT)
	goal = arena.bench_point(id)
	_repath()
	if body != null:
		# walking off: nobody bumps into an eliminated child
		body.collision_layer = 0
		body.collision_mask = 1 | RAMP_LAYER


func respawn_at(p: Vector3) -> void:
	teleport(p)
	crouch = false
	spot = {}
	set_state(S.HOLD)
	_hold_for = 0.2
	if body != null:
		body.collision_layer = BOT_LAYER
		body.collision_mask = 1 | RAMP_LAYER | BOT_LAYER


func teleport(p: Vector3) -> void:
	pos = p
	vel = Vector3.ZERO
	if body != null:
		body.global_position = p
		body.velocity = Vector3.ZERO
	path = PackedVector3Array()


func end(won: bool) -> void:
	crouch = false
	set_state(S.END)
	_clip = ""
	if node != null:
		node.set_meta("won", won)


# A ball passed near (the arena tells): stay down a little longer.
func pressed() -> void:
	_pressed = 1.3


func carrying() -> bool:
	return arena.carrier() == id


func think() -> void:
	if state == S.OUT or state == S.WAIT or state == S.END:
		return
	var diff: Dictionary = arena.difficulty_for(team)
	var seen: Array = arena.visible_foes(self)
	var obj = arena.objective_for(self) # Vector3 to go to, or null: fight from cover
	if obj != null:
		_objective(obj, seen, diff)
		return
	if spot.is_empty() or arena.spot_bad(self, spot):
		_take_spot(arena.pick_spot(self))
		return
	match state:
		S.MOVE:
			# under fire in the open: dive for the nearest cover on the way
			if _pressed > 0.0 and not carrying():
				var near: Dictionary = arena.pick_spot(self, 6.0)
				if not near.is_empty() and near.id != spot.get("id", ""):
					_take_spot(near)
			elif not seen.is_empty():
				_set_foe(seen[0])
				# someone in the open, close enough: stop and shoot, then go on
				if not carrying() and float(seen[0].d) < 28.0 and _pressed <= 0.0:
					set_state(S.PEEK)
					goal = pos
					crouch = false
					_react = float(diff.reaction) * rng.randf_range(0.8, 1.2)
					_burst = int(diff.burst)
		S.HOLD:
			_spot_t += 0.25
			# a teammate has just called someone out: up early to have a look
			var called: bool = _t > 0.3 and _pressed <= 0.0 and arena.last_seen_near(self, 0.6) != null
			if not called and (_t < _hold_for or (_pressed > 0.0 and _t < _hold_for + 1.0)):
				return
			var from_peek: Array = arena.visible_foes(self, peek_eye())
			if called and from_peek.is_empty() and _t < _hold_for:
				return
			# a long duel going nowhere from here: move up (closer, another angle)
			if spot_shots >= 6 and spot_hits == 0 and arena.should_push(self, from_peek):
				_take_spot(arena.pick_spot(self, -1.0, true))
			elif not from_peek.is_empty():
				_set_foe(from_peek[0])
				_peek(diff, true)
			elif arena.should_advance(self, _empty_peeks, _spot_t):
				_take_spot(arena.pick_spot(self, -1.0, true))
			else:
				_peek(diff, false)
		S.PEEK:
			if not seen.is_empty():
				if foe == "" or not _sees(seen, foe):
					_set_foe(seen[0])
			elif foe != "" and not _sees(seen, foe):
				foe = ""
			var done := (_burst <= 0 and _t > 0.35) or _t > 2.6 or (_pressed > 0.0 and _t > 0.5)
			if foe == "" and _t > 1.1:
				done = true
				_empty_peeks += 1
				_suppress(diff)
			if done:
				_hide()


func _sees(seen: Array, cid: String) -> bool:
	for s in seen:
		if s.id == cid:
			return true
	return false


func _set_foe(s: Dictionary) -> void:
	if str(s.id) != _track_id:
		_track_id = str(s.id)
		_track_t = 0.0
	foe = str(s.id)
	foe_at = s.at


func _objective(obj, seen: Array, diff: Dictionary) -> void:
	var g: Vector3 = obj
	if not seen.is_empty():
		_set_foe(seen[0])
	if Vector2(g.x - pos.x, g.z - pos.z).length() > 0.7:
		goal = g
		crouch = false
		spot = {}
		if state != S.MOVE:
			set_state(S.MOVE)
		return
	# on the objective (the ring): fight from here, crouched between bursts
	if not seen.is_empty():
		if state != S.PEEK:
			_peek(diff, true)
	elif state == S.PEEK and _t > 1.0:
		_hide()
	elif state != S.PEEK and state != S.HOLD:
		set_state(S.HOLD)
		crouch = true


func _take_spot(sp: Dictionary) -> void:
	if sp.is_empty():
		return
	spot = sp
	goal = sp.hold
	crouch = false
	_spot_t = 0.0
	_empty_peeks = 0
	spot_shots = 0
	spot_hits = 0
	set_state(S.MOVE)


func _peek(diff: Dictionary, sure: bool) -> void:
	set_state(S.PEEK)
	crouch = false
	if not spot.is_empty():
		goal = spot.p
	_react = float(diff.reaction) * rng.randf_range(0.8, 1.25) if sure else float(diff.reaction) * 0.6
	_burst = int(diff.burst)


func _hide() -> void:
	if not spot.is_empty() and Vector2(spot.hold.x - pos.x, spot.hold.z - pos.z).length() > 1.5:
		# it stopped on the way to shoot: on to the cover
		goal = spot.hold
		crouch = false
		set_state(S.MOVE)
		return
	set_state(S.HOLD)
	if not spot.is_empty():
		goal = spot.hold
		crouch = str(spot.kind) == "low" or str(spot.kind) == "high"
	else:
		crouch = true
	_hold_for = rng.randf_range(0.7, 1.7) + (0.8 if _pressed > 0.0 else 0.0)


# Nobody in sight from the peek: a couple of balls at where the team last
# saw someone (keeps their heads down), now and then.
func _suppress(diff: Dictionary) -> void:
	if _suppress_cool > 0.0:
		return
	var last = arena.last_seen_near(self, 2.5)
	if last == null:
		return
	var at: Vector3 = last
	if not arena.sees(peek_eye(), at):
		return
	_suppress_cool = rng.randf_range(2.5, 4.0)
	for k in 2:
		_fire_at(at, float(diff.aim_sd) * 2.5, Vector3.ZERO, 0.0)


func tick(dt: float) -> void:
	if dt <= 0.0:
		_place()
		return
	_t += dt
	_pressed = maxf(0.0, _pressed - dt)
	_shot_cool = maxf(0.0, _shot_cool - dt)
	_suppress_cool = maxf(0.0, _suppress_cool - dt)
	if foe != "" and foe == _track_id:
		_track_t += dt
	var speed := 0.0
	match state:
		S.MOVE:
			speed = CARRY if carrying() else (SPRINT if _pressed > 0.0 else JOG)
			if _arrived(goal):
				if spot.is_empty():
					set_state(S.HOLD)
					crouch = arena.mode == "doi"
					_hold_for = rng.randf_range(0.3, 0.8)
				else:
					_hide()
					_hold_for = rng.randf_range(0.2, 0.6)
				speed = 0.0
			elif foe != "" and not carrying():
				# a runner still shoots at a close foe in the open
				var at = arena.aim_point_of(foe, eye())
				if at != null and eye().distance_to(at) < 22.0 and rng.randf() < dt * 2.0:
					_try_shoot(0.55)
		S.OUT:
			speed = OUT_WALK if not _arrived(goal) else 0.0
		S.HOLD:
			if not _arrived(goal):
				speed = 1.8
		S.PEEK:
			if not _arrived(goal):
				speed = 2.2
			if foe != "":
				_react -= dt
				if _react <= 0.0 and _burst > 0 and _try_shoot(1.0):
					_burst -= 1
	_move(dt, speed)
	_face(dt)
	_place()


func _arrived(p: Vector3) -> bool:
	return Vector2(p.x - pos.x, p.z - pos.z).length() < ARRIVE and absf(p.y - pos.y) < 1.2


func _repath() -> void:
	path = arena.nav_path(pos, goal)
	path_i = 1 if path.size() > 1 else 0
	_path_goal = goal
	_path_t = 0.0


func _move(dt: float, speed: float) -> void:
	var want := Vector3.ZERO
	if speed > 0.0:
		_path_t += dt
		if path.is_empty() or _path_goal.distance_to(goal) > 0.6 or _path_t > 2.5:
			_repath()
		while path_i < path.size() - 1 and Vector2(path[path_i].x - pos.x, path[path_i].z - pos.z).length() < 0.35:
			path_i += 1
		var next: Vector3 = path[mini(path_i, path.size() - 1)] if not path.is_empty() else goal
		var to := Vector3(next.x - pos.x, 0.0, next.z - pos.z)
		var d := to.length()
		if d > 0.01:
			var last := path_i >= path.size() - 1
			want = to / d * (minf(speed, d / maxf(dt, 0.001)) if last else speed)
		# no headway: repath, then step round; give the goal up after a while
		_stuck_clock += dt
		if _stuck_clock >= 0.8:
			var moved := Vector2(pos.x - _stuck_ref.x, pos.z - _stuck_ref.z).length()
			if moved < 0.3:
				_stuck_t += _stuck_clock
				_repath()
				if _stuck_t >= 2.4:
					stuck_events += 1
					_stuck_t = 0.0
					arena.on_stuck(self)
			else:
				_stuck_t = 0.0
			_stuck_ref = pos
			_stuck_clock = 0.0
	else:
		_stuck_clock = 0.0
		_stuck_t = 0.0
		_stuck_ref = pos
	var h := Vector3(vel.x, 0.0, vel.z).move_toward(want, ACCEL * dt)
	vel.x = h.x
	vel.z = h.z
	if body == null:
		pos += h * dt
		pos.y = arena.ground(pos.x, pos.z)
		return
	# move_and_slide would take its own frame time; slide by hand so a tick
	# of any length (the tests) moves the same
	if _on_floor:
		vel.y = 0.0
	else:
		vel.y = maxf(vel.y - GRAVITY * dt, -12.0)
	var walls := _slide(Vector3(h.x, 0.0, h.z) * dt)
	var fall := _slide(Vector3(0.0, vel.y * dt, 0.0) if not _on_floor else Vector3.ZERO)
	# stay on the ground going down a slope or off a lip (floor snap)
	var hit := body.move_and_collide(Vector3(0.0, -0.45, 0.0), true, body.safe_margin)
	_on_floor = hit != null and hit.get_normal().y > 0.6
	if _on_floor:
		body.global_position += hit.get_travel()
		vel.y = 0.0
	elif fall.y > 0.6:
		_on_floor = true
		vel.y = 0.0
	# a low step (a bench under a window, a lip): lift over it like a child does
	if walls.length() > 0.0 and want.length() > 0.5:
		var up := Vector3(0.0, STEP_UP, 0.0)
		var ahead := Vector3(want.x, 0.0, want.z).normalized() * 0.18
		if not body.test_move(body.global_transform, up) and not body.test_move(body.global_transform.translated(up), ahead):
			body.global_position += up + ahead
			var down := body.move_and_collide(Vector3(0.0, -STEP_UP - 0.05, 0.0), true, body.safe_margin)
			if down != null:
				body.global_position += down.get_travel()
	pos = body.global_position
	# never fall through the world: back onto the field if it does
	if pos.y < arena.origin.y - 3.0:
		teleport(arena.nav_closest(goal))


# Moves the body by `motion`, sliding along what it meets (up to 4 bends).
# Returns the sum of the wall normals it met (zero: none; .y > 0.6 alone: the
# floor).
func _slide(motion: Vector3) -> Vector3:
	var met := Vector3.ZERO
	var rem := motion
	for i in 4:
		if rem.length() < 0.0005:
			break
		var c := body.move_and_collide(rem, false, body.safe_margin)
		if c == null:
			break
		var n := c.get_normal()
		if n.y > 0.6:
			met.y = maxf(met.y, n.y)
			if absf(motion.y) < 0.0001:
				# walking up a slope: keep the horizontal speed along it
				rem = c.get_remainder().slide(n)
				continue
		else:
			met += Vector3(n.x, 0.0, n.z)
		rem = c.get_remainder().slide(n)
	return met if Vector2(met.x, met.z).length() > 0.0 or motion.y != 0.0 else Vector3.ZERO


func _face(dt: float) -> void:
	var want := yaw
	var look := Vector3.INF
	if (state == S.PEEK or state == S.MOVE) and foe != "":
		look = foe_at
	elif (state == S.HOLD or state == S.PEEK) and not spot.is_empty():
		look = spot.face
	if look != Vector3.INF:
		var d := Vector3(look.x - pos.x, 0.0, look.z - pos.z)
		if d.length() > 0.05:
			want = atan2(d.x, d.z)
	elif Vector2(vel.x, vel.z).length() > 0.4:
		want = atan2(vel.x, vel.z)
	yaw = lerp_angle(yaw, want, minf(1.0, dt * 9.0))


# One ball at `foe` when the cooldown allows; accuracy from the difficulty
# (worse while the aim is still settling on a new target, on the run (k),
# and far off), the lead from the target's speed.
func _try_shoot(k: float) -> bool:
	if _shot_cool > 0.0 or foe == "":
		return false
	var at = arena.aim_point_of(foe, eye())
	if at == null:
		foe = ""
		return false
	foe_at = at
	var from := _muzzle()
	var dist: float = from.distance_to(at)
	if dist > RANGE:
		return false
	var diff: Dictionary = arena.difficulty_for(team)
	var sd := float(diff.aim_sd) * (1.0 + 1.6 * exp(-_track_t / maxf(float(diff.settle), 0.05))) / k
	if dist > 25.0:
		sd *= 1.0 + (dist - 25.0) * 0.04
	_fire_at(at, sd, arena.velocity_of(foe), float(diff.lead))
	_shot_cool = float(diff.cool) * rng.randf_range(0.85, 1.2)
	return true


# The marker is shouldered: the ball leaves at the eye's height (so whatever
# the eye sees over, the ball clears too), a little ahead.
func _muzzle() -> Vector3:
	return pos + Vector3(0.0, (CROUCH_EYE if crouch else EYE) - 0.03, 0.0) + Vector3(sin(yaw), 0.0, cos(yaw)) * 0.35


func _fire_at(at: Vector3, sd_deg: float, target_vel: Vector3, lead: float) -> void:
	var from := _muzzle()
	var t_fly := from.distance_to(at) / 60.0
	var aim := at + target_vel * t_fly * lead
	arena.bot_fire(self, from, aim, deg_to_rad(sd_deg))
	shots_fired += 1
	spot_shots += 1
	_play("Pistol_Shoot", true)


# --- the body ---------------------------------------------------------------

func _place() -> void:
	if node == null:
		return
	node.rotation.y = yaw - (body.rotation.y if body != null else 0.0)
	if body == null:
		node.global_position = pos
	var want := "Pistol_Idle_Loop"
	var rate := 1.0
	var moving := Vector2(vel.x, vel.z).length() > 0.5
	match state:
		S.MOVE:
			want = "Sprint_Loop" if carrying() or _pressed > 0.0 else "Jog_Fwd_Loop"
		S.OUT:
			want = "Walk_Loop" if moving else "Idle_Loop"
			rate = 0.8
		S.WAIT:
			want = "Idle_Loop"
		S.HOLD:
			want = "Crouch_Idle_Loop" if crouch and not moving else ("Walk_Loop" if moving else "Pistol_Idle_Loop")
		S.PEEK:
			want = "Pistol_Aim_Neutral" if not moving else "Walk_Loop"
		S.END:
			want = "Dance_Loop" if bool(node.get_meta("won", false)) else "Idle_Loop"
	if _clip == "Pistol_Shoot" and anim != null and anim.is_playing() and anim.current_animation == "Pistol_Shoot":
		return
	_play(want, false, rate)


func _play(clip: String, force: bool, rate := 1.0) -> void:
	if anim == null:
		return
	if not anim.has_animation(clip):
		clip = clip.trim_suffix("_Loop") if anim.has_animation(clip.trim_suffix("_Loop")) else "Idle"
		if not anim.has_animation(clip):
			return
	if clip != _clip or force:
		anim.play(clip, 0.15)
		_clip = clip
	anim.speed_scale = rate

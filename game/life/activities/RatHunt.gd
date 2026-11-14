extends Node
# game/life/RatHunt.gd — "Cầm rổ bắt chuột" (rat hunt fix, 2026-09-27).
#
# The five rats on the plank yard by the granary (Rat_00..Rat_04, station
# "rats" at (13.5, -17)) live here: each sniffs about (Idle, a small head
# twitch), darts off in short bursts (Run, clip rate matched to its speed so
# the paws don't slide), pauses, flees from the player, and after a few
# flights dives into a burrow, hides ~5 s and peeks out again. Every rat
# turns before it runs and always runs the way it faces; its feet sit on
# the drawn surface (a ray down onto the terrain and ground-cover layers).
#
# The minigame: the player holds a woven bamboo rổ in the right hand (held
# tool "ro", SceneRebuilder._build_held_tool). Z creeps (a slow crouched
# walk): rats hear a runner at 5 m, a walker at 3.5 m, a creeper only at
# 1.5 m (RatRules). F slams the basket upside down in front: a rat inside
# the catch cone is trapped under it, squeaks and wriggles ~1.5 s, then
# counts. A miss scares every rat within 4 m. Five catches win.
#
# Hooks in SceneRebuilder: setup (after archery), _begin_activity /
# _end_activity / _act_in_activity ("rats"), _update_life (update), the
# walk speed (move_speed) and the player's clip (pose_anim).

const RatRules = preload("res://game/life/activities/RatRules.gd")

const GROUND_COVER := 1 << 18 # physics layer 19 (GroundCover.gd): the drawn ground, rays only
const AREA := Rect2(12.8, -20.4, 11.1, 8.8) # x 12.8..23.9, z -20.4..-11.6: the plank yard (14.5..23.5, -20..-12) and its rim, not the rice
const OBSTACLES := [[Vector2(13.5, -17.0), 0.5]] # the granary basket stack at the station
const BURROWS := [Vector2(13.5, -16.35), Vector2(23.75, -11.85), Vector2(23.75, -20.15), Vector2(14.2, -20.15)] # under the granary, at the planks' corners
const STATION := Vector2(13.5, -17.0)

const SLAM_S := 0.45 # wind-up + slam, s
const TRAP_S := 1.5 # the rat wriggles under the basket, s
const RETURN_S := 0.3 # the basket back to the hand, s
const MISS_REST_S := 0.25 # a missed basket lies on the ground this long
const SLAM_CLIP := "OverhandThrow" # UAL2: wind up, lunge and reach down to the ground in front
const SLAM_CLIP_LEN := 0.62 # s of the clip played in SLAM_S: up to the hand at the ground
const MODEL_SCALE := 0.62 # the Realism rat model, see _anim
const COIN_PER_RAT := 3
const WIN_COINS := 20

const BASKET_R := 0.26 # rim radius, m
const BASKET_DEPTH := 0.17
const HELD_BASIS := Basis(Vector3(0.0, 0.0, 1.0), -PI / 2.0) # in the body frame (+Z forward, right hand on -X): mouth (+Y) toward the leg
const HELD_OFFSET := Vector3(-BASKET_DEPTH - 0.02, -BASKET_R + 0.03, 0.03) # basket origin from the hand

static var _weave_tex: ImageTexture = null
static var _squeak: AudioStreamWAV = null
static var _thump: AudioStreamWAV = null

var game
var rats: Array = [] # per rat: {node, base, pos, y, yaw, speed, state, timer, target, cruise, flights, anim, ...}
var active := false
var score := 0
var cooldown := 0.0
var slam := {} # {phase, t, heading, origin, target, rat, rest}
var slams := 0 # slams made this round (VerifyGame)
var last_result := "" # "caught" / "miss" (VerifyGame)
var sneaking := false
var player_speed := 0.0

var basket_hand: Node3D = null
var basket_world: Node3D = null
var squeak_player: AudioStreamPlayer3D = null
var thump_player: AudioStreamPlayer3D = null
var _last_player := Vector3.INF
var _rng := RandomNumberGenerator.new()
var _space: PhysicsDirectSpaceState3D = null


func setup(scene) -> void:
	game = scene
	name = "RatHunt"
	_rng.seed = 1991
	if not InputMap.has_action("move_sneak"):
		InputMap.add_action("move_sneak")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_Z
		InputMap.action_add_event("move_sneak", ev)
	var i := 0
	for node in game.rats:
		var base: Vector3 = game.entity_bases.get(node, node.position)
		rats.append({"node": node, "base": Vector2(base.x, base.z), "pos": Vector2(base.x, base.z), "y": base.y,
			"yaw": _rng.randf() * TAU, "speed": 0.0, "state": "idle", "timer": _rng.randf_range(0.5, 2.5),
			"target": Vector2.ZERO, "cruise": 0.0, "flights": 0, "anim": null, "clip": "", "twitch": _rng.randf() * 10.0,
			"vel": Vector2.ZERO, "index": i})
		i += 1
	_build_burrows()
	basket_world = build_basket()
	basket_world.name = "RoUp"
	basket_world.visible = false
	game.scene_root.add_child(basket_world)
	squeak_player = AudioStreamPlayer3D.new()
	squeak_player.stream = squeak_stream()
	squeak_player.unit_size = 4.0
	squeak_player.volume_db = -4.0
	game.scene_root.add_child(squeak_player)
	thump_player = AudioStreamPlayer3D.new()
	thump_player.stream = thump_stream()
	thump_player.unit_size = 5.0
	game.scene_root.add_child(thump_player)


func busy() -> bool:
	return not slam.is_empty()


# --- activity hooks -------------------------------------------------------------

func begin() -> void:
	active = true
	score = 0
	slams = 0
	last_result = ""
	cooldown = 0.0
	_cancel_slam()
	for r in rats:
		_reset_rat(r)
	_show_hand_basket(true)
	_sync_hint()
	game._toast("Giữ Z để rón rén lại gần, F úp rổ. Chạy thì chuột nghe thấy!")


func end() -> void:
	if not active:
		return
	active = false
	_cancel_slam()
	_show_hand_basket(false)


# F while the activity runs.
func press() -> void:
	if not active or busy():
		return
	if cooldown > 0.0:
		return
	var from := _held_xform()
	var h: float = game.heading_angle
	var p: Vector3 = game.player.global_position
	var fwd := Vector3(sin(h), 0.0, cos(h))
	var target := p + fwd * 1.0
	slam = {"phase": "slam", "t": 0.0, "heading": h, "origin": Vector2(p.x, p.z), "target": Vector2(target.x, target.z), "rat": null}
	slams += 1
	_show_hand_basket(false, true)
	basket_world.visible = true
	basket_world.global_transform = from


# The player's walk speed while the hunt runs: held still under a slam,
# creeping with Z (Ctrl is the dodge).
func move_speed(speed: float) -> float:
	if not active:
		return speed
	if busy():
		return 0.0
	if Input.is_action_pressed("move_sneak"):
		return RatRules.SNEAK_SPEED
	return speed


# The player's clip: the slam, kneeling on the trapped basket, creeping.
func pose_anim(moving: bool) -> String:
	if not active:
		return ""
	if not slam.is_empty():
		match str(slam.phase):
			"slam":
				return SLAM_CLIP
			"trap", "rest":
				return "Crouch_Idle"
	if Input.is_action_pressed("move_sneak"):
		return "Crouch_Fwd" if moving else "Crouch_Idle"
	return ""


# --- per tick (SceneRebuilder._update_life) ---------------------------------------

func update(delta: float) -> void:
	if delta <= 0.0 or game.player == null:
		return
	if _space == null and game.is_inside_tree():
		_space = game.get_world_3d().direct_space_state
	var pp: Vector3 = game.player.global_position
	if _last_player != Vector3.INF:
		var v := Vector2(pp.x - _last_player.x, pp.z - _last_player.z).length() / delta
		player_speed = lerpf(player_speed, v, minf(1.0, delta * 12.0)) if v < 30.0 else player_speed
	_last_player = pp
	sneaking = active and Input.is_action_pressed("move_sneak")
	var p2 := Vector2(pp.x, pp.z)
	var far := p2.distance_to(STATION) > 70.0 and not active
	cooldown = maxf(0.0, cooldown - delta)
	if active:
		_hide_other_tools()
		_update_slam(delta)
		_sync_hint()
	for r in rats:
		if far and str(r.state) != "trapped":
			continue
		_update_rat(r, delta, p2)


func _update_rat(r: Dictionary, delta: float, player: Vector2) -> void:
	var node: Node3D = r.node
	if not is_instance_valid(node):
		return
	var state := str(r.state)
	if state == "caught":
		node.visible = false
		return
	if state == "trapped":
		_anim(r, "Run", 2.3)
		r.twitch = float(r.twitch) + delta
		r.yaw = float(r.yaw) + sin(float(r.twitch) * 17.0) * delta * 6.0
		_place(r)
		return
	if state == "hidden":
		node.visible = false
		r.timer = float(r.timer) - delta
		if float(r.timer) <= 0.0:
			# peek out of the burrow, facing away from it
			r.state = "peek"
			r.timer = _rng.randf_range(1.2, 2.0)
			r.flights = 0
			r.speed = 0.0
			var out := (r.base - r.pos) as Vector2
			r.yaw = atan2(out.x, out.y) if out.length() > 0.01 else float(r.yaw)
			node.visible = true
			_place(r)
		return
	node.visible = true
	# a rat that isn't already running for it notices the player
	if state in ["idle", "peek", "scurry"] and RatRules.is_scared(r.pos, player, player_speed, sneaking):
		_scare(r, player)
		state = str(r.state)
	match state:
		"idle", "peek":
			r.speed = 0.0
			r.timer = float(r.timer) - delta
			# sniffing: small yaw twitches
			r.twitch = float(r.twitch) + delta
			r.yaw = float(r.yaw) + sin(float(r.twitch) * 5.3) * cos(float(r.twitch) * 2.1) * delta * 1.4
			_anim(r, "Idle", 1.0)
			if float(r.timer) <= 0.0:
				_plan_scurry(r, player)
		"scurry", "flee", "burrow":
			_move(r, delta, player)
	_place(r)


func _scare(r: Dictionary, player: Vector2) -> void:
	r.flights = int(r.flights) + 1
	if int(r.flights) >= RatRules.FLIGHTS_TO_HIDE:
		r.state = "burrow"
		r.target = RatRules.pick_burrow(r.pos, player, BURROWS)
		r.cruise = RatRules.FLEE_SPEED * 1.1
		return
	_flee_from(r, player)


# Off on the open run that takes it farthest from the player: straight away,
# or veering off by up to 120 degrees round whatever is in the way (the first
# open heading alone could be a short dash sideways into a crate). A run that
# gains less than ESCAPE_MIN is no escape: cornered, it bolts for a burrow.
const ESCAPE_MIN := 1.0 # m further from the player


func _flee_from(r: Dictionary, player: Vector2) -> void:
	var dist := _rng.randf_range(2.2, 3.4)
	var rp: Vector2 = r.pos
	var away: Vector2 = (rp - player).normalized() if rp.distance_to(player) > 0.001 else Vector2(0.0, 1.0)
	var best: Vector2 = rp
	var best_gain := ESCAPE_MIN
	for deg in [0.0, 30.0, -30.0, 60.0, -60.0, 90.0, -90.0, 120.0, -120.0]:
		var to: Vector2 = _reach(rp, away.rotated(deg_to_rad(deg)), dist)
		var gain: float = (to - rp).dot(away) + (to - rp).length() * 0.1
		if gain > best_gain:
			best_gain = gain
			best = to
	if best == rp:
		r.state = "burrow"
		r.target = RatRules.pick_burrow(r.pos, player, BURROWS)
		r.cruise = RatRules.FLEE_SPEED
		return
	r.state = "flee"
	r.target = best
	r.cruise = RatRules.FLEE_SPEED


# How far along `d` from `from` the rat can go (up to `dist`) before
# something blocks it.
func _reach(from: Vector2, d: Vector2, dist: float) -> Vector2:
	var step := 0.25
	var s := step
	var last := from
	while s <= dist:
		var q := from + d * s
		if _blocked(q):
			break
		last = q
		s += step
	return last


func _plan_scurry(r: Dictionary, player: Vector2) -> void:
	var home: Vector2 = r.base
	var ang := _rng.randf() * TAU
	var d := Vector2(sin(ang), cos(ang))
	if r.pos.distance_to(home) > 2.2:
		d = (d * 0.4 + (home - r.pos).normalized()).normalized() # drift back toward home
	var near_player: bool = r.pos.distance_to(player) < 6.0
	if near_player and d.dot((r.pos - player).normalized()) < -0.3:
		d = -d # a wary rat doesn't dart at the player
	var target := _reach(r.pos, d, _rng.randf_range(0.6, 1.5))
	if target.distance_to(r.pos) < 0.3:
		r.timer = _rng.randf_range(0.4, 1.0)
		return
	r.state = "scurry"
	r.target = target
	r.cruise = RatRules.SCURRY_SPEED * _rng.randf_range(0.85, 1.1)
	if game.audio != null and _rng.randf() < 0.4:
		game.audio.play_sfx("rat_scurry", Vector3(r.pos.x, float(r.get("y", 0.0)), r.pos.y))


# Turn toward the target, then run along the facing (the rat always runs
# the way it faces: no sideways slide).
func _move(r: Dictionary, delta: float, player: Vector2) -> void:
	var to: Vector2 = r.target - r.pos
	var dist := to.length()
	if dist < 0.08:
		_arrive(r, player)
		return
	var want := atan2(to.x, to.y)
	var err := angle_difference(float(r.yaw), want)
	r.yaw = float(r.yaw) + clampf(err, -14.0 * delta, 14.0 * delta)
	err = angle_difference(float(r.yaw), want)
	var target_speed: float = float(r.cruise) * clampf(1.0 - absf(err) / 0.45, 0.0, 1.0)
	target_speed = minf(target_speed, dist * 5.0 + 0.3) # brake into the stop
	r.speed = move_toward(float(r.speed), target_speed, 16.0 * delta)
	var fwd := Vector2(sin(float(r.yaw)), cos(float(r.yaw)))
	var next: Vector2 = r.pos + fwd * float(r.speed) * delta
	if str(r.state) != "burrow" and _blocked(next):
		r.speed = 0.0
		if str(r.state) == "flee" and r.pos.distance_to(r.target) > 0.4:
			# cut off on the way (the turn swung it into something): a new run
			# from here, the same flight, never a halt half way
			_flee_from(r, player)
			return
		_arrive(r, player)
		return
	r.vel = fwd * float(r.speed)
	r.pos = next
	if float(r.speed) > 0.15:
		if float(r.speed) < 1.0:
			_anim(r, "Walk", clampf(float(r.speed) / 0.6, 0.5, 2.0))
		else:
			_anim(r, "Run", RatRules.run_rate(float(r.speed)))
	else:
		_anim(r, "Idle", 1.0)


func _arrive(r: Dictionary, player: Vector2) -> void:
	r.speed = 0.0
	r.vel = Vector2.ZERO
	match str(r.state):
		"burrow":
			r.pos = r.target
			r.state = "hidden"
			r.timer = RatRules.HIDE_S
			(r.node as Node3D).visible = false
		"flee":
			# still in range: keep running (counts as another flight)
			if RatRules.is_scared(r.pos, player, player_speed, sneaking):
				_scare(r, player)
			else:
				r.state = "idle"
				r.timer = _rng.randf_range(0.6, 1.3) # an alert pause
		_:
			r.state = "idle"
			r.timer = _rng.randf_range(1.0, 3.0)


# Water, the canal, walls, the granary or off the yard.
func _blocked(p: Vector2) -> bool:
	if not AREA.has_point(p):
		return true
	for o in OBSTACLES:
		if p.distance_to(o[0]) < float(o[1]):
			return true
	var g: float = game._ground_height(p.x, p.y)
	if g < -0.05:
		return true
	if _space != null:
		# anything standing up out of the ground there (a wall, a bush, a crate)
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, g + 0.7, p.y), Vector3(p.x, g + 0.02, p.y), 1)
		q.exclude = [game.player.get_rid()]
		var hit := _space.intersect_ray(q)
		if not hit.is_empty() and float(hit.position.y) > g + 0.14:
			return true
	return false


# The surface under a point: a ray down onto the terrain and the drawn
# ground cover (a plank floor, a yard), else the map's ground height.
func surface_y(x: float, z: float) -> float:
	var base: float = game._ground_height(x, z)
	if _space == null:
		return base
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, base + 0.6, z), Vector3(x, base - 0.6, z), 1 | GROUND_COVER)
	q.exclude = [game.player.get_rid()]
	var hit := _space.intersect_ray(q)
	if hit.is_empty() or (hit.normal as Vector3).y < 0.6 or float(hit.position.y) > base + 0.35:
		return base
	return float(hit.position.y)


func _place(r: Dictionary) -> void:
	var node: Node3D = r.node
	var y := surface_y(r.pos.x, r.pos.y)
	r.y = y
	node.global_position = Vector3(r.pos.x, y, r.pos.y)
	node.rotation = Vector3(0.0, float(r.yaw), 0.0)


func _reset_rat(r: Dictionary) -> void:
	r.pos = r.base
	r.state = "idle"
	r.timer = _rng.randf_range(0.8, 2.5)
	r.flights = 0
	r.speed = 0.0
	r.vel = Vector2.ZERO
	(r.node as Node3D).visible = true
	(r.node as Node3D).set_meta("caught", false)
	_place(r)


# Drives the rat's AnimationPlayer (RealismAnimals entry) directly; `hold`
# keeps RealismAnimals' speed-based picker off it.
func _anim(r: Dictionary, key: String, rate: float) -> void:
	if r.anim == null:
		if game.realism == null or game.realism.fauna == null:
			return
		for a in game.realism.fauna.animals:
			if a.node == r.node:
				r.anim = a
				break
		if r.anim == null:
			return
		# Realism sizes the Rat model to 0.34 m over its bounding box, which
		# made a cat-sized rat (body ~0.4 m, as tall as the basket): shrink it
		# to a field rat's ~0.25 m body, feet kept on the node's origin.
		var model := (r.node as Node3D).get_node_or_null("Realistic Rat") as Node3D
		if model != null and not model.has_meta("rat_hunt_scaled"):
			model.set_meta("rat_hunt_scaled", true)
			model.scale *= MODEL_SCALE
			model.position *= MODEL_SCALE
	var a: Dictionary = r.anim
	a.hold = 0.3
	var ap: AnimationPlayer = a.player
	if ap == null:
		return
	var clips: Dictionary = a.clips
	var clip: String = clips.get(key, clips.get("Idle", ""))
	if clip == "":
		return
	if a.current != clip:
		a.current = clip
		ap.play(clip, 0.12)
	r.clip = key
	ap.speed_scale = rate


# --- the slam ---------------------------------------------------------------------

func _update_slam(delta: float) -> void:
	if slam.is_empty():
		return
	slam.t = float(slam.t) + delta
	var p: Vector3 = game.player.global_position
	game.heading_angle = float(slam.heading)
	match str(slam.phase):
		"slam":
			_player_clip_rate(SLAM_CLIP_LEN / SLAM_S)
			var u := clampf(float(slam.t) / SLAM_S, 0.0, 1.0)
			# aim assist in the last part of the swing: the basket drifts onto
			# a rat inside the cone
			if u > 0.5 and slam.rat == null:
				var best = _cone_rat()
				if best != null:
					slam.rat = best
			var target2: Vector2 = slam.target
			if slam.rat != null:
				target2 = target2.lerp(slam.rat.pos, clampf((u - 0.5) / 0.4, 0.0, 1.0))
			var ground := surface_y(target2.x, target2.y)
			basket_world.global_transform = _slam_pose(u, target2, ground, float(slam.heading))
			if u >= 1.0:
				_impact(target2, ground)
		"trap":
			var r: Dictionary = slam.rat
			# the basket jiggles as the rat throws itself at the weave
			var j := float(slam.t)
			var fade := 1.0 - j / TRAP_S
			var jig := Basis(Vector3.RIGHT, sin(j * 31.0) * 0.05 * fade) * Basis(Vector3.FORWARD, cos(j * 23.0) * 0.05 * fade)
			var rest: Transform3D = slam.rest
			basket_world.global_transform = Transform3D(rest.basis * jig, rest.origin + Vector3(0.0, absf(sin(j * 19.0)) * 0.012 * fade, 0.0))
			if float(slam.t) >= TRAP_S:
				_caught(r)
		"rest":
			if float(slam.t) >= MISS_REST_S:
				_return_basket()
		"return":
			var u := clampf(float(slam.t) / RETURN_S, 0.0, 1.0)
			var from: Transform3D = slam.rest
			basket_world.global_transform = from.interpolate_with(_held_xform(), u * u * (3.0 - 2.0 * u))
			if u >= 1.0:
				_cancel_slam()
				cooldown = RatRules.COOLDOWN
				if active:
					_show_hand_basket(true)


# Where the bare basket is while held: hung from the right hand by the top
# of its rim, mouth toward the leg, turned with the body (not the wrist).
func _held_xform() -> Transform3D:
	var yaw := _body_yaw()
	var hand := _hand_point()
	var b := Basis(Vector3.UP, yaw)
	return Transform3D(b * HELD_BASIS, hand + b * HELD_OFFSET)


func _body_yaw() -> float:
	if game.player_visual != null:
		return float(game.player_visual.rotation.y)
	return float(game.heading_angle)


func _hand_point() -> Vector3:
	var holder: Node3D = game._player_hand()
	if holder != null and holder.is_inside_tree():
		return holder.global_position
	var p: Vector3 = game.player.global_position
	var b := Basis(Vector3.UP, _body_yaw())
	return p + b * Vector3(-0.2, 0.68, 0.0)


# The held rổ turns with the body, not with the wrist bone it hangs from.
func _process(_delta: float) -> void:
	if basket_hand != null and is_instance_valid(basket_hand) and basket_hand.visible and basket_hand.is_inside_tree():
		basket_hand.global_transform = Transform3D(Basis(Vector3.UP, _body_yaw()), _hand_point())


# The basket through the slam, riding the hand through OverhandThrow's
# wind-up and lunge while it turns mouth down (0..0.7), then let go onto
# the ground in front (0.6..1).
func _slam_pose(u: float, target: Vector2, ground: float, heading: float) -> Transform3D:
	var fwd := Vector3(sin(heading), 0.0, cos(heading))
	var held := _held_xform()
	var yaw_b := Basis(Vector3.UP, heading)
	var down_b := yaw_b * Basis(Vector3.RIGHT, PI) # upside down
	var k1 := smoothstep(0.0, 0.7, u)
	var k2 := smoothstep(0.55, 1.0, u)
	k2 = k2 * k2 # accelerating down
	var hand := _hand_point()
	var at_hand := hand + fwd * BASKET_R * 0.8 + Vector3(0.0, -0.05, 0.0)
	var pos := held.origin.lerp(at_hand, k1)
	var down := Vector3(target.x, ground + BASKET_DEPTH + 0.012, target.y)
	pos = pos.lerp(down, k2)
	var q := held.basis.get_rotation_quaternion().slerp(down_b.get_rotation_quaternion(), smoothstep(0.0, 0.85, u))
	return Transform3D(Basis(q), pos)


func _cone_rat():
	var best = null
	var best_d := INF
	for r in rats:
		if not (str(r.state) in ["idle", "peek", "scurry", "flee", "burrow"]):
			continue
		if not RatRules.in_catch_cone(slam.origin, float(slam.heading), r.pos):
			continue
		var d: float = r.pos.distance_to(slam.target)
		if d < best_d:
			best_d = d
			best = r
	return best


func _impact(at: Vector2, ground: float) -> void:
	game.fov_punch = minf(10.0, float(game.fov_punch) + 2.5)
	thump_player.global_position = Vector3(at.x, ground + 0.1, at.y)
	thump_player.play()
	if game.audio != null:
		game.audio.play_sfx("basket_slam", Vector3(at.x, ground + 0.1, at.y))
	slam.rest = basket_world.global_transform
	var r = slam.rat
	if r == null or not RatRules.in_catch_cone(slam.origin, float(slam.heading), r.pos) or not (str(r.state) in ["idle", "peek", "scurry", "flee", "burrow"]):
		r = _cone_rat()
	if r != null:
		# under the basket: the rat is held where the rim came down
		last_result = "caught"
		slam.rat = r
		r.state = "trapped"
		# off-centre, nose in: half the ~0.2 m body (see RAT model box) sits
		# past the BASKET_R rim, so the tail end actually pokes out
		var off := Vector2(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)).normalized()
		r.pos = at + off * 0.18
		r.yaw = atan2(-off.x, -off.y)
		r.speed = 0.0
		r.vel = Vector2.ZERO
		_place(r)
		slam.phase = "trap"
		slam.t = 0.0
		squeak_player.global_position = Vector3(at.x, ground + 0.1, at.y)
		squeak_player.play()
		if game.audio != null:
			game.audio.play_sfx("rat_squeak", Vector3(at.x, ground + 0.1, at.y))
		game._toast("Úp trúng rồi! Chuột kêu chít chít...")
		return
	last_result = "miss"
	slam.rat = null
	slam.phase = "rest"
	slam.t = 0.0
	var origin: Vector2 = slam.origin
	for o in rats:
		if str(o.state) in ["idle", "peek", "scurry"] and o.pos.distance_to(origin) < RatRules.MISS_SCARE:
			_scare(o, origin)
	game._toast("Trượt rồi!")


func _caught(r: Dictionary) -> void:
	r.state = "caught"
	(r.node as Node3D).visible = false
	(r.node as Node3D).set_meta("caught", true)
	squeak_player.stop()
	score += 1
	if game.activity.get("id") == "rats":
		game.activity.score = score
	if game.inventory != null:
		game.inventory.add_coins(COIN_PER_RAT)
	if score >= RatRules.WIN:
		_cancel_slam()
		if game.inventory != null:
			game.inventory.add_coins(WIN_COINS)
		game.give_item("keo_lac", 2, false)
		game._end_activity(true)
		game._toast("Bắt đủ 5 con chuột! Bà chủ kho thóc thưởng %d xu và 2 kẹo lạc." % (WIN_COINS + RatRules.WIN * COIN_PER_RAT), true)
		return
	game._toast("Bắt được chuột · %d/%d · +%d xu" % [score, RatRules.WIN, COIN_PER_RAT])
	_return_basket()


func _return_basket() -> void:
	slam.rest = basket_world.global_transform
	slam.phase = "return"
	slam.t = 0.0


func _cancel_slam() -> void:
	if not slam.is_empty() and slam.get("rat") != null:
		var r: Dictionary = slam.rat
		if str(r.state) == "trapped":
			r.state = "idle" # let go mid-wriggle
			r.timer = 0.2
	slam = {}
	if basket_world != null:
		basket_world.visible = false
	if squeak_player != null:
		squeak_player.stop()


func _player_clip_rate(rate: float) -> void:
	var info: Dictionary = game.player_rig.get("realism", {})
	var ap: AnimationPlayer = info.get("anim")
	if ap != null:
		ap.speed_scale = rate


func _sync_hint() -> void:
	if game.activity.get("id") == "rats":
		game.activity.hint = "F úp rổ · giữ Z rón rén · %d/%d" % [score, RatRules.WIN]
		game.activity.score = score


# --- the basket in the hand ----------------------------------------------------------

func _hand_basket() -> Node3D:
	if basket_hand != null and is_instance_valid(basket_hand):
		return basket_hand
	var hand: Node3D = game._player_hand()
	if hand == null:
		return null
	basket_hand = game._held_tool_node("ro", hand)
	return basket_hand


func _show_hand_basket(on: bool, keep_tools_hidden := false) -> void:
	var b := _hand_basket()
	if b != null:
		b.visible = on
	if on or keep_tools_hidden:
		_hide_other_tools()
	elif not active:
		game.equip(game.equipped, false) # back to what was in the hand


func _hide_other_tools() -> void:
	for id in game.held_tool_meshes:
		var m: Node3D = game.held_tool_meshes[id]
		if m != null and m != basket_hand:
			m.visible = false
	if game.held_stick != null and is_instance_valid(game.held_stick):
		game.held_stick.visible = false


# A rổ tre: a shallow woven bamboo bowl (weave texture with dark pinhole
# gaps) on a thick split-bamboo rim. Origin at the centre of the bottom,
# mouth up (+Y). Used for the held tool "ro" and the slammed basket.
static func build_basket() -> Node3D:
	var root := Node3D.new()
	root.name = "Ro"
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := 9
	var segs := 36
	for i in rings:
		for j in segs:
			for k in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				var ri: int = i + int(k[0])
				var sj: int = j + int(k[1])
				var t := float(ri) / float(rings)
				var a := float(sj) / float(segs) * TAU
				var r := BASKET_R * t
				var y := BASKET_DEPTH * (0.35 * t * t + 0.65 * pow(t, 4.0)) # flat-ish base, curving up into the rim
				# a planar square lattice (as a rổ looks from above), 2.5 cm cells
				st.set_uv(Vector2(cos(a) * r, sin(a) * r) * 5.0)
				st.add_vertex(Vector3(cos(a) * r, y, sin(a) * r))
	st.generate_normals()
	var bowl := MeshInstance3D.new()
	bowl.name = "Bowl"
	bowl.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = weave_texture()
	mat.albedo_color = Color(1.0, 1.0, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.8
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	bowl.material_override = mat
	root.add_child(bowl)
	var rim := MeshInstance3D.new()
	rim.name = "Rim"
	var torus := TorusMesh.new()
	torus.inner_radius = BASKET_R - 0.013
	torus.outer_radius = BASKET_R + 0.013
	torus.rings = 40
	torus.ring_segments = 8
	rim.mesh = torus
	rim.position = Vector3(0.0, BASKET_DEPTH, 0.0)
	rim.scale = Vector3(1.0, 0.8, 1.0)
	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color("#b58a4c")
	rim_mat.roughness = 0.6
	rim.material_override = rim_mat
	root.add_child(rim)
	# the rattan lashing round the rim, every few centimetres
	var lash_mat := StandardMaterial3D.new()
	lash_mat.albedo_color = Color("#7d5a2c")
	lash_mat.roughness = 0.8
	var lash_mesh := TorusMesh.new()
	lash_mesh.inner_radius = 0.012
	lash_mesh.outer_radius = 0.019
	lash_mesh.rings = 8
	lash_mesh.ring_segments = 6
	for n in 18:
		var a := float(n) / 18.0 * TAU
		var l := MeshInstance3D.new()
		l.mesh = lash_mesh
		l.material_override = lash_mat
		l.position = Vector3(cos(a) * BASKET_R, BASKET_DEPTH, sin(a) * BASKET_R)
		# the loop wraps round the rim: its axis along the rim's tangent
		l.basis = Basis(Vector3.UP, -a) * Basis(Vector3.FORWARD, PI / 2.0)
		root.add_child(l)
	return root


# The rổ as the held tool "ro" (SceneRebuilder._build_held_tool): hung
# from the right hand by the top of its rim, mouth toward the leg. The
# hand holder is oriented like the body (+Z forward, the right hand on -X).
static func build_held_basket() -> Node3D:
	var root := Node3D.new()
	root.name = "RoHeld"
	var b := build_basket()
	b.transform = Transform3D(HELD_BASIS, HELD_OFFSET)
	root.add_child(b)
	return root


# 128 px over-under weave of flat bamboo strips, tan with darker edges and
# pinholes of shadow where the strips cross (opaque: alpha gaps vanish in mipmaps).
static func weave_texture() -> ImageTexture:
	if _weave_tex != null:
		return _weave_tex
	var n := 128
	var cells := 8
	var cell := n / cells
	var img := Image.create(n, n, true, Image.FORMAT_RGBA8)
	var light := Color("#d8b77a")
	var dark := Color("#8f6a36")
	for y in n:
		for x in n:
			var cx := x / cell
			var cy := y / cell
			var fx := float(x % cell) / float(cell)
			var fy := float(y % cell) / float(cell)
			var over_h := (cx + cy) % 2 == 0 # the horizontal strip is on top here
			var across: float = fy if over_h else fx # position across the strip on top
			var along: float = fx if over_h else fy
			var edge := absf(across - 0.5) * 2.0 # 0 middle, 1 edge
			var c := light.lerp(dark, pow(edge, 3.0) * 0.8)
			# the strip dips under its neighbour at both ends
			c = c.darkened(pow(absf(along - 0.5) * 2.0, 4.0) * 0.35)
			# fibre streaks along the strip
			var fib := sin((across * 9.0 + float((cx * 7 + cy * 3) % 5)) * PI) * 0.04
			c = c.lightened(fib) if fib > 0.0 else c.darkened(-fib)
			var gap := edge > 0.88 and absf(along - 0.5) * 2.0 > 0.8
			if gap:
				c = Color(0.12, 0.08, 0.04) # a pinhole of shadow between the strips
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	_weave_tex = ImageTexture.create_from_image(img)
	return _weave_tex


# Short burrow mouths (a dark hole in a small earth mound) where the rats hide.
func _build_burrows() -> void:
	var hole_mat := StandardMaterial3D.new()
	hole_mat.albedo_color = Color("#140e08")
	hole_mat.roughness = 1.0
	var earth_mat := StandardMaterial3D.new()
	earth_mat.albedo_color = Color("#6b5337")
	earth_mat.roughness = 1.0
	var hole := CylinderMesh.new()
	hole.top_radius = 0.075
	hole.bottom_radius = 0.075
	hole.height = 0.01
	var mound := TorusMesh.new()
	mound.inner_radius = 0.06
	mound.outer_radius = 0.16
	for b in BURROWS:
		if Vector2(b).distance_to(OBSTACLES[0][0]) < 1.0:
			continue # under the granary stack: its shadow is the hole
		var y := float(game._ground_height(b.x, b.y))
		var m := MeshInstance3D.new()
		m.name = "RatBurrow"
		m.mesh = mound
		m.material_override = earth_mat
		m.position = Vector3(b.x, y + 0.012, b.y)
		m.scale = Vector3(1.0, 0.45, 1.0)
		game.scene_root.add_child(m)
		var h := MeshInstance3D.new()
		h.mesh = hole
		h.material_override = hole_mat
		h.position = Vector3(b.x, y + 0.02, b.y)
		game.scene_root.add_child(h)


# --- sounds ------------------------------------------------------------------------

# "chít chít": a few short rising chirps, 1.4 s.
static func squeak_stream(rate := 22050) -> AudioStreamWAV:
	if _squeak != null:
		return _squeak
	var data := PackedByteArray()
	var starts := [0.0, 0.16, 0.3, 0.62, 0.74, 1.05, 1.2]
	var total := int(1.4 * rate)
	var phase := 0.0
	for n in total:
		var t := float(n) / float(rate)
		var x := 0.0
		for s in starts:
			var lt: float = t - float(s)
			if lt >= 0.0 and lt < 0.09:
				var f := 3200.0 + lt / 0.09 * 1800.0 + sin(lt * 260.0) * 250.0
				var env := sin(lt / 0.09 * PI)
				phase += TAU * f / float(rate)
				x = sin(phase) * env * 0.5 + sin(phase * 2.0) * env * 0.12
				break
		var sample := int(clampf(x, -1.0, 1.0) * 30000.0)
		data.append(sample & 0xFF)
		data.append((sample >> 8) & 0xFF)
	_squeak = AudioStreamWAV.new()
	_squeak.format = AudioStreamWAV.FORMAT_16_BITS
	_squeak.mix_rate = rate
	_squeak.data = data
	return _squeak


# The basket's rim hitting the planks: a short low knock.
static func thump_stream(rate := 22050) -> AudioStreamWAV:
	if _thump != null:
		return _thump
	var data := PackedByteArray()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lp := 0.0
	for n in int(0.18 * rate):
		var t := float(n) / float(rate)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.15)
		var x := (sin(TAU * 140.0 * t) * 0.7 + lp * 0.8) * exp(-t * 28.0)
		var sample := int(clampf(x, -1.0, 1.0) * 28000.0)
		data.append(sample & 0xFF)
		data.append((sample >> 8) & 0xFF)
	_thump = AudioStreamWAV.new()
	_thump.format = AudioStreamWAV.FORMAT_16_BITS
	_thump.mix_rate = rate
	_thump.data = data
	return _thump

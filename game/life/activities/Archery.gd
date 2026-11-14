extends Node
# game/life/Archery.gd — archery gameplay (wave 3b Task 5, spec B2).
#
# With the bamboo bow equipped, holding the right mouse (`bow_draw`) draws:
# Bow_Draw plays (0.8 s, draw strength 0 → 1), then Bow_Hold loops. While
# the bow is up the Task 1 hand_r bow is hidden and a live bow is held in the
# LEFT fist instead, its string meeting at the right hand's hooked fingers
# and an arrow lying on the string — all placed each frame from the posed
# bones by BowAimModifier (which also pitches the spine to the camera aim).
# The camera slides over the right shoulder (FOV −12) and CombatHUD shows a
# crosshair. Left click (`bow_shoot`) looses: Bow_Release, a twang, one
# mui_ten spent, and a real arrow flies from the string at
# ArrowRules.speed_for(draw) under gravity, turned along its velocity. It
# raycasts the world every step, sticks where it hits (F within 1.5 m picks
# it back up; gone after 60 s), and sphere-tests every bird: a hit bird
# stops its loop and tumbles to the ground with the arrow in it, F there
# gives 1–3 long_chim and 15 XP, and it respawns at its base after 5 in-game
# minutes. Birds near the arrow's path scatter for 3 s, then drift home.
#
# Motion order: SceneRebuilder._physics_process() (the bird loop in
# _update_life) runs before this child's, so the birds we steer are
# overridden after their loop wrote their natural position.

const ArrowRules = preload("res://game/life/activities/ArrowRules.gd")
const ArcheryRules = preload("res://game/core/ArcheryRules.gd")
const ArcheryAim = preload("res://game/life/activities/ArcheryAim.gd")
const PlayerBones = preload("res://game/PlayerBones.gd")
const BowAnimations = preload("res://game/life/activities/BowAnimations.gd")
const HeldToolMeshes = preload("res://game/life/HeldToolMeshes.gd")

enum State { IDLE, DRAW, RELEASE }

const AMMO := "mui_ten"
const FEATHER := "long_chim"
const NO_ARROWS := "Hết tên! Mua ở Tạp hóa Cô Lan."
const RELEASE_TIME := 0.35
const ARROW_LEN := 0.62
const BOW_HALF := 0.5 # half the stave's length, metres
const AIM_FOV_DROP := 12.0
const AIM_IN_TIME := 0.25
const SHOULDER_Y := 1.38 # aim-camera pivot height above the feet
const SHOULDER_RIGHT := 0.6
const AIM_BACK := 2.2
const BIRD_PICKUP := 1.8
const FLIGHT_MAX := 12.0
const PATH_SHORT := 8 # dots shown outside the range (the whole path inside it)
const PATH_FROM_DRAW := 0.3
const GOLD_SLOWMO_DIST := 20.0 # a bullseye from this far slows time and the camera follows the arrow
const RANGE_STUCK_LIFE := 3.0 # an arrow in a range target goes back to the quiver after this
const BOWS := ["cung", "cung_sung"] # the horn bow (cung_sung, Bãi tập cung reward) draws faster and shoots harder
const BACK_COST := deg_to_rad(45.0) # walking backward only when running forward would turn the legs further than this extra
const TWIST_LIMIT := deg_to_rad(80.0) # the most the spine twists on the move; past it the legs turn off the run line

var game
var state: int = State.IDLE
var held := 0.0 # seconds the current draw has been held
var draw := 0.0 # 0..1
var release_t := 0.0
var aim_blend := 0.0 # 0 = follow camera, 1 = over the shoulder
var shot_count := 0
var rng := RandomNumberGenerator.new()
var _draw_by_lmb := false

# test hooks (Task 6)
var birds_frozen := false # birds hold still where they are
var hold_override := -1 # -1 = read the right mouse, 0/1 = forced up/down
var aim_target_override = null # Vector3: shots fly at this point instead of the crosshair
var _shoot_request := false
var _frozen := {} # bird -> Transform3D snapshot while birds_frozen
var last_hit_bird: Node3D = null
var last_stuck: Node3D = null

var flying: Array = [] # [{node, pos, vel, t, from}]
var stuck: Array = [] # [{node, t}]
var downed := {} # bird -> {vel, axis, rate, landed, left, picked, arrow, yaw}
var scatter := {} # bird -> {vel, t, offset}

var _skel: Skeleton3D = null
var _modifier = null
var _yaw_off := 0.0 # arrow yaw relative to the body's facing in Bow_Hold
var _pitch0 := 0.0 # arrow pitch in Bow_Hold before any aim
var _pitch_trim := 0.0 # learned residual: the drawn arrow vs the aim pitch
var _dir_skel_h := Vector3.BACK
var _rig_ready := false
var _toast_cd := 0.0
var aim_path: MultiMeshInstance3D # ArcheryAim
var hit_marker_t := 0.0 # s left of the HUD's hit mark
var hit_marker_gold := false
var _follow: Node3D = null # the arrow the camera follows after a long bullseye
var _follow_until := 0 # Time.get_ticks_msec()
var _follow_vel := Vector3.ZERO
# aiming on the move (UpperBodyOverlay): the bow clip on the upper body, the
# legs keep walking / running / flying
var move_blend := 0.0 # 0 standing (whole-body stance), 1 moving or flying (upper body only)
var twist_need := 0.0 # the spine twist BowAimModifier needed this frame (rad, before its clamp)
# camera yaw minus the body heading that needs no twist while moving (the
# walk's hips face differently from the bow clip's); learned each frame
var _move_off := deg_to_rad(115.0)
var backpedal := false # moving away from the aim: facing it, the walk plays backward
var _anim: AnimationPlayer = null
var _overlay = null
var _ov_clip := ""
var _ov_time := 0.0

var bow_root: Node3D
var stave_mi: MeshInstance3D
var string_a: MeshInstance3D
var string_b: MeshInstance3D
var nocked: Node3D
var arrow_proto: Node3D
var _stave_bend := -1.0
var _bow_top := Vector3.ZERO
var _bow_bottom := Vector3.ZERO
var _release_off := Vector3.ZERO # nock offset from the string's rest point at the loose
var tip_world := Vector3.ZERO # the nocked arrow's tip, world space
var nock_world := Vector3.ZERO
var grip_world := Vector3.ZERO
var _pose_frame := -1
var _posed_draw := false # on_pose has placed this draw's arrow at least once
var twang: AudioStreamPlayer


func setup(scene) -> void:
	game = scene
	name = "Archery"
	rng.randomize()
	_build_visuals()
	twang = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.5
	twang.stream = gen
	twang.volume_db = -6.0
	add_child(twang)
	if game.combat != null and game.combat.has_signal("fainted"):
		game.combat.fainted.connect(func(): cancel())
	aim_path = ArcheryAim.new()
	add_child(aim_path)


# --- public API -------------------------------------------------------------

func aiming() -> bool:
	return state != State.IDLE


static func is_bow(id: String) -> bool:
	return id in BOWS


func horn() -> bool:
	return game != null and game.equipped == "cung_sung"


func draw_time() -> float:
	return 0.6 if horn() else ArrowRules.DRAW_TIME


func arrow_speed(d: float) -> float:
	return ArrowRules.speed_for(d) * (1.2 if horn() else 1.0)


# UpperBodyOverlay's source: the bow clip, how far into it, and how much of
# the body takes it (upper, lower).
func overlay_clip() -> String:
	return _ov_clip if aim_blend > 0.001 else ""


func overlay_time() -> float:
	return _ov_time


func overlay_weights() -> Vector2:
	return Vector2(aim_blend, aim_blend * (1.0 - move_blend))


# PlayerController, every frame after the stick turned the heading: standing
# still the archer stands side-on to the aim; walking / running the body
# follows the stick and BowAimModifier twists the spine onto the aim; moving
# away from the aim the child faces it and walks backward.
func steer_body(moving: bool, dir: Vector3) -> void:
	backpedal = false
	if not aiming():
		return
	if not moving:
		game.heading_angle = aim_heading()
		return
	# the heading that needs no spine twist; run forward or walk backward,
	# whichever leaves the smaller twist, and turn the legs off the run line
	# only by what the twist can't take
	var zero: float = game.cam_yaw - _move_off
	var move_yaw := atan2(dir.x, dir.z)
	var tf := wrapf(zero - move_yaw, -PI, PI)
	var tb := wrapf(zero - move_yaw - PI, -PI, PI)
	# cost = how far the legs must turn off the run line; walking backward
	# costs BACK_COST more, so running at the target stays a forward run
	var cf := maxf(0.0, absf(tf) - TWIST_LIMIT)
	var cb := maxf(0.0, absf(tb) - TWIST_LIMIT) + BACK_COST
	var h := move_yaw
	var t := tf
	if cb < cf:
		backpedal = true
		h = move_yaw + PI
		t = tb
	if absf(t) > TWIST_LIMIT:
		h += signf(t) * (absf(t) - TWIST_LIMIT)
	game.heading_angle = wrapf(h, -PI, PI)


# BowAimModifier, each frame: the twist the pose needed. On the move that
# tells where the no-twist heading really is for this gait.
func note_twist(need: float) -> void:
	twist_need = need
	if move_blend < 0.9 or game.player_visual == null or game.flying:
		return
	var zero: float = game.player_visual.global_rotation.y + need
	_move_off = lerp_angle(_move_off, wrapf(game.cam_yaw - zero, -PI, PI), 0.05)


func drawing() -> bool:
	return state == State.DRAW


# Facing while the bow is up: the body turned so the arrow (not the chest)
# points along the camera yaw.
func aim_heading() -> float:
	return game.cam_yaw - _yaw_off


# Aim pitch in radians from the camera pitch (the follow camera's default
# 0.24 = level; dragging the view up aims up).
func aim_pitch() -> float:
	return clampf(0.24 - game.cam_pitch, -0.75, 0.85)


func aim_dir() -> Vector3:
	var ap := aim_pitch()
	return Vector3(sin(game.cam_yaw) * cos(ap), sin(ap), cos(game.cam_yaw) * cos(ap))


# Blends the follow camera toward the over-the-right-shoulder aim camera.
func camera_blend(follow_pos: Vector3, follow_look: Vector3) -> Array:
	if _follow != null and is_instance_valid(_follow) and Time.get_ticks_msec() < _follow_until:
		var at := _follow.global_position
		var back := _follow_vel.normalized() if _follow_vel.length() > 0.1 else Vector3.FORWARD
		return [at - back * 2.6 + Vector3(0.0, 0.7, 0.0), at + back * 1.5]
	if aim_blend <= 0.001 or game.player == null:
		return [follow_pos, follow_look]
	var d := aim_dir()
	var fwd := Vector3(sin(game.cam_yaw), 0.0, cos(game.cam_yaw))
	var right := fwd.cross(Vector3.UP).normalized()
	var pivot: Vector3 = game.player.global_position + Vector3(0.0, SHOULDER_Y, 0.0) + right * SHOULDER_RIGHT
	var pos := pivot - d * AIM_BACK + Vector3(0.0, 0.1, 0.0)
	var look := pivot + d * 25.0
	var e := aim_blend * aim_blend * (3.0 - 2.0 * aim_blend)
	return [follow_pos.lerp(pos, e), follow_look.lerp(look, e)]


func fov_offset() -> float:
	var e := aim_blend * aim_blend * (3.0 - 2.0 * aim_blend)
	return -AIM_FOV_DROP * e


func pose_weight() -> float:
	return aim_blend


# The arrow shelf sits a little above the fist line: learned at full draw in
# on_pose, BowAimModifier takes it off the spine pitch.
func pitch_trim() -> float:
	return _pitch_trim


# Starts a draw (right mouse down). False if it can't (no bow, no arrows...).
func begin_draw() -> bool:
	if state == State.DRAW or not _can_bow():
		return false
	if not _free_ammo() and (game.inventory == null or not game.inventory.has(AMMO)):
		if _toast_cd <= 0.0:
			game._toast(NO_ARROWS)
			_toast_cd = 1.5
		return false
	_ensure_rig()
	state = State.DRAW
	held = 0.0
	draw = 0.0
	_posed_draw = false
	if game.audio != null:
		game.audio.play_sfx("bow_draw", game.player.global_position)
	_hide_held_bow(true)
	return true


# Lets the string down without shooting: back to idle.
func cancel() -> void:
	if state == State.IDLE:
		return
	state = State.IDLE
	_draw_by_lmb = false
	held = 0.0
	draw = 0.0
	_clear_bow_clip()
	_hide_held_bow(false)


# Looses the nocked arrow (left click or released draw). True if an arrow flew.
func shoot() -> bool:
	if state != State.DRAW:
		return false
	if draw < ArrowRules.MIN_SHOT_DRAW:
		draw = ArrowRules.MIN_SHOT_DRAW
	var free := _free_ammo()
	if not free and (game.inventory == null or not game.inventory.has(AMMO)):
		game._toast(NO_ARROWS)
		cancel()
		return false
	if not free:
		game.inventory.remove(AMMO, 1)
	var from := _launch_point()
	var target: Vector3 = aim_target_override if aim_target_override != null else _crosshair_point(from)
	# lead the drop: the arrow lands where the crosshair points (in reach of
	# this draw; past it, a 45 degree lob the dotted path shows falling short)
	var dir := ArrowRules.aim_for(from, target, arrow_speed(draw)) if target.distance_to(from) > 0.5 else aim_dir()
	_spawn_arrow(from, dir * arrow_speed(draw), draw)
	var rg = _range()
	if rg != null:
		rg.on_shot(from)
	shot_count += 1
	_release_off = Vector3.ZERO
	if _posed_draw:
		_release_off = nock_world - bow_root.global_transform * ((_bow_top + _bow_bottom) * 0.5)
	state = State.RELEASE
	release_t = 0.0
	if game.audio != null:
		game.audio.play_sfx("bow_release", from)
	_play_twang()
	return true


# Test hook (Task 6): a full (or partial) draw and a shot at `target` right
# now, with no mouse. Gives the bow and an arrow if the bag lacks them.
func draw_and_shoot(target: Vector3, amount := 1.0) -> bool:
	if game.inventory != null:
		if not game.inventory.has("cung") and not game.inventory.has("cung_sung"):
			game.inventory.add("cung", 1)
		if not game.inventory.has(AMMO):
			game.inventory.add(AMMO, 1)
	if not is_bow(game.equipped):
		game.equip("cung_sung" if game.inventory != null and game.inventory.has("cung_sung") else "cung", false)
	if state != State.DRAW and not begin_draw():
		return false
	held = amount * draw_time()
	draw = clampf(amount, 0.0, 1.0)
	var to: Vector3 = target - game.player.global_position
	game.cam_yaw = atan2(to.x, to.z)
	game.heading_angle = aim_heading()
	# lead the target for the drop, so a test shot really lands on it
	var from := _launch_point()
	aim_target_override = target # shoot() leads the drop itself
	var ok := shoot()
	aim_target_override = null
	return ok


# Test hook: the same as pressing left mouse during the next physics frame.
func request_shot() -> void:
	_shoot_request = true


# F: picks up the nearest stuck arrow (1.5 m) or downed bird. True if taken.
func try_pickup() -> bool:
	if game.player == null:
		return false
	var p: Vector3 = game.player.global_position
	var best := -1
	var best_d := ArrowRules.PICKUP_RANGE
	for i in stuck.size():
		var n: Node3D = stuck[i].node
		if not is_instance_valid(n):
			continue
		var d := _flat_dist(p, _arrow_mid(n))
		if d <= best_d and absf(n.global_position.y - p.y) < 2.2:
			best_d = d
			best = i
	var bird := _nearest_downed(p)
	if bird != null and (best == -1 or _flat_dist(p, bird.global_position) < best_d):
		return pick_bird(bird)
	if best >= 0:
		var n: Node3D = stuck[best].node
		stuck.remove_at(best)
		n.queue_free()
		game.give_item(AMMO, 1)
		return true
	return false


func pick_bird(bird: Node3D) -> bool:
	if not downed.has(bird):
		return false
	var d: Dictionary = downed[bird]
	if not d.landed or d.picked:
		return false
	var n := ArrowRules.feathers(rng)
	game.give_item(FEATHER, n, false)
	if d.arrow != null and is_instance_valid(d.arrow):
		d.arrow.queue_free()
		d.arrow = null
		game.give_item(AMMO, 1, false)
	d.picked = true
	bird.visible = false
	game.award_xp(15, "Nhặt được %d lông chim" % n)
	return true


func prompt() -> String:
	if state == State.DRAW:
		if _draw_by_lmb:
			return "Thả chuột trái · Bắn  ·  Chuột phải · Hủy"
		return "Chuột trái / Thả chuột phải · Bắn  ·  Hạ cung"
	if game.player == null:
		return ""
	var p: Vector3 = game.player.global_position
	if _nearest_downed(p) != null:
		return "F · Nhặt lông chim"
	for s in stuck:
		if is_instance_valid(s.node) and _flat_dist(p, _arrow_mid(s.node)) <= ArrowRules.PICKUP_RANGE:
			return "F · Nhặt mũi tên"
	return ""


# A bird hit by an arrow: it leaves its loop and falls (also a test hook).
func hit_bird(bird: Node3D, arrow_vel: Vector3, arrow: Node3D = null) -> void:
	if bird == null or downed.has(bird):
		return
	scatter.erase(bird)
	_frozen.erase(bird)
	var axis := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.3, 0.3), rng.randf_range(-1.0, 1.0))
	if axis.length() < 0.1:
		axis = Vector3.RIGHT
	downed[bird] = {
		"vel": arrow_vel * 0.12 + Vector3(0.0, 1.2, 0.0),
		"axis": axis.normalized(),
		"rate": rng.randf_range(6.0, 9.0),
		"landed": false,
		"left": ArrowRules.RESPAWN_MINUTES,
		"picked": false,
		"arrow": arrow,
		"t": 0.0,
		# where it was struck: the loop in _update_life will already have
		# moved it on by next frame, so the fall starts from here
		"xf": bird.global_transform,
	}
	last_hit_bird = bird
	_bird_state(bird, "fall")


# --- frame ------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	_toast_cd -= delta
	_ensure_rig()
	_update_input(delta)
	var target_blend := 1.0 if state != State.IDLE else 0.0
	aim_blend = move_toward(aim_blend, target_blend, delta / AIM_IN_TIME)
	var v: Vector3 = game.player.velocity
	var moving: bool = game.flying or Vector2(v.x, v.z).length() > 0.6
	move_blend = move_toward(move_blend, 1.0 if moving else 0.0, delta * 5.0)
	_update_overlay_clip()
	_update_aim_path()
	hit_marker_t = maxf(0.0, hit_marker_t - delta)
	# birds first, so arrows are tested against where the birds really are
	# this frame (the loop in _update_life has just rewritten them)
	_update_downed(delta)
	_update_scatter(delta)
	_update_frozen()
	_update_arrows(delta)
	_update_stuck(delta)


func _process(_delta: float) -> void:
	# The modifier only runs while the skeleton is posed; keep the live bow
	# hidden when the bow is down even if no pose arrives this frame.
	if state == State.IDLE and bow_root != null and bow_root.visible:
		bow_root.visible = false
		nocked.visible = false


func _update_input(delta: float) -> void:
	var rmb: bool = (hold_override == 1) if hold_override >= 0 else Input.is_action_pressed("bow_draw")
	var rmb_just: bool = (hold_override == 1) if hold_override >= 0 else Input.is_action_just_pressed("bow_draw")
	var lmb_down: bool = Input.is_action_pressed("bow_shoot")
	var lmb_just: bool = _shoot_request or Input.is_action_just_pressed("bow_shoot")
	_shoot_request = false
	if state != State.IDLE and not _can_bow():
		cancel()
		return
	match state:
		State.IDLE:
			if is_bow(game.equipped):
				if rmb and (hold_override == 1 or rmb_just):
					_draw_by_lmb = false
					begin_draw()
				elif lmb_just:
					_draw_by_lmb = true
					begin_draw()
		State.DRAW:
			held += delta
			draw = clampf(held / draw_time(), 0.0, 1.0)
			if _draw_by_lmb:
				if rmb_just:
					cancel()
					return
				if not lmb_down:
					shoot()
			else:
				if lmb_just:
					shoot()
				elif not rmb:
					if draw >= 0.25:
						shoot()
					else:
						cancel()
		State.RELEASE:
			release_t += delta
			if release_t >= RELEASE_TIME:
				var keep: bool = (rmb if not _draw_by_lmb else lmb_down) and (_free_ammo() or (game.inventory != null and game.inventory.has(AMMO)))
				if keep:
					state = State.IDLE
					begin_draw() # still holding: nock the next arrow
				else:
					state = State.IDLE
					_draw_by_lmb = false
					_hide_held_bow(false)
					_clear_bow_clip()


func _range():
	return game.get("archery_range")


func _free_ammo() -> bool:
	var rg = _range()
	return rg != null and game.player != null and rg.free_ammo(game.player.global_position)


# The dotted path while drawn: all of it inside the range, the first few
# dots elsewhere (enough to see the line, the distance is still yours to judge).
func _update_aim_path() -> void:
	if aim_path == null:
		return
	if state != State.DRAW or draw < PATH_FROM_DRAW or game.player == null:
		aim_path.hide_path()
		return
	var from := _launch_point()
	var target := _crosshair_point(from)
	var speed := arrow_speed(draw)
	var vel := ArrowRules.aim_for(from, target, speed) * speed
	var pts := ArcheryAim.predict(from, vel, game.get_world_3d().direct_space_state, [game.player.get_rid()])
	var rg = _range()
	var full: bool = rg != null and rg.inside(game.player.global_position)
	aim_path.show_path(pts, pts.size() if full else PATH_SHORT, pts.size() < ArcheryAim.DOTS)


# A bullseye from far away: time slows a moment and the camera rides the arrow.
func _gold_moment(arrow: Node3D, vel: Vector3) -> void:
	_follow = arrow
	_follow_vel = vel
	_follow_until = Time.get_ticks_msec() + 700
	if game.get_tree().paused:
		return
	Engine.time_scale = 0.35
	game.get_tree().create_timer(0.3, true, false, true).timeout.connect(func():
		if Engine.time_scale < 1.0:
			Engine.time_scale = 1.0)


# Which bow clip the upper body shows and how far into it: the draw over
# draw_time(), then the hold looping, then the release. Idle (blending out)
# keeps the last frame.
func _update_overlay_clip() -> void:
	match state:
		State.DRAW:
			if held < draw_time():
				_ov_clip = "Bow_Draw"
				_ov_time = held / draw_time() * _clip_len("Bow_Draw")
			else:
				_ov_clip = "Bow_Hold"
				var l := _clip_len("Bow_Hold")
				_ov_time = fmod(held - draw_time(), l) if l > 0.0 else 0.0
		State.RELEASE:
			_ov_clip = "Bow_Release"
			_ov_time = clampf(release_t / RELEASE_TIME, 0.0, 1.0) * _clip_len("Bow_Release")


func _clip_len(clip: String) -> float:
	if _anim == null or not _anim.has_animation(clip):
		return 0.0
	return _anim.get_animation(clip).length


# Clears PlayerSkills' clip only if it is still one of ours (a parry or hurt
# clip that took over mid-draw is left to finish).
func _clear_bow_clip() -> void:
	if game.player_skills != null and str(game.player_skills._anim).begins_with("Bow_"):
		game.player_skills.play_clip("", 0.0)


func _can_bow() -> bool:
	if not is_bow(game.equipped) or game.player == null:
		return false
	if game.stats != null and game.stats.dead:
		return false
	if not game.climbing.is_empty() or not game.activity.is_empty() or game.movement_locked:
		return false
	if game.has_method("_bike_riding") and game._bike_riding():
		return false # BikePose owns the body while riding
	if game.fishing != null and game.fishing.active():
		return false
	if game.kame_charge > 0.0 or game.kame_beam_left > 0.0 or game.roll_left > 0.0:
		return false
	return true


# --- arrows -----------------------------------------------------------------

func _spawn_arrow(from: Vector3, vel: Vector3, d := 1.0) -> void:
	var node := arrow_proto.duplicate() as Node3D
	node.visible = true
	game.scene_root.add_child(node)
	_orient(node, from, vel)
	flying.append({"node": node, "pos": from, "vel": vel, "t": 0.0, "path": [from], "draw": d})


# The live enemies an arrow can strike (Combat's hittables: animals, crooks,
# ghosts, Bồn cầu nhảy; never villagers, friends or pets). They have no
# collision layer, so the world ray passes through them: they are tested as
# upright capsules instead.
func _foes() -> Array:
	var cb = game.get("combat")
	return cb._targets() if cb != null and cb.has_method("_targets") else []


# An enemy's body height for the arrow capsule (its Lì bar sits just over it).
static func _body_h(h) -> float:
	var cfg = h.get("cfg")
	var bar: float = float(cfg.get("bar_y", 1.4)) if cfg is Dictionary else 1.4
	return clampf(bar - 0.25, 0.35, 2.4)


# The first enemy the segment from→to strikes: [t 0..1, enemy] or [2.0, null].
func _foe_on(from: Vector3, to: Vector3) -> Array:
	var best_t := 2.0
	var best = null
	for h in _foes():
		var base: Vector3 = h.global_position
		var t := ArrowRules.capsule_hit_t(from, to, base, _body_h(h), float(h.get("hit_radius") if h.get("hit_radius") != null else 0.5) + ArrowRules.FOE_PAD)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = h
	return [best_t, best]


# An arrow in an enemy: Combat's blow (word, confetti, Lì, its outcome, XP),
# the shaft left sticking in the body for a while.
func _strike_foe(foe, node: Node3D, hit_pos: Vector3, vel: Vector3, d: float) -> void:
	var head := ArrowRules.is_head_shot(hit_pos.y, (foe.global_position as Vector3).y, _body_h(foe))
	var dmg := ArrowRules.damage(d, (1.2 if horn() else 1.0) * (ArrowRules.HEAD_MULT if head else 1.0))
	_orient(node, hit_pos + vel.normalized() * 0.12, vel) # the head buried 12 cm
	node.reparent(foe, true)
	stuck.append({"node": node, "t": ArrowRules.STUCK_LIFETIME - 8.0}) # gone 8 s later
	hit_marker_t = 0.45
	hit_marker_gold = head
	if game.audio != null:
		game.audio.play_sfx("stick_hit", hit_pos)
	var cb = game.get("combat")
	if cb != null and cb.has_method("_apply"):
		cb._apply(foe, dmg, Vector3(vel.x, 0.0, vel.z).normalized() * 3.0, {"arrow": true, "head": head})
	else:
		foe.take_hit(dmg, Vector3.ZERO, {"arrow": true})


func _orient(node: Node3D, pos: Vector3, dir: Vector3) -> void:
	if dir.length() < 0.001:
		return
	var up := Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3.RIGHT
	node.global_transform = Transform3D(Basis.looking_at(dir, up), pos)


func _update_arrows(delta: float) -> void:
	if flying.is_empty():
		return
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var keep: Array = []
	for a in flying:
		var node: Node3D = a.node
		if not is_instance_valid(node):
			continue
		a.t += delta
		var rg = _range()
		if rg != null:
			a.vel += ArcheryRules.wind_push(rg.wind_at(a.pos), delta)
		var r: Array = ArrowRules.step(a.pos, a.vel, delta)
		var from: Vector3 = a.pos
		var to: Vector3 = r[0]
		var seg := to.distance_to(from)
		var hit_t := 2.0
		var hit_pos := to
		var struck: Node3D = null
		# world geometry
		var q := PhysicsRayQueryParameters3D.create(from, to)
		q.exclude = [game.player.get_rid()]
		var res := space.intersect_ray(q)
		if not res.is_empty():
			hit_t = from.distance_to(res.position) / maxf(seg, 0.0001)
			hit_pos = res.position
		# terrain fallback (a gap in the trimesh, or under the ground)
		var g_to := _ground(to)
		if hit_t > 1.0 and to.y < g_to:
			var lo := 0.0
			var hi := 1.0
			for i in 10:
				var mid := (lo + hi) * 0.5
				var pm := from.lerp(to, mid)
				if pm.y < _ground(pm):
					hi = mid
				else:
					lo = mid
			hit_t = hi
			hit_pos = from.lerp(to, hi)
		# birds: a 0.45 m sphere around each
		for bird in game.birds:
			if not is_instance_valid(bird) or not bird.visible or downed.has(bird):
				continue
			var c: Vector3 = bird.global_position
			if ArrowRules.hits_sphere(from, to, c, ArrowRules.BIRD_RADIUS):
				var bt := from.distance_to(ArrowRules.closest_on_segment(c, from, to)) / maxf(seg, 0.0001)
				if bt < hit_t:
					hit_t = bt
					struck = bird
					hit_pos = ArrowRules.closest_on_segment(c, from, to)
		# enemies: upright capsules round each live one
		var fh: Array = _foe_on(from, to)
		var foe = null
		if float(fh[0]) < hit_t:
			hit_t = float(fh[0])
			foe = fh[1]
			struck = null
			hit_pos = from.lerp(to, hit_t)
		# the range's targets and balloons (they move: ask the range)
		var tgt: Dictionary = rg.arrow_hit(from, to) if rg != null else {}
		if not tgt.is_empty() and float(tgt.t) < hit_t:
			var vel_t: Vector3 = r[1]
			_orient(node, (tgt.pos as Vector3) + vel_t.normalized() * 0.08, vel_t)
			if tgt.get("node") != null:
				node.reparent(tgt.node, true)
			var info: Dictionary = rg.on_hit(tgt, node, (a.path[0] as Vector3).distance_to(tgt.pos))
			hit_marker_t = 0.45
			hit_marker_gold = int(info.get("score", 0)) >= 10
			if game.audio != null:
				game.audio.play_sfx("arrow_hit_wood", tgt.pos)
			if hit_marker_gold and (a.path[0] as Vector3).distance_to(tgt.pos) >= GOLD_SLOWMO_DIST:
				_gold_moment(node, vel_t)
			if bool(info.get("pop", false)):
				node.queue_free()
			else:
				stuck.append({"node": node, "t": ArrowRules.STUCK_LIFETIME - RANGE_STUCK_LIFE})
			continue
		var vel: Vector3 = r[1]
		_scatter_passed(from, to, vel)
		if foe != null:
			a.path.append(hit_pos)
			_strike_foe(foe, node, hit_pos, vel, float(a.get("draw", 1.0)))
			continue
		if struck != null:
			a.path.append(hit_pos)
			_scatter_path(a.path, struck)
			_orient(node, hit_pos, vel)
			node.reparent(struck, true)
			hit_bird(struck, vel, node)
			continue
		if hit_t <= 1.0:
			if game.audio != null:
				game.audio.play_sfx("arrow_hit_wood", hit_pos)
			a.path.append(hit_pos)
			_scatter_path(a.path, null)
			var dir := vel.normalized()
			_orient(node, hit_pos + dir * 0.1, vel) # the head buried 10 cm
			stuck.append({"node": node, "t": 0.0})
			last_stuck = node
			continue
		a.pos = to
		a.vel = vel
		if a.path.is_empty() or (a.path[a.path.size() - 1] as Vector3).distance_to(to) > 2.0:
			a.path.append(to)
		_orient(node, to, vel)
		if a.t > FLIGHT_MAX or to.y < -40.0:
			_scatter_path(a.path, null)
			node.queue_free()
			continue
		keep.append(a)
	flying = keep


func _ground(p: Vector3) -> float:
	return maxf(game._ground_height(p.x, p.z, p.y), -0.3)


func _update_stuck(delta: float) -> void:
	var keep: Array = []
	for s in stuck:
		if not is_instance_valid(s.node):
			continue
		s.t += delta
		if s.t >= ArrowRules.STUCK_LIFETIME:
			s.node.queue_free()
			continue
		keep.append(s)
	stuck = keep


# The shaft's middle (the node's origin is the tip, the shaft runs along +Z).
func _arrow_mid(n: Node3D) -> Vector3:
	return n.global_transform * Vector3(0.0, 0.0, ARROW_LEN * 0.5)


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _launch_point() -> Vector3:
	if _posed_draw and Engine.get_process_frames() - _pose_frame <= 2:
		return tip_world
	# along the aim, not the body: the archer stands side-on (yaw_off), so
	# "in front of the chest" is off to the side of the shot
	var f := Vector3(sin(game.cam_yaw), 0.0, cos(game.cam_yaw))
	return game.player.global_position + Vector3(0.0, 1.15, 0.0) + f * 0.55


# Where the crosshair (the camera's centre ray) points, skipping the first
# couple of metres so the archer's own shoulder never counts.
func _crosshair_point(from: Vector3) -> Vector3:
	var cam: Camera3D = game.camera
	if cam == null:
		return from + aim_dir() * 60.0
	var o := cam.global_position
	var d := -cam.global_basis.z.normalized()
	var start := o + d * (AIM_BACK + 0.6)
	var q := PhysicsRayQueryParameters3D.create(start, o + d * 250.0)
	q.exclude = [game.player.get_rid()]
	var res: Dictionary = game.get_world_3d().direct_space_state.intersect_ray(q)
	var end: Vector3 = res.position if not res.is_empty() else o + d * 120.0
	# an enemy in front of whatever the ray met: aim at its body, so the shot
	# leads onto it rather than onto the ground behind it
	var fh: Array = _foe_on(start, end)
	if fh[1] != null:
		var foe = fh[1]
		var p: Vector3 = start.lerp(end, float(fh[0]))
		var base: Vector3 = foe.global_position
		p.y = clampf(p.y, base.y + _body_h(foe) * 0.25, base.y + _body_h(foe) * 0.9)
		return p
	return end


# --- birds ------------------------------------------------------------------

func _bird_state(bird: Node3D, s: String) -> void:
	if game.realism != null and game.realism.get("fauna") != null:
		game.realism.fauna.set_bird_state(bird, s)


func _nearest_downed(p: Vector3) -> Node3D:
	var best: Node3D = null
	var best_d := BIRD_PICKUP
	for bird in downed:
		var d: Dictionary = downed[bird]
		if not d.landed or d.picked or not is_instance_valid(bird):
			continue
		var dist := _flat_dist(p, bird.global_position)
		if dist <= best_d and absf(bird.global_position.y - p.y) < 2.5:
			best_d = dist
			best = bird
	return best


func _update_downed(delta: float) -> void:
	var mode: String = game.clock.mode if game.clock != null else "system"
	for bird in downed.keys():
		if not is_instance_valid(bird):
			downed.erase(bird)
			continue
		var d: Dictionary = downed[bird]
		d.left -= ArrowRules.clock_minutes(delta, mode)
		if d.left <= 0.0:
			_respawn(bird)
			continue
		if d.landed:
			bird.global_transform = d.rest # the loop in _update_life rewrote it
			continue
		# falling: carry on from our own last transform, not the loop's
		var xf: Transform3D = d.get("xf", bird.global_transform)
		d.t += delta
		d.vel.y -= ArrowRules.GRAVITY * delta
		d.vel.x *= exp(-delta * 0.6)
		d.vel.z *= exp(-delta * 0.6)
		var p: Vector3 = xf.origin + d.vel * delta
		var basis: Basis = Basis(d.axis, d.rate * delta) * xf.basis
		var g := _ground(p) + 0.11 # the body's half-width: it comes to rest on its side
		if p.y <= g:
			p.y = g
			d.landed = true
			# lying on its left side (rolled 90°), keeping the heading the tumble ended on
			var z := basis.z
			var yaw := atan2(z.x, z.z)
			var body := Basis(Vector3.UP, yaw) * Basis(Vector3.BACK, deg_to_rad(90.0))
			d.rest = Transform3D(body.scaled_local(basis.get_scale()), p)
			bird.global_transform = d.rest
			_bird_state(bird, "down")
			continue
		d.xf = Transform3D(basis, p)
		bird.global_transform = d.xf


func _respawn(bird: Node3D) -> void:
	var d: Dictionary = downed[bird]
	# a bird left unpicked until it respawns takes its arrow with it: intentionally lost
	if d.arrow != null and is_instance_valid(d.arrow):
		d.arrow.queue_free()
	downed.erase(bird)
	bird.visible = true
	bird.rotation = Vector3.ZERO
	_bird_state(bird, "")


# Birds scatter from an arrow's path (spec: within 20 m of it) — once the
# arrow has gone past them, so a bird ahead of it never dodges its own hit.
func _scatter_passed(a: Vector3, b: Vector3, vel: Vector3) -> void:
	for bird in game.birds:
		if not is_instance_valid(bird) or downed.has(bird) or scatter.has(bird):
			continue
		var c: Vector3 = bird.global_position
		if (c - b).dot(vel) < 0.0 and ArrowRules.segment_distance(c, a, b) <= ArrowRules.SCATTER_RADIUS:
			_scatter_bird(bird, a, b)


# When the flight ends (stuck, hit or lost) every bird within 20 m of the
# whole path takes off.
func _scatter_path(path: Array, except: Node3D) -> void:
	for bird in game.birds:
		if not is_instance_valid(bird) or bird == except or downed.has(bird) or scatter.has(bird):
			continue
		var c: Vector3 = bird.global_position
		for i in range(path.size() - 1):
			if ArrowRules.segment_distance(c, path[i], path[i + 1]) <= ArrowRules.SCATTER_RADIUS:
				_scatter_bird(bird, path[i], path[i + 1])
				break


func _scatter_bird(bird: Node3D, a: Vector3, b: Vector3) -> void:
	scatter[bird] = {"vel": ArrowRules.flee_velocity(bird.global_position, a, b, rng.randf_range(6.0, 8.5)), "t": 0.0, "offset": Vector3.ZERO}
	_bird_state(bird, "flee")


func _update_scatter(delta: float) -> void:
	for bird in scatter.keys():
		if not is_instance_valid(bird) or downed.has(bird):
			scatter.erase(bird)
			continue
		var s: Dictionary = scatter[bird]
		s.t += delta
		if s.t <= ArrowRules.SCATTER_TIME:
			s.offset += s.vel * delta
			var v: Vector3 = s.vel
			bird.rotation = Vector3(-0.35, atan2(v.x, v.z), 0.0)
		else:
			# drift back onto the loop
			if not s.get("returning", false):
				s.returning = true
				_bird_state(bird, "")
			s.offset = s.offset * exp(-delta / 1.6)
			if s.offset.length() < 0.05:
				scatter.erase(bird)
				continue
		bird.position += s.offset


func _update_frozen() -> void:
	if not birds_frozen:
		_frozen.clear()
		return
	for bird in game.birds:
		if not is_instance_valid(bird) or downed.has(bird):
			continue
		if not _frozen.has(bird):
			_frozen[bird] = bird.transform
		bird.transform = _frozen[bird]


# --- the live bow in the left hand -------------------------------------------

func _hide_held_bow(hide: bool) -> void:
	var held_bow = game.held_tool_meshes.get(game.equipped)
	if held_bow != null and is_instance_valid(held_bow):
		held_bow.visible = (not hide) and is_bow(game.equipped)


func _ensure_rig() -> void:
	if _rig_ready:
		return
	var hand = game._player_hand()
	var info: Dictionary = game.player_rig.get("realism", {})
	if hand == null or info.is_empty():
		return
	var model: Node3D = info.get("model")
	var anim: AnimationPlayer = info.get("anim")
	if model == null or anim == null or not model.is_inside_tree():
		return
	var skels := model.find_children("", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	_skel = skels[0]
	if anim.has_animation("Bow_Hold"):
		var g: Array[Transform3D] = BowAnimations.sample_globals(_skel, anim.get_animation("Bow_Hold"), 0.0)
		var grip := (g[PlayerBones.find(_skel, "middle_01_l")].origin + g[PlayerBones.find(_skel, "middle_03_l")].origin) * 0.5
		var nock := (g[PlayerBones.find(_skel, "index_02_r")].origin + g[PlayerBones.find(_skel, "ring_02_r")].origin) * 0.5
		var dir := grip - nock
		var h := Vector2(dir.x, dir.z).length()
		_pitch0 = atan2(dir.y, h)
		_dir_skel_h = Vector3(dir.x, 0.0, dir.z).normalized()
		# the arrow's yaw against the body's facing, measured in world space
		var w := _skel.global_basis * _dir_skel_h
		var f: Vector3 = game.player_visual.global_basis.z if game.player_visual != null else Vector3.BACK
		_yaw_off = wrapf(atan2(w.x, w.z) - atan2(f.x, f.z), -PI, PI)
	_anim = anim
	_overlay = preload("res://game/UpperBodyOverlay.gd").new()
	_overlay.name = "WeaponOverlay"
	_overlay.source = self
	if game.has_method("aim_source"):
		_overlay.source_fn = game.aim_source
	_overlay.anim = anim
	_skel.add_child(_overlay)
	_skel.move_child(_overlay, 0) # first: FootIK plants the stance's feet and BowAim aims the overlaid pose after it
	_modifier = preload("res://game/life/activities/BowAimModifier.gd").new()
	_modifier.name = "BowAim"
	_modifier.archery = self
	_skel.add_child(_modifier)
	_rig_ready = true
	print("ARCHERY rig: yaw_off=%.1f deg pitch0=%.1f deg" % [rad_to_deg(_yaw_off), rad_to_deg(_pitch0)])


func _bone(skel: Skeleton3D, bone_name: String) -> Transform3D:
	var b := PlayerBones.find(skel, bone_name)
	var t := skel.global_transform * skel.get_bone_global_pose(b)
	return Transform3D(t.basis * PlayerBones.fix(skel, b).inverse(), t.origin) # the convention axes on a Meshy bone


func _fist(skel: Skeleton3D, side: String) -> Vector3:
	return (_bone(skel, "middle_01_" + side).origin + _bone(skel, "middle_03_" + side).origin) * 0.5


# Called by BowAimModifier with the final pose of this frame.
func on_pose(skel: Skeleton3D) -> void:
	if state == State.IDLE or bow_root == null:
		if bow_root != null:
			bow_root.visible = false
			nocked.visible = false
		return
	_pose_frame = Engine.get_process_frames()
	var grip := _fist(skel, "l")
	var hl := _bone(skel, "hand_l")
	var up := (hl.basis.z.normalized() * cos(deg_to_rad(8.0)) + hl.basis.y.normalized() * sin(deg_to_rad(8.0))).normalized()
	var fwd := grip - _bone(skel, "Head").origin
	fwd = fwd - up * fwd.dot(up)
	if up.is_normalized() and fwd.length_squared() > 1e-8:
		fwd = fwd.normalized()
		var bx := up.cross(fwd).normalized()
		bow_root.global_transform = Transform3D(Basis(bx, up, fwd), grip)
	else:
		# grip-to-head parallel to the bow's up (or a degenerate hand basis):
		# keep last frame's orientation rather than build a zero basis
		# (wave 4 final fix I2)
		bow_root.global_transform = Transform3D(bow_root.global_transform.basis, grip)
	up = bow_root.global_transform.basis.y
	var x := bow_root.global_transform.basis.x
	bow_root.visible = true
	grip_world = grip
	# the stave bends with the draw; after the loose it springs straight
	var bend := draw if state == State.DRAW else draw * exp(-release_t * 30.0)
	if absf(bend - _stave_bend) > 0.02:
		_build_stave(bend)
	var top := bow_root.global_transform * _bow_top
	var bottom := bow_root.global_transform * _bow_bottom
	var rest := (top + bottom) * 0.5
	var nock: Vector3
	if state == State.DRAW:
		nock = (_bone(skel, "index_02_r").origin + _bone(skel, "ring_02_r").origin) * 0.5
	else:
		# the loosed string snaps forward past rest and rings down
		var k := cos(release_t * 95.0) * exp(-release_t * 22.0)
		nock = rest + _release_off * k
	nock_world = nock
	_segment(string_a, top, nock)
	_segment(string_b, bottom, nock)
	if state == State.DRAW:
		var dir := (grip - nock).normalized()
		# rest the shaft on the top of the fist, on the bow's arrow side
		var shelf := grip + up * 0.035 + x * 0.012
		dir = (shelf - nock).normalized()
		tip_world = nock + dir * ARROW_LEN
		if draw >= 0.95:
			# close the small gap left by the arrow shelf and the pose's
			# breathing, so the drawn arrow lines up with the crosshair
			var err := asin(clampf(dir.y, -1.0, 1.0)) - aim_pitch()
			_pitch_trim = clampf(_pitch_trim + err * 0.15, -0.3, 0.3)
		_posed_draw = true
		_orient(nocked, tip_world, dir)
		nocked.visible = true
	else:
		nocked.visible = false


func _segment(mi: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var y := b - a
	var len := y.length()
	if len < 0.0001:
		mi.visible = false
		return
	mi.visible = true
	var yn := y / len
	var ref := Vector3.UP if absf(yn.y) < 0.95 else Vector3.RIGHT
	var xn := yn.cross(ref).normalized()
	var zn := xn.cross(yn).normalized()
	mi.global_transform = Transform3D(Basis(xn, y, zn), (a + b) * 0.5)


func _build_visuals() -> void:
	bow_root = Node3D.new()
	bow_root.name = "ArcheryBow"
	bow_root.visible = false
	game.scene_root.add_child(bow_root)
	bow_root.top_level = true
	stave_mi = MeshInstance3D.new()
	stave_mi.material_override = game._lit_material("#7a5a38")
	bow_root.add_child(stave_mi)
	_build_stave(0.0)
	var string_mat: Material = HeldToolMeshes.metal_material("#e8e2d0", 0.0, 0.6)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.0022
	cyl.bottom_radius = 0.0022
	cyl.height = 1.0
	cyl.radial_segments = 6
	cyl.rings = 1
	string_a = MeshInstance3D.new()
	string_a.mesh = cyl
	string_a.material_override = string_mat
	string_b = MeshInstance3D.new()
	string_b.mesh = cyl
	string_b.material_override = string_mat
	for s in [string_a, string_b]:
		s.top_level = true
		bow_root.add_child(s)
	arrow_proto = _build_arrow()
	arrow_proto.visible = false
	add_child(arrow_proto)
	nocked = _build_arrow()
	nocked.name = "NockedArrow"
	nocked.visible = false
	nocked.top_level = true
	bow_root.add_child(nocked)


# The bamboo stave: grip at the origin, limbs along ±Y, the belly toward +Z
# (the target) and the tips drawn back toward the archer as it bends.
func _build_stave(bend: float) -> void:
	_stave_bend = bend
	var n := 15
	var points := PackedVector3Array()
	var radii := PackedFloat32Array()
	var k := 0.13 + 0.07 * clampf(bend, 0.0, 1.0)
	for i in n:
		var s := lerpf(-1.0, 1.0, float(i) / float(n - 1))
		points.append(Vector3(0.0, s * BOW_HALF * (1.0 - 0.04 * bend * s * s), 0.02 - k * s * s))
		radii.append(lerpf(0.0065, 0.015, 1.0 - absf(s)))
	_bow_bottom = points[0]
	_bow_top = points[n - 1]
	stave_mi.mesh = HeldToolMeshes.tube_mesh(points, radii, 8)


# An arrow with its tip at the origin and the shaft along +Z: bamboo shaft,
# an iron head and three white fletches at the nock.
func _build_arrow() -> Node3D:
	var root := Node3D.new()
	root.name = "Arrow"
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.0045
	shaft.bottom_radius = 0.0045
	shaft.height = ARROW_LEN - 0.04
	shaft.radial_segments = 6
	shaft.rings = 1
	var smi := MeshInstance3D.new()
	smi.mesh = shaft
	smi.material_override = game._lit_material("#c9a86a")
	smi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	smi.position = Vector3(0.0, 0.0, 0.04 + (ARROW_LEN - 0.04) * 0.5)
	root.add_child(smi)
	var head := CylinderMesh.new()
	head.top_radius = 0.0
	head.bottom_radius = 0.011
	head.height = 0.05
	head.radial_segments = 6
	head.rings = 1
	var hmi := MeshInstance3D.new()
	hmi.mesh = head
	hmi.material_override = HeldToolMeshes.metal_material("#4a4845", 0.6, 0.45)
	hmi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	hmi.position = Vector3(0.0, 0.0, 0.025)
	root.add_child(hmi)
	var fl := BoxMesh.new()
	fl.size = Vector3(0.0015, 0.02, 0.09)
	var fmat: Material = game._lit_material("#ece8dc")
	for i in 3:
		var pivot := Node3D.new()
		pivot.rotation = Vector3(0.0, 0.0, TAU * float(i) / 3.0)
		pivot.position = Vector3(0.0, 0.0, ARROW_LEN - 0.07)
		root.add_child(pivot)
		var f := MeshInstance3D.new()
		f.mesh = fl
		f.material_override = fmat
		f.position = Vector3(0.0, 0.013, 0.0)
		pivot.add_child(f)
	return root


func _play_twang() -> void:
	if twang == null:
		return
	twang.play()
	var pb = twang.get_stream_playback()
	if pb == null or not (pb is AudioStreamGeneratorPlayback):
		return
	var rate := 22050.0
	var frames := int(rate * 0.22)
	var avail: int = pb.get_frames_available()
	frames = mini(frames, avail)
	for i in frames:
		var t := float(i) / rate
		var env := exp(-t * 26.0)
		var s := (sin(TAU * 196.0 * t) * 0.55 + sin(TAU * 392.0 * t) * 0.25 + sin(TAU * 588.0 * t) * 0.12) * env
		if i < 90:
			s += rng.randf_range(-0.5, 0.5) * (1.0 - float(i) / 90.0)
		pb.push_frame(Vector2(s, s) * 0.6)

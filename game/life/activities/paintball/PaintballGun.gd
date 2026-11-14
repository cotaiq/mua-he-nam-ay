extends Node
# game/life/activities/paintball/PaintballGun.gd — the player's paint marker
# (item sung_son, lent by the referee for a match). Held up at the ready
# (Gun_Aim on the upper body through the WeaponOverlay, the legs keep their
# own clip), right mouse aims over the shoulder, left mouse fires (FIRE_RATE a
# second while held), R reloads at the team's base. Shots leave the muzzle for
# the crosshair point, the drop led by ArrowRules.aim_for, through
# PaintballShots. It answers the same aim calls as Archery
# (SceneRebuilder.aim_source picks it while it is in the hands), so the camera,
# the crosshair, the spine twist and the run-and-aim legs are shared.

const ArrowRules = preload("res://game/life/activities/ArrowRules.gd")
const PaintballMeshes = preload("res://game/life/activities/paintball/PaintballMeshes.gd")
const PlayerBones = preload("res://game/PlayerBones.gd")

const ITEM := "sung_son"
const AMMO_MAX := 100
const FIRE_RATE := 5.0
const RELOAD_TIME := 1.6
const HIT_TIME := 0.6
const FIRE_CLIP_TIME := 0.3
const AIM_IN_TIME := 0.2
const AIM_FOV_DROP := 10.0
const SHOULDER_Y := 1.38
const SHOULDER_RIGHT := 0.55
const AIM_BACK := 2.0
const TWIST_LIMIT := deg_to_rad(80.0)
const BACK_COST := deg_to_rad(45.0)

var game
var ammo := AMMO_MAX
var aim_blend := 0.0
var move_blend := 0.0
var draw := 1.0 # the HUD crosshair reads it: a marker is always "drawn"
var backpedal := false
var twist_need := 0.0
var hit_marker_t := 0.0
var hit_marker_gold := false
var team := 0
var shots_fired := 0
var aim_override = null # tests: Vector3 the shots fly at instead of the crosshair
var hold_override := -1 # tests: -1 read the mouse, 0/1 forced

var _aiming := false
var _cool := 0.0
var _fire_t := 0.0
var _reload_t := 0.0
var _hit_t := 0.0
var _off := 0.0 # camera yaw minus the no-twist heading, learned
var _r_was := false
var _fire_request := false
var muzzle_world := Vector3.ZERO


func setup(scene) -> void:
	game = scene
	name = "PaintballGun"


func active() -> bool:
	return game != null and game.equipped == ITEM and game.player != null and not (game.stats != null and game.stats.dead)


func aiming() -> bool:
	return active() and _aiming and _reload_t <= 0.0


func aim_heading() -> float:
	return game.cam_yaw - _off


func aim_pitch() -> float:
	return clampf(0.24 - game.cam_pitch, -0.75, 0.85)


func aim_dir() -> Vector3:
	var ap := aim_pitch()
	return Vector3(sin(game.cam_yaw) * cos(ap), sin(ap), cos(game.cam_yaw) * cos(ap))


func pose_weight() -> float:
	return aim_blend if _reload_t <= 0.0 and _hit_t <= 0.0 else 0.0


func pitch_trim() -> float:
	return 0.0


func note_twist(need: float) -> void:
	twist_need = need
	if game.player_visual == null or game.flying:
		return
	var zero: float = game.player_visual.global_rotation.y + need
	_off = lerp_angle(_off, wrapf(game.cam_yaw - zero, -PI, PI), 0.08)


# Upper body: the ready / aim frame, the shooting loop for a moment after each
# shot, the reload, the flinch of a hit. Legs never (they keep walking).
func overlay_clip() -> String:
	if not active() and aim_blend <= 0.001:
		return ""
	if _hit_t > 0.0:
		return "Gun_Hit"
	if _reload_t > 0.0:
		return "Gun_Reload"
	if _fire_t > 0.0:
		return "Gun_Fire"
	return "Gun_Aim"


func overlay_time() -> float:
	if _hit_t > 0.0:
		return (1.0 - _hit_t / HIT_TIME) * HIT_TIME
	if _reload_t > 0.0:
		return (1.0 - _reload_t / RELOAD_TIME) * RELOAD_TIME
	if _fire_t > 0.0:
		return fmod(float(Time.get_ticks_msec()) / 1000.0, 0.8)
	return 0.0


func overlay_weights() -> Vector2:
	return Vector2(1.0 if active() else aim_blend, 0.0)


func steer_body(moving: bool, dir: Vector3) -> void:
	backpedal = false
	if not aiming():
		return
	if not moving:
		game.heading_angle = aim_heading()
		return
	var zero: float = game.cam_yaw - _off
	var move_yaw := atan2(dir.x, dir.z)
	var tf := wrapf(zero - move_yaw, -PI, PI)
	var tb := wrapf(zero - move_yaw - PI, -PI, PI)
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


func camera_blend(follow_pos: Vector3, follow_look: Vector3) -> Array:
	if aim_blend <= 0.001 or game.player == null:
		return [follow_pos, follow_look]
	var d := aim_dir()
	var fwd := Vector3(sin(game.cam_yaw), 0.0, cos(game.cam_yaw))
	var right := fwd.cross(Vector3.UP).normalized()
	var pivot: Vector3 = game.player.global_position + Vector3(0.0, SHOULDER_Y, 0.0) + right * SHOULDER_RIGHT
	var e := aim_blend * aim_blend * (3.0 - 2.0 * aim_blend)
	return [follow_pos.lerp(pivot - d * AIM_BACK + Vector3(0.0, 0.1, 0.0), e), follow_look.lerp(pivot + d * 25.0, e)]


func fov_offset() -> float:
	var e := aim_blend * aim_blend * (3.0 - 2.0 * aim_blend)
	return -AIM_FOV_DROP * e


# The flinch when a paint ball breaks on the player (the arena calls it).
func hit_react() -> void:
	_hit_t = HIT_TIME
	_fire_t = 0.0


# R at the base: a full hopper. False (with a toast) anywhere else.
func reload() -> bool:
	if not active() or _reload_t > 0.0 or ammo >= AMMO_MAX:
		return false
	var arena = game.get("paintball_arena")
	if arena == null or not arena.at_base(game.player.global_position, team):
		game._toast("Về trại của đội để nạp đạn (R).")
		return false
	_reload_t = RELOAD_TIME
	return true


func request_fire() -> void:
	_fire_request = true


func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	var on := active()
	var rmb: bool = (hold_override == 1) if hold_override >= 0 else Input.is_action_pressed("bow_draw")
	var lmb: bool = _fire_request or (on and Input.is_action_pressed("bow_shoot"))
	_fire_request = false
	_aiming = on and (rmb or lmb)
	aim_blend = move_toward(aim_blend, 1.0 if aiming() else 0.0, delta / AIM_IN_TIME)
	var v: Vector3 = game.player.velocity
	move_blend = move_toward(move_blend, 1.0 if (game.flying or Vector2(v.x, v.z).length() > 0.6) else 0.0, delta * 5.0)
	_cool = maxf(0.0, _cool - delta)
	_fire_t = maxf(0.0, _fire_t - delta)
	_hit_t = maxf(0.0, _hit_t - delta)
	hit_marker_t = maxf(0.0, hit_marker_t - delta)
	if _reload_t > 0.0:
		_reload_t -= delta
		if _reload_t <= 0.0:
			ammo = AMMO_MAX
	var r_now := Input.is_physical_key_pressed(KEY_R)
	if on and r_now and not _r_was:
		reload()
	_r_was = r_now
	if on and lmb and _cool <= 0.0 and _reload_t <= 0.0 and _hit_t <= 0.0:
		fire()


# One ball now (the cooldown is the caller's). False when the hopper is empty.
func fire() -> bool:
	if not active():
		return false
	if ammo <= 0:
		if _cool <= 0.0:
			game._toast("Hết đạn sơn! Về trại nạp đạn (R).")
		_cool = 0.6
		return false
	var arena = game.get("paintball_arena")
	var shots = arena.shots if arena != null else null
	if shots == null:
		return false
	ammo -= 1
	shots_fired += 1
	_cool = 1.0 / FIRE_RATE
	_fire_t = FIRE_CLIP_TIME
	var from: Vector3 = muzzle_world if muzzle_world != Vector3.ZERO else game.player.global_position + Vector3(0.0, 1.1, 0.0) + aim_dir() * 0.5
	var target: Vector3 = aim_override if aim_override != null else _crosshair_point(from)
	var speed: float = shots.SPEED
	var dir := ArrowRules.aim_for(from, target, speed) if target.distance_to(from) > 0.5 else aim_dir()
	# a little spread, more on the run
	var spread := deg_to_rad(0.8 + 1.6 * move_blend)
	dir = dir.rotated(Vector3.UP, randf_range(-spread, spread)).rotated(dir.cross(Vector3.UP).normalized(), randf_range(-spread, spread) * 0.6)
	shots.fire(from, dir * speed, team, "player")
	if game.audio != null:
		game.audio.play_sfx("paintball_shot", from)
	return true


func _crosshair_point(from: Vector3) -> Vector3:
	var cam: Camera3D = game.camera
	if cam == null:
		return from + aim_dir() * 40.0
	var o := cam.global_position
	var d := -cam.global_basis.z.normalized()
	var q := PhysicsRayQueryParameters3D.create(o + d * (AIM_BACK + 0.6), o + d * 120.0)
	q.exclude = [game.player.get_rid()]
	var res: Dictionary = game.get_world_3d().direct_space_state.intersect_ray(q)
	return res.position if not res.is_empty() else o + d * 60.0


# BowAimModifier, with this frame's final pose: the marker in the hands, the
# grip in the right palm, the barrel toward the left hand.
func on_pose(skel: Skeleton3D) -> void:
	var node: Node3D = game.held_tool_meshes.get(ITEM)
	if node == null or not active():
		return
	var rh := PlayerBones.find(skel, "hand_r")
	var lh := PlayerBones.find(skel, "hand_l")
	if rh < 0 or lh < 0:
		return
	var st := skel.global_transform
	var grip: Vector3 = st * (skel.get_bone_global_pose(rh) * PlayerBones.palm(skel, "r"))
	var fore: Vector3 = st * (skel.get_bone_global_pose(lh) * PlayerBones.palm(skel, "l"))
	var fwd := fore - grip
	if fwd.length() < 0.05:
		fwd = aim_dir()
	fwd = fwd.normalized()
	if aim_blend > 0.5:
		fwd = fwd.slerp(aim_dir(), 0.6).normalized() # down the sights when aiming
	var side := fwd.cross(Vector3.UP)
	side = side.normalized() if side.length() > 0.01 else Vector3.RIGHT
	var up := side.cross(fwd).normalized()
	if not node.top_level:
		node.top_level = true
	var scl := node.global_basis.get_scale()
	node.global_transform = Transform3D(Basis(-side, up, fwd).scaled(scl), grip - up * 0.02)
	var m := node.get_node_or_null("Muzzle") as Node3D
	if m != null:
		muzzle_world = m.global_position

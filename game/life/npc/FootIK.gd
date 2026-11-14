extends SkeletonModifier3D
# game/life/FootIK.gd — the player's feet on the drawn ground (wave 4 Task 1
# fix round 2), a SkeletonModifier3D run first on the player skeleton.
#
# 1. Sole lift: the UAL clips stand the ball-of-foot joint on the floor, but
#    this child mesh's sole is ~1.7 cm under that joint, so every standing
#    or walking foot sank that far. The body is raised by exactly that gap
#    (measured from the rig: ball joint rest height - skinned mesh bottom).
# 2. Ground alignment on uneven ground (mountain paths and slopes): each
#    foot's ball and heel are raycast onto the collision (which is the drawn
#    ground). The pelvis drops to let the lower foot reach its ground, and
#    the higher foot is lifted by a two-bone IK on its thigh and calf,
#    keeping the knee's bend plane and the foot's own orientation.
# The sole lift and the rise onto ground cover (1, and the pelvis rise in 2)
# stay at full weight whenever the player is on the floor with the body its
# own, one-shot clips included (bow aim, attacks, hits, meditating, eating,
# the chest, herb picking), so the feet never sink into the road mid-clip
# (wave 4 final fix I1). Only the slope part (the pelvis drop and the leg
# IK) fades out during a clip or a movement lock, where the clip owns the
# legs. Everything is off while riding (BikePose owns the body), seated at
# school, sleeping, climbing, flying, swimming or fainted.

const PlayerBones = preload("res://game/PlayerBones.gd")
const BowAnimations = preload("res://game/life/activities/BowAnimations.gd")
const REACH_DOWN := 0.14 # most a foot is pulled down / the pelvis drops, m
const REACH_UP := 0.36 # most a foot is lifted, m (a step up onto the 0.33 m school yard slab)
const RATE := 14.0 # smoothing, 1/s
const PERCH_MAX := 0.25 # m: a capsule held up this far over the ground under it is perched on an edge
const AIR_GRACE := 0.5 # s off the floor before the body lift lets go
const RISE_MAX := 0.4 # most the body is raised onto drawn ground cover, m (the school yard slab stands 0.33 m over the terrain)
# the feet's rays: the solid world (layer 1: terrain, floors, the mountain
# and cave) and the ray-only drawn ground cover (layer 19, GroundCover.gd);
# never VerifyGame's private reference copies (layer 20), so a test can't
# stand the feet on geometry the game doesn't have
const RAY_MASK := 1 | (1 << 18)

var game
var sole_lift := 0.0 # metres: the body raise that puts the clip's planted sole on the floor
var _ball_lift := 0.0 # the ball joint's height over its own sole (rig rest), metres
var _heel_lift := 0.0
var _anim: AnimationPlayer = null
var _idle_seen := 0 # Idle frames sampled for sole_lift
var _idle_low := INF
var _rise := 0.0 # smoothed rise onto drawn ground cover, metres
var _drop := 0.0 # smoothed slope drop of the pelvis, metres
var _foot := [0.0, 0.0] # smoothed per-foot lift, metres
var _w := 0.0 # slope part (pelvis drop + leg IK)
var _wb := 0.0 # body part (sole lift + rise onto ground cover)
var last_error := [0.0, 0.0] # sole to ground after the fix, metres (VerifyGame)
var _air_t := 0.0 # seconds since the player last stood on the floor


func setup(g, skel: Skeleton3D) -> void:
	game = g
	var s := skel.global_transform.basis.get_scale().y
	var low := 0.0
	var found := false
	for c in skel.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null:
			var ab := (c as MeshInstance3D).get_aabb()
			if ab.size.y > 1.0: # the body, not the eyes or hair
				low = ab.position.y if not found else minf(low, ab.position.y)
				found = true
	var ball := skel.get_bone_global_rest(PlayerBones.find(skel, "ball_l")).origin.y
	var heel := skel.get_bone_global_rest(PlayerBones.find(skel, "foot_l")).origin.y
	_ball_lift = maxf(0.0, (ball - low) * s) if found else 0.0
	_heel_lift = (heel - low) * s if found else 0.06
	# The UAL clips stand the ball joint on the floor (the sole 1.7 cm under
	# it); the Meshy player's clips stand the sole itself there. Assume the
	# rig's kind until the Idle clip has been seen (_sample_idle).
	sole_lift = 0.0 if skel.has_meta("bone_alias") else _ball_lift
	var info: Dictionary = g.player_rig.get("realism", {}) if g != null and g.get("player_rig") != null else {}
	_anim = info.get("anim") as AnimationPlayer


# The planted ball joint's height over the floor in the Idle clip (this
# frame's pose, before this modifier moves it): sole_lift is what the sole
# lacks to reach the floor. Sampled over the first 20 Idle frames on the floor.
func _sample_idle(skel: Skeleton3D, gt: Transform3D) -> void:
	if _idle_seen >= 20 or _anim == null or _anim.current_animation != "Idle":
		return
	var y := INF
	for side in ["l", "r"]:
		y = minf(y, (gt * skel.get_bone_global_pose(PlayerBones.find(skel, "ball_" + side)).origin).y - game.player.global_position.y)
	_idle_low = minf(_idle_low, y)
	_idle_seen += 1
	if _idle_seen == 20:
		sole_lift = clampf(_ball_lift - _idle_low, 0.0, _ball_lift)


# The body lift (sole + ground-cover rise): the player on the floor with the
# body its own.
func _body_enabled() -> bool:
	if game == null or game.player == null:
		return false
	# a bump off a kerb or a bench's edge lifts the capsule a few ticks: the
	# body stays up on the ground cover meanwhile (dropping it sank the feet
	# into the school yard slab); a jump (rising fast) or a fall longer than
	# AIR_GRACE lets go
	if not game.player.is_on_floor() and (_air_t > AIR_GRACE or game.player.velocity.y > 1.5):
		return false
	if game.has_method("_bike_riding") and game._bike_riding():
		return false
	if game.flying or not game.climbing.is_empty():
		return false
	if game.stats != null and game.stats.dead:
		return false
	if game.activity.get("id", "") == "swim":
		return false
	if "school" in game and game.school != null and "seated" in game.school and game.school.seated:
		return false
	if game.player_skills != null and game.player_skills.anim_override() == "LayToIdle":
		return false # lying down in bed (Home.sleep)
	return true


# The slope part (pelvis drop + leg IK): also not while a clip or a lock
# owns the legs.
func _enabled() -> bool:
	if not _body_enabled():
		return false
	if game.movement_locked or game.roll_left > 0.0:
		return false
	if game.player_skills != null and (game.player_skills.anim_override() != "" or game.player_skills.meditating):
		return false
	return true


func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if skel == null or game == null:
		return
	_air_t = 0.0 if game.player != null and game.player.is_on_floor() else _air_t + delta
	var body := _body_enabled()
	_w = move_toward(_w, 1.0 if body and _enabled() else 0.0, delta * 6.0)
	_wb = move_toward(_wb, 1.0 if body else 0.0, delta * 6.0)
	if _wb <= 0.0 and _w <= 0.0:
		return
	var gt := skel.global_transform
	var inv := gt.affine_inverse()
	var s := gt.basis.get_scale().y
	if _wb >= 1.0 and _w >= 1.0:
		_sample_idle(skel, gt)
	var up_s := (inv.basis * Vector3.UP).normalized() # skeleton space
	var space := skel.get_world_3d().direct_space_state
	# how far each foot's sole is off the ground under it (+ = in the ground),
	# and how low that ground lies under the foot against under the body
	var need := [0.0, 0.0]
	var under := [0.0, 0.0]
	var centre := _ray(space, game.player.global_position + Vector3(0.0, 0.45, 0.0), 0.9)
	for i in 2:
		var side := "l" if i == 0 else "r"
		var ball := gt * skel.get_bone_global_pose(PlayerBones.find(skel, "ball_" + side)).origin
		var heel := gt * skel.get_bone_global_pose(PlayerBones.find(skel, "foot_" + side)).origin
		var d := -INF
		var low := INF
		for pt in [[ball, _ball_lift], [heel, _heel_lift]]:
			var p: Vector3 = pt[0]
			var sole: float = p.y - float(pt[1]) + sole_lift
			var g := _ray(space, Vector3(p.x, maxf(sole, game.player.global_position.y) + 0.45, p.z), 0.9)
			if not is_nan(g):
				d = maxf(d, g - sole)
				low = minf(low, g)
		# (the reach applies to the leg after the body's rise, not to the
		# whole need: a heel on a kerb 24 cm over the collision, with the
		# body raised 8 cm onto the road, needs a 16 cm lift, not 12)
		need[i] = clampf(d, -REACH_DOWN, RISE_MAX + REACH_UP) if d > -INF else 0.0
		under[i] = low - centre if low < INF and not is_nan(centre) else 0.0
	# the body rises onto drawn ground cover over the collision it stands on
	# (roads, yards, floors: SceneRebuilder._ground_cover_setup), then drops
	# so the foot over the lower ground reaches it (the capsule holds the body
	# up on the higher ground); a foot in its swing doesn't count, only the
	# ground under it
	# ... or, with the capsule perched on a kerb's edge beside it (a canal
	# coping, a step), down to the ground under the body (a few cm to
	# PERCH_MAX; a deeper gap is something the rays don't see, a car roof)
	var gap: float = centre - game.player.global_position.y if not is_nan(centre) else 0.0
	var rise := clampf(gap, -REACH_DOWN, RISE_MAX) if gap > -PERCH_MAX else 0.0
	var drop := clampf(minf(float(under[0]), float(under[1])), -REACH_DOWN, 0.0)
	# up onto a slab at once (the feet must never be inside it), eased down
	_rise = rise if rise > _rise else lerpf(_rise, rise, minf(1.0, delta * RATE))
	_drop = lerpf(_drop, drop, minf(1.0, delta * RATE))
	var pelvis := _rise * _wb + _drop * _w # the pelvis offset applied this frame
	var pel := PlayerBones.find(skel, "pelvis")
	var par := skel.get_bone_parent(pel)
	var par_b := Basis.IDENTITY if par < 0 else skel.get_bone_global_pose(par).basis
	var shift := up_s * ((sole_lift * _wb + pelvis) / s)
	skel.set_bone_pose_position(pel, skel.get_bone_pose_position(pel) + par_b.inverse() * shift)
	# lift each foot by what the pelvis drop didn't cover
	for i in 2:
		var side := "l" if i == 0 else "r"
		var want: float = clampf(float(need[i]) - (_rise + _drop), 0.0, REACH_UP)
		# out of the ground at once, eased back down
		_foot[i] = want if want > float(_foot[i]) else lerpf(float(_foot[i]), want, minf(1.0, delta * RATE))
		var lift: float = float(_foot[i]) * _w
		if lift > 0.001:
			_lift_leg(skel, side, up_s * (lift / s))
		last_error[i] = float(need[i]) - pelvis - lift


# Two-bone lift of one leg: the ankle moves by `offset` (skeleton space); the
# thigh and calf turn in their own bend plane and the foot keeps its world
# orientation.
func _lift_leg(skel: Skeleton3D, side: String, offset: Vector3) -> void:
	var th := PlayerBones.find(skel, "thigh_" + side)
	var ca := PlayerBones.find(skel, "calf_" + side)
	var ft := PlayerBones.find(skel, "foot_" + side)
	var g_th := skel.get_bone_global_pose(th)
	var g_ca := skel.get_bone_global_pose(ca)
	var g_ft := skel.get_bone_global_pose(ft)
	var hip := g_th.origin
	var knee := g_ca.origin
	var ankle := g_ft.origin
	var a := hip.distance_to(knee)
	var c := knee.distance_to(ankle)
	var mid := (hip + ankle) * 0.5
	var pole := knee + (knee - mid).normalized() * a
	var r: Array = BowAnimations.Pose.ik(hip, a, c, ankle + offset, pole)
	var knee2: Vector3 = r[0]
	var ankle2: Vector3 = r[1]
	var th_b := Basis(Quaternion((knee - hip).normalized(), (knee2 - hip).normalized())) * g_th.basis
	var ca_b := Basis(Quaternion((ankle - knee).normalized(), (ankle2 - knee2).normalized())) * g_ca.basis
	_set_global(skel, th, th_b)
	_set_global(skel, ca, ca_b)
	_set_global(skel, ft, g_ft.basis)


func _ray(space: PhysicsDirectSpaceState3D, from: Vector3, depth: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(from, from - Vector3(0.0, depth, 0.0), RAY_MASK)
	q.exclude = [game.player.get_rid()]
	var hit := space.intersect_ray(q)
	return float(hit.position.y) if not hit.is_empty() else NAN


static func _set_global(skel: Skeleton3D, b: int, basis: Basis) -> void:
	var p := skel.get_bone_parent(b)
	var pb := Basis.IDENTITY if p < 0 else skel.get_bone_global_pose(p).basis
	skel.set_bone_pose_rotation(b, (pb.orthonormalized().inverse() * basis.orthonormalized()).get_rotation_quaternion())

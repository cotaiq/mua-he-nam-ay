extends SkeletonModifier3D
# game/life/BikePose.gd — the rider on the bicycle (wave 4 Task 1), a
# per-frame SkeletonModifier3D on the player skeleton like BowAimModifier.
#
# Every frame, after the AnimationPlayer, it rebuilds the whole body from the
# Idle clip's first frame (BowAnimations.Pose) and poses it on the bike:
#   - the pelvis sits on the saddle, the spine leans forward ~20°, and when
#     standing on the pedals (sprint) the pelvis rises and the torso rocks
#     from side to side with the crank;
#   - both legs are solved with the two-bone IK (Pose.ik): the ball of each
#     foot on its pedal as the crank turns, the knee pole forward and a bit
#     out, and the foot pitch following the pedal (ankling); at a stop one
#     foot stands on the ground instead and the hips slide toward it, and
#     walking the bike back both feet step on the ground (Bicycle's
#     foot_down / walk: the targets and the hip come from rider_targets);
#   - both fists are on the grips (Pose.hold_at) and follow the steering;
#   - the neck and head look ahead, keeping some of their roll level
#     against the lean.
# The bike's own lean and pitch reach the rider through the model's
# transform (Bicycle places the player model in the bike frame), so the
# rider leans into turns with the bike.
#
# Only one per-frame modifier owns the body at a time: Bicycle sets
# `active` and `influence` (the mount/dismount blend), and Archery refuses
# to draw while riding, so BowAimModifier never runs over a rider.

const BowAnimations = preload("res://game/life/activities/BowAnimations.gd")
const PlayerBones = preload("res://game/PlayerBones.gd")

# The bike frame (metres): origin on the ground between the wheels, +Z
# forward, +X the rider's left, +Y up. Bicycle builds its mesh from these.
const WHEEL_R := 0.28
const REAR_AXLE := Vector3(0.0, 0.28, -0.45)
const FRONT_AXLE := Vector3(0.0, 0.28, 0.45)
const BB := Vector3(0.0, 0.26, -0.05) # bottom bracket (crank axle)
const CRANK_LEN := 0.12
const PEDAL_X := 0.105 # pedal centre from the frame's mid-plane
const HIP_SEAT := Vector3(0.0, 0.765, -0.25) # hip joints' midpoint when seated
const SADDLE_TOP := Vector3(0.0, 0.672, -0.268)
const STAND_LIFT := Vector3(0.0, 0.1, 0.1) # hips up and forward when standing
const SOLE := 0.026 # ball bone above the pedal's centre (half the pedal + the sole)
const LEAN_FWD := 20.0 # degrees, hip-to-shoulder line from vertical

# A child's leg on this rig in metres (Quaternius UBC bones × the player's
# 0.6716 world scale): only the headless reach test uses these, the solver
# measures the real bones.
const THIGH_M := 0.288
const CALF_M := 0.308
const FOOT_M := 0.107

const SPINE := ["spine_01", "spine_02", "spine_03"]
const SPINE_LEAN := [0.9, 1.05, 1.1] # × LEAN_FWD for spine_01..03 (a slight rounded back)

var bike # game/life/Bicycle.gd
var _base = null # BowAnimations.Pose: Idle at t = 0
var _rest = null # BowAnimations.Pose: rest pose (upright reference bases)
var _len := {} # side -> [thigh, calf, foot] in skeleton units

# what the last posed frame achieved (VerifyGame reads these), world metres
var foot_error := [0.0, 0.0] # [left, right] ball bone to pedal target
var ball_world := [Vector3.ZERO, Vector3.ZERO] # [left, right] where the ball bones ended up
var hand_error := [0.0, 0.0] # [left, right] fist centre to grip
var posed_frame := -1
var keep_pose := false # CityLife: copy the posed bones out (last_rot/last_pos) to hold them after the solver is gone
var last_rot: Array = []
var last_pos: Array = []
# the rig's leg in world metres (Bicycle.rider_targets keeps a foot on the
# ground inside this reach): hip joint to ankle, ankle to ball, and the hip
# joints' half spacing
var leg_reach := 0.0
var foot_len := 0.0
var hip_half := 0.0
var _last_frame := Basis.IDENTITY # the last non-degenerate bike frame, skeleton space
var _fist_off := 0.0 # wrist to fist centre in the rest pose, skeleton units
var reach_gap := 0.0 # how far the grips stayed out of reach after the extra lean (metres; <= 0 reached)


# World-frame pedal position for a crank angle `a` (the right crank; 0 =
# straight up, turning forward). side +1 = left, -1 = right.
static func pedal_point(a: float, side: float) -> Vector3:
	var s := a if side < 0.0 else a + PI
	return BB + Vector3(side * PEDAL_X, CRANK_LEN * cos(s), CRANK_LEN * sin(s))


# Unit vector from the ankle to the ball of the foot, in the bike frame: the
# foot drops its heel over the top of the stroke and points the toes down
# through the bottom (ankling). A stopped crank (feet level) keeps it flat.
static func foot_dir(a: float, side: float, pedalling := true) -> Vector3:
	var s := a if side < 0.0 else a + PI
	var pitch := deg_to_rad(27.0 - (11.0 * cos(s) if pedalling else 0.0))
	return Vector3(0.0, -sin(pitch), cos(pitch))


func setup(skel: Skeleton3D, anim: AnimationPlayer) -> void:
	_rest = BowAnimations.Pose.new(skel)
	_base = BowAnimations.Pose.new(skel)
	if anim != null and anim.has_animation("Idle"):
		var idle: Animation = anim.get_animation("Idle")
		_base.sample(idle, 0.0, BowAnimations._prefix(idle))
	for side in ["l", "r"]:
		var t: Vector3 = _rest.glob[_rest.idx("thigh_" + side)].origin
		var c: Vector3 = _rest.glob[_rest.idx("calf_" + side)].origin
		var f: Vector3 = _rest.glob[_rest.idx("foot_" + side)].origin
		var b: Vector3 = _rest.glob[_rest.idx("ball_" + side)].origin
		_len[side] = [t.distance_to(c), c.distance_to(f), f.distance_to(b)]
	_fist_off = _rest.glob[_rest.idx("hand_l")].origin.distance_to(_rest.fist_centre("l"))


# The rider's thigh + calf in world metres (0 before the skeleton is in the
# tree): Bicycle.fit_leg sizes an NPC's bike from it.
func leg_length(skel: Skeleton3D) -> float:
	if skel == null or not skel.is_inside_tree() or not _len.has("l"):
		return 0.0
	return (float(_len.l[0]) + float(_len.l[1])) * skel.global_transform.basis.get_scale().x


func _process_modification_with_delta(_delta: float) -> void:
	var skel := get_skeleton()
	if skel == null or bike == null or _base == null:
		return
	var tg: Dictionary = bike.rider_targets()
	if tg.is_empty():
		return
	var inv := skel.global_transform.affine_inverse()
	var ib := inv.basis
	var fwd: Vector3 = (ib * (tg.fwd as Vector3)).normalized()
	var up: Vector3 = (ib * (tg.up as Vector3)).normalized()
	var left := up.cross(fwd).normalized()
	up = fwd.cross(left).normalized()
	var frame := Basis(left, up, fwd) # skeleton space; identity when seated square
	if left.length_squared() < 0.5 or fwd.length_squared() < 0.5:
		frame = _last_frame # fwd parallel to up: keep last frame's (wave 4 final fix I2)
	_last_frame = frame
	var p = _base.copy()
	var stand: float = tg.stand
	var rock: float = tg.rock # radians, + rolls the torso to the rider's left
	var lean: float = tg.lean
	var ws := skel.global_transform.basis.get_scale().x
	leg_reach = (float(_len.l[0]) + float(_len.l[1])) * ws
	foot_len = float(_len.l[2]) * ws
	hip_half = _rest.glob[_rest.idx("thigh_l")].origin.distance_to(_rest.glob[_rest.idx("thigh_r")].origin) * 0.5 * ws
	# a foot down: the hips are off the saddle, lower; the back straightens
	# so the shoulders stay back from the bars
	var fwd_k := 1.0 - 0.75 * float(tg.get("upright", 0.0))

	# pelvis and spine: lean forward, rock when standing
	var lean_pelvis := deg_to_rad(LEAN_FWD * fwd_k * (0.75 + 0.35 * stand))
	var roll := Basis(Vector3.BACK, -rock)
	var pel: int = p.idx("pelvis")
	p.set_global_basis(pel, frame * roll * Basis(Vector3.RIGHT, lean_pelvis) * _rest.glob[pel].basis)
	for i in SPINE.size():
		var b: int = p.idx(SPINE[i])
		var a := deg_to_rad(LEAN_FWD * fwd_k * float(SPINE_LEAN[i]) * (1.0 + 0.25 * stand))
		var twist := Basis(Vector3.UP, float(tg.steer) * 0.25 * float(i) / 2.0)
		p.set_global_basis(b, frame * Basis(Vector3.BACK, -rock * (1.0 - 0.3 * float(i))) * twist * Basis(Vector3.RIGHT, a) * _rest.glob[b].basis)
	# seat the hip joints on the target (moves the whole body)
	var hip: Vector3 = inv * (tg.hip as Vector3)
	var mid: Vector3 = (p.glob[p.idx("thigh_l")].origin + p.glob[p.idx("thigh_r")].origin) * 0.5
	var want: Vector3 = p.glob[pel].origin + (hip - mid)
	var parent: int = p.parent[pel]
	p.pos[pel] = want if parent < 0 else p.glob[parent].affine_inverse() * want
	p.fk()

	# a rig with shorter arms (the Meshy child) bends further over the bars until
	# both fists can reach their grips
	reach_gap = 0.0
	for it in 14:
		var gap := -1.0
		for side in ["l", "r"]:
			var sh: Vector3 = p.glob[p.idx("upperarm_" + side)].origin
			var grip_s: Vector3 = inv * (tg["grip_" + side] as Vector3)
			gap = maxf(gap, sh.distance_to(grip_s) - (p.reach(side) + _fist_off) * 0.97)
		reach_gap = gap
		if gap <= 0.0:
			break
		var tilt := Basis(frame.x, deg_to_rad(3.0))
		for bn in [SPINE[1], SPINE[2]]:
			var sb: int = p.idx(bn)
			p.set_global_basis(sb, tilt * p.glob[sb].basis)
		# and the shoulders come forward (the clavicles swing toward the bars)
		for side in ["l", "r"]:
			var cb: int = p.idx("clavicle_" + side)
			if cb >= 0:
				p.set_global_basis(cb, Basis(frame.y, deg_to_rad(-4.0 if side == "l" else 4.0)) * p.glob[cb].basis)

	# head: look ahead, level-ish against the lean, a glance into the turn
	var neck: int = p.idx("neck_01")
	var head: int = p.idx("Head")
	var level := Basis(Vector3.BACK, lean * 0.45)
	var look := Basis(Vector3.UP, float(tg.steer) * 0.5)
	p.set_global_basis(neck, frame * level * look * Basis(Vector3.RIGHT, deg_to_rad(LEAN_FWD * 0.45)) * _rest.glob[neck].basis)
	p.set_global_basis(head, frame * level * look * Basis(Vector3.RIGHT, deg_to_rad(6.0)) * _rest.glob[head].basis)

	# legs: ball of the foot on the pedal
	for side in ["l", "r"]:
		var sgn := 1.0 if side == "l" else -1.0
		var ball: Vector3 = inv * (tg["ball_" + side] as Vector3)
		var fdir: Vector3 = (ib * (tg["foot_dir_" + side] as Vector3)).normalized()
		_leg(p, side, ball, fdir, fwd, up, left * sgn)

	# arms: fists round the grips
	for side in ["l", "r"]:
		var sgn := 1.0 if side == "l" else -1.0
		var grip: Vector3 = inv * (tg["grip_" + side] as Vector3)
		var handle: Vector3 = (ib * (tg["grip_dir_" + side] as Vector3)).normalized()
		var sh: Vector3 = p.glob[p.idx("upperarm_" + side)].origin
		var pole: Vector3 = sh + (left * sgn * 0.7 - up * 0.45 - fwd * 0.35)
		p.curl(side, BowAnimations.CURL_GRIP)
		p.hold_at(side, grip, pole, handle, deg_to_rad(float(tg.get("grip_phi", 25.0))))

	for b in p.rot.size():
		skel.set_bone_pose_rotation(b, p.rot[b])
		skel.set_bone_pose_position(b, p.pos[b])
	if keep_pose:
		last_rot = p.rot.duplicate()
		last_pos = p.pos.duplicate()

	# measure what this frame achieved, in world metres
	var sg := skel.global_transform
	for i in 2:
		var side := "l" if i == 0 else "r"
		var ball_w := sg * skel.get_bone_global_pose(PlayerBones.find(skel, "ball_" + side)).origin
		foot_error[i] = ball_w.distance_to(tg["ball_" + side])
		ball_world[i] = ball_w
		var fist := sg * ((skel.get_bone_global_pose(PlayerBones.find(skel, "middle_01_" + side)).origin + skel.get_bone_global_pose(PlayerBones.find(skel, "middle_03_" + side)).origin) * 0.5)
		hand_error[i] = fist.distance_to(tg["grip_" + side])
	posed_frame = Engine.get_process_frames()


# Two-bone leg: thigh -> calf -> foot, the ankle placed so the ball of the
# foot lands on `ball` with the foot along `fdir`; the knee bends toward the
# front and a little out (`out` is the rider's outward side).
func _leg(p, side: String, ball: Vector3, fdir: Vector3, fwd: Vector3, up: Vector3, out: Vector3) -> void:
	var th: int = p.idx("thigh_" + side)
	var ca: int = p.idx("calf_" + side)
	var ft: int = p.idx("foot_" + side)
	var l: Array = _len[side]
	var root: Vector3 = p.glob[th].origin
	var ankle: Vector3 = ball - fdir * float(l[2])
	var pole: Vector3 = root + fwd * 1.0 + up * 0.25 + out * 0.12
	var r: Array = BowAnimations.Pose.ik(root, float(l[0]), float(l[1]), ankle, pole)
	var knee: Vector3 = r[0]
	var end: Vector3 = r[1]
	var ty := (knee - root).normalized()
	var cy := (end - knee).normalized()
	# the leg's hinge axis: normal of the hip-knee-ankle plane (+X with the
	# knee forward, like the rest pose); straight leg -> the rider's left
	var n := ty.cross(cy)
	if n.length() < 1e-3:
		n = up.cross(fwd)
	n = n.normalized()
	p.set_conv_basis(th, _bone_basis(ty, n))
	p.set_conv_basis(ca, _bone_basis(cy, n))
	var ft_o: Vector3 = p.glob[ft].origin
	var fy := (ball - ft_o).normalized()
	p.set_conv_basis(ft, _bone_basis(fy, n))


# A bone basis with its +Y along `y` and +X as close to `x` as possible (the
# rig's leg bones hinge about their local X).
static func _bone_basis(y: Vector3, x: Vector3) -> Basis:
	var xx := (x - y * x.dot(y)).normalized()
	if xx.length_squared() < 0.5: # x along y: any perpendicular, never a zero axis
		xx = y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	return Basis(xx, y, xx.cross(y))

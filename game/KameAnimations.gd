extends RefCounted
# Kamehameha clips keyframed on the Quaternius UBC skeleton, built like the
# bow clips (game/life/activities/BowAnimations.gd): each key starts from the
# UAL Idle clip at t = 0, then the stance, spine, shoulders and both arms are
# placed with the same Pose helpers (two-bone IK), so they play in the
# character's AnimationPlayer like any UAL clip.
#
#   Kame_Charge  wide stance, torso turned to the right, both hands cupped at
#                the right hip round the ball (looped, a small tremble)
#   Kame_Push    lunge (left foot forward, right leg driving back), torso
#                leaning in, BOTH arms thrust out with the wrists together and
#                the palms open toward the target (looped: the arms shudder
#                against the beam's push)
#
# Skeleton space: +Y up, the character faces +Z, its left side is +X.

const Pose = preload("res://game/life/activities/BowAnimations.gd").Pose

const LENGTHS := {"Kame_Charge": 0.6, "Kame_Push": 0.24}
const FINGERS := ["index", "middle", "ring", "pinky"] # the order of the curl tables
const CURL_CUP := [[14.0, 22.0, 14.0], [12.0, 20.0, 12.0], [14.0, 22.0, 14.0], [18.0, 24.0, 14.0]] # palms round the ball
const CURL_PALM := [[-4.0, 4.0, 2.0], [-2.0, 4.0, 2.0], [-2.0, 4.0, 2.0], [0.0, 6.0, 4.0]] # fingers open, pushing


static func build(skeleton: Skeleton3D, lib: AnimationLibrary) -> void:
	if skeleton == null or lib == null or not lib.has_animation("Idle"):
		return
	for bone in ["pelvis", "spine_01", "spine_03", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r", "upperarm_l", "hand_l", "upperarm_r", "hand_r", "middle_01_l", "middle_03_l"]:
		if skeleton.find_bone(bone) < 0:
			return
	var idle_anim: Animation = lib.get_animation("Idle")
	var prefix := _prefix(idle_anim)
	var idle := Pose.new(skeleton)
	idle.sample(idle_anim, 0.0, prefix)
	var clips := {"Kame_Charge": [], "Kame_Push": []}
	var charge_len: float = LENGTHS["Kame_Charge"]
	for i in 5:
		var ph := float(i) / 4.0 * TAU
		clips["Kame_Charge"].append([charge_len * float(i) / 4.0, charge_pose(idle, sin(ph), cos(ph * 2.0))])
	var push_len: float = LENGTHS["Kame_Push"]
	for i in 5:
		var ph := float(i) / 4.0 * TAU
		clips["Kame_Push"].append([push_len * float(i) / 4.0, push_pose(idle, sin(ph), cos(ph))])
	for clip_name in clips:
		var anim := _animation(idle, clips[clip_name], prefix, float(LENGTHS[clip_name]))
		anim.loop_mode = Animation.LOOP_LINEAR
		if lib.has_animation(clip_name):
			lib.remove_animation(clip_name)
		lib.add_animation(clip_name, anim)


# ---------------------------------------------------------------- poses

# Stance shared by both clips: pelvis down by `drop`, the left foot `front`
# ahead and out, the right foot `back` behind; both legs solved with IK and
# the feet kept flat as in Idle. `yaw` turns the hips (degrees, + = left).
static func _stance(p: Pose, drop: float, front: float, back: float, spread: float, yaw: float) -> void:
	var pel := p.idx("pelvis")
	var feet := {}
	for side in ["l", "r"]:
		feet[side] = p.glob[p.idx("foot_" + side)]
	# the pelvis goes down (and a little forward with the front foot)
	var want := p.glob[pel].origin + Vector3(0.0, -drop, front * 0.15)
	var parent := p.parent[pel]
	var pg := Transform3D.IDENTITY if parent < 0 else p.glob[parent]
	p.pos[pel] = pg.affine_inverse() * want
	p.fk()
	if yaw != 0.0:
		p.rotate_global("pelvis", Vector3.UP, yaw)
	var targets := {
		"l": (feet["l"] as Transform3D).origin + Vector3(spread, 0.0, front),
		"r": (feet["r"] as Transform3D).origin + Vector3(-spread, 0.0, -back),
	}
	for side in ["l", "r"]:
		var out := 1.0 if side == "l" else -1.0
		_leg(p, side, targets[side], Vector3(out * 0.35, 0.0, 1.0))
		# foot flat as it stood in Idle, toes turned out a little on the back foot
		var fb: Basis = (feet[side] as Transform3D).basis.orthonormalized()
		if side == "r":
			fb = Basis(Vector3.UP, deg_to_rad(-25.0)) * fb
		p.set_global_basis(p.idx("foot_" + side), fb)


# Thigh and calf aimed by two-bone IK so the ankle (foot bone) lands on
# `ankle`, the knee bending toward `knee_dir`. Each bone keeps its own roll:
# it is turned by the shortest arc from where it points to where it must.
static func _leg(p: Pose, side: String, ankle: Vector3, knee_dir: Vector3) -> void:
	var t := p.idx("thigh_" + side)
	var c := p.idx("calf_" + side)
	var f := p.idx("foot_" + side)
	var hip := p.glob[t].origin
	var a := hip.distance_to(p.glob[c].origin)
	var b := p.glob[c].origin.distance_to(p.glob[f].origin)
	var r: Array = Pose.ik(hip, a, b, ankle, hip + knee_dir)
	_aim_bone(p, t, p.glob[c].origin - hip, (r[0] as Vector3) - hip)
	_aim_bone(p, c, p.glob[f].origin - p.glob[c].origin, (r[1] as Vector3) - (r[0] as Vector3))


static func _aim_bone(p: Pose, b: int, from: Vector3, to: Vector3) -> void:
	if from.length() < 1e-5 or to.length() < 1e-5:
		return
	var u := from.normalized()
	var v := to.normalized()
	var axis := u.cross(v)
	if axis.length() < 1e-6:
		return
	var turn := Basis(axis.normalized(), u.angle_to(v))
	p.set_global_basis(b, turn * p.glob[b].basis.orthonormalized())


# The hand's fingers and palm normal in its own bone space, measured on the
# rig: fingers from the wrist to the middle knuckle, the palm side from
# which way the middle fingertip moves when the fingers curl.
static func _hand_axes(p: Pose, side: String) -> Array:
	var h := p.idx("hand_" + side)
	var hb := p.glob[h].basis.orthonormalized()
	var fingers := p.glob[p.idx("middle_01_" + side)].origin - p.glob[h].origin
	var q := p.copy()
	q.curl(side, [[60.0, 70.0, 50.0], [60.0, 70.0, 50.0], [60.0, 70.0, 50.0], [60.0, 70.0, 50.0]])
	var tip := p.idx("middle_03_" + side)
	var palm := q.glob[tip].origin - p.glob[tip].origin
	var fn := fingers.normalized()
	palm = (palm - fn * palm.dot(fn)).normalized()
	return [hb.inverse() * fn, hb.inverse() * palm]


# Fingers straightened to the bind pose (Idle keeps them in a loose fist),
# then curled by `curls` (degrees, as Pose.curl).
static func _open_hand(p: Pose, side: String, curls: Array) -> void:
	var rest := Pose.new(p.skel)
	for finger in FINGERS:
		for j in 3:
			var b := p.idx("%s_0%d_%s" % [finger, j + 1, side])
			if b >= 0:
				p.rot[b] = rest.rot[b]
	p.fk()
	p.curl(side, curls)


# Turns the hand so its fingers point along `fingers` and its palm faces
# `palm` (both skeleton space).
static func _orient_hand(p: Pose, side: String, axes: Array, fingers: Vector3, palm: Vector3) -> void:
	var fl: Vector3 = axes[0]
	var pl: Vector3 = axes[1]
	pl = (pl - fl * pl.dot(fl)).normalized()
	var local := Basis(fl, pl, fl.cross(pl))
	var fw := fingers.normalized()
	var pw := (palm - fw * palm.dot(fw)).normalized()
	var world := Basis(fw, pw, fw.cross(pw))
	p.set_global_basis(p.idx("hand_" + side), world * local.inverse())


static func charge_pose(idle: Pose, tremble: float, breathe: float) -> Pose:
	var p := idle.copy()
	var axes_l := _hand_axes(p, "l")
	var axes_r := _hand_axes(p, "r")
	_stance(p, 0.11, 0.2, 0.16, 0.1, -10.0)
	# torso wound up to the right, leaning a little, chest breathing
	p.rotate_global("spine_01", Vector3.UP, -10.0)
	p.rotate_global("spine_02", Vector3.UP, -14.0)
	p.rotate_global("spine_03", Vector3.UP, -12.0 + 0.6 * tremble)
	p.rotate_global("spine_02", Vector3.RIGHT, 6.0)
	p.rotate_global("spine_03", Vector3.RIGHT, 2.0 + 0.8 * breathe)
	# the head turns back to the front, eyes on the target
	p.rotate_global("neck_01", Vector3.UP, 16.0)
	p.rotate_global("Head", Vector3.UP, 18.0)
	p.rotate_global("Head", Vector3.RIGHT, 4.0)
	p.rotate_global("clavicle_r", Vector3.UP, -8.0)
	p.rotate_global("clavicle_l", Vector3.UP, -10.0)
	# the ball sits by the right hip; the right palm under it, the left over it
	var hip := p.glob[p.idx("spine_01")].origin
	var ball := hip + Vector3(-0.2, 0.06, 0.06)
	var s_l := p.glob[p.idx("upperarm_l")].origin
	var s_r := p.glob[p.idx("upperarm_r")].origin
	_open_hand(p, "l", CURL_CUP)
	_open_hand(p, "r", CURL_CUP)
	var w := 0.004 * tremble
	p.arm("r", ball + Vector3(-0.02, -0.08 + w, -0.07), s_r + Vector3(-0.6, -0.4, -0.8), Vector3.BACK, 0.0)
	p.arm("l", ball + Vector3(0.02, 0.08 - w, -0.07), s_l + Vector3(0.2, -0.6, -1.0), Vector3.BACK, 0.0)
	_orient_hand(p, "r", axes_r, Vector3(0.15, 0.2, 1.0), Vector3(0.1, 1.0, 0.1))
	_orient_hand(p, "l", axes_l, Vector3(0.15, -0.15, 1.0), Vector3(0.0, -1.0, 0.1))
	return p


static func push_pose(idle: Pose, shake: float, shake2: float) -> Pose:
	var p := idle.copy()
	var axes_l := _hand_axes(p, "l")
	var axes_r := _hand_axes(p, "r")
	_stance(p, 0.13, 0.26, 0.3, 0.08, 0.0)
	# the whole torso leans into the beam
	p.rotate_global("spine_01", Vector3.RIGHT, 6.0)
	p.rotate_global("spine_02", Vector3.RIGHT, 6.0 + 0.5 * shake)
	p.rotate_global("spine_03", Vector3.RIGHT, 4.0)
	p.rotate_global("neck_01", Vector3.RIGHT, -8.0)
	p.rotate_global("Head", Vector3.RIGHT, -6.0 + 0.6 * shake2)
	# shoulders driven forward behind the arms
	p.rotate_global("clavicle_l", Vector3.UP, -14.0)
	p.rotate_global("clavicle_r", Vector3.UP, 14.0)
	# square the chest to the target: Idle leaves it a little turned, and
	# with one shoulder ahead that arm would have to bend to meet the other
	var sq := p.glob[p.idx("upperarm_l")].origin - p.glob[p.idx("upperarm_r")].origin
	var turn := rad_to_deg(atan2(sq.z, sq.x))
	p.rotate_global("spine_02", Vector3.UP, turn * 0.5)
	p.rotate_global("spine_03", Vector3.UP, turn * 0.5)
	var s_l := p.glob[p.idx("upperarm_l")].origin
	var s_r := p.glob[p.idx("upperarm_r")].origin
	var mid := (s_l + s_r) * 0.5
	# wrists together in front of the chest (heels of the hands touching), as
	# far out as the shorter reach allows: Idle leaves the chest a little
	# turned, so one shoulder sits ahead of the other and both arms must
	# still end at the same point, nearly straight
	var w_l := Vector3(mid.x + 0.035, mid.y - 0.04, 0.0)
	var w_r := Vector3(mid.x - 0.035, mid.y - 0.04, 0.0)
	var z := INF
	for pair in [[s_l, w_l, p.reach("l")], [s_r, w_r, p.reach("r")]]:
		var s: Vector3 = pair[0]
		var w: Vector3 = pair[1]
		var r: float = float(pair[2]) * 0.97
		var flat := Vector2(w.x - s.x, w.y - s.y).length_squared()
		z = minf(z, s.z + sqrt(maxf(0.0, r * r - flat)))
	w_l.z = z
	w_r.z = z
	# shaking a little against the push
	var j := Vector3(0.0, 0.006 * shake, -0.008 * shake2)
	_open_hand(p, "l", CURL_PALM)
	_open_hand(p, "r", CURL_PALM)
	p.arm("l", w_l + j, s_l + Vector3(0.5, -1.0, -0.2), Vector3.LEFT, 0.0)
	p.arm("r", w_r + j, s_r + Vector3(-0.5, -1.0, -0.2), Vector3.RIGHT, 0.0)
	# palms open toward the target, fingers up-and-forward and fanned outward
	_orient_hand(p, "l", axes_l, Vector3(0.4, 0.8, 0.5), Vector3.BACK)
	_orient_hand(p, "r", axes_r, Vector3(-0.4, 0.8, 0.5), Vector3.BACK)
	return p


# ---------------------------------------------------------------- clip

static func _prefix(anim: Animation) -> String:
	for t in anim.get_track_count():
		var path := anim.track_get_path(t)
		if path.get_subname_count() > 0:
			return str(path.get_concatenated_names())
	return "Armature/Skeleton3D"


# Rotation tracks for every bone a key moved (plus Idle's own tracks held
# still) and the pelvis position, which the stance lowers.
static func _animation(idle: Pose, keys: Array, prefix: String, length: float) -> Animation:
	var anim := Animation.new()
	anim.length = length
	for b in idle.rot.size():
		var changed := false
		for key in keys:
			if not (key[1] as Pose).rot[b].is_equal_approx(idle.rot[b]):
				changed = true
				break
		if not changed and not idle.tracked.has(b):
			continue
		var t := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(t, NodePath(prefix + ":" + idle.skel.get_bone_name(b)))
		anim.track_set_interpolation_type(t, Animation.INTERPOLATION_CUBIC if changed else Animation.INTERPOLATION_LINEAR)
		if changed:
			for key in keys:
				anim.rotation_track_insert_key(t, float(key[0]), (key[1] as Pose).rot[b])
		else:
			anim.rotation_track_insert_key(t, 0.0, idle.rot[b])
	var pelvis := idle.idx("pelvis")
	if pelvis >= 0:
		var t := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(t, NodePath(prefix + ":pelvis"))
		for key in keys:
			anim.position_track_insert_key(t, float(key[0]), (key[1] as Pose).pos[pelvis])
	return anim

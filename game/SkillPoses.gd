extends RefCounted
# Cast poses of the skill pack, keyframed on the UBC skeleton like the
# Kamehameha clips (game/KameAnimations.gd, whose stance / IK / hand helpers
# they share): each key starts from the UAL Idle clip at t = 0, and every clip
# loops with a small breath or tremble so a held pose never freezes.
#
#   Skill_Guard   Lá Chắn Tre Xanh: braced stance, forearms crossed before the
#                 chest, palms open outward
#   Skill_Raise   Hào Quang Hồi Phục: upright, chest lifted, both hands open in
#                 front, palms up to take the light
#   Skill_Summon  Triệu Hồi Đom Đóm: both arms raised in a V, palms up, head up
#   Skill_Spin    Lốc Gió Đồng Quê: wide stance, arms out level (the body is
#                 spun by PlayerSkills)
#   Skill_Slam    Bước Nhảy Sao landing: deep crouch, right fist on the ground,
#                 left arm thrown back
# Cầu Nước reuses Kame_Push (both palms out).
#
# Skeleton space: +Y up, the character faces +Z, its left side is +X.

const K = preload("res://game/KameAnimations.gd")
const Pose = preload("res://game/life/activities/BowAnimations.gd").Pose
const CURL_GRIP := [[62.0, 78.0, 48.0], [70.0, 82.0, 50.0], [76.0, 84.0, 50.0], [82.0, 84.0, 48.0]]
const CURL_OPEN := [[2.0, 8.0, 4.0], [2.0, 8.0, 4.0], [4.0, 10.0, 6.0], [6.0, 12.0, 8.0]]
const CURL_SOFT := [[10.0, 18.0, 10.0], [10.0, 18.0, 10.0], [12.0, 20.0, 12.0], [14.0, 22.0, 12.0]]
const LENGTH := 0.8


static func build(skeleton: Skeleton3D, lib: AnimationLibrary) -> void:
	if skeleton == null or lib == null or not lib.has_animation("Idle"):
		return
	for bone in ["pelvis", "spine_01", "spine_02", "spine_03", "neck_01", "Head", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r", "upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r", "middle_01_l", "middle_03_l", "middle_01_r", "middle_03_r"]:
		if skeleton.find_bone(bone) < 0:
			return
	var idle_anim: Animation = lib.get_animation("Idle")
	var prefix := K._prefix(idle_anim)
	var idle := Pose.new(skeleton)
	idle.sample(idle_anim, 0.0, prefix)
	var makers := {
		"Skill_Guard": guard_pose,
		"Skill_Raise": raise_pose,
		"Skill_Summon": summon_pose,
		"Skill_Spin": spin_pose,
		"Skill_Slam": slam_pose,
	}
	for clip_name in makers:
		var keys: Array = []
		for i in 5:
			var ph := float(i) / 4.0 * TAU
			keys.append([LENGTH * float(i) / 4.0, (makers[clip_name] as Callable).call(idle, sin(ph), cos(ph))])
		var anim := K._animation(idle, keys, prefix, LENGTH)
		anim.loop_mode = Animation.LOOP_LINEAR
		if lib.has_animation(clip_name):
			lib.remove_animation(clip_name)
		lib.add_animation(clip_name, anim)


# ---------------------------------------------------------------- helpers

# Arm `side` reaching from its shoulder along `dir` to `k` of its length,
# elbow toward `pole_off` (relative to the shoulder).
static func _reach(p: Pose, side: String, dir: Vector3, k: float, pole_off: Vector3, handle: Vector3) -> void:
	var s := p.glob[p.idx("upperarm_" + side)].origin
	p.arm(side, s + dir.normalized() * p.reach(side) * k, s + pole_off, handle, 0.0)


static func _square_chest(p: Pose) -> void:
	var sq := p.glob[p.idx("upperarm_l")].origin - p.glob[p.idx("upperarm_r")].origin
	var turn := rad_to_deg(atan2(sq.z, sq.x))
	p.rotate_global("spine_02", Vector3.UP, turn * 0.5)
	p.rotate_global("spine_03", Vector3.UP, turn * 0.5)


# ---------------------------------------------------------------- poses

static func guard_pose(idle: Pose, a: float, b: float) -> Pose:
	var p := idle.copy()
	var ax_l := K._hand_axes(p, "l")
	var ax_r := K._hand_axes(p, "r")
	K._stance(p, 0.09, 0.14, 0.12, 0.08, 0.0)
	_square_chest(p)
	p.rotate_global("spine_02", Vector3.RIGHT, 6.0 + 0.4 * a)
	p.rotate_global("spine_03", Vector3.RIGHT, 3.0)
	p.rotate_global("neck_01", Vector3.RIGHT, -4.0)
	p.rotate_global("Head", Vector3.RIGHT, -3.0)
	p.rotate_global("clavicle_l", Vector3.UP, -8.0)
	p.rotate_global("clavicle_r", Vector3.UP, 8.0)
	# forearms crossed before the chest: each wrist on the other side
	var chest := p.glob[p.idx("spine_03")].origin
	var j := Vector3(0.0, 0.004 * a, 0.004 * b)
	K._open_hand(p, "l", CURL_OPEN)
	K._open_hand(p, "r", CURL_OPEN)
	var s_l := p.glob[p.idx("upperarm_l")].origin
	var s_r := p.glob[p.idx("upperarm_r")].origin
	p.arm("l", chest + Vector3(-0.07, 0.13, 0.27) + j, s_l + Vector3(0.6, -0.8, 0.2), Vector3.UP, 0.0)
	p.arm("r", chest + Vector3(0.07, 0.1, 0.3) + j, s_r + Vector3(-0.6, -0.8, 0.2), Vector3.UP, 0.0)
	K._orient_hand(p, "l", ax_l, Vector3(-0.3, 1.0, 0.1), Vector3(0.0, 0.0, 1.0))
	K._orient_hand(p, "r", ax_r, Vector3(0.3, 1.0, 0.1), Vector3(0.0, 0.0, 1.0))
	return p


static func raise_pose(idle: Pose, a: float, b: float) -> Pose:
	var p := idle.copy()
	var ax_l := K._hand_axes(p, "l")
	var ax_r := K._hand_axes(p, "r")
	K._stance(p, 0.02, 0.05, 0.05, 0.06, 0.0)
	_square_chest(p)
	# chest lifted, head up into the light, breathing slowly
	p.rotate_global("spine_02", Vector3.RIGHT, -4.0 - 1.0 * a)
	p.rotate_global("spine_03", Vector3.RIGHT, -3.0)
	p.rotate_global("neck_01", Vector3.RIGHT, -6.0)
	p.rotate_global("Head", Vector3.RIGHT, -10.0 - 1.5 * a)
	K._open_hand(p, "l", CURL_SOFT)
	K._open_hand(p, "r", CURL_SOFT)
	var lift := 0.03 * a
	_reach(p, "l", Vector3(0.45, -0.55 + lift, 0.75), 0.92, Vector3(0.6, -0.6, -0.4), Vector3.LEFT)
	_reach(p, "r", Vector3(-0.45, -0.55 + lift, 0.75), 0.92, Vector3(-0.6, -0.6, -0.4), Vector3.RIGHT)
	K._orient_hand(p, "l", ax_l, Vector3(0.35, 0.05, 1.0), Vector3.UP)
	K._orient_hand(p, "r", ax_r, Vector3(-0.35, 0.05, 1.0), Vector3.UP)
	return p


static func summon_pose(idle: Pose, a: float, b: float) -> Pose:
	var p := idle.copy()
	var ax_l := K._hand_axes(p, "l")
	var ax_r := K._hand_axes(p, "r")
	K._stance(p, 0.03, 0.08, 0.06, 0.08, 0.0)
	_square_chest(p)
	p.rotate_global("spine_02", Vector3.RIGHT, -6.0)
	p.rotate_global("spine_03", Vector3.RIGHT, -4.0 - 0.8 * a)
	p.rotate_global("neck_01", Vector3.RIGHT, -8.0)
	p.rotate_global("Head", Vector3.RIGHT, -14.0)
	# shoulders up with the arms
	p.rotate_global("clavicle_l", Vector3.BACK, -14.0)
	p.rotate_global("clavicle_r", Vector3.BACK, 14.0)
	K._open_hand(p, "l", CURL_OPEN)
	K._open_hand(p, "r", CURL_OPEN)
	var sway := 0.04 * b
	_reach(p, "l", Vector3(0.55 + sway, 1.0, 0.3), 0.94, Vector3(1.0, 0.0, -0.5), Vector3.LEFT)
	_reach(p, "r", Vector3(-0.55 - sway, 1.0, 0.3), 0.94, Vector3(-1.0, 0.0, -0.5), Vector3.RIGHT)
	K._orient_hand(p, "l", ax_l, Vector3(0.45, 1.0, 0.25), Vector3(0.0, 0.5, 1.0))
	K._orient_hand(p, "r", ax_r, Vector3(-0.45, 1.0, 0.25), Vector3(0.0, 0.5, 1.0))
	return p


static func spin_pose(idle: Pose, a: float, b: float) -> Pose:
	var p := idle.copy()
	var ax_l := K._hand_axes(p, "l")
	var ax_r := K._hand_axes(p, "r")
	K._stance(p, 0.1, 0.1, 0.1, 0.16, 0.0)
	_square_chest(p)
	p.rotate_global("spine_02", Vector3.RIGHT, 4.0)
	p.rotate_global("Head", Vector3.RIGHT, -4.0)
	K._open_hand(p, "l", CURL_OPEN)
	K._open_hand(p, "r", CURL_OPEN)
	# arms out level, sweeping a little as the body turns
	var sweep := 0.08 * a
	_reach(p, "l", Vector3(1.0, -0.08, 0.2 + sweep), 0.95, Vector3(0.2, -1.0, -0.3), Vector3.BACK)
	_reach(p, "r", Vector3(-1.0, -0.08, 0.2 - sweep), 0.95, Vector3(-0.2, -1.0, -0.3), Vector3.BACK)
	K._orient_hand(p, "l", ax_l, Vector3(1.0, 0.05, 0.15), Vector3.DOWN)
	K._orient_hand(p, "r", ax_r, Vector3(-1.0, 0.05, 0.15), Vector3.DOWN)
	return p


static func slam_pose(idle: Pose, a: float, b: float) -> Pose:
	var p := idle.copy()
	var ax_l := K._hand_axes(p, "l")
	# deep crouch: left foot forward, right knee low behind
	K._stance(p, 0.3, 0.16, 0.2, 0.12, 0.0)
	p.rotate_global("spine_01", Vector3.RIGHT, 12.0)
	p.rotate_global("spine_02", Vector3.RIGHT, 14.0 + 0.6 * a)
	p.rotate_global("spine_03", Vector3.RIGHT, 6.0)
	p.rotate_global("neck_01", Vector3.RIGHT, -14.0)
	p.rotate_global("Head", Vector3.RIGHT, -16.0)
	# right fist down on the ground in front of the right foot
	var foot_r := p.glob[p.idx("foot_r")].origin
	var foot_l := p.glob[p.idx("foot_l")].origin
	var ground := minf(foot_r.y, foot_l.y) - 0.02
	var s_r := p.glob[p.idx("upperarm_r")].origin
	var fist := Vector3(s_r.x - 0.04, ground + 0.06, (foot_l.z + foot_r.z) * 0.5 + 0.12)
	fist = s_r + (fist - s_r).limit_length(p.reach("r") * 0.98)
	K._open_hand(p, "r", CURL_GRIP)
	p.hold_at("r", fist, s_r + Vector3(-0.8, 0.2, -0.4), Vector3.LEFT, 0.0)
	# left arm thrown out and back for balance
	K._open_hand(p, "l", CURL_OPEN)
	_reach(p, "l", Vector3(0.8, 0.15, -0.55), 0.95, Vector3(0.3, -1.0, 0.0), Vector3.BACK)
	K._orient_hand(p, "l", ax_l, Vector3(0.8, 0.1, -0.6), Vector3.DOWN)
	return p

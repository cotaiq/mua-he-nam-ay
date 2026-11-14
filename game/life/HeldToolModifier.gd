extends SkeletonModifier3D
# game/life/HeldToolModifier.gd — held-tool presentation fix (grip + carry
# pose feedback, 2026-09-27). Runs after the AnimationPlayer has posed the
# skeleton (same slot as FootIK/BowAimModifier), and does two things while a
# tool is equipped in hand_r:
#
# 1. Grip: curls the right-hand fingers around the handle whenever anything
#    other than tay_khong is held (blended in/out over CURL_TIME), so the
#    hand actually closes on the rod/hoe/can/torch/stick instead of playing
#    the bare-handed walk pose with fingers open.
# 2. Carry pose: for the two long tools (cần câu, cuốc), while the player
#    isn't actively using them (fishing.state == IDLE / not movement_locked)
#    the right arm is bent by a small two-bone IK (the same BowAnimations.
#    Pose.ik solver FootIK uses for legs) so the tool rests up near the
#    shoulder instead of hanging off the swinging walk-cycle arm, and the
#    held mesh's own local tilt is blended from its old forward/down "use"
#    angle to a backward/up "carry" angle. Never touches the rod's transform
#    while Fishing.gd is aiming it (fishing.state != IDLE) — that would fight
#    Fishing._aim_rod() every frame.
#
# Blends: CARRY_TIME (~0.25s) for both the finger curl and the carry pose,
# so switching tools or starting/stopping an action is smooth, not a snap.

const BowAnimations = preload("res://game/life/activities/BowAnimations.gd")
const PlayerBones = preload("res://game/PlayerBones.gd")
const CARRY_TIME := 0.25
const RATE := 1.0 / CARRY_TIME

# finger bones curled for any held tool (thumb + 4 fingers, right hand)
const FINGERS := ["thumb_01_r", "thumb_02_r", "thumb_03_r", "index_01_r", "index_02_r", "index_03_r", "middle_01_r", "middle_02_r", "middle_03_r", "ring_01_r", "ring_02_r", "ring_03_r", "pinky_01_r", "pinky_02_r", "pinky_03_r"]
# per-finger curl (local X for the fingers, local Z for the thumb — the
# thumb wraps across the palm rather than curling the same way), degrees
const CURL_DEG := {
	"thumb_01_r": Vector3(0.0, 0.0, -22.0), "thumb_02_r": Vector3(0.0, 0.0, -28.0), "thumb_03_r": Vector3(0.0, 0.0, -24.0),
	"index_01_r": Vector3(-38.0, 0.0, 0.0), "index_02_r": Vector3(-42.0, 0.0, 0.0), "index_03_r": Vector3(-36.0, 0.0, 0.0),
	"middle_01_r": Vector3(-42.0, 0.0, 0.0), "middle_02_r": Vector3(-46.0, 0.0, 0.0), "middle_03_r": Vector3(-38.0, 0.0, 0.0),
	"ring_01_r": Vector3(-42.0, 0.0, 0.0), "ring_02_r": Vector3(-46.0, 0.0, 0.0), "ring_03_r": Vector3(-38.0, 0.0, 0.0),
	"pinky_01_r": Vector3(-40.0, 0.0, 0.0), "pinky_02_r": Vector3(-44.0, 0.0, 0.0), "pinky_03_r": Vector3(-36.0, 0.0, 0.0),
}

# long tools carried on the shoulder: mesh id -> [use-pose tilt (matches the
# old always-on tilt each was built with), carry-pose tilt]
const LONG_TOOLS := {
	"can_cau": {"use": Vector3(65.0, 0.0, 10.0), "carry": Vector3(-150.0, 8.0, 6.0)},
	"cuoc": {"use": Vector3(70.0, 0.0, 12.0), "carry": Vector3(-140.0, 10.0, 8.0)},
}

# Carried (not in use): where the right wrist rests, as [right, down, forward]
# in arm lengths from the shoulder; the shaft as (up, forward) in the body frame;
# how far the tool reaches below the fist (metres). The rod rides at the waist
# with its tip up ahead, the hoe hangs at the side like a staff, blade down.
const CARRY := {
	"can_cau": {"hand": Vector3(0.12, 0.62, 0.55), "shaft": Vector2(0.8, 0.6), "butt": 0.14},
	"cuoc": {"hand": Vector3(0.18, 0.86, 0.32), "shaft": Vector2(1.0, 0.18), "butt": 0.0},
}

const CAN_DROP := 0.17 # metres from the fist (round the top of the handle arch) down to the middle of the can

var game
var _finger_w := 0.0
var _rest_local := {} # bone name -> rest local rotation (Quaternion), cached lazily
var _carry_w := {"can_cau": 0.0, "cuoc": 0.0} # per long tool, 0 = use pose, 1 = shoulder carry
var last_finger_curl := 0.0 # test hook (VerifyGame): the blended weight actually applied
var last_carry_w := 0.0 # test hook: the carry weight of whichever long tool is equipped


func setup(g) -> void:
	game = g


func _process_modification_with_delta(delta: float) -> void:
	var skel := get_skeleton()
	if skel == null or game == null or game.get("equipped") == null:
		return
	var id: String = game.equipped
	var kc = game.get("kame_charge")
	var kp = game.get("kame_pose_left")
	if (kc != null and float(kc) > 0.0) or (kp != null and float(kp) > 0.0):
		# Kamehameha: both palms open round the ball / pushing the beam, so
		# the grip (and the long-tool carry) lets go as for bare hands
		id = "tay_khong"
	_update_fingers(skel, delta, id)
	_update_carry(skel, delta, id)
	_update_can(skel, delta, id)


# --- 1. grip: curl the right-hand fingers around whatever is in hand_r ------

func _update_fingers(skel: Skeleton3D, delta: float, id: String) -> void:
	var target := 0.0 if id == "tay_khong" else 1.0
	_finger_w = move_toward(_finger_w, target, delta * RATE)
	last_finger_curl = _finger_w
	if _finger_w <= 0.001:
		return
	for bone_name in FINGERS:
		var b := PlayerBones.find(skel, bone_name)
		if b < 0:
			continue
		if not _rest_local.has(bone_name):
			_rest_local[bone_name] = skel.get_bone_rest(b).basis.get_rotation_quaternion()
		var rest: Quaternion = _rest_local[bone_name]
		var deg: Vector3 = CURL_DEG.get(bone_name, Vector3.ZERO)
		var curl := Basis.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z))).get_rotation_quaternion()
		skel.set_bone_pose_rotation(b, rest.slerp(rest * curl, _finger_w))


# --- 2. carry pose: the long tools held in front while not in use ----------

func _update_carry(skel: Skeleton3D, delta: float, id: String) -> void:
	for tool_id in LONG_TOOLS.keys():
		var using := false
		if tool_id == "can_cau":
			using = game.fishing != null and int(game.fishing.state) != 0
		elif tool_id == "cuoc":
			using = bool(game.get("movement_locked"))
		var target: float = 0.0 if (id != tool_id or using) else 1.0
		var w: float = move_toward(_carry_w[tool_id], target, delta * RATE)
		_carry_w[tool_id] = w
		if id == tool_id:
			last_carry_w = w
		var node: Node3D = game.held_tool_meshes.get(tool_id)
		if node == null or not is_instance_valid(node):
			continue
		if tool_id == "can_cau" and using:
			_release(node, tool_id)
			continue # Fishing._aim_rod owns the rod's transform this frame
		if id != tool_id or w <= 0.001:
			_release(node, tool_id)
			continue
		var grip: Dictionary = _pose_arm(skel, tool_id, w)
		_pose_tool_mesh(skel, node, tool_id, w, grip)


# Back to the plain hand-held tilt (the "use" angle under the hand holder).
# The watering can, held by its top: carried, it hangs upright under the fist
# with the spout ahead (set in the body frame, like the long tools); while
# watering (movement locked) it goes back to its hand-held pouring tilt.
var _can_w := 0.0
var _can_rest = null # the can's own transform under the hand holder, kept for the pour

func _update_can(skel: Skeleton3D, delta: float, id: String) -> void:
	var node: Node3D = game.held_tool_meshes.get("binh_tuoi")
	if node == null or not is_instance_valid(node):
		return
	if _can_rest == null and not node.top_level:
		_can_rest = node.transform
	var target := 1.0 if id == "binh_tuoi" and not bool(game.get("movement_locked")) else 0.0
	_can_w = move_toward(_can_w, target, delta * RATE)
	var parent := node.get_parent() as Node3D
	var ha_b := PlayerBones.find(skel, "hand_r")
	if _can_w <= 0.001 or parent == null or ha_b < 0 or not node.is_inside_tree():
		if node.top_level:
			node.top_level = false
			node.transform = _can_rest
		return
	var ax := _body_axes(skel)
	var st := skel.global_transform
	var up: Vector3 = (st.basis * (ax[1] as Vector3)).normalized()
	var fwd: Vector3 = (st.basis * (ax[2] as Vector3)).normalized()
	var fist: Vector3 = st * (skel.get_bone_global_pose(ha_b) * PlayerBones.palm(skel, "r"))
	# the can's spout runs along its local +X: turn it to point ahead
	var x := fwd
	var basis := Basis(x, up, x.cross(up)).orthonormalized()
	var pos := fist - up * CAN_DROP
	var use_g := parent.global_transform * (_can_rest as Transform3D)
	var scl := use_g.basis.get_scale()
	var q := use_g.basis.orthonormalized().get_rotation_quaternion().slerp(basis.get_rotation_quaternion(), _can_w)
	if not node.top_level:
		node.top_level = true
	node.global_transform = Transform3D(Basis(q).scaled(scl), use_g.origin.lerp(pos, _can_w))


# Only once, when leaving the carry: Fishing._aim_rod drives the rod's own
# transform while fishing, so nothing is written here after that.
func _release(node: Node3D, tool_id: String) -> void:
	if not node.top_level:
		return
	node.top_level = false
	var use_deg: Vector3 = LONG_TOOLS[tool_id].use
	node.transform = Transform3D(Basis.from_euler(use_deg * (PI / 180.0)), Vector3.ZERO)


# The body's axes in skeleton space, from the rig itself: [right, up, forward].
static func _body_axes(skel: Skeleton3D) -> Array:
	var sh_r := skel.get_bone_global_pose(PlayerBones.find(skel, "upperarm_r")).origin
	var sh_l := skel.get_bone_global_pose(PlayerBones.find(skel, "upperarm_l")).origin
	var right := (sh_r - sh_l).normalized()
	var up := Vector3.UP
	var top := PlayerBones.find(skel, "neck_01")
	var pel := PlayerBones.find(skel, "pelvis")
	if top >= 0 and pel >= 0:
		up = (skel.get_bone_global_pose(top).origin - skel.get_bone_global_pose(pel).origin).normalized()
	var fwd := up.cross(right).normalized() # (right x up points backward)
	up = right.cross(fwd).normalized()
	return [right, up, fwd]


# The right hand goes to a resting spot in front of the body (a two-bone IK on
# the arm, the elbow back and out) and turns so the shaft runs through the fist.
# Returns the grip in skeleton space: {fist, shaft} ({} when the rig lacks the bones).
func _pose_arm(skel: Skeleton3D, tool_id: String, w: float) -> Dictionary:
	var up_b := PlayerBones.find(skel, "upperarm_r")
	var lo_b := PlayerBones.find(skel, "lowerarm_r")
	var ha_b := PlayerBones.find(skel, "hand_r")
	if up_b < 0 or lo_b < 0 or ha_b < 0 or PlayerBones.find(skel, "upperarm_l") < 0:
		return {}
	var ax := _body_axes(skel)
	var right: Vector3 = ax[0]
	var up: Vector3 = ax[1]
	var fwd: Vector3 = ax[2]
	var g_up := skel.get_bone_global_pose(up_b)
	var g_lo := skel.get_bone_global_pose(lo_b)
	var g_ha := skel.get_bone_global_pose(ha_b)
	var shoulder := g_up.origin
	var elbow := g_lo.origin
	var hand := g_ha.origin
	var a := shoulder.distance_to(elbow)
	var c := elbow.distance_to(hand)
	if a < 1e-4 or c < 1e-4:
		return {}
	var reach := a + c
	var cfg: Dictionary = CARRY[tool_id]
	var spot: Vector3 = cfg.hand # right, down, forward, in arm lengths
	var wrist := shoulder + (right * spot.x - up * spot.y + fwd * spot.z) * reach
	var pole := shoulder - fwd * reach + right * reach * 0.6 - up * reach * 0.3
	var r: Array = BowAnimations.Pose.ik(shoulder, a, c, wrist, pole)
	var elbow2: Vector3 = r[0]
	var hand2: Vector3 = r[1]
	var up_q := Quaternion((elbow - shoulder).normalized(), (elbow2 - shoulder).normalized())
	var lo_q := Quaternion((hand - elbow).normalized(), (hand2 - elbow2).normalized())
	_set_global_blend(skel, up_b, Basis(up_q) * g_up.basis.orthonormalized(), w)
	_set_global_blend(skel, lo_b, Basis(lo_q) * g_lo.basis.orthonormalized(), w)
	var shaft_v: Vector2 = cfg.shaft # up, forward
	var shaft := (up * shaft_v.x + fwd * shaft_v.y + right * 0.06).normalized()
	# the fist round the shaft: fingers on from the forearm, the knuckle line along it
	var forearm := (hand2 - elbow2).normalized()
	var conv := BowAnimations.Pose.grip_basis(forearm, shaft, deg_to_rad(20.0))
	_set_global_blend(skel, ha_b, conv * PlayerBones.fix(skel, ha_b), w)
	var g_hand := skel.get_bone_global_pose(ha_b)
	var fist: Vector3 = g_hand * PlayerBones.palm(skel, "r") # inside the palm
	return {"fist": fist, "shaft": shaft, "right": right}


# Places the carried tool: the shaft through the fist, `butt` of it below the hand
# (top_level, in world space, so it matches this frame's bones, not last frame's
# bone attachment); blended with the hand-held use angle by w.
func _pose_tool_mesh(skel: Skeleton3D, node: Node3D, tool_id: String, w: float, grip: Dictionary) -> void:
	var parent := node.get_parent() as Node3D
	if grip.is_empty() or parent == null or not node.is_inside_tree():
		_release(node, tool_id)
		return
	var use_deg: Vector3 = LONG_TOOLS[tool_id].use
	var use_g := parent.global_transform * Transform3D(Basis.from_euler(use_deg * (PI / 180.0)), Vector3.ZERO)
	var st := skel.global_transform
	var shaft: Vector3 = (st.basis * (grip.shaft as Vector3)).normalized()
	var side: Vector3 = (st.basis * (grip.right as Vector3)).normalized()
	side = (side - shaft * side.dot(shaft)).normalized()
	var basis := Basis(side, shaft, side.cross(shaft)).orthonormalized()
	var pos: Vector3 = st * (grip.fist as Vector3) - shaft * float(CARRY[tool_id].butt)
	var scl := use_g.basis.get_scale()
	var q := use_g.basis.orthonormalized().get_rotation_quaternion().slerp(basis.get_rotation_quaternion(), w)
	if not node.top_level:
		node.top_level = true
	node.global_transform = Transform3D(Basis(q).scaled(scl), use_g.origin.lerp(pos, w))


# Slerps the bone's current (animated) local rotation toward the one that
# gives it `target_global` basis, by `w`, and writes it back — same pattern
# as FootIK._set_global, but blended rather than a hard set.
static func _set_global_blend(skel: Skeleton3D, b: int, target_global: Basis, w: float) -> void:
	var p := skel.get_bone_parent(b)
	var pb := Basis.IDENTITY if p < 0 else skel.get_bone_global_pose(p).basis.orthonormalized()
	var cur_local := skel.get_bone_pose_rotation(b)
	var target_local := (pb.inverse() * target_global.orthonormalized()).get_rotation_quaternion()
	skel.set_bone_pose_rotation(b, cur_local.slerp(target_local, w))

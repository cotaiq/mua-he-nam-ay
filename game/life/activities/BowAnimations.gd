extends RefCounted
# Bow and fishing-rod clips keyframed on the Quaternius Universal Base
# Character skeleton. Each key pose starts from the UAL Idle clip at t=0, then
# twists the spine, turns the head along the aim, raises the clavicles and
# places both hands with an analytic two-bone IK (upperarm/lowerarm), so the
# clips are ordinary bone-rotation tracks that play in the character's
# AnimationPlayer like any UAL clip.
#
# Skeleton space: +Y up, the character faces +Z, its left side is +X. Arm
# bones point along their local +Y; the elbow flexes about local +X, which
# carries the forearm toward local +Z (so local +Z is the "thumb" side of the
# neutral, handshake-like hand).

const PlayerBones = preload("res://game/PlayerBones.gd")
const LENGTHS := {"Bow_Draw": 0.8, "Bow_Hold": 2.0, "Bow_Release": 0.35, "Rod_Hold": 3.0}
const LOOPED := ["Bow_Hold", "Rod_Hold"]
const TWIST := 35.0 # bow: spine_02 + spine_03 yaw, degrees
const FINGERS := ["index", "middle", "ring", "pinky"]
# Finger curls in degrees for joints 01/02/03 (about each bone's local +X).
const CURL_GRIP := [[62.0, 78.0, 48.0], [70.0, 82.0, 50.0], [76.0, 84.0, 50.0], [82.0, 84.0, 48.0]] # fist round a handle
const CURL_HOOK := [[18.0, 72.0, 42.0], [16.0, 76.0, 44.0], [20.0, 74.0, 40.0], [55.0, 80.0, 46.0]] # three fingers on the string
const CURL_OPEN := [[6.0, 14.0, 8.0], [6.0, 14.0, 8.0], [8.0, 16.0, 10.0], [12.0, 18.0, 12.0]] # relaxed after the loose


# Analytic two-bone IK. root is the shoulder, mid_len/end_len the upper and
# lower segment lengths, target the wanted end point and pole a point the
# middle joint (elbow) bends toward. Returns [mid_pos, end_pos]; an
# unreachable target is clamped onto the reachable shell along root->target.
static func solve_two_bone(root: Vector3, mid_len: float, end_len: float, target: Vector3, pole: Vector3) -> Array:
	return Pose.ik(root, mid_len, end_len, target, pole)


# Builds the four clips from lib's Idle clip and adds them to lib (existing
# clips of the same name are replaced).
static func build(skeleton: Skeleton3D, lib: AnimationLibrary) -> void:
	if skeleton == null or lib == null or not lib.has_animation("Idle"):
		return
	var idle_anim: Animation = lib.get_animation("Idle")
	var prefix := _prefix(idle_anim)
	var idle := Pose.new(skeleton)
	idle.sample(idle_anim, 0.0, prefix)
	var clips := {
		"Bow_Draw": [
			[0.0, _bow(idle, {"twist": 14.0, "look": 0.4, "ext": 0.72, "aim": Vector3(-0.3, -0.4, 1.0), "draw": 0.0, "curl_r": CURL_HOOK})],
			[0.25, _bow(idle, {"twist": 26.0, "look": 0.8, "ext": 0.86, "aim": Vector3(-0.24, -0.12, 1.0), "draw": 0.08, "curl_r": CURL_HOOK})],
			[0.48, _bow(idle, {"twist": 33.0, "look": 1.0, "ext": 0.97, "aim": Vector3(-0.22, 0.02, 1.0), "draw": 0.5, "curl_r": CURL_HOOK})],
			[0.66, _bow(idle, {"twist": 35.0, "look": 1.0, "ext": 0.97, "aim": Vector3(-0.22, 0.03, 1.0), "draw": 0.88, "curl_r": CURL_HOOK})],
			[0.8, _bow(idle, {"twist": 35.0, "look": 1.0, "ext": 0.97, "aim": Vector3(-0.22, 0.03, 1.0), "draw": 1.0, "curl_r": CURL_HOOK})],
		],
		"Bow_Hold": [],
		"Bow_Release": [
			[0.0, _bow(idle, {"twist": 35.0, "look": 1.0, "ext": 0.97, "aim": Vector3(-0.22, 0.03, 1.0), "draw": 1.0, "curl_r": CURL_HOOK})],
			[0.05, _bow(idle, {"twist": 37.0, "look": 1.0, "ext": 0.98, "aim": Vector3(-0.24, 0.0, 1.0), "draw": 1.0, "back": 0.15, "curl_r": CURL_OPEN, "retract": 1.0})],
			[0.16, _bow(idle, {"twist": 37.0, "look": 1.0, "ext": 0.98, "aim": Vector3(-0.27, -0.05, 1.0), "draw": 1.0, "back": 0.165, "curl_r": CURL_OPEN, "retract": 1.0})],
			[0.35, _bow(idle, {"twist": 36.0, "look": 1.0, "ext": 0.97, "aim": Vector3(-0.28, -0.08, 1.0), "draw": 1.0, "back": 0.16, "curl_r": CURL_OPEN, "retract": 1.0})],
		],
		"Rod_Hold": [],
	}
	# the hold breathes: tiny spine pitch and hand drift, first key == last
	var hold_len: float = LENGTHS["Bow_Hold"]
	for i in 5:
		var ph := float(i) / 4.0 * TAU
		clips["Bow_Hold"].append([hold_len * float(i) / 4.0, _bow(idle, {"twist": 35.0 + 0.6 * sin(ph), "look": 1.0, "ext": 0.97, "aim": Vector3(-0.22, 0.03 + 0.006 * sin(ph * 2.0), 1.0), "draw": 1.0 + 0.012 * sin(ph), "curl_r": CURL_HOOK, "breathe": 0.9 * sin(ph)})])
	var rod_len: float = LENGTHS["Rod_Hold"]
	for i in 5:
		var ph := float(i) / 4.0 * TAU
		clips["Rod_Hold"].append([rod_len * float(i) / 4.0, _rod(idle, sin(ph), cos(ph))])
	for clip_name in clips:
		var anim := _animation(idle, clips[clip_name], prefix, float(LENGTHS[clip_name]))
		if clip_name in LOOPED:
			anim.loop_mode = Animation.LOOP_LINEAR
		if clip_name == "Bow_Release":
			for t in anim.get_track_count():
				anim.track_set_interpolation_type(t, Animation.INTERPOLATION_LINEAR)
		if lib.has_animation(clip_name):
			lib.remove_animation(clip_name)
		lib.add_animation(clip_name, anim)


# Global (skeleton-space) bone transforms of anim at time t, for tests and
# tools that need the pose without an AnimationPlayer in the tree.
static func sample_globals(skeleton: Skeleton3D, anim: Animation, t: float) -> Array[Transform3D]:
	var p := Pose.new(skeleton)
	p.sample(anim, t, _prefix(anim))
	return p.glob


static func _prefix(anim: Animation) -> String:
	for t in anim.get_track_count():
		var path := anim.track_get_path(t)
		if path.get_subname_count() > 0:
			return str(path.get_concatenated_names())
	return "Armature/Skeleton3D"


# ---------------------------------------------------------------- poses

static func _bow(idle: Pose, k: Dictionary) -> Pose:
	var p := idle.copy()
	var twist: float = k.get("twist", TWIST)
	var look: float = k.get("look", 1.0)
	var breathe: float = k.get("breathe", 0.0)
	var retract: float = k.get("retract", 0.0)
	# torso side-on to the target: the left shoulder turns toward +Z
	p.rotate_global("spine_02", Vector3.UP, -twist * 0.5)
	p.rotate_global("spine_03", Vector3.UP, -twist * 0.5)
	if breathe != 0.0:
		p.rotate_global("spine_03", p.glob[p.idx("spine_03")].basis.x.normalized(), -breathe)
	var chest := Basis(Vector3.UP, deg_to_rad(-twist))
	# clavicles: bow shoulder a touch up, draw shoulder up and (on the loose) back
	p.rotate_global("clavicle_l", chest * Vector3.BACK, 4.0)
	p.rotate_global("clavicle_r", chest * Vector3.BACK, -7.0 - 2.0 * retract)
	p.rotate_global("clavicle_r", Vector3.UP, -7.0 * retract)
	# neck and head counter-turn to look along the aim, head leaning a little
	# toward the string and the chin tucked
	p.rotate_global("neck_01", Vector3.UP, twist * 0.4 * look)
	p.rotate_global("Head", Vector3.UP, twist * 0.6 * look)
	p.rotate_global("Head", Vector3.BACK, 5.0 * look)
	p.rotate_global("Head", Vector3.RIGHT, 4.0 * look)

	# bow arm: wrist at arm's length along the aim, shoulder height
	var ua := p.idx("upperarm_l")
	var s_l := p.glob[ua].origin
	var reach_l := p.reach("l")
	var aim: Vector3 = (k.get("aim", Vector3.BACK) as Vector3).normalized()
	var w_l := s_l + aim * reach_l * float(k.get("ext", 0.97))
	var pole_l := s_l + chest * Vector3(0.6, -0.6, 0.1)
	# the bow handle stands nearly upright, canted a few degrees
	var bow_up := Basis(Vector3.BACK, deg_to_rad(8.0)) * Vector3.UP
	p.arm("l", w_l, pole_l, bow_up, deg_to_rad(8.0))
	p.curl("l", CURL_GRIP)

	# draw arm: from the string beside the grip to the anchor under the jaw
	var head := p.glob[p.idx("Head")]
	var anchor := head.origin + Vector3(-0.085, -0.075, 0.0)
	var nock := w_l + Vector3(-0.05, 0.04, -0.16)
	var d: float = k.get("draw", 1.0)
	var e := d * d * (3.0 - 2.0 * d)
	var w_r := nock.lerp(anchor, clampf(e, 0.0, 1.05))
	if d > 1.0:
		w_r += Vector3(-0.01, 0.0, -1.0) * (d - 1.0) * 0.5
	var back: float = k.get("back", 0.0)
	if back > 0.0:
		# the loose: the hand springs straight back past the neck
		w_r += Vector3(-0.35, 0.08, -1.0).normalized() * back
	var s_r := p.glob[p.idx("upperarm_r")].origin
	# keep the draw arm short of locking straight while it reaches the string
	w_r = s_r + (w_r - s_r).limit_length(p.reach("r") * 0.9)
	var pole_r := s_r + Vector3(-0.25, lerpf(-0.6, -0.15, e), lerpf(-0.2, -1.0, e))
	p.arm("r", w_r, pole_r, bow_up, 0.0)
	p.curl("r", k.get("curl_r", CURL_HOOK))
	return p


# Rod held in front of the belly, right hand above the left, rod tip angled
# up and forward. bob/sway (-1..1) add a slow, small movement for the loop.
static func _rod(idle: Pose, bob: float, sway: float) -> Pose:
	var p := idle.copy()
	p.rotate_global("spine_02", Vector3.RIGHT, 3.0 + 0.4 * bob)
	p.rotate_global("spine_03", Vector3.UP, -6.0 + 0.8 * sway)
	p.rotate_global("clavicle_l", Vector3.BACK, 2.0)
	p.rotate_global("clavicle_r", Vector3.BACK, -2.0)
	p.rotate_global("neck_01", Vector3.RIGHT, 7.0)
	p.rotate_global("Head", Vector3.RIGHT, 6.0 + 1.0 * bob)
	p.rotate_global("Head", Vector3.UP, 3.0 - 0.8 * sway)
	var belly := p.glob[p.idx("spine_02")].origin
	var rod_dir := Vector3(-0.12 + 0.02 * sway, 0.9 + 0.03 * bob, 1.0).normalized()
	var butt := belly + Vector3(0.0, -0.08, 0.15)
	var fist_l := butt + rod_dir * 0.05
	var fist_r := butt + rod_dir * 0.21
	var s_l := p.glob[p.idx("upperarm_l")].origin
	var s_r := p.glob[p.idx("upperarm_r")].origin
	p.curl("l", CURL_GRIP)
	p.curl("r", CURL_GRIP)
	p.hold_at("l", fist_l, s_l + Vector3(0.7, -1.0, -0.3), rod_dir, deg_to_rad(22.0))
	p.hold_at("r", fist_r, s_r + Vector3(-0.7, -1.0, -0.3), rod_dir, deg_to_rad(40.0))
	return p


static func _animation(idle: Pose, keys: Array, prefix: String, length: float) -> Animation:
	var anim := Animation.new()
	anim.length = length
	var n := idle.rot.size()
	for b in n:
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
		anim.position_track_insert_key(t, 0.0, idle.pos[pelvis])
	return anim


# ---------------------------------------------------------------- rig

# Local bone rotations/positions of a skeleton plus their forward kinematics.
class Pose:
	var skel: Skeleton3D
	var parent: PackedInt32Array = PackedInt32Array()
	var rot: Array[Quaternion] = []
	var pos: Array[Vector3] = []
	var scl: Array[Vector3] = []
	var glob: Array[Transform3D] = []
	var tracked := {}

	func _init(s: Skeleton3D) -> void:
		skel = s
		if s == null:
			return
		for b in s.get_bone_count():
			parent.append(s.get_bone_parent(b))
			var r := s.get_bone_rest(b)
			rot.append(r.basis.get_rotation_quaternion())
			pos.append(r.origin)
			scl.append(r.basis.get_scale())
			glob.append(Transform3D.IDENTITY)
		fk()

	func copy() -> Pose:
		var p := Pose.new(null)
		p.skel = skel
		p.parent = parent.duplicate()
		p.rot = rot.duplicate()
		p.pos = pos.duplicate()
		p.scl = scl.duplicate()
		p.glob = glob.duplicate()
		p.tracked = tracked
		return p

	func sample(anim: Animation, t: float, prefix: String) -> void:
		for b in rot.size():
			var path := NodePath(prefix + ":" + skel.get_bone_name(b))
			var tr := anim.find_track(path, Animation.TYPE_ROTATION_3D)
			if tr >= 0:
				rot[b] = anim.rotation_track_interpolate(tr, t)
				tracked[b] = true
			var tp := anim.find_track(path, Animation.TYPE_POSITION_3D)
			if tp >= 0:
				pos[b] = anim.position_track_interpolate(tp, t)
		fk()

	func fk() -> void:
		for b in rot.size():
			var local := Transform3D(Basis(rot[b]).scaled(scl[b]), pos[b])
			glob[b] = local if parent[b] < 0 else glob[parent[b]] * local

	func idx(bone: String) -> int:
		return PlayerBones.find(skel, bone)

	# A basis written from the convention (+Y along the bone, hinge about +X):
	# rolled onto a Meshy bone's own axes (PlayerBones.FIX), as is on Quaternius.
	func set_conv_basis(b: int, basis: Basis) -> void:
		set_global_basis(b, basis.orthonormalized() * PlayerBones.fix(skel, b))

	func set_global_basis(b: int, basis: Basis) -> void:
		var pb := Basis.IDENTITY if parent[b] < 0 else glob[parent[b]].basis.orthonormalized()
		rot[b] = (pb.inverse() * basis.orthonormalized()).get_rotation_quaternion().normalized()
		fk_from(b)

	# fk() for bone `b` and the bones under it only (parents come before their
	# children, as fk() already relies on). The rider's pose sets ~400 bases a
	# frame; a whole-skeleton fk after each was ~1.5 ms per rider.
	func fk_from(b: int) -> void:
		var n := rot.size()
		var dirty := PackedByteArray()
		dirty.resize(n)
		dirty[b] = 1
		var local := Transform3D(Basis(rot[b]).scaled(scl[b]), pos[b])
		glob[b] = local if parent[b] < 0 else glob[parent[b]] * local
		for i in range(b + 1, n):
			var pa: int = parent[i]
			if pa >= 0 and dirty[pa] == 1:
				dirty[i] = 1
				glob[i] = glob[pa] * Transform3D(Basis(rot[i]).scaled(scl[i]), pos[i])

	func rotate_global(bone: String, axis: Vector3, degrees: float) -> void:
		var b := idx(bone)
		if b < 0 or degrees == 0.0:
			return
		set_global_basis(b, Basis(axis.normalized(), deg_to_rad(degrees)) * glob[b].basis.orthonormalized())

	func reach(side: String) -> float:
		var u := glob[idx("upperarm_" + side)].origin
		var l := glob[idx("lowerarm_" + side)].origin
		var h := glob[idx("hand_" + side)].origin
		return u.distance_to(l) + l.distance_to(h)

	# Two-bone IK for one arm: the wrist (hand bone origin) goes to `wrist`,
	# the elbow toward `pole`. The hand grips a handle running along
	# `handle` (through the fist, index side toward +handle); `phi` tilts the
	# handle from the knuckle line toward the fingers. Half of the hand's roll
	# about the forearm goes into the forearm so the wrist doesn't twist.
	func arm(side: String, wrist: Vector3, pole: Vector3, handle: Vector3, phi: float) -> void:
		var u := idx("upperarm_" + side)
		var l := idx("lowerarm_" + side)
		var h := idx("hand_" + side)
		var root := glob[u].origin
		var a := root.distance_to(glob[l].origin)
		var c := glob[l].origin.distance_to(glob[h].origin)
		# never fold the elbow tighter than ~38 degrees (forearm meets biceps)
		var min_d := sqrt(a * a + c * c - 2.0 * a * c * cos(deg_to_rad(38.0)))
		if wrist.distance_to(root) < min_d:
			wrist = root + (wrist - root).normalized() * min_d
		var r := ik(root, a, c, wrist, pole)
		var mid: Vector3 = r[0]
		var end: Vector3 = r[1]
		var yu := (mid - root).normalized()
		var fore := end - mid
		var zu := fore - yu * fore.dot(yu)
		if zu.length() < 1e-4:
			var pp := pole - root
			zu = -(pp - yu * pp.dot(yu))
		zu = zu.normalized()
		var xu := yu.cross(zu)
		set_conv_basis(u, Basis(xu, yu, zu))
		var yl := fore.normalized()
		var xl := (xu - yl * xu.dot(yl)).normalized()
		var zl := xl.cross(yl)
		var hb := grip_basis(yl, handle, phi)
		var hx := (hb.x - yl * hb.x.dot(yl)).normalized()
		var roll := atan2(yl.dot(xl.cross(hx)), xl.dot(hx))
		set_conv_basis(l, Basis(yl, roll * 0.5) * Basis(xl, yl, zl))
		set_conv_basis(h, hb)

	static func ik(root: Vector3, mid_len: float, end_len: float, target: Vector3, pole: Vector3) -> Array:
		var to := target - root
		var dir := to.normalized() if to.length() > 1e-6 else Vector3.DOWN
		var lo := absf(mid_len - end_len) + 1e-5
		var hi := mid_len + end_len - 1e-5
		var dist := clampf(to.length(), lo, hi)
		var cos_a := clampf((mid_len * mid_len + dist * dist - end_len * end_len) / (2.0 * mid_len * dist), -1.0, 1.0)
		var along := mid_len * cos_a
		var h := mid_len * sqrt(maxf(0.0, 1.0 - cos_a * cos_a))
		var bend := (pole - root) - dir * (pole - root).dot(dir)
		if bend.length() < 1e-6:
			bend = dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.FORWARD)
		bend = bend.normalized()
		var mid := root + dir * along + bend * h
		return [mid, root + dir * dist]

	# Places the fist centre (inside the curled middle finger) at `fist`;
	# the wrist target is corrected from the solved hand, so solve a few times.
	# Curl the fingers first.
	func hold_at(side: String, fist: Vector3, pole: Vector3, handle: Vector3, phi: float) -> void:
		var wrist := fist
		for i in 4:
			arm(side, wrist, pole, handle, phi)
			wrist += fist - fist_centre(side)

	func fist_centre(side: String) -> Vector3:
		return (glob[idx("middle_01_" + side)].origin + glob[idx("middle_03_" + side)].origin) * 0.5

	# Hand basis: fingers (y) close to the forearm, the handle passing through
	# the fist along the knuckle line (z) tilted by phi toward the fingers.
	static func grip_basis(forearm: Vector3, handle: Vector3, phi: float) -> Basis:
		var d := handle.normalized()
		var uu := forearm - d * forearm.dot(d)
		if uu.length() < 1e-4:
			uu = d.cross(Vector3.RIGHT)
		uu = uu.normalized()
		var y := d * sin(phi) + uu * cos(phi)
		var z := d * cos(phi) - uu * sin(phi)
		return Basis(y.cross(z), y, z)

	func curl(side: String, curls: Array) -> void:
		for f in FINGERS.size():
			for j in 3:
				var b := idx("%s_0%d_%s" % [FINGERS[f], j + 1, side])
				if b >= 0:
					rot[b] = rot[b] * Quaternion(Vector3.RIGHT, deg_to_rad(float(curls[f][j])))
		fk()

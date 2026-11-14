extends SkeletonModifier3D
# game/life/BowAimModifier.gd — runs after the player's AnimationPlayer and the
# WeaponOverlay (UpperBodyOverlay) have posed the skeleton. While the bow is up
# it turns the spine so the drawn arrow (bow fist minus string fist) points
# along the camera's aim: first a twist about the vertical (the body may face
# where the child is running, not where it aims), then a pitch about the
# horizontal across the arrow. Both are measured on this frame's pose, so they
# are exact for directions whatever the legs are doing (rotations about
# parallel axes turn a direction by their sum). Then it hands the final pose to
# Archery so the bow, string and nocked arrow sit on the real hand bones of
# this very frame (no one-frame lag).

var archery # game/life/Archery.gd
const PlayerBones = preload("res://game/PlayerBones.gd")
const TWIST := ["spine_01", "spine_02", "spine_03"]
const PITCH := ["spine_02", "spine_03"]
const TWIST_MAX := deg_to_rad(100.0)


func _process_modification_with_delta(_delta: float) -> void:
	var skel := get_skeleton()
	if skel == null or archery == null:
		return
	# the bow's or the paint marker's aim (SceneRebuilder.aim_source)
	var src = archery.game.aim_source() if archery.game != null and archery.game.has_method("aim_source") else archery
	_aim(skel, src)
	if src != archery:
		archery.on_pose(skel) # keeps the bow hidden while the marker is up


func _aim(skel: Skeleton3D, src) -> void:
	var w: float = src.pose_weight()
	if w > 0.001:
		var want: Vector3 = skel.global_basis.orthonormalized().inverse() * src.aim_dir()
		var want_h := Vector3(want.x, 0.0, want.z)
		var cur := _arrow(skel)
		var cur_h := Vector3(cur.x, 0.0, cur.z)
		if want_h.length() > 0.01 and cur_h.length() > 0.01:
			var yaw := wrapf(atan2(want_h.x, want_h.z) - atan2(cur_h.x, cur_h.z), -PI, PI)
			src.note_twist(yaw)
			_turn(skel, TWIST, Vector3.UP, clampf(yaw, -TWIST_MAX, TWIST_MAX) * w)
			cur = _arrow(skel)
			var axis := Vector3(cur.x, 0.0, cur.z).normalized().cross(Vector3.UP).normalized()
			var pitch: float = src.aim_pitch() - asin(clampf(cur.normalized().y, -1.0, 1.0)) - src.pitch_trim()
			_turn(skel, PITCH, axis, pitch * w)
	src.on_pose(skel)


# Bow fist minus string fist, skeleton space (the drawn arrow's direction).
func _arrow(skel: Skeleton3D) -> Vector3:
	var g := PlayerBones.find(skel, "middle_01_l")
	var n := PlayerBones.find(skel, "index_02_r")
	if g < 0 or n < 0:
		return Vector3.ZERO
	return skel.get_bone_global_pose(g).origin - skel.get_bone_global_pose(n).origin


# Rotates `angle` about `axis` (skeleton space), shared out over the bones.
func _turn(skel: Skeleton3D, bones: Array, axis: Vector3, angle: float) -> void:
	if absf(angle) < 0.0005 or not axis.is_normalized():
		return
	var share := angle / float(bones.size())
	for bone_name: String in bones:
		var b := PlayerBones.find(skel, bone_name)
		if b < 0:
			continue
		var parent := skel.get_bone_parent(b)
		var pb := Basis.IDENTITY if parent < 0 else skel.get_bone_global_pose(parent).basis.orthonormalized()
		var gb := skel.get_bone_global_pose(b).basis.orthonormalized()
		skel.set_bone_pose_rotation(b, (pb.inverse() * (Basis(axis, share) * gb)).get_rotation_quaternion())

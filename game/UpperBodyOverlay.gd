extends SkeletonModifier3D
# game/UpperBodyOverlay.gd — lays a weapon clip (Bow_Draw / Bow_Hold /
# Bow_Release, later the paint marker's) over whatever the AnimationPlayer
# posed: the upper body (spine, neck, head, shoulders, arms) takes the
# weapon clip with upper_weight, the hips and legs with lower_weight. Standing
# still the source asks for both (the whole archer's stance); walking, running
# or flying only the upper body, so the legs keep their own clip.
#
# The source object answers overlay_clip() -> String (the clip, "" = none),
# overlay_time() -> float (seconds into it), overlay_weights() -> Vector2
# (upper, lower). It must be added to the skeleton before any modifier that
# works on the weapon pose (BowAimModifier).

const PlayerBones = preload("res://game/PlayerBones.gd")

const UPPER := ["spine_01", "spine_02", "spine_03", "neck_01", "Head",
	"clavicle_l", "upperarm_l", "lowerarm_l", "hand_l",
	"clavicle_r", "upperarm_r", "lowerarm_r", "hand_r"]
const LOWER := ["pelvis", "thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r"]

var source: Object
var source_fn: Callable # optional: asked each frame for the source (SceneRebuilder.aim_source)
var anim: AnimationPlayer
var _tracks := {} # clip name -> {bone index: rotation track index}


func _process_modification_with_delta(_delta: float) -> void:
	var skel := get_skeleton()
	var src: Object = source_fn.call() if source_fn.is_valid() else source
	if skel == null or src == null or anim == null:
		return
	apply(skel, str(src.overlay_clip()), float(src.overlay_time()), src.overlay_weights())


# Writes the clip's rotations at `time` onto the bones (public for the tests).
func apply(skel: Skeleton3D, clip: String, time: float, weights: Vector2) -> void:
	if clip == "" or (weights.x <= 0.001 and weights.y <= 0.001) or not anim.has_animation(clip):
		return
	var res: Animation = anim.get_animation(clip)
	var map: Dictionary = _track_map(skel, clip, res)
	time = clampf(time, 0.0, res.length)
	for list: Array in [UPPER, LOWER]:
		var w: float = weights.x if list == UPPER else weights.y
		if w <= 0.001:
			continue
		for role: String in list:
			var b := PlayerBones.find(skel, role)
			if b < 0 or not map.has(b):
				continue
			var q: Quaternion = res.rotation_track_interpolate(int(map[b]), time)
			var cur := skel.get_bone_pose_rotation(b)
			skel.set_bone_pose_rotation(b, cur.slerp(q, w) if w < 0.999 else q)


func _track_map(skel: Skeleton3D, clip: String, res: Animation) -> Dictionary:
	if _tracks.has(clip):
		return _tracks[clip]
	var map := {}
	for t in res.get_track_count():
		if res.track_get_type(t) != Animation.TYPE_ROTATION_3D:
			continue
		var path := str(res.track_get_path(t))
		var colon := path.rfind(":")
		if colon < 0:
			continue
		var b := skel.find_bone(path.substr(colon + 1))
		if b >= 0:
			map[b] = t
	_tracks[clip] = map
	return map

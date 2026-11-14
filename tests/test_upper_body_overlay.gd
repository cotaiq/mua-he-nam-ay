extends "res://tests/TestCase.gd"

const Overlay = preload("res://game/UpperBodyOverlay.gd")


func _rig() -> Array:
	var skel := Skeleton3D.new()
	skel.add_bone("pelvis")
	skel.add_bone("spine_01")
	skel.set_bone_parent(1, 0)
	skel.add_bone("upperarm_r")
	skel.set_bone_parent(2, 1)
	skel.add_bone("thigh_l")
	skel.set_bone_parent(3, 0)
	var a := Animation.new()
	a.length = 1.0
	for bone in ["upperarm_r", "thigh_l"]:
		var t := a.add_track(Animation.TYPE_ROTATION_3D)
		a.track_set_path(t, NodePath("Skeleton3D:" + bone))
		var q := Quaternion(Vector3.RIGHT, deg_to_rad(90.0)) if bone == "upperarm_r" else Quaternion.IDENTITY
		a.rotation_track_insert_key(t, 0.0, q)
	var lib := AnimationLibrary.new()
	lib.add_animation("Bow_Hold", a)
	var ap := AnimationPlayer.new()
	ap.add_animation_library("", lib)
	var ov = Overlay.new()
	ov.anim = ap
	return [skel, ov, ap]


func _deg(skel: Skeleton3D, b: int) -> float:
	return rad_to_deg(skel.get_bone_pose_rotation(b).get_angle())


func test_upper_only_keeps_the_legs() -> void:
	var r := _rig()
	var skel: Skeleton3D = r[0]
	skel.set_bone_pose_rotation(3, Quaternion(Vector3.RIGHT, deg_to_rad(45.0))) # the walk's leg
	r[1].apply(skel, "Bow_Hold", 0.0, Vector2(1.0, 0.0))
	check(absf(_deg(skel, 2) - 90.0) < 0.5, "arm takes the bow clip")
	check(absf(_deg(skel, 3) - 45.0) < 0.5, "leg keeps the walk")
	r[1].apply(skel, "Bow_Hold", 0.0, Vector2(1.0, 1.0))
	check(_deg(skel, 3) < 0.5, "standing still: the legs take the stance too")
	r[0].free()
	r[1].free()
	r[2].free()


func test_zero_weight_changes_nothing() -> void:
	var r := _rig()
	var skel: Skeleton3D = r[0]
	r[1].apply(skel, "Bow_Hold", 0.0, Vector2.ZERO)
	check(_deg(skel, 2) < 0.5, "no weight, no change")
	r[1].apply(skel, "Nope", 0.0, Vector2.ONE)
	check(_deg(skel, 2) < 0.5, "unknown clip ignored")
	r[0].free()
	r[1].free()
	r[2].free()

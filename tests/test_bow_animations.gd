extends "res://tests/TestCase.gd"

const BowAnimations = preload("res://game/life/activities/BowAnimations.gd")
const CHAR := "res://assets/thirdparty/quaternius/characters/Superhero_Male_FullBody.gltf"
const UAL1 := "res://assets/thirdparty/quaternius/characters/UAL1_Standard.glb"


func _skeleton() -> Skeleton3D:
	var model: Node = load(CHAR).instantiate()
	return model.find_children("", "Skeleton3D", true, false)[0]


func _library(skel: Skeleton3D) -> AnimationLibrary:
	var ual: Node = load(UAL1).instantiate()
	var player: AnimationPlayer = ual.find_children("", "AnimationPlayer", true, false)[0]
	var lib := AnimationLibrary.new()
	lib.add_animation("Idle", player.get_animation("Idle").duplicate(true))
	ual.free()
	BowAnimations.build(skel, lib)
	return lib


func _free(skel: Skeleton3D) -> void:
	var model: Node = skel.owner if skel.owner != null else skel.get_parent().get_parent()
	model.free()


func test_solve_two_bone_reaches_and_keeps_lengths() -> void:
	var root := Vector3(0.2, 1.45, -0.06)
	var a := 0.251
	var b := 0.2435
	var targets := [Vector3(0.25, 1.5, 0.4), Vector3(-0.05, 1.5, 0.05), Vector3(0.4, 1.1, 0.1), Vector3(0.2, 1.3, 0.2)]
	for target: Vector3 in targets:
		var pole: Vector3 = root + Vector3(0.5, -0.5, -0.2)
		var r := BowAnimations.solve_two_bone(root, a, b, target, pole)
		var mid: Vector3 = r[0]
		var end: Vector3 = r[1]
		check(end.distance_to(target) < 0.001, "end reaches %s (got %s)" % [target, end])
		near(root.distance_to(mid), a, "upper segment keeps its length", 0.001)
		near(mid.distance_to(end), b, "lower segment keeps its length", 0.001)
		# the elbow bends toward the pole side of the root->target line
		var dir := (target - root).normalized()
		var side := (pole - root) - dir * (pole - root).dot(dir)
		check((mid - root).dot(side) >= 0.0, "elbow bends toward the pole")


func test_solve_two_bone_clamps_unreachable_target() -> void:
	var r := BowAnimations.solve_two_bone(Vector3.ZERO, 0.3, 0.25, Vector3(0, 0, 2.0), Vector3(0, -1, 0))
	near((r[0] as Vector3).length(), 0.3, "upper length kept", 0.001)
	near((r[0] as Vector3).distance_to(r[1]), 0.25, "lower length kept", 0.001)
	check((r[1] as Vector3).z > 0.54, "arm stretched toward the target")


func test_clips_exist_with_api_lengths() -> void:
	var skel := _skeleton()
	var lib := _library(skel)
	var want := {"Bow_Draw": 0.8, "Bow_Hold": -1.0, "Bow_Release": 0.35, "Rod_Hold": -1.0}
	for clip_name in want:
		check(lib.has_animation(clip_name), "%s exists" % clip_name)
		if not lib.has_animation(clip_name):
			continue
		var anim := lib.get_animation(clip_name)
		if float(want[clip_name]) > 0.0:
			near(anim.length, float(want[clip_name]), "%s length" % clip_name, 0.001)
			check(anim.loop_mode == Animation.LOOP_NONE, "%s plays once" % clip_name)
		else:
			check(anim.loop_mode == Animation.LOOP_LINEAR, "%s loops" % clip_name)
		# real rotation tracks with 4-6 keys on the arms, spine, neck and head
		for bone in ["upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r", "spine_02", "spine_03", "neck_01", "Head"]:
			var t := anim.find_track(NodePath("Armature/Skeleton3D:" + bone), Animation.TYPE_ROTATION_3D)
			check(t >= 0, "%s has a %s rotation track" % [clip_name, bone])
			if t >= 0:
				var n := anim.track_get_key_count(t)
				check(n >= 4 and n <= 6, "%s %s has 4-6 keys (got %d)" % [clip_name, bone, n])
	_free(skel)


func test_full_draw_pose() -> void:
	var skel := _skeleton()
	var lib := _library(skel)
	var draw := BowAnimations.sample_globals(skel, lib.get_animation("Bow_Draw"), 0.8)
	var idle := BowAnimations.sample_globals(skel, lib.get_animation("Idle"), 0.0)
	var hl := skel.find_bone("hand_l")
	var hr := skel.find_bone("hand_r")
	var ua := skel.find_bone("upperarm_l")
	var la := skel.find_bone("lowerarm_l")
	var chest := skel.find_bone("spine_03")
	var head := skel.find_bone("Head")
	var reach := skel.get_bone_global_rest(ua).origin.distance_to(skel.get_bone_global_rest(la).origin) + skel.get_bone_global_rest(la).origin.distance_to(skel.get_bone_global_rest(hl).origin)
	var shoulder := draw[ua].origin
	var hand := draw[hl].origin
	check(shoulder.distance_to(hand) > reach * 0.9, "bow arm at arm's length (%.3f of %.3f)" % [shoulder.distance_to(hand), reach])
	check(hand.z - shoulder.z > reach * 0.8, "bow hand in front along +Z (dz %.3f)" % (hand.z - shoulder.z))
	near(hand.y, shoulder.y, "bow hand at shoulder height", 0.08)
	var d_head := draw[hr].origin.distance_to(draw[head].origin)
	check(d_head < 0.25, "draw hand within 25 cm of the head (%.3f)" % d_head)
	var d_draw := hand.distance_to(draw[chest].origin)
	var d_idle := idle[hl].origin.distance_to(idle[chest].origin)
	check(d_draw > d_idle, "bow hand farther from the torso than in Idle (%.3f vs %.3f)" % [d_draw, d_idle])
	# the release throws the draw hand back ~15 cm behind the anchor
	var rel := BowAnimations.sample_globals(skel, lib.get_animation("Bow_Release"), 0.35)
	check(rel[hr].origin.z < draw[hr].origin.z - 0.1, "release moves the draw hand back")
	_free(skel)


func test_rod_hold_hands_in_front_right_above_left() -> void:
	var skel := _skeleton()
	var lib := _library(skel)
	var g := BowAnimations.sample_globals(skel, lib.get_animation("Rod_Hold"), 0.0)
	var l := g[skel.find_bone("hand_l")].origin
	var r := g[skel.find_bone("hand_r")].origin
	var belly := g[skel.find_bone("spine_02")].origin
	check(r.y > l.y + 0.05, "right hand above left")
	check(l.z > belly.z and r.z > belly.z, "both hands in front of the belly")
	check(absf(l.y - belly.y) < 0.2 and absf(r.y - belly.y) < 0.2, "hands at belly height")
	_free(skel)


func test_player_library_gets_the_clips() -> void:
	var skel := _skeleton()
	var rc = load("res://RealismCharacters.gd").new(null)
	var lib: AnimationLibrary = rc._library(false, skel)
	for clip_name in ["Bow_Draw", "Bow_Hold", "Bow_Release", "Rod_Hold", "Idle"]:
		check(lib.has_animation(clip_name), "character library has %s" % clip_name)
	_free(skel)

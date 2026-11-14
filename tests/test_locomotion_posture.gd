extends "res://tests/TestCase.gd"

const Characters = preload("res://RealismCharacters.gd")
const Bow = preload("res://game/life/activities/BowAnimations.gd")

func test_player_locomotion_keeps_torso_upright_and_preserves_feet() -> void:
	var characters := Characters.new(null)
	var model = characters._model(false).instantiate()
	var skeleton: Skeleton3D = model.find_children("", "Skeleton3D", true, false)[0]
	characters._fit_frame(skeleton, Characters.CHILD_FRAME)
	var library := characters._library(false, skeleton, "C")
	var scene = preload("res://SceneRebuilder.gd").new()
	for sprint in [false, true]:
		var clip_name: String = scene._player_anim(true, sprint)
		var clip := library.get_animation(clip_name)
		var source := library.get_animation("Sprint" if sprint else "Jog_Fwd")
		for i in 16:
			var time := clip.length * float(i) / 16.0
			var pose := Bow.sample_globals(skeleton, clip, time)
			var original := Bow.sample_globals(skeleton, source, time)
			var trunk: Vector3 = pose[skeleton.find_bone("neck_01")].origin - pose[skeleton.find_bone("spine_01")].origin
			var lean := rad_to_deg(atan2(trunk.z, trunk.y))
			check(lean <= (21.0 if sprint else 13.0), "%s torso leans too far (%.1f deg)" % [clip_name, lean])
			for foot in ["foot_l", "foot_r"]:
				check(pose[skeleton.find_bone(foot)].origin.distance_to(original[skeleton.find_bone(foot)].origin) < 0.001, "correction preserves foot motion")
	scene.free()
	model.free()

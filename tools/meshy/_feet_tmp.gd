extends SceneTree
const PlayerBones = preload("res://game/PlayerBones.gd")
func _initialize():
	_run.call_deferred()
func _run():
	var m: Node3D = (load("res://assets/characters/player3/player3.glb") as PackedScene).instantiate()
	root.add_child(m)
	await process_frame
	var skel: Skeleton3D = m.find_children("", "Skeleton3D", true, false)[0]
	PlayerBones.setup_meshy(skel)
	var ap: AnimationPlayer = m.find_children("", "AnimationPlayer", true, false)[0]
	for clip in ["Idle", "Walk", "Jog_Fwd", "Bow_Draw", "Chest_Open", "Crouch_Idle"]:
		if not ap.has_animation(clip):
			print("FEET no ", clip)
			continue
		var lo := [INF, INF, INF]
		var hi := -INF
		var n := 12
		for k in n:
			ap.play(clip)
			ap.seek(ap.get_animation(clip).length * float(k) / n, true)
			await process_frame
			var b := skel.get_bone_global_pose(PlayerBones.find(skel, "ball_l")).origin.y
			var br := skel.get_bone_global_pose(PlayerBones.find(skel, "ball_r")).origin.y
			var h := minf(skel.get_bone_global_pose(PlayerBones.find(skel, "foot_l")).origin.y, skel.get_bone_global_pose(PlayerBones.find(skel, "foot_r")).origin.y)
			lo[0] = minf(lo[0], minf(b, br))
			lo[1] = minf(lo[1], h)
			hi = maxf(hi, minf(b, br))
		print("FEET %s lowest ball %.4f (highest of the lower ball %.4f) lowest heel %.4f" % [clip, lo[0], hi, lo[1]])
	quit()

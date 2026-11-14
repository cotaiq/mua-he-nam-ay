extends SceneTree
# tools/meshy/ProbeFeet.gd -- at=x,z yaw=rad [n=60]: walks the player (real
# move_forward input) and prints FootIK's state and each ball/heel against the
# ground under it every frame (headless). Used for the school yard slab step.
const PlayerBones = preload("res://game/PlayerBones.gd")
var scene
var skel: Skeleton3D
var soles := []


func _initialize() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	var at := Vector2(-8.418, -90.549)
	var yaw := 0.81
	var n := 60
	for a in OS.get_cmdline_user_args():
		if a.begins_with("at="):
			var p := a.substr(3).split(",")
			at = Vector2(float(p[0]), float(p[1]))
		if a.begins_with("yaw="):
			yaw = float(a.substr(4))
		if a.begins_with("n="):
			n = int(a.substr(2))
		if a.begins_with("fps="):
			Engine.max_fps = int(a.substr(4)) # a slow window: several physics ticks per drawn frame
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	await _frames(30)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 120000:
		var gc = scene.get("ground_cover")
		if gc == null or gc.done:
			break
		await _frames(10)
	var fk = scene.foot_ik
	skel = fk.get_skeleton()
	skel.skeleton_updated.connect(_on_pose)
	scene.player.global_position = Vector3(at.x, scene._ground_height(at.x, at.y) + 0.3, at.y)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(40)
	print("FEET sole_lift %.3f ball_lift %.3f heel_lift %.3f" % [fk.sole_lift, fk._ball_lift, fk._heel_lift])
	Input.action_press("move_forward")
	scene.cam_yaw = yaw
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	for i in n:
		await process_frame
		var pp: Vector3 = scene.player.global_position
		var line := "FEET %02d p (%.2f %.3f %.2f) rise %.3f drop %.3f foot [%.3f %.3f] err [%.3f %.3f] w %.2f wb %.2f |" % [i, pp.x, pp.y, pp.z, fk._rise, fk._drop, fk._foot[0], fk._foot[1], fk.last_error[0], fk.last_error[1], fk._w, fk._wb]
		for k in soles.size():
			var s: Vector3 = soles[k]
			var q := PhysicsRayQueryParameters3D.create(s + Vector3(0, 0.6, 0), s - Vector3(0, 0.6, 0), 1 | (1 << 18))
			var h: Dictionary = space.intersect_ray(q)
			line += " %s %.3f" % [["bl", "hl", "br", "hr"][k], (s.y - h.position.y) if h else 9.0]
		print(line)
	Input.action_release("move_forward")
	quit(0)


func _on_pose() -> void:
	var gt := skel.global_transform
	var fk = scene.foot_ik
	var out := []
	for side in ["l", "r"]:
		out.append(gt * skel.get_bone_global_pose(PlayerBones.find(skel, "ball_" + side)).origin - Vector3(0, fk._ball_lift, 0))
		out.append(gt * skel.get_bone_global_pose(PlayerBones.find(skel, "foot_" + side)).origin - Vector3(0, fk._heel_lift, 0))
	soles = out

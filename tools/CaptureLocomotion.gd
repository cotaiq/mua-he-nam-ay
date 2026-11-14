extends SceneTree
func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(900, 900))
	var holder := Node3D.new()
	root.add_child(holder)
	var game := Node3D.new()
	var gs := GDScript.new()
	gs.source_code = "extends Node3D\nvar scene_data := {}\nvar clouds := []\n"
	gs.reload()
	game.set_script(gs)
	game.scene_data = JSON.parse_string(FileAccess.get_file_as_string("res://assets/scene.json"))
	holder.add_child(game)
	var realism = load("res://Realism.gd").new(game)
	realism.create_environment(holder)
	realism.create_sun(holder)
	realism.update_time(600.0, false, 10.0)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.mesh.size = Vector2(20, 20)
	ground.material_override = realism._surface({"base": Color(0.5, 0.45, 0.35), "top": 1, "side": 1, "tint": 0.3})
	holder.add_child(ground)
	realism.characters = load("res://RealismCharacters.gd").new(realism)
	var p: Node3D = load("res://assets/models/00000_Player.glb").instantiate()
	holder.add_child(p)
	var rig := {}
	for leg in p.find_children("*Leg_L", "Node3D", true, false):
		rig = realism.characters.build(leg.get_parent(), true, 0)

	var player: AnimationPlayer = rig.anim
	var skel: Skeleton3D = rig.skeleton
	var cam := Camera3D.new()
	holder.add_child(cam)
	cam.position = Vector3(2.8, 1.0, 0)
	cam.look_at(Vector3(0, 0.7, 0))
	cam.fov = 35
	cam.current = true
	DirAccess.make_dir_recursive_absolute("res://artifacts/locomotion")
	for clip in ["Idle", "Walk", "Jog_Fwd", "Sprint", "Player_Jog", "Player_Sprint"]:
		player.play(clip, 0)
		player.seek(0.35, true)
		player.pause()
		for i in 4:
			await process_frame
		skel.force_update_all_bone_transforms()
		var pelvis = skel.get_bone_global_pose(skel.find_bone("spine_01")).origin
		var neck = skel.get_bone_global_pose(skel.find_bone("neck_01")).origin
		var lean = rad_to_deg(atan2(neck.z-pelvis.z, neck.y-pelvis.y))
		print("POSTURE ",clip," torso lean ",lean)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://artifacts/locomotion/"+clip+".png")
	player.stop()
	rig.clear()
	holder.free()
	realism = null
	await process_frame
	quit()

extends SceneTree
func _initialize():
	var p = load("res://assets/thirdparty/quaternius/characters/UAL1_Standard.glb")
	var n = p.instantiate()
	var pl = n.find_children("", "AnimationPlayer", true, false)[0]
	print("ANIMS ", pl.get_animation_list())
	var q = load("res://assets/characters/npc/treant.glb")
	var m = q.instantiate()
	var sk = m.find_children("", "Skeleton3D", true, false)
	print("TREANT SKEL ", sk.size(), " bones ", sk[0].get_bone_count() if sk.size() else -1)
	var pl2 = m.find_children("", "AnimationPlayer", true, false)
	print("TREANT ANIMPLAYERS ", pl2.size())
	quit()

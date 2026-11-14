extends RefCounted
# The village's two national flags as real cloth in the wind (game/world/
# ClothFlag.gd + shaders/cloth_flag.gdshader), replacing the imported ones:
#
#  * the school's flagpole (TownRoot_00: mesh_519 the pole, mesh_195 the
#    cloth, mesh_196 the star). The old cloth was a 16 cm thick box with the
#    star sunk into its middle, so only half of the star showed and it could
#    not wave. The pole and the stepped base had no collider either: a
#    pupil walked through the pole and sank into the top step.
#  * the diagonal-staff flag by the entrance (the VillageFlag entity).

const ClothFlag = preload("res://game/world/ClothFlag.gd")
const SCHOOL_POLE := Vector3(-20.0, 0.5, -86.995) # the pole's foot
const SCHOOL_POLE_H := 8.0
const SCHOOL_FLAG := Vector2(2.0, 1.3333)
const SCHOOL_FLAG_TOP := 8.15
const STAFF_TIP := Vector3(-2.6, 5.0, 0.1) # world, the diagonal staff's free end
const STAFF_FLAG := Vector2(1.32, 0.88)


static func build(game) -> void:
	_hide(game.scene_root, ["mesh_195", "mesh_196"])
	var school := ClothFlag.make(SCHOOL_FLAG.x, SCHOOL_FLAG.y)
	school.name = "School flag"
	game.scene_root.add_child(school)
	school.global_position = Vector3(SCHOOL_POLE.x, SCHOOL_FLAG_TOP, SCHOOL_POLE.z)
	# solid pole, and a walkable top step (the base itself is already solid)
	var body := StaticBody3D.new()
	body.name = "School flagpole"
	var pole := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.07
	cyl.height = SCHOOL_POLE_H
	pole.shape = cyl
	pole.position = SCHOOL_POLE + Vector3(0.0, SCHOOL_POLE_H * 0.5, 0.0)
	body.add_child(pole)
	var step := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.2, 0.12, 2.2)
	step.shape = box
	step.position = Vector3(-20.0, 0.5, -87.0)
	body.add_child(step)
	game.scene_root.add_child(body)
	# the entrance flag
	var f: Node3D = game.get("flag")
	if f != null:
		_hide(f, ["mesh_1", "mesh_2"])
		var cloth := ClothFlag.make(STAFF_FLAG.x, STAFF_FLAG.y)
		cloth.name = "Entrance flag"
		f.add_child(cloth)
		cloth.global_position = STAFF_TIP


static func _hide(root: Node, names: Array) -> void:
	for nm: String in names:
		for mi in root.find_children(nm, "MeshInstance3D", true, false):
			(mi as MeshInstance3D).visible = false

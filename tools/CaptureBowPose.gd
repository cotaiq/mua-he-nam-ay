extends SceneTree
# Poses the player at Bow_Draw t=0.8, Bow_Hold, Bow_Release (end) and
# Rod_Hold with a simple bow/arrow/rod mesh placed from the hand bones, and
# renders each from the side, the front and a 3/4 view to
# artifacts/realism/bow-<pose>-<view>.png.
# Usage: godot --path . --script res://tools/CaptureBowPose.gd

const POSES := [["draw", "Bow_Draw", 0.8], ["hold", "Bow_Hold", 0.0], ["release", "Bow_Release", 0.35], ["rod", "Rod_Hold", 0.0], ["nock", "Bow_Draw", 0.0], ["mid", "Bow_Draw", 0.4]]
# camera offsets from the chest, character faces +Z, its left is +X
const VIEWS := [["side", Vector3(2.6, 0.1, 0.0), ""], ["front", Vector3(0.0, 0.1, 2.8), ""], ["q34", Vector3(1.9, 0.3, 1.9), ""], ["back", Vector3(-1.8, 0.3, -1.9), ""], ["handR", Vector3(-0.55, 0.12, 0.25), "hand_r"], ["handL", Vector3(0.1, 0.25, 0.6), "hand_l"]]

var props: Node3D
var mat: StandardMaterial3D
var string_mat: StandardMaterial3D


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
	var model: Node3D = rig.model
	var skel: Skeleton3D = model.find_children("", "Skeleton3D", true, false)[0]
	mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.28, 0.13)
	mat.roughness = 0.7
	string_mat = StandardMaterial3D.new()
	string_mat.albedo_color = Color(0.92, 0.9, 0.82)
	props = Node3D.new()
	holder.add_child(props)
	var cam := Camera3D.new()
	holder.add_child(cam)
	cam.fov = 30.0
	var only := ""
	for a in OS.get_cmdline_user_args():
		only = a
	for pose in POSES:
		if only != "" and pose[0] != only:
			continue
		player.play(pose[1], 0.0)
		player.seek(pose[2], true)
		player.pause()
		for f in 3:
			await process_frame
		_props(skel, pose[0])
		var chest := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("spine_03"))
		var face_yaw := model.global_transform.basis.z
		var basis := Basis.looking_at(-face_yaw, Vector3.UP)
		for view in VIEWS:
			var focus := chest.origin + Vector3(0, 0.02, 0) + basis * Vector3(0.0, 0.0, 0.12)
			if view[2] != "":
				focus = _fist(skel, "r" if view[2] == "hand_r" else "l")
			cam.position = focus + basis * view[1] if view[2] != "" else chest.origin + basis * view[1]
			cam.look_at(focus)
			cam.current = true
			for f in 6:
				await process_frame
			await RenderingServer.frame_post_draw
			var out := ProjectSettings.globalize_path("res://artifacts/realism/bow-%s-%s.png" % [pose[0], view[0]])
			root.get_texture().get_image().save_png(out)
			print("saved ", out)
	quit()


func _bone(skel: Skeleton3D, name: String) -> Transform3D:
	return skel.global_transform * skel.get_bone_global_pose(skel.find_bone(name))


# Centre of a fist: inside the curled middle finger.
func _fist(skel: Skeleton3D, side: String) -> Vector3:
	return (_bone(skel, "middle_01_" + side).origin + _bone(skel, "middle_03_" + side).origin) * 0.5


func _props(skel: Skeleton3D, pose: String) -> void:
	for c in props.get_children():
		c.free()
	var unit := skel.global_transform.basis.get_scale().x
	if pose == "rod":
		var a := _fist(skel, "l")
		var b := _fist(skel, "r")
		var dir := (b - a).normalized()
		_rod(a - dir * 0.08, a + dir * 1.8, 0.012, 0.005, mat)
		return
	var hl := _bone(skel, "hand_l")
	var grip := _fist(skel, "l")
	var up := (hl.basis.z.normalized() * cos(deg_to_rad(8.0)) + hl.basis.y.normalized() * sin(deg_to_rad(8.0))).normalized()
	var fwd := (grip - _bone(skel, "Head").origin)
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var half := 0.55
	# stave: bent toward the target, tips pulled back toward the archer
	var pts: Array[Vector3] = []
	for i in 13:
		var s := lerpf(-1.0, 1.0, float(i) / 12.0)
		pts.append(grip + up * s * half + fwd * 0.02 - fwd * 0.16 * s * s)
	for i in 12:
		_rod(pts[i], pts[i + 1], 0.014, 0.014, mat)
	var top := pts[12]
	var bottom := pts[0]
	if pose == "release":
		_rod(top, bottom, 0.002, 0.002, string_mat)
		return
	var nock := (_bone(skel, "index_02_r").origin + _bone(skel, "ring_02_r").origin) * 0.5
	_rod(top, nock, 0.002, 0.002, string_mat)
	_rod(bottom, nock, 0.002, 0.002, string_mat)
	var arrow_dir := (grip - nock).normalized()
	_rod(nock, grip + arrow_dir * 0.12, 0.004, 0.004, string_mat)


func _rod(a: Vector3, b: Vector3, r0: float, r1: float, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = r1
	cyl.bottom_radius = r0
	cyl.height = a.distance_to(b)
	cyl.radial_segments = 8
	mi.mesh = cyl
	mi.material_override = m
	props.add_child(mi)
	var y := (b - a).normalized()
	var x := y.cross(Vector3.UP if absf(y.y) < 0.95 else Vector3.RIGHT).normalized()
	mi.global_transform = Transform3D(Basis(x, y, x.cross(y)), (a + b) * 0.5)

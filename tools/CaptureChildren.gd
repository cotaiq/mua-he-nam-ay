extends SceneTree
# Children and soft adults on screen (RealismCharacters child build): a boy, a
# girl, the school-gate group, the player (front/side/back), the elder and the
# officer, plus an adult man for scale. PNGs to artifacts/children/<tag>_*.png.
# Usage: godot --position -4000,-4000 --path . --script res://tools/CaptureChildren.gd -- --fresh [--tag=after] [--only=boy,girl]

const Elder = preload("res://game/quest/Elder.gd")
const Police = preload("res://game/life/village/Police.gd")
const GATE_MODELS := ["00000_Player.glb", "00013_Person_024.glb", "00029_Person_040.glb", "00003_Person_003.glb", "00005_Person_005.glb", "00007_Person_007.glb"]

var holder: Node3D
var realism
var cam: Camera3D
var tag := "after"
var only: PackedStringArray = []
var _spot := 0


func _initialize() -> void:
	call_deferred("_run")


func _arg(prefix: String) -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(prefix):
			return a.substr(prefix.length())
	return ""


func _run() -> void:
	tag = _arg("--tag=") if _arg("--tag=") != "" else "after"
	if _arg("--only=") != "":
		only = _arg("--only=").split(",")
	holder = Node3D.new()
	root.add_child(holder)
	var game := Node3D.new()
	var gs := GDScript.new()
	gs.source_code = "extends Node3D\nvar scene_data := {}\nvar clouds := []\n"
	gs.reload()
	game.set_script(gs)
	game.scene_data = JSON.parse_string(FileAccess.get_file_as_string("res://assets/scene.json"))
	holder.add_child(game)
	realism = load("res://Realism.gd").new(game)
	realism.create_environment(holder)
	realism.create_sun(holder)
	realism.update_time(600.0, false, 10.0)
	var ground := MeshInstance3D.new()
	ground.mesh = PlaneMesh.new()
	ground.mesh.size = Vector2(2000, 2000)
	ground.material_override = realism._surface({"base": Color(0.42, 0.5, 0.3), "top": 1, "side": 1, "tint": 0.3})
	holder.add_child(ground)
	realism.characters = load("res://RealismCharacters.gd").new(realism)
	cam = Camera3D.new()
	holder.add_child(cam)
	cam.current = true
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/children"))

	if _want("boy"):
		var boy := _bare(true, 3, {})
		await _view("boy", [boy], [["front", 0.0, 0.7, 3.6, 1.05], ["side", 90.0, 0.7, 3.6, 1.05], ["face", 0.0, 1.25, 1.1, 1.18]])
	if _want("girl"):
		var girl := _bare(true, 1, {"female": true})
		realism.characters.set_child_gender(girl.info, true)
		await _view("girl", [girl], [["front", 0.0, 0.7, 3.6, 1.05], ["side", 90.0, 0.7, 3.6, 1.05], ["face", 0.0, 1.25, 1.1, 1.18]])
		var buns := _bare(true, 1, {"female": true})
		realism.characters.set_child_gender(buns.info, true, "Hair_Buns")
		await _view("girl_buns", [buns], [["front", 0.0, 0.7, 3.6, 1.05]])
	if _want("gate"):
		var group: Array = []
		for i in GATE_MODELS.size():
			var p := _model(GATE_MODELS[i], true, i)
			if not p.is_empty():
				group.append(p)
		await _view("gate", group, [["front", 0.0, 0.65, 5.5, 1.0], ["three", 35.0, 0.65, 5.5, 1.0]], 0.85)
	if _want("player"):
		var pl := _model("00000_Player.glb", true, 0)
		if not pl.is_empty():
			await _view("player", [pl], [["front", 0.0, 0.7, 3.6, 1.05], ["side", 90.0, 0.7, 3.6, 1.05], ["back", 180.0, 0.7, 3.6, 1.05]])
	if _want("elder"):
		var el := _bare(false, 77, Elder.OUTFIT.duplicate())
		await _view("elder", [el], [["front", 0.0, 0.85, 4.2, 1.2], ["side", 90.0, 0.85, 4.2, 1.2], ["face", 0.0, 1.45, 1.3, 1.4]])
	if _want("officer"):
		var cop := _bare(false, 700, Police.OUTFIT.duplicate())
		await _view("officer", [cop], [["front", 0.0, 0.85, 4.2, 1.2], ["side", 90.0, 0.85, 4.2, 1.2], ["face", 0.0, 1.5, 1.3, 1.4]])
	if _want("adult"):
		var man := _bare(false, 5, {"shirt": Color(0.5, 0.55, 0.6), "sleeve": 0.4, "pants": Color(0.2, 0.2, 0.25), "pants_len": 1.0, "scarf": false})
		var woman := _bare(false, 6, {"female": true, "shirt": Color(0.6, 0.3, 0.3), "sleeve": 0.4, "pants": Color(0.2, 0.2, 0.25), "pants_len": 1.0, "scarf": false})
		await _view("adult", [man, woman], [["front", 0.0, 0.85, 5.0, 1.2]], 1.0)
	if _want("anims"):
		# clips must still play on the reshaped skeleton, feet on the ground
		var row: Array = []
		for clip in ["Walk", "Jog_Fwd", "Sprint", "Sitting_Idle", "Bow_Hold", "Idle_Talking", "Crouch_Idle"]:
			var kid3 := _bare(true, 3, {})
			kid3.info.anim.play(clip)
			kid3.info.anim.seek(0.3, true)
			row.append(kid3)
		var old_row := _bare(false, 77, Elder.OUTFIT.duplicate())
		old_row.info.anim.play("Walk")
		old_row.info.anim.seek(0.3, true)
		row.append(old_row)
		await _view("anims", row, [["front", 0.0, 0.7, 7.5, 1.0], ["side", 90.0, 0.7, 7.5, 1.0]], 1.05)
	if _want("compare"):
		var kid := _bare(true, 3, {})
		var kid2 := _bare(true, 1, {"female": true})
		realism.characters.set_child_gender(kid2.info, true)
		var man2 := _bare(false, 5, {"shirt": Color(0.5, 0.55, 0.6), "sleeve": 0.4, "pants": Color(0.2, 0.2, 0.25), "pants_len": 1.0, "scarf": false})
		var el2 := _bare(false, 77, Elder.OUTFIT.duplicate())
		var cop2 := _bare(false, 700, Police.OUTFIT.duplicate())
		await _view("compare", [kid, kid2, man2, el2, cop2], [["front", 0.0, 0.85, 6.5, 1.1]], 1.0)
	quit()


func _want(n: String) -> bool:
	return only.is_empty() or n in only


# A bare rig (a left leg and a left arm under a torso), the way the character
# preview builds one.
func _bare(child: bool, seed: int, outfit: Dictionary) -> Dictionary:
	var body := Node3D.new()
	body.name = "Cap_%d" % seed
	var leg := Node3D.new()
	leg.name = "Cap_Leg_L"
	leg.position.y = 0.4
	body.add_child(leg)
	var torso := Node3D.new()
	body.add_child(torso)
	var arm := Node3D.new()
	arm.name = "Cap_Arm_L"
	torso.add_child(arm)
	holder.add_child(body)
	var o := {"shirt": Color(0.62, 0.78, 0.86), "sleeve": 0.3, "pants": Color(0.13, 0.17, 0.32), "pants_len": 0.6, "shoe": Color(0.24, 0.2, 0.17), "scarf": child}
	if child:
		o = {}
	for k in outfit:
		o[k] = outfit[k]
	var info: Dictionary = realism.characters.build(body, child, seed, o)
	if info.has("anim"):
		info.anim.seek(0.4, true)
	return {"body": body, "info": info}


# A real village model (pupil build), which brings its school bag and hair.
func _model(file: String, child: bool, seed: int) -> Dictionary:
	var path := "res://assets/models/" + file
	if not ResourceLoader.exists(path):
		return {}
	var p: Node3D = load(path).instantiate()
	holder.add_child(p)
	var legs := p.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		return {}
	var body: Node3D = legs[0].get_parent()
	var info: Dictionary = realism.characters.build(body, child, seed)
	if info.has("anim"):
		info.anim.seek(0.4, true)
	return {"body": p, "info": info}


# Lays the subjects in a row at a fresh spot and shoots them: each view is
# [name, yaw of the row (deg), look height, camera distance, camera height].
func _view(name: String, subjects: Array, views: Array, spacing := 1.1) -> void:
	_spot += 1
	var origin := Vector3(_spot * 40.0, 0.0, 0.0)
	var n := subjects.size()
	for i in n:
		var s: Dictionary = subjects[i]
		var b: Node3D = s.body
		b.position = origin + Vector3((i - (n - 1) * 0.5) * spacing, 0.0, 0.0)
		b.rotation.y = 0.0
	for v in views:
		var yaw := deg_to_rad(float(v[1]))
		var dist: float = float(v[3])
		var look := origin + Vector3(0.0, float(v[2]), 0.0)
		var pos := look + Vector3(sin(yaw), 0.0, cos(yaw)) * dist
		pos.y = float(v[4])
		cam.fov = 30.0 if n < 3 else 34.0
		if str(v[0]) == "face":
			cam.fov = 24.0
		cam.position = pos
		cam.look_at(look)
		for f in 30:
			await process_frame
		await RenderingServer.frame_post_draw
		var path := ProjectSettings.globalize_path("res://artifacts/children/%s_%s_%s.png" % [tag, name, str(v[0])])
		root.get_texture().get_image().save_png(path)
		print("CAPTURED ", path)

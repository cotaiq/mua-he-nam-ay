extends SceneTree
# Renders pupils and adults side by side to artifacts/realism/characters-*.png.
# Usage: godot --path . --script res://tools/CaptureCharacters.gd

const LINEUP := ["00000_Player.glb", "00013_Person_024.glb", "00029_Person_040.glb", "00003_Person_003.glb", "00005_Person_005.glb"]


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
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
	var i := 0
	for file in LINEUP:
		var path: String = "res://assets/models/" + file
		if not ResourceLoader.exists(path):
			continue
		var p: Node3D = load(path).instantiate()
		holder.add_child(p)
		p.position = Vector3(-2.0 + i * 1.0, 0.0, 0.0)
		for leg in p.find_children("*Leg_L", "Node3D", true, false):
			var body: Node3D = leg.get_parent()
			var pupil: bool = realism.is_pupil(str(body.name))
			realism.characters.build(body, pupil, i)
			print(body.name, " pupil=", pupil)
		i += 1
	var cam := Camera3D.new()
	holder.add_child(cam)
	cam.fov = 38.0
	var shots := [[Vector3(0.0, 1.2, 5.0), Vector3(0.0, 0.8, 0.0)], [Vector3(-1.6, 1.25, 1.6), Vector3(-1.6, 1.05, 0.0)]]
	var n := 0
	for shot in shots:
		cam.position = shot[0]
		cam.look_at(shot[1])
		cam.current = true
		for f in 40:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/realism/characters-%d.png" % n))
		n += 1
	quit()

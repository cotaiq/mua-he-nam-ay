extends SceneTree
# The animals as the game builds them (RealismAnimals.add, Meshy bodies when
# present) in a plain studio, mid-clip, from the side and from 3/4 front.
#   godot --path D:/game --position -4000,-4000 --script res://tools/CaptureAnimals.gd [-- clip=Walk only=Wolf,Rat]
# Writes artifacts/animals/studio/<Name>_<clip>.png.

const KINDS := {"Wolf": 1.4, "ShibaInu": 0.8, "CowB": 2.4, "Stag": 1.8, "Deer": 1.5, "Fox": 0.8, "Rat": 0.3, "FishA": 0.35, "FishB": 0.5}

var opts := {}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		opts[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_run.call_deferred()


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/animals/studio"))
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.62, 0.7, 0.78)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.78, 0.82)
	env.environment.ambient_light_energy = 0.7
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 35, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.42, 0.5, 0.3)
	floor_mi.material_override = fm
	root.add_child(floor_mi)
	var cam := Camera3D.new()
	cam.fov = 35
	root.add_child(cam)
	cam.make_current()
	var animals = load("res://RealismAnimals.gd").new(null)
	var clip := str(opts.get("clip", "Walk"))
	var only: Array = str(opts.get("only", "")).split(",", false)
	for kind in KINDS:
		if not only.is_empty() and not only.has(kind):
			continue
		var length: float = KINDS[kind]
		var node := Node3D.new()
		root.add_child(node)
		animals.add(node, kind, length)
		var a: Dictionary = animals.animals[-1]
		var ap: AnimationPlayer = a.player
		var name_played := ""
		if ap != null:
			for want in [clip, "Swim", "Idle"]:
				if a.clips.has(want):
					name_played = a.clips[want]
					break
			if name_played != "":
				ap.play(name_played)
				ap.seek(0.35, true)
		for view in [["side", Vector3(1, 0.35, 0)], ["front", Vector3(0.7, 0.45, 0.8)]]:
			var d: Vector3 = (view[1] as Vector3).normalized()
			var c := Vector3(0, length * 0.3, 0)
			cam.position = c + d * length * 2.6
			cam.look_at(c)
			for i in 4:
				await process_frame
			var img := get_root().get_texture().get_image()
			var out := "res://artifacts/animals/studio/%s_%s_%s.png" % [kind, view[0], name_played.get_slice("|", 1) if name_played.contains("|") else name_played]
			img.save_png(ProjectSettings.globalize_path(out))
			print("ANIMAL ", kind, " ", view[0], " clip=", name_played, " meshes=", node.find_children("", "MeshInstance3D", true, false).size())
		node.queue_free()
		animals.animals.clear()
		await process_frame
	quit(0)

extends SceneTree
# Loads every script under game/world (and a few roots) and reports parse
# errors quickly, without booting the game. Usage: godot --headless --script res://tools/ParseCheck.gd
func _init() -> void:
	var bad := 0
	for path in ["res://SceneRebuilder.gd", "res://game/world/"]:
		var files: Array = []
		if path.ends_with(".gd"):
			files.append(path)
		else:
			for f in DirAccess.get_files_at(path):
				if f.ends_with(".gd"):
					files.append(path + f)
		for f: String in files:
			var s = load(f)
			if s == null or not (s as GDScript).can_instantiate():
				print("PARSE FAIL ", f)
				bad += 1
	print("PARSE CHECK done, failures: ", bad)
	quit()

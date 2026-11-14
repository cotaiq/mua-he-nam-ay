extends SceneTree
# Task 3 self-check: the world terrain shader compiles and the three texture
# arrays load with the expected 11 layers.

func _initialize() -> void:
	var ok := true
	var shader: Shader = load("res://shaders/world_terrain.gdshader")
	if shader == null:
		print("SHADER LOAD FAILED")
		ok = false
	else:
		var mat := ShaderMaterial.new()
		mat.shader = shader
		print("shader loaded OK, code length=", shader.code.length())

	for name in ["albedo", "normal", "orm"]:
		var path := "res://assets/world/terrain_%s.res" % name
		var tex: Texture2DArray = load(path)
		if tex == null:
			print(name, " FAILED TO LOAD")
			ok = false
			continue
		print(name, " layers=", tex.get_layers(), " w=", tex.get_width(), " h=", tex.get_height())
		if tex.get_layers() != 11:
			ok = false

	print("RESULT: ", "OK" if ok else "FAILED")
	quit(0 if ok else 1)

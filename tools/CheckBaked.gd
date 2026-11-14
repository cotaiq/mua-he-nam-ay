extends SceneTree
# Loads and instantiates the baked scene (headless is fine) and reports what
# it contains; any missing resource/script shows up as an ERROR in the log.
# Usage: Godot_v4.7.2-stable_win64_console.exe --headless --path .
#        --script res://tools/CheckBaked.gd -- [res://baked/Baked.tscn]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[0] if args.size() > 0 else "res://baked/Baked.tscn"
	var t0 := Time.get_ticks_msec()
	var ps = ResourceLoader.load(path, "PackedScene", ResourceLoader.CACHE_MODE_IGNORE)
	if ps == null:
		print("CHECK FAIL: cannot load ", path)
		quit(1)
		return
	var inst: Node = ps.instantiate()
	if inst == null:
		print("CHECK FAIL: cannot instantiate ", path)
		quit(1)
		return
	var counts := {}
	var scripted := 0
	var no_mesh := 0
	var stack: Array = [inst]
	var total := 0
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		total += 1
		counts[n.get_class()] = counts.get(n.get_class(), 0) + 1
		if n.get_script() != null:
			scripted += 1
		if n is MeshInstance3D and n.mesh == null:
			no_mesh += 1
		if n is MultiMeshInstance3D and (n.multimesh == null or n.multimesh.mesh == null):
			no_mesh += 1
		stack.append_array(n.get_children())
	print("CHECK loaded %s in %d ms: %d nodes, %d scripted, %d empty geometry" % [path, Time.get_ticks_msec() - t0, total, scripted, no_mesh])
	print("CHECK classes: ", counts)
	inst.free()
	print("CHECK %s" % ("OK" if scripted == 0 and no_mesh == 0 else "FAIL"))
	quit(0 if scripted == 0 and no_mesh == 0 else 1)

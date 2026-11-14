extends SceneTree
# Headless unit test runner. Finds every tests/**/test_*.gd by itself, so
# several people can add suites without editing this file.
# godot --headless --path . --script res://tests/run_tests.gd [-- --only=substring]
#
# Some suites load the real game assets (audio manifest, world binaries), which
# are not in git (AC-01.5). On a checkout without assets/ they are skipped, not
# failed: tests/needs_assets.txt lists them, and the summary counts them so a
# suite cannot vanish silently.
#   SKIP <path> (assets absent)
#   TESTS PASSED: <n> run, <m> failed, <k> skipped
# A skipped suite still counts its tests in <k>, so run + skipped is the whole
# suite and a suite cannot disappear without the CI's total check noticing.

const ASSETS_PROBE := "res://assets/world/overview.bin"
const NEEDS_ASSETS := "res://tests/needs_assets.txt"


func _suites() -> Array[String]:
	var out: Array[String] = []
	_scan("res://tests", out)
	out.sort()
	return out


func _scan(dir_path: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for f in d.get_files():
		if f.begins_with("test_") and f.ends_with(".gd"):
			out.append(dir_path.path_join(f))
	for sub in d.get_directories():
		_scan(dir_path.path_join(sub), out)


# The suites that cannot run without assets/. Blank lines and # comments are
# allowed; paths may be written with or without the res:// prefix.
func _needs_assets() -> Dictionary:
	var out := {}
	if not FileAccess.file_exists(NEEDS_ASSETS):
		return out
	for raw in FileAccess.get_file_as_string(NEEDS_ASSETS).split("\n"):
		var p := raw.strip_edges()
		if p == "" or p.begins_with("#"):
			continue
		if not p.begins_with("res://"):
			p = "res://" + p
		out[p] = true
	return out


# The tests a skipped suite holds. They are counted as skipped, not dropped:
# the CI compares run + skipped with the suite's total, so losing a suite
# shows up as a red build instead of a smaller green one.
func _count_tests(path: String) -> int:
	var script: GDScript = load(path)
	if script == null or not script.can_instantiate():
		return 0
	var n := 0
	for m in script.get_script_method_list():
		if m.name.begins_with("test_"):
			n += 1
	return n


func _initialize() -> void:
	var only := ""
	# --shard=i/n runs every nth suite: tools/test_parallel.py spreads the
	# shards over several headless processes instead of one serial run.
	var shard_i := 0
	var shard_n := 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7)
		elif a.begins_with("--shard="):
			var parts := a.substr(8).split("/")
			if parts.size() == 2:
				shard_i = int(parts[0])
				shard_n = maxi(1, int(parts[1]))
	var has_assets := FileAccess.file_exists(ASSETS_PROBE)
	var needs_assets := _needs_assets()
	var failed: Array[String] = []
	var count := 0
	var skipped := 0
	var times: Array = [] # [msec, "file::test"] — the slowest tests print at the end
	var suites := _suites()
	var suite_i := 0
	for path in suites:
		suite_i += 1
		if suite_i % shard_n != shard_i % shard_n:
			continue
		if only != "" and not (only in path):
			continue
		if not has_assets and needs_assets.has(path):
			skipped += _count_tests(path)
			print("SKIP %s (assets absent)" % path)
			continue
		var script: GDScript = load(path)
		# a suite with a parse error loads but has no methods: count it as a failure
		if script == null or not script.can_instantiate():
			failed.append(path + " (failed to load / parse error)")
			continue
		for m in script.get_script_method_list():
			var name: String = m.name
			if not name.begins_with("test_"):
				continue
			var t = script.new()
			t.current = path.get_file() + "::" + name
			# await it: a test that really waits (a frame, a timer) would otherwise
			# stop at its first await and its later checks would never run
			var t0: int = Time.get_ticks_msec()
			await t.call(name)
			times.append([Time.get_ticks_msec() - t0, t.current])
			count += 1
			failed.append_array(t.failures)
	for f in failed:
		print("FAIL ", f)
	print("TESTS %s: %d run, %d failed, %d skipped" % ["PASSED" if failed.is_empty() else "FAILED", count, failed.size(), skipped])
	times.sort_custom(func(a, b): return a[0] > b[0])
	for i in mini(15, times.size()):
		print("SLOW %6d ms  %s" % [times[i][0], times[i][1]])
	quit(0 if failed.is_empty() else 1)

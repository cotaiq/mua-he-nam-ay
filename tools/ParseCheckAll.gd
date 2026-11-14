extends SceneTree
# ParseCheckAll: the CI parse gate (TECH-PLAN §8.1 step 2, TECH-DESIGN §2.8(1)).
# Compiles every .gd that ships with the game, without booting it:
#   - res://game/   (recursive)
#   - res://ui/     (recursive)
#   - the root scripts (res://*.gd, e.g. SceneRebuilder.gd, GameHUD.gd)
# A file fails when it does not load, or loads into something that cannot be
# instantiated (the engine's own parse/compile verdict, not a hand-rolled one).
#
# Skip list - each entry has to say why, because a silent skip is a blind spot:
#   res://tests/        test-only scripts. They are not shipped, and the `tests`
#                       job already fails when one of them breaks.
#   res://tools/        dev + CI tooling (this file included). A broken tool
#                       must not fail the game's parse gate; tools are checked
#                       by the job that runs them.
#   res://.superpowers/ generated agent workspace, not part of the build.
#   res://.godot/       engine import/cache output, rewritten on every run.
#   res://artifacts/    captured screenshots, movies and logs; not source.
#
# Output contract (read by the `parse-all` job - keep the wording):
#   PARSE FAIL: <path>[:<line>] <message>   one per broken script; the line is
#                                           the engine's own, dropped when the
#                                           engine does not name one
#   PARSE CHECK ALL: <n> files scanned, failures: <m>
# Usage: godot --headless --path . --script res://tools/ParseCheckAll.gd

const SCAN_ROOTS := ["res://game/", "res://ui/"]
const SKIP_DIRS := ["res://tests/", "res://tools/", "res://.superpowers/",
		"res://.godot/", "res://artifacts/"]


func _init() -> void:
	var files := _collect()
	var failures := 0
	for path in files:
		if not _parses(path):
			failures += 1
			_report_failure(path)
	print("PARSE CHECK ALL: %d files scanned, failures: %d" % [files.size(), failures])
	quit(1 if failures > 0 else 0)


func _collect() -> Array[String]:
	var out: Array[String] = []
	for root in SCAN_ROOTS:
		_collect_dir(root, out)
	for f in DirAccess.get_files_at("res://"):
		if f.ends_with(".gd"):
			out.append("res://" + f)
	out.sort()
	return out


func _collect_dir(path: String, out: Array[String]) -> void:
	if not path.ends_with("/"):
		path += "/"
	for skip in SKIP_DIRS:
		if path.begins_with(skip):
			return
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for f in dir.get_files():
		if f.ends_with(".gd"):
			out.append(path + f)
	for d in dir.get_directories():
		_collect_dir(path + d, out)


func _parses(path: String) -> bool:
	var res := load(path)
	if res == null:
		return false
	if not (res is GDScript):
		return false
	return (res as GDScript).can_instantiate()


# The engine prints the line and the message on stderr while loading, which this
# process cannot read back. So for a broken file only, ask the engine again in
# check-only mode and keep its own words: same parser, real line number.
func _report_failure(path: String) -> void:
	var line := ""
	var msg := "does not parse"
	var out: Array = []
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--check-only", "--script", path]
	OS.execute(OS.get_executable_path(), args, out, true)
	var text := "\n".join(out)
	# check-only names the offending file and line as "... (res://path.gd:<line>)".
	# Match this file's own path: the output also carries other source locations
	# (the engine's C++ files, a second resource), and taking the first ":<n>)"
	# in the whole text reported the same wrong line for every failure.
	for raw in text.split("\n"):
		var at := raw.find(path + ":")
		if at < 0:
			continue
		var digits := ""
		for ch in raw.substr(at + path.length() + 1):
			if ch < "0" or ch > "9":
				break
			digits += ch
		if digits != "":
			line = ":" + digits
			break
	for raw in text.split("\n"):
		if raw.contains("Parse Error"):
			msg = raw.split("Parse Error:", true, 1)[1].strip_edges()
			break
	# No line from the engine: print the message alone rather than a made-up 0.
	print("PARSE FAIL: %s%s %s" % [path, line, msg])

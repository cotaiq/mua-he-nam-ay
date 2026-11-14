extends Node
# game/DetScan.gd — debug-only, off by default (wave 4 final fix I2).
# Enabled with the user arg `--det-scan` (e.g. `... -- --fresh --det-scan`).
# On the first `Condition "det == 0"` error (Basis::invert) anywhere in the
# engine, it scans the whole tree once, straight away, for zero or
# degenerate global bases (every Node3D, and every Skeleton3D bone's global
# pose) and prints each hit's node path plus the player and camera
# positions, so an engine-internal inversion with no script backtrace can be
# traced to the node that caused it. One shot: later errors are ignored.

const EPS := 1e-9
const MAX_HITS := 40

var game = null
var fired := false
var _logger: DetLogger = null


class DetLogger extends Logger:
	var target: WeakRef
	var _fired := false
	var _lock := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if not ("det == 0" in code or "det == 0" in rationale):
			return
		_lock.lock()
		var first := not _fired
		_fired = true
		_lock.unlock()
		if not first:
			return
		var t = target.get_ref()
		if t == null:
			return
		var where := "%s:%d %s" % [file, line, function]
		if OS.get_thread_caller_id() == OS.get_main_thread_id():
			# scan at once (a transient basis is still there) but print later:
			# printing from inside a logger callback is not safe
			t.call_deferred("_print_lines", t.collect(where + " (main thread, scanned at once)"))
		else:
			t.call_deferred("scan", where + " (thread %d, scanned deferred)" % OS.get_thread_caller_id())

	func _log_message(_message: String, _error: bool) -> void:
		pass


static func wanted() -> bool:
	return "--det-scan" in OS.get_cmdline_user_args()


func _ready() -> void:
	_logger = DetLogger.new()
	_logger.target = weakref(self)
	OS.add_logger(_logger)
	print("DET SCAN: armed")


func _exit_tree() -> void:
	if _logger != null:
		OS.remove_logger(_logger)
		_logger = null


func scan(where := "manual") -> void:
	_print_lines(collect(where))


func _print_lines(lines: Array) -> void:
	for l in lines:
		print(l)


# One pass over the tree; returns the report lines (no printing, so it can
# run inside the logger callback). Empty once it has already run.
func collect(where := "manual") -> Array:
	var out := []
	if fired:
		return out
	fired = true
	var pp := Vector3.ZERO
	if game != null and "player" in game and game.player != null and is_instance_valid(game.player):
		pp = game.player.global_position
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	var cp := cam.global_position if cam != null else Vector3.ZERO
	out.append("DET SCAN: first det == 0 at %s, frame %d, physics frame %d, player %s, camera %s" % [where, Engine.get_process_frames(), Engine.get_physics_frames(), pp, cp])
	var hits := 0
	for n in get_tree().root.find_children("", "Node3D", true, false):
		var n3 := n as Node3D
		var d := n3.global_transform.basis.determinant()
		if absf(d) < EPS:
			hits += 1
			if hits <= MAX_HITS:
				out.append("DET SCAN:   node %s (%s) det %s scale %s at %s" % [n3.get_path(), n3.get_class(), str(d), n3.scale, n3.global_position])
		if n3 is Skeleton3D:
			var sk := n3 as Skeleton3D
			for b in sk.get_bone_count():
				var bd := sk.get_bone_global_pose(b).basis.determinant()
				if absf(bd) < EPS:
					hits += 1
					if hits <= MAX_HITS:
						out.append("DET SCAN:   bone %s:%s det %s" % [sk.get_path(), sk.get_bone_name(b), str(bd)])
	out.append("DET SCAN: %d degenerate transforms found" % hits)
	return out

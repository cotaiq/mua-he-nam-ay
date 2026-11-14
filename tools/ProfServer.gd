extends SceneTree
# tools/ProfServer.gd — a stand-in for the editor's debugger: listens for a game
# started with --remote-debug tcp://127.0.0.1:6007, switches on the "servers"
# and "scripts" profilers and sums the per-function script time. The game's
# own "AT <spot>" / "PROFSEG <name>" output lines split the totals by segment.
# Headless:
#   godot --headless --path D:/game --script res://tools/ProfServer.gd -- [--port=6007] [--out=artifacts/perf/prof.json] [--dump=20]

var server := TCPServer.new()
var peer: StreamPeerTCP
var sigs := {} # function id -> name
var seg := "start"
var segs := {} # seg -> {frames, fn: {name: [self_ms, total_ms, calls]}, frame_ms, process, physics, script, servers: {}}
var dump := 0
var raw := 0
var bad := 0
var _need := -1
var good := 0
var out_path := "res://artifacts/perf/prof.json"
var visual := false # --visual: the per-pass GPU timings (the editor's Visual Profiler)


func _initialize() -> void:
	var port := 6007
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			port = int(a.substr(7))
		elif a.begins_with("--dump="):
			dump = int(a.substr(7))
		elif a.begins_with("--raw="):
			raw = int(a.substr(6))
		elif a.begins_with("--out="):
			out_path = a.substr(6)
		elif a == "--visual":
			visual = true
	server.listen(port, "127.0.0.1")
	print("PROFSERVER listening on ", port)


func _send(msg: String, data: Array) -> void:
	peer.put_var([msg, 1, data])


func _process(_d: float) -> bool:
	if peer == null:
		if server.is_connection_available():
			peer = server.take_connection()
			peer.set_no_delay(true)
			print("PROFSERVER game connected")
			_send("profiler:servers", [true, []])
			if visual:
				_send("profiler:visual", [true])
		return false
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_write()
		print("PROFSERVER game gone, %d messages, %d bad" % [good, bad])
		return true
	var guard := 0
	while guard < 4000:
		guard += 1
		# own framing: a 4-byte length, then the whole encoded variant
		if _need < 0:
			if peer.get_available_bytes() < 4:
				break
			_need = peer.get_u32()
		if peer.get_available_bytes() < _need:
			break
		var got: Array = peer.get_data(_need)
		_need = -1
		if got[0] != OK:
			bad += 1
			continue
		var m = bytes_to_var(got[1])
		if not (m is Array) or m.size() < 3:
			bad += 1
			if bad < 5:
				print("PROFSERVER bad message: ", typeof(m), " ", str(m).left(200))
			continue
		good += 1
		_handle(String(m[0]), m[2])
	return false


func _seg() -> Dictionary:
	if not segs.has(seg):
		segs[seg] = {"frames": 0, "frame_ms": 0.0, "process": 0.0, "physics": 0.0, "script": 0.0, "fn": {}, "servers": {}, "vframes": 0, "visual": {}}
	return segs[seg]


var seen := {}


func _handle(msg: String, data) -> void:
	if not seen.has(msg):
		seen[msg] = true
		print("MSGTYPE ", msg, " ", str(data).left(300))
	if dump > 0 and msg != "output":
		dump -= 1
		print("MSG ", msg, " ", str(data).left(600))
	match msg:
		"output":
			for line in data[0]:
				for l in String(line).split("\n"):
					if l.begins_with("AT ") or l.begins_with("PROFSEG "):
						seg = l.split(" ")[1]
						print("PROFSERVER segment ", seg)
		"debug_enter":
			_send("continue", [])
		"servers:function_signature":
			# [name, id]
			sigs[int(data[1])] = String(data[0])
		"visual:profile_frame":
			# [frame_number, n * 3, (name, cpu_msec, gpu_msec)...]: the times are
			# timestamps from the frame's start; each marker gets the GPU time
			# since the one before it (what the editor's Visual Profiler shows)
			var vs := _seg()
			vs.vframes += 1
			var cnt := int(data[1])
			var k := 2
			var prev := 0.0
			while k + 2 < 2 + cnt and k + 2 < data.size():
				var nm := String(data[k])
				var t := float(data[k + 2])
				vs.visual[nm] = float(vs.visual.get(nm, 0.0)) + maxf(0.0, t - prev)
				prev = maxf(prev, t)
				k += 3
		"servers:profile_frame":
			if raw > 0:
				raw -= 1
				print("RAWFRAME ", str(data).left(4000))
			else:
				_frame(data)


# ServersDebugger::ServersProfileFrame::serialize:
# [frame_number, frame_time, process_time, physics_time, physics_frame_time, script_time,
#  servers.size(), (name, n_items, (item, time)...)..., script_functions.size()*N, (sig_id, call_count, self_time, total_time, internal_time)...]
func _frame(d: Array) -> void:
	var s := _seg()
	s.frames += 1
	s.frame_ms += float(d[1]) * 1000.0
	s.process += float(d[2]) * 1000.0
	s.physics += float(d[3]) * 1000.0
	s.script += float(d[5]) * 1000.0
	var i := 6
	var nserv := int(d[i])
	i += 1
	for k in nserv:
		var sname := String(d[i])
		var items := int(d[i + 1]) # flat count (name, time) * n
		i += 2
		var j := 0
		while j < items:
			var key := sname + "/" + String(d[i + j])
			s.servers[key] = float(s.servers.get(key, 0.0)) + float(d[i + j + 1]) * 1000.0
			j += 2
		i += items
	if i >= d.size():
		return
	var flat := int(d[i]) # 5 values per function: sig id, calls, self, total, internal
	i += 1
	for k in flat / 5:
		var sid := int(d[i])
		var calls := int(d[i + 1])
		var self_t := float(d[i + 2]) * 1000.0
		var total_t := float(d[i + 3]) * 1000.0
		i += 5
		var name: String = sigs.get(sid, "#%d" % sid)
		var row: Array = s.fn.get(name, [0.0, 0.0, 0])
		row[0] += self_t
		row[1] += total_t
		row[2] += calls
		s.fn[name] = row


func _write() -> void:
	var res := {}
	for k in segs:
		var s: Dictionary = segs[k]
		var n: int = maxi(1, int(s.frames))
		var fns: Array = []
		for name in s.fn:
			var r: Array = s.fn[name]
			fns.append({"fn": name, "self_ms": r[0] / n, "total_ms": r[1] / n, "calls": float(r[2]) / n})
		fns.sort_custom(func(a, b): return a.self_ms > b.self_ms)
		var serv: Array = []
		for key in s.servers:
			serv.append({"item": key, "ms": float(s.servers[key]) / n})
		serv.sort_custom(func(a, b): return a.ms > b.ms)
		var vis: Array = []
		var vn: int = maxi(1, int(s.vframes))
		for key in s.visual:
			vis.append({"pass": key, "gpu_ms": float(s.visual[key]) / vn})
		vis.sort_custom(func(a, b): return a.gpu_ms > b.gpu_ms)
		res[k] = {"visual": vis.slice(0, 60), "frames": s.frames, "frame_ms": s.frame_ms / n, "process_ms": s.process / n, "physics_ms": s.physics / n, "script_ms": s.script / n,
			"functions": fns.slice(0, 80), "servers": serv.slice(0, 40)}
		print("SEG %-16s frames %5d frame %.1f process %.1f physics %.1f script %.1f" % [k, s.frames, s.frame_ms / n, s.process / n, s.physics / n, s.script / n])
		for f in fns.slice(0, 15):
			print("   %7.2f self %7.2f total %7.1f calls  %s" % [f.self_ms, f.total_ms, f.calls, f.fn])
		for v in vis.slice(0, 30):
			print("   GPU %7.2f ms  %s" % [v.gpu_ms, v.pass])
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	f.store_string(JSON.stringify(res, "  "))
	f.close()
	print("PROFSERVER wrote ", out_path)

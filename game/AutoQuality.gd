extends Node
# Graphics that fit the device on their own; the player never picks a level.
# The start comes from the device: a phone/tablet or the Mobile/Compatibility
# renderer starts low, an integrated GPU in the middle, a discrete GPU high
# (settings.cfg graphics/quality only fixes the level of tools and tests);
# while playing, the work of each frame (the larger of the GPU time
# and the CPU time, measured by the RenderingServer, so vsync never hides
# headroom) is kept under the frame budget:
#  - fine: the 3D render scale (FSR2 upscales) slides between SCALE_FLOOR and 1.0;
#  - coarse: at the floor and still slow for DOWN_HOLD s, one Realism level
#    down; with the scale at 1.0 and plenty of headroom for UP_HOLD s, one up.
#    A level that had to be left again soon after being tried is not tried
#    again for a while, so it never flip-flops.
# Fixed (no governor) under --script and --write-movie: tools, tests and
# captures keep the level they ask for (`-- --auto-quality` turns it on there to test it).

const TARGET_DESKTOP := 1000.0 / 60.0 # ms
const TARGET_MOBILE := 1000.0 / 30.0
# the lowest 3D render scale per level: below ~0.75 the frame turns visibly soft and
# smears in motion, so a slow device takes the 30 fps target instead of a blur
const SCALE_FLOOR := [0.78, 0.8, 0.85, 0.9]
# Those floors are for a 1920 x 1080 output. A bigger screen (3440 x 1440, 4K)
# keeps as many rendered pixels as 1080p would at its floor, so its floor is
# lower in proportion, down to ABS_FLOOR (FSR2's performance mode).
const REF_PIXELS := 1920.0 * 1080.0
const ABS_FLOOR := 0.5
const STEP_EVERY := 0.4 # s between render scale steps
const DOWN_HOLD := 3.0
const UP_HOLD := 6.0
const SETTLE := 4.0 # s ignored after a level change, a teleport or the start
const BAN := 60.0 # s a level that failed soon after being tried is skipped; doubles with each failure

var game
var realism
var enabled := true
var target_ms := TARGET_DESKTOP
var work_ms := 0.0 # smoothed
var _slow_t := 0.0
var _fast_t := 0.0
var _step_t := 0.0
var _settle := SETTLE + 2.0
var _tried_at := {} # level -> time it was entered by stepping up
var _banned := {} # level -> time until which it is skipped
var _fails := {} # level -> how many times stepping up to it had to be undone
var _cost := {} # level -> the graphics ms it cost when it failed, at the render scale it had
var _clock := 0.0
var _vp_rid: RID


static func scripted() -> bool:
	var a := str(OS.get_cmdline_args())
	return a.contains("--script") or a.contains("--write-movie") or DisplayServer.get_name() == "headless"


static func is_mobile_device() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web_android") or OS.has_feature("web_ios")


# Only show on-screen touch control buttons (virtual stick, radial skill discs) on mobile devices
static func is_touch_needed() -> bool:
	if "--touch-controls" in OS.get_cmdline_user_args() or "--touch-controls" in OS.get_cmdline_args():
		return true
	if "--no-touch-controls" in OS.get_cmdline_user_args() or "--no-touch-controls" in OS.get_cmdline_args():
		return false
	if scripted():
		return true
	return is_mobile_device()


# The level to start from on this device.
static func start_level() -> int:
	var cfg := ConfigFile.new()
	var saved := -1
	if cfg.load("user://settings.cfg") == OK:
		saved = int(cfg.get_value("graphics", "quality", -1))
	if scripted():
		return saved if saved >= 0 else 3
	var method := RenderingServer.get_current_rendering_method()
	var cap := 3
	var guess := 2
	if is_mobile_device() or method != "forward_plus":
		cap = 1
		guess = 0
	else:
		match RenderingServer.get_video_adapter_type():
			RenderingDevice.DEVICE_TYPE_DISCRETE_GPU:
				guess = 2
			RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
				guess = 1
				cap = 2
			_:
				guess = 0
				cap = 1
	# the device class's level, whatever was saved: a drop saved while something
	# else loaded the GPU (a second game window, a render running alongside) kept
	# the game blurred at level 0 for good, and a Siêu thực saved in a light moment
	# (a menu, the map, a test tool) opened the next game at 2 fps on a big
	# screen. The governor finds the right level within seconds either way.
	return clampi(guess, 0, cap)


func setup(g) -> Node:
	game = g
	realism = g.realism
	name = "AutoQuality"
	enabled = (not scripted() or "--auto-quality" in OS.get_cmdline_user_args()) and realism != null
	target_ms = TARGET_MOBILE if is_mobile_device() else TARGET_DESKTOP
	# a desktop always starts at 60 fps: the 30 fps fallback is found again within
	# seconds when the device really needs it (a saved one stuck after a busy session)
	var vp: Viewport = g.get_viewport()
	_vp_rid = vp.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	if enabled:
		# a big screen starts at a 1080p worth of rendered pixels, not at full size
		vp.scaling_3d_scale = clampf(minf(vp.scaling_3d_scale, sqrt(REF_PIXELS / _out_pixels())), scale_floor(int(realism.quality)), 1.0)
	return self


# The output's size in real pixels (the 3D view renders at the window's size).
func _out_pixels() -> float:
	var s := DisplayServer.window_get_size()
	return maxf(1.0, float(s.x) * float(s.y))


# The lowest render scale at `level` on this screen.
func scale_floor(level: int) -> float:
	return floor_for(level, _out_pixels())


static func floor_for(level: int, out_pixels: float) -> float:
	var f: float = SCALE_FLOOR[clampi(level, 0, SCALE_FLOOR.size() - 1)]
	return clampf(f * sqrt(REF_PIXELS / maxf(out_pixels, 1.0)), minf(ABS_FLOOR, f), f)


# A teleport, a load or a cutscene cut: the next few frames compile and stream.
func settle() -> void:
	_settle = SETTLE
	_slow_t = 0.0
	_fast_t = 0.0


# What the graphics cost this frame: the GPU time, or the render thread's CPU
# time (draw calls) when that is larger. Game logic (scripts, physics) is left
# out on purpose: lower graphics would not make it any faster.
func _measure(delta: float) -> float:
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)
	var w := maxf(gpu, RenderingServer.viewport_get_measured_render_time_cpu(_vp_rid))
	if gpu <= 0.0:
		w = delta * 1000.0 # no GPU timer (Compatibility): the frame time itself
	return minf(w, target_ms * 3.0) # one hitch must not swing the average


func _process(delta: float) -> void:
	if not enabled or realism == null or get_tree().paused:
		return
	var real := delta / maxf(Engine.time_scale, 0.001) # slow motion is not a slow device
	_clock += real
	var w := _measure(real)
	work_ms = w if work_ms <= 0.0 else lerpf(work_ms, w, minf(1.0, real * 3.0))
	var gc = game.get("ground_cover")
	if gc != null and not gc.done:
		_settle = SETTLE # still baking the ground at start: those frames say nothing about the device
		return
	if _settle > 0.0:
		_settle -= real
		return
	var vp: Viewport = game.get_viewport()
	var level: int = realism.quality
	var floor_s: float = scale_floor(level)
	var budget := target_ms * 0.92
	_step_t -= real
	if work_ms > budget:
		_fast_t = 0.0
		if _step_t <= 0.0 and vp.scaling_3d_scale > floor_s + 0.001:
			vp.scaling_3d_scale = maxf(floor_s, vp.scaling_3d_scale - 0.05)
			_step_t = STEP_EVERY
		if vp.scaling_3d_scale <= floor_s + 0.001:
			_slow_t += real
			if _slow_t >= DOWN_HOLD and level > 0:
				if _tried_at.has(level) and _clock - float(_tried_at[level]) < 60.0:
					# it was just tried and could not hold: skip it for longer each time
					_fails[level] = int(_fails.get(level, 0)) + 1
					_banned[level] = _clock + BAN * pow(2.0, float(_fails[level]) - 1.0)
					_cost[level] = work_ms
				_set_level(level - 1, 1.0)
			elif _slow_t >= DOWN_HOLD and target_ms < TARGET_MOBILE - 0.1:
				# even the lowest level can't hold 60 fps here: aim at a steady 30
				# and spend the rest on looks again
				target_ms = TARGET_MOBILE
				_slow_t = 0.0
				_save_target()
				print("AUTO QUALITY aiming at 30 fps (graphics %.1f ms a frame at the lowest level)" % work_ms)
	elif work_ms < budget * 0.78:
		_slow_t = 0.0
		if _step_t <= 0.0 and vp.scaling_3d_scale < 0.999:
			vp.scaling_3d_scale = minf(1.0, vp.scaling_3d_scale + 0.05)
			_step_t = STEP_EVERY
		elif vp.scaling_3d_scale >= 0.999:
			_fast_t += real
			var up := level + 1
			if _fast_t >= UP_HOLD and target_ms > TARGET_DESKTOP + 0.1 and not is_mobile_device() and work_ms < TARGET_DESKTOP * 0.6:
				target_ms = TARGET_DESKTOP # plenty of room again (a lighter place): back to 60 fps
				_save_target()
				_fast_t = 0.0
			elif _fast_t >= UP_HOLD and up <= 3 and _clock >= float(_banned.get(up, -1.0)) and up <= _cap() and work_ms < budget * 0.5 and float(_cost.get(up, 0.0)) < budget * 1.6:
				_tried_at[up] = _clock
				_set_level(up, scale_floor(up) + (1.0 - scale_floor(up)) * 0.5)
	else:
		_slow_t = maxf(0.0, _slow_t - real)
		_fast_t = 0.0


func _cap() -> int:
	return 1 if (is_mobile_device() or RenderingServer.get_current_rendering_method() != "forward_plus") else 3


func _set_level(level: int, scale: float) -> void:
	realism.apply_quality(level)
	game.get_viewport().scaling_3d_scale = clampf(scale, scale_floor(level), 1.0)
	_slow_t = 0.0
	_fast_t = 0.0
	_settle = SETTLE
	print("AUTO QUALITY level %d, render scale %.2f (work %.1f ms, budget %.1f ms)" % [level, game.get_viewport().scaling_3d_scale, work_ms, target_ms * 0.92])


func _save_target() -> void:
	var cfg := ConfigFile.new()
	cfg.load("user://settings.cfg")
	cfg.set_value("graphics", "target_fps", 30 if target_ms > TARGET_DESKTOP + 0.1 else 60)
	cfg.save("user://settings.cfg")

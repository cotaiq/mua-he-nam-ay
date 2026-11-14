extends Node
# Plan 5b V3: the finishing hit on a crook. Combat._apply calls play() when a
# crook's Li runs out (outcome "arrest"), then launch() if SoftLanding found a
# soft spot. No blood: a short camera shake, a moment of slow motion and the
# crook sailing into a pond or a haystack.
#
#   play(pos, strength := 1.0) -> bool
#       Camera shake: random h_offset / v_offset on game.camera, up to 0.12 m
#       x strength, fading over 0.35 s, then back to exactly 0. Slow motion:
#       Engine.time_scale = 0.4 for 0.45 REAL seconds, then 1.0. Returns false
#       (and changes nothing) while the tree is paused (that includes every open
#       panel). A second call inside the window extends it; it never nests.
#       It replaces Combat's hit-stop for that blow (Combat skips _hitstop when
#       play() returned true), so the two never fight over Engine.time_scale.
#       The clock is handed back by a timer that ignores time_scale, by _process,
#       and when this node is freed mid-way.
#   launch(enemy, target, time := FLIGHT_TIME, peak := FLIGHT_PEAK)
#       target is a SoftLanding.find() result (or {"pos", "kind": ""} to come down
#       in place: the leaf fan's lift passes 1.6 s and 6 m). The crook's LOGICAL position jumps
#       to the landing point at once (so Police / tie / dispatch find it there);
#       only its `visual` flies the parabola (0.9 s, 3 m peak), the dazed stars
#       are hidden until it lands. At landing: water -> splash + "TÕM!",
#       straw -> loose straw + golden chaff + "PHỊCH!". The body also dips a
#       little on touchdown and comes back up (settle_offset: into the water or
#       the pile, never further than half the depth, so never through the bed).
#       `on_land` (optional Callable) is called
#       once when the body touches down (plan 4b: an animal takes its own
#       outcome then); it is not called when the enemy is freed mid-flight.

const EnemyScript = preload("res://game/Enemy.gd")

const SLOW_SCALE := 0.4
const SLOW_REAL := 0.45
const SHAKE_TIME := 0.35
const SHAKE_AMP := 0.12
const FLIGHT_TIME := 0.9
const FLIGHT_PEAK := 3.0
const SETTLE_TIME := 0.8 # s the body takes to sink and come back up after touchdown
const WATER_DIP := 0.3 # m, the most it sinks into water
const STRAW_DIP := 0.3 # m, the most it sinks into a haystack

var game = null
var combat = null
var _slow_on := false
var _slow_end_ms := 0
var _shake_left := 0.0
var _shake_amp := 0.0
var _flights: Array = []  # {enemy, from, to, kind, t}
var _settles: Array = []  # {visual, base_y, dip, t}


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func setup(g, c = null) -> Node:
	game = g
	combat = c
	name = "Finisher"
	return self


func _is_paused() -> bool:
	var tree := get_tree() if is_inside_tree() else null
	return tree != null and tree.paused


static func arc_height(u: float, peak: float) -> float:
	return 4.0 * peak * u * (1.0 - u)


# How far below its resting place the body is `u` (0..1) of the way through the
# settle: down fast, up slowly, exactly 0 at both ends.
static func settle_offset(u: float, dip: float) -> float:
	var x := clampf(u, 0.0, 1.0)
	return dip * sin(pow(x, 0.55) * PI)


# The dip for a landing: water sinks the body by up to WATER_DIP but never more
# than 45% of its depth (the bed is under it); straw takes STRAW_DIP.
static func dip_for(kind: String, depth := 0.0) -> float:
	match kind:
		"ao":
			return clampf(depth * 0.45, 0.0, WATER_DIP)
		"rom":
			return STRAW_DIP
	return 0.0


# --------------------------------------------------------- shake + slow motion

func play(_pos: Vector3, strength := 1.0) -> bool:
	if _is_paused():
		return false
	_shake_amp = maxf(_shake_amp if _shake_left > 0.0 else 0.0, SHAKE_AMP * strength)
	_shake_left = SHAKE_TIME
	var end_ms := Time.get_ticks_msec() + int(SLOW_REAL * 1000.0)
	_slow_end_ms = maxi(_slow_end_ms if _slow_on else 0, end_ms)
	Engine.time_scale = SLOW_SCALE  # also takes over from a hit-stop that just fired
	if not _slow_on:
		_slow_on = true
		_arm_timer(SLOW_REAL)
	return true


# A timer on real time: it fires after `secs` whatever Engine.time_scale is, and
# even while the tree is paused.
func _arm_timer(secs: float) -> void:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		(loop as SceneTree).create_timer(secs, true, false, true).timeout.connect(_on_slow_timer)


func _on_slow_timer() -> void:
	if not _slow_on:
		return
	var left := _slow_end_ms - Time.get_ticks_msec()
	if left > 5:  # extended by a later call
		_arm_timer(float(left) / 1000.0)
	else:
		_end_slow()


func _end_slow() -> void:
	if _slow_on:
		_slow_on = false
		Engine.time_scale = 1.0


func _tick_shake(real_dt: float) -> void:
	if _shake_left <= 0.0:
		return
	var cam = game.get("camera") if is_instance_valid(game) else null
	_shake_left = maxf(0.0, _shake_left - real_dt)
	if not is_instance_valid(cam) or not (cam is Camera3D):
		return
	if _shake_left <= 0.0:
		cam.h_offset = 0.0
		cam.v_offset = 0.0
		_shake_amp = 0.0
		return
	var k := _shake_left / SHAKE_TIME
	cam.h_offset = randf_range(-1.0, 1.0) * _shake_amp * k
	cam.v_offset = randf_range(-1.0, 1.0) * _shake_amp * k


func _process(delta: float) -> void:
	if _is_paused():
		if _shake_left > 0.0:
			_shake_left = 0.0
			_zero_camera()
		return
	if _slow_on and Time.get_ticks_msec() >= _slow_end_ms:
		_end_slow()
	# delta is scaled by Engine.time_scale; the shake runs on real time
	_tick_shake(delta / maxf(Engine.time_scale, 0.05))
	_step_fly(delta)
	_step_settle(delta)


func _zero_camera() -> void:
	var cam = game.get("camera") if is_instance_valid(game) else null
	if is_instance_valid(cam) and cam is Camera3D:
		cam.h_offset = 0.0
		cam.v_offset = 0.0
	_shake_amp = 0.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if _slow_on:
			_slow_on = false
			Engine.time_scale = 1.0
		_zero_camera()


# --------------------------------------------------------- the flight

func launch(enemy, target: Dictionary, time := FLIGHT_TIME, peak := FLIGHT_PEAK, on_land := Callable()) -> void:
	if enemy == null or target.is_empty():
		return
	var from: Vector3 = enemy.global_position if enemy.is_inside_tree() else enemy.position
	var to: Vector3 = target.pos
	_place(enemy, to)
	if "velocity" in enemy:
		enemy.velocity.y = 0.0  # a "launch" tag left it hopping under the arc
	var visual = _visual_of(enemy)
	if visual is Node3D:
		_hide_stars(enemy)
		_flights.append({"enemy": enemy, "visual": visual, "base": (visual as Node3D).position, "lean": (visual as Node3D).rotation.x, "from": from, "to": to, "kind": str(target.get("kind", "")), "surface": float(target.get("surface", to.y)), "t": 0.0, "time": time, "peak": peak, "on_land": on_land})
		_step_fly(0.0)
	else:
		_land(enemy, to, str(target.get("kind", "")), float(target.get("surface", to.y)), on_land)


# The node that flies: an enemy's `visual`, or (a fauna animal, dogs and wolves)
# the "Realistic ..." model RealismAnimals hung on it.
func _visual_of(enemy) -> Node3D:
	var v = enemy.get("visual")
	if v is Node3D and is_instance_valid(v):
		return v
	if enemy is Node:
		for c in (enemy as Node).get_children():
			if c is Node3D and String(c.name).begins_with("Realistic"):
				return c
	return null


func _place(enemy, p: Vector3) -> void:
	if enemy.is_inside_tree():
		enemy.global_position = p
	else:
		enemy.position = p


func _hide_stars(enemy) -> void:
	if enemy.has_method("_show_stars"):
		enemy.call("_show_stars", false)


func _step_fly(delta: float) -> void:
	for f in _flights.duplicate():
		var enemy = f.enemy
		if not is_instance_valid(enemy):
			_flights.erase(f)
			continue
		f.t += delta
		var u := clampf(float(f.t) / float(f.time), 0.0, 1.0)
		var visual: Node3D = f.visual
		if visual == null or not is_instance_valid(visual):
			_flights.erase(f)
			continue
		if u >= 1.0:
			visual.position = f.base
			visual.rotation.x = f.lean
			_flights.erase(f)
			_land(enemy, f.to, f.kind, f.surface, f.get("on_land", Callable()))
			continue
		var from: Vector3 = f.from
		var to: Vector3 = f.to
		# where the body is in the world, relative to where it logically is
		var world_off := (from - to) * (1.0 - u) + Vector3(0.0, arc_height(u, float(f.peak)), 0.0)
		var basis: Basis = enemy.global_transform.basis if enemy.is_inside_tree() else enemy.transform.basis
		visual.position = (f.base as Vector3) + basis.inverse() * world_off
		visual.rotation.x = float(f.lean) + sin(u * PI) * 0.5  # leans back as it flies


func _land(enemy, p: Vector3, kind: String, surface := NAN, on_land := Callable()) -> void:
	# stars come back only if it is still waiting dazed (not tied meanwhile), and
	# the 8 s daze clock starts over: the flight must not eat the player's time
	if _still_dazed(enemy):
		if enemy.has_method("_show_stars"):
			enemy.call("_show_stars", true)
		if "state_time" in enemy:
			enemy.state_time = 0.0
	var fx = game.get("fx") if is_instance_valid(game) else null
	var at := p + Vector3(0.0, 0.2, 0.0)
	match kind:
		"":  # came down where it stood (the leaf fan's lift): a puff of dust
			if fx != null:
				fx.dust(p, 1.2)
		"ao":
			var top := Vector3(p.x, surface if not is_nan(surface) else p.y, p.z)  # the water surface, not the bed
			if fx != null:
				fx.splash(top, 1.6)
			_say(top + Vector3(0.0, 1.9, 0.0), "TÕM!", Color(0.7, 0.9, 1.0))
			_start_settle(enemy, dip_for("ao", top.y - p.y))
		"rom":
			if fx != null:
				if fx.has_method("straw"):
					fx.straw(p, 1.4)
				else:
					fx.dust(p, 1.4)
				fx.burst(at, Color(1.0, 0.85, 0.35), 0.8)
			_say(at + Vector3(0.0, 1.7, 0.0), "PHỊCH!", Color(1.0, 0.85, 0.35))
			_start_settle(enemy, dip_for("rom"))
	if on_land.is_valid():
		on_land.call()


func _start_settle(enemy, dip: float) -> void:
	var visual = _visual_of(enemy)
	if dip <= 0.001 or not (visual is Node3D):
		return
	for st in _settles:
		if st.visual == visual:
			return
	_settles.append({"visual": visual, "base_y": (visual as Node3D).position.y, "dip": dip, "t": 0.0})


func _step_settle(delta: float) -> void:
	for st in _settles.duplicate():
		var v = st.visual
		if not is_instance_valid(v):
			_settles.erase(st)
			continue
		st.t += delta
		var u := float(st.t) / SETTLE_TIME
		var y := float(st.base_y) - (settle_offset(u, float(st.dip)) if u < 1.0 else 0.0)
		(v as Node3D).position.y = y  # only height: Enemy animates z for its lunges
		if u >= 1.0:
			_settles.erase(st)


func _still_dazed(enemy) -> bool:
	var st = enemy.get("state")
	return st != null and int(st) == int(EnemyScript.State.STUNNED)


func _say(pos: Vector3, text: String, color: Color) -> void:
	if combat != null and combat.has_method("_float_text"):
		combat._float_text(pos, text, color, 62)

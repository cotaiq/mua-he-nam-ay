extends Node3D
# game/story/Friends.gd (plan 6, S5): the three friends, Cu Tí (chubby, scared of ghosts,
# funny), Cái Hoa (bookish, hints at puzzles) and Thằng Tèo (daring show-off): ten-year-old
# children who live their day in the village and follow the player during story steps.
#
# Their day (cast.json "schedule", read with place_at): at school on a school morning, at
# the village head at noon, on the football ground in the afternoon, at the village head at
# dusk, indoors at night. They wander near their spot for the place (cast.json "spots"). I
# keep it simple on purpose and do not go through NpcLife: three children, no pathfinding,
# a spot chosen in open ground.
#
# follow(true) (driven by the current story step's `party: true`, see sync_party): the three
# come after the player, 2-4 m away, each in its own place behind (never on top of each other).
# When one falls more than 25 m behind he is put beside the player, but only out of the
# camera's sight (else he runs); more than 60 m and he is put there anyway.
#
# Talking (E, priority 5): the current story step's `hint` (a text for Hoa, or an object
# {friend id: text}); else a line from cast.json (lines_party while following, lines_idle
# otherwise), never the same line twice in a row. It tells the quest tracker
# `talk <id>`. All words are data; no line is written here.
#
# Where they may not go: followers never wade into water (valley_dressing.is_water,
# world_ocean.is_sea): a slot that is wet or across water is replaced by a point on the
# player's own recent path (breadcrumbs), and a follower who cannot reach even that is put
# beside the player unseen (or waits). They also never follow into the Nhà em lot: while the
# player is inside it they wait outside the gate. Fences and walls are not tested (the
# breadcrumb path is what the player walked).
#
# The visit (R2-G5, US-15): from camp level 2 (VISIT_LEVEL) exactly one of
# the three — visitor_of(core day), deterministic — spends the afternoon at
# the player's camp, standing outside its blocks (VISIT_OFF), talking with
# his own lines_visit words and greeting like a villager (+Affinity, once a
# day, greet()'s cap). The visit is marked once per friend per day in the
# daily counter visit_<id> (DailyRules.try_consume, the non-service door);
# at 19:00 he walks home. He never stands on the player (E19), plays no
# sound and never moves him.
#
# Bodies are RealismCharacters children (child = true), Cu Tí with `build: "chubby"`.
# tick() is one simulation step (tests call it); the bodies are only built when the game
# has a scene and a realism (a headless test has neither and still runs the simulation).

const Cast = preload("res://game/story/Cast.gd")
const Dialogue = preload("res://game/story/Dialogue.gd")
const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const TreeHouse = preload("res://game/life/base/TreeHouse.gd")

const IDS := ["ti", "hoa", "teo"]
const MODELS := {"ti": "00014_Person_025", "hoa": "00015_Person_026", "teo": "00019_Person_030"}
const SEEDS := {"ti": 41, "hoa": 42, "teo": 43}
const BUILD_DELAY := 3 # physics frames before the bodies are built (the village must exist)
const TALK_RANGE := 2.6
const NEAR := 2.2 # m: closer than this to the player and a follower steps back
const FAR := 3.5 # m: further than this and he comes after the player
const SETTLE := 3.0 # m: a chase ends this close
const CATCH_UP := 25.0
const HARD_SNAP := 60.0
const SEPARATION := 1.3
const WALK := 1.2
const JOG := 3.0
const SPRINT := 8.5
const SNAP_FAR := 60.0 # a change of place happens without a walk when nobody is near
const WANDER := {"village": 2.5, "school": 3.0, "field": 3.5, "house": 0.0}
const SLOT_ANGLE := {"ti": -0.75, "hoa": 0.0, "teo": 0.75}
const SLOT_RADIUS := {"ti": 2.9, "hoa": 2.7, "teo": 3.1}

# R2-G5 — the visit (US-15): from camp level 2 one of the three comes over
# for the afternoon (AC-15.1), once per friend per day, marked in the daily
# counter visit_<id> (lịch ghé). The visitor stands on the ground by the
# tree, clear of every level's blocks (E1), goes home at night (AC-15.4),
# greets like a villager with greet()'s own once-a-day cap (AC-15.2/15.3)
# and is never placed on the sleeping player (E19). The visit plays no
# sound and never touches the player (a mid-visit upgrade cannot fling him).
const VISIT_LEVEL := 2 # the workshop level: cấp >= 2 (AC-15.1)
const VISIT_FROM := 840.0 # 14:00, the after-school rows — chiều
const VISIT_TO := 1140.0 # 19:00, night falls — he walks home, tối ends
const VISIT_WANDER := 1.6 # m he strolls around the camp's clearing
const VISIT_CLEAR := 1.5 # m never placed closer to the player (E19)
const VISIT_PATH := 1.2 # m a walk to a stand point never passes closer than this
const VISIT_OFF := Vector2(3.4, 2.2) # from the camp's tree: outside the blocks

var game = null
var kids: Array = [] # [{id, node, rig, pos, yaw, speed, target, wait, place, indoors, chase, talk, last_line, rng}]
var following := false
var step_override: Dictionary = {} # tests: a story step to use instead of the running story's
var dialogue = null
var wet_check: Callable = Callable() # tests: func(x, z) -> bool replacing the water lookups
var seen_check: Callable = Callable() # tests: func(world point) -> bool replacing the camera frustum test

var _wait := BUILD_DELAY
var _built := false
var _player_prev := Vector3.INF
var _player_speed := 0.0
var _back := Vector2(0.0, 1.0) # unit vector from the player towards where the followers stay
var _sync_t := 0.0
var _anim_t := 0.0
var _trail: Array[Vector2] = [] # the player's recent path, newest last


func setup(g) -> Node3D:
	game = g
	name = "Friends"
	for id in IDS:
		var k := {"id": id, "node": null, "rig": {}, "pos": Vector3.ZERO, "yaw": 0.0, "speed": 0.0,
			"target": Vector3.ZERO, "wait": 0.0, "place": "", "indoors": false, "chase": false,
			"talk": false, "last_line": -1, "rng": RandomNumberGenerator.new()}
		(k.rng as RandomNumberGenerator).seed = int(SEEDS[id]) * 7919
		kids.append(k)
		_go_to_place(k, place_now(), true)
	return self


# ------------------------------------------------------------ rules (pure)

# Sunday is the holiday; the epoch (2026-01-01, day 0) was a Thursday.
static func is_school_day(day: int) -> bool:
	return posmod(day + 3, 7) != 6


# Where the schedule puts the friends at `minute`: "school", "village", "field" or "house".
static func place_at(minute: float, school_day: bool) -> String:
	for row in Cast.schedule():
		if minute >= float(row.get("from", 0.0)) and minute < float(row.get("to", 0.0)):
			var at := str(row.get("at", "village"))
			if at == "school" and not school_day:
				return str(row.get("otherwise", "village"))
			return at
	return "village"


func place_now() -> String:
	return place_at(_minute(), is_school_day(_day()))


func _minute() -> float:
	var c = game.get("clock") if game != null else null
	return float(c.minute()) if c != null else 600.0


func _day() -> int:
	var c = game.get("clock") if game != null else null
	return int(c.day_index()) if c != null else 0


# ------------------------------------------------------------ queries

func kid(id: String) -> Dictionary:
	for k in kids:
		if k.id == id:
			return k
	return {}


func pos_of(id: String) -> Vector3:
	return kid(id).get("pos", Vector3.ZERO)


func is_indoors(id: String) -> bool:
	return bool(kid(id).get("indoors", false))


func _player_pos() -> Vector3:
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return Vector3.ZERO
	return pl.global_position if pl.is_inside_tree() else pl.position


func _ground(x: float, z: float) -> float:
	if game != null and game.has_method("_ground_height"):
		return game._ground_height(x, z)
	return 0.0


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)


func _at(p: Vector2) -> Vector3:
	return Vector3(p.x, _ground(p.x, p.y), p.y)


# ------------------------------------------------------------ the story step

func current_step() -> Dictionary:
	if not step_override.is_empty():
		return step_override
	return Cast.current_step(game)


# Follow (or stop following) as the current story step says.
func sync_party() -> void:
	var want := bool(current_step().get("party", false))
	if want != following:
		follow(want)


func follow(on: bool) -> void:
	if on == following:
		return
	following = on
	for k in kids:
		k.chase = false
		if on:
			k.indoors = false
			k.place = "party"
		else:
			k.place = "" # the day takes them back
	if on:
		var pp := _flat(_player_pos())
		var c := Vector2.ZERO
		for k in kids:
			c += _flat(k.pos)
		c /= float(maxi(kids.size(), 1))
		var away := c - pp
		_back = away.normalized() if away.length() > 0.5 else Vector2(0.0, 1.0)
		for k in kids:
			k.pos.y = _ground(k.pos.x, k.pos.z)
			_show(k)


# ------------------------------------------------------------ the visit (R2-G5)

# The friend whose turn it is on core day `day`: one of the three, picked
# deterministically, so exactly one of them visits each day (AC-15.1).
static func visitor_of(day: int) -> String:
	return IDS[posmod(day, IDS.size())]


# Where a visitor stands: on the ground by the camp's tree (TreeHouse.SPOT),
# away from the trunk and under no block of any level (E1, AC-15.4).
static func visit_spot() -> Vector2:
	return TreeHouse.SPOT + VISIT_OFF


# The state the visit reads: the scene's core, else the service's (the
# headless tests inject either).
func _visit_state():
	if game == null:
		return null
	var core = game.get("core")
	if core != null and core.get("data") is Dictionary:
		return core
	var svc = game.get("service")
	if svc != null and svc.get("state") != null and svc.state.get("data") is Dictionary:
		return svc.state
	return null


# The camp's saved level (0 = no camp yet), read defensively like TreeHouse.
func base_level() -> int:
	var st = _visit_state()
	if st == null or not st.has_method("get_at"):
		return 0
	return BaseRules.level_of(st.get_at(BaseRules.PATH, null))


# The core day the visit counter rolls on (the 6:00 boundary, like the
# service's own handlers).
func _visit_day() -> int:
	var c = game.get("clock") if game != null else null
	if c != null and c.has_method("core_day_index"):
		return int(c.core_day_index())
	return _day()


# The visit schedule (lịch ghé) = daily/counters/visit_<id>: consumed once
# per core day through DailyRules.try_consume, the non-service caller's
# door. The first tick of the window marks the visit and the marker keeps
# it alive through the whole afternoon.
func _visit_marked(id: String) -> bool:
	var st = _visit_state()
	if st == null:
		return false
	var daily: Dictionary = st.data.get("daily", {})
	var key := "visit_" + id
	if DailyRules.used(daily, key) > 0:
		return true
	return DailyRules.try_consume(daily, _visit_day(), key, 1)


# The window and the gate: the camp has the workshop (cấp >= 2, AC-15.1)
# and the clock is in the afternoon/evening (chiều/tối).
func _visit_open() -> bool:
	return base_level() >= VISIT_LEVEL and _minute() >= VISIT_FROM and _minute() < VISIT_TO


# True while friend `id` is the day's visitor at the camp.
func is_visiting(id: String) -> bool:
	var k := kid(id)
	return not k.is_empty() and str(k.place) == "visit"


# The place of the day with the visit on top: exactly one friend, and a
# party step still wins over it (the follower code owns him then).
func _day_place(k: Dictionary) -> String:
	if _visit_open() and str(k.id) == visitor_of(_visit_day()) and _visit_marked(str(k.id)):
		return "visit"
	return place_now()


# The smallest flat distance from point `p` to the segment a-b.
func _segment_dist(a: Vector2, b: Vector2, p: Vector2) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return (a + ab * t).distance_to(p)


# A stand point in the camp's clearing, never on top of the player (E19: he
# may be asleep at the camp when the friend shows up) and never reached by a
# straight walk straight through where he lies: a pushed-out point goes to
# the friend's own side of him, and a wander that would cross him is
# re-rolled (or the friend just stays put until the next pick).
func _visit_point(k: Dictionary, radius: float) -> Vector3:
	var rng: RandomNumberGenerator = k.rng
	var here := _flat(k.pos)
	var pp := _flat(_player_pos())
	for i in 8:
		var v := visit_spot() + Vector2(rng.randf_range(-radius, radius), rng.randf_range(-radius, radius))
		if v.distance_to(pp) < VISIT_CLEAR:
			var d := here - pp # the friend's own side: he stops short, he does not sweep round
			v = pp + (d.normalized() * VISIT_CLEAR if d.length() > 0.01 else Vector2(VISIT_CLEAR, 0.0))
		if here.distance_to(v) < 0.3 or _segment_dist(here, v, pp) >= VISIT_PATH:
			return _at(v)
	return k.pos


# ------------------------------------------------------------ the day

func _door(k: Dictionary) -> Vector3:
	return _at(Cast.spot(k.id, "house"))


func _wander_point(k: Dictionary, place: String) -> Vector3:
	if place == "visit":
		return _visit_point(k, VISIT_WANDER)
	var c := Cast.spot(k.id, place)
	var r: float = WANDER.get(place, 2.0)
	var rng: RandomNumberGenerator = k.rng
	return _at(c + Vector2(rng.randf_range(-r, r), rng.randf_range(-r, r)))


# Put a friend into a place of the day. `snap`: no walk (start of the game, nobody near).
func _go_to_place(k: Dictionary, place: String, snap: bool) -> void:
	k.place = place
	k.chase = false
	if place == "visit":
		k.indoors = false
		if snap:
			k.pos = _visit_point(k, 0.0) # arrives unseen like any change of the day
			_show(k)
		k.target = _visit_point(k, 0.0)
		k.wait = 0.0
		return
	if place == "house":
		if snap:
			k.pos = _door(k)
			k.indoors = true
			k.target = k.pos
		else:
			k.target = _door(k)
		return
	if k.indoors:
		k.indoors = false
		k.pos = _door(k) # he steps out of his door
		_show(k)
	if snap:
		k.pos = _wander_point(k, place)
	k.target = _wander_point(k, place)
	k.wait = k.rng.randf_range(0.0, 3.0)


func _show(k: Dictionary) -> void:
	var n = k.node
	if n != null and is_instance_valid(n):
		n.visible = true


func _step_day(k: Dictionary, delta: float) -> void:
	var place := _day_place(k)
	if k.place != place:
		var far: bool = _flat(k.pos).distance_to(_flat(_player_pos())) > SNAP_FAR and not _seen(k.pos)
		_go_to_place(k, place, far)
	if k.indoors:
		k.speed = 0.0
		return
	var here := _flat(k.pos)
	if k.place == "house":
		if here.distance_to(_flat(k.target)) < 0.5:
			k.indoors = true
			k.speed = 0.0
			return
		_walk_towards(k, k.target, _travel_speed(k, k.target), delta)
		return
	var goal := _flat(k.target)
	if k.wait > 0.0:
		k.wait -= delta
		k.speed = 0.0
		return
	if here.distance_to(goal) < 0.25:
		k.wait = k.rng.randf_range(2.0, 6.0)
		k.target = _wander_point(k, k.place)
		k.speed = 0.0
		return
	_walk_towards(k, k.target, _travel_speed(k, k.target), delta)


func _travel_speed(k: Dictionary, target: Vector3) -> float:
	var d := _flat(k.pos).distance_to(_flat(target))
	if d > 60.0:
		return SPRINT * 0.6
	return JOG if d > 12.0 else WALK


# ------------------------------------------------------------ following

func _wet(x: float, z: float) -> bool:
	if wet_check.is_valid():
		return bool(wet_check.call(x, z))
	var vd = game.get("valley_dressing") if game != null else null
	if vd != null and vd.has_method("is_water") and vd.is_water(x, z):
		return true
	var oc = game.get("world_ocean") if game != null else null
	return oc != null and oc.has_method("is_sea") and oc.is_sea(x, z)


# Does the straight line a -> b touch water (sampled every metre)?
func _crosses_wet(a: Vector2, b: Vector2) -> bool:
	var d := a.distance_to(b)
	var n := maxi(1, int(ceil(d)))
	for i in range(1, n + 1):
		var q := a.lerp(b, float(i) / float(n))
		if _wet(q.x, q.y):
			return true
	return false


func _record_trail(pp: Vector3) -> void:
	var p := _flat(pp)
	if not _trail.is_empty() and _trail[-1].distance_to(p) > 8.0:
		_trail.clear() # a jump (teleport, respawn): the old path leads nowhere
	if _trail.is_empty() or _trail[-1].distance_to(p) >= 0.6:
		_trail.append(p)
		if _trail.size() > 80:
			_trail.pop_front()


# The point `back` metres behind the player along the path the player walked.
func _trail_point(back: float) -> Vector2:
	var pp := _flat(_player_pos())
	if _trail.is_empty():
		return pp
	var left := back
	var prev := pp
	for i in range(_trail.size() - 1, -1, -1):
		var seg := prev.distance_to(_trail[i])
		if seg >= left:
			return prev.lerp(_trail[i], left / maxf(seg, 0.001))
		left -= seg
		prev = _trail[i]
	return _trail[0]


func _in_lot(p: Vector2) -> bool:
	return HouseBuilder.lot_rect().has_point(p)


# Outside the gate of Nhà em, one place for each follower (they wait while the player is inside).
func _lot_wait(k: Dictionary) -> Vector3:
	var gate := HouseBuilder.to_world(HouseBuilder.GATE + Vector3(0.0, 0.0, 4.0))
	var i := IDS.find(k.id)
	return _at(Vector2(gate.x, gate.z) + Vector2(-0.5, 1.6 * (float(i) - 1.0)))


# Where follower `k` should stand: its slot, or (slot wet / across water / player in the
# lot) a safe substitute. Vector3.INF = no reachable place (see _step_follow).
func _follow_target(k: Dictionary) -> Vector3:
	var pp := _flat(_player_pos())
	var here := _flat(k.pos)
	if _in_lot(pp):
		return _lot_wait(k)
	var slot := _slot(k)
	var sf := _flat(slot)
	if not _wet(sf.x, sf.y) and not _crosses_wet(here, sf) and not _in_lot(sf):
		return slot
	var back: float = float(SLOT_RADIUS.get(k.id, 3.0))
	var tp := _trail_point(back)
	if not _wet(tp.x, tp.y) and not _crosses_wet(here, tp):
		return _at(tp)
	# on the far side of water from the path point: walk the path itself from the crumb nearest to him
	var best := -1
	var best_d := 6.0
	for i in _trail.size():
		var d := here.distance_to(_trail[i])
		if d < best_d and not _crosses_wet(here, _trail[i]):
			best_d = d
			best = i
	if best >= 0:
		return _at(_trail[mini(best + 3, _trail.size() - 1)])
	return Vector3.INF


func _slot(k: Dictionary) -> Vector3:
	var pp := _player_pos()
	var a: float = SLOT_ANGLE.get(k.id, 0.0)
	var dir := _back.rotated(a)
	var p := _flat(pp) + dir * float(SLOT_RADIUS.get(k.id, 3.0))
	return _at(p)


func _seen(p: Vector3) -> bool:
	if seen_check.is_valid():
		return bool(seen_check.call(p))
	var cam = game.get("camera") if game != null else null
	if cam == null or not (cam is Camera3D) or not is_instance_valid(cam) or not cam.is_inside_tree():
		return false
	return cam.is_position_in_frustum(p + Vector3(0.0, 1.0, 0.0)) and cam.global_position.distance_to(p) < 90.0


func _step_follow(k: Dictionary, delta: float) -> void:
	k.indoors = false
	var pp := _flat(_player_pos())
	var here := _flat(k.pos)
	var d := here.distance_to(pp)
	var slot := _follow_target(k)
	if not slot.is_finite():
		# no dry way to the player from here: put him on the player's path unseen, else he waits
		var tp := _at(_trail_point(float(SLOT_RADIUS.get(k.id, 3.0))))
		if not _seen(k.pos) and not _seen(tp):
			k.pos = tp
			_show(k)
		k.speed = 0.0
		return
	if d > CATCH_UP:
		if d > HARD_SNAP or (not _seen(k.pos) and not _seen(slot)):
			k.pos = slot
			k.speed = 0.0
			k.chase = false
			_show(k)
			return
		_walk_towards(k, slot, SPRINT, delta)
		return
	if d > FAR:
		k.chase = true
	elif d < SETTLE and k.chase:
		k.chase = false
	if k.chase:
		var sp := clampf(_player_speed * 1.25 + 0.8, 2.0, SPRINT)
		_walk_towards(k, slot, sp, delta)
	elif d < NEAR:
		# too close: a step back, away from the player
		var away := (here - pp).normalized() if d > 0.05 else _back
		var back_to := here + away * 1.0
		if _wet(back_to.x, back_to.y):
			k.speed = 0.0
		else:
			_walk_towards(k, _at(back_to), 1.4, delta)
	else:
		k.speed = 0.0


# Move `k` towards `to` at `speed` m/s; sets its speed and yaw.
func _walk_towards(k: Dictionary, to: Vector3, speed: float, delta: float) -> void:
	var here := _flat(k.pos)
	var goal := _flat(to)
	var d := here.distance_to(goal)
	if d < 0.01:
		k.speed = 0.0
		return
	var step := minf(speed * delta, d)
	var dir := (goal - here) / d
	var np := here + dir * step
	k.pos = _at(np)
	k.speed = step / maxf(delta, 0.0001)
	k.yaw = lerp_angle(float(k.yaw), atan2(dir.x, dir.y), clampf(delta * 10.0, 0.0, 1.0))


# Nobody stands on top of anybody.
func _separate(delta: float) -> void:
	for i in kids.size():
		for j in range(i + 1, kids.size()):
			var a: Dictionary = kids[i]
			var b: Dictionary = kids[j]
			if a.indoors or b.indoors:
				continue
			var pa := _flat(a.pos)
			var pb := _flat(b.pos)
			var d := pa.distance_to(pb)
			if d >= SEPARATION:
				continue
			var dir := (pa - pb).normalized() if d > 0.01 else Vector2(1.0, 0.0)
			var push := minf((SEPARATION - d) * 0.5, 3.0 * delta + 0.02)
			a.pos = _at(pa + dir * push)
			b.pos = _at(pb - dir * push)


# ------------------------------------------------------------ the simulation step

func tick(delta: float) -> void:
	var pp := _player_pos()
	if _player_prev.is_finite() and delta > 0.0:
		var v := _flat(pp).distance_to(_flat(_player_prev)) / delta
		_player_speed = lerpf(_player_speed, v, clampf(delta * 8.0, 0.0, 1.0))
		if v > 0.5 and _flat(pp).distance_to(_flat(_player_prev)) < 8.0:
			# the followers stay behind the way the player goes
			var heading := (_flat(pp) - _flat(_player_prev)).normalized()
			_back = _back.lerp(-heading, clampf(delta * 3.0, 0.0, 1.0)).normalized()
	_player_prev = pp
	_record_trail(pp)
	for k in kids:
		if k.talk:
			k.speed = 0.0
			_face_player(k, delta)
		elif following:
			_step_follow(k, delta)
		else:
			_step_day(k, delta)
	_separate(delta)
	if not following:
		for k in kids:
			if not k.talk and k.speed < 0.05 and not k.indoors and _flat(k.pos).distance_to(_flat(pp)) < 4.0:
				_face_player(k, delta)
	if following:
		for k in kids:
			if not k.talk and k.speed < 0.05:
				_face_player(k, delta)
	_apply(delta)


func _face_player(k: Dictionary, delta: float) -> void:
	var pp := _player_pos()
	var d := _flat(pp) - _flat(k.pos)
	if d.length() > 0.2:
		k.yaw = lerp_angle(float(k.yaw), atan2(d.x, d.y), clampf(delta * 6.0, 0.0, 1.0))


# ------------------------------------------------------------ the bodies

func _apply(delta: float) -> void:
	if not _built:
		return
	var pp := _player_pos()
	_anim_t += delta
	for k in kids:
		var n: Node3D = k.node
		if n == null or not is_instance_valid(n):
			continue
		n.visible = not k.indoors
		n.global_position = k.pos - Vector3(0.0, 0.02, 0.0)
		n.rotation.y = k.yaw
		var rig: Dictionary = k.rig
		var ap: AnimationPlayer = rig.get("anim")
		if ap == null:
			continue
		var near: bool = _flat(k.pos).distance_to(_flat(pp)) < 110.0 and not k.indoors
		ap.active = near
		if not near:
			continue
		var clip := "Idle"
		var rate := 1.0
		var sp: float = k.speed
		if k.talk:
			clip = "Idle_Talking"
		elif sp > 5.5:
			clip = "Sprint"
			rate = clampf(sp / 6.5, 0.8, 1.4)
		elif sp > 2.2:
			clip = "Jog_Fwd"
			rate = clampf(sp / 3.0, 0.7, 1.5)
		elif sp > 0.3:
			clip = "Walk"
			rate = clampf(sp / 1.3, 0.6, 1.4)
		if not ap.has_animation(clip):
			clip = "Idle"
		if game.realism != null and game.realism.characters != null:
			game.realism.characters.play(rig, clip, rate)


func _physics_process(delta: float) -> void:
	if not _built:
		if game == null or game.get("scene_root") == null or game.get("realism") == null:
			return
		_wait -= 1
		if _wait > 0:
			return
		_built = true
		build_world()
	_sync_t -= delta
	if _sync_t <= 0.0:
		_sync_t = 0.5
		sync_party()
	tick(delta)


func build_world() -> void:
	var rl = game.get("realism")
	if rl == null or rl.characters == null:
		return
	for k in kids:
		var path := "res://assets/models/%s.glb" % str(MODELS[k.id])
		if not ResourceLoader.exists(path):
			continue
		var wrapper := (load(path) as PackedScene).instantiate() as Node3D
		if wrapper == null:
			continue
		wrapper.name = "Friend_%s" % str(k.id)
		add_child(wrapper)
		var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
		if legs.is_empty():
			wrapper.queue_free()
			continue
		var body := legs[0].get_parent() as Node3D
		var outfit := Cast.outfit(str(k.id))
		outfit["scarf"] = false # the red scarf is the pupils' uniform, not their play clothes
		# a girl is built with the boy cut, then set_child_gender swaps in her own hair
		# (Hair_Long or the entry's "hair_style") with the close-cropped cap under it
		var girl := bool(Cast.entry(str(k.id)).get("girl", false))
		if girl:
			outfit["hair_style"] = "Hair_SimpleParted"
		# their Meshy look (RealismCharacters._npc_kind): play clothes, Tèo the chubby one
		outfit["npc"] = "girl_home" if girl else ("boy_chubby" if str(outfit.get("build", "")) == "chubby" else "boy_home")
		var rig: Dictionary = rl.characters.build(body, true, int(SEEDS[k.id]), outfit)
		body.set_meta("retargeted", true)
		if rig.is_empty():
			wrapper.queue_free()
			continue
		Cast.hide_hat(rig)
		if girl:
			rl.characters.set_child_gender(rig, true, str(Cast.entry(str(k.id)).get("hair_style", "Hair_Long")))
		_add_accessories(rl.characters, rig, str(k.id))
		k.node = wrapper
		k.rig = rig
		wrapper.global_position = k.pos
		wrapper.visible = not k.indoors
	_built = true


# ------------------------------------------------------------ accessories

func _flat_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


# A holder on the Head bone in world-metre units: children of it are sized in metres.
func _head_holder(chars, rig: Dictionary, up: float) -> Node3D:
	var sk: Skeleton3D = rig.skeleton
	var s: float = rig.scale
	var h: Node3D = chars._holder(sk, "Head", Vector3(0.0, up / s, 0.0))
	h.transform.basis = h.transform.basis.scaled(Vector3.ONE / s)
	return h


func _add_accessories(chars, rig: Dictionary, id: String) -> void:
	var a = Cast.entry(id).get("accessories", {})
	if not (a is Dictionary):
		return
	if (a as Dictionary).has("cap"):
		_add_cap(chars, rig, Cast.accessory_color(id, "cap"))
	if (a as Dictionary).has("book"):
		_add_book(chars, rig, Cast.accessory_color(id, "book"))
	if (a as Dictionary).has("braids"):
		_add_braids(chars, rig, Cast.accessory_color(id, "braids"), Cast.accessory_color(id, "ribbon", Color("#d94a5a")))


# A baseball cap worn backwards: a dome and a short peak at the back of the head.
func _add_cap(chars, rig: Dictionary, colour: Color) -> void:
	var h := _head_holder(chars, rig, 0.0)
	var root := Node3D.new()
	root.name = "Cap"
	h.add_child(root)
	var mat := _flat_mat(colour)
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.112
	sm.height = 0.13
	sm.radial_segments = 20
	sm.rings = 6
	dome.mesh = sm
	dome.material_override = mat
	dome.position = Vector3(0.0, 0.205, -0.004)
	dome.scale = Vector3(1.0, 1.0, 1.06)
	root.add_child(dome)
	var peak := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.11, 0.008, 0.085)
	peak.mesh = bm
	peak.material_override = mat
	peak.position = Vector3(0.0, 0.178, -0.125)
	peak.rotation.x = 0.12
	root.add_child(peak)


# A school book held against the chest.
func _add_book(chars, rig: Dictionary, colour: Color) -> void:
	var sk: Skeleton3D = rig.skeleton
	var s: float = rig.scale
	var chest: Node3D = chars._holder(sk, "spine_03", Vector3.ZERO)
	chest.transform.basis = chest.transform.basis.scaled(Vector3.ONE / s)
	var book := MeshInstance3D.new()
	book.name = "Book"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.15, 0.2, 0.035)
	book.mesh = bm
	book.material_override = _flat_mat(colour)
	book.position = Vector3(-0.03, -0.1, 0.105)
	book.rotation = Vector3(-0.1, 0.0, 0.18)
	chest.add_child(book)
	var pages := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.14, 0.19, 0.03)
	pages.mesh = pm
	pages.material_override = _flat_mat(Color("#efe8d6"))
	pages.position = Vector3(0.006, 0.0, 0.0)
	book.add_child(pages)


# Two plaits hanging over the shoulders, tied with a ribbon.
func _add_braids(chars, rig: Dictionary, colour: Color, ribbon: Color) -> void:
	var h := _head_holder(chars, rig, 0.0)
	for side in [-1.0, 1.0]:
		var braid := Node3D.new()
		braid.name = "Braid"
		braid.position = Vector3(side * 0.095, 0.11, -0.06)
		braid.rotation.z = side * 0.12
		h.add_child(braid)
		for i in 5:
			var seg := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.02 - float(i) * 0.0015
			sm.height = sm.radius * 2.3
			seg.mesh = sm
			seg.material_override = _flat_mat(colour)
			seg.position = Vector3(0.0, -float(i) * 0.038, 0.0)
			braid.add_child(seg)
		var tie := MeshInstance3D.new()
		var tm := SphereMesh.new()
		tm.radius = 0.02
		tm.height = 0.03
		tie.mesh = tm
		tie.material_override = _flat_mat(ribbon)
		tie.position = Vector3(0.0, -0.2, 0.0)
		braid.add_child(tie)


# ------------------------------------------------------------ talking

func priority() -> int:
	return 5 # under the quest givers (10), over the plain interactables


func _busy() -> bool:
	if dialogue != null and is_instance_valid(dialogue) and dialogue.is_playing():
		return true
	if game == null:
		return true
	if game.get("movement_locked") == true:
		return true
	var runner = game.get("story_runner")
	return runner != null and runner.has_method("ui_busy") and runner.ui_busy()


# The nearest friend within reach of the player ("" if none, or he is indoors).
func nearest_id() -> String:
	var pp := _flat(_player_pos())
	var best := ""
	var best_d := TALK_RANGE
	for k in kids:
		if k.indoors:
			continue
		var d := _flat(k.pos).distance_to(pp)
		if d <= best_d:
			best_d = d
			best = str(k.id)
	return best


func prompt() -> String:
	if _busy():
		return ""
	var id := nearest_id()
	if id == "":
		return ""
	return "E · Nói chuyện với %s" % Cast.full_name(id)


func interact() -> bool:
	if _busy():
		return false
	var id := nearest_id()
	if id == "":
		return false
	talk.call(id) # a coroutine: E does not wait for the passage to end
	return true


# What friend `id` says now: the step's hint if it has one for him, else a line of the day.
func lines_for(id: String) -> Array:
	var hint = current_step().get("hint")
	var text = null
	if hint is Dictionary:
		text = (hint as Dictionary).get(id)
	elif (hint is String or hint is Array) and id == "hoa":
		text = hint
	if text is String and str(text).strip_edges() != "":
		return [str(text)]
	if text is Array and not (text as Array).is_empty():
		var out: Array = []
		for t in text:
			if str(t).strip_edges() != "":
				out.append(str(t))
		if not out.is_empty():
			return out
	var pool: Array = []
	if following:
		pool = Cast.lines(id, "lines_party")
	elif is_visiting(id):
		pool = Cast.lines(id, "lines_visit") # the visit's own words (AC-15.1)
	else:
		pool = Cast.lines(id, "lines_idle")
	if pool.is_empty():
		pool = Cast.lines(id, "lines_idle")
	var k := kid(id)
	if pool.is_empty() or k.is_empty():
		return []
	var n := pool.size()
	var pick := 0
	if n > 1:
		var rng: RandomNumberGenerator = k.rng
		pick = (int(k.last_line) + 1 + rng.randi() % (n - 1)) % n if int(k.last_line) >= 0 else rng.randi() % n
	k.last_line = pick
	return [str(pool[pick])]


func _ensure_dialogue() -> void:
	if dialogue == null or not is_instance_valid(dialogue):
		dialogue = Dialogue.new()
		add_child(dialogue)
		dialogue.setup(game)


# A coroutine: the friend turns to the player and says his words.
func talk(id: String) -> void:
	var k := kid(id)
	if k.is_empty():
		return
	var tr = game.get("quest_tracker") if game != null else null
	if tr != null:
		tr.notify({"type": "talk", "target": id})
	# R2-G5: the visitor at the camp greets like a villager — +Affinity, with
	# greet()'s own once-a-day cap (AC-15.2/15.3). The visit plays no sound
	# and never touches the player.
	if is_visiting(id):
		var aff = game.get("affinity") if game != null else null
		if aff != null and aff.has_method("greet"):
			var d: int = game._aff_day() if game.has_method("_aff_day") else _visit_day()
			aff.greet(id, d)
	var say: Array = []
	for t in lines_for(id):
		say.append({"who": id, "text": t})
	if say.is_empty():
		return
	_ensure_dialogue()
	k.talk = true
	await dialogue.play(say, Cast.dialogue_cast())
	k.talk = false

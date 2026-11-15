extends RefCounted
# game/life/animals/AnimalBrain.gd — what one animal does all day (village
# life, R4: real animal behaviour instead of sine curves). A small state
# machine — sleep / rest / graze / wander / greet / flee — driven by seeded
# rolls (NpcSchedule.rand over the animal's id, day 0: an animal's day does
# not need to differ), so the same dog replays the same wander after a load.
#
# Pure maths on Vector2: no scene, no physics, so the headless tests can run
# a whole hour of dog in a blink. The driver (AnimalLife.gd) feeds it the
# world each tick —
#   player  where the player stands (Vector2.INF: nobody near)
#   night   the clock's night flag (dogs go home to sleep)
#   home    the wander centre (the baked spot the animal was placed at;
#           SkillForces' blasts push it and it drifts back)
#   clear   Callable(from, to) -> false when a wall stands between (the
#           driver's knee-height ray; birds and fish pass one that says yes)
#   roads   nearby VillageNav nodes to amble along when the home is by a road
# — and applies brain.pos / brain.yaw / brain.speed to the node. RealismAnimals
# keeps choosing the idle / walk / gallop clip from how fast the node actually
# moves, so the brain never touches animation; the driver turns the brain's
# one-tick `events` (bark / moo / splash / wag) into sounds and cosmetics.
#
# Wander points are picked Poisson-disk style: a fresh point at least min_step
# from the last few, inside home_r of home, on a line the clear() ray can see
# — so an animal never beelines through a wall, and never trots back and
# forth over the same two spots.

const Schedule = preload("res://game/life/npc/NpcSchedule.gd")

# Per-kind parameters (R4d moves these to assets/village_life.json).
#   walk / run   travel speeds, m/s
#   home_r       how far from home it may wander
#   min_step     a fresh wander point is at least this far from the last ones
#   sleep        walks home and sleeps at night
#   graze_p      chance a finished wander ends in grazing (the Eating clip)
#   shy          the player this close sends it off (0: it never bolts)
#   greet_r      the dog runs over when the player comes this close
#   greet_len    how long the hello lasts, s
#   bark_p / greet_bark_p / moo_p / splash_p   chance per second of the sound
const KIND := {
	"dog": {"walk": 1.7, "run": 4.4, "home_r": 13.0, "min_step": 2.5, "sleep": true,
		"graze_p": 0.2, "greet_r": 6.0, "greet_len": 10.0, "bark_p": 0.02, "greet_bark_p": 0.15},
	"buffalo": {"walk": 0.55, "run": 2.6, "home_r": 5.0, "min_step": 1.2,
		"graze_p": 0.7, "shy": 2.2, "moo_p": 0.02},
	"bird": {"walk": 2.6, "run": 6.5, "home_r": 12.0, "min_step": 4.0, "shy": 7.0},
	"fish": {"walk": 0.5, "run": 1.9, "home_r": 1.35, "min_step": 0.5,
		"graze_p": 0.4, "shy": 3.0, "splash_p": 0.01},
	"deer": {"walk": 0.9, "run": 5.0, "home_r": 4.0, "min_step": 1.5,
		"graze_p": 0.75, "shy": 6.5},
	"hare": {"walk": 1.1, "run": 4.2, "home_r": 3.5, "min_step": 1.0,
		"graze_p": 0.5, "shy": 5.0},
	"squirrel": {"walk": 1.0, "run": 3.8, "home_r": 3.0, "min_step": 0.8,
		"graze_p": 0.55, "shy": 4.0},
	"weasel": {"walk": 1.0, "run": 3.8, "home_r": 3.2, "min_step": 0.8,
		"graze_p": 0.5, "shy": 4.5},
}

const STAY := {"graze": [14.0, 45.0], "rest": [8.0, 25.0]} # s, at a spot
const RECENT := 3 # wander points remembered, so it does not ping-pong
const ROAD_P := 0.25 # chance a wander point is a nearby road node
const GREET_RING := 1.15 # m, the dog circles the player at this distance


var id := ""
var kind := ""
var cfg := {}
var home := Vector2.ZERO # the driver sets this every tick
var pos := Vector2.ZERO
var yaw := 0.0
var speed := 0.0 # this tick's m/s (RealismAnimals picks the clip from it)
var state := "wander"
var events := {} # this tick's outputs: bark / moo / splash / wag

var _target := Vector2.INF
var _recent: Array[Vector2] = []
var _t := 0.0 # time in the current state (down in graze / rest, up in greet)
var _clock := 0.0 # seconds alive, for the once-a-second rolls
var _step := 0 # decision counter: every roll gets its own salt
var _detour := 0.0 # rad, the side-step angle while a wall is ahead
var _blocked := 0.0 # s held up by the same wall
var _flee_from := Vector2.INF
var _flee_t := 0.0
var _greet_cd := 0.0 # s until the dog says hello again
var _greet_angle := 0.0 # where it walks round the player
var _last_sec := {} # tag -> the second its roll was last made


func _init(p_id: String, p_kind: String, override := {}) -> void:
	id = p_id
	kind = p_kind
	cfg = KIND.get(p_kind, {}).duplicate()
	for k in override:
		cfg[k] = override[k]
	if cfg.is_empty():
		push_warning("AnimalBrain: unknown kind '%s' (%s)" % [p_kind, p_id])


# A scare (a blast, a stick swung near): run from `from` for `seconds`, then
# wander home again. Works at night too — a sleeping dog still bolts.
func scare(from: Vector2, seconds := 3.5) -> void:
	state = "flee"
	_flee_from = from
	_flee_t = seconds
	_target = Vector2.INF
	_detour = 0.0
	_blocked = 0.0


# Somebody else moved the animal (the "Chọc chó" lead let it go, a job's
# buffalo): the brain takes over from wherever the node now stands.
func resume_at(p: Vector2) -> void:
	pos = p
	if state != "flee":
		state = "wander"
	_target = Vector2.INF
	_detour = 0.0
	_blocked = 0.0
	speed = 0.0


# One tick of brain. `world` is described at the top of the file.
func advance(delta: float, world: Dictionary) -> void:
	events = {}
	if delta <= 0.0:
		return
	_clock += delta
	_greet_cd = maxf(0.0, _greet_cd - delta)
	var player: Vector2 = world.get("player", Vector2.INF)
	if world.has("home"):
		home = world["home"]
	var clear: Callable = world.get("clear", Callable())
	if not clear.is_valid():
		clear = func(_a: Vector2, _b: Vector2) -> bool: return true
	if state == "flee":
		_do_flee(delta, player)
		return
	if bool(cfg.get("sleep", false)) and bool(world.get("night", false)):
		if state != "sleep":
			_head_home(delta, clear)
			return
		speed = 0.0 # asleep at home
		return
	if state == "sleep":
		state = "wander" # morning
		_target = Vector2.INF
	# the shy kinds bolt when the player crowds them (the dog greets instead)
	var shy: float = float(cfg.get("shy", 0.0))
	if shy > 0.0 and player != Vector2.INF and state != "greet" and pos.distance_to(player) < shy:
		scare(player, 2.0 + _roll("shy") * 2.0)
		_do_flee(delta, player)
		return
	# the dog runs over to say hello
	if kind == "dog" and player != Vector2.INF and state != "greet" and _greet_cd <= 0.0 \
			and pos.distance_to(player) < float(cfg.get("greet_r", 0.0)):
		state = "greet"
		_t = 0.0
		_target = Vector2.INF
		_greet_angle = (pos - player).angle()
		events["bark"] = true # announces itself
	match state:
		"wander":
			_do_wander(delta, clear, world)
		"greet":
			_do_greet(delta, player, clear)
		"graze", "rest":
			_do_stay(delta, player)
		"sleep":
			speed = 0.0
		_:
			state = "wander"


# --- the states -----------------------------------------------------------------------

func _do_wander(delta: float, clear: Callable, world: Dictionary) -> void:
	if _roll_second("bark", float(cfg.get("bark_p", 0.0))):
		events["bark"] = true
	if _target == Vector2.INF:
		_pick_target(world, clear)
		if _target == Vector2.INF:
			speed = 0.0 # nowhere clear to go this tick: stand and look
			return
	if _walk_to(_target, float(cfg.get("walk", 1.0)), delta, clear):
		_arrive()


# Walk to `to` at `speed`, stepping round walls; true on arrival. A blocked
# way gets one seeded side-step; held up on the same wall for 2.5 s the animal
# gives the point up and thinks again.
func _walk_to(to: Vector2, walk: float, delta: float, clear: Callable) -> bool:
	var rel := to - pos
	var d := rel.length()
	if d < 0.12:
		return true
	var dir := rel / d
	var probe := minf(d, maxf(0.8, walk * delta * 1.6))
	if not clear.call(pos, pos + dir * probe):
		if _detour == 0.0:
			_detour = 0.9 if _roll("side") < 0.5 else -0.9
			_blocked = 0.0
		_blocked += delta
		if _blocked > 2.5:
			_target = Vector2.INF
			_detour = 0.0
			_blocked = 0.0
			speed = 0.0
			return false
		dir = (rel / d).rotated(_detour)
	else:
		_detour = 0.0
		_blocked = 0.0
	speed = walk
	pos += dir * minf(walk * delta, d)
	yaw = lerp_angle(yaw, atan2(dir.x, dir.y), minf(1.0, delta * 8.0))
	return pos.distance_to(to) < 0.12


func _arrive() -> void:
	_t = 0.0
	_target = Vector2.INF
	var r := _roll("after")
	var graze_p := float(cfg.get("graze_p", 0.0))
	if r < graze_p:
		state = "graze"
		_t = _stay("graze")
	elif r < graze_p + 0.15:
		state = "rest"
		_t = _stay("rest")
	# else straight on: wander picks the next point next tick


func _do_stay(delta: float, player: Vector2) -> void:
	speed = 0.0
	_t -= delta
	if kind == "buffalo" and _roll_second("moo", float(cfg.get("moo_p", 0.0))):
		events["moo"] = true
	if kind == "fish" and _roll_second("splash", float(cfg.get("splash_p", 0.0))):
		events["splash"] = true
	if _t <= 0.0:
		state = "wander"
	# idle heads turn: a deer grazing looks where the player walks past
	if player != Vector2.INF and pos.distance_to(player) < 8.0 and _clock > 1.0:
		yaw = lerp_angle(yaw, atan2(player.x - pos.x, player.y - pos.y), minf(1.0, delta * 2.0))


func _do_greet(delta: float, player: Vector2, clear: Callable) -> void:
	_t += delta
	var to_p := player - pos
	var d := to_p.length()
	if d > float(cfg.get("greet_r", 0.0)) * 1.7 or _t > float(cfg.get("greet_len", 10.0)):
		state = "wander" # on with the day
		_target = Vector2.INF
		_greet_cd = 18.0 + _roll("gcd") * 42.0
		return
	events["wag"] = true
	if _roll_second("gbark", float(cfg.get("greet_bark_p", 0.0))):
		events["bark"] = true
	if d > 1.35:
		_walk_to(player - to_p.normalized() * 1.2, float(cfg.get("run", 4.0)), delta, clear)
	else:
		_greet_angle += delta * 1.0 # circle them slowly, nose to the ground
		var want := player + Vector2(cos(_greet_angle), sin(_greet_angle)) * GREET_RING
		var to := want - pos
		if to.length() > 0.05:
			pos += to.limit_length(float(cfg.get("walk", 1.5)) * delta)
		speed = float(cfg.get("walk", 1.5))
		yaw = atan2(player.x - pos.x, player.y - pos.y)


func _do_flee(delta: float, _player: Vector2) -> void:
	_flee_t -= delta
	var away := pos - _flee_from
	var dir := away.normalized() if away.length() > 0.01 else Vector2.from_angle(_roll("fdir") * TAU)
	# the leash: never further than twice home_r from home, even in a panic
	if pos.distance_to(home) > float(cfg.get("home_r", 5.0)) * 2.2:
		dir = (dir * 0.5 + (home - pos).normalized()).normalized()
	speed = float(cfg.get("run", 4.0))
	pos += dir * speed * delta
	yaw = lerp_angle(yaw, atan2(dir.x, dir.y), minf(1.0, delta * 10.0))
	if _flee_t <= 0.0:
		state = "wander"
		_target = Vector2.INF


func _head_home(delta: float, clear: Callable) -> void:
	if _walk_to(home, float(cfg.get("walk", 1.0)), delta, clear):
		state = "sleep" # curled up at the door for the night
		speed = 0.0


# --- picking where to go ---------------------------------------------------------------

# A fresh wander point: a quarter of the time a nearby road node (the dog
# follows the village lanes), else a Poisson-disk point round home that the
# clear() ray can see from here.
func _pick_target(world: Dictionary, clear: Callable) -> void:
	_step += 1
	var roads: Array = world.get("roads", [])
	var home_r := float(cfg.get("home_r", 5.0))
	if not roads.is_empty() and _rand("road") < ROAD_P:
		var p: Vector2 = roads[int(_rand("roadp") * roads.size())]
		if _reachable(p, home_r, clear):
			_remember(p)
			_target = p
			return
	for k in 6:
		var p := home + _disc(_rand("wx%d" % k), _rand("wz%d" % k), home_r)
		if _reachable(p, home_r, clear):
			_remember(p)
			_target = p
			return
	# hemmed in on every side this tick: stand still, try again next tick


func _reachable(p: Vector2, home_r: float, clear: Callable) -> bool:
	if p.distance_to(home) > home_r * 1.05:
		return false
	if pos.distance_to(p) < float(cfg.get("min_step", 1.0)):
		return false
	for q in _recent:
		if p.distance_to(q) < float(cfg.get("min_step", 1.0)) * 0.8:
			return false
	return bool(clear.call(pos, p))


func _remember(p: Vector2) -> void:
	_recent.push_front(p)
	while _recent.size() > RECENT:
		_recent.pop_back()


# --- the seeded rolls -------------------------------------------------------------------

func _rand(salt: String) -> float:
	return Schedule.rand(id, 0, "%s%d_%s" % [salt, _step, kind])


func _roll(salt: String) -> float:
	_step += 1
	return Schedule.rand(id, 0, "%s%d" % [salt, _step])


# Once per integer second at most, whatever the tick rate is: the same bark
# times replay after a load.
func _roll_second(tag: String, p: float) -> bool:
	if p <= 0.0:
		return false
	var s := int(_clock)
	if int(_last_sec.get(tag, -1)) == s:
		return false
	_last_sec[tag] = s
	return Schedule.rand(id, 0, "%s%d_%s" % [tag, s, kind]) < p


func _stay(which: String) -> float:
	var r: Array = STAY[which]
	return float(r[0]) + _roll(which) * (float(r[1]) - float(r[0]))


# A point in a disc of radius r from two seeded numbers (angle, sqrt-scaled).
static func _disc(a: float, rad: float, r: float) -> Vector2:
	return Vector2(cos(a * TAU), sin(a * TAU)) * sqrt(rad) * r

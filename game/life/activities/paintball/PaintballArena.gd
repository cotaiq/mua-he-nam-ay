extends Node3D
# game/life/activities/paintball/PaintballArena.gd — Sân súng sơn "Chiến khu
# dinh thự": the paintball field round the abandoned manor (spec: Phần 2,
# redesign 2026-10-18). The blue team holds the manor (its base in the north-
# east room; ManorBreach opened a breach and the windows), the red team (the
# player, Cu Tí, Cái Hoa, Thằng Tèo) the earth fort with the bamboo tower at
# the east end, the mound with the ring and the flag in the middle, three
# lanes between (PaintballField builds it all from paintball_arena.json).
#
# A match: the referee at the gate lends the marker (paintball_gear); the
# manor's doors on the two lower storeys open and its upper stair is closed
# off, the bots' navmesh is baked (PaintballNav); a 3 s countdown, then
# PaintballRules runs the clock and the mode, PaintballBot runs the children
# (CharacterBody3D on the navmesh, real sight lines, a shared picture of where
# the other side was last seen, roles: anchor in the tower / the windows, mid,
# a flanker for each side lane), PaintballShots the paint. One break = out
# (hands up to the bench); Giữ đồi brings you back in at your base after 5 s.
# At the end the result goes through paintball_result and the marker goes
# back. Matches are by day only (the manor's night belongs to its ghosts).
# Numbers: assets/data/paintball.json; frame: places.json san_sung_son.

const PaintballRules = preload("res://game/core/PaintballRules.gd")
const PaintballBot = preload("res://game/life/activities/paintball/PaintballBot.gd")
const PaintballShots = preload("res://game/life/activities/paintball/PaintballShots.gd")
const PaintballMeshes = preload("res://game/life/activities/paintball/PaintballMeshes.gd")
const PaintballField = preload("res://game/life/activities/paintball/PaintballField.gd")
const PaintballNav = preload("res://game/life/activities/paintball/PaintballNav.gd")
const ArrowRules = preload("res://game/life/activities/ArrowRules.gd")
const AreaClear = preload("res://game/world/AreaClear.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const GameClock = preload("res://game/life/GameClock.gd")
const Places = preload("res://game/Places.gd")
const PlayerBones = preload("res://game/PlayerBones.gd")
const UiKit = preload("res://game/life/UiKit.gd")

# [id, name, npc kind, body model, role]
const RED := [["ti", "Cu Tí", "boy_home", "00014_Person_025", "flank_n"], ["hoa", "Cái Hoa", "girl_home", "00015_Person_026", "flank_s"], ["teo", "Thằng Tèo", "boy_chubby", "00019_Person_030", "anchor"]]
const RED_STANDIN := ["ban", "Bạn", "boy_school", "00012_Person_023", "mid"] # the player's place in bot-only matches
# the blue team is one more: they hold the manor and know it (the player's
# team has the player)
const BLUE := [["xanh1", "Bin", "boy_home", "00012_Person_023", "anchor"], ["xanh2", "Na", "girl_school", "00016_Person_027", "mid"], ["xanh3", "Cò", "boy_chubby", "00015_Person_026", "flank_n"], ["xanh4", "Mít", "girl_home", "00019_Person_030", "flank_s"], ["xanh5", "Tũn", "boy_home", "00013_Person_024", "mid"]]
const ROLE_LANES := {"anchor": ["base", "m", "hill"], "mid": ["m", "hill"], "flank_n": ["n"], "flank_s": ["s"]}
const COUNTDOWN := 3.0
const END_HOLD := 4.0
const REFEREE_REACH := 2.6
const LEAVE_GRACE := 3.0
const FLAG_PULL := 1.2 # s standing at the flag to pull it out of its stand
const PROMPT := "E · Chú trọng tài: chơi súng sơn"
const SIGHT_MASK := 1
const BLOCK_MASK := 1 | PaintballBot.RAMP_LAYER
const INTEL_AGE := 8.0
const LAST_START_MIN := GameClock.NIGHT_START - 6.0 # a match started later would run into the night

var game
var service_override = null # tests
var include_player := true # tests run bot-only matches
var layout: Dictionary = {}
var origin := Vector3.ZERO
var lorigin := Vector2.ZERO # the layout's own origin (its world x, z)
var fwd := Vector2(-1.0, 0.0) # toward the blue base
var right := Vector2(0.0, -1.0)
var field: PaintballField
var nav: PaintballNav
var spots: Array = [] # resolved for the match: {id, p, hold, kind, team, lanes, face}
var extra_colliders: Array = [] # props YardProps made for the field
var shots: PaintballShots
var bots: Array = []
var match_ := {}
var mode := ""
var diff_id := "vua"
var phase := "" # "", "count", "play", "end"
var player_out := false
var player_hits := 0
var flag_node: Node3D
var hill_ring: MeshInstance3D
var referee: Node3D
var hud_label: Label
var clock := 0.0 # arena time in play, s
var _intel := [{}, {}] # team -> cid -> {pos, t}
var _t := 0.0
var _phase_t := 0.0
var _out_t := 0.0
var _leave_t := 0.0
var _flag_touch := {} # id -> s spent at the free flag
var _player_gear: Array = []
var _spectators: Array = []
var _barricade: Node3D
var _doors_before: Array = [] # [door, open, amount, sign]
var _baked := false
var _player_mask_added := false
var rng := RandomNumberGenerator.new()


# The field plus a margin, free of world flora: [centre, forward, half
# (along, across)] for WorldFlora.keep_clear / AreaClear. The west edge stays
# at the manor's face: the story yard beyond keeps its trees.
static func clear_zone() -> Array:
	var t := DataStore.table("paintball_arena")
	var bd: Array = t.get("bounds", [52.0, -105.0, 112.0, -68.0])
	var lo: Array = t.get("origin", [89.0, -87.0])
	var shift := Places.xz("san_sung_son") - Vector2(float(lo[0]), float(lo[1]))
	var x0 := float(bd[0]) + 0.5 + shift.x
	var x1 := float(bd[2]) + 4.0 + shift.x
	var z0 := float(bd[1]) - 3.0 + shift.y
	var z1 := float(bd[3]) + 3.0 + shift.y
	return [Vector2((x0 + x1) * 0.5, (z0 + z1) * 0.5), Vector2(1.0, 0.0), Vector2((x1 - x0) * 0.5, (z1 - z0) * 0.5)]


# Ground the field keeps for itself (YardProps and the enemy zones leave it).
static func reserved(x: float, z: float) -> bool:
	return AreaClear.inside(clear_zone(), x, z)


func _clear_plants() -> void:
	if game == null or not is_inside_tree():
		return
	var n := AreaClear.clear(game.get("scene_root") if game.get("scene_root") != null else get_parent(), clear_zone(), [self])
	if n > 0:
		print("PAINTBALL FIELD cleared %d plants" % n)


func setup(g) -> void:
	game = g
	name = "PaintballArena"
	rng.randomize()
	var c := Places.xz("san_sung_son")
	var a := Places.xz("san_sung_son_huong")
	setup_at(Vector3(c.x, 0.0, c.y), Vector3(a.x, 0.0, a.y), true)
	if game.has_method("register_interactable"):
		game.register_interactable(self)
	for wait in [0.5, 6.0]:
		get_tree().create_timer(wait).timeout.connect(_clear_plants)
	print("PAINTBALL FIELD 'Chiến khu dinh thự' at (%.1f, %.1f), %d spots" % [c.x, c.y, (layout.get("spots", []) as Array).size()])


# defer: build the field after the scene's setup (YardProps must exist for the
# haystacks and jars).
func setup_at(c: Vector3, toward_blue: Vector3, defer := false) -> void:
	layout = DataStore.table("paintball_arena")
	var lo: Array = layout.get("origin", [89.0, -87.0])
	lorigin = Vector2(float(lo[0]), float(lo[1]))
	var d := Vector2(toward_blue.x - c.x, toward_blue.z - c.z)
	fwd = d.normalized() if d.length() > 0.01 else Vector2(-1.0, 0.0)
	right = Vector2(-fwd.y, fwd.x)
	origin = Vector3(c.x, ground(c.x, c.z), c.z)
	shots = PaintballShots.new()
	add_child(shots)
	shots.game = game
	shots.ball_hit.connect(_on_ball_hit)
	nav = PaintballNav.new()
	if defer:
		_build.call_deferred()
	else:
		_build()


# the field's own navigation map goes with it
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and nav != null:
		nav.free_rids()


# --- frame ------------------------------------------------------------------

func ground(x: float, z: float) -> float:
	return float(game._ground_height(x, z)) if game != null and game.has_method("_ground_height") else 0.0


# A layout point (its world x, z) where the field stands now; h over the ground.
func wpos(x: float, z: float, h := 0.0) -> Vector3:
	var wx := origin.x + (x - lorigin.x)
	var wz := origin.z + (z - lorigin.y)
	return Vector3(wx, ground(wx, wz) + h, wz)


# A layout point at a fixed height over the field's origin (floors, decks).
func wpos_at(x: float, z: float, y: float) -> Vector3:
	return Vector3(origin.x + (x - lorigin.x), origin.y + y, origin.z + (z - lorigin.y))


func lpos(p: Vector3) -> Vector2:
	return Vector2(p.x - origin.x + lorigin.x, p.z - origin.z + lorigin.y)


# Along the field toward the blue base (s) and across it (w), from the mound.
func local(p: Vector3) -> Vector2:
	var d := Vector2(p.x - origin.x, p.z - origin.z)
	return Vector2(d.dot(fwd), d.dot(right))


func inside(p: Vector3) -> bool:
	var bd: Array = layout.get("bounds", [52.0, -105.0, 112.0, -68.0])
	var l := lpos(p)
	return l.x >= float(bd[0]) - 0.5 and l.x <= float(bd[2]) + 0.5 and l.y >= float(bd[1]) - 0.5 and l.y <= float(bd[3]) + 0.5


func field_box() -> AABB:
	var bd: Array = layout.get("bounds", [52.0, -105.0, 112.0, -68.0])
	var a := wpos_at(float(bd[0]) + 0.3, float(bd[1]) - 0.5, -1.5)
	var b := wpos_at(float(bd[2]) + 0.5, float(bd[3]) + 0.5, 7.0)
	return AABB(a, b - a)


func base_point(team: int) -> Vector3:
	var b: Array = layout.get("bases", [[105.0, -90.0], [65.3, -85.8]])[team]
	return wpos(float(b[0]), float(b[1]))


func enemy_base(team: int) -> Vector3:
	return base_point(1 - team)


func at_base(p: Vector3, team: int) -> bool:
	var b := base_point(team)
	return Vector2(p.x - b.x, p.z - b.z).length() <= float(layout.get("base_r", 2.6)) + 0.5 and absf(p.y - b.y) < 1.6


func centre() -> Vector3:
	var h: Array = layout.get("hill", [89.0, -87.0])
	return wpos(float(h[0]), float(h[1]))


func hill_centre() -> Vector3:
	return centre() + Vector3(0.0, _mound_h(), 0.0)


func _mound_h() -> float:
	for s in layout.get("structures", []):
		if str(s.get("type", "")) == "mound":
			return float(s.h)
	return 0.0


func bench_point(bot_id: String) -> Vector3:
	var bv: Array = layout.get("bench", [54.6, -70.4])
	var i := 0
	for j in bots.size():
		if bots[j].id == bot_id:
			i = j
	return wpos(float(bv[0]) + float(i % 4) * 0.9 - 1.4, float(bv[1]) - 0.9 - float(i / 4) * 0.9)


func running() -> String:
	return mode if phase != "" else ""


func difficulty() -> Dictionary:
	return _diff(diff_id)


# The blue team plays at the chosen level; the player's friends at Vừa, a
# shade slower and looser than the other side's Vừa (the match should turn
# on what the player does).
func difficulty_for(team: int) -> Dictionary:
	if team == 1:
		return _diff(diff_id)
	var d := _diff("vua").duplicate()
	d.aim_sd = float(d.aim_sd) * float(d.get("friend_k", 1.1))
	d.reaction = float(d.reaction) * float(d.get("friend_k", 1.1))
	return d


func _diff(id: String) -> Dictionary:
	var t: Dictionary = PaintballRules.table().get("difficulty", {})
	return t.get(id, {"reaction": 0.7, "aim_sd": 1.5, "settle": 1.1, "burst": 3, "lead": 0.6, "cool": 0.38, "push": 0.8})


# --- sight, the team's picture, cover ---------------------------------------------

func _exclude() -> Array:
	var ex: Array = []
	if game != null and game.get("player") is CollisionObject3D:
		ex.append((game.player as CollisionObject3D).get_rid())
	return ex


# Is the line a -> b clear of the world (walls, banks, props, the net)?
func sees(a: Vector3, b: Vector3) -> bool:
	if not is_inside_tree():
		return true
	var q := PhysicsRayQueryParameters3D.create(a, b, SIGHT_MASK)
	q.exclude = _exclude()
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	return r.is_empty() or a.distance_to(r.position) >= a.distance_to(b) - 0.25


func pos_of(cid: String) -> Vector3:
	if cid == "player":
		return game.player.global_position
	var b = _bot(cid)
	return b.pos if b != null else Vector3.ZERO


func _team_of(cid: String) -> int:
	return int(match_.get("team", {}).get(cid, 0))


func _alive(cid: String) -> bool:
	return bool(match_.get("alive", {}).get(cid, false))


func _bot(cid: String):
	for b in bots:
		if b.id == cid:
			return b
	return null


# The chest and the head of a combatant still in play (crouched lower), or [].
func _body_points(cid: String) -> Array:
	if not _alive(cid):
		return []
	if cid == "player":
		var p: Vector3 = game.player.global_position
		return [p + Vector3(0.0, 0.85, 0.0), p + Vector3(0.0, 1.2, 0.0)]
	var b = _bot(cid)
	if b == null or not b.alive():
		return []
	return [b.pos + Vector3(0.0, 0.5 if b.crouch else 0.9, 0.0), b.pos + Vector3(0.0, 0.75 if b.crouch else 1.2, 0.0)]


# The part of `cid` seen from `from` (the chest, else the head), or null.
func aim_point_of(cid: String, from: Vector3):
	for p in _body_points(cid):
		if from.distance_to(p) <= PaintballBot.RANGE and sees(from, p):
			return p
	return null


func aim_point(cid: String):
	var pts := _body_points(cid)
	return pts[0] if not pts.is_empty() else null


func velocity_of(cid: String) -> Vector3:
	if cid == "player":
		return game.player.velocity if "velocity" in game.player else Vector3.ZERO
	var b = _bot(cid)
	return b.vel if b != null else Vector3.ZERO


# Opponents the bot sees from `eye` (its own eye by default; a peek eye asks
# what it would see standing up), carrier first then the nearest: [{id, at}].
# Real sightings go into the team's picture.
func visible_foes(bot, eye = null) -> Array:
	var real: bool = eye == null
	var from: Vector3 = bot.eye() if real else eye
	var out: Array = []
	for cid in match_.get("alive", {}):
		if not _alive(cid) or _team_of(cid) == bot.team:
			continue
		var at = aim_point_of(cid, from)
		if at == null:
			continue
		out.append({"id": cid, "at": at, "d": from.distance_to(at)})
		if real:
			_intel[bot.team][cid] = {"pos": at, "t": clock}
	var holder := carrier()
	out.sort_custom(func(x, y): return (x.id == holder and y.id != holder) or ((x.id == holder) == (y.id == holder) and x.d < y.d))
	return out


# Where the team last saw someone of the other side, at most max_age s ago
# (the freshest), or null.
func last_seen_near(bot, max_age: float):
	var best = null
	var best_t := -INF
	var known: Dictionary = _intel[bot.team]
	for cid in known:
		if not _alive(cid):
			continue
		var e: Dictionary = known[cid]
		if clock - float(e.t) <= max_age and float(e.t) > best_t:
			best_t = float(e.t)
			best = e.pos
	return best


# Where the other side is believed to be: fresh sightings, else its base and
# the hill (the start of a match).
func threats(team: int) -> Array:
	var out: Array = []
	var known: Dictionary = _intel[team]
	for cid in known:
		if _alive(cid) and clock - float(known[cid].t) <= INTEL_AGE:
			out.append(known[cid].pos)
	if out.is_empty():
		out.append(enemy_base(team) + Vector3(0.0, 1.1, 0.0))
		out.append(hill_centre() + Vector3(0.0, 1.1, 0.0))
	return out


func _hold_chest(sp: Dictionary) -> Vector3:
	var k := str(sp.kind)
	return (sp.hold as Vector3) + Vector3(0.0, 0.55 if k == "low" or k == "high" else 0.95, 0.0)


func _taken(bot, sp: Dictionary) -> bool:
	for o in bots:
		if o != bot and o.team == bot.team and o.alive() and str(o.spot.get("id", "")) == str(sp.id):
			return true
	return false


func is_holder(bot) -> bool:
	if mode != "doi" or bot.role == "anchor":
		return false
	# the two of the team nearest the hill (the anchor keeps its post)
	var h := hill_centre()
	var mine: float = bot.pos.distance_to(h)
	var closer := 0
	for o in bots:
		if o != bot and o.team == bot.team and o.alive() and o.role != "anchor" and o.pos.distance_to(h) < mine:
			closer += 1
	return closer < 2


# The best cover for a bot now: on its lanes, hiding from the known foes and
# seeing them, a step forward when it is pushing, not a teammate's, not too
# far. max_dist > 0: only spots that close (diving for cover).
func pick_spot(bot, max_dist := -1.0, advance := false) -> Dictionary:
	var lanes: Array = ROLE_LANES.get(bot.role, ["m"])
	var holder := is_holder(bot)
	if holder:
		lanes = ["hill"]
	var th := threats(bot.team)
	var sign_ := 1.0 if bot.team == 0 else -1.0 # s runs toward the blue base: red pushes +s
	var my_s: float = local(bot.pos).x * sign_
	var best := {}
	var best_score := -INF
	for pass_ in 2:
		for sp in spots:
			var t := int(sp.team)
			if t != -1 and t != bot.team:
				continue
			if str(sp.id) == str(bot.spot.get("id", "")) and (advance or max_dist > 0.0):
				continue
			var on_lane := false
			for l in sp.lanes:
				if l in lanes:
					on_lane = true
			if pass_ == 0 and not on_lane:
				continue
			if holder and not ("hill" in sp.lanes):
				continue
			if _taken(bot, sp):
				continue
			var dist: float = Vector2(sp.hold.x - bot.pos.x, sp.hold.z - bot.pos.z).length()
			if max_dist > 0.0 and dist > max_dist:
				continue
			var score := 0.0
			var chest := _hold_chest(sp)
			var peek: Vector3 = (sp.p as Vector3) + Vector3(0.0, PaintballBot.EYE, 0.0)
			var engage := false
			for tp in th:
				if sees(tp, chest):
					score -= 9.0
				if not engage and sees(peek, tp):
					engage = true
			if engage:
				score += 3.0
			if bot.role == "anchor" and str(sp.kind) in ["high", "window"]:
				score += 4.0
			var s: float = local(sp.p).x * sign_
			if advance:
				score -= absf(s - (my_s + 7.0)) * 0.25
				var near := INF
				for tp in th:
					near = minf(near, (tp as Vector3).distance_to(sp.p))
				score -= maxf(0.0, near - 10.0) * 0.25
			elif bot.role != "anchor" and not holder:
				score -= absf(s - (my_s + 2.0)) * 0.12
			score -= dist * 0.1
			for o in bots:
				if o != bot and o.team == bot.team and o.alive() and not o.spot.is_empty():
					if (o.spot.p as Vector3).distance_to(sp.p) < 3.5:
						score -= 3.0
			score += rng.randf() * 1.5
			if score > best_score:
				best_score = score
				best = sp
		if not best.is_empty():
			break
	return best


# The spot the bot holds is no good any more: a foe seen this moment looks
# straight at its hiding place.
func spot_bad(bot, sp: Dictionary) -> bool:
	if bot._spot_t < 1.0 or bot.state == PaintballBot.S.MOVE:
		return false
	var chest := _hold_chest(sp)
	var known: Dictionary = _intel[bot.team]
	for cid in known:
		var e: Dictionary = known[cid]
		if _alive(cid) and clock - float(e.t) < 1.2 and (e.pos as Vector3).distance_to(chest) < 25.0 and sees(e.pos, chest):
			return true
	return false


# Move up? Pushers go when their peeks find nobody, the anchor only changes
# window after a long quiet; nobody pushes while the team is two down.
func should_advance(bot, empty_peeks: int, spot_t: float) -> bool:
	var mine := PaintballRules.alive_count(match_, bot.team)
	var theirs := PaintballRules.alive_count(match_, 1 - bot.team)
	if bot.role == "anchor":
		return empty_peeks >= 4 and spot_t > 8.0
	var late := float(match_.get("t", 180.0)) < 45.0 or theirs <= 1
	if mine + 1 < theirs and not late:
		return false
	var push := float(difficulty_for(bot.team).get("push", 0.8))
	return empty_peeks >= (1 if late else 2) and spot_t > 2.5 / push


# Push up out of a duel that goes nowhere? Not the anchor, not while the
# team is down, not when the foe in sight is already close.
func should_push(bot, seen: Array) -> bool:
	if bot.role == "anchor":
		return false
	if PaintballRules.alive_count(match_, bot.team) + 1 < PaintballRules.alive_count(match_, 1 - bot.team):
		return false
	if not seen.is_empty() and float(seen[0].d) < 14.0:
		return false
	return rng.randf() < float(difficulty_for(bot.team).get("push", 0.8))


func on_stuck(bot) -> void:
	bot.spot = {}
	bot.set_state(PaintballBot.S.HOLD)
	bot._hold_for = 0.0
	# off whatever it walked into, onto the navmesh
	var p := nav_closest(bot.pos + Vector3(rng.randf_range(-0.6, 0.6), 0.3, rng.randf_range(-0.6, 0.6)))
	if p.distance_to(bot.pos) < 1.5 and p.distance_to(bot.pos) > 0.05:
		bot.teleport(p)


func nav_path(a: Vector3, b: Vector3) -> PackedVector3Array:
	return nav.path(a, b) if nav != null else PackedVector3Array([a, b])


func nav_closest(p: Vector3) -> Vector3:
	return nav.closest(p) if nav != null else p


func carrier() -> String:
	return str(match_.get("flag", {}).get("holder", ""))


# What a bot must go for in this mode right now (a point), or null to fight
# from cover (Giữ đồi's holders take the ring's cover through pick_spot).
func objective_for(bot):
	if mode != "co":
		return null
	var holder := carrier()
	if holder == bot.id:
		return enemy_base(bot.team)
	if holder == "":
		return flag_node.global_position if _flag_runner(bot.team) == bot.id else null
	if _team_of(holder) != bot.team:
		var hp := pos_of(holder)
		# they have it and run for our base: the anchor waits for them there,
		# the two nearest of the others run it down
		if bot.role == "anchor":
			var home := base_point(bot.team)
			var toward := hp - home
			toward.y = 0.0
			return nav_closest(home + toward.normalized() * minf(3.0, toward.length()) + Vector3(0.0, 0.3, 0.0)) if toward.length() > 0.1 else home
		var mine: float = bot.pos.distance_to(hp)
		var closer := 0
		for o in bots:
			if o != bot and o.team == bot.team and o.alive() and o.role != "anchor" and o.pos.distance_to(hp) < mine:
				closer += 1
		return hp if closer < 2 else null
	# we have it: the mid walks with the carrier
	if bot.role == "mid":
		var cp := pos_of(holder)
		var back := (base_point(bot.team) - cp)
		back.y = 0.0
		return cp + back.normalized() * 2.0 if back.length() > 0.1 else cp
	return null


# Who of `team` goes for the free flag: the nearest still in play (not the
# anchor, while anyone else can).
func _flag_runner(team: int) -> String:
	var best := ""
	var bd := INF
	var f := flag_node.global_position
	if include_player and team == 0 and _alive("player"):
		best = "player"
		bd = game.player.global_position.distance_to(f)
	for pass_ in 2:
		for o in bots:
			if o.team == team and o.alive() and (pass_ == 1 or o.role != "anchor"):
				var d: float = o.pos.distance_to(f)
				if d < bd - 0.001:
					bd = d
					best = o.id
		if best != "":
			break
	return best


# One bot ball: aimed with the drop led, then off by a normal spread (sd, rad).
func bot_fire(bot, from: Vector3, at: Vector3, sd: float) -> void:
	var dir := ArrowRules.aim_for(from, at, PaintballShots.SPEED)
	var side := dir.cross(Vector3.UP).normalized()
	dir = dir.rotated(Vector3.UP, rng.randfn(0.0, sd)).rotated(side, rng.randfn(0.0, sd * 0.7)).normalized()
	shots.fire(from, dir * PaintballShots.SPEED, bot.team, bot.id)
	if game != null and game.get("audio") != null:
		game.audio.play_sfx("paintball_shot", from, -6.0)
	# balls whizzing past keep the other side's heads down, and give the
	# shooter away
	for o in bots:
		if o.team != bot.team and o.alive() and ArrowRules.segment_distance(o.pos + Vector3(0, 0.8, 0), from, from + dir * 35.0) < 1.6:
			o.pressed()
			_intel[o.team][bot.id] = {"pos": from + Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)), "t": clock}


# --- the match --------------------------------------------------------------------

func can_start() -> bool:
	var ck = game.get("clock") if game != null else null
	if ck == null or not ck.has_method("minute"):
		return true
	var m: float = ck.minute()
	return not ck.is_night() and m < LAST_START_MIN and m >= GameClock.NIGHT_END


func start(m: String, difficulty_id := "vua") -> bool:
	if phase != "" or not (m in PaintballRules.MODES):
		return false
	mode = m
	diff_id = difficulty_id if PaintballRules.table().get("difficulty", {}).has(difficulty_id) else "vua"
	var red: Array = []
	var blue: Array = []
	if include_player:
		red.append("player")
	else:
		red.append(RED_STANDIN[0])
	for r in RED:
		red.append(r[0])
	for b in BLUE:
		blue.append(b[0])
	match_ = PaintballRules.new_match(m, red, blue)
	_intel = [{}, {}]
	clock = 0.0
	player_out = false
	player_hits = 0
	_prepare_field()
	_spawn_bots()
	_register_targets()
	flag_node.global_position = hill_centre()
	flag_node.visible = mode == "co"
	hill_ring.visible = mode == "doi"
	if include_player:
		_lend_gear(true)
		var p := base_point(0) + Vector3(0.0, 0.3, 0.0)
		game.player.global_position = p
		game.player.velocity = Vector3.ZERO
		var to_c := centre() - p
		game.cam_yaw = atan2(to_c.x, to_c.z)
		game.heading_angle = game.cam_yaw
		if game.has_method("notify_teleport"):
			game.notify_teleport()
		game.movement_locked = true
		if game.player is CollisionObject3D and (game.player.collision_mask & PaintballBot.BOT_LAYER) == 0:
			game.player.collision_mask |= PaintballBot.BOT_LAYER
			_player_mask_added = true
		_spawn_spectators()
	phase = "count"
	_phase_t = COUNTDOWN
	_baked = false
	_toast("%s! Chuẩn bị... 3" % str(PaintballRules.table().get("modes", {}).get(m, {}).get("name", m)))
	_refresh_hud()
	return true


func cancel(why := "Đã bỏ trận súng sơn.") -> void:
	if phase == "":
		return
	_cleanup()
	_toast(why)


# The manor for a match: the doors of the two lower storeys open, the front
# door shut (the field ends there), the stair to storey 2 closed off.
func _prepare_field() -> void:
	var manor = game.get("manor") if game != null else null
	_doors_before.clear()
	if manor != null and "doors" in manor:
		for d in manor.doors:
			_doors_before.append([d, d.open, d.amount, d.sign])
			var want: bool = float(d.floor) < 4.0 and not str(d.id).begins_with("front")
			d.open = want
			d.amount = 1.0 if want else 0.0
			manor._pose(d)
		_build_barricade()


func _restore_field() -> void:
	var manor = game.get("manor") if game != null else null
	for e in _doors_before:
		var d: Dictionary = e[0]
		d.open = e[1]
		d.amount = e[2]
		d.sign = e[3]
		if manor != null:
			manor._pose(d)
	_doors_before.clear()
	if _barricade != null:
		_barricade.queue_free()
		_barricade = null


# Crates and planks across the foot of the stair up from storey 1.
func _build_barricade() -> void:
	if _barricade != null:
		return
	_barricade = Node3D.new()
	_barricade.name = "PaintballBarricade"
	add_child(_barricade)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	_barricade.add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.75, 2.4, 0.9)
	cs.shape = bs
	body.add_child(cs)
	body.global_position = Vector3(72.82, 4.2, -85.2)
	var wood: Material = field.mat("wood") if field != null else null
	var plank: Material = field.mat("plank") if field != null else null
	for c in [[72.4, 3.35, -85.3, 0.7], [73.25, 3.4, -85.1, 0.8], [72.8, 4.05, -85.25, 0.6]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(float(c[3]), float(c[3]) * 0.75, float(c[3]))
		mi.mesh = bm
		mi.material_override = wood
		_barricade.add_child(mi)
		mi.global_transform = Transform3D(Basis(Vector3.UP, rng.randf_range(-0.2, 0.2)), Vector3(float(c[0]), float(c[1]) + 0.25, float(c[2])))
	for k in 3:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.9, 0.12, 0.04)
		mi.mesh = bm
		mi.material_override = plank
		_barricade.add_child(mi)
		mi.global_transform = Transform3D(Basis(Vector3(0, 0, 1), 0.35 - 0.35 * k), Vector3(72.82, 4.4 + 0.35 * k, -84.72))


# Bakes the bots' navmesh (the field as it is now: doors open, barricade up).
func _bake_nav() -> void:
	_baked = true
	if not is_inside_tree():
		return
	var ex := _exclude()
	for b in bots:
		if b.body != null:
			ex.append(b.body.get_rid())
	nav.bake(get_world_3d().direct_space_state, field_box(), BLOCK_MASK, ex, ground)
	spots.clear()
	print("PAINTBALL NAV: %d polygons from %d faces in %d ms" % [nav.polygons, nav.faces, nav.bake_ms])


# The layout's spots for this match: on the navmesh, with a hiding place
# behind each stand / window spot found against the way it faces.
func _resolve_spots() -> void:
	spots.clear()
	for e in layout.get("spots", []):
		var pa: Array = e.p
		var p := wpos_at(float(pa[0]), float(pa[2]), float(pa[1])) if float(pa[1]) > 0.05 else wpos(float(pa[0]), float(pa[2]))
		var on := nav_closest(p + Vector3(0.0, 0.3, 0.0))
		if nav.ready() and on.distance_to(p) > 0.7:
			continue # not on the navmesh (the manor's windows in a bare test field)
		p = _snap(p)
		var fa: Array = e.get("face", [lorigin.x, lorigin.y])
		var face := surface(wpos(float(fa[0]), float(fa[1]))) + Vector3(0.0, 1.1, 0.0)
		var kind := str(e.get("kind", "low"))
		var hold := p
		if kind == "stand" or kind == "window":
			hold = _hide_for(p, face, e.get("hide", [0.0, 0.0]))
		spots.append({"id": str(e.id), "p": p, "hold": hold, "kind": kind, "team": int(e.get("team", -1)),
			"lanes": e.get("lanes", ["m"]), "face": face})


# The top of whatever stands at p's x, z (the mound, a bank, the ground).
func surface(p: Vector3) -> Vector3:
	if not is_inside_tree():
		return p
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0.0, 12.0, 0.0), p - Vector3(0.0, 2.0, 0.0), SIGHT_MASK)
	q.exclude = _exclude()
	var r := get_world_3d().direct_space_state.intersect_ray(q)
	return r.position if not r.is_empty() else p


func _snap(p: Vector3) -> Vector3:
	var q := nav_closest(p + Vector3(0.0, 0.3, 0.0))
	return q if q.distance_to(p) < 1.2 else p


func _hide_for(p: Vector3, face: Vector3, hint: Array) -> Vector3:
	var cands: Array = [p + Vector3(float(hint[0]), 0.0, float(hint[1]))]
	for r in [0.9, 1.5, 2.2, 3.0]:
		for k in 12:
			var a := TAU * float(k) / 12.0
			cands.append(p + Vector3(cos(a), 0.0, sin(a)) * r)
	for c in cands:
		var s := nav_closest(c + Vector3(0.0, 0.3, 0.0))
		if absf(s.y - p.y) > 0.6 or Vector2(s.x - c.x, s.z - c.z).length() > 0.35:
			continue
		if not sees(face, s + Vector3(0.0, 0.95, 0.0)) and not sees(face, s + Vector3(0.0, 1.25, 0.0)):
			return s
	return p


func _spawn_bots() -> void:
	for b in bots:
		_free_bot(b)
	bots.clear()
	var i := 0
	var red_list: Array = RED.duplicate()
	if not include_player:
		red_list.append(RED_STANDIN)
	for list in [red_list, BLUE]:
		var team := 0 if list == red_list else 1
		var k := 0
		for spec in list:
			var bot = PaintballBot.new(self, str(spec[0]), team, str(spec[1]), 900 + i + rng.randi() % 1000)
			bot.role = str(spec[4])
			var bp := base_point(team)
			var off := Vector2(float(k % 3) * 1.1 - 1.1, float(k / 3) * 1.2 - 0.6)
			bot.make_body(self, bp + Vector3(off.x, 0.25, off.y))
			bot.yaw = atan2(fwd.x, fwd.y) if team == 0 else atan2(-fwd.x, -fwd.y)
			bot.node = _build_body(spec, team, i)
			bot.body.add_child(bot.node)
			bot.anim = bot.node.get_meta("anim") if bot.node.has_meta("anim") else null
			bot._place()
			bots.append(bot)
			i += 1
			k += 1


func _free_bot(b) -> void:
	if b.body != null and is_instance_valid(b.body):
		b.body.queue_free()
	elif b.node != null and is_instance_valid(b.node):
		b.node.queue_free()


func _register_targets() -> void:
	shots.targets.clear()
	shots.exclude = []
	if include_player and game.get("player") != null:
		shots.targets["player"] = {"node": game.player, "radius": 0.3, "height": 1.3, "team": 0}
		shots.exclude = [game.player.get_rid()]
	for b in bots:
		if b.node != null:
			shots.targets[b.id] = {"node": b.node, "radius": 0.3, "height": 1.3, "team": b.team}


func _on_ball_hit(info: Dictionary) -> void:
	var tid := str(info.target)
	if phase != "play" or tid == "" or not _alive(tid):
		return
	var by := str(info.shooter)
	PaintballRules.hit(match_, tid, by)
	var shooter = _bot(by)
	if shooter != null:
		shooter.spot_hits += 1
	if by == "player":
		player_hits += 1
		var gun = game.get("paintball_gun") if game != null else null
		if gun != null:
			gun.hit_marker_t = 0.45
			gun.hit_marker_gold = true
	if tid == "player":
		player_out = true
		var gun2 = game.get("paintball_gun")
		if gun2 != null:
			gun2.hit_react()
		_toast("Trúng sơn rồi! Bạn bị loại." if mode != "doi" else "Trúng sơn! 5 giây nữa vào lại ở trại.")
		_out_t = 1.2
	else:
		var b = _bot(tid)
		if b != null:
			if mode == "doi":
				b.set_state(PaintballBot.S.WAIT)
				b.crouch = false
			else:
				b.hit()
	_refresh_hud()


func _physics_process(delta: float) -> void:
	step(delta)


func step(delta: float) -> void:
	if phase == "" or game == null:
		return
	_t += delta
	# the spots go on the navmesh once the map has the new bake (a physics frame on)
	if _baked and spots.is_empty() and nav.ready():
		_resolve_spots()
	match phase:
		"count":
			var before := ceili(_phase_t)
			_phase_t -= delta
			if not _baked and _phase_t < COUNTDOWN - 0.04:
				_bake_nav()
			for b in bots:
				b.tick(0.0)
			if ceili(_phase_t) != before and _phase_t > 0.0:
				_toast(str(ceili(_phase_t)))
			if _phase_t <= 0.0:
				if not _baked:
					_bake_nav()
				phase = "play"
				if include_player:
					game.movement_locked = false
				_toast("Bắt đầu!")
				if game.get("audio") != null:
					game.audio.play_sfx("whistle", referee.global_position if referee != null else origin)
				for b in bots:
					b.think()
		"play":
			_play_tick(delta)
		"end":
			_phase_t -= delta
			for b in bots:
				b.tick(delta)
			if _phase_t <= 0.0:
				_finish()


func _play_tick(delta: float) -> void:
	clock += delta
	var back := PaintballRules.tick(match_, delta)
	for cid in back:
		if cid == "player":
			player_out = false
			game.player.global_position = base_point(0) + Vector3(0.0, 0.3, 0.0)
			if game.has_method("notify_teleport"):
				game.notify_teleport()
			_toast("Vào lại!")
		else:
			var b = _bot(cid)
			if b != null:
				b.respawn_at(base_point(b.team) + Vector3(rng.randf_range(-0.8, 0.8), 0.25, rng.randf_range(-0.8, 0.8)))
	# the player who was hit walks out (put on the bench after a beat)
	if include_player and player_out and mode != "doi":
		_out_t -= delta
		if _out_t <= 0.0 and _out_t > -1.0:
			var bv: Array = layout.get("bench", [54.6, -70.4])
			game.player.global_position = wpos(float(bv[0]) + 1.8, float(bv[1]) - 1.6, 0.3)
			if game.has_method("notify_teleport"):
				game.notify_teleport()
			_out_t = -2.0
	elif include_player and player_out and mode == "doi":
		_out_t -= delta
		if _out_t <= 0.0 and _out_t > -1.0:
			game.player.global_position = base_point(0) + Vector3(0.0, 0.3, 0.0)
			if game.has_method("notify_teleport"):
				game.notify_teleport()
			_out_t = -2.0
	# walking off the field mid-match gives the match up
	if include_player and not player_out and not inside(game.player.global_position):
		_leave_t += delta
		if _leave_t > LEAVE_GRACE:
			cancel("Ra khỏi sân: bỏ trận.")
			return
	else:
		_leave_t = 0.0
	# think about four times a second (staggered), move every frame
	for b in bots:
		if b.alive() and rng.randf() < delta * 4.0:
			b.think()
		b.tick(delta)
		if shots.targets.has(b.id):
			shots.targets[b.id].height = b.height()
	_flag_tick(delta)
	if mode == "doi":
		var ring := {}
		var r := float(layout.get("hill_r", 3.5))
		var c := hill_centre()
		for cid in match_.alive:
			var p := pos_of(cid)
			ring[cid] = _alive(cid) and Vector2(p.x - c.x, p.z - c.z).length() <= r and p.y > c.y - 0.6
		PaintballRules.hill_tick(match_, ring, delta)
		_tint_ring()
	if bool(match_.over):
		_end()
	_refresh_hud()


func _flag_tick(delta: float) -> void:
	if mode != "co":
		return
	var holder := carrier()
	if holder == "":
		for cid in match_.alive:
			var near: bool = _alive(cid) and pos_of(cid).distance_to(flag_node.global_position) < 1.3
			_flag_touch[cid] = float(_flag_touch.get(cid, 0.0)) + delta if near else 0.0
			if near and float(_flag_touch[cid]) >= FLAG_PULL and PaintballRules.flag_pick(match_, cid):
				_flag_touch.clear()
				_toast(("Bạn" if cid == "player" else _name_of(cid)) + " cướp được cờ!")
				break
	else:
		var p := pos_of(holder)
		flag_node.global_position = p + Vector3(0.0, 0.2, 0.0) - Vector3(fwd.x, 0.0, fwd.y) * 0.25
		if at_base(p, 1 - _team_of(holder)):
			PaintballRules.flag_score(match_, holder)
	if carrier() == "" and holder != "":
		# dropped where its carrier was hit
		flag_node.global_position = nav_closest(flag_node.global_position)


func _name_of(cid: String) -> String:
	var b = _bot(cid)
	return b.name if b != null else cid


func _tint_ring() -> void:
	var m := hill_ring.material_override as StandardMaterial3D
	var lead := 0 if match_.hill[0] > match_.hill[1] else (1 if match_.hill[1] > match_.hill[0] else -1)
	m.albedo_color = (PaintballMeshes.TEAM[lead] if lead >= 0 else Color(1, 1, 1)).lightened(0.2)
	m.albedo_color.a = 0.75


func _end() -> void:
	phase = "end"
	_phase_t = END_HOLD
	var w := PaintballRules.winner(match_)
	for b in bots:
		b.end(w == b.team)
	for s in _spectators:
		_cheer(s, true)
	var text := "Đội Đỏ thắng!" if w == 0 else ("Đội Xanh thắng!" if w == 1 else "Hòa!")
	_toast(text)
	if game.get("audio") != null:
		game.audio.play_sfx("whistle", referee.global_position if referee != null else origin)


func _finish() -> void:
	var w := PaintballRules.winner(match_)
	var m := mode
	var hits := player_hits
	var played := include_player
	_cleanup()
	if not played:
		return
	var svc = service_override if service_override != null else game.get("service")
	if svc != null:
		await svc.request("paintball_result", {"mode": m, "won": w == 0, "hits": hits})
	if w == 0 and game.get("quest_tracker") != null:
		game.quest_tracker.notify({"type": "win", "target": "paintball_win"})


func _cleanup() -> void:
	phase = ""
	mode = ""
	for b in bots:
		_free_bot(b)
	bots.clear()
	shots.clear()
	shots.targets.clear()
	for s in _spectators:
		if is_instance_valid(s):
			s.queue_free()
	_spectators.clear()
	_restore_field()
	if flag_node != null:
		flag_node.visible = false
	if hill_ring != null:
		hill_ring.visible = false
	if include_player and game != null:
		game.movement_locked = false
		_lend_gear(false)
		if _player_mask_added and game.player is CollisionObject3D:
			game.player.collision_mask &= ~PaintballBot.BOT_LAYER
		_player_mask_added = false
		# back out by the referee (from the field or the bench)
		var rv: Array = layout.get("referee", [50.2, -72.2])
		game.player.global_position = wpos(float(rv[0]) - 1.2, float(rv[1]) - 0.8, 0.3)
		if game.has_method("notify_teleport"):
			game.notify_teleport()
	player_out = false
	_refresh_hud()


# The referee lends the marker, mask and vest (and takes them back).
func _lend_gear(give: bool) -> void:
	var svc = service_override if service_override != null else game.get("service")
	if svc != null:
		await svc.request("paintball_gear", {"give": give})
	if give:
		if game.has_method("equip"):
			game.equip("sung_son", false)
		var gun = game.get("paintball_gun")
		if gun != null:
			gun.ammo = gun.AMMO_MAX
			gun.team = 0
		_wear(true)
	else:
		if game.has_method("equip") and game.get("equipped") == "sung_son":
			game.equip("tay_khong", false)
		_wear(false)


func _wear(on: bool) -> void:
	for n in _player_gear:
		if is_instance_valid(n):
			n.queue_free()
	_player_gear.clear()
	if not on or game == null or game.get("player_rig") == null:
		return
	var info: Dictionary = game.player_rig.get("realism", {})
	var model: Node3D = info.get("model")
	if model == null:
		return
	var skels := model.find_children("", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	var skel: Skeleton3D = skels[0]
	_attach(skel, PlayerBones.find(skel, "Head"), PaintballMeshes.mask(0), Vector3(0.0, 0.09, 0.02))
	_attach(skel, PlayerBones.find(skel, "spine_03"), PaintballMeshes.vest(0), Vector3(0.0, 0.05, 0.0))


func _attach(skel: Skeleton3D, bone: int, gear: Node3D, offset: Vector3) -> void:
	if bone < 0:
		gear.free()
		return
	var ba := BoneAttachment3D.new()
	ba.bone_name = skel.get_bone_name(bone)
	skel.add_child(ba)
	ba.add_child(gear)
	gear.position = offset
	_player_gear.append(ba)


# --- HUD, scoreboard, interactable -------------------------------------------------

func _toast(text: String) -> void:
	if game != null and game.has_method("_toast"):
		game._toast(text)


func _score_line() -> String:
	match mode:
		"doi":
			return "ĐỎ %d  –  %d XANH" % [PaintballRules.hill_points(match_, 0), PaintballRules.hill_points(match_, 1)]
		"co":
			var h := carrier()
			return "CỜ TRÊN GÒ" if h == "" else ("ĐỎ CẦM CỜ" if _team_of(h) == 0 else "XANH CẦM CỜ")
		_:
			return "ĐỎ %d  –  %d XANH" % [PaintballRules.alive_count(match_, 0), PaintballRules.alive_count(match_, 1)]


func _refresh_board() -> void:
	if field == null or field.score_labels.size() < 3:
		return
	var labels: Array = field.score_labels
	if phase == "":
		(labels[0] as Label3D).text = "CHIẾN KHU DINH THỰ"
		(labels[1] as Label3D).text = "ĐỎ  –  XANH"
		(labels[2] as Label3D).text = "Gặp chú trọng tài ở cổng"
		return
	var secs := ceili(float(match_.get("t", 0.0)))
	(labels[0] as Label3D).text = str(PaintballRules.table().get("modes", {}).get(mode, {}).get("name", mode)).to_upper()
	(labels[1] as Label3D).text = _score_line()
	(labels[2] as Label3D).text = "%d:%02d" % [secs / 60, secs % 60]


func _refresh_hud() -> void:
	_refresh_board()
	if game == null or not include_player:
		return
	if phase == "":
		if hud_label != null:
			hud_label.visible = false
		return
	if hud_label == null:
		var hud = game.get_node_or_null("HUD")
		if hud == null:
			return
		hud_label = UiKit.label(hud, "", 20, Color(1.0, 0.95, 0.85), 600)
		hud_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		hud_label.position.y = 150.0
		hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hud_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
		hud_label.add_theme_constant_override("outline_size", 6)
		hud.root.add_child(hud_label)
	var secs := ceili(float(match_.get("t", 0.0)))
	var clock_s := "%d:%02d" % [secs / 60, secs % 60]
	var line := ""
	match mode:
		"doi":
			line = "Giữ đồi  ·  Đỏ %d – Xanh %d / %d" % [PaintballRules.hill_points(match_, 0), PaintballRules.hill_points(match_, 1), int(PaintballRules.table().get("hill_win", 60))]
		"co":
			var h := carrier()
			line = "Cướp cờ  ·  " + ("cờ trên gò giữa sân" if h == "" else ("BẠN cầm cờ, chạy vào dinh thự (trại Xanh)!" if h == "player" else _name_of(h) + " cầm cờ"))
		_:
			line = "Loại trực tiếp  ·  Đỏ %d – Xanh %d" % [PaintballRules.alive_count(match_, 0), PaintballRules.alive_count(match_, 1)]
	var gun = game.get("paintball_gun")
	var ammo := ("  ·  Đạn %d" % int(gun.ammo)) if gun != null and not player_out else ("  ·  BỊ LOẠI" if player_out else "")
	hud_label.text = "%s  ·  %s%s" % [line, clock_s, ammo]
	hud_label.visible = true


func priority() -> int:
	return 10


func _near_referee() -> bool:
	if referee == null or game == null or game.get("player") == null:
		return false
	var p: Vector3 = game.player.global_position
	return Vector2(p.x - referee.global_position.x, p.z - referee.global_position.z).length() < REFEREE_REACH


func prompt() -> String:
	if not _near_referee():
		return ""
	if phase != "":
		return "E · Bỏ trận"
	return PROMPT if can_start() else "E · Chú trọng tài (tối rồi, mai chơi)"


func interact() -> bool:
	if not _near_referee():
		return false
	if phase != "":
		cancel()
		return true
	if not can_start():
		_toast("Chú trọng tài: Tối rồi, dinh thự không chơi đêm đâu. Mai sáng quay lại nhé!")
		return true
	var panel := preload("res://game/life/activities/paintball/PaintballPanel.gd").new()
	var hud = game.get_node_or_null("HUD")
	if hud != null:
		hud.root.add_child(panel)
	else:
		game.add_child(panel)
	panel.open(game, self)
	return true


func records() -> Dictionary:
	var out := {}
	var svc = service_override if service_override != null else (game.get("service") if game != null else null)
	for m in PaintballRules.MODES:
		var r = svc.state.get_at("profile/flags/paintball/" + m, {}) if svc != null and svc.get("state") != null else {}
		out[m] = r if r is Dictionary else {}
	return out


# --- building ---------------------------------------------------------------------

func _build() -> void:
	field = PaintballField.new(self)
	field.build(layout)
	# the bases: a painted square of each colour (blue's on the manor's floor)
	for team in 2:
		var bp := base_point(team)
		var pad := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		var r := float(layout.get("base_r", 2.6))
		pm.size = Vector2(r * 2.0, r * 2.0)
		pad.mesh = pm
		var mat := PaintballMeshes.mat(PaintballMeshes.TEAM[team], 0.9)
		mat.albedo_color.a = 0.3
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pad.material_override = mat
		pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(pad)
		pad.global_position = bp + Vector3(0.0, 0.05, 0.0)
		var sign_ := Label3D.new()
		sign_.text = "TRẠI ĐỎ" if team == 0 else "TRẠI XANH"
		sign_.font_size = 56
		sign_.pixel_size = 0.005
		sign_.modulate = PaintballMeshes.TEAM[team].lightened(0.3)
		sign_.outline_size = 8
		add_child(sign_)
		# painted on the ground (a board would hang in the room's air)
		sign_.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), bp + Vector3(0.0, 0.07, r * 0.55))
	# the hill ring and the flag
	hill_ring = MeshInstance3D.new()
	var tm := TorusMesh.new()
	var hr := float(layout.get("hill_r", 3.5))
	tm.inner_radius = hr - 0.12
	tm.outer_radius = hr
	tm.rings = 48
	tm.ring_segments = 4
	hill_ring.mesh = tm
	var rm := PaintballMeshes.mat(Color(1, 1, 1, 0.75), 0.8)
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hill_ring.material_override = rm
	hill_ring.scale = Vector3(1.0, 0.2, 1.0)
	add_child(hill_ring)
	hill_ring.global_position = hill_centre() + Vector3(0.0, 0.05, 0.0)
	hill_ring.visible = false
	flag_node = PaintballMeshes.flag()
	add_child(flag_node)
	flag_node.global_position = hill_centre()
	flag_node.visible = false
	# the bench for the players who are out
	var bv: Array = layout.get("bench", [54.6, -70.4])
	field.box(Vector3(4.0, 0.08, 0.42), Transform3D(Basis(), wpos(float(bv[0]), float(bv[1]), 0.44)), field.mat("plank"), false)
	for dx in [-1.8, 0.0, 1.8]:
		field.box(Vector3(0.08, 0.42, 0.36), Transform3D(Basis(), wpos(float(bv[0]) + dx, float(bv[1]), 0.21)), field.mat("wood"), false)
	field.box_body(Vector3(4.0, 0.46, 0.45), Transform3D(Basis(), wpos(float(bv[0]), float(bv[1]), 0.23)))
	_build_referee()
	_refresh_board()


func _build_referee() -> void:
	var rv: Array = layout.get("referee", [50.2, -72.2])
	var at := wpos(float(rv[0]), float(rv[1]))
	referee = Node3D.new()
	referee.name = "Referee"
	add_child(referee)
	referee.global_position = at
	referee.rotation.y = -PI * 0.5 # faces the yard, the way the children come in
	var rl = game.get("realism") if game != null else null
	var path := "res://assets/models/00009_Person_009.glb"
	if rl != null and rl.characters != null and ResourceLoader.exists(path):
		var wrapper := (load(path) as PackedScene).instantiate() as Node3D
		referee.add_child(wrapper)
		var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
		if not legs.is_empty():
			var body := legs[0].get_parent() as Node3D
			var info: Dictionary = rl.characters.build(body, false, 4401, {"npc": "town_m", "shirt": Color(0.98, 0.84, 0.15)})
			body.set_meta("retargeted", true)
			var anim: AnimationPlayer = info.get("anim")
			if anim != null and anim.has_animation("Idle_FoldArms_Loop"):
				anim.play("Idle_FoldArms_Loop")


# The village children watching through the net while a match is on.
func _spawn_spectators() -> void:
	var rl = game.get("realism") if game != null else null
	if rl == null or rl.characters == null:
		return
	var kinds := [["boy_home", "00013_Person_024"], ["girl_school", "00017_Person_028"], ["boy_chubby", "00018_Person_029"], ["girl_home", "00020_Person_031"]]
	var i := 0
	for sp in layout.get("spectators", []):
		var k: Array = kinds[i % kinds.size()]
		var root := Node3D.new()
		root.name = "Spectator%d" % i
		add_child(root)
		root.global_position = wpos(float(sp[0]), float(sp[1]))
		root.rotation.y = PI * 0.5 # looking into the field (east)
		var path := "res://assets/models/%s.glb" % str(k[1])
		if ResourceLoader.exists(path):
			var wrapper := (load(path) as PackedScene).instantiate() as Node3D
			root.add_child(wrapper)
			var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
			if not legs.is_empty():
				var body := legs[0].get_parent() as Node3D
				var info: Dictionary = rl.characters.build(body, true, 6100 + i, {"npc": str(k[0]), "scarf": false})
				body.set_meta("retargeted", true)
				root.set_meta("anim", info.get("anim"))
				_cheer(root, false)
		_spectators.append(root)
		i += 1


func _cheer(root: Node3D, loud: bool) -> void:
	if not is_instance_valid(root) or not root.has_meta("anim"):
		return
	var anim: AnimationPlayer = root.get_meta("anim")
	if anim == null:
		return
	for clip in (["Dance_Loop", "Cheer_Loop", "Idle_FoldArms_Loop"] if loud else ["Idle_FoldArms_Loop", "Idle_Loop"]):
		if anim.has_animation(clip):
			anim.play(clip, 0.3)
			return


# A child's body for a bot: the Meshy kid of its kind, a team vest and mask,
# the marker in the right hand.
func _build_body(spec: Array, team: int, i: int) -> Node3D:
	var root := Node3D.new()
	root.name = "Paint_%s" % str(spec[0])
	var rl = game.get("realism") if game != null else null
	var path := "res://assets/models/%s.glb" % str(spec[3])
	if rl == null or rl.characters == null or not ResourceLoader.exists(path):
		return root
	var wrapper := (load(path) as PackedScene).instantiate() as Node3D
	root.add_child(wrapper)
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		return root
	var body := legs[0].get_parent() as Node3D
	var info: Dictionary = rl.characters.build(body, true, 5100 + i, {"npc": str(spec[2]), "scarf": false})
	body.set_meta("retargeted", true)
	var anim: AnimationPlayer = info.get("anim")
	root.set_meta("anim", anim) # AnimLod advances it like the other villagers' players
	var model: Node = info.get("model")
	var skels: Array = model.find_children("", "Skeleton3D", true, false) if model != null else []
	if not skels.is_empty():
		var skel: Skeleton3D = skels[0]
		for pair in [["hand_r", PaintballMeshes.marker(team), Vector3(0.0, 0.06, 0.02), Vector3(-PI * 0.5, 0.0, 0.0)],
				["Head", PaintballMeshes.mask(team), Vector3(0.0, 0.09, 0.02), Vector3.ZERO],
				["spine_03", PaintballMeshes.vest(team), Vector3(0.0, 0.05, 0.0), Vector3.ZERO]]:
			var b := skel.find_bone(str(pair[0]))
			if b < 0:
				(pair[1] as Node).free()
				continue
			var ba := BoneAttachment3D.new()
			ba.bone_name = str(pair[0])
			skel.add_child(ba)
			var g: Node3D = pair[1]
			ba.add_child(g)
			g.position = pair[2]
			g.rotation = pair[3]
	return root


func _net_texture() -> Texture2D:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			img.set_pixel(x, y, Color(1, 1, 1, 1.0 if (x < 2 or y < 2) else 0.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

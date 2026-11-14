extends Node
# Wave 4, Task 5: the mountain wolf packs at night and Sói đầu đàn in Hang
# Dơi. This node runs the packs' shared brain (game/mountain/Wolf.gd does
# each wolf's moves), spawns them through Enemies.spawn(), and owns the
# alpha's life: its spawn in the big chamber, its rewards, and the 3 real
# day wait before it is back (saved as SaveGame v2 key "wolves").
# Hooked into SceneRebuilder.gd only through its `_wolf_*` functions.
# Plan 6 S8: when the story "Sói đầu đàn" is done (profile/unlocks has
# "story_soi_dau_dan") the alpha is the child's friend: the cave no longer has a
# guardian, and out on the mountain a friendly WolfAlpha shows itself now and then
# (`friend`, see _friend_tick): it never attacks, trots ahead along the footpath
# as a guide and otherwise follows from afar. The flag is read from the saved
# core state, never kept in a node.

const Rules = preload("res://game/life/WolfRules.gd")
const Items = preload("res://game/life/shops/Items.gd")

const DEN_TRAIL_FRACTIONS := [0.34, 0.7] # along the footpath, one den each
const SPAWN_NEAR := 80.0 # m: a den wakes when the player comes this close
const SPAWN_FAR_MIN := 20.0 # ...but not right on top of the player
const DESPAWN_FAR := 120.0
const ALPHA_WAKE := 45.0 # m from the chamber
const REWARDS := {"nanh_soi": 1} # plan 5 P2: it retreats, leaving a broken fang
const FRIEND_UNLOCK := "story_soi_dau_dan" # StoryActions unlocks story_<id> when a story is done
const FRIEND_SLOT_MIN := 40.0 # game minutes: the friend is out, or not, for a whole slot at a time
const FRIEND_SHARE := 45 # % of the slots it shows itself in
const FRIEND_NEAR := 30.0 # m: where it appears from the player (30-44)
const FRIEND_GONE := 60.0 # m: a friend that has walked this far off is put away
const FRIEND_GUIDE_ON := 26.0 # m: the player is on the footpath when this close to it
const FRIEND_AHEAD := 12 # trail samples (2 m each) it stands ahead of the player
const FRIEND_FOLLOW := 16.0 # m: how far off it keeps when it just follows

var game
var enemies
var dens: Array = [] # Vector3 on the mountain ground
var packs: Array = [] # Dictionary records, see _new_pack()
var alpha = null
var alpha_home := Vector3.ZERO
var alpha_defeated_unix := -1.0
var friendly := false # the story is done: the alpha is a friend (see refresh_friendly)
var friend = null # the friendly WolfAlpha on the mountain, or null
var friend_visits := 0 # times it has shown itself (VerifyGame, captures)
var howls := 0 # pack howls so far (VerifyGame)
var flees := 0
var _tick := 0.0


func setup(scene) -> void:
	game = scene
	enemies = scene.enemies
	name = "WolfPack"
	_find_dens()
	for i in dens.size():
		packs.append(_new_pack(dens[i], Rules.pack_size(i * 7 + 3), false))
	if game.cave != null:
		alpha_home = game.cave.big_chamber_center()
	if game.combat != null:
		game.combat.enemy_killed.connect(_on_killed)
	scene.add_child(self)


func _new_pack(den: Vector3, size: int, cave: bool) -> Dictionary:
	return {"den": den, "size": size, "wolves": [], "state": "none", "t": 0.0, "orbit": randf() * TAU,
		"turn": 1.0 if randf() < 0.5 else -1.0, "lunger": null, "lunge_cd": 1.5, "front_wait": 0.0,
		"down": 0, "cleared_unix": -1.0, "cave": cave}


# ------------------------------------------------------------------ the friend (plan 6 S8)

# Is the story's unlock in profile/unlocks?
static func friendly_from(unlocks) -> bool:
	return unlocks is Array and FRIEND_UNLOCK in unlocks


# Is `minute` of core day `day` in a slot the friend shows itself in? Fixed by the day and
# the slot, so it is the same after a save and a load.
static func friend_slot_open(day: int, minute: float) -> bool:
	var slot := int(floorf(minute / FRIEND_SLOT_MIN))
	return absi(day * 7919 + slot * 104729 + 13) % 100 < FRIEND_SHARE


# Index of the trail sample nearest to p on the ground plane, or -1 when none is within max_d.
static func nearest_trail_index(trail: Array, p: Vector3, max_d: float) -> int:
	var best := -1
	var bd := max_d
	for i in trail.size():
		var d := Vector2(trail[i].x - p.x, trail[i].z - p.z).length()
		if d < bd:
			bd = d
			best = i
	return best


# Where the guide stands: `ahead` samples along the trail from the player's nearest one.
static func guide_point(trail: Array, p: Vector3, ahead: int) -> Vector3:
	var i := nearest_trail_index(trail, p, FRIEND_GUIDE_ON)
	if i < 0:
		return Vector3.INF
	return trail[mini(i + ahead, trail.size() - 1)]


# Reads the unlock from the saved core state. Also puts a cave guardian that was already
# out of the cave away: it is our friend now.
func refresh_friendly() -> bool:
	var svc = game.get("service") if game != null else null
	if svc != null and svc.get("state") != null:
		friendly = friendly_from(svc.state.get_at("profile/unlocks", []))
	return friendly


func _drop_friend() -> void:
	if friend != null and is_instance_valid(friend):
		enemies.enemies.erase(friend)
		friend.despawn()
	friend = null


func _friend_spot(pp: Vector3) -> Vector3:
	var m = _mountains()
	var g := guide_point(m.trail, pp, FRIEND_AHEAD + 8)
	if g.is_finite() and Vector2(g.x - pp.x, g.z - pp.z).length() > 20.0 and spot_ok(g.x, g.z):
		return Vector3(g.x, m.height(g.x, g.z), g.z)
	for k in 12:
		var a := float(k) * TAU / 12.0 + float(friend_visits) * 0.9
		var r := FRIEND_NEAR + float(k % 4) * 4.0
		var x := pp.x + cos(a) * r
		var z := pp.z + sin(a) * r
		if spot_ok(x, z):
			return Vector3(x, m.height(x, z), z)
	return Vector3.INF


# Once a second: is it out today, where does it stand, does it leave.
func _friend_tick(pp: Vector3, now_day: int) -> void:
	if not refresh_friendly():
		_drop_friend()
		return
	var m = _mountains()
	var on_mountain: bool = m != null and m.ok and m.in_zone(pp.x, pp.z)
	var in_cave: bool = game.cave != null and game.cave.inside(pp, 0.5)
	var out_today: bool = on_mountain and not in_cave and not game.stats.dead and friend_slot_open(now_day, float(game.minute))
	if friend != null and not is_instance_valid(friend):
		friend = null
	if friend == null:
		if not out_today:
			return
		var spot := _friend_spot(pp)
		if not spot.is_finite():
			return
		friend = enemies.spawn("wolf_alpha", spot)
		friend.make_friendly()
		friend.rotation.y = randf() * TAU
		friend_visits += 1
		if friend_visits == 1:
			game._toast("Sói đầu đàn nhìn cậu từ xa, rồi đi trước dẫn đường.", true)
		return
	var d := Vector2(friend.global_position.x - pp.x, friend.global_position.z - pp.z).length()
	if not out_today or not on_mountain:
		friend.friend_leaving = true # its visit is over: it trots off
		var away := Vector3(friend.global_position.x - pp.x, 0.0, friend.global_position.z - pp.z)
		if away.length() < 0.5:
			away = Vector3.RIGHT
		friend.friend_goal = friend.global_position + away.normalized() * 30.0
		if d > FRIEND_GONE or not on_mountain:
			_drop_friend()
		return
	friend.friend_leaving = false
	var goal := guide_point(m.trail, pp, FRIEND_AHEAD)
	if goal.is_finite() and d < 44.0:
		friend.friend_goal = goal
	else:
		var off := Vector3(friend.global_position.x - pp.x, 0.0, friend.global_position.z - pp.z)
		if off.length() < 0.5:
			off = Vector3.RIGHT
		friend.friend_goal = pp + off.normalized() * FRIEND_FOLLOW


func _now() -> float:
	return game.clock.unix() if game.clock != null else Time.get_unix_time_from_system()


# ------------------------------------------------------------------ dens

func _mountains():
	return game.get("mountains")


func spot_ok(x: float, z: float) -> bool:
	var m = _mountains()
	if m == null or not m.ok:
		return false
	return Rules.is_mountain_spawn(x, z, m.height(x, z), m.slope_at(x, z), m.in_zone(x, z))


# One den per fraction of the footpath: the nearest spot 14-34 m off the
# path where the den and a 3 m circle round it are all good wolf ground.
func _find_dens() -> void:
	var m = _mountains()
	if m == null or not m.ok or m.trail.is_empty():
		return
	for frac in DEN_TRAIL_FRACTIONS:
		var i := clampi(int(float(m.trail.size() - 1) * frac), 0, m.trail.size() - 1)
		var c: Vector3 = m.trail[i]
		var found := false
		for rr in range(14, 36, 4):
			for k in 16:
				var a := float(k) * TAU / 16.0 + float(rr) * 0.37
				var x := c.x + cos(a) * float(rr)
				var z := c.z + sin(a) * float(rr)
				if _den_ok(x, z):
					dens.append(Vector3(x, m.height(x, z), z))
					found = true
					break
			if found:
				break


func _den_ok(x: float, z: float) -> bool:
	if not spot_ok(x, z):
		return false
	for k in 6:
		var a := float(k) * TAU / 6.0
		if not spot_ok(x + cos(a) * 3.0, z + sin(a) * 3.0):
			return false
	return true


# ------------------------------------------------------------------ spawning

func spawn_pack(p: Dictionary) -> void:
	p.wolves = []
	p.down = 0
	p.lunger = null
	p.state = "roam"
	p.t = 0.0
	var den: Vector3 = p.den
	for i in int(p.size):
		var a := float(i) * TAU / float(p.size) + 0.4
		var x := den.x + cos(a) * 2.6
		var z := den.z + sin(a) * 2.6
		if not spot_ok(x, z):
			x = den.x
			z = den.z
		var w = enemies.spawn("wolf", Vector3(x, 0.0, z))
		w.pack = p
		w.rotation.y = randf() * TAU
		p.wolves.append(w)


func _despawn_pack(p: Dictionary) -> void:
	for w in p.wolves:
		if is_instance_valid(w) and w.is_alive(): # the dead go with Enemies' own 4 s timer
			enemies.enemies.erase(w)
			w.despawn()
	p.wolves = []
	p.state = "none"


# The alpha's summons become a pack of their own that never flees while
# the alpha stands (they scatter once it falls).
func adopt_summons(leader, wolves: Array) -> void:
	var p: Dictionary = {}
	for q in packs:
		if q.cave and q.state == "hunt":
			p = q
	if p.is_empty():
		p = _new_pack(alpha_home, 0, true)
		p.state = "hunt"
		packs.append(p)
	for w in wolves:
		w.pack = p
		w.set_role("circle")
		p.wolves.append(w)
		p.size = int(p.size) + 1


func alive(p: Dictionary) -> Array:
	return p.wolves.filter(func(w): return is_instance_valid(w) and w.is_alive())


func active_alpha():
	if alpha == null or not is_instance_valid(alpha) or not alpha.is_alive():
		return null
	if game.cave == null or game.player == null or not game.cave.inside(game.player.global_position, 0.5):
		return null
	return alpha


func _on_killed(e) -> void:
	for p in packs:
		if e in p.wolves:
			p.down = int(p.down) + 1
	if e == alpha:
		_alpha_defeated()


func _alpha_defeated() -> void:
	alpha_defeated_unix = _now()
	var got: Array = []
	for id in REWARDS:
		var n: int = game.give_item(id, int(REWARDS[id]), false)
		if n > 0:
			got.append("%d %s" % [n, Items.name_of(id)])
	var line := "Sói đầu đàn đã rút lui vào rừng."
	if not got.is_empty():
		line += " Nó để lại một chiếc nanh gãy."
	if got.size() < REWARDS.size():
		line += " (Túi đầy, không nhặt được nanh.)"
	game._toast(line, true)
	for p in packs:
		if p.cave:
			p.state = "flee"
			p.t = 0.0
	if game.has_method("save_now"):
		game.save_now()


func alpha_back_in() -> float:
	return Rules.alpha_back_in(alpha_defeated_unix, _now())


func to_dict() -> Dictionary:
	return Rules.to_dict(alpha_defeated_unix)


func from_dict(d: Dictionary) -> void:
	alpha_defeated_unix = Rules.defeated_from(d)


# ------------------------------------------------------------------ the brain

func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	if game.realism != null:
		var pl: Vector3 = game.player.global_position
		var d := Vector2(pl.x, pl.z).distance_to(Rules.VILLAGE_CENTRE)
		game.realism.moon_boost = smoothstep(Rules.VILLAGE_CLEAR_R - 30.0, Rules.VILLAGE_CLEAR_R + 30.0, d)
	_tick -= delta
	if _tick <= 0.0:
		_tick = 1.0
		_spawn_tick()
	for p in packs.duplicate():
		_pack_brain(p, delta)


func _spawn_tick() -> void:
	var pp: Vector3 = game.player.global_position
	var now := _now()
	for p in packs:
		if p.cave:
			continue
		var d: float = Vector2(pp.x - p.den.x, pp.z - p.den.z).length()
		if p.state == "none":
			if game.night and Rules.pack_ready(float(p.cleared_unix), now) and d < SPAWN_NEAR and d > SPAWN_FAR_MIN:
				spawn_pack(p)
		elif p.state == "roam" and (not game.night or d > DESPAWN_FAR):
			_despawn_pack(p)
	# the cave's guardian: there day and night unless beaten in the last 3 days
	_friend_tick(pp, game.clock.core_day_index() if game.clock != null else 0)
	if friendly and alpha != null and is_instance_valid(alpha) and (game.cave == null or not game.cave.inside(pp, 0.5)):
		enemies.enemies.erase(alpha) # the guardian is our friend now, not a fight waiting in the cave
		alpha.despawn()
		alpha = null
	if game.cave != null and not friendly and (alpha == null or not is_instance_valid(alpha)):
		alpha = null
		if Rules.alpha_alive_at(alpha_defeated_unix, now) and pp.distance_to(alpha_home) < ALPHA_WAKE:
			alpha = enemies.spawn("wolf_alpha", alpha_home)
			alpha.rotation.y = randf() * TAU


func _pack_brain(p: Dictionary, delta: float) -> void:
	if p.state == "none":
		return
	p.t = float(p.t) + delta
	var live := alive(p)
	var pl: Vector3 = game.player.global_position
	var player_ok: bool = not game.stats.dead
	match p.state:
		"roam":
			if live.is_empty():
				if int(p.down) > 0:
					_cleared(p)
				else:
					p.state = "none" # culled while nobody was near: ready to wake again
				return
			for w in live:
				if w.alerted and player_ok:
					_start_howl(p, live)
					return
		"howl":
			if float(p.t) >= Rules.HOWL_S:
				p.state = "hunt"
				p.t = 0.0
				p.lunge_cd = randf_range(0.6, 1.4)
				for w in live:
					w.set_role("circle")
		"hunt":
			if not p.cave and Rules.should_flee(int(p.size), int(p.down)):
				p.state = "flee"
				p.t = 0.0
				flees += 1
				if not live.is_empty():
					game._toast("Bầy sói mất nửa đàn, cụp đuôi bỏ chạy!", true)
				return
			if live.is_empty():
				_cleared(p)
				return
			var far := true
			for w in live:
				if w.global_position.distance_to(pl) < Rules.ESCAPE:
					far = false
			# the wolves never follow the player down into the village
			var home_safe: bool = not p.cave and Vector2(pl.x, pl.z).distance_to(Rules.VILLAGE_CENTRE) < Rules.VILLAGE_CLEAR_R - 10.0
			if not player_ok or far or home_safe:
				p.state = "roam"
				for w in live:
					w.alerted = false
					w.set_role("roam")
				if p.cave:
					_despawn_pack(p)
					packs.erase(p)
				return
			_ring(p, live, pl, delta)
		"flee":
			for w in live:
				if w.role != "flee":
					w.set_role("flee")
				w.flee_from = pl
				var gone: bool = w.global_position.distance_to(pl) > 40.0 or float(p.t) > 12.0 or (p.cave and float(p.t) > 2.5)
				if gone:
					enemies.enemies.erase(w)
					p.wolves.erase(w)
					w.despawn()
			if alive(p).is_empty():
				_cleared(p)


func _start_howl(p: Dictionary, live: Array) -> void:
	p.state = "howl"
	p.t = 0.0
	howls += 1
	for w in live:
		w.set_role("howl")
	if game.audio != null and not live.is_empty():
		game.audio.play_sfx("wolf_howl", live[0])
	game._toast("Tiếng sói tru vang khắp sườn núi… Bầy sói đang vây lại!", true)


func _cleared(p: Dictionary) -> void:
	p.cleared_unix = _now()
	p.wolves = p.wolves.filter(func(w): return is_instance_valid(w))
	p.state = "none"
	p.lunger = null
	if p.cave:
		packs.erase(p)


# Holds the ring round the player and sends one wolf at a time in from the
# flank; the rest wait on their slots.
func _ring(p: Dictionary, live: Array, pl: Vector3, delta: float) -> void:
	p.orbit = float(p.orbit) + Rules.ORBIT_SPEED * float(p.turn) * delta
	var n := live.size()
	for i in n:
		var w = live[i]
		var s := Rules.slot_point(pl, i, n, float(p.orbit))
		s.y = w.global_position.y
		w.slot_target = s
		if w.role == "roam" or w.role == "howl":
			w.set_role("circle")
	var lunger = p.lunger
	if lunger != null and (not is_instance_valid(lunger) or not lunger.is_alive() or lunger.lunge_done):
		p.lunger = null
		p.lunge_cd = randf_range(1.4, 2.6)
	if p.lunger != null:
		return
	p.lunge_cd = float(p.lunge_cd) - delta
	if float(p.lunge_cd) > 0.0:
		return
	var facing := Vector3(sin(game.heading_angle), 0.0, cos(game.heading_angle))
	var spots: Array = []
	var ready: Array = []
	for w in live:
		spots.append(w.global_position)
		ready.append(w.role == "circle" and w.global_position.distance_to(w.slot_target) < 3.0 and w.global_position.distance_to(pl) < 10.0)
	var pick := Rules.pick_lunger(pl, facing, spots, ready, float(p.front_wait) > 4.0)
	if pick < 0:
		p.front_wait = float(p.front_wait) + delta
		return
	p.front_wait = 0.0
	p.lunger = live[pick]
	live[pick].start_lunge()

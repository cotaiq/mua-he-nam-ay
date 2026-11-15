extends Node
# Spawns and respawns enemies. Where and when comes from data
# (assets/world/enemy_zones.json): the village's dog packs (from 17:00) and
# night ghosts at fixed points, and the outer world's zones round an anchor
# (city strays and pickpockets, beach crabs, paddy snakes...), resolved to
# free spots the first time the player comes near. Plus the bee swarm when
# the bee tree is disturbed and the manor boss when the player enters the
# ruined manor (its arena is the manor's own geometry, MANOR).

const EnemyScript = preload("res://game/Enemy.gd")
const BossScript = preload("res://game/Boss.gd")
const WolfScript = preload("res://game/mountain/Wolf.gd")
const WolfAlphaScript = preload("res://game/mountain/WolfAlpha.gd")
const ThiefScript = preload("res://game/Thief.gd")
const ToiletScript = preload("res://game/meme/Toilet.gd")
const EcologyRules = preload("res://game/core/EcologyRules.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")
const ZONES_PATH := "res://assets/world/enemy_zones.json"
const ZONE_WAKE := 260.0 # m: an anchored zone picks its spots once the player is this close
const SPAWN_NEAR := 70.0 # enemies appear while the player is within this...
const SPAWN_MIN := 12.0 # ...but not right under their nose
const MANOR := Vector3(57.0, 0.0, -92.0) # ground floor room (Manor.ground(): a real floor at ref_y 0)
const RESPAWN_MINUTES := 180.0
const WISP_RESPAWN_MINUTES := 720.0 # a wisp comes back half a game day later
const WISP_NEAR := 70.0 # wisps exist while the player is this close...
const WISP_FAR := 90.0 # ...and are put away (keeping their slot) past this

var game
var combat
var enemies: Array = []
var slots: Array = []
var boss_defeated := false
var boss: Node = null
var swarm_cool := 0.0
var _tick := 0.0
var _far_time: Dictionary = {}
var zones: Array = [] # enemy_zones.json entries; anchored ones get "resolved" once placed


func setup(scene, combat_ref) -> void:
	game = scene
	combat = combat_ref
	name = "Enemies"
	_load_zones()
	spawn_manor_wisps(manor_wisp_points())
	combat.enemy_killed.connect(_on_killed)
	_warm_visuals()


# The beach crabs and paddy snakes are built in code with materials of their
# own: made once here, so their shaders compile during the load and not on
# the first spawn at the beach (a 200 ms frame).
func _warm_visuals() -> void:
	var EV = preload("res://game/EnemyVisuals.gd")
	for v: Node in [EV.crab(), EV.snake()]:
		v.free()
	# and the bodies loaded on demand in play stay loaded (SceneCache): the
	# dancing toilets, Chú Camera and the police officers
	var SC = preload("res://game/SceneCache.gd")
	SC.get_scene("res://assets/characters/meme/toilet.glb")
	for a in preload("res://game/life/village/Police.gd").ADULTS:
		SC.get_scene("res://assets/models/%s.glb" % a)


# ------------------------------------------------------------ manor wisps
# The Hồn ma wisps haunting the ruined manor ("nhà hoang"). All of their
# placement lives here: to move them (e.g. after the manor interior is
# rebuilt) change manor_wisp_points() or call spawn_manor_wisps() with new
# points. Each point is Vector3(x, storey_floor_y, z); storey 0 is the
# ground floor. They used to be 17 decorative ghosts the player could not hit.
static func manor_wisp_points() -> Array:
	var pts: Array = []
	for i in 5:
		var fy := i * 3.0
		pts.append(Vector3(56.6, fy, -92.4))
		pts.append(Vector3(65.3, fy, -85.8))
		pts.append(Vector3(56.6, fy, -85.8) if i % 2 else Vector3(65.3, fy, -92.4))
	pts.append(Vector3(63.0, 15.0, -90.5))
	pts.append(Vector3(49.0, 0.0, -89.5))
	return pts


func spawn_manor_wisps(points: Array) -> void:
	for s in slots.duplicate():
		if s.type == "wisp":
			if s.enemy != null and is_instance_valid(s.enemy):
				enemies.erase(s.enemy)
				s.enemy.despawn()
			slots.erase(s)
	for pt in points:
		slots.append({"type": "wisp", "pos": pt, "enemy": null, "ready_at": -1.0})


func wisps() -> Array:
	var out: Array = []
	for s in slots:
		if s.type == "wisp" and s.enemy != null and is_instance_valid(s.enemy):
			out.append(s.enemy)
	return out


func _spawn_wisp(s: Dictionary) -> Node:
	var e := spawn("wisp", s.pos)
	e.floor_ref = float(s.pos.y)
	e.global_position.y = float(s.pos.y) + 0.95
	return e


func spawn(type_id: String, pos: Vector3) -> Node:
	var t0 := Time.get_ticks_usec()
	var e = BossScript.new() if type_id == "boss" else (ThiefScript.new() if type_id in ["thief", "ghost_crook"] else EnemyScript.new())
	var ref_y := pos.y + 1.0 if type_id.begins_with("wolf") or type_id == "boss" else 0.0
	var ground: float = game._ground_height(pos.x, pos.z, ref_y) # boss: its own storey (Manor.ground), not the ground floor; wolves: the cave floor, not the mountain above it
	if type_id.begins_with("wolf"): # wave 4 Task 5: mountain wolves and Sói đầu đàn
		e = (WolfAlphaScript if type_id == "wolf_alpha" else WolfScript).new()
	elif type_id == "toilet":
		e = ToiletScript.new()
	e.setup(game, combat, type_id, Vector3(pos.x, maxf(pos.y, ground), pos.z))
	e.spawner = self
	if type_id == "boss": # so its own _ground_y keeps resolving to this storey, not the ground floor
		e.floor_ref = pos.y
	enemies.append(e)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	if ms > 30.0:
		print("ENEMIES slow spawn: %s took %.0f ms" % [type_id, ms])
	return e


func spawn_swarm(pos: Vector3) -> void:
	if swarm_cool > 0.0:
		return
	swarm_cool = 30.0
	spawn("swarm", pos + Vector3(0.0, 1.5, 0.0))
	game._toast("Tổ ong vỡ! Chạy mau hoặc dùng chưởng!", true)
	# W1.13: the broken hive is an album sight (spec §2.2-7).
	AlbumActions.note(game, "con_trung", "ong_vo_to", "cây ong")


func active_boss() -> Node:
	if boss != null and is_instance_valid(boss) and boss.is_alive():
		return boss
	# wave 4 Task 5: Sói đầu đàn gets the same HUD bar while the player is in its cave
	var wolves = game.get("wolf_pack")
	return wolves.active_alpha() if wolves != null else null


func reset_near(pos: Vector3, radius: float) -> void:
	for e in enemies:
		if is_instance_valid(e) and e.global_position.distance_to(pos) < radius:
			e.reset_to_home()


func _on_killed(e) -> void:
	for s in slots:
		if s.enemy == e:
			var wait: float = WISP_RESPAWN_MINUTES if s.type == "wisp" else RESPAWN_MINUTES
			if String(s.get("zone", "")) != "":
				wait = EcologyRules.respawn_minutes(wait, int(zone_state(String(s.zone)).pop))
			s.ready_at = _abs_minute() + wait
			s.enemy = null
	if e == boss:
		boss_defeated = true
		game.skills.grant_scroll("shield")
		game._toast("Oan hồn dinh thự đã được giải thoát! Nhận bí kíp Khiên khí.", true)
		if game.has_method("save_now"):
			game.save_now()
	get_tree().create_timer(4.0).timeout.connect(func():
		enemies.erase(e)
		if is_instance_valid(e):
			e.despawn())


var _day := 0
var _last_minute := 0.0

# A zone animal knows its zone (the world remembers what happens to it:
# WorldPulse sends world_subdue) and how wary the zone is.
func _mark(s: Dictionary) -> void:
	var e = s.enemy
	if e == null or String(s.get("zone", "")) == "":
		return
	e.set("zone", String(s.zone))
	e.set("wary", float(zone_state(String(s.zone)).wary) / 1000.0)


func _abs_minute() -> float:
	return float(_day) * 1440.0 + game.minute


func _process(delta: float) -> void:
	if game == null or game.player == null:
		return
	if game.minute < _last_minute:
		_day += 1
	_last_minute = game.minute
	swarm_cool = maxf(0.0, swarm_cool - delta)
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 1.0
	var p: Vector3 = game.player.global_position
	var dusk: bool = game.night or game.minute >= 1020.0
	_resolve_zones(p)
	# a paintball match in the manor's field: no wisps, strays or the boss there
	var pb = game.get("paintball_arena")
	var field_on: bool = pb != null and pb.has_method("running") and pb.running() != ""
	for s in slots:
		if field_on and pb.inside(Vector3(s.pos.x, 0.0, s.pos.z)):
			if s.enemy != null and is_instance_valid(s.enemy):
				enemies.erase(s.enemy)
				s.enemy.despawn()
			s.enemy = null
			continue
		if s.type == "wisp":
			_tick_wisp_slot(s, p)
			continue
		var want := _wanted(String(s.get("when", "night")), dusk)
		var alive: bool = s.enemy != null and is_instance_valid(s.enemy)
		var pd := Vector2(p.x - s.pos.x, p.z - s.pos.z).length()
		if want and not alive and _abs_minute() >= s.ready_at and pd < SPAWN_NEAR and pd > SPAWN_MIN and _slot_open(s):
			s.enemy = spawn(s.type, s.pos)
			_mark(s)
		elif alive and (not want or pd > SPAWN_NEAR * 2.0) and _calm(s.enemy): # not after the child; out of its hours or far away: put back (slot kept)
			enemies.erase(s.enemy)
			s.enemy.despawn()
			s.enemy = null
	if not boss_defeated and not field_on and (boss == null or not is_instance_valid(boss) or not boss.is_alive()) and p.distance_to(MANOR) < 22.0 and _boss_allowed():
		boss = spawn("boss", MANOR)
		game._toast("Không khí lạnh buốt… Oan hồn dinh thự xuất hiện!", true)
	_cull_unslotted(p)


# The manor's boss is the fight of the legend "Ánh đèn trong dinh thự hoang": while that legend
# is on and has not reached the fight, the manor (Manor.boss_allowed) keeps it away.
func _boss_allowed() -> bool:
	var m = game.get("manor")
	return m == null or not m.has_method("boss_allowed") or bool(m.boss_allowed())


func _tick_wisp_slot(s: Dictionary, p: Vector3) -> void:
	var alive: bool = s.enemy != null and is_instance_valid(s.enemy)
	var d: float = p.distance_to(s.pos)
	if not alive and d < WISP_NEAR and _abs_minute() >= s.ready_at:
		s.enemy = _spawn_wisp(s)
	elif alive and d > WISP_FAR and _calm(s.enemy):
		enemies.erase(s.enemy)
		s.enemy.despawn()
		s.enemy = null


# Boss summons and bee swarms aren't tracked by a fixed slot, so they need
# their own cleanup: drop them once they've drifted far away and gone idle,
# or once a swarm has buzzed around long enough.
func _cull_unslotted(player_pos: Vector3) -> void:
	var slotted := {}
	for s in slots:
		if s.enemy != null:
			slotted[s.enemy] = true
	for e in enemies.duplicate():
		if not is_instance_valid(e) or not e.is_alive() or e in slotted or e == boss or e.has_method("is_guardian"):
			continue # the bosses (and Sói đầu đàn) keep their HP while the player is away
		if e.kind == "swarm" and e.age > 45.0:
			_far_time.erase(e)
			enemies.erase(e)
			e.despawn()
			continue
		var far: bool = _calm(e) and player_pos.distance_to(e.global_position) > 60.0
		if far:
			var t: float = float(_far_time.get(e, 0.0)) + 1.0
			_far_time[e] = t
			if t > 10.0:
				_far_time.erase(e)
				enemies.erase(e)
				e.despawn()
		else:
			_far_time.erase(e)


# ------------------------------------------------------------ zones
func _load_zones() -> void:
	var f := FileAccess.open(ZONES_PATH, FileAccess.READ)
	if f == null:
		push_warning("Enemies: no %s" % ZONES_PATH)
		return
	var d = JSON.parse_string(f.get_as_text())
	if not (d is Dictionary):
		push_warning("Enemies: bad %s" % ZONES_PATH)
		return
	for z in d.get("zones", []):
		if not (z is Dictionary) or not preload("res://game/EnemyTypes.gd").DATA.has(String(z.get("type", ""))):
			continue
		var zone: Dictionary = (z as Dictionary).duplicate(true)
		zones.append(zone)
		zone["base"] = int(zone.get("count", 1)) * (maxi(1, (zone.points as Array).size()) if zone.get("points") is Array else 1)
		if zone.has("points"): # fixed points: slots right away
			var zr := RandomNumberGenerator.new()
			zr.seed = hash(String(zone.id))
			var spread := float(zone.get("spread", 0.0))
			for pt in zone.points:
				for i in int(zone.get("count", 1)):
					var off := Vector3(zr.randf_range(-spread, spread), 0.0, zr.randf_range(-spread, spread))
					_add_slot(zone, Vector3(float(pt[0]), 0.0, float(pt[1])) + off)
			# room for an overfilled zone (EcologyRules.capacity): the extra slots round the same points
			var pts: Array = zone.points
			var extra := EcologyRules.capacity(int(zone.base)) - int(zone.base)
			for i in extra:
				var pt: Array = pts[i % pts.size()]
				var off := Vector3(zr.randf_range(-spread, spread), 0.0, zr.randf_range(-spread, spread))
				_add_slot(zone, Vector3(float(pt[0]), 0.0, float(pt[1])) + off)
			zone["resolved"] = true


func _add_slot(zone: Dictionary, pos: Vector3) -> void:
	var idx := int(zone.get("_slots", 0))
	zone["_slots"] = idx + 1
	slots.append({"type": String(zone.type), "pos": pos, "enemy": null, "ready_at": -1.0, "when": String(zone.get("when", "night")),
		"zone": String(zone.id), "idx": idx, "base": int(zone.get("base", zone.get("count", 1)))})


# The zone's remembered state (EcologyRules: pop, wary), from the gameplay state.
func zone_state(zone_id: String) -> Dictionary:
	var core = game.get("core")
	var w = core.get_at("world", {}) if core != null else {}
	return EcologyRules.state_of(w if w is Dictionary else {}, zone_id)


# Not after the child: patrolling, or looking into a noise / keeping off /
# running away without the child in sight (Enemy's mind states). Such an
# enemy may be put back when its hours end or the child is far; one that
# sees the child stays.
func _calm(e) -> bool:
	var st := int(e.state)
	if st <= 1: # IDLE or PATROL
		return true
	return st in [EnemyScript.State.INVESTIGATE, EnemyScript.State.HOLD, EnemyScript.State.FLEE] and not bool(e.sees_player)


# May this slot be out now? Only the first allowed(base, pop) slots of a zone
# are: a hunted zone shows fewer animals, one left alone more than authored.
func _slot_open(s: Dictionary) -> bool:
	if String(s.get("zone", "")) == "" or not s.has("idx"):
		return true
	return int(s.idx) < EcologyRules.allowed(int(s.base), int(zone_state(String(s.zone)).pop))


func _wanted(when: String, dusk: bool) -> bool:
	match when:
		"always":
			return true
		"day":
			return not game.night
		"dusk":
			return dusk
	return game.night


func zone_centre(zone: Dictionary) -> Vector2:
	if zone.has("points"):
		var pt: Array = zone.points[0]
		return Vector2(float(pt[0]), float(pt[1]))
	var wt = game.get("world_terrain")
	if wt == null or not wt.ok:
		return Vector2(INF, INF)
	var a = wt.meta.get("spawn_points", {}).get(String(zone.get("anchor", "")))
	if a == null:
		return Vector2(INF, INF)
	var off: Array = zone.get("offset", [0, 0])
	return Vector2(float(a[0]) + float(off[0]), float(a[1]) + float(off[1]))


# Anchored zones pick their spots the first time the player comes within
# ZONE_WAKE m (the world's terrain and lots are loaded by then): seeded
# random points within the radius that suit the placement.
func _resolve_zones(p: Vector3) -> void:
	for zone: Dictionary in zones:
		if zone.get("resolved", false):
			continue
		var c := zone_centre(zone)
		if not c.is_finite() or c.distance_to(Vector2(p.x, p.z)) > ZONE_WAKE:
			continue
		zone["resolved"] = true
		var zr := RandomNumberGenerator.new()
		zr.seed = hash(String(zone.id))
		var r := float(zone.get("radius", 20.0))
		var want := EcologyRules.capacity(int(zone.get("count", 1))) # the first `count` are the authored spots; the rest only fill an overrun zone
		var placed := 0
		for attempt in 80:
			if placed >= want:
				break
			var a := zr.randf() * TAU
			var d := sqrt(zr.randf()) * r
			var q := c + Vector2(cos(a), sin(a)) * d
			if _spot_ok(q, String(zone.get("placement", "land"))):
				_add_slot(zone, Vector3(q.x, 0.0, q.y))
				placed += 1


func _spot_ok(q: Vector2, placement: String) -> bool:
	var wt = game.world_terrain
	if wt == null or not wt.ok or not wt.covers(q.x, q.y):
		return false
	var h: float = wt.height(q.x, q.y)
	var sea: float = wt.sea_level
	if placement == "shore":
		if h < sea + 0.25 or h > sea + 1.8:
			return false
	elif h < sea + 0.5:
		return false
	# not on a steep bank, not inside a house lot, not on a registered prop
	if absf(wt.height(q.x + 1.5, q.y) - h) > 1.0 or absf(wt.height(q.x, q.y + 1.5) - h) > 1.0:
		return false
	if _in_lot(q):
		return false
	var town = game.get("world_town")
	if town != null and town.has_method("blocked") and town.blocked(q.x, q.y, 0.8):
		return false
	return true


func _in_lot(q: Vector2) -> bool:
	var lots: Array = game.world_terrain.meta.get("lots", [])
	for l in lots:
		var dx := q.x - float(l.x)
		var dz := q.y - float(l.z)
		var half := maxf(float(l.w), float(l.d)) * 0.5 + 2.0
		if absf(dx) > half or absf(dz) > half:
			continue
		var yaw := float(l.yaw)
		var u := dx * cos(yaw) - dz * sin(yaw)
		var v := dx * sin(yaw) + dz * cos(yaw)
		if absf(u) < float(l.w) * 0.5 + 1.0 and absf(v) < float(l.d) * 0.5 + 1.0:
			return true
	return false

extends Node3D
# Plan 5 P3 (playful combat): tying up a dazed crook and the police who lead
# it away. E next to a crook in state STUNNED (Enemy.stun, outcome "arrest")
# ties it (Enemy.tie); a police officer then walks in from behind the crook
# (seen from the camera), thanks the player, and the two walk off together and
# fade out. Only then does the crook count as gone (Enemy.release_arrested)
# and the bounty is paid through the service (CombatActions arrest_reward).
# Interactable: register_interactable(police) -> prompt() / interact().
#
# Plan 5b V2: when a road lies within 60 m of the crook the officer arrives on
# a Minsk motorbike (game/combat_fx/Minsk.gd, driven along RoadPath.route_to
# in the right-hand lane) and parks on the right-hand edge of the road, facing
# the travel direction. Stages: ride_in (on the bike) -> walk_in (the old
# walk, from the bike) -> talk ("Cảm ơn cháu!", handcuffs go on) -> return
# (both walk back to the bike) -> ride_out (the crook on the pillion, the
# bike drives on 80 m along the road) -> fade. No road within 60 m (cave,
# summit, forest): the old walk-in / lead / fade, unchanged.

const Enemy = preload("res://game/Enemy.gd")
const SubdueRules = preload("res://game/core/SubdueRules.gd")
const RoadPath = preload("res://game/combat_fx/RoadPath.gd")
const Minsk = preload("res://game/combat_fx/Minsk.gd")

const ADULTS := ["00003_Person_003", "00007_Person_007", "00009_Person_009", "00028_Person_039"]
const OUTFIT := {"shirt": Color(0.36, 0.42, 0.24), "sleeve": 1, "pants": Color(0.16, 0.18, 0.14), "pants_len": 1, "scarf": false, "female": false, "soft": true, "npc": "police"}
const WALK_SPEED := 2.2 # m/s
const NEAR := 1.2 # m: where the officer stops next to the crook
const TALK_TIME := 1.5 # s of "Cảm ơn cháu!"
const LEAD_DIST := 14.0 # m the two walk off
const FADE_TIME := 0.8
const GIVE_UP := 25.0 # s: stuck on the way, the officer is put next to the crook
const BANK_REACH := 4.0 # m: within this of a crook in the water the officer stops at the bank
const CAVE_DIST := 6.0 # m: in a cave the officer comes from close by

const RIDE_SPEED := 9.0 # m/s the Minsk cruises at
const PARK_SHIFT := 1.0 # m the bike is pulled over to the right of its lane
const EXIT_DIST := 80.0 # m the bike drives on before it fades
const EXIT_PATH := 100.0 # m of road planned (the bike is still moving when it fades)
const PARK_GAP := 3.0 # m: two parked bikes are at least this far apart
const MIN_AHEAD := 20.0 # m of road needed ahead of the parked bike to ride on; less: U-turn
const TURN_R := 2.1 # m radius of the U-turn (half the road width plus the shoulder)
const RETURN_LIMIT := 60.0 # s: walking back to the bike is cut short after this
const BOARD_POINT := Vector3(0.9, 0.0, -0.62) # where the crook climbs on, in bike space (its left, level with the pillion)
const DISMOUNT_POINT := Vector3(0.8, 0.0, -0.1) # where the officer steps off, in bike space

# The seated poses: the rig root's offset from the bike's Rider / Pillion marker
# (the seat top), by clip. Not floating, not sunk into the saddle.
const SEAT_ROOT := {"Driving": Vector3(0.0, -0.46, 0.0), "Sitting_Idle": Vector3(0.0, -0.44, -0.02), "Idle": Vector3(0.0, -0.30, 0.0)}

enum Stage { ARRIVE, TALK, LEAD, FADE, RIDE_IN, RETURN, RIDE_OUT }
const STAGE_NAMES := {Stage.ARRIVE: "walk_in", Stage.TALK: "talk", Stage.LEAD: "lead", Stage.FADE: "fade",
		Stage.RIDE_IN: "ride_in", Stage.RETURN: "return", Stage.RIDE_OUT: "ride_out"}

var game
var _jobs: Array = [] # {enemy, cop, rig, stage, t, from, dir, crook_from, bike?}
var _road: RoadPath = null


func setup(g) -> Node3D:
	game = g
	name = "Police"
	process_priority = 50 # after the bike's own _process, so the riders follow its final pose
	return self


# A job's stage as text (ride_in, walk_in, talk, return, ride_out, lead, fade).
func stage_name(job: Dictionary) -> String:
	return str(STAGE_NAMES.get(int(job.stage), "?"))


func _roads() -> RoadPath:
	if _road == null:
		_road = RoadPath.new().setup(game)
	return _road


# ------------------------------------------------------------ transforms
# Read through the parent chain so the same code works in a tree and (unit
# tests) out of one.

static func _global_xf(node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


func _gpos(node: Node) -> Vector3:
	if node.is_inside_tree():
		return (node as Node3D).global_position
	return _global_xf(node).origin


func _set_gpos(node: Node3D, p: Vector3) -> void:
	if node.is_inside_tree():
		node.global_position = p
	else:
		node.position = p


func _set_xf(node: Node3D, xf: Transform3D) -> void:
	if node.is_inside_tree():
		node.global_transform = xf
	else:
		node.transform = xf


# ------------------------------------------------------------ pure rules

# The crook is tied only while it is dazed.
static func should_dispatch(state_name: String) -> bool:
	return state_name == "STUNNED"


# Where the officer appears: `dist` m from the crook, on the line from the
# camera through the crook (so behind the crook as the player sees it), at
# the crook's height (the caller puts it on the ground).
static func arrival_point(crook: Vector3, cam: Vector3, dist := 22.0) -> Vector3:
	var away := Vector3(crook.x - cam.x, 0.0, crook.z - cam.z)
	if away.length() < 0.01:
		away = Vector3(0.0, 0.0, -1.0)
	away = away.normalized()
	return Vector3(crook.x + away.x * dist, crook.y, crook.z + away.z * dist)


# ------------------------------------------------------------ interactable

func _player_pos() -> Vector3:
	return _gpos(game.player) if game.player != null else Vector3.ZERO


# The nearest dazed crook within tying range, or null.
func _tie_target():
	if game == null or game.player == null or game.enemies == null:
		return null
	var pp := _player_pos()
	var best = null
	var best_d := SubdueRules.TIE_RANGE
	for e in game.enemies.enemies:
		if not is_instance_valid(e) or str(e.get("outcome")) != "arrest":
			continue
		if not should_dispatch(Enemy.State.keys()[int(e.state)]):
			continue
		var rel: Vector3 = _gpos(e) - pp
		var d := Vector2(rel.x, rel.z).length()
		if d < best_d and absf(rel.y) < 2.0:
			best_d = d
			best = e
	return best


# Ties with Givers (both 10): registered first, the arrest is offered first.
func priority() -> int:
	return 10


func prompt() -> String:
	return "E · Trói lại" if _tie_target() != null else ""


func interact() -> bool:
	var e = _tie_target()
	if e == null:
		return false
	arrest(e)
	return true


# The one arrest path (E next to a dazed crook, and Định thân pháp): tie it, say
# so, and send the officer. A crook already being led away is not sent for twice.
# Plan 4b final fix (C2): Định thân pháp used to tie and stop there.
func arrest(e) -> void:
	e.tie()
	game._toast("Đã trói! Công an đang tới.")
	if has_job_for(e):
		return
	dispatch(e)


func has_job_for(enemy) -> bool:
	for job in _jobs:
		if job.get("enemy") == enemy:
			return true
	return false


# ------------------------------------------------------------ the officer

func _in_cave(p: Vector3) -> bool:
	for key in ["cave", "secret_cave"]:
		var c = game.get(key)
		if c != null and c.has_method("inside") and c.inside(p):
			return true
	return false


func _ground(p: Vector3, ref_y: float) -> float:
	return game._ground_height(p.x, p.z, ref_y)


# Plan 5b final fix: water. A crook thrown into a pond or canal by the finisher
# sits in the water; the officer and the bike never go in.
func _wet(p: Vector3) -> bool:
	var dr = game.get("valley_dressing")
	return dr != null and dr.has_method("is_water") and bool(dr.is_water(p.x, p.z))


# The first dry point walking from `p` along `dir` (flat), at most `far` m; `p`
# itself when it is dry, the last point tried when none is.
func _bank_point(p: Vector3, dir: Vector3, far := 30.0) -> Vector3:
	var d := _flat(dir)
	if d.length() < 0.001 or not _wet(p):
		return p
	d = d.normalized()
	var q := p
	var s := 0.5
	while s <= far:
		q = p + d * s
		if not _wet(q):
			return q
		s += 0.5
	return q


# Moves a person only onto dry ground (the officer trailing the crook).
func _place_dry(node: Node3D, xz: Vector3, ref_y: float) -> void:
	if not _wet(xz):
		_place(node, xz, ref_y)


# The dry point of the arrival route nearest to `crook`, with the way the bike
# faces there ({"pos", "dir"}), or {} when the whole route is wet.
func _dry_route_point(route: PackedVector3Array, crook: Vector3) -> Dictionary:
	var best := -1
	var best_d := 1.0e9
	for i in route.size():
		if _wet(route[i]):
			continue
		var dd := _flat(route[i] - crook).length()
		if dd < best_d:
			best_d = dd
			best = i
	if best < 0:
		return {}
	var dir := Vector3.ZERO
	if best + 1 < route.size():
		dir = _flat(route[best + 1] - route[best])
	elif best > 0:
		dir = _flat(route[best] - route[best - 1])
	return {"pos": route[best], "dir": dir}


# The road to ride in on, ending pulled over on the right-hand edge:
# the route's last two points shifted right (a short pull-in). Empty when the
# crook is in a cave or no road lies within 60 m.
func _park_route(crook: Vector3) -> PackedVector3Array:
	if _in_cave(crook) or _roads().nearest_road(crook).is_empty():
		return PackedVector3Array()
	var route: PackedVector3Array = _roads().route_to(crook, 120.0)
	if route.size() < 2:
		return PackedVector3Array()
	var n := route.size()
	var d := _flat(route[n - 1] - route[n - 2])
	if d.length() < 0.01:
		return PackedVector3Array()
	d = d.normalized()
	var right := Vector3(-d.z, 0.0, d.x) # the right-hand side of the travel direction
	route[n - 1] += right * PARK_SHIFT
	route[n - 2] += right * PARK_SHIFT * 0.5
	# another officer's bike already stands here: stop short of it, along the road
	while route.size() > 3 and _parked_near(route[route.size() - 1]):
		var m := route.size()
		route.resize(m - 1)
		route[m - 2] += right * PARK_SHIFT * 0.5 # (it had half the shift, now it is the end)
	return route


func _parked_near(p: Vector3) -> bool:
	for j in _jobs:
		if j.get("bike") != null and _flat(j.park - p).length() < PARK_GAP:
			return true
	return false


func dispatch(enemy) -> void:
	var crook: Vector3 = _gpos(enemy)
	var park := _park_route(crook)
	if not park.is_empty():
		_dispatch_ride(enemy, park)
		return
	var cam: Vector3 = _gpos(game.camera) if game.camera != null else _player_pos()
	var dist := CAVE_DIST if _in_cave(crook) else 22.0
	var from := arrival_point(crook, cam, dist)
	var ref_y := crook.y + 1.0
	from.y = _ground(from, ref_y)
	var built := _build_cop()
	var cop: Node3D = built.cop
	game.scene_root.add_child(cop)
	_set_gpos(cop, from)
	var to := Vector3(crook.x - from.x, 0.0, crook.z - from.z)
	cop.rotation.y = atan2(to.x, to.z)
	_jobs.append({"enemy": enemy, "cop": cop, "rig": built.rig, "stage": Stage.ARRIVE, "t": 0.0,
			"from": from, "dir": Vector3.ZERO, "crook_from": crook, "ref_y": ref_y, "prev": from})


# The officer on the Minsk: the bike drives the route and stops at its end, the
# officer sits on the Rider seat until then.
func _dispatch_ride(enemy, park: PackedVector3Array) -> void:
	var crook: Vector3 = _gpos(enemy)
	var bike: Node3D = Minsk.new().setup(game)
	game.scene_root.add_child(bike)
	bike.build()
	var built := _build_cop()
	var cop: Node3D = built.cop
	game.scene_root.add_child(cop)
	var ref_y := crook.y + 1.0
	var job := {"enemy": enemy, "cop": cop, "rig": built.rig, "stage": Stage.RIDE_IN, "t": 0.0,
			"from": park[0], "dir": Vector3.ZERO, "crook_from": crook, "ref_y": ref_y, "prev": park[0],
			"bike": bike, "park": park[park.size() - 1], "cuffs": [], "arrive_route": park,
			"rider_seat": bike.find_child("Rider", true, false), "pillion_seat": bike.find_child("Pillion", true, false),
			"cop_clip": _ride_clip(built.rig), "crook_clip": "Idle", "crook_rig": {}, "fade_geo": null}
	_jobs.append(job)
	bike.hold_footprint = true # parked, it still blocks its lane for the traffic
	bike.drive(park, RIDE_SPEED)
	_seat_pose(job.cop_clip, cop, job.rider_seat)
	_play(job.rig, job.cop_clip)


# The clip the rider and the pillion sit in: the seated driving clip, else the
# sitting one, else a plain Idle (crouched by SEAT_ROOT).
func _ride_clip(rig: Dictionary) -> String:
	var pl = rig.get("anim")
	for clip in ["Driving", "Sitting_Idle"]:
		if pl is AnimationPlayer and (pl as AnimationPlayer).has_animation(clip):
			return clip
	return "Idle"


# Puts `person` on the bike seat marker (with the seat root offset for the
# clip it plays; marker and clip are looked up once per job) so it rides in the
# bike frame, lean and slope included.
func _seat_pose(clip: String, person: Node3D, marker) -> void:
	if marker == null:
		return
	var drop: Vector3 = SEAT_ROOT[clip]
	_set_xf(person, _global_xf(marker as Node3D) * Transform3D(Basis.IDENTITY, drop))


func _build_cop() -> Dictionary:
	var cop := Node3D.new()
	cop.name = "Police officer"
	var rig := {}
	var path := "res://assets/models/%s.glb" % ADULTS[randi() % ADULTS.size()]
	if ResourceLoader.exists(path):
		var visual := preload("res://game/SceneCache.gd").get_scene(path).instantiate() as Node3D
		cop.add_child(visual)
		if game.realism != null and game.realism.characters != null:
			var legs: Array = visual.find_children("*Leg_L", "Node3D", true, false)
			if not legs.is_empty():
				var body := legs[0].get_parent() as Node3D
				rig = game.realism.characters.build(body, false, 700 + randi() % 100, OUTFIT.duplicate())
				body.set_meta("retargeted", true)
				_add_cap(rig)
	if rig.is_empty(): # no model: a plain marker so the walk still reads
		var mi := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.25
		cap.height = 1.7
		mi.mesh = cap
		var m := StandardMaterial3D.new()
		m.albedo_color = OUTFIT.shirt
		mi.material_override = m
		mi.position.y = 0.85
		cop.add_child(mi)
	return {"cop": cop, "rig": rig}


# A simple olive peaked cap with a red band on the Head bone (skipped when the
# rig has no skeleton).
func _add_cap(rig: Dictionary) -> void:
	var model: Node3D = rig.get("model")
	if model == null:
		return
	var skels := model.find_children("", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	var skeleton := skels[0] as Skeleton3D
	var idx := skeleton.find_bone("Head")
	if idx < 0:
		return
	for old_holder in skeleton.find_children("", "BoneAttachment3D", false, false):
		if (old_holder as BoneAttachment3D).bone_name == "Head": # the model's own nón lá
			for hat in old_holder.find_children("", "MeshInstance3D", true, false):
				hat.visible = false
	var s: float = maxf(float(rig.get("scale", 1.0)), 0.001) # skeleton unit -> metres
	var attach := BoneAttachment3D.new()
	attach.bone_name = "Head"
	skeleton.add_child(attach)
	var holder := Node3D.new()
	attach.add_child(holder)
	var rest := skeleton.get_bone_global_rest(idx)
	holder.transform = rest.affine_inverse() * Transform3D(Basis.IDENTITY, rest.origin + Vector3(0.0, 0.19 / s, 0.01 / s))
	var metres := Node3D.new() # children below are in metres
	metres.scale = Vector3.ONE / s
	holder.add_child(metres)
	var olive := StandardMaterial3D.new()
	olive.albedo_color = Color(0.30, 0.36, 0.18)
	olive.roughness = 0.9
	var red := StandardMaterial3D.new()
	red.albedo_color = Color(0.75, 0.1, 0.1)
	red.roughness = 0.8
	var crown := CylinderMesh.new()
	crown.top_radius = 0.1
	crown.bottom_radius = 0.108
	crown.height = 0.08
	var a := MeshInstance3D.new()
	a.mesh = crown
	a.material_override = olive
	a.position = Vector3(0.0, 0.05, 0.0)
	metres.add_child(a)
	var band := CylinderMesh.new()
	band.top_radius = 0.11
	band.bottom_radius = 0.11
	band.height = 0.025
	var b := MeshInstance3D.new()
	b.mesh = band
	b.material_override = red
	b.position = Vector3(0.0, 0.0125, 0.0)
	metres.add_child(b)
	var peak := BoxMesh.new()
	peak.size = Vector3(0.14, 0.008, 0.07)
	var c := MeshInstance3D.new()
	c.mesh = peak
	c.material_override = olive
	c.position = Vector3(0.0, 0.02, 0.12)
	metres.add_child(c)


# ------------------------------------------------------------ the walk

func _process(delta: float) -> void:
	for job in _jobs.duplicate():
		if not is_instance_valid(job.enemy):
			_end(job)
			continue
		_step(job, delta)
		if _jobs.has(job) and not job.get("cuffs", []).is_empty():
			_update_links(job)


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _play(rig: Dictionary, clip: String, speed := 1.0) -> void:
	if not rig.is_empty() and game.realism != null and game.realism.characters != null:
		game.realism.characters.play(rig, clip, speed)


func _place(node: Node3D, xz: Vector3, ref_y: float) -> void:
	_set_gpos(node, Vector3(xz.x, _ground(xz, ref_y), xz.z))


func _face(node: Node3D, dir: Vector3) -> void:
	if dir.length() > 0.01:
		node.rotation.y = atan2(dir.x, dir.z)


func _step(job: Dictionary, delta: float) -> void:
	var enemy = job.enemy
	var cop: Node3D = job.cop
	job.t += delta
	var stage: int = job.stage
	var crook_pos: Vector3 = _gpos(enemy)
	var bike = job.get("bike")
	match stage:
		Stage.RIDE_IN:
			_seat_pose(job.cop_clip, cop, job.rider_seat)
			if not bike.is_driving() or job.t >= GIVE_UP:
				if bike.is_driving(): # stuck: the bike is put on the road point nearest the crook (never in water)
					bike.stop()
					var bas := _global_xf(bike).basis
					var side := _flat(bas.x).normalized()
					var at := crook_pos + side * 2.0
					var spot := _dry_route_point(job.arrive_route, crook_pos)
					if not spot.is_empty():
						at = spot.pos
						if spot.dir.length() > 0.01:
							bas = Basis(Vector3.UP, atan2(spot.dir.x, spot.dir.z))
					elif _wet(at):
						at = _bank_point(at, -side)
					_set_xf(bike, Transform3D(bas, Vector3(at.x, _ground(at, job.ref_y), at.z)))
					bike.park() # the footprint moves with it
					job.park = _gpos(bike)
				_dismount(job)
		Stage.RETURN:
			_return_step(job, delta, bike)
		Stage.RIDE_OUT:
			_seat_pose(job.cop_clip, cop, job.rider_seat)
			_seat_pose(job.crook_clip, enemy, job.pillion_seat)
			if _flat(_gpos(bike) - job.park).length() >= EXIT_DIST or not bike.is_driving():
				job.stage = Stage.FADE
				job.t = 0.0
		Stage.ARRIVE:
			var to := _flat(crook_pos - _gpos(cop))
			# a crook in the water: the officer stops at the bank and reaches from there
			var at_bank := false
			if to.length() > NEAR and to.length() <= BANK_REACH and _wet(crook_pos) and not _wet(_gpos(cop)):
				var nxt := _gpos(cop) + to.normalized() * minf(WALK_SPEED * delta, to.length() - NEAR)
				at_bank = _wet(nxt)
			if to.length() <= NEAR or job.t >= GIVE_UP or at_bank:
				if to.length() > NEAR and not at_bank: # stuck: put next to the crook (on the bank if it is in water)
					var back := _flat(job.from - crook_pos).normalized()
					_place(cop, _bank_point(crook_pos + back * NEAR, back), job.ref_y)
				job.stage = Stage.TALK
				job.t = 0.0
				_play(job.rig, "Idle")
				_face(cop, _flat(crook_pos - _gpos(cop)))
				game._toast("Chú công an: Cảm ơn cháu! Để chú lo.")
			else:
				var step := minf(WALK_SPEED * delta, to.length() - NEAR)
				_place(cop, _gpos(cop) + to.normalized() * step, job.ref_y)
				_face(cop, to)
				_play(job.rig, "Walk", WALK_SPEED / 1.3)
		Stage.TALK:
			if bike != null and job.t >= TALK_TIME * 0.5 and job.cuffs.is_empty():
				job.cuffs = _add_cuffs(enemy)
			if job.t >= TALK_TIME:
				var back := _flat(job.from - crook_pos)
				if back.length() < 0.5:
					back = Vector3(0.0, 0.0, 1.0)
				job.dir = back.normalized() # back the way the officer came
				if _wet(crook_pos): # in the water: led out to where the officer stands on the bank first
					var bank := _flat(_gpos(cop))
					job.bank = bank
					if _flat(bank - crook_pos).length() > 0.3:
						job.dir = _flat(bank - crook_pos).normalized()
				job.crook_from = crook_pos
				job.stage = Stage.RETURN if bike != null else Stage.LEAD
				job.t = 0.0
				enemy.set_physics_process(false) # led by hand: no AI, no waking up
				_play(job.rig, "Walk", WALK_SPEED / 1.3)
				_play_crook(enemy, "Walk")
		Stage.LEAD:
			var travelled := minf(job.t * WALK_SPEED, LEAD_DIST)
			var d: Vector3 = job.dir
			var xz: Vector3 = job.crook_from + d * travelled
			_place(enemy, xz, job.ref_y)
			_face(enemy, d)
			# the officer trails behind, slightly to the side
			var side := d.cross(Vector3.UP).normalized() * 0.5
			var want := xz - d * NEAR + side
			var cur := _flat(_gpos(cop))
			var gap := want - cur
			var stride := minf(gap.length(), WALK_SPEED * 1.6 * delta)
			if stride > 0.001:
				_place_dry(cop, cur + gap.normalized() * stride, job.ref_y)
			_face(cop, d)
			_play_crook(enemy, "Walk")
			if travelled >= LEAD_DIST:
				job.stage = Stage.FADE
				job.t = 0.0
		Stage.FADE:
			var k := clampf(job.t / FADE_TIME, 0.0, 1.0)
			if bike != null:
				_seat_pose(job.cop_clip, cop, job.rider_seat)
				_seat_pose(job.crook_clip, enemy, job.pillion_seat)
				if job.fade_geo == null: # the parts to fade, collected once
					job.fade_geo = []
					for n in [bike, cop, enemy]:
						job.fade_geo.append_array(n.find_children("", "GeometryInstance3D", true, false))
				for g in job.fade_geo:
					if is_instance_valid(g):
						(g as GeometryInstance3D).transparency = k
			else:
				_fade(cop, k)
				_fade(enemy, k)
			if k >= 1.0:
				_finish(job)


func _play_crook(enemy, clip: String) -> void:
	var rig = enemy.get("rig")
	if rig is Dictionary:
		_play(rig, clip, WALK_SPEED / 1.3)


func _rig_of(enemy) -> Dictionary:
	var rig = enemy.get("rig")
	return rig if rig is Dictionary else {}


# The bike has stopped by the road: the officer steps off its left side and
# walks to the crook (the walk_in stage, from the bike).
func _dismount(job: Dictionary) -> void:
	var cop: Node3D = job.cop
	var bike: Node3D = job.bike
	var at: Vector3 = _global_xf(bike) * DISMOUNT_POINT
	_place(cop, at, job.ref_y)
	job.from = _flat(at)
	job.stage = Stage.ARRIVE
	job.t = 0.0
	_play(job.rig, "Idle")
	_face(cop, _flat(_gpos(job.enemy) - at))


# Both walk back to the bike: the crook (hands cuffed) leads to the pillion
# side, the officer trails behind. Then both climb on and the bike rides off.
func _return_step(job: Dictionary, delta: float, bike: Node3D) -> void:
	var enemy = job.enemy
	var cop: Node3D = job.cop
	var target: Vector3 = _flat(_global_xf(bike) * BOARD_POINT)
	var pos: Vector3 = _flat(_gpos(enemy))
	if job.get("bank") != null and not job.get("bank_done", false): # out of the water first
		if _wet(pos):
			target = job.bank
		else:
			job.bank_done = true
	var to: Vector3 = target - pos
	var d: Vector3 = to.normalized() if to.length() > 0.01 else job.dir
	if to.length() > 0.15 and job.t < RETURN_LIMIT:
		var step := minf(WALK_SPEED * delta, to.length())
		_place(enemy, pos + d * step, job.ref_y)
		_face(enemy, d)
		var side := d.cross(Vector3.UP).normalized() * 0.5
		var want: Vector3 = _flat(_gpos(enemy)) - d * NEAR + side
		var cur := _flat(_gpos(cop))
		var gap := want - cur
		var stride := minf(gap.length(), WALK_SPEED * 1.6 * delta)
		if stride > 0.001:
			_place_dry(cop, cur + gap.normalized() * stride, job.ref_y)
		_face(cop, d)
		_play_crook(enemy, "Walk")
		return
	# aboard: the officer on the Rider seat, the crook on the pillion, off along the road
	var xf := _global_xf(bike)
	var fwd := _flat(xf.basis.z).normalized()
	job.park = _gpos(bike)
	var path := _exit_path(job, fwd)
	_play(job.rig, job.cop_clip)
	var crig := _rig_of(enemy)
	job.crook_clip = _ride_clip(crig)
	_play(crig, job.crook_clip)
	job.stage = Stage.RIDE_OUT
	job.t = 0.0
	bike.drive(path, RIDE_SPEED)
	_seat_pose(job.cop_clip, cop, job.rider_seat)
	_seat_pose(job.crook_clip, enemy, job.pillion_seat)


# The way out, always on the road: the RoadPath route to a point EXIT_PATH m
# ahead of the parked bike, from the bike own position (it pulls back into its
# lane on the way). When less than MIN_AHEAD m of that road lie ahead (the
# road ends: a pass, a dead end) or the route is another road, the bike makes
# a U-turn on the road and rides back the way it came (the arrival path,
# moved to the other lane).
func _exit_path(job: Dictionary, fwd: Vector3) -> PackedVector3Array:
	var from: Vector3 = job.park
	var far := from + fwd * EXIT_PATH
	var route: PackedVector3Array = _roads().route_to(far, EXIT_PATH + 10.0)
	var best := -1
	var best_d := 1.0e9
	for i in route.size():
		var dd := _flat(route[i] - from).length()
		if dd < best_d:
			best_d = dd
			best = i
	if best >= 0 and best_d < 5.0 and best < route.size() - 2 \
			and _flat(route[route.size() - 1] - route[best]).dot(fwd) > MIN_AHEAD:
		var out := PackedVector3Array([from])
		for i in range(best + 1, route.size()):
			if _flat(route[i] - from).length() > 2.0:
				out.append(route[i])
		if out.size() >= 4:
			return out
	return _uturn_path(job, fwd)


# A half circle across the road (parked on the right edge to the other lane),
# then the arrival route backwards, each point moved to the far side of the
# centreline (the right-hand lane of the new direction).
func _uturn_path(job: Dictionary, fwd: Vector3) -> PackedVector3Array:
	var from: Vector3 = job.park
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var centre := from - right * TURN_R
	var out := PackedVector3Array([from])
	var steps := 8
	for i in range(1, steps + 1):
		var th := PI * float(i) / float(steps)
		var q := centre + right * (TURN_R * cos(th)) + fwd * (TURN_R * sin(th))
		out.append(Vector3(q.x, _ground(q, job.ref_y), q.z))
	var end: Vector3 = out[out.size() - 1]
	var route: PackedVector3Array = job.arrive_route
	var near_i := 0
	var near_d := 1.0e9
	for i in route.size():
		var dd := _flat(route[i] - end).length()
		if dd < near_d:
			near_d = dd
			near_i = i
	for i in range(near_i - 1, -1, -1):
		var p := route[i]
		if _flat(p - end).length() < 2.0:
			continue
		var road: Dictionary = _roads().nearest_road(p, 8.0)
		var q := p
		if not road.is_empty(): # the mirror image across the centreline
			var c: Vector3 = road.point
			q = Vector3(2.0 * c.x - p.x, p.y, 2.0 * c.z - p.z)
		out.append(q)
	return out


# Two small silver cuffs (tori) on the crook wrists: on the hand bones when
# its rig has them, else in front of the belly. The ropes come off.
func _add_cuffs(enemy) -> Array:
	var made: Array = []
	var link := MeshInstance3D.new() # the short chain between the two cuffs
	link.name = "HandcuffLink"
	if enemy.has_method("_show_ropes"):
		enemy.call("_show_ropes", false)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.78, 0.8, 0.84)
	metal.metallic = 0.9
	metal.roughness = 0.3
	var rig := _rig_of(enemy)
	var skeleton: Skeleton3D = null
	var model = rig.get("model")
	if model is Node:
		var skels := (model as Node).find_children("", "Skeleton3D", true, false)
		if not skels.is_empty():
			skeleton = skels[0]
	var s: float = maxf(float(rig.get("scale", 1.0)), 0.001)
	for bone in ["hand_l", "hand_r"]:
		var ring := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = 0.030
		t.outer_radius = 0.043
		t.rings = 16
		t.ring_segments = 8
		ring.mesh = t
		ring.material_override = metal
		ring.name = "Handcuff"
		if skeleton != null and skeleton.find_bone(bone) >= 0:
			var attach := BoneAttachment3D.new()
			attach.bone_name = bone
			skeleton.add_child(attach)
			var metres := Node3D.new() # children below are in metres
			metres.scale = Vector3.ONE / s
			attach.add_child(metres)
			metres.add_child(ring)
			made.append(attach)
		else:
			var front := Node3D.new()
			front.position = Vector3(-0.1 if bone == "hand_l" else 0.1, 0.75, 0.22)
			enemy.add_child(front)
			front.add_child(ring)
			ring.rotation.x = PI * 0.5
			made.append(front)
	var chain := CylinderMesh.new()
	chain.top_radius = 0.006
	chain.bottom_radius = 0.006
	chain.height = 1.0
	chain.radial_segments = 6
	link.mesh = chain
	link.material_override = metal
	link.visible = false
	game.scene_root.add_child(link)
	made.append(link)
	return made


# Stretches the chain between the two cuffs (when both are in the tree).
func _update_links(job: Dictionary) -> void:
	var cuffs: Array = job.cuffs
	if cuffs.size() < 3 or not is_instance_valid(cuffs[2]) or not (cuffs[2] as Node).is_inside_tree():
		return
	var rings: Array = []
	for i in 2:
		var r := (cuffs[i] as Node).find_child("Handcuff", true, false) as Node3D
		if r == null:
			return
		rings.append(r.global_position)
	var a: Vector3 = rings[0]
	var b: Vector3 = rings[1]
	var len := a.distance_to(b)
	var link := cuffs[2] as Node3D
	link.visible = len > 0.02 and len < 1.2
	if not link.visible:
		return
	var y := (b - a) / len
	var x := y.cross(Vector3.FORWARD if absf(y.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var z := x.cross(y)
	link.global_transform = Transform3D(Basis(x, y * len, z), (a + b) * 0.5)


func _fade(node: Node, k: float) -> void:
	for mi in node.find_children("", "GeometryInstance3D", true, false):
		(mi as GeometryInstance3D).transparency = k


func _free_node(n: Node) -> void:
	if not is_instance_valid(n):
		return
	if n.is_inside_tree():
		n.queue_free()
	else:
		n.free()


func _end(job: Dictionary) -> void:
	var bike = job.get("bike")
	if bike != null and is_instance_valid(bike):
		bike.release_footprint()
		bike.stop()
		_free_node(bike)
	for c in job.get("cuffs", []):
		_free_node(c)
	_free_node(job.cop)
	_jobs.erase(job)


# The two are gone: the crook counts as out (spawner, packs), the officer is
# removed, and the bounty is paid through the service.
func _finish(job: Dictionary) -> void:
	var enemy = job.enemy
	var kind := str(enemy.kind)
	var stolen := 0
	if "stolen" in enemy:
		stolen = int(enemy.stolen)
	enemy.release_arrested()
	_end(job)
	Callable(self, "_pay").call(kind, stolen)


func _pay(kind: String, stolen: int) -> void:
	await game.service.request("arrest_reward", {"type": kind, "stolen": stolen})

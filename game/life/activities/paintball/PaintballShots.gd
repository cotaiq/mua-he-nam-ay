extends Node3D
# game/life/activities/paintball/PaintballShots.gd — the paint balls in flight
# on the paintball field. fire() launches one (SPEED m/s, under gravity, gone
# after LIFE s); each physics step it is raycast against the world (bunkers,
# ground) and tested against every registered target's capsule (the players).
# A break on a player of the other team emits ball_hit with that target's id;
# teammates and the shooter are passed through (friendly balls bounce off in
# real fields too, without breaking). Every break leaves a splat Decal in the
# shooter's team colour (pooled, fading after SPLAT_LIFE s).

signal ball_hit(info: Dictionary) # {pos, normal, team, shooter, target}

const ArrowRules = preload("res://game/life/activities/ArrowRules.gd")
const PaintballMeshes = preload("res://game/life/activities/paintball/PaintballMeshes.gd")

const SPEED := 60.0
const LIFE := 0.9
const BALL_R := 0.035
const MAX_BALLS := 96
const MAX_SPLATS := 64
const SPLAT_LIFE := 60.0
# the world, not the bots' bodies (their capsules are the targets) nor the
# manor's invisible stair ramps (the drawn treads are hit instead)
const RAY_MASK := 0xFFFFFFFF & ~((1 << 21) | (1 << 12))

var game
var exclude: Array = [] # RIDs the rays skip (the player's body)
var targets: Dictionary = {} # id -> {node: Node3D, radius, height, team}
var balls: Array = [] # {pos, vel, t, team, shooter}
var _mm: MultiMeshInstance3D
var _splats: Array = [] # {decal, t}
var _splat_tex: Texture2D


func _ready() -> void:
	name = "PaintballShots"
	top_level = true
	_mm = MultiMeshInstance3D.new()
	var s := SphereMesh.new()
	s.radius = BALL_R * 1.4 # a touch bigger than life so it reads in flight
	s.height = BALL_R * 2.8
	s.radial_segments = 8
	s.rings = 4
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.emission_enabled = true
	m.emission = Color(1, 1, 1)
	m.emission_energy_multiplier = 0.4
	m.roughness = 0.3
	s.material = m
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = s
	mm.instance_count = MAX_BALLS
	mm.visible_instance_count = 0
	_mm.multimesh = mm
	_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mm)


func fire(from: Vector3, vel: Vector3, team: int, shooter: String) -> void:
	if balls.size() >= MAX_BALLS:
		balls.pop_front()
	balls.append({"pos": from, "vel": vel, "t": 0.0, "team": team, "shooter": shooter})


func clear() -> void:
	balls.clear()
	for s in _splats:
		(s.decal as Node).queue_free()
	_splats.clear()
	_draw()


func _physics_process(delta: float) -> void:
	step(delta)


# One physics step for every ball (public for the tests).
func step(delta: float) -> void:
	if balls.is_empty() and _splats.is_empty():
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state if is_inside_tree() else null
	var keep: Array = []
	for b in balls:
		b.t = float(b.t) + delta
		var r: Array = ArrowRules.step(b.pos, b.vel, delta)
		var a: Vector3 = b.pos
		var to: Vector3 = r[0]
		var seg := maxf(a.distance_to(to), 0.0001)
		var hit_t := 2.0
		var hit_pos := to
		var hit_n := Vector3.UP
		var hit_id := ""
		if space != null:
			var q := PhysicsRayQueryParameters3D.create(a, to, RAY_MASK)
			q.exclude = exclude
			var res := space.intersect_ray(q)
			if not res.is_empty():
				hit_t = a.distance_to(res.position) / seg
				hit_pos = res.position
				hit_n = res.normal
		for id in targets:
			if id == str(b.shooter):
				continue
			var tg: Dictionary = targets[id]
			if int(tg.team) == int(b.team) or not is_instance_valid(tg.node) or not (tg.node as Node3D).visible:
				continue
			var base: Vector3 = (tg.node as Node3D).global_position
			var d := seg_capsule(a, to, base, float(tg.height), float(tg.radius))
			if d.x <= float(tg.radius) and d.y < hit_t:
				hit_t = d.y
				hit_pos = a.lerp(to, d.y)
				hit_id = id
				var axis_p := Vector3(base.x, clampf(hit_pos.y, base.y, base.y + float(tg.height)), base.z)
				hit_n = (hit_pos - axis_p).normalized() if hit_pos.distance_to(axis_p) > 0.001 else -b.vel.normalized()
		if hit_t <= 1.0:
			var parent: Node3D = targets[hit_id].node if hit_id != "" else self
			splat(hit_pos, hit_n, int(b.team), parent)
			ball_hit.emit({"pos": hit_pos, "normal": hit_n, "team": int(b.team), "shooter": str(b.shooter), "target": hit_id})
			continue
		b.pos = to
		b.vel = r[1]
		if float(b.t) < LIFE:
			keep.append(b)
	balls = keep
	_age_splats(delta)
	_draw()


# The segment a -> b against a standing capsule (base up `height`, rounded by
# `radius`): Vector2(closest distance to its axis, t where the segment first
# enters it, or where it comes closest when it misses).
static func seg_capsule(a: Vector3, b: Vector3, base: Vector3, height: float, radius: float) -> Vector2:
	var p0 := base + Vector3(0.0, radius, 0.0)
	var p1 := base + Vector3(0.0, maxf(height - radius, radius), 0.0)
	var dist := func(t: float) -> float:
		var p := a.lerp(b, t)
		return p.distance_to(ArrowRules.closest_on_segment(p, p0, p1))
	var best := Vector2(INF, 0.0)
	var prev_t := 0.0
	for i in 17:
		var t := float(i) / 16.0
		var d: float = dist.call(t)
		if d <= radius:
			# first sample inside: the surface lies between the last outside one and this
			var lo := prev_t
			var hi := t
			if i == 0:
				return Vector2(d, 0.0)
			for k in 12:
				var mid := (lo + hi) * 0.5
				if float(dist.call(mid)) <= radius:
					hi = mid
				else:
					lo = mid
			return Vector2(minf(d, radius), hi)
		if d < best.x:
			best = Vector2(d, t)
		prev_t = t
	return best


func splat(pos: Vector3, normal: Vector3, team: int, parent: Node3D) -> void:
	if game != null and game.get("audio") != null:
		game.audio.play_sfx("paint_splat", pos, -4.0)
	if _splat_tex == null:
		_splat_tex = PaintballMeshes.splat_texture()
	var d: Decal
	if _splats.size() >= MAX_SPLATS:
		var old: Dictionary = _splats.pop_front()
		d = old.decal
	else:
		d = Decal.new()
		d.texture_albedo = _splat_tex
		d.size = Vector3(0.32, 0.25, 0.32)
		d.cull_mask = 0xFFFFF
	var col: Color = PaintballMeshes.TEAM[clampi(team, 0, 1)]
	d.modulate = col.lightened(0.15)
	d.albedo_mix = 1.0
	if d.get_parent() != parent:
		if d.get_parent() != null:
			d.get_parent().remove_child(d)
		parent.add_child(d)
	var n := normal.normalized() if normal.length() > 0.01 else Vector3.UP
	var side := n.cross(Vector3.UP) if absf(n.y) < 0.95 else Vector3.RIGHT
	var basis := Basis(side.normalized(), n, side.normalized().cross(n)).rotated(n, randf() * TAU)
	d.global_transform = Transform3D(basis, pos)
	_splats.append({"decal": d, "t": 0.0})


func _age_splats(delta: float) -> void:
	for s in _splats:
		s.t = float(s.t) + delta
		var d: Decal = s.decal
		if is_instance_valid(d) and float(s.t) > SPLAT_LIFE - 5.0:
			d.modulate.a = clampf((SPLAT_LIFE - float(s.t)) / 5.0, 0.0, 1.0)
	while not _splats.is_empty() and float(_splats[0].t) > SPLAT_LIFE:
		(_splats.pop_front().decal as Node).queue_free()


func _draw() -> void:
	if _mm == null:
		return
	var mm := _mm.multimesh
	mm.visible_instance_count = balls.size()
	for i in balls.size():
		var b: Dictionary = balls[i]
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, b.pos))
		mm.set_instance_color(i, PaintballMeshes.TEAM[clampi(int(b.team), 0, 1)].lightened(0.25))

extends CharacterBody3D
# Enemy base: patrol → alert → chase → windup (telegraph) → attack →
# recover, with stagger. Visuals are built per type.
# Plan 5 P2 (playful combat): hp is the "Lì" bar (game/EnemyBar.gd). When it
# runs out nobody dies: _defeat() plays the type's outcome
# (SubdueRules.outcome): a dog is scared off, a crab caught, bees disperse, a
# wisp released, a night ghost unmasked into a crook, the manor boss freed;
# a crook or pickpocket is dazed (STUNNED) for arrest, can be tied (TIED),
# and wakes up and runs if nobody ties it within SubdueRules.STUN_TIME.
# `died` (and Combat's enemy_killed) still mean "out of the fight" for the
# spawner, the wolf packs and the boss flag; an arrested one only sends them
# from release_arrested(), once the police have led it away.

signal died(enemy)
signal stunned(enemy)
signal tied(enemy)

# STUNNED and TIED stay after DEAD: code compares `int(state) <= 1` (IDLE/PATROL)
# FLEE / INVESTIGATE / HOLD come after the old ones so `state <= PATROL` still
# means calm everywhere (the spawner's despawn, the LOD).
enum State { IDLE, PATROL, ALERT, CHASE, WINDUP, ATTACK, RECOVER, STAGGER, DEAD, STUNNED, TIED, FLEE, INVESTIGATE, HOLD }

const Types = preload("res://game/EnemyTypes.gd")
const EnemyMind = preload("res://game/core/EnemyMind.gd")
const StimulusField = preload("res://game/core/StimulusField.gd")
const SubdueRules = preload("res://game/core/SubdueRules.gd")
const EnemyBar = preload("res://game/EnemyBar.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")
const GhostVisual = preload("res://game/GhostVisual.gd")
const EnemyVisuals = preload("res://game/EnemyVisuals.gd")

var game
var combat
var kind := ""
var outcome := "scare" # SubdueRules.outcome(kind), set in setup
var cfg := {}
var hp := 1.0
var max_hp := 1.0
var xp := 0
var hit_radius := 0.5
var poise := 0.0
var state := State.IDLE
var state_time := 0.0
var stagger_left := 0.0
var home := Vector3.ZERO
var patrol_to := Vector3.ZERO
var attack := {}
var cooldowns := {}
var visual: Node3D
var spawner
var age := 0.0
var ring: MeshInstance3D
var ring_mat: StandardMaterial3D
var bar := {} # EnemyBar.build(): {back, fill, tag}
var bar_back: Label3D
var bar_fill: Label3D
var bar_timer := 0.0
var _stars: Node3D = null # the dazed ring of stars (stun)
var _ropes: Node3D = null # tied up
var _flee_to := Vector3.ZERO # "scare": where it runs off to
const SCARE_TIME := 3.0 # s a scared animal runs before it is gone
const CATCH_TIME := 0.3 # s a caught crab shrinks into the bag
const DISPERSE_TIME := 1.5 # s the scattered bees take to fade out
var fade := 1.0
var bob := 0.0
# Deterministic per enemy (seeded from its type and spawn point), so a
# patrol or a pack's flank angles replay the same in tests and after a load.
var rng := RandomNumberGenerator.new()
# Senses and steering (AI pass 2026-09-28): sight needs a clear line to the
# player (walls and houses block it; ghostly kinds see through them), a lost
# target is hunted at its last seen spot for a while, ground enemies feel
# ahead with rays and walk round what blocks them, and a pack spreads round
# the player instead of queueing up behind one another.
const SEE_EVERY := 0.25 # s between line-of-sight rays
const HEAR_FRAC := 0.35 # within this fraction of sight: heard, no line needed
const LOSE_AFTER := 4.0 # s out of sight before giving up at the last seen spot
const FEEL := 1.3 # m the steering rays reach ahead
const STEER_EVERY := 0.15
var sees_player := false
var last_seen := Vector3.ZERO
var unseen_for := 0.0
var flank := 0.0 # radians: this enemy's place round the player when the pack closes in
var _see_t := 0.0
var _steer_t := 0.0
var _steer_dir := Vector3.ZERO
var _detour_side := 1.0
var _stuck_t := 0.0
var _stuck_from := Vector3.ZERO
var _snake_phase := 0.0
var knock := Vector3.ZERO
var _swarm_bees: Array = []

# ---- the mind (systemic pass 2026-10-28): game/core/EnemyMind.gd chooses,
# from what this one saw and heard, its fear and its mates; temperaments in
# assets/data/temperaments.json. Calm sight is a cone (temper.fov) and a child
# far off takes a moment to notice (temper.notice); noises (game.stimuli) give
# a place to look, not the child's position.
const FEEL_NEAR := 1.6 # m: closer than this it knows, eyes or not
const SUSPECT_TIME := 6.0 # s it keeps looking for what it heard
const PROVOKED_TIME := 6.0 # s a blow keeps it angry
const ROUT_TIME := 4.0 # s of flight with its fear still up before it is gone for good
const CORNER_CHECK := 0.8 # s between the flight progress checks
const CALL_GAP := 6.0 # s between two alarm calls
var temper := {}
var fear := 0.0
var wary := 0.0 # 0..1 from its zone (Enemies: hunted ground makes the animals wary)
var awareness := 0.0 # 0..1: 1 = it sees the child
var suspect_pos := Vector3.ZERO
var suspect_t := 0.0
var provoked_t := 0.0
var allies_t := 0.0 # a mate's call was heard this recently
var last_decision := {} # {act, why, fear, aware, t}: what it chose last and why (debugging)
var zone := "" # the enemy zone it was spawned for ("" = none)
var routed := false # driven off by fear, not beaten
var _heard_id := 0
var _hurt_acc := 0.0
var _blast_acc := 0.0
var _panic_acc := 0.0
var _flee_from := Vector3.ZERO
var _corner_t := 0.0
var _corner_from := Vector3.ZERO
var _cornered_left := 0.0
var _call_t := 0.0
var _hold_r := 6.0 # HOLD: the ring it keeps round the child (< 0: stand and face)
var _mind_log := false
# Reference height for the ground lookup: 0 = the lowest walkable level; a
# manor wisp sets its storey so it floats on that floor, not the ground one.
var floor_ref := 0.0
var _visual_base := Vector3.ONE
# Ghost feedback (feedback 2026-09-27): per-enemy copies of the ghost
# material so one ghost can flash white on a hit and dissolve on death.
const FLASH_TIME := 0.08
const DISSOLVE_TIME := 0.8
const BAR_TIME := 6.0
var _fx_mats: Array = []
var _fx_mist: Array = []
var _fx_alpha := {}
var _fx_now := Vector2.ZERO
var flash_left := 0.0
var dissolve := 0.0


func setup(scene, combat_ref, type_id: String, pos: Vector3) -> void:
	game = scene
	combat = combat_ref
	kind = type_id
	cfg = Types.DATA[type_id]
	outcome = SubdueRules.outcome(type_id)
	max_hp = game.stats.enemy_hp(float(cfg.hp))
	hp = max_hp
	xp = int(cfg.xp)
	hit_radius = float(cfg.radius)
	home = pos
	patrol_to = pos
	rng.seed = hash("%s:%d:%d" % [type_id, int(pos.x * 10.0), int(pos.z * 10.0)])
	bob = rng.randf() * 10.0
	flank = rng.randf_range(-PI, PI)
	_detour_side = 1.0 if rng.randf() < 0.5 else -1.0
	last_seen = pos
	temper = EnemyMind.temper(type_id)
	_see_t = rng.randf() * SEE_EVERY # spawned together, they still sense on different frames
	_mind_log = "--mind-log" in OS.get_cmdline_user_args()
	name = "Enemy %s" % cfg.name
	collision_layer = 0
	collision_mask = 0 if cfg.fly else 1
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = hit_radius * 0.8
	capsule.height = 1.0
	shape.shape = capsule
	shape.position.y = 0.5
	add_child(shape)
	game.scene_root.add_child(self)
	if is_inside_tree():
		global_position = pos
	else: # a unit test builds it before the tree is up
		position = pos
	_build_visual()
	if visual != null:
		_visual_base = visual.scale
	if Types.is_ghostly(kind):
		_own_ghost_materials()
	_build_ring()
	_build_bar()
	combat.register(self)


func _build_visual() -> void:
	if _is_fauna():
		game.realism.fauna.add(self, String(cfg.fauna), float(cfg.get("fauna_len", 1.0)), cfg.get("tint", Color.WHITE), 1.0)
		return
	match kind:
		"crab":
			visual = EnemyVisuals.crab()
			add_child(visual)
		"snake":
			visual = EnemyVisuals.snake()
			add_child(visual)
		"swarm":
			for i in 12:
				var b := Node3D.new()
				add_child(b)
				game.realism.fauna.add_bee(b)
				_swarm_bees.append({"node": b, "phase": rng.randf() * TAU, "r": rng.randf_range(0.2, 0.9), "h": rng.randf_range(-0.4, 0.4)})
		"ghost", "wisp":
			visual = GhostVisual.build(kind)
			add_child(visual)
		"treant", "snap_jaw":
			visual = _forest_model(kind)
			if visual != null:
				add_child(visual)


# The forest monsters' bodies: Meshy GLBs normalised to game size (feet at
# the enemy's origin). snap_jaw's mesh has no skeleton, so its head is split
# off and hung on a two-bone rig (Root/Head) that _update_visual snaps shut.
const FOREST_MODELS := {
	"treant": {"path": "res://assets/characters/npc/treant.glb", "h": 3.4},
	"snap_jaw": {"path": "res://assets/characters/monsters/snap_jaw.glb", "h": 2.3},
}


func _forest_model(kind: String) -> Node3D:
	var spec: Dictionary = FOREST_MODELS[kind]
	var ps := load(String(spec.path)) as PackedScene
	if ps == null:
		return null
	var inst := ps.instantiate()
	var holder := Node3D.new()
	holder.name = "ForestModel"
	var ab := AABB()
	if kind == "snap_jaw":
		ab = _rig_snap_jaw(inst, holder)
	else:
		holder.add_child(inst)
		ab = _enemy_space_aabb(holder)
	if ab.size.y <= 0.01:
		holder.free()
		return null
	var sc := float(spec.h) / ab.size.y
	holder.scale = Vector3.ONE * sc
	var ab2 := _enemy_space_aabb(holder)
	holder.position = Vector3(-ab2.get_center().x, -ab2.position.y, -ab2.get_center().z)
	return holder


# Combined mesh AABB with every transform up to `top` applied, in top's space.
func _enemy_space_aabb(top: Node3D) -> AABB:
	var out := AABB()
	var found := false
	var stack: Array = [[top, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var here: Transform3D = xf * (n as Node3D).transform
			var ab: AABB = here * (n as MeshInstance3D).mesh.get_aabb()
			out = ab if not found else out.merge(ab)
			found = true
		for c in n.get_children():
			if c is Node3D:
				stack.append([c, xf * (n as Node3D).transform])
	return out


# snap_jaw.glb is a single unskinned mesh: split its triangles at ~45% height
# into a stem and a head, then hang the head on a Root/Head bone rig so the
# maw can snap (WINDUP opens, ATTACK shuts) and the test's Skeleton3D exists.
# Vertices are baked into the GLB root's space; returns that space's AABB.
func _rig_snap_jaw(inst: Node, holder: Node3D) -> AABB:
	var mis := inst.find_children("", "MeshInstance3D", true, false)
	if mis.is_empty():
		holder.add_child(inst)
		return AABB()
	# model-space bounds to pick the split height and the pivot
	var lo := Vector3(INF, INF, INF)
	var hi := Vector3(-INF, -INF, -INF)
	for m in mis:
		var xf := _rel_transform(m, inst)
		var ab: AABB = xf * (m as MeshInstance3D).mesh.get_aabb()
		lo = lo.min(ab.position)
		hi = hi.max(ab.end)
	var split_y := lo.y + (hi.y - lo.y) * 0.45
	var pivot := Vector3((lo.x + hi.x) * 0.5, split_y, (lo.z + hi.z) * 0.5)
	var stem_mesh := ArrayMesh.new()
	var head_mesh := ArrayMesh.new()
	for m in mis:
		var mi := m as MeshInstance3D
		var xf := _rel_transform(mi, inst)
		var nb := xf.basis.inverse().transposed()
		for s in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(s)
			var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var v: PackedVector3Array = PackedVector3Array()
			v.resize(verts.size())
			for i in verts.size():
				v[i] = xf * verts[i]
			if arr[Mesh.ARRAY_NORMAL] != null:
				var nr: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
				var nn := PackedVector3Array()
				nn.resize(nr.size())
				for i in nr.size():
					nn[i] = (nb * nr[i]).normalized()
				arr[Mesh.ARRAY_NORMAL] = nn
			arr[Mesh.ARRAY_VERTEX] = v
			var n_tri: int = idx.size() / 3 if idx.size() > 0 else v.size() / 3
			var stem_idx := PackedInt32Array()
			var head_idx := PackedInt32Array()
			for t in n_tri:
				var i0 := idx[t * 3] if idx.size() > 0 else t * 3
				var i1 := idx[t * 3 + 1] if idx.size() > 0 else t * 3 + 1
				var i2 := idx[t * 3 + 2] if idx.size() > 0 else t * 3 + 2
				var cy := (v[i0].y + v[i1].y + v[i2].y) / 3.0
				var dst := head_idx if cy >= split_y else stem_idx
				for k in 3:
					dst.append(idx[t * 3 + k] if idx.size() > 0 else t * 3 + k)
			var mat := mi.mesh.surface_get_material(s)
			for part in [[stem_mesh, stem_idx], [head_mesh, head_idx]]:
				if (part[1] as PackedInt32Array).is_empty():
					continue
				var a2: Array = arr.duplicate()
				a2[Mesh.ARRAY_INDEX] = part[1]
				(part[0] as ArrayMesh).add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a2)
				(part[0] as ArrayMesh).surface_set_material((part[0] as ArrayMesh).get_surface_count() - 1, mat)
	# the rig: Root at the origin, Head pivoting at the split point
	var sk := Skeleton3D.new()
	sk.name = "Rig"
	var root_b := sk.add_bone("Root")
	var head_b := sk.add_bone("Head")
	sk.set_bone_parent(head_b, root_b)
	sk.set_bone_rest(head_b, Transform3D(Basis(), pivot))
	var stem_mi := MeshInstance3D.new()
	stem_mi.name = "Stem"
	stem_mi.mesh = stem_mesh
	var att := BoneAttachment3D.new()
	att.name = "HeadAttachment"
	att.bone_name = "Head"
	var head_mi := MeshInstance3D.new()
	head_mi.name = "Head"
	head_mi.mesh = head_mesh
	# the attachment sits at the bone head (the pivot); pull the mesh back so
	# the identity pose reproduces the model's own coordinates
	head_mi.transform = Transform3D(Basis(), -pivot)
	att.add_child(head_mi)
	sk.add_child(att)
	sk.add_child(stem_mi)
	holder.add_child(sk)
	inst.free()
	_snap_jaw_head = head_b
	return AABB(lo, hi - lo)


# n's transform composed up to (not including) `ancestor`'s own transform.
func _rel_transform(n: Node, ancestor: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var c := n
	while c != ancestor and c is Node3D:
		xf = (c as Node3D).transform * xf
		c = c.get_parent()
	return xf


var _snap_jaw_head := -1
var _jaw := 0.0 # snap_jaw head-bone pose, eased toward the attack state


func _build_ring() -> void:
	ring = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 0.03
	cyl.radial_segments = 48
	ring.mesh = cyl
	ring_mat = StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.albedo_color = Color(1.0, 0.15, 0.08, 0.0)
	ring_mat.no_depth_test = false
	ring.material_override = ring_mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	game.scene_root.add_child(ring)


func _build_bar() -> void:
	bar = EnemyBar.build(self, _bar_y())
	bar_back = bar.back
	bar_fill = bar.fill


func _bar_y() -> float:
	return float(cfg.get("bar_y", 1.6 + hit_radius))


# Out of the fight: done, dazed or tied. Combat stops targeting it.
func is_alive() -> bool:
	return state != State.DEAD and state != State.STUNNED and state != State.TIED


func take_hit(dmg: float, push_dir: Vector3, tags: Dictionary) -> float:
	if not is_alive():
		return 0.0
	last_seen = _player_pos() # whoever hit it: it knows where they are now
	unseen_for = 0.0
	var mult: float = Types.hit_mult(kind, tags)
	var dealt := minf(hp, dmg * mult)
	flash_left = FLASH_TIME
	if (kind == "ghost" or kind == "wisp") and game.audio != null:
		game.audio.play_sfx("ghost_hit", self)
	hp -= dealt
	poise += dealt
	_hurt_acc += dealt / maxf(max_hp, 1.0)
	provoked_t = PROVOKED_TIME
	awareness = 1.0
	if push_dir.length() > 0.0 and not cfg.get("rooted", false):
		# Knockback is kept apart from the state-driven velocity (chasing
		# overwrites velocity every frame) and decays on its own; the clamp
		# stops repeated hits from stacking into runaway speed. A rooted
		# plant (snap_jaw) has no legs to be knocked with.
		knock = (knock + Vector3(push_dir.x, 0.0, push_dir.z)).limit_length(8.0)
	bar_timer = BAR_TIME
	if tags.get("launch", false) and not cfg.fly and not cfg.get("rooted", false):
		velocity.y = 6.5
	if hp <= 0.0:
		_die()
	elif poise >= float(cfg.poise) or tags.get("stagger", false):
		poise = 0.0
		stagger(0.7)
	elif state in [State.IDLE, State.PATROL, State.INVESTIGATE, State.HOLD]:
		_set_state(State.ALERT)
	return dealt


func stagger(seconds: float) -> void:
	if not is_alive():
		return
	stagger_left = seconds
	ring.visible = false
	_set_state(State.STAGGER)


# Plan 4b: an animal that the leaf fan flung up comes down and takes its own
# outcome (dog or wolf scared off, crab caught), by the same route as a Lì bar
# that ran out. Never a stun: a stunned animal would stay out of Combat.hittables.
func fan_outcome() -> void:
	if not is_alive():
		return
	hp = 0.0
	_die()


func _set_state(s: int) -> void:
	state = s
	state_time = 0.0


# Kept by name so the subclasses' overrides (Thief, Boss, Wolf, WolfAlpha)
# still run; the Lì bar running out always comes through here.
func _die() -> void:
	_defeat()


func _defeat() -> void:
	ring.visible = false
	EnemyBar.update(bar, 0.0, false)
	if outcome == "arrest":
		stun() # no `died` yet: release_arrested() sends it
		return
	_set_state(State.DEAD)
	combat.unregister(self)
	# its mates nearby feel it (EnemyMind.PANIC_FEAR): a beaten or routed one can break the rest
	_emit_stim("panic", _here(), 14.0, {"kind": kind})
	match outcome:
		"scare":
			_say("SỢ QUÁ, CHẠY!" if routed else "CHẠY MẤT!")
			if not routed:
				_drop_loot() # a fox leaves its pelt, a stag its antler; most types list nothing; a routed one keeps it
			_flee_to = _scare_point()
			if _is_fauna():
				game.realism.fauna.play_once(self, "Gallop", SCARE_TIME)
		"catch":
			_say("BẮT ĐƯỢC!")
			_drop_loot()
		"disperse":
			_say("TẢN RA!")
			_scatter_bees()
		"release":
			_ghost_out()
			_say("SIÊU THOÁT", Color(0.75, 0.9, 1.0))
			_drop_loot()
		"unmask":
			_ghost_out()
			_say("LỘ MẶT!")
			_unmask()
		"free":
			_ghost_out()
			_say("GIẢI THOÁT", Color(0.75, 0.9, 1.0))
			_drop_loot()
		_:
			_drop_loot()
	died.emit(self)


# A comic word over its head (Combat's rising, fading text).
func _say(text: String, color := Color(1.0, 0.82, 0.3)) -> void:
	if combat != null and combat.has_method("_float_text"):
		combat._float_text(_here() + Vector3(0.0, _bar_y() + 0.35, 0.0), text, color)


# global_position, or the local one while not in the tree (unit tests).
func _here() -> Vector3:
	return global_position if is_inside_tree() else position


# 30 m from the player, straight away from them.
func _scare_point() -> Vector3:
	var p := _player_pos()
	var away := _here() - p
	away.y = 0.0
	if away.length() < 0.05:
		away = Vector3(sin(rotation.y), 0.0, cos(rotation.y))
	return p + away.normalized() * 30.0


# Ghostly kinds leave as a puff of light (and dissolve in the DEAD branch).
func _ghost_out() -> void:
	if (kind == "ghost" or kind == "wisp") and game.audio != null:
		game.audio.play_sfx("ghost_die", self)
	if Types.is_ghostly(kind):
		_death_puff()


# The sheet comes off: a crook was under it, dazed, to be arrested.
func _unmask() -> void:
	if spawner == null or not spawner.has_method("spawn"):
		return
	var p := _here()
	var crook = spawner.spawn("ghost_crook", Vector3(p.x, p.y - float(cfg.get("hover", 0.0)), p.z))
	if crook != null and crook.has_method("stun"):
		crook.rotation.y = rotation.y
		crook.stun()


# Every bee flies off its own way (the DEAD branch moves and fades them).
func _scatter_bees() -> void:
	for b in _swarm_bees:
		b["dir"] = Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(0.2, 1.0), rng.randf_range(-1.0, 1.0)).normalized() * rng.randf_range(2.5, 4.5)


# ------------------------------------------------------------ arrest
# Dazed: out of the fight (Combat no longer targets it), stars circling its
# head. Tie it within SubdueRules.STUN_TIME or it wakes up and runs.
func stun() -> void:
	_set_state(State.STUNNED)
	if ring != null:
		ring.visible = false
	EnemyBar.update(bar, 0.0, false)
	combat.unregister(self)
	velocity.x = 0.0
	velocity.z = 0.0
	knock = Vector3.ZERO
	_show_stars(true)
	stunned.emit(self)


func tie() -> void:
	if state != State.STUNNED:
		return
	if game != null and game.get("stimuli") != null:
		game.stimuli.deed("rescue", _here(), {"kind": kind}) # villagers who see it think better of the child (Witness)
	_set_state(State.TIED)
	_show_stars(false)
	_show_ropes(true)
	tied.emit(self)


# Woke up before anyone tied it: back with some of its Lì (Thief: and off it runs).
func recover() -> void:
	if state != State.STUNNED:
		return
	hp = max_hp * SubdueRules.RECOVER_LI
	poise = 0.0
	_show_stars(false)
	combat.register(self)
	bar_timer = BAR_TIME
	_set_state(State.CHASE)


# Called by the police once they have led it away: now it counts as done
# for the spawner (Combat sends no enemy_killed for an arrest).
func release_arrested() -> void:
	if state == State.DEAD:
		return
	_show_stars(false)
	_set_state(State.DEAD)
	combat.unregister(self)
	died.emit(self)
	combat.enemy_killed.emit(self)


func _show_stars(on: bool) -> void:
	if on and _stars == null:
		_stars = Node3D.new()
		_stars.name = "DazeStars"
		_stars.position.y = _bar_y() - 0.2
		for i in 3:
			var s := Label3D.new()
			s.text = "★"
			s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			s.pixel_size = 0.004
			s.font_size = 40
			s.outline_size = 6
			s.modulate = Color(1.0, 0.85, 0.2)
			s.outline_modulate = Color(0.35, 0.2, 0.0)
			var a := TAU * float(i) / 3.0
			s.position = Vector3(cos(a) * 0.3, 0.0, sin(a) * 0.3)
			_stars.add_child(s)
		add_child(_stars)
	if _stars != null:
		_stars.visible = on


func _show_ropes(on: bool) -> void:
	if on and _ropes == null:
		_ropes = Node3D.new()
		_ropes.name = "Ropes"
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.62, 0.49, 0.33)
		mat.roughness = 0.94
		mat.rim_enabled = true
		mat.rim = 0.35
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var heights: Array = _rope_heights()
		var y0: float = float(heights[0]) if heights.size() > 0 else 0.4
		var y1: float = float(heights[-1]) if heights.size() > 1 else y0 + 0.3
		if y1 < y0:
			var tmp := y0
			y0 = y1
			y1 = tmp
		var rx: float = clampf(hit_radius * 0.46, 0.18, 0.24)
		var rz: float = clampf(hit_radius * 0.34, 0.13, 0.18)
		var mesh: ArrayMesh = _build_soft_rope_mesh(y0, y1, rx, rz)
		if mesh != null:
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			_ropes.add_child(mi)
		add_child(_ropes)
	if _ropes != null:
		_ropes.visible = on


# Builds a soft, organic tied hemp rope binding: 5 helical coils hugging the body,
# front and back vertical cinch ties, a realistic knot bundle, and drooping tails.
func _build_soft_rope_mesh(y0: float, y1: float, rx: float, rz: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rope_r := 0.009
	var sides := 6

	var append_tube := func(path: Array) -> void:
		if path.size() < 2:
			return
		var rings: Array = []
		var prev_norm := Vector3.ZERO
		for i in path.size():
			var p: Vector3 = path[i]
			var t: Vector3
			if i == 0:
				t = (path[1] - p).normalized()
			elif i == path.size() - 1:
				t = (p - path[i - 1]).normalized()
			else:
				t = (path[i + 1] - path[i - 1]).normalized()
			if t.length_squared() < 0.001:
				t = Vector3.UP
			var norm: Vector3
			if i == 0 or prev_norm == Vector3.ZERO:
				var up := Vector3.UP if absf(t.y) < 0.88 else Vector3.RIGHT
				norm = t.cross(up).normalized()
			else:
				norm = (prev_norm - t * t.dot(prev_norm)).normalized()
				if norm.length_squared() < 0.001:
					norm = prev_norm
			var binorm := t.cross(norm).normalized()
			prev_norm = norm
			var ring: Array = []
			for s in sides:
				var a := TAU * float(s) / float(sides)
				var offset := (norm * cos(a) + binorm * sin(a)) * rope_r
				ring.append([p + offset, offset.normalized()])
			rings.append(ring)

		for i in range(rings.size() - 1):
			var r0: Array = rings[i]
			var r1: Array = rings[i + 1]
			for s in sides:
				var s_next := (s + 1) % sides
				var v00: Vector3 = r0[s][0]
				var n00: Vector3 = r0[s][1]
				var v01: Vector3 = r0[s_next][0]
				var n01: Vector3 = r0[s_next][1]
				var v10: Vector3 = r1[s][0]
				var n10: Vector3 = r1[s][1]
				var v11: Vector3 = r1[s_next][0]
				var n11: Vector3 = r1[s_next][1]

				st.set_normal(n00)
				st.set_uv(Vector2(float(s) / float(sides), float(i)))
				st.add_vertex(v00)
				st.set_normal(n10)
				st.set_uv(Vector2(float(s) / float(sides), float(i + 1)))
				st.add_vertex(v10)
				st.set_normal(n11)
				st.set_uv(Vector2(float(s + 1) / float(sides), float(i + 1)))
				st.add_vertex(v11)

				st.set_normal(n00)
				st.set_uv(Vector2(float(s) / float(sides), float(i)))
				st.add_vertex(v00)
				st.set_normal(n11)
				st.set_uv(Vector2(float(s + 1) / float(sides), float(i + 1)))
				st.add_vertex(v11)
				st.set_normal(n01)
				st.set_uv(Vector2(float(s + 1) / float(sides), float(i)))
				st.add_vertex(v01)

	# 1. Five helical body wraps
	var steps := 90
	var spiral: Array = []
	for step in range(steps + 1):
		var frac := float(step) / float(steps)
		var angle := frac * 5.2 * TAU
		var y := y0 + (y1 - y0) * frac + sin(frac * 18.0) * 0.003
		var x := cos(angle) * rx * (1.0 + sin(angle * 2.0) * 0.04)
		var z := sin(angle) * rz
		spiral.append(Vector3(x, y, z))
	append_tube.call(spiral)

	# 2. Front vertical binder cinch
	var front_binder: Array = []
	var fb_steps := 12
	for i in range(fb_steps + 1):
		var frac := float(i) / float(fb_steps)
		var y := y1 + 0.015 - frac * (y1 - y0 + 0.03)
		var x := sin(frac * PI) * 0.012
		var z := rz + 0.006 + sin(frac * 24.0) * 0.002
		front_binder.append(Vector3(x, y, z))
	append_tube.call(front_binder)

	# 3. Back vertical binder cinch
	var back_binder: Array = []
	for i in range(fb_steps + 1):
		var frac := float(i) / float(fb_steps)
		var y := y1 + 0.015 - frac * (y1 - y0 + 0.03)
		var x := -sin(frac * PI) * 0.01
		var z := -rz - 0.006
		back_binder.append(Vector3(x, y, z))
	append_tube.call(back_binder)

	# 4. Tie knot bundle at front hip
	var knot_p := Vector3(rx * 0.65, y0 + 0.02, rz * 0.78)
	var knot_loop: Array = []
	for i in 14:
		var a := TAU * float(i) / 13.0
		knot_loop.append(knot_p + Vector3(cos(a) * 0.022, sin(a * 2.0) * 0.015, sin(a) * 0.018))
	append_tube.call(knot_loop)

	# 5. Two drooping tails hanging down and curving naturally onto the lap / floor
	var tail1: Array = []
	for i in 9:
		var frac := float(i) / 8.0
		var tx := knot_p.x + frac * 0.03
		var ty := knot_p.y - frac * 0.22 - pow(frac, 1.4) * 0.05
		var tz := knot_p.z + sin(frac * PI * 0.6) * 0.14
		tail1.append(Vector3(tx, ty, tz))
	append_tube.call(tail1)

	var tail2: Array = []
	for i in 9:
		var frac := float(i) / 8.0
		var tx := knot_p.x - frac * 0.07
		var ty := knot_p.y - frac * 0.17 - pow(frac, 1.3) * 0.04
		var tz := knot_p.z + sin(frac * PI * 0.5) * 0.09
		tail2.append(Vector3(tx, ty, tz))
	append_tube.call(tail2)

	return st.commit()


# Where the rope loops go round the body (Thief lowers them when it sits).
func _rope_heights() -> Array:
	var h := _bar_y()
	return [h * 0.45, h * 0.62]


# Loot from the type table goes straight into the bag (with the usual
# "+1 Tinh hồn" toast).
func _drop_loot() -> void:
	var loot: Dictionary = cfg.get("loot", {})
	for id in loot:
		if game.has_method("give_item"):
			var n: int = game.give_item(str(id), int(loot[id]))
			# W1.13: the one album item an enemy can drop (spec §2.2-5). Only
			# canh_hoa is in the 40; everything else is not noted.
			if str(id) == "canh_hoa" and n > 0:
				AlbumActions.note(game, "hoa", "canh_hoa", "rừng sâu")


func _death_puff() -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 28
	p.lifetime = 0.9
	p.explosiveness = 0.85
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.8
	p.gravity = Vector3(0.0, 0.6, 0.0)
	p.damping_min = 0.8
	p.damping_max = 1.4
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.35 * _visual_base.x
	p.scale_amount_min = 0.06
	p.scale_amount_max = 0.14
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.85, 0.95, 1.0, 0.9))
	ramp.set_color(1, Color(0.5, 0.7, 1.0, 0.0))
	p.color_ramp = ramp
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true # else every particle draws as a 1 m quad
	m.albedo_texture = GhostVisual.soft_dot()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(1.6, 1.8, 2.2)
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	game.scene_root.add_child(p)
	if p.is_inside_tree():
		p.global_position = global_position + Vector3(0.0, 1.0 * _visual_base.y, 0.0)
	p.emitting = true
	p.finished.connect(p.queue_free)


func _own_ghost_materials() -> void:
	if visual == null:
		return
	var copies := {}
	for mi in visual.find_children("", "MeshInstance3D", true, false):
		var m: Material = mi.material_override
		if m == null:
			continue
		if not copies.has(m):
			var c: Material = m.duplicate()
			copies[m] = c
			_fx_mats.append(c)
			if c is BaseMaterial3D:
				_fx_alpha[c] = (c as BaseMaterial3D).albedo_color.a
		mi.material_override = copies[m]
	for p in visual.find_children("", "CPUParticles3D", true, false):
		_fx_mist.append(p)


func _set_ghost_fx(flash: float, amount: float) -> void:
	var want := Vector2(flash, amount)
	if want.is_equal_approx(_fx_now):
		return
	_fx_now = want
	for p in _fx_mist:
		p.emitting = amount < 0.25 # the trailing mist stops as the ghost dissolves
	for m in _fx_mats:
		if m is ShaderMaterial:
			m.set_shader_parameter("flash", flash)
			m.set_shader_parameter("dissolve", amount)
		elif m is BaseMaterial3D: # the unconverted ("raw") look
			var b := m as BaseMaterial3D
			if b.emission_enabled:
				b.emission = Color(0.5, 0.62, 0.8).lerp(Color(2.5, 2.5, 2.5), flash)
			if b.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				b.albedo_color.a = float(_fx_alpha.get(b, 1.0)) * (1.0 - amount)


func reset_to_home() -> void:
	if not is_alive():
		return
	hp = max_hp
	poise = 0.0
	global_position = home
	ring.visible = false
	_set_state(State.PATROL)


func despawn() -> void:
	combat.unregister(self)
	if spawner != null:
		spawner.enemies.erase(self)
	if _is_fauna():
		game.realism.fauna.remove(self)
	if is_instance_valid(ring):
		ring.queue_free()
	queue_free()


func _player_pos() -> Vector3:
	return game.player.global_position


# Distance LOD: a calm enemy (idle / patrolling) farther than LOD_FAR from
# the player thinks and slides every LOD_EVERY ticks with the summed delta
# (lod_k scales the slide, which move_and_slide times by one tick). About a
# hundred animals ran their whole brain and a slide on every tick, and at
# 20 fps a frame runs 3+ ticks.
const LOD_FAR := 60.0
const LOD_EVERY := 4
var _lod_acc := 0.0
var _lod_n := 0
var lod_k := 1.0


# The delta to run this tick with, or -1.0 to skip the tick.
func _lod_delta(delta: float, calm: bool) -> float:
	_lod_acc += delta
	_lod_n += 1
	if calm and _lod_n < LOD_EVERY and global_position.distance_squared_to(game.player.global_position) > LOD_FAR * LOD_FAR:
		return -1.0
	var d := _lod_acc
	lod_k = float(_lod_n)
	_lod_acc = 0.0
	_lod_n = 0
	return d


func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	delta = _lod_delta(delta, state == State.IDLE or state == State.PATROL)
	if delta < 0.0:
		return
	age += delta
	state_time += delta
	if (kind == "ghost" or kind == "wisp") and is_alive() and game.audio != null and rng.randf() < delta * 0.035:
		game.audio.play_sfx("ghost_moan", self)
	for k in cooldowns.keys():
		cooldowns[k] = maxf(0.0, float(cooldowns[k]) - delta)
	var to_player := _player_pos() - global_position
	var dist := _reach_dist(to_player)
	var player_ok: bool = not game.stats.dead
	provoked_t = maxf(0.0, provoked_t - delta)
	allies_t = maxf(0.0, allies_t - delta)
	suspect_t = maxf(0.0, suspect_t - delta)
	_call_t = maxf(0.0, _call_t - delta)
	_cornered_left = maxf(0.0, _cornered_left - delta)
	if _sense(delta, dist, player_ok):
		_think(dist, player_ok)
	match state:
		State.IDLE:
			if state_time > 1.0:
				_set_state(State.PATROL)
		State.PATROL:
			if Vector2(patrol_to.x - global_position.x, patrol_to.z - global_position.z).length() < 1.0 or state_time > 8.0:
				patrol_to = home + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-6, 6))
				state_time = 0.0
			_move_toward(patrol_to, float(cfg.speed) * 0.5, delta)
		State.ALERT:
			_face(to_player, delta)
			if state_time > 0.6:
				_set_state(State.CHASE)
		State.INVESTIGATE:
			if Vector2(suspect_pos.x - global_position.x, suspect_pos.z - global_position.z).length() > 1.2:
				_move_toward(suspect_pos, float(cfg.speed) * 0.85, delta)
			else: # there: looks round
				velocity.x = 0.0
				velocity.z = 0.0
				rotation.y += delta * 1.6 * (1.0 if int(state_time) % 2 == 0 else -1.0)
		State.HOLD:
			_hold(to_player, dist, delta)
		State.FLEE:
			_flee(delta)
		State.CHASE:
			if not player_ok:
				patrol_to = home
				_set_state(State.PATROL)
			elif not sees_player:
				_move_toward(last_seen, float(cfg.run) * 0.8, delta) # hunt where it was last seen
			else:
				var a := _choose_attack_for(dist)
				if not a.is_empty():
					attack = a
					_set_state(State.WINDUP)
				else:
					_move_toward(_chase_point(dist), float(cfg.run), delta)
		State.WINDUP:
			_face(to_player, delta)
			var w: float = attack.get("windup", 0.3)
			_show_ring(clampf(state_time / maxf(w, 0.01), 0.0, 1.0))
			if state_time >= w:
				ring.visible = false
				_perform(attack)
				cooldowns[attack.id] = float(attack.cooldown)
				_set_state(State.ATTACK)
		State.ATTACK:
			if attack.has("dash") and state_time < 0.25:
				var f := Vector3(sin(rotation.y), 0.0, cos(rotation.y))
				velocity.x = f.x * float(attack.dash)
				velocity.z = f.z * float(attack.dash)
				_apply_motion(delta)
				if dist < 1.4 and not attack.get("_hit", false):
					attack["_hit"] = true
					combat.hurt_player(float(attack.dmg), global_position, self, true)
			if state_time > 0.35:
				_set_state(State.RECOVER)
		State.RECOVER:
			if state_time > 0.5:
				_set_state(State.CHASE)
		State.STAGGER:
			stagger_left -= delta
			if stagger_left <= 0.0:
				_set_state(State.CHASE)
		State.DEAD:
			_defeated_tick(delta)
		State.STUNNED:
			velocity.x = 0.0
			velocity.z = 0.0
			if _stars != null:
				_stars.rotation.y += delta * 3.0
			if state_time >= SubdueRules.STUN_TIME:
				recover()
		State.TIED:
			velocity.x = 0.0
			velocity.z = 0.0
	if state != State.ATTACK:
		_apply_motion(delta)
	_update_visual(delta)
	if not _fx_mats.is_empty():
		flash_left = maxf(0.0, flash_left - delta)
		_set_ghost_fx(1.0 if flash_left > 0.0 else 0.0, dissolve)
	if cfg.get("bar_always", false) and is_alive():
		bar_timer = maxf(bar_timer, 0.1)
	_tick_bar(delta)


func _tick_bar(delta: float) -> void:
	if bar_timer > 0.0 and is_alive():
		bar_timer -= delta
		EnemyBar.update(bar, hp / max_hp, true)
	elif bar_back.visible:
		EnemyBar.update(bar, 0.0, false)


# The outcome's exit once the Lì is gone (state DEAD).
func _defeated_tick(delta: float) -> void:
	match outcome:
		"scare":
			if state_time < SCARE_TIME and visible:
				_move_toward(_flee_to, float(cfg.run), delta)
			else:
				velocity.x = 0.0
				velocity.z = 0.0
				visible = false
		"catch":
			fade -= delta / CATCH_TIME
		"disperse":
			fade = 1.0 - state_time / DISPERSE_TIME
		_:
			if _fx_mats.is_empty():
				fade -= delta * 0.6
			else: # ghosts dissolve in place instead of shrinking
				dissolve = clampf(state_time / DISSOLVE_TIME, 0.0, 1.0)
				fade = 1.0 - dissolve
	if fade <= 0.0:
		visible = false


# Horizontal distance, plus any height gap beyond 1.6 m: a wisp on the
# manor's third floor must not sense or touch a player on the ground floor
# (and ground enemies can't bite a player flying overhead).
static func _reach_dist(rel: Vector3) -> float:
	return Vector2(Vector2(rel.x, rel.z).length(), maxf(0.0, absf(rel.y) - 1.6)).length()


func _choose_attack_for(dist: float) -> Dictionary:
	for a in _attacks():
		if float(cooldowns.get(a.id, 0.0)) > 0.0:
			continue
		if dist <= float(a.range) and dist >= float(a.get("min", 0.0)):
			return a.duplicate()
	return {}


# Boss overrides this to change the move set by phase.
func _attacks() -> Array:
	return cfg.attacks


func _perform(a: Dictionary) -> void:
	if _is_fauna():
		game.realism.fauna.play_once(self, "Attack", 0.5)
	if a.get("ranged", false):
		var from := global_position + Vector3(0.0, 1.2, 0.0)
		var target := _player_pos() + Vector3(0.0, 0.9, 0.0)
		combat.spawn_projectile(from, target - from, float(a.speed), float(a.dmg), false, false, Color(0.55, 0.8, 1.0))
	elif a.has("aoe"):
		if _reach_dist(_player_pos() - global_position) <= float(a.aoe):
			combat.hurt_player(float(a.dmg), global_position, self, true)
		game.cam_shake = maxf(game.cam_shake, 0.25)
	elif not a.has("dash"):
		var d := _reach_dist(_player_pos() - global_position)
		if d <= float(a.range) + 0.4:
			combat.hurt_player(float(a.dmg), global_position, self, true)


func _show_ring(t: float) -> void:
	var r: float = attack.get("ring", 0.0)
	if r <= 0.0:
		return
	ring.visible = true
	var p := global_position
	ring.global_position = Vector3(p.x, _ground_y(p.x, p.z) + 0.03, p.z)
	ring.scale = Vector3(r * (0.3 + 0.7 * t), 1.0, r * (0.3 + 0.7 * t))
	ring_mat.albedo_color.a = 0.15 + 0.35 * t


func _face(dir: Vector3, delta: float) -> void:
	if Vector2(dir.x, dir.z).length() < 0.01:
		return
	rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), minf(1.0, delta * 8.0))


func _move_toward(target: Vector3, speed: float, delta: float) -> void:
	var d := target - global_position
	d.y = 0.0
	if cfg.get("rooted", false):
		# a plant still turns its head toward whatever steps into reach
		if d.length() > 0.3:
			_face(d.normalized(), delta)
		velocity.x = 0.0
		velocity.z = 0.0
		return
	if d.length() < 0.3:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	d = _steer(d.normalized(), delta)
	_face(d, delta)
	velocity.x = d.x * speed
	velocity.z = d.z * speed


func _apply_motion(delta: float) -> void:
	var push_now := knock
	knock = knock.move_toward(Vector3.ZERO, delta * 24.0)
	if cfg.fly:
		global_position.x += (velocity.x + push_now.x) * delta
		global_position.z += (velocity.z + push_now.z) * delta
		var ground: float = _ground_y(global_position.x, global_position.z)
		bob += delta
		global_position.y = lerpf(global_position.y, _floor_y(ground) + float(cfg.get("hover", 1.0)) + sin(bob * 2.0) * 0.15, minf(1.0, delta * 4.0))
		velocity.x *= 0.9
		velocity.z *= 0.9
	else:
		# over a streamed cell whose ground isn't attached yet: wait on the
		# terrain height (sliding there fell through into nothing, and the
		# slide against the colliders attaching under it cost 30 ms an enemy)
		var ws = game.get("world_streamer")
		var wt = game.get("world_terrain")
		if ws != null and wt != null and wt.covers(global_position.x, global_position.z) and not ws.is_ready_at(global_position.x, global_position.z):
			global_position.y = maxf(global_position.y, float(wt.height(global_position.x, global_position.z)))
			velocity = Vector3.ZERO
			return
		if not is_on_floor():
			velocity.y -= 16.0 * delta
		# Slide with the push added, then restore the state-driven horizontal
		# velocity exactly. The old `velocity -= push_now` after the slide
		# was wrong whenever the slide clipped the push against something
		# (a wall, a step, the player): it left -push behind as a phantom
		# velocity that states which don't rewrite velocity every frame
		# (ALERT) kept for good, flinging the enemy backwards several metres.
		var own := Vector2(velocity.x, velocity.z)
		velocity.x += push_now.x
		velocity.z += push_now.z
		if lod_k != 1.0:
			velocity *= lod_k # a far tick carries lod_k ticks of motion (_lod_delta)
		move_and_slide()
		if lod_k != 1.0:
			velocity.y /= lod_k
		if get_slide_collision_count() > 0 and knock.length_squared() > 0.0:
			# The push hit something: don't keep shoving into it.
			var n := get_slide_collision(0).get_normal()
			var into := Vector3(knock.x, 0.0, knock.z).dot(Vector3(n.x, 0.0, n.z))
			if into < 0.0:
				knock -= Vector3(n.x, 0.0, n.z) * into
		velocity.x = own.x
		velocity.z = own.y
		var ground2: float = _floor_y(_ground_y(global_position.x, global_position.z))
		if global_position.y < ground2:
			global_position.y = ground2
			velocity.y = 0.0
		if state in [State.IDLE, State.RECOVER, State.STAGGER, State.WINDUP, State.DEAD, State.STUNNED, State.TIED]:
			velocity.x = move_toward(velocity.x, 0.0, delta * 20.0)
			velocity.z = move_toward(velocity.z, 0.0, delta * 20.0)


func _is_fauna() -> bool:
	return cfg.has("fauna") and game != null and game.get("realism") != null


func _update_visual(delta: float) -> void:
	if visual != null and kind == "crab":
		visual.rotation.y = PI * 0.5 # crabs walk sideways
		var pinch := 0.0
		if state == State.WINDUP:
			pinch = -clampf(state_time / 0.45, 0.0, 1.0) * 0.6 # claws open wide...
		elif state == State.ATTACK:
			pinch = 1.0 # ...and snap shut
		EnemyVisuals.animate_crab(visual, age, Vector2(velocity.x, velocity.z).length(), pinch)
	elif visual != null and kind == "snake":
		var sp := Vector2(velocity.x, velocity.z).length()
		_snake_phase += delta * (1.5 + sp * 5.0)
		var body := visual.get_node_or_null("Body") as GeometryInstance3D
		if body != null:
			body.set_instance_shader_parameter("phase", _snake_phase)
		if state == State.WINDUP: # rears its head back before the strike
			visual.position.z = -0.15 * clampf(state_time / 0.4, 0.0, 1.0)
		else:
			visual.position.z = move_toward(visual.position.z, 0.0, delta * 2.0)
	elif visual != null and kind == "snap_jaw" and _snap_jaw_head >= 0:
		# the maw: opens through the wind-up, snaps shut on the bite
		var want := -0.55 if state == State.WINDUP else (0.8 if state == State.ATTACK else 0.0)
		_jaw = lerpf(_jaw, want, minf(1.0, delta * (14.0 if state == State.ATTACK else 5.0)))
		var rig := visual.find_children("", "Skeleton3D", true, false)
		if not rig.is_empty():
			(rig[0] as Skeleton3D).set_bone_pose_rotation(_snap_jaw_head, Quaternion(Vector3.RIGHT, _jaw))
	for b in _swarm_bees:
		var node: Node3D = b.node
		if not is_instance_valid(node):
			continue
		if state == State.DEAD and b.has("dir"): # dispersed: each bee flies off and fades
			node.position += (b.dir as Vector3) * delta
			node.scale = Vector3.ONE * clampf(fade, 0.01, 1.0)
			continue
		b.phase += delta * 6.0
		node.position = Vector3(cos(b.phase) * b.r, b.h + sin(b.phase * 1.7) * 0.2, sin(b.phase * 1.3) * b.r)
	if visual != null:
		# never a zero scale: a zero basis under the visual (lights, particles,
		# colliders) fails det == 0 on the transform flush; the node is
		# hidden once the fade ends instead (wave 4 final fix I2)
		visual.scale = _visual_base * (1.0 if not _fx_mats.is_empty() else clampf(fade, 0.01, 1.0))


# Ground under (x, z) for this enemy. Wolves (game/mountain/Wolf.gd) pass
# their own height as the reference, so inside Hang Dơi they stand on the
# tunnel floor instead of being lifted onto the mountain surface above it.
func _ground_y(x: float, z: float) -> float:
	return game._ground_height(x, z, floor_ref)


# ------------------------------------------------------------ senses
# Sight: within cfg.sight and a clear line from the eyes to the player's
# chest (houses, walls, rock block it; ghostly kinds and flyers see past
# them). Anything within HEAR_FRAC of sight is heard regardless. While the
# player is out of sight the enemy remembers where it last saw them.
# Eyes and ears, every SEE_EVERY s (returns true on those ticks, when the mind
# thinks). Sight: within its sight (longer when wary), inside its view cone
# unless already roused (then it looks all round), with a clear line (ghosts
# and flyers see through), and a far child takes temper.notice s of full view
# to be noticed. Ears: game.stimuli (_hear). Touch: closer than FEEL_NEAR.
func _sense(delta: float, dist: float, player_ok: bool) -> bool:
	if sees_player:
		unseen_for = 0.0
	else:
		unseen_for += delta
	_see_t -= delta
	if _see_t > 0.0:
		return false
	var tick := SEE_EVERY + rng.randf() * 0.05
	_see_t = tick
	var sight := float(cfg.sight) * (1.0 + 0.4 * wary)
	var xray := Types.is_ghostly(kind) or bool(cfg.get("fly", false))
	var view := false
	if player_ok and dist < sight:
		view = (_roused() or xray or _in_fov()) and (xray or dist < FEEL_NEAR or _clear_line())
	if player_ok and dist < FEEL_NEAR:
		awareness = 1.0
	elif view:
		var n := float(temper.get("notice", 0.0)) * clampf((dist / sight - 0.35) / 0.65, 0.0, 1.0)
		awareness = 1.0 if n <= 0.0 or _roused() else minf(1.0, awareness + tick / n)
	else:
		awareness = maxf(0.0, awareness - tick * 0.5)
	var saw := awareness >= 1.0 and player_ok
	if sees_player and not saw and suspect_t <= 0.0: # lost it: the last place it saw the child is a lead
		suspect_pos = last_seen
		suspect_t = LOSE_AFTER
	sees_player = saw
	if saw:
		last_seen = _player_pos()
		unseen_for = 0.0
	_hear(tick)
	return true


# Already roused: it looks all round, not only ahead.
func _roused() -> bool:
	return state in [State.ALERT, State.CHASE, State.WINDUP, State.ATTACK, State.RECOVER, State.STAGGER, State.HOLD, State.FLEE] or provoked_t > 0.0


func _in_fov() -> bool:
	var fov := float(temper.get("fov", 360.0))
	if fov >= 359.0:
		return true
	var to := _player_pos() - _here()
	to.y = 0.0
	if to.length() < 0.01:
		return true
	var fwd := Vector3(sin(rotation.y), 0.0, cos(rotation.y))
	return fwd.dot(to.normalized()) >= cos(deg_to_rad(fov * 0.5))


# What reached its ears since the last tick: footsteps and blows give a place
# to look; blasts scare it (by how near and strong); a call of its own kind
# says where a mate saw the child; a mate's panic scares it.
func _hear(tick: float) -> void:
	var st = game.get("stimuli")
	var crowd := 0.0
	if st != null:
		var here := _here()
		var hearing := float(temper.get("hearing", 1.0)) * (1.0 + 0.3 * wary)
		var list: Array = st.sensed(here, _heard_id, hearing, [], _src_id())
		_heard_id = int(st.latest_id())
		for s in list:
			var k := str(s.kind)
			var near := StimulusField.strength(s, here, hearing)
			match k:
				"step", "clash", "crash", "splash":
					_suspect(s.pos)
				"blast":
					_blast_acc += near * float(s.data.get("power", 1.0))
					_suspect(s.pos)
				"call":
					if str(s.data.get("kind", "")) == kind or (bool(temper.get("pack", false)) and str(s.data.get("pack", "")) == str(cfg.get("fauna", kind))):
						allies_t = 4.0
						if not sees_player:
							_suspect(s.data.get("at", s.pos))
				"panic":
					if str(s.data.get("kind", "")) == kind:
						_panic_acc += 1.0
				_:
					if k.begins_with("deed_"):
						_suspect(s.pos)
	if sees_player:
		crowd = float(maxi(0, _foes_near() - 1))
	fear = EnemyMind.fear_step(fear, tick, {"hurt": _hurt_acc, "blast": _blast_acc, "panic": _panic_acc, "crowd": crowd})
	_hurt_acc = 0.0
	_blast_acc = 0.0
	_panic_acc = 0.0


func _suspect(at) -> void:
	if not (at is Vector3):
		return
	suspect_pos = at
	suspect_t = SUSPECT_TIME


func _src_id() -> String:
	return "enemy:%d" % get_instance_id()


func _emit_stim(k: String, at: Vector3, r: float, data := {}) -> void:
	var st = game.get("stimuli") if game != null else null
	if st != null:
		st.emit(k, at, r, _src_id(), data)


# The child's side close by: the child and the friends near them (Friends.kids;
# a gang of kids makes a lone dog think twice).
func _foes_near() -> int:
	var n := 1
	var p := _player_pos()
	var f = game.get("friends")
	if f != null and f.get("kids") is Array:
		for k in f.kids:
			var node = k.get("node") if k is Dictionary else null
			if node is Node3D and is_instance_valid(node) and (node as Node3D).is_visible_in_tree() and (node as Node3D).global_position.distance_to(p) < 6.0:
				n += 1
	return n


# The mind's turn: a context from the senses, EnemyMind.decide, and the state
# that carries the choice out. Committed moves (wind-up, the blow, a stagger,
# being down) are never cut short.
func _think(dist: float, player_ok: bool) -> void:
	if not (state in [State.IDLE, State.PATROL, State.ALERT, State.CHASE, State.INVESTIGATE, State.HOLD, State.FLEE]):
		return
	var here := _here()
	var p := _player_pos()
	var mates := 0
	if spawner != null:
		for e in spawner.enemies:
			if e != self and is_instance_valid(e) and e.is_alive() and e.kind == kind and int(e.state) in [State.CHASE, State.HOLD, State.ALERT] \
					and e.global_position.distance_to(here) < 6.0:
				mates += 1
	var c := {
		"aware": sees_player and player_ok, "suspect": suspect_t > 0.0, "dist": dist,
		"home_dist": Vector2(here.x - home.x, here.z - home.z).length(), "leash": float(cfg.leash),
		"player_home": Vector2(p.x - home.x, p.z - home.z).length(),
		"hp_frac": hp / maxf(max_hp, 1.0), "fear": fear, "wary": wary, "notoriety": _notoriety(),
		"loud": _player_loud(), "provoked": provoked_t > 0.0, "cornered": _cornered_left > 0.0,
		"allies_close": mates, "allies_coming": allies_t > 0.0,
	}
	var d: Dictionary = EnemyMind.decide(temper, c)
	var act := str(d.act)
	if _mind_log and act != str(last_decision.get("act", "")):
		print("MIND %s %s -> %s (%s) fear=%.2f" % [name, State.keys()[state], act, d.why, fear])
	last_decision = {"act": act, "why": d.why, "fear": fear, "aware": c.aware, "t": age}
	match act:
		"attack":
			if state in [State.IDLE, State.PATROL, State.INVESTIGATE, State.HOLD, State.FLEE]:
				_set_state(State.ALERT)
				_call()
		"flee":
			if state != State.FLEE:
				_flee_from = p if (sees_player or provoked_t > 0.0) else (suspect_pos if suspect_t > 0.0 else p)
				_corner_from = here
				_corner_t = 0.0
				_set_state(State.FLEE)
		"hold", "stalk", "watch":
			_hold_r = 6.0 if act == "hold" else (float(temper.get("standoff", 5.0)) if act == "stalk" else -1.0)
			if state != State.HOLD:
				_set_state(State.HOLD)
				if act == "hold":
					_call()
		"investigate":
			if state != State.INVESTIGATE:
				_set_state(State.INVESTIGATE)
		"return":
			patrol_to = home
			if state != State.PATROL:
				_set_state(State.PATROL)
		_:
			if state in [State.CHASE, State.ALERT, State.INVESTIGATE, State.HOLD, State.FLEE]:
				patrol_to = home + Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4))
				_set_state(State.PATROL)


# Its alarm: a call others of its kind hear (temper.call metres) and come to
# look where it saw the child; without the stimuli (tests) the old pack wake-up.
func _call() -> void:
	if _call_t > 0.0:
		return
	_call_t = CALL_GAP
	var r := float(temper.get("call", 0.0))
	if game.get("stimuli") != null:
		if r > 0.0:
			_emit_stim("call", _here(), r, {"kind": kind, "pack": str(cfg.get("fauna", kind)), "at": last_seen})
	else:
		_raise_alarm()


# A crook fears a child known for catching crooks (profile/reputation).
func _notoriety() -> float:
	if str(temper.get("stance", "")) != "crook":
		return 0.0
	var core = game.get("core")
	if core == null or not core.has_method("get_at"):
		return 0.0
	return clampf(float(core.get_at("profile/reputation", 0)) / 40.0, 0.0, 1.0)


# The child runs (or rides) rather than walks: a skittish one bolts sooner.
func _player_loud() -> bool:
	var v = game.player.get("velocity")
	return v is Vector3 and Vector2((v as Vector3).x, (v as Vector3).z).length() > 3.4


# HOLD: keeps a ring of _hold_r round the child (a pack waiting for its mates,
# a curious fox creeping to its standoff), or stands and faces it (_hold_r < 0:
# a stag warning off, a rat frozen).
func _hold(to_player: Vector3, dist: float, delta: float) -> void:
	_face(to_player, delta)
	if _hold_r < 0.0:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	var p := _player_pos()
	if dist > _hold_r + 0.6:
		var spot := p + Vector3(sin(flank), 0.0, cos(flank)) * _hold_r
		_move_toward(spot, float(cfg.speed) * 0.7, delta)
		_face(to_player, delta)
	elif dist < _hold_r - 1.2:
		var away := _here() - p
		away.y = 0.0
		_move_toward(_here() + away.normalized() * 2.0, float(cfg.speed) * 0.6, delta)
		_face(to_player, delta)
	else:
		flank += delta * 0.35 # circles slowly
		velocity.x = 0.0
		velocity.z = 0.0


# FLEE: runs straight away from what scared it. Barely moving for CORNER_CHECK
# s means it is cornered (the mind then has it fight). A scare-off kind still
# truly afraid after ROUT_TIME s, or run past its leash afraid, is gone for good
# (rout); one that only kept its distance is not.
func _flee(delta: float) -> void:
	var here := _here()
	var away := here - _flee_from
	away.y = 0.0
	if away.length() < 0.05:
		away = Vector3(sin(rotation.y + PI), 0.0, cos(rotation.y + PI))
	_move_toward(here + away.normalized() * 8.0, float(cfg.run), delta)
	_corner_t += delta
	if _corner_t >= CORNER_CHECK:
		if here.distance_to(_corner_from) < float(cfg.run) * CORNER_CHECK * 0.25:
			_cornered_left = 2.5
		_corner_from = here
		_corner_t = 0.0
	if outcome != "scare" or routed:
		return
	# only real fear routs: an animal that merely kept its distance from a running
	# child (a fox, a rat) goes home past its leash instead (the mind's "return")
	var felt := EnemyMind.felt_fear(temper, {"fear": fear, "wary": wary, "hp_frac": hp / maxf(max_hp, 1.0)})
	if felt < float(temper.get("courage", 99.0)) * 0.8:
		return
	var gone := Vector2(here.x - home.x, here.z - home.z).length() > float(cfg.leash)
	if state_time >= ROUT_TIME or gone:
		rout()


# Driven off by fear rather than beaten: the same scare-off outcome (it runs
# away and is gone, its zone counts it, the quests count it as subdued), with
# half the KN and no loot.
func rout() -> void:
	if not is_alive() or outcome != "scare":
		return
	routed = true
	xp = int(round(float(xp) * 0.5))
	hp = 0.0
	_die()
	if combat != null:
		if combat.has_method("award_kn"):
			combat.award_kn(self, _here() + Vector3(0.0, 1.0, 0.0))
		if combat.has_signal("enemy_killed"):
			combat.enemy_killed.emit(self)


func _clear_line() -> bool:
	var space := get_world_3d().direct_space_state
	var eye := global_position + Vector3(0.0, 0.8, 0.0)
	var target := _player_pos() + Vector3(0.0, 1.0, 0.0)
	var q := PhysicsRayQueryParameters3D.create(eye, target, _steer_mask())
	q.exclude = _ray_exclude()
	return space.intersect_ray(q).is_empty()


# Wakes the rest of a pack: same-kind enemies within 16 m that are idling or
# patrolling come running to where this one saw the player.
func _raise_alarm() -> void:
	if spawner == null:
		return
	for e in spawner.enemies:
		if e == self or not is_instance_valid(e) or not e.is_alive() or e.kind != kind:
			continue
		if int(e.state) <= State.PATROL and e.global_position.distance_to(global_position) < 16.0:
			e.hear_alarm(last_seen)


func hear_alarm(at: Vector3) -> void:
	last_seen = at
	unseen_for = 0.0
	sees_player = true
	_see_t = SEE_EVERY
	_set_state(State.ALERT)


# Where to run while chasing: straight at the player up close or alone,
# else a spot on a ring round them at this enemy's own flank angle, so a
# pack fans out and closes in from several sides.
func _chase_point(dist: float) -> Vector3:
	var p := _player_pos()
	if dist < 3.2 or bool(cfg.get("fly", false)) or spawner == null:
		return p
	var mates := 0
	for e in spawner.enemies:
		if e != self and is_instance_valid(e) and e.is_alive() and e.kind == kind and int(e.state) == State.CHASE:
			mates += 1
	if mates == 0:
		return p
	var r := clampf(dist * 0.5, 2.0, 4.0)
	return p + Vector3(sin(flank), 0.0, cos(flank)) * r


# ------------------------------------------------------------ steering
# Itself and the child's body (a test's stand-in child has no body).
func _ray_exclude() -> Array:
	var ex: Array = [get_rid()]
	if game.player is CollisionObject3D:
		ex.append((game.player as CollisionObject3D).get_rid())
	return ex


func _steer_mask() -> int:
	return 1 | preload("res://RealismMountains.gd").TERRAIN_LAYER | preload("res://game/mountain/Cave.gd").CAVE_LAYER


# Feels FEEL m ahead at knee height; if something steep is in the way, tries
# headings to the preferred side, then the other side, and keeps the found
# one for a moment so it doesn't dither. Stuck for 1.5 s (barely moved while
# trying): flips side and hops. Also keeps a little room from pack mates.
func _steer(want: Vector3, delta: float) -> Vector3:
	if bool(cfg.get("fly", false)):
		return want
	var sep := Vector3.ZERO
	if spawner != null:
		for e in spawner.enemies:
			if e == self or not is_instance_valid(e) or not e.is_alive():
				continue
			var rel: Vector3 = global_position - e.global_position
			rel.y = 0.0
			var dl := rel.length()
			if dl > 0.01 and dl < 1.3:
				sep += rel / dl * (1.3 - dl)
	_stuck_t += delta
	if _stuck_t > 1.5:
		if global_position.distance_to(_stuck_from) < 0.4:
			_detour_side = -_detour_side
			_steer_t = 0.0
			if is_on_floor():
				velocity.y = 4.5
		_stuck_t = 0.0
		_stuck_from = global_position
	_steer_t -= delta
	if _steer_t <= 0.0:
		_steer_t = STEER_EVERY
		_steer_dir = want
		if _blocked(want):
			for deg: float in [35.0, 70.0, 105.0, -35.0, -70.0, -105.0, 150.0]:
				var d := want.rotated(Vector3.UP, deg_to_rad(deg) * _detour_side)
				if not _blocked(d):
					_steer_dir = d
					break
	var out := _steer_dir + sep * 0.8
	out.y = 0.0
	return out.normalized() if out.length() > 0.01 else want


func _blocked(dir: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var from := global_position + Vector3(0.0, 0.45, 0.0)
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * (FEEL + hit_radius), _steer_mask())
	q.exclude = _ray_exclude()
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return false
	return (hit.normal as Vector3).y < 0.6 # a walkable slope isn't a wall


# The valley keeps its old floor at 0; out in the world the ground (beach,
# riverbank) may go below sea level.
func _floor_y(h: float) -> float:
	var p := global_position
	var wt = game.world_terrain
	if wt != null and wt.ok and wt.covers(p.x, p.z) and not (wt.core as Rect2).has_point(Vector2(p.x, p.z)):
		return h
	return maxf(h, 0.0)

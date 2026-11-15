extends Node3D
# game/life/SchoolDay.gd — lessons in lớp 3A (3c Task 3). The classroom in the
# imported school is an empty shell behind a shut door, so this opens the 3A
# door and furnishes the room: the blackboard with its slogan, the teacher's
# table, five rows of two-seater desks and benches, and the player's seat
# with a name card ("Chỗ của em"). During class hours (06:30–17:00 by the
# game clock) the teacher (cô giáo, an adult woman in áo dài) stands at the
# board and a few pupils sit at their desks. E at the seat sits the player
# down and opens LessonPanel; a finished lesson pays 8 KN and 2 xu per
# correct answer (5/5 also earns a Vở), completes the daily "Học một tiết"
# quest, and starts a 30-real-minute cooldown (unix time, so it runs on
# while the game is closed). Hooks in SceneRebuilder live in _school_*.

const LessonBank = preload("res://game/life/school/LessonBank.gd")
const LessonPanel = preload("res://game/life/school/LessonPanel.gd")
const R := preload("res://Realism.gd")
const MeshyFit = preload("res://game/world/MeshyFit.gd")
const SchoolFix = preload("res://game/life/school/SchoolFix.gd")

const OPEN_MIN := 390.0 # 06:30
const CLOSE_MIN := 1020.0 # 17:00
const COOLDOWN := 1800.0 # 30 real minutes
const XP_PER := 8
const XU_PER := 2
const INTERACT_RANGE := 1.0

# Lớp 3A: the walls' inner faces (x -43.87..-38.13, z -94.87..-83.13); its
# door in the east wall (x -37.81, z -90..-88) opens onto the verandah.
const ROOM := Rect2(-43.87, -94.87, 5.74, 11.74)
const FLOOR_Y := 0.16
const CEILING_Y := 3.05
const DOOR := Vector3(-37.81, 0.0, -89.0)
const DOOR_BOX := AABB(Vector3(-37.95, 0.1, -89.95), Vector3(0.3, 2.7, 1.9))
const BOARD := Vector3(-41.0, 1.1, -94.84) # bottom-centre of the blackboard
const TEACHER := Vector3(-39.55, FLOOR_Y, -93.75)
const TEACHER_DESK := Vector3(-42.55, FLOOR_Y, -93.0)
# two columns of two-seater desks (bàn đôi) facing the board (-z)
const DESK_X := [-42.45, -40.15]
const DESK_Z := [-91.4, -89.8, -88.2, -86.6, -85.0]
const DESK_W := 1.2
# the Meshy desk-and-bench pair (assets/meshy/school/school_desk_pair, fit.json
# size 1.2 x 0.6 x 0.74): its measured desk top, bench top and bench offset
const DESK_D := 0.43
const DESK_H := 0.6
const BENCH_H := 0.34
const BENCH_BACK := 0.39 # bench centre behind the desk centre (+z)
const DESK_PAIR_Z := 0.155 # the pair's origin behind its desk's centre (+z)
const SEAT_DX := 0.3 # the two places on a bench
# the rig's root sits this far behind the bench centre in Sitting_Idle
const SIT_ROOT_BACK := 0.0
const PLAYER_DESK := [1, 1] # column, row: east column, second row
const PLAYER_SIDE := 1.0 # the aisle-side place
# [column, row, side, model, seed] — classmates at their desks
const PUPILS := [
	[1, 1, -1.0, "00013_Person_024", 24],
	[0, 0, -1.0, "00014_Person_025", 25],
	[0, 0, 1.0, "00015_Person_026", 26],
	[1, 0, 1.0, "00016_Person_027", 27],
	[0, 1, 1.0, "00018_Person_029", 29],
	[1, 2, -1.0, "00020_Person_031", 31],
	[0, 2, -1.0, "00017_Person_028", 28],
]

var game: Node = null
var root: Node3D = null
var teacher: Node3D = null
var pupils: Array = [] # wrapper Node3Ds
var fill: OmniLight3D = null
var panel: Node = null
var seated := false
var lesson_last_unix := -1.0
var now_override := -1.0 # tests: pins "now" instead of the clock
var rng := RandomNumberGenerator.new()

var _teacher_info: Dictionary = {}
var _unblock_ms := 0
var _tick := 0.0
var _present := true
var _mats := {}
var _st := {}


var _sit_token := 0 # bumps on each sit / faint: a stale 0.6 s timer opens nothing

func setup(g: Node) -> void:
	game = g
	rng.randomize()
	if game == null or not ("scene_root" in game) or game.scene_root == null:
		return
	root = Node3D.new()
	root.name = "Lop3A"
	game.scene_root.add_child(root)
	_open_door()
	SchoolFix.open_doorway(game)
	print("SCHOOL gable walls built: %d" % SchoolFix.gables(game))
	_mark_class()
	_furnish()
	_build_teacher()
	_build_pupils()
	_update_presence(true)
	# Fainting in the 0.6 s before the panel opens cancels the sit cleanly
	# (final fix M-school-faint): no panel, no step to the aisle, the lock
	# released for the respawn.
	var combat = game.get("combat")
	if combat != null and combat.has_signal("fainted"):
		combat.fainted.connect(_on_fainted)


# --- Rules (pure enough for headless tests) ---

static func is_open(minute: float) -> bool:
	return minute >= OPEN_MIN and minute < CLOSE_MIN


func now() -> float:
	if now_override >= 0.0:
		return now_override
	if game != null and "clock" in game and game.clock != null:
		return game.clock.unix()
	return Time.get_unix_time_from_system()


func _minute() -> float:
	if game != null and "clock" in game and game.clock != null:
		return game.clock.minute()
	return float(game.minute) if game != null and "minute" in game else 0.0


# Seconds of cooldown left (0 when a lesson may start).
func cooldown_left() -> float:
	if lesson_last_unix < 0.0:
		return 0.0
	return maxf(0.0, lesson_last_unix + COOLDOWN - now())


# The local calendar day of a unix time, the same formula as
# GameClock.real_day_index().
static func day_of(unix: float) -> int:
	return int(floor((unix + Time.get_time_zone_from_system().bias * 60.0 - 1767225600.0) / 86400.0))


# Has today's lesson been finished? (The door arrow over lớp 3A shows only
# while it has not. It used to be the "lessonTask" line of the old HUD list.)
func lesson_done_today() -> bool:
	return lesson_last_unix >= 0.0 and day_of(lesson_last_unix) == day_of(now())


# Why E at the seat can't start a lesson right now, or "" if it can.
func refusal() -> String:
	if not is_open(_minute()):
		return "Giờ này lớp nghỉ rồi."
	var left := cooldown_left()
	if left > 0.0:
		return "Em vừa học xong, nghỉ chút đã (còn %d phút)." % maxi(1, int(ceil(left / 60.0)))
	return ""


# Pays out a finished lesson and starts the cooldown. Returns what was given.
func finish_lesson(correct: int) -> Dictionary:
	correct = clampi(correct, 0, LessonBank.QUESTIONS)
	var xp := correct * XP_PER
	var xu := correct * XU_PER
	var vo := 0
	lesson_last_unix = now()
	if game != null:
		if "stats" in game and game.stats != null and xp > 0:
			game.stats.add_xp(xp)
		if "inventory" in game and game.inventory != null and xu > 0:
			game.inventory.add_coins(xu)
		if correct == LessonBank.QUESTIONS:
			if game.has_method("give_item"):
				vo = game.give_item("vo", 1, false)
			elif "inventory" in game and game.inventory != null:
				vo = game.inventory.add("vo", 1)
		if game.has_method("save_now"):
			game.save_now()
	# W1.14: the lesson is a diary line (spec §3.2 school_day).
	var dsvc = game.get("service") if game != null else null
	if dsvc != null:
		dsvc.request("diary_note", {"key": "school_day", "args": {"correct": correct, "total": LessonBank.QUESTIONS}})
	return {"correct": correct, "xp": xp, "xu": xu, "vo": vo}


func to_dict() -> Dictionary:
	return {"lesson_last_unix": lesson_last_unix}


func from_dict(d: Dictionary) -> void:
	lesson_last_unix = float(d.get("lesson_last_unix", -1.0))


# --- Interaction (polled by SceneRebuilder._school_interact/_prompt) ---

func seat_point() -> Vector3:
	return _seat(PLAYER_DESK[0], PLAYER_DESK[1], PLAYER_SIDE)


func _seat(col: int, row: int, side: float) -> Vector3:
	return Vector3(float(DESK_X[col]) + side * SEAT_DX, FLOOR_Y, float(DESK_Z[row]) + BENCH_BACK + SIT_ROOT_BACK)


func near_seat(player_pos: Vector3) -> bool:
	var s := seat_point()
	return Vector2(player_pos.x - s.x, player_pos.z - s.z).length() <= INTERACT_RANGE


func prompt(player_pos: Vector3) -> String:
	if seated:
		return ""
	if not near_seat(player_pos):
		# at the doorway: which class is the player's
		if Vector2(player_pos.x - DOOR.x, player_pos.z - DOOR.z).length() < 4.0 and player_pos.x > ROOM.end.x - 0.2 or (ROOM.has_point(Vector2(player_pos.x, player_pos.z)) and Vector2(player_pos.x - DOOR.x, player_pos.z - DOOR.z).length() < 4.5):
			return "Lớp 3A là lớp của em · vào trong, đến bàn có thẻ tên rồi bấm E" if is_open(_minute()) else "Lớp 3A là lớp của em · giờ này lớp nghỉ"
		return ""
	return "E · Vào học" if refusal() == "" else "E · Chỗ của em"


func interact(player_pos: Vector3) -> bool:
	if seated:
		return true
	if not near_seat(player_pos):
		return false
	if ("flying" in game and game.flying) or ("stats" in game and game.stats != null and game.stats.dead):
		return false
	var why := refusal()
	if why != "":
		if game != null and game.has_method("_toast"):
			game._toast(why)
		return true
	sit()
	return true


# While seated (and a beat after standing) the game's action keys are off:
# keys 1–4 answer, so tool cycling and E must not fire (3c Task 3).
func blocks_input() -> bool:
	return seated or Time.get_ticks_msec() < _unblock_ms


func sit() -> void:
	if seated or game == null:
		return
	if game.audio != null:
		game.audio.play_sfx("school_bell")
	seated = true
	var s := seat_point()
	if "movement_locked" in game:
		game.movement_locked = true
	if "player" in game and game.player != null:
		game.player.position = Vector3(s.x, s.y + 0.02, s.z)
		game.player.velocity = Vector3.ZERO
		if game.has_method("notify_teleport"):
			game.notify_teleport()
	if "heading_angle" in game:
		game.heading_angle = PI # facing the board (-z)
	if "player_visual" in game and game.player_visual != null:
		game.player_visual.rotation = Vector3(0.0, PI, 0.0)
	if "player_skills" in game and game.player_skills != null:
		game.player_skills.play_clip("Sitting_Idle", 1e6)
	_player_pose("Sitting_Idle")
	# let the sit settle (and the camera glide in) before the panel pauses
	# the tree, like Home's chest
	_sit_token += 1
	var token := _sit_token
	if is_inside_tree():
		get_tree().create_timer(0.6).timeout.connect(func():
			if token == _sit_token:
				open_panel())
	else:
		open_panel()


func _dead() -> bool:
	return game != null and "stats" in game and game.stats != null and bool(game.stats.dead)


func _on_fainted() -> void:
	if not seated or (panel != null and is_instance_valid(panel)):
		return
	_sit_token += 1 # the pending open_panel is void
	seated = false
	if "player_skills" in game and game.player_skills != null:
		game.player_skills.play_clip("", 0.0)
	if "movement_locked" in game:
		game.movement_locked = false


func open_panel() -> void:
	if not seated or _dead() or (panel != null and is_instance_valid(panel)):
		return
	if game.audio != null:
		game.audio.play_sfx("chalk")
	var p := LessonPanel.new()
	var hud = game.get_node_or_null("HUD") if game != null and game.has_method("get_node_or_null") else null
	if hud != null and "root" in hud and hud.root != null:
		hud.root.add_child(p)
	else:
		add_child(p)
	panel = p
	p.closed.connect(func():
		if panel == p:
			panel = null
		stand_up())
	p.open(game, self, LessonBank.make_lesson(rng))


func stand_up() -> void:
	if not seated:
		return
	seated = false
	_unblock_ms = Time.get_ticks_msec() + 300
	if game == null:
		return
	if "player_skills" in game and game.player_skills != null:
		game.player_skills.play_clip("Idle", 0.0)
	_player_pose("Idle")
	if "player" in game and game.player != null:
		var s := seat_point()
		# step out into the aisle beside the bench
		game.player.position = Vector3(s.x + 0.75 * PLAYER_SIDE, s.y + 0.05, s.z)
		game.player.velocity = Vector3.ZERO
		if game.has_method("notify_teleport"):
			game.notify_teleport()
	if "movement_locked" in game:
		game.movement_locked = false


# SceneRebuilder skips the player's animation update while movement_locked,
# so the seated pose is driven here directly (play_clip above keeps
# _player_anim() agreeing once the lock lifts).
func _player_pose(anim: String) -> void:
	if "realism" in game and game.realism != null and "player_rig" in game and not game.player_rig.is_empty():
		game.realism.animate(game.player_rig, anim)


# Third-person camera in the classroom: kept inside the walls and under the
# ceiling; seated, it looks over the player's shoulder toward the board.
func camera_clamp(target: Vector3, desired: Vector3) -> Vector3:
	if not ROOM.has_point(Vector2(target.x, target.z)):
		return desired
	if seated:
		var s := seat_point()
		return Vector3(s.x + 0.5 * PLAYER_SIDE, FLOOR_Y + 1.45, s.z + 1.25)
	var inner := ROOM.grow(-0.3)
	var p := Vector2(clampf(desired.x, inner.position.x, inner.end.x), clampf(desired.z, inner.position.y, inner.end.y))
	var t := Vector2(target.x, target.z)
	if p.distance_to(t) < 1.3:
		var away := inner.get_center() - t
		if away.length() < 0.1:
			away = Vector2(0.0, 1.0)
		p = t + away.normalized() * 1.3
		p = Vector2(clampf(p.x, inner.position.x, inner.end.x), clampf(p.y, inner.position.y, inner.end.y))
	return Vector3(p.x, clampf(desired.y, FLOOR_Y + 1.0, CEILING_Y - 0.25), p.y)


func _process(delta: float) -> void:
	if _marker != null and _marker.visible:
		_marker_t += delta
		_marker.rotation.y += delta * 1.8
		_marker.position.y = MARKER_POS.y + sin(_marker_t * 2.4) * 0.14
	_tick -= delta
	if _tick > 0.0:
		return
	_tick = 1.0
	_update_presence(false)
	_update_marker()
	if fill != null:
		var nb: float = game.realism.night_blend if game != null and "realism" in game and game.realism != null and "night_blend" in game.realism else 0.0
		fill.light_energy = lerpf(1.1, 0.0, nb)
		fill.visible = nb < 0.9


# The teacher paces the front of the room during class (village life: NPC
# schedules): a few steps along the board, then stops, turned to the class,
# and talks. The pupils stay at their desks (the lesson is tied to the seat).
const TEACHER_PACE := [-41.1, -39.3] # x along the front (clear of her table), z = TEACHER.z
var _pace_to := -1.0
var _pace_wait := 3.0

func _physics_process(delta: float) -> void:
	if teacher == null or not is_instance_valid(teacher) or not teacher.visible or _teacher_info.is_empty():
		return
	var chars = game.realism.characters if game != null and "realism" in game and game.realism != null else null
	if chars == null:
		return
	if _pace_wait > 0.0:
		_pace_wait -= delta
		teacher.rotation.y = lerp_angle(teacher.rotation.y, 0.0, minf(1.0, delta * 3.0)) # facing the class (+z)
		if _pace_wait <= 0.0:
			_pace_to = lerpf(TEACHER_PACE[0], TEACHER_PACE[1], rng.randf())
		return
	var dx := _pace_to - teacher.position.x
	if absf(dx) < 0.05:
		_pace_wait = 4.0 + rng.randf() * 8.0
		chars.play(_teacher_info, "Idle_Talking")
		return
	var step := signf(dx) * minf(absf(dx), 0.55 * delta)
	teacher.position.x += step
	teacher.rotation.y = lerp_angle(teacher.rotation.y, PI * 0.5 * signf(dx), minf(1.0, delta * 6.0))
	chars.play(_teacher_info, "Walk", 0.55 / 1.2)


# The teacher and classmates are in class only during school hours.

func _update_presence(force: bool) -> void:
	var present := is_open(_minute())
	if present == _present and not force:
		return
	_present = present
	for n in [teacher] + pupils:
		if n != null and is_instance_valid(n):
			n.visible = present
			n.process_mode = Node.PROCESS_MODE_INHERIT if present else Node.PROCESS_MODE_DISABLED


# --- "Which class is mine?": lớp 3A's sign is gold with "lớp của em" on it,
# and a gold arrow turns over its door while today's lesson is still to do.

const MARKER_POS := Vector3(-36.6, 4.55, -89.0)
var _marker: Node3D = null
var _marker_t := 0.0


func _mark_class() -> void:
	# the sign plate: gold, the letters dark red
	for mi in game.scene_root.find_children("mesh_*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var ab: AABB = m.global_transform * m.get_aabb()
		if m.mesh != null and ab.size.x < 0.2 and absf(ab.get_center().x + 37.75) < 0.2 and absf(ab.get_center().z + 89.0) < 0.3 and ab.size.z > 2.4 and ab.size.z < 2.9:
			var gold := StandardMaterial3D.new()
			gold.albedo_color = Color(0.9, 0.7, 0.16)
			gold.roughness = 0.55
			gold.metallic_specular = 0.6
			m.material_override = gold
	for item in game.world_labels:
		var l := item.node as Label3D
		if l != null and l.text == "LỚP 3A":
			l.modulate = Color(0.42, 0.05, 0.03)
	_marker = Node3D.new()
	_marker.name = "Lop3A marker"
	var cone := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.34
	cm.bottom_radius = 0.0
	cm.height = 0.7
	cm.radial_segments = 4
	cone.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.8, 0.15)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.72, 0.1)
	mat.emission_energy_multiplier = 1.6
	mat.roughness = 0.4
	cone.material_override = mat
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.add_child(cone)
	var stem := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.16, 0.5, 0.16)
	stem.mesh = sm
	stem.position.y = 0.6
	stem.material_override = mat
	stem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_marker.add_child(stem)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.8, 0.3)
	glow.light_energy = 0.9
	glow.omni_range = 4.0
	glow.shadow_enabled = false
	_marker.add_child(glow)
	_marker.position = MARKER_POS
	_marker.visible = false
	game.scene_root.add_child(_marker)


func _update_marker() -> void:
	if _marker == null or game == null or game.player == null:
		return
	var pp: Vector3 = game.player.global_position
	var near := Vector2(pp.x - DOOR.x, pp.z - DOOR.z).length() < 70.0
	var todo := not lesson_done_today() and is_open(_minute()) and cooldown_left() <= 0.0
	_marker.visible = near and todo and not seated and not ROOM.has_point(Vector2(pp.x, pp.z))


# --- The door: the imported 3A door is shut and solid; swing it open onto
# the verandah (rotate its triangles about the hinge) and drop its collider.

func _open_door() -> void:
	var hinge := Vector3(DOOR.x, 0.0, DOOR_BOX.position.z + 0.06)
	var turn := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3.ZERO)
	var swing := Transform3D(Basis.IDENTITY, hinge) * turn * Transform3D(Basis.IDENTITY, -hinge)
	for mi in game.scene_root.find_children("", "MeshInstance3D", true, false):
		if mi.mesh == null or not (mi.mesh is ArrayMesh) or root.is_ancestor_of(mi):
			continue
		var gb: AABB = mi.global_transform * mi.get_aabb()
		if not gb.intersects(DOOR_BOX) or gb.size.length() > 120.0:
			continue
		_swing_triangles(mi, swing)
	var col: Node = game.scene_root.get_node_or_null("Collision")
	if col != null:
		for body in col.get_children():
			if body is StaticBody3D and Vector2(body.position.x - DOOR.x, body.position.z - DOOR.z).length() < 0.15:
				body.queue_free()


# Rebuilds `mi`'s mesh with every triangle lying wholly inside DOOR_BOX moved
# by `swing` (world space). Other triangles are untouched.
func _swing_triangles(mi: MeshInstance3D, swing: Transform3D) -> void:
	var mesh := mi.mesh as ArrayMesh
	var xf := mi.global_transform
	var inv := xf.affine_inverse()
	var local_swing := inv * swing * xf
	var out := ArrayMesh.new()
	var changed := false
	for sfc in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(sfc)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx = arrays[Mesh.ARRAY_INDEX]
		var tris: int = (idx.size() if idx != null else verts.size()) / 3
		var move := {}
		for t in tris:
			var inside := true
			for k in 3:
				var vi: int = idx[t * 3 + k] if idx != null else t * 3 + k
				if not DOOR_BOX.has_point(xf * verts[vi]):
					inside = false
					break
			if inside:
				for k in 3:
					move[idx[t * 3 + k] if idx != null else t * 3 + k] = true
		if not move.is_empty():
			changed = true
			var nrm = arrays[Mesh.ARRAY_NORMAL]
			var tan = arrays[Mesh.ARRAY_TANGENT]
			for vi in move:
				verts[vi] = local_swing * verts[vi]
				if nrm != null:
					nrm[vi] = (local_swing.basis * nrm[vi]).normalized()
				if tan != null:
					var tv := local_swing.basis * Vector3(tan[vi * 4], tan[vi * 4 + 1], tan[vi * 4 + 2])
					tan[vi * 4] = tv.x
					tan[vi * 4 + 1] = tv.y
					tan[vi * 4 + 2] = tv.z
			arrays[Mesh.ARRAY_VERTEX] = verts
			if nrm != null:
				arrays[Mesh.ARRAY_NORMAL] = nrm
			if tan != null:
				arrays[Mesh.ARRAY_TANGENT] = tan
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(sfc), arrays)
		out.surface_set_material(sfc, mesh.surface_get_material(sfc))
	if changed:
		mi.mesh = out


# --- Furniture (procedural; clockwise front faces, generate_normals) ---

func _recipe(key: String) -> Dictionary:
	match key:
		"wood": return {"base": Color(0.46, 0.31, 0.18), "top": R.WOOD, "side": R.WOOD, "tint": 0.9, "rough": 0.8}
		"wood_dark": return {"base": Color(0.3, 0.19, 0.11), "top": R.WOOD, "side": R.WOOD, "tint": 0.92, "rough": 0.75}
		"board": return {"base": Color(0.1, 0.2, 0.16), "top": R.PAINT, "side": R.PAINT, "tint": 1.0, "rough": 0.95, "spec": 0.2}
		"banner": return {"base": Color(0.62, 0.1, 0.08), "top": R.FABRIC, "side": R.FABRIC, "tint": 0.95}
		"card": return {"base": Color(0.93, 0.92, 0.86), "top": R.PAINT, "side": R.PAINT, "tint": 1.0, "rough": 0.9}
		"chalk": return {"base": Color(0.92, 0.92, 0.9), "top": R.PAINT, "side": R.PAINT, "tint": 1.0}
	return {"base": Color(0.6, 0.6, 0.6)}


func _mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var m: Material
	var p := _recipe(key)
	var rl = game.realism if game != null and "realism" in game else null
	if rl != null and "albedo_layers" in rl and rl.albedo_layers != null:
		m = rl._surface(p)
	else:
		var sm := StandardMaterial3D.new()
		sm.albedo_color = p.get("base", Color(0.6, 0.6, 0.6))
		m = sm
	_mats[key] = m
	return m


func _st_for(key: String) -> SurfaceTool:
	if not _st.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[key] = st
	return _st[key]


func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	if (a - c).cross(a - b).dot(outward) < 0.0:
		var t := b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func _box(key: String, lo: Vector3, hi: Vector3) -> void:
	var st := _st_for(key)
	var c := (lo + hi) * 0.5
	var h := (hi - lo) * 0.5
	var ax := Vector3(h.x, 0, 0)
	var ay := Vector3(0, h.y, 0)
	var az := Vector3(0, 0, h.z)
	for f in [[ax, ay, az], [-ax, ay, az], [ay, az, ax], [-ay, az, ax], [az, ax, ay], [-az, ax, ay]]:
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		_tri(st, c + n - u - v, c + n + u - v, c + n + u + v, n)
		_tri(st, c + n - u - v, c + n + u + v, c + n - u + v, n)


func _commit() -> void:
	for key in _st:
		var st: SurfaceTool = _st[key]
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.name = "Lop3A_" + str(key)
		mi.mesh = st.commit()
		mi.material_override = _mat(key)
		root.add_child(mi)
	_st.clear()


func _collider(lo: Vector3, hi: Vector3, body: StaticBody3D) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = hi - lo
	cs.shape = bs
	cs.position = (lo + hi) * 0.5
	body.add_child(cs)


func _furnish() -> void:
	var body := StaticBody3D.new()
	body.name = "Lop3ACollision"
	root.add_child(body)
	var f := FLOOR_Y
	var meshy := MeshyFit.has("school_desk_pair") and MeshyFit.has("blackboard") and MeshyFit.has("teacher_desk")
	# blackboard: dark green slate in a wooden frame, a chalk ledge below (the
	# Meshy board when it is in: 2.4 m, its own frame and ledge)
	var bw := 2.7
	var bh := 1.15
	var bz := BOARD.z
	var face := bz + 0.05 # where the chalk writing sits: just off the slate
	if meshy:
		var bb: AABB = MeshyFit.fitted("blackboard").aabb
		bw = bb.size.x * 0.92
		bh = bb.size.y * 0.8
		_piece("blackboard", Vector3(BOARD.x, BOARD.y - bb.size.y * 0.12, bz + bb.size.z * 0.5), 0.0, body)
		face = bz + bb.size.z * 0.5 + 0.03
	else:
		_box("wood_dark", Vector3(BOARD.x - bw * 0.5 - 0.06, BOARD.y - 0.06, bz), Vector3(BOARD.x + bw * 0.5 + 0.06, BOARD.y + bh + 0.06, bz + 0.03))
		_box("board", Vector3(BOARD.x - bw * 0.5, BOARD.y, bz + 0.03), Vector3(BOARD.x + bw * 0.5, BOARD.y + bh, bz + 0.045))
		_box("wood_dark", Vector3(BOARD.x - bw * 0.5, BOARD.y - 0.05, bz + 0.03), Vector3(BOARD.x + bw * 0.5, BOARD.y - 0.02, bz + 0.12))
		_box("chalk", Vector3(BOARD.x + 0.6, BOARD.y - 0.02, bz + 0.07), Vector3(BOARD.x + 0.68, BOARD.y + 0.0, bz + 0.085))
		_box("chalk", Vector3(BOARD.x + 0.75, BOARD.y - 0.02, bz + 0.065), Vector3(BOARD.x + 0.8, BOARD.y + 0.0, bz + 0.08))
	# slogan banner above the board
	_box("banner", Vector3(BOARD.x - 1.35, 2.6, bz), Vector3(BOARD.x + 1.35, 2.94, bz + 0.02))
	# the teacher's table (bàn giáo viên), the class cabinet at the back
	var t := TEACHER_DESK
	if meshy:
		# the model's front (its drawer side) toward the class, its chair on the board side
		_piece("teacher_desk", Vector3(t.x, f, t.z), 0.0, body)
		_piece("class_cabinet", Vector3(ROOM.position.x + 0.85, f, ROOM.end.y - 0.3), PI, body)
		for cx in DESK_X:
			for dz in DESK_Z:
				_piece_desk(float(cx), float(dz), body)
	else:
		_furnish_drawn(t, f, body)
	_commit()
	_furnish_rest(f, bw, bh, bz, face)


# The drawn-in-code teacher's table and pupils' desks (no Meshy models).
func _furnish_drawn(t: Vector3, f: float, body: StaticBody3D) -> void:
	_box("wood", Vector3(t.x - 0.6, f + 0.72, t.z - 0.3), Vector3(t.x + 0.6, f + 0.76, t.z + 0.3))
	_box("wood", Vector3(t.x - 0.58, f + 0.12, t.z + 0.24), Vector3(t.x + 0.58, f + 0.72, t.z + 0.27)) # front panel, toward the class
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_box("wood", Vector3(t.x + sx * 0.55 - 0.03, f, t.z + sz * 0.25 - 0.03), Vector3(t.x + sx * 0.55 + 0.03, f + 0.72, t.z + sz * 0.25 + 0.03))
	_collider(Vector3(t.x - 0.6, f, t.z - 0.3), Vector3(t.x + 0.6, f + 0.76, t.z + 0.3), body)
	_box("card", Vector3(t.x - 0.25, f + 0.76, t.z - 0.1), Vector3(t.x + 0.05, f + 0.8, t.z + 0.12)) # a stack of exercise books
	# pupil desks (bàn đôi) and benches
	for cx in DESK_X:
		for dz in DESK_Z:
			_desk(float(cx), float(dz), body)


# A Meshy piece standing at `at` (its base centre), turned by yaw, with the
# colliders of its own shape on the room's body.
func _piece(name: String, at: Vector3, yaw: float, body: StaticBody3D) -> void:
	var mi := MeshyFit.instance(name)
	if mi == null:
		return
	var xf := Transform3D(Basis(Vector3.UP, yaw), at)
	mi.transform = xf
	root.add_child(mi)
	for sh: Array in MeshyFit.shapes(name):
		var cs := CollisionShape3D.new()
		cs.shape = sh[1]
		cs.transform = xf * (sh[0] as Transform3D)
		body.add_child(cs)


# A Meshy desk-and-bench pair for the desk at (cx, dz): only the desk collides
# (the pupils and the player sit on the bench and step in over it), like the
# drawn desks.
func _piece_desk(cx: float, dz: float, body: StaticBody3D) -> void:
	var mi := MeshyFit.instance("school_desk_pair")
	if mi == null:
		return
	mi.position = Vector3(cx, FLOOR_Y, dz + DESK_PAIR_Z)
	root.add_child(mi)
	_collider(Vector3(cx - DESK_W * 0.5, FLOOR_Y, dz - DESK_D * 0.5), Vector3(cx + DESK_W * 0.5, FLOOR_Y + DESK_H, dz), body)


func _furnish_rest(f: float, bw: float, bh: float, bz: float, face: float) -> void:
	# chalk writing and the banner's text
	var chalk := _text("Lớp 3A\nTiết học hôm nay\nToán · Chính tả · Tiếng Việt · TN–XH", Vector3(BOARD.x, BOARD.y + bh * 0.55, face), 44, Color(0.93, 0.94, 0.9, 0.92), 0.0026)
	chalk.outline_size = 0
	var slogan := _text("TIÊN HỌC LỄ – HẬU HỌC VĂN", Vector3(BOARD.x, 2.77, bz + 0.025), 44, Color(0.98, 0.84, 0.3), 0.0034)
	slogan.outline_size = 0
	# the player's seat: a folded name card on the desk
	var s := seat_point()
	var card_z := float(DESK_Z[PLAYER_DESK[1]]) + DESK_D * 0.5 - 0.1
	_box("card", Vector3(s.x - 0.13, f + DESK_H, card_z - 0.03), Vector3(s.x + 0.13, f + DESK_H + 0.075, card_z + 0.0))
	_commit()
	var name_card := _text("Chỗ của em", Vector3(s.x, f + DESK_H + 0.038, card_z + 0.004), 40, Color(0.12, 0.2, 0.45), 0.00058)
	name_card.outline_size = 0
	name_card.name = "ChoCuaEm"
	# daylight fill: the room has only small windows on the verandah side
	fill = OmniLight3D.new()
	fill.name = "Lop3A daylight fill"
	fill.position = Vector3(ROOM.get_center().x, 2.7, ROOM.get_center().y - 1.5)
	fill.light_color = Color(1.0, 0.97, 0.92)
	fill.omni_range = 7.5
	fill.omni_attenuation = 0.7
	fill.light_energy = 1.1
	fill.light_specular = 0.15
	fill.shadow_enabled = false
	fill.distance_fade_enabled = true
	fill.distance_fade_begin = 25.0
	fill.distance_fade_length = 8.0
	root.add_child(fill)


func _desk(cx: float, dz: float, body: StaticBody3D) -> void:
	var f := FLOOR_Y
	var hw := DESK_W * 0.5
	var hd := DESK_D * 0.5
	# top, front modesty board (toward the board), shelf and end panels
	_box("wood", Vector3(cx - hw, f + DESK_H - 0.035, dz - hd), Vector3(cx + hw, f + DESK_H, dz + hd))
	_box("wood", Vector3(cx - hw + 0.02, f + 0.25, dz - hd), Vector3(cx + hw - 0.02, f + DESK_H - 0.035, dz - hd + 0.02))
	_box("wood", Vector3(cx - hw + 0.03, f + DESK_H - 0.16, dz - hd + 0.02), Vector3(cx + hw - 0.03, f + DESK_H - 0.14, dz + hd - 0.08))
	for sx in [-1.0, 1.0]:
		_box("wood_dark", Vector3(cx + sx * (hw - 0.02) - 0.02, f, dz - hd), Vector3(cx + sx * (hw - 0.02) + 0.02, f + DESK_H - 0.035, dz + hd))
	_collider(Vector3(cx - hw, f, dz - hd), Vector3(cx + hw, f + DESK_H, dz), body)
	# bench (ghế băng) behind it
	var bz := dz + BENCH_BACK
	_box("wood", Vector3(cx - hw, f + BENCH_H - 0.035, bz - 0.13), Vector3(cx + hw, f + BENCH_H, bz + 0.13))
	for sx in [-1.0, 1.0]:
		_box("wood_dark", Vector3(cx + sx * (hw - 0.06) - 0.025, f, bz - 0.11), Vector3(cx + sx * (hw - 0.06) + 0.025, f + BENCH_H - 0.035, bz + 0.11))
	_box("wood_dark", Vector3(cx - hw + 0.06, f + 0.1, bz - 0.015), Vector3(cx + hw - 0.06, f + 0.14, bz + 0.015))


func _text(value: String, pos: Vector3, size: int, colour: Color, pixel: float) -> Label3D:
	var l := Label3D.new()
	l.text = value
	l.font_size = size
	l.pixel_size = pixel
	l.modulate = colour
	l.position = pos
	l.double_sided = false
	l.shaded = true
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(l)
	return l


# --- People ---

# Cô giáo: an adult woman in a light-blue áo dài over white trousers, built
# from the same village GLB as Mẹ, standing at the board facing the class.
func _build_teacher() -> void:
	var outfit := {
		"female": true, "hair_style": "Hair_Long", "hair": Color("#1b1714"),
		"shirt": Color("#b9d3ea"), "sleeve": 1.0, "tunic": 0.74,
		"pants": Color("#f2f1ec"), "pants_len": 1.0, "shoe": Color("#4a3426"),
		"scarf": false, "hats": [], "bags": [],
	}
	var built := _build_person("res://assets/models/00002_Person_002.glb", "CoGiao", TEACHER, 0.0, false, 4, outfit)
	teacher = built.get("node", null)
	_teacher_info = built.get("info", {})
	if not _teacher_info.is_empty():
		var anim: AnimationPlayer = _teacher_info.get("anim", null)
		game.realism.characters.play(_teacher_info, "Idle_Talking" if anim != null and anim.has_animation("Idle_Talking") else "Idle")


func _build_pupils() -> void:
	for p in PUPILS:
		var seat := _seat(int(p[0]), int(p[1]), float(p[2]))
		var built := _build_person("res://assets/models/%s.glb" % str(p[3]), "HocSinh3A_%d" % int(p[4]), seat, PI, true, int(p[4]), {})
		var node: Node3D = built.get("node", null)
		var info: Dictionary = built.get("info", {})
		if node == null:
			continue
		pupils.append(node)
		if not info.is_empty():
			game.realism.characters.play(info, "Sitting_Idle")
			var anim: AnimationPlayer = info.get("anim", null)
			if anim != null:
				anim.seek(rng.randf() * 1.5, true)


# Instantiates a village person GLB at `pos` facing `yaw` and swaps in the
# realistic body (same path as Home's Mẹ). Returns {node, info}.
func _build_person(path: String, node_name: String, pos: Vector3, yaw: float, child: bool, seed: int, outfit: Dictionary) -> Dictionary:
	if not ResourceLoader.exists(path):
		return {}
	var packed: PackedScene = load(path)
	if packed == null:
		return {}
	var wrapper := packed.instantiate() as Node3D
	if wrapper == null:
		return {}
	wrapper.name = node_name
	wrapper.position = pos
	wrapper.rotation.y = yaw
	root.add_child(wrapper)
	var info := {}
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if not legs.is_empty():
		var body := legs[0].get_parent() as Node3D
		if body != null and "realism" in game and game.realism != null and game.realism.characters != null:
			info = game.realism.characters.build(body, child, seed, outfit)
			body.set_meta("retargeted", true)
	return {"node": wrapper, "info": info}

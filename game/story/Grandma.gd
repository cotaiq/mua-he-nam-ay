extends Node3D
# game/story/Grandma.gd (plan 6, S5): Bà nội, who keeps the village's stories. She lives in
# the child's house (Home builds her): by day she sits on the bamboo chair at the tea table,
# in the evening she moves to a stool beside the bed with an oil lamp. Her outfit, seats,
# and every word are data (assets/data/cast.json, entry "ba").
#
#   By day    E: a gentle line (lines_day).
#   At night  with a bedtime step waiting: "Lại đây bà kể chuyện này…" (lines_invite), then
#             the child is put to bed through Home.sleep(): the SAME path as sleeping in the
#             bed, so Home.slept -> StoryRunner tells the storybook. No second path.
#             without one: a goodnight line (lines_night).
#   Every talk tells the quest tracker `talk ba`.
#
# seat(night) and the lines are pure enough for headless tests; the body is built only when
# the game has a scene and a realism (a fake game in a test has neither).

const Cast = preload("res://game/story/Cast.gd")
const Dialogue = preload("res://game/story/Dialogue.gd")
const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")

const ID := "ba"
const MODEL := "00005_Person_005"
const SEED := 5
const RANGE := 2.4 # m: the prompt shows
const BUILD_DELAY := 3
const STOOL_H := 0.4 # the height the Sitting_Idle clip expects under the hips
const SEAT_FWD := 0.1 # m: the sitting rig's hips are behind its root
const WALK_SPEED := 0.85
const HAIR_GREY := Color(0.8, 0.8, 0.78)
const BROW_GREY := Color(0.66, 0.66, 0.64)

var game = null
var home = null
var dialogue = null
var step_override: Dictionary = {} # tests: a story step instead of the running story's
var talking := false

var _pos := Vector3.ZERO
var _yaw := 0.0
var _at_night := false
var _moving := false
var _goal := {}
var _wrapper: Node3D = null
var _rig: Dictionary = {}
var _body: StaticBody3D = null
var _wait := BUILD_DELAY
var _built := false
var _last_day_line := -1
var _lamp: OmniLight3D = null
var _stool: Node3D = null


func setup(g, h = null) -> Node3D:
	game = g
	home = h
	name = "Grandma"
	_at_night = _is_night()
	var s := seat(_at_night)
	_pos = s.pos
	_yaw = s.yaw
	return self


# ------------------------------------------------------------ where she sits (pure)

# The seat for day or night: {pos (world, the wrapper's origin), yaw, sitting, lamp? (world)}.
static func seat(night: bool) -> Dictionary:
	var seats = Cast.entry(ID).get("seats", {})
	var s: Dictionary = seats.get("night" if night else "day", {})
	var at: Array = s.get("at", [-3.8, -3.3])
	var face: Array = s.get("face", [1.0, 0.0])
	var h := float(s.get("seat_h", 0.46))
	var pos := HouseBuilder.to_world(Vector3(float(at[0]), HouseBuilder.FLOOR_Y + h - STOOL_H, float(at[1])))
	# a local direction (dx, dz) is the world direction (-dz, dx)
	var wx := -float(face[1])
	var wz := float(face[0])
	pos += Vector3(wx, 0.0, wz).normalized() * SEAT_FWD
	var out := {"pos": pos, "yaw": atan2(wx, wz), "sitting": true, "seat_h": h, "at": Vector3(float(at[0]), 0.0, float(at[1]))}
	var lamp = s.get("lamp")
	if lamp is Array and (lamp as Array).size() >= 3:
		out["lamp"] = HouseBuilder.to_world(Vector3(float(lamp[0]), float(lamp[2]) + HouseBuilder.FLOOR_Y, float(lamp[1])))
	return out


func position_now() -> Vector3:
	return _pos


func _is_night() -> bool:
	var c = game.get("clock") if game != null else null
	return c != null and c.has_method("is_night") and bool(c.is_night())


func _player_pos():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


func _dist() -> float:
	var pp = _player_pos()
	if pp == null:
		return INF
	return Vector2(pp.x - _pos.x, pp.z - _pos.z).length()


# ------------------------------------------------------------ the story

func current_step() -> Dictionary:
	if not step_override.is_empty():
		return step_override
	return Cast.current_step(game)


# Is a bedtime step waiting for the child to sleep? Only at night.
func bedtime_waiting() -> bool:
	return _is_night() and str(current_step().get("kind", "")) == "bedtime"


# What she says now, as dialogue lines [{who, text}].
func lines_for() -> Array:
	var out: Array = []
	if _is_night():
		if bedtime_waiting():
			for t in Cast.lines(ID, "lines_invite"):
				out.append({"who": ID, "text": str(t)})
			return out
		var night: Array = Cast.lines(ID, "lines_night")
		if not night.is_empty():
			out.append({"who": ID, "text": str(night[randi() % night.size()])})
		return out
	var day: Array = Cast.lines(ID, "lines_day")
	if day.is_empty():
		return out
	var pick := randi() % day.size()
	if day.size() > 1 and pick == _last_day_line:
		pick = (pick + 1) % day.size()
	_last_day_line = pick
	out.append({"who": ID, "text": str(day[pick])})
	return out


# ------------------------------------------------------------ talking

func _busy() -> bool:
	if talking or (dialogue != null and is_instance_valid(dialogue) and dialogue.is_playing()):
		return true
	if game == null or game.get("movement_locked") == true:
		return true
	var runner = game.get("story_runner")
	return runner != null and runner.has_method("ui_busy") and runner.ui_busy()


func prompt() -> String:
	if _busy() or _dist() > RANGE:
		return ""
	if bedtime_waiting():
		return "E · Nghe bà kể chuyện"
	return "E · Nói chuyện với %s" % Cast.full_name(ID)


func interact() -> bool:
	if _busy() or _dist() > RANGE:
		return false
	talk.call() # a coroutine: E does not wait for it
	return true


func _ensure_dialogue() -> void:
	if dialogue == null or not is_instance_valid(dialogue):
		dialogue = Dialogue.new()
		add_child(dialogue)
		dialogue.setup(game)


func talk() -> void:
	var tr = game.get("quest_tracker") if game != null else null
	if tr != null:
		tr.notify({"type": "talk", "target": ID})
	var lines := lines_for()
	if lines.is_empty():
		return
	var invite := bedtime_waiting()
	_ensure_dialogue()
	talking = true
	await dialogue.play(lines, Cast.dialogue_cast())
	talking = false
	if invite and home != null and is_instance_valid(home) and home.has_method("sleep"):
		# let the dialogue hand the child back first (its lock outlives the last press a
		# couple of frames), then the ordinary bed path: Home.sleep -> Home.slept -> StoryRunner
		if is_inside_tree():
			for i in 4:
				await get_tree().process_frame
		if is_instance_valid(home):
			home.sleep()


# ------------------------------------------------------------ the day

func _process(delta: float) -> void:
	if not _built:
		if game == null or game.get("scene_root") == null or game.get("realism") == null:
			return
		_wait -= 1
		if _wait > 0:
			return
		_built = true
		build_world()
	tick(delta)


# One step: at dusk she walks from her chair to the bedside, at dawn back.
func tick(delta: float) -> void:
	var night := _is_night()
	if night != _at_night and not _moving:
		_at_night = night
		var s := seat(night)
		if _dist() > 25.0:
			_pos = s.pos
			_yaw = s.yaw
		else:
			_moving = true
			_goal = s
	if _moving:
		var to := Vector3(_goal.pos.x - _pos.x, 0.0, _goal.pos.z - _pos.z)
		var step := WALK_SPEED * delta
		if to.length() <= step:
			_pos = _goal.pos
			_yaw = _goal.yaw
			_moving = false
		else:
			var dir := to.normalized()
			_pos += dir * step
			_pos.y = lerpf(_pos.y, HouseBuilder.FLOOR_Y, clampf(delta * 4.0, 0.0, 1.0))
			_yaw = lerp_angle(_yaw, atan2(dir.x, dir.z), clampf(delta * 8.0, 0.0, 1.0))
	_apply()


func _apply() -> void:
	if _wrapper == null or not is_instance_valid(_wrapper):
		return
	_wrapper.global_position = _pos
	_wrapper.rotation.y = _yaw
	if _body != null and is_instance_valid(_body):
		_body.global_position = Vector3(_pos.x, _pos.y, _pos.z)
	var clip := "Walk" if _moving else "Sitting_Idle"
	var ap: AnimationPlayer = _rig.get("anim")
	if ap != null and not ap.has_animation(clip):
		clip = "Idle"
	if talking and not _moving and ap != null and ap.has_animation("Sitting_Talking"):
		clip = "Sitting_Talking"
	game.realism.characters.play(_rig, clip, 1.0)


# ------------------------------------------------------------ the body and the props

func build_world() -> void:
	var rl = game.get("realism")
	if rl == null or rl.characters == null:
		return
	_build_props()
	var path := "res://assets/models/%s.glb" % MODEL
	if not ResourceLoader.exists(path):
		return
	var wrapper := (load(path) as PackedScene).instantiate() as Node3D
	if wrapper == null:
		return
	wrapper.name = "Grandma_Person"
	add_child(wrapper)
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		wrapper.queue_free()
		return
	var body := legs[0].get_parent() as Node3D
	var outfit := Cast.outfit(ID)
	outfit["npc"] = "grandma"
	var rig: Dictionary = rl.characters.build(body, false, SEED, outfit)
	body.set_meta("retargeted", true)
	if rig.is_empty():
		wrapper.queue_free()
		return
	Cast.hide_hat(rig) # no nón lá: the khăn vấn goes on instead
	_whiten(rig)
	_add_headwrap(rl.characters, rig)
	_wrapper = wrapper
	_rig = rig
	_body = StaticBody3D.new()
	_body.name = "GrandmaBody"
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.28
	sh.height = 1.0
	cs.shape = sh
	cs.position = Vector3(0.0, 0.5, 0.0)
	_body.add_child(cs)
	add_child(_body)
	_apply()


# Her hair, brows: the kit's tint tops out at mid grey, which reads as black under the
# village light, so they get a light silver.
func _whiten(rig: Dictionary) -> void:
	var sk: Skeleton3D = rig.skeleton
	for mi in sk.get_children():
		if not (mi is MeshInstance3D):
			continue
		var n := str(mi.name)
		var grey := HAIR_GREY if n.begins_with("Hair") else (BROW_GREY if n == "Eyebrows" else Color.TRANSPARENT)
		if grey.a == 0.0:
			continue
		for sfc in (mi as MeshInstance3D).mesh.get_surface_count():
			var src: Material = (mi as MeshInstance3D).get_surface_override_material(sfc)
			if src == null:
				src = (mi as MeshInstance3D).get_active_material(sfc)
			if src is BaseMaterial3D:
				var d := src.duplicate() as BaseMaterial3D
				d.albedo_color = grey
				d.albedo_texture = null
				(mi as MeshInstance3D).set_surface_override_material(sfc, d)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


# The khăn vấn: a dark scarf wound round the head in a low turban.
func _add_headwrap(chars, rig: Dictionary) -> void:
	var sk: Skeleton3D = rig.skeleton
	var s: float = rig.scale
	var h: Node3D = chars._holder(sk, "Head", Vector3.ZERO)
	h.transform.basis = h.transform.basis.scaled(Vector3.ONE / s)
	var colour := Cast.accessory_color(ID, "headwrap", Color("#3a2a22"))
	var root := Node3D.new()
	root.name = "Khan van"
	h.add_child(root)
	# a narrow band wound round the head just above the brow; the silver hair shows over it
	var tm := TorusMesh.new()
	tm.inner_radius = 0.083
	tm.outer_radius = 0.103
	tm.rings = 28
	tm.ring_segments = 10
	var ring := MeshInstance3D.new()
	ring.mesh = tm
	ring.material_override = _mat(colour)
	ring.position = Vector3(0.0, 0.128, -0.006)
	ring.scale = Vector3(1.0, 1.0, 1.12)
	ring.rotation.x = -0.14
	root.add_child(ring)
	var knot := MeshInstance3D.new()
	var km := SphereMesh.new()
	km.radius = 0.024
	km.height = 0.04
	knot.mesh = km
	knot.material_override = _mat(colour.lightened(0.08))
	knot.position = Vector3(0.09, 0.13, 0.03)
	root.add_child(knot)


# The stool by the bed and the oil lamp (đèn dầu) that is lit at night.
func _build_props() -> void:
	var s := seat(true)
	var stool := Node3D.new()
	stool.name = "Bedside stool"
	add_child(stool)
	var at: Vector3 = s.at
	var base := HouseBuilder.to_world(Vector3(at.x, HouseBuilder.FLOOR_Y, at.z))
	stool.position = base
	stool.rotation.y = s.yaw
	var wood := _mat(Color("#7a5634"))
	var top := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.19
	cm.bottom_radius = 0.19
	cm.height = 0.04
	top.mesh = cm
	top.material_override = wood
	top.position = Vector3(0.0, 0.38, 0.0)
	stool.add_child(top)
	for k in 3:
		var a := TAU * float(k) / 3.0
		var leg := MeshInstance3D.new()
		var lm := CylinderMesh.new()
		lm.top_radius = 0.022
		lm.bottom_radius = 0.026
		lm.height = 0.38
		leg.mesh = lm
		leg.material_override = wood
		leg.position = Vector3(cos(a) * 0.13, 0.19, sin(a) * 0.13)
		stool.add_child(leg)
	_stool = stool
	if not s.has("lamp"):
		return
	var lp: Vector3 = s.lamp
	var lamp := Node3D.new()
	lamp.name = "Oil lamp"
	lamp.position = lp
	add_child(lamp)
	var brass := _mat(Color("#8a6a2c"))
	brass.metallic = 0.6
	var foot := MeshInstance3D.new()
	var fm := CylinderMesh.new()
	fm.top_radius = 0.045
	fm.bottom_radius = 0.06
	fm.height = 0.05
	foot.mesh = fm
	foot.material_override = brass
	foot.position = Vector3(0.0, 0.025, 0.0)
	lamp.add_child(foot)
	var glass := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.045
	gm.height = 0.1
	glass.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.85, 0.9, 0.9, 0.35)
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.roughness = 0.1
	glass.material_override = gmat
	glass.position = Vector3(0.0, 0.1, 0.0)
	lamp.add_child(glass)
	var chim := MeshInstance3D.new()
	var chm := CylinderMesh.new()
	chm.top_radius = 0.022
	chm.bottom_radius = 0.03
	chm.height = 0.1
	chim.mesh = chm
	chim.material_override = gmat
	chim.position = Vector3(0.0, 0.19, 0.0)
	lamp.add_child(chim)
	var flame := MeshInstance3D.new()
	var flm := SphereMesh.new()
	flm.radius = 0.013
	flm.height = 0.05
	flame.mesh = flm
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(1.0, 0.8, 0.4)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.7, 0.3)
	fmat.emission_energy_multiplier = 4.0
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame.material_override = fmat
	flame.position = Vector3(0.0, 0.135, 0.0)
	lamp.add_child(flame)
	_lamp = OmniLight3D.new()
	_lamp.name = "Oil lamp light"
	_lamp.position = Vector3(0.0, 0.2, 0.0)
	_lamp.light_color = Color(1.0, 0.72, 0.42)
	_lamp.omni_range = 4.0
	_lamp.omni_attenuation = 1.3
	_lamp.light_energy = 0.0
	_lamp.shadow_enabled = false
	_lamp.visible = false
	lamp.add_child(_lamp)
	var rl = game.get("realism")
	if rl != null and "lamps" in rl:
		rl.lamps.append({"light": _lamp, "energy": 0.9, "fire": true, "phase": 1.7})

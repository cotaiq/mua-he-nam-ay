extends Node3D
# game/story/props/WhiteLady.gd (plan 6, S6): the people of the kapok legend.
#   - Bà Lụa, the old woman in a white áo dài who sits weeping under the kapok on the bench
#     (19:00-05:00 only, with a little oil lamp beside her); once the child has found her
#     husband's name she gets up, follows the child to the memorial and stays there;
#   - Cụ Tư and Cụ Năm, two old villagers on bamboo stools by the road (by day), whom the
#     child asks about the tree.
# One node builds and serves all three (E: the nearest within reach). What each says, and
# when a talk counts as a quest `talk`, follows the legend's state (the pure lady_talk /
# lady_place / elder_talk below); the words are the story's dialogues (CayGao.say).
# She is kind and sad, never a jump-scare: she is seated, lit by her lamp, and only weeps.

const Places = preload("res://game/Places.gd")
const CayGao = preload("res://game/story/props/CayGao.gd")
const QuestHud = preload("res://game/quest/QuestHud.gd")

const BUILD_DELAY := 5
const NEAR := 2.7 # m: E talks from here
const WEEP_FROM := 14.0 # m: the sobbing is heard from here at night
const LADY_MODEL := "00009_Person_009"
const TU_MODEL := "00010_Person_010"
const NAM_MODEL := "00002_Person_002"
const LADY_OUTFIT := {"female": true, "shirt": Color("#f5f2ea"), "sleeve": 1.0, "pants": Color("#eeeadf"), "pants_len": 1.0,
	"scarf": false, "hair": Color("#dcdcd6"), "hair_style": "Hair_Buns", "shoe": Color("#e6e2d8"), "soft": true, "age": "old", "tunic": 0.6, "npc": ""}
const TU_OUTFIT := {"female": false, "shirt": Color("#b09a72"), "sleeve": 1.0, "pants": Color("#4d4334"), "pants_len": 1.0,
	"scarf": false, "hair": Color("#dcdcd6"), "hair_style": "Hair_SimpleParted", "shoe": Color("#3a2c20"), "soft": true, "age": "old"}
const NAM_OUTFIT := {"female": true, "shirt": Color("#94705a"), "sleeve": 1.0, "pants": Color("#3d322b"), "pants_len": 1.0,
	"scarf": false, "hair": Color("#dcdcd6"), "hair_style": "Hair_Buns", "shoe": Color("#2a211b"), "soft": true, "age": "old"}
const HAIR_GREY := Color(0.86, 0.86, 0.84)
const SEAT_FWD := 0.12 # the sitting rig's hips are behind its root
const WALK_SPEED := 1.25
const FOLLOW_GAP := 1.9
const LOW_QUEST := "story_cay_gao_"

var game
var lady: Dictionary = {} # {node, rig, seat: Vector3, yaw, mode}
var elders: Dictionary = {} # id -> {node, rig, body, pos, yaw}
var force_visible := false # captures / tests: shown whatever the hour
var lamp: Node3D = null

var _wait := BUILD_DELAY
var _built := false
var _busy := false
var _clip := ""
var _weep_t := 0.0
var _meet_t := 0.0
var _weep_told := false
var _lady_body: StaticBody3D = null


func setup(g) -> Node3D:
	game = g
	name = "StoryFolk"
	return self


# ------------------------------------------------------------ pure rules

static func night_visible(minute: float) -> bool:
	return QuestHud.marker_allowed({"night_only": true}, minute)


static func _q(st: Dictionary, i: int) -> Dictionary:
	return CayGao.quest_of(st, LOW_QUEST + str(i))


static func _s(q: Dictionary) -> String:
	return str(q.get("s", ""))


const SEEN_FROM := 9.0 # m from the tree: the child sees the figure
const ENCOUNTER_QUEST := "story_cay_gao_1"


# Does the child meet the white figure now? Only while the night quest is on, the hour is 19:00-05:00
# (she is there) and the child is close to the tree. The quest step is a `talk cay_gao` that only the
# prop sends, so walking by the tree at noon can never play the moonlit scene.
static func sees_lady(minute: float, dist_to_tree: float, st: Dictionary) -> bool:
	return night_visible(minute) and dist_to_tree <= SEEN_FROM and _s(_q(st, 1)) == "active"


# What Bà Lụa does when the child talks to her: khoc (only weeps), chua_hieu (not yet),
# gap (the face to face), moi (asked to come to the memorial), di_cung (on the way), sau (after).
static func lady_talk(st: Dictionary) -> String:
	if CayGao.story_done(st) or _s(_q(st, 4)) == "done":
		return "sau"
	if _s(_q(st, 3)) == "active":
		return "gap"
	var q4 := _q(st, 4)
	if _s(q4) == "active":
		var step := int(q4.get("step", 0))
		if step <= 0:
			return "chua_hieu"
		return "moi" if step == 1 else "di_cung"
	if _s(_q(st, 2)) == "active" or _s(_q(st, 3)) == "done":
		return "chua_hieu"
	return "khoc"


# Where she is: tree (on her bench), follow (walking behind the child), memorial.
static func lady_place(st: Dictionary) -> String:
	if CayGao.story_done(st) or _s(_q(st, 4)) == "done":
		return "memorial"
	var q4 := _q(st, 4)
	if _s(q4) == "active":
		var step := int(q4.get("step", 0))
		if step >= 3:
			return "memorial"
		if step == 2:
			return "follow"
	return "tree"


# thuong (small talk), ke (tells what he/she knows: a quest talk), sau (after the legend).
static func elder_talk(id: String, st: Dictionary) -> String:
	if CayGao.story_done(st):
		return "sau"
	var q2 := _q(st, 2)
	var idx := 0 if id == "cu_tu" else 1
	if _s(q2) == "done":
		return "ke"
	if _s(q2) == "active" and int(q2.get("step", 0)) >= idx:
		return "ke"
	return "thuong"


# ------------------------------------------------------------ helpers

func _clock_minute() -> float:
	var c = game.get("clock") if game != null else null
	return float(c.minute()) if c != null and c.has_method("minute") else 720.0


func _is_night() -> bool:
	var c = game.get("clock") if game != null else null
	return c != null and c.has_method("is_night") and bool(c.is_night())


func _player_pos():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


func _ground(x: float, z: float) -> float:
	return CayGao.ground_at(game, x, z)


func _mat(c: Color, rough := 0.85) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


# ------------------------------------------------------------ building

func _physics_process(_delta: float) -> void:
	if _built or game == null or game.get("scene_root") == null:
		return
	_wait -= 1
	if _wait <= 0:
		_built = true
		build_world()


func build_world() -> void:
	if game.get("realism") == null or game.realism.characters == null:
		return
	reparent(game.scene_root) # the game holds it until the village exists
	var lp := Places.point("ba_lua")
	var tree := Places.point("cay_gao")
	var seat := Vector3(lp.x, _ground(lp.x, lp.z), lp.z)
	var yaw := atan2(tree.x - lp.x, tree.z - lp.z) + PI # looks away from the trunk, towards the bridge
	var p := _make_person("Ba_Lua", LADY_MODEL, LADY_OUTFIT, seat, yaw, true, 611)
	if not p.is_empty():
		lady = p
		lady.seat = seat
		lady.yaw = yaw
		lady.mode = "tree"
		_whiten(p.rig)
		_build_lamp(p.node)
		_lady_body = _make_body(p.node.global_position)
	for id in ["cu_tu", "cu_nam"]:
		var ep := Places.point(id)
		var pos := Vector3(ep.x, _ground(ep.x, ep.z), ep.z)
		var eyaw := -PI * 0.5 if id == "cu_tu" else PI * 0.5
		var e := _make_person("Cu_" + id, TU_MODEL if id == "cu_tu" else NAM_MODEL, TU_OUTFIT if id == "cu_tu" else NAM_OUTFIT, pos, eyaw, true, 620 + id.length())
		if e.is_empty():
			continue
		_whiten(e.rig)
		_build_stool(pos, eyaw)
		e.pos = pos
		e.yaw = eyaw
		e.body = _make_body(e.node.global_position)
		elders[id] = e
	if game.has_method("register_interactable"):
		game.register_interactable(self)
	var svc = game.get("service")
	if svc != null and svc.has_signal("events_emitted"):
		svc.events_emitted.connect(_on_events)
	_update(0.0)


func _make_person(node_name: String, model: String, outfit: Dictionary, pos: Vector3, yaw: float, sit: bool, seed: int) -> Dictionary:
	var path := "res://assets/models/%s.glb" % model
	if not ResourceLoader.exists(path):
		return {}
	var wrapper := (load(path) as PackedScene).instantiate() as Node3D
	if wrapper == null:
		return {}
	wrapper.name = node_name
	game.scene_root.add_child(wrapper)
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		wrapper.queue_free()
		return {}
	var chars = game.realism.characters
	var body := legs[0].get_parent() as Node3D
	var rig: Dictionary = chars.build(body, false, seed, outfit)
	body.set_meta("retargeted", true)
	if rig.is_empty():
		wrapper.queue_free()
		return {}
	var gv = game.get("givers")
	if gv != null and gv.has_method("_hide_hat"):
		gv._hide_hat(rig) # no nón lá: the white hair shows
	_hide_bag(rig)
	var ap: AnimationPlayer = rig.get("anim")
	var seated: bool = sit and ap != null and ap.has_animation("Sitting_Idle")
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	wrapper.global_position = pos + (fwd * SEAT_FWD if seated else Vector3.ZERO)
	wrapper.rotation.y = yaw
	chars.play(rig, "Sitting_Idle" if seated else "Idle", 1.0)
	return {"node": wrapper, "rig": rig, "seated": seated, "clip": "Sitting_Idle" if seated else "Idle"}


# The base body carries a school satchel on its chest bone: grown-ups do not.
func _hide_bag(rig: Dictionary) -> void:
	var model: Node3D = rig.get("model")
	if model == null:
		return
	for sk in model.find_children("", "Skeleton3D", true, false):
		for holder in sk.find_children("", "BoneAttachment3D", false, false):
			if (holder as BoneAttachment3D).bone_name == "spine_03":
				for m in holder.find_children("", "MeshInstance3D", true, false):
					m.visible = false


# Old hair is white: the kit's tint tops out at mid grey (see Elder._whiten).
func _whiten(rig: Dictionary) -> void:
	var model: Node3D = rig.get("model")
	if model == null:
		return
	var sks := model.find_children("", "Skeleton3D", true, false)
	if sks.is_empty():
		return
	for mi in (sks[0] as Skeleton3D).get_children():
		if not (mi is MeshInstance3D) or not str(mi.name).begins_with("Hair"):
			continue
		var m := mi as MeshInstance3D
		for sfc in m.mesh.get_surface_count():
			var src: Material = m.get_surface_override_material(sfc)
			if src == null:
				src = m.get_active_material(sfc)
			if src is BaseMaterial3D:
				var d := src.duplicate() as BaseMaterial3D
				d.albedo_color = HAIR_GREY
				d.albedo_texture = null
				m.set_surface_override_material(sfc, d)


func _make_body(at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.38
	sh.height = 1.3
	cs.shape = sh
	cs.position = Vector3(0.0, 0.65, 0.0)
	body.add_child(cs)
	game.scene_root.add_child(body)
	body.global_position = at
	return body


# A bamboo stool (see Elder._build_stool).
func _build_stool(p: Vector3, yaw: float) -> void:
	var root := Node3D.new()
	root.name = "BambooStool"
	game.scene_root.add_child(root)
	root.global_position = p
	root.rotation.y = yaw
	var light := _mat(Color(0.74, 0.64, 0.34))
	var dark := _mat(Color(0.55, 0.46, 0.22))
	for i in 7:
		var pole := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.026
		cm.bottom_radius = 0.026
		cm.height = 0.36
		cm.radial_segments = 8
		pole.mesh = cm
		pole.material_override = light
		pole.position = Vector3((float(i) - 3.0) * 0.052, 0.37, 0.0)
		pole.rotation.x = PI * 0.5
		root.add_child(pole)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var leg := MeshInstance3D.new()
			var lm := CylinderMesh.new()
			lm.top_radius = 0.026
			lm.bottom_radius = 0.026
			lm.height = 0.35
			lm.radial_segments = 8
			leg.mesh = lm
			leg.material_override = dark
			leg.position = Vector3(sx * 0.19, 0.175, sz * 0.14)
			root.add_child(leg)


# The little oil lamp beside her: a glass chimney with a warm flame, and a soft light on the ground.
func _build_lamp(parent: Node3D) -> void:
	lamp = Node3D.new()
	lamp.name = "OilLamp"
	parent.add_child(lamp)
	var base := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.05
	bm.bottom_radius = 0.06
	bm.height = 0.07
	base.mesh = bm
	base.material_override = _mat(Color(0.35, 0.27, 0.14), 0.5)
	base.position = Vector3(0.0, 0.035, 0.0)
	lamp.add_child(base)
	var glass := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.06
	gm.height = 0.16
	glass.mesh = gm
	var em := StandardMaterial3D.new()
	em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	em.albedo_color = Color(1.0, 0.82, 0.45)
	glass.material_override = em
	glass.position = Vector3(0.0, 0.14, 0.0)
	lamp.add_child(glass)
	var light := OmniLight3D.new()
	light.name = "LampLight"
	light.light_color = Color(1.0, 0.8, 0.5)
	light.light_energy = 1.4
	light.omni_range = 9.0
	light.omni_attenuation = 1.3
	light.shadow_enabled = false
	light.position = Vector3(0.0, 0.5, 0.0)
	lamp.add_child(light)
	_lamp_seated()


func _lamp_seated() -> void:
	if lamp != null:
		lamp.position = Vector3(0.82, 0.42, 0.1) # on the end of the bench (the wrapper's frame)


func _lamp_held() -> void:
	if lamp != null:
		lamp.position = Vector3(-0.3, 0.72, 0.28)


# ------------------------------------------------------------ the day

func _on_events(events: Array) -> void:
	for e in events:
		if e is Dictionary and str(e.get("type", "")) == "unlock" and str(e.get("id", "")) == "story_" + CayGao.STORY_ID:
			_thank()


# The legend ended: the elders think the better of the child (affinity, kept in the save).
func _thank() -> void:
	var aff = game.get("affinity")
	if aff == null:
		return
	for id in ["cu_tu", "cu_nam", "truong_thon"]:
		aff.add(id, 15)


func _process(delta: float) -> void:
	if _built:
		_update(delta)


func _update(delta: float) -> void:
	var st := CayGao.states(game)
	var night := force_visible or night_visible(_clock_minute())
	var day := not _is_night()
	for id in elders:
		var e: Dictionary = elders[id]
		e.node.visible = day
		e.body.collision_layer = 1 if day else 0
		_face_player(e.node, float(e.yaw), delta, 1.1, e.pos, day)
	if lady.is_empty():
		return
	var node: Node3D = lady.node
	node.visible = night
	var place := lady_place(st)
	_lady_body.collision_layer = 1 if (night and place == "tree") else 0
	if not night:
		return
	_check_encounter(delta, st)
	match place:
		"tree":
			_lady_seat(delta)
		"follow":
			_lady_follow(delta)
		"memorial":
			_lady_memorial(delta)
	if place == "tree":
		_weep(delta)


func _check_encounter(delta: float, st: Dictionary) -> void:
	_meet_t += delta
	if _meet_t < 0.5:
		return
	_meet_t = 0.0
	var pp = _player_pos()
	if pp == null or not lady.node.visible:
		return
	var tree := Places.point("cay_gao")
	var d := Vector2(pp.x - tree.x, pp.z - tree.z).length()
	if sees_lady(_clock_minute() if not force_visible else 21.0 * 60.0, d, st):
		_notify("cay_gao")


func _face_player(node: Node3D, base_yaw: float, delta: float, limit: float, pos: Vector3, active: bool) -> void:
	var pp = _player_pos()
	var want := base_yaw
	if pp != null and active:
		var d: Vector3 = pp - node.global_position
		if Vector2(d.x, d.z).length() < 6.0:
			want = base_yaw + clampf(angle_difference(base_yaw, atan2(d.x, d.z)), -limit, limit)
	node.rotation.y = lerp_angle(node.rotation.y, want, clampf(delta * 4.0, 0.0, 1.0))


func _play(clip: String) -> void:
	if _clip == clip or lady.is_empty():
		return
	_clip = clip
	game.realism.characters.play(lady.rig, clip, 1.0)


func _lady_seat(delta: float) -> void:
	var node: Node3D = lady.node
	var seat: Vector3 = lady.seat
	var fwd := Vector3(sin(float(lady.yaw)), 0.0, cos(float(lady.yaw)))
	var at := seat + (fwd * SEAT_FWD if bool(lady.seated) else Vector3.ZERO)
	if node.global_position.distance_to(at) > 0.05:
		node.global_position = at
		_lady_body.global_position = at
	node.rotation.y = lerp_angle(node.rotation.y, float(lady.yaw), clampf(delta * 3.0, 0.0, 1.0))
	if bool(lady.seated):
		_play("Sitting_Idle")
	else:
		_play("Idle")
	_lamp_seated()


func _walk_to(target: Vector3, gap: float, delta: float) -> bool:
	var node: Node3D = lady.node
	var pos := node.global_position
	var d := Vector2(target.x - pos.x, target.z - pos.z)
	var dist := d.length()
	if dist > 40.0: # a load or a jump: don't parade across the paddy
		node.global_position = Vector3(target.x, _ground(target.x, target.z), target.z)
		return false
	if dist <= gap:
		return false
	var speed := WALK_SPEED * (1.6 if dist > 6.0 else 1.0)
	var step := minf(speed * delta, dist - gap * 0.9)
	var dir := d / dist
	var np := pos + Vector3(dir.x, 0.0, dir.y) * step
	np.y = _ground(np.x, np.z)
	node.global_position = np
	node.rotation.y = lerp_angle(node.rotation.y, atan2(dir.x, dir.y), clampf(delta * 6.0, 0.0, 1.0))
	return true


# Gets up and follows the child, a couple of steps behind.
func _lady_follow(delta: float) -> void:
	lady.seated = false
	_lamp_held()
	var pp = _player_pos()
	if pp == null:
		return
	if _walk_to(pp, FOLLOW_GAP, delta):
		_play("Walk")
	else:
		_play("Idle")
		_face_point(pp, delta)


# Has she reached the altar (the incense is lit with her, not before)?
func lady_at_memorial() -> bool:
	return not lady.is_empty() and lady.node.global_position.distance_to(memorial_spot()) < 2.5


func memorial_spot() -> Vector3:
	var p := Places.point("nha_bia")
	return Vector3(p.x - 0.5, _ground(p.x - 0.5, p.z + 1.1), p.z + 1.1)


func _face_point(p: Vector3, delta: float) -> void:
	var node: Node3D = lady.node
	var d: Vector3 = p - node.global_position
	node.rotation.y = lerp_angle(node.rotation.y, atan2(d.x, d.z), clampf(delta * 4.0, 0.0, 1.0))


# Stands before the altar, facing the stele.
func _lady_memorial(delta: float) -> void:
	lady.seated = false
	_lamp_held()
	var spot := memorial_spot()
	if _walk_to(spot, 0.15, delta):
		_play("Walk")
	else:
		_play("Idle")
		var node: Node3D = lady.node
		node.rotation.y = lerp_angle(node.rotation.y, PI * 0.5, clampf(delta * 3.0, 0.0, 1.0))


# The sobbing, told once as the child comes near at night.
func _weep(delta: float) -> void:
	var pp = _player_pos()
	if pp == null:
		return
	var d := Vector2(pp.x - lady.node.global_position.x, pp.z - lady.node.global_position.z).length()
	if d > WEEP_FROM + 4.0:
		_weep_told = false
	elif d < WEEP_FROM and not _weep_told and d > NEAR:
		_weep_told = true
		if game.has_method("_toast"):
			game._toast("Có tiếng thút thít rất khẽ, từ phía gốc gạo...")


# ------------------------------------------------------------ interactable

func priority() -> int:
	return 12


# {who: "lady"|"cu_tu"|"cu_nam", node} of the nearest person in reach, or {}.
func nearest() -> Dictionary:
	var pp = _player_pos()
	if pp == null or not _built:
		return {}
	var best := {}
	var bd := NEAR
	if not lady.is_empty() and lady.node.visible:
		var d := Vector2(pp.x - lady.node.global_position.x, pp.z - lady.node.global_position.z).length()
		if d < bd:
			bd = d
			best = {"who": "lady", "node": lady.node}
	for id in elders:
		var e: Dictionary = elders[id]
		if not e.node.visible:
			continue
		var d := Vector2(pp.x - e.node.global_position.x, pp.z - e.node.global_position.z).length()
		if d < bd:
			bd = d
			best = {"who": id, "node": e.node}
	return best


func prompt() -> String:
	if _busy or CayGao.talking(game):
		return ""
	var n := nearest()
	if n.is_empty():
		return ""
	match str(n.who):
		"cu_tu":
			return "E · Hỏi chuyện cụ Tư"
		"cu_nam":
			return "E · Hỏi chuyện cụ Năm"
	match lady_talk(CayGao.states(game)):
		"moi":
			return "E · Rủ bà Lụa đi cùng"
		"gap":
			return "E · Hỏi chuyện bà cụ áo trắng"
	return "E · Nói chuyện với bà cụ áo trắng"


func interact() -> bool:
	if _busy or CayGao.talking(game):
		return false
	var n := nearest()
	if n.is_empty():
		return false
	_talk.call(str(n.who))
	return true


func _notify(target: String) -> void:
	var tr = game.get("quest_tracker")
	if tr != null:
		tr.notify({"type": "talk", "target": target})


func _talk(who: String) -> void:
	_busy = true
	var st := CayGao.states(game)
	if who == "lady":
		var kind := lady_talk(st)
		match kind:
			"gap":
				_notify("ba_lua") # her story is the cutscene the runner plays next
			"moi":
				await CayGao.say(game, "ba_lua_di_cung")
				_notify("ba_lua")
			"di_cung":
				game._toast("Bà Lụa gật đầu, chầm chậm bước theo cháu.")
			"sau":
				await CayGao.say(game, "ba_lua_sau")
			"chua_hieu":
				await CayGao.say(game, "ba_lua_chua_hieu")
			_:
				await CayGao.say(game, "ba_lua_khoc")
	else:
		var kind := elder_talk(who, st)
		await CayGao.say(game, "%s_%s" % [who, kind])
		if kind == "ke" and _s(_q(st, 2)) == "active":
			_notify(who)
	_busy = false

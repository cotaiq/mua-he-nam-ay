extends Node3D
# game/story/props/CayCon.gd (plan 6, S8): planting the forest again, the last quest of the
# story "Sói đầu đàn".
#
#   - five marked plots (a stake with a cloth: white while they wait, red on the one whose turn
#     it is) on the flat ground at the mouth of the valley; E on the red one plants a sapling;
#   - the ranger (kiểm lâm) who brings the saplings and stands by a bucket and a shovel;
#   - the ranger's station in the village: while the quest is on its first step, E at the
#     station is the talk that starts the investigation (Givers.gd only greets).
# Where the child is in the planting is read from the quest book (story_soi_dau_dan_4: step 0
# the ranger, steps 1-5 the plots), so a save and a load bring it back as it was. Planting is
# a quest `talk` event on the plot's place id (`o_cay_N`); nothing is written here. The saplings
# are procedural (a thin trunk and a few leaf clusters) and grow a little more once the story
# is over. Words are data (assets/data/stories/soi_dau_dan.json).

const Places = preload("res://game/Places.gd")
const CayGao = preload("res://game/story/props/CayGao.gd")
const LamTac = preload("res://game/story/props/LamTac.gd")
const DataStore = preload("res://game/core/DataStore.gd")

const PLOTS := 5
const BUILD_DELAY := 7
const NEAR := 2.5 # m: E plants from here
const RANGER_NEAR := 3.0
const STATION_NEAR := 4.5
const RANGER_MODEL := "00007_Person_007"
const RANGER_OUTFIT := {"female": false, "shirt": Color("#2f4a2c"), "sleeve": 1.0, "pants": Color("#3a3a2c"), "pants_len": 1.0,
	"scarf": false, "hair": Color("#1d1a18"), "shoe": Color("#2a211b"), "soft": true, "npc": "ranger"}
const CLOTH_WAIT := Color(0.94, 0.94, 0.9)
const CLOTH_NEXT := Color(0.9, 0.08, 0.06)

var game
var plots: Array = [] # {pos, root, sapling, cloth, mound, scale}
var ranger: Dictionary = {} # {node, rig, body, pos}
var station_pos := Vector3.INF
var force := {} # captures / tests: {"plots": bool, "planted": int, "next": int, "ranger": bool}

var _wait := BUILD_DELAY
var _built := false
var _poll := 0.0
var _busy := false
var _cloth_wait: StandardMaterial3D
var _cloth_next: StandardMaterial3D
var _gear: Node3D = null
var _pulse := 0.0


func setup(g) -> Node3D:
	game = g
	name = "CayCon"
	return self


# ------------------------------------------------------------ pure rules

# How the planting stands: {"on": plots shown, "planted": 0-5, "next": index of the plot whose turn it is or -1,
# "ranger": the ranger is on the site, "ranger_talk": step 0 (he has not handed over the saplings), "grown": the story is done}.
static func planting(st: Dictionary) -> Dictionary:
	var step := LamTac.story_step(st)
	var q4 := LamTac._q(st, 4)
	var s4 := str(q4.get("s", ""))
	var out := {"on": false, "planted": 0, "next": -1, "ranger": false, "ranger_talk": false, "grown": false}
	if step >= 5:
		out.on = true
		out.planted = PLOTS
		out.grown = true
		return out
	if step != 4:
		return out
	out.on = true
	out.ranger = true
	if s4 == "done":
		out.planted = PLOTS
		return out
	var qi := int(q4.get("step", 0))
	if s4 != "active":
		return out
	if qi <= 0:
		out.ranger_talk = true
		return out
	out.planted = clampi(qi - 1, 0, PLOTS)
	out.next = out.planted if out.planted < PLOTS else -1
	return out


# The ranger's station talk that opens the investigation: story step 2, its quest on sub-step 0.
static func station_talk_open(st: Dictionary) -> bool:
	if LamTac.story_step(st) != 2:
		return false
	var q2 := LamTac._q(st, 2)
	return str(q2.get("s", "")) == "active" and int(q2.get("step", 0)) == 0


# ------------------------------------------------------------ helpers

func _mat(c: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _ground(x: float, z: float) -> float:
	return CayGao.ground_at(game, x, z)


func _player():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, mat: Material, pos: Vector3, rot := Vector3.ZERO, seg := 8) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = seg
	cm.rings = 1
	return _mesh(parent, cm, mat, pos, rot)


func _ball(parent: Node3D, radius: float, squash: Vector3, mat: Material, pos: Vector3) -> MeshInstance3D:
	var sm := SphereMesh.new()
	sm.radius = radius
	sm.height = radius * 2.0
	sm.radial_segments = 8
	sm.rings = 5
	var mi := _mesh(parent, sm, mat, pos)
	mi.scale = squash
	return mi


# ------------------------------------------------------------ building

func _physics_process(_delta: float) -> void:
	if _built or game == null or game.get("scene_root") == null:
		return
	_wait -= 1
	if _wait <= 0:
		_built = true
		build_world()


func build_world() -> void:
	if game.get("realism") == null:
		return
	reparent(game.scene_root)
	_cloth_wait = _mat(CLOTH_WAIT, 0.8)
	_cloth_wait.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cloth_next = _mat(CLOTH_NEXT, 0.7)
	_cloth_next.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cloth_next.emission_enabled = true
	_cloth_next.emission = Color(0.9, 0.1, 0.05)
	_cloth_next.emission_energy_multiplier = 0.35
	for i in PLOTS:
		var p := Places.point("o_cay_%d" % (i + 1))
		_build_plot(i, Vector3(p.x, _ground(p.x, p.z), p.z))
	for pl in plots:
		CayGao.clear_plants(game, pl.pos.x, pl.pos.z, 1.1)
	var kp := Places.point("kiem_lam_nui")
	CayGao.clear_plants(game, kp.x, kp.z, 2.6)
	_build_gear()
	_build_ranger()
	var sp := _station_point()
	station_pos = sp
	if game.has_method("register_interactable"):
		game.register_interactable(self)
	_apply_state(true)


func _build_plot(i: int, pos: Vector3) -> void:
	var root := Node3D.new()
	root.name = "Plot%d" % (i + 1)
	root.position = pos
	game.scene_root.add_child(root)
	root.global_position = pos
	var soil := _mat(Color(0.19, 0.12, 0.07), 1.0)
	var mound := _ball(root, 0.36, Vector3(1.0, 0.32, 1.0), soil, Vector3(0.0, 0.03, 0.0))
	var wood := _mat(Color(0.5, 0.36, 0.2), 0.9)
	_cyl(root, 0.018, 0.022, 1.15, wood, Vector3(0.5, 0.57, 0.15), Vector3.ZERO, 6)
	var cloth := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.34, 0.22)
	cloth.mesh = qm
	cloth.material_override = _cloth_wait
	cloth.position = Vector3(0.68, 1.02, 0.15)
	root.add_child(cloth)
	var sapling := _make_sapling()
	sapling.position = Vector3.ZERO
	sapling.scale = Vector3.ONE * 0.01
	sapling.visible = false
	root.add_child(sapling)
	plots.append({"pos": pos, "root": root, "sapling": sapling, "cloth": cloth, "mound": mound, "scale": 0.0})


# A young tree: a thin trunk with two side twigs and a crown of rounded leaf clusters.
func _make_sapling() -> Node3D:
	var n := Node3D.new()
	n.name = "Sapling"
	var bark := _mat(Color(0.32, 0.22, 0.14), 0.9)
	_cyl(n, 0.016, 0.034, 1.0, bark, Vector3(0.0, 0.5, 0.0), Vector3(0.0, 0.0, 0.04), 6)
	_cyl(n, 0.008, 0.014, 0.34, bark, Vector3(0.11, 0.62, 0.0), Vector3(0.0, 0.0, -0.9), 5)
	_cyl(n, 0.008, 0.014, 0.3, bark, Vector3(-0.1, 0.72, 0.03), Vector3(0.0, 0.0, 0.85), 5)
	var greens := [Color(0.24, 0.5, 0.16), Color(0.32, 0.58, 0.2), Color(0.2, 0.44, 0.14)]
	_ball(n, 0.24, Vector3(1.0, 0.9, 1.0), _mat(greens[0], 0.85), Vector3(0.0, 1.02, 0.0))
	_ball(n, 0.17, Vector3(1.0, 0.85, 1.0), _mat(greens[1], 0.85), Vector3(0.2, 0.82, 0.04))
	_ball(n, 0.16, Vector3(1.0, 0.85, 1.0), _mat(greens[2], 0.85), Vector3(-0.19, 0.88, -0.04))
	_ball(n, 0.13, Vector3(1.0, 0.9, 1.0), _mat(greens[1], 0.85), Vector3(0.03, 1.22, 0.05))
	return n


# The bucket, the shovel and the crate the saplings came in, by the ranger.
func _build_gear() -> void:
	var p := Places.point("kiem_lam_nui")
	var at := Vector3(p.x - 1.3, _ground(p.x - 1.3, p.z + 0.6), p.z + 0.6)
	_gear = Node3D.new()
	_gear.name = "PlantingGear"
	game.scene_root.add_child(_gear)
	_gear.global_position = at
	var metal := _mat(Color(0.3, 0.42, 0.62), 0.45)
	_cyl(_gear, 0.2, 0.16, 0.3, metal, Vector3(0.0, 0.15, 0.0), Vector3.ZERO, 12)
	var wood := _mat(Color(0.5, 0.36, 0.2), 0.9)
	_cyl(_gear, 0.02, 0.02, 1.4, wood, Vector3(0.55, 0.62, 0.05), Vector3(0.0, 0.0, -0.22), 6)
	var blade := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.2, 0.28, 0.02)
	blade.mesh = bm
	blade.material_override = _mat(Color(0.55, 0.56, 0.58), 0.4)
	blade.position = Vector3(0.34, 0.16, 0.05)
	blade.rotation.z = -0.22
	_gear.add_child(blade)
	var crate := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.7, 0.3, 0.5)
	crate.mesh = cm
	crate.material_override = _mat(Color(0.44, 0.31, 0.17), 0.9)
	crate.position = Vector3(-0.2, 0.15, -0.7)
	_gear.add_child(crate)
	for k in 5:
		var s := _make_sapling()
		s.scale = Vector3.ONE * 0.4
		s.position = Vector3(-0.42 + float(k) * 0.16, 0.3, -0.7)
		_gear.add_child(s)


func _build_ranger() -> void:
	var p := Places.point("kiem_lam_nui")
	var pos := Vector3(p.x, _ground(p.x, p.z), p.z)
	var path := "res://assets/models/%s.glb" % RANGER_MODEL
	if game.realism.characters == null or not ResourceLoader.exists(path):
		return
	var wrapper := (load(path) as PackedScene).instantiate() as Node3D
	if wrapper == null:
		return
	wrapper.name = "KiemLamNui"
	game.scene_root.add_child(wrapper)
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		wrapper.queue_free()
		return
	var chars = game.realism.characters
	var body := legs[0].get_parent() as Node3D
	var rig: Dictionary = chars.build(body, false, 731, RANGER_OUTFIT)
	body.set_meta("retargeted", true)
	if rig.is_empty():
		wrapper.queue_free()
		return
	var gv = game.get("givers")
	if gv != null and gv.has_method("_hide_hat"):
		gv._hide_hat(rig)
	_hide_bag(rig)
	wrapper.global_position = pos
	wrapper.rotation.y = 0.0 # faces south, towards the plots and the child
	chars.play(rig, "Idle", 1.0)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = 0.38
	sh.height = 1.3
	cs.shape = sh
	cs.position = Vector3(0.0, 0.65, 0.0)
	sb.add_child(cs)
	game.scene_root.add_child(sb)
	sb.global_position = pos
	ranger = {"node": wrapper, "rig": rig, "body": sb, "pos": pos}


func _hide_bag(rig: Dictionary) -> void:
	var model: Node3D = rig.get("model")
	if model == null:
		return
	for sk in model.find_children("", "Skeleton3D", true, false):
		for holder in sk.find_children("", "BoneAttachment3D", false, false):
			if (holder as BoneAttachment3D).bone_name == "spine_03":
				for m in holder.find_children("", "MeshInstance3D", true, false):
					m.visible = false


func _station_point() -> Vector3:
	var t := DataStore.table("givers")
	var g = t.get("givers", t)
	if g is Array:
		for e in g:
			if e is Dictionary and str(e.get("id", "")) == "kiem_lam":
				var pos = e.get("pos", [0.0, 0.0, 0.0])
				return Vector3(float(pos[0]), 0.0, float(pos[2]))
	return Vector3.INF


# ------------------------------------------------------------ what shows

func _state() -> Dictionary:
	var pl := planting(CayGao.states(game))
	if force.has("plots"):
		pl.on = bool(force.plots)
	if force.has("planted"):
		pl.planted = int(force.planted)
		pl.next = int(force.next) if force.has("next") else (pl.planted if pl.planted < PLOTS else -1)
	if force.has("ranger"):
		pl.ranger = bool(force.ranger)
	if force.has("grown"):
		pl.grown = bool(force.grown)
	return pl


func _apply_state(instant := false) -> void:
	if not _built:
		return
	var pl := _state()
	for i in plots.size():
		var p: Dictionary = plots[i]
		var root: Node3D = p.root
		root.visible = bool(pl.on)
		if p.has("pending") and (_pulse - float(p.pending) > 8.0 or i < int(pl.planted)):
			p.erase("pending") # the quest book has caught up (or the plant did not count)
		var planted: bool = i < int(pl.planted) or p.has("pending")
		var target := (1.6 if bool(pl.grown) else 1.0) if planted else 0.0
		p["target"] = target
		if instant:
			p.scale = target
			_show_sapling(p)
		var cloth: MeshInstance3D = p.cloth
		cloth.material_override = _cloth_next if i == int(pl.next) else _cloth_wait
		cloth.visible = not planted
	if _gear != null:
		_gear.visible = bool(pl.ranger)
	if not ranger.is_empty():
		ranger.node.visible = bool(pl.ranger)
		ranger.body.collision_layer = 1 if bool(pl.ranger) else 0


func _show_sapling(p: Dictionary) -> void:
	var s: Node3D = p.sapling
	var v: float = p.scale
	s.visible = v > 0.02
	if s.visible:
		s.scale = Vector3.ONE * v


func _process(delta: float) -> void:
	if not _built:
		return
	_pulse += delta
	_poll += delta
	if _poll >= 0.6:
		_poll = 0.0
		_apply_state()
	for i in plots.size():
		var p: Dictionary = plots[i]
		var target: float = p.get("target", 0.0)
		if not is_equal_approx(float(p.scale), target):
			p.scale = move_toward(float(p.scale), target, delta * (0.9 if target > 0.0 else 3.0))
			_show_sapling(p)
	_cloth_next.emission_energy_multiplier = 0.35 + 0.25 * sin(_pulse * 4.0)
	if not ranger.is_empty() and ranger.node.visible:
		var pp = _player()
		if pp != null:
			var d: Vector3 = pp - ranger.node.global_position
			if Vector2(d.x, d.z).length() < 8.0:
				ranger.node.rotation.y = lerp_angle(ranger.node.rotation.y, atan2(d.x, d.z), minf(1.0, delta * 3.0))


# ------------------------------------------------------------ interactable

func priority() -> int:
	return 30 # above the village's givers: the station's talk in the investigation is ours


# {kind: "station"|"ranger"|"plot", index?} of what the child can use now, or {}.
func target() -> Dictionary:
	if not _built:
		return {}
	var pp = _player()
	if pp == null:
		return {}
	var st := CayGao.states(game)
	if station_pos.is_finite() and station_talk_open(st) and Vector2(pp.x - station_pos.x, pp.z - station_pos.z).length() < STATION_NEAR:
		return {"kind": "station"}
	var pl := _state()
	if not bool(pl.on):
		return {}
	if bool(pl.ranger) and not ranger.is_empty():
		var rp: Vector3 = ranger.node.global_position
		if Vector2(pp.x - rp.x, pp.z - rp.z).length() < RANGER_NEAR:
			return {"kind": "ranger"}
	var best := {}
	var bd := NEAR
	for i in plots.size():
		var d := Vector2(pp.x - plots[i].pos.x, pp.z - plots[i].pos.z).length()
		if d < bd and i >= int(pl.planted) and not plots[i].has("pending"):
			bd = d
			best = {"kind": "plot", "index": i}
	return best


func prompt() -> String:
	if _busy or CayGao.talking(game):
		return ""
	var t := target()
	match str(t.get("kind", "")):
		"station":
			return "E · Kể chuyện dấu chân cho chú kiểm lâm"
		"ranger":
			return "E · Nói chuyện với chú kiểm lâm"
		"plot":
			var pl := _state()
			if int(t.index) == int(pl.next):
				return "E · Trồng cây con (%d/%d)" % [int(pl.planted) + 1, PLOTS]
			return "E · Cọc cờ trắng (chưa tới lượt)"
	return ""


func interact() -> bool:
	if _busy or CayGao.talking(game):
		return false
	var t := target()
	var kind := str(t.get("kind", ""))
	if kind == "":
		return false
	_busy = true
	_act(t)
	return true


func _notify(target_id: String) -> void:
	var tr = game.get("quest_tracker")
	if tr != null:
		tr.notify({"type": "talk", "target": target_id})


func _act(t: Dictionary) -> void:
	match str(t.kind):
		"station":
			await LamTac.say(game, "d_kiem_lam")
			_notify("kiem_lam")
		"ranger":
			var pl := _state()
			if bool(pl.ranger_talk):
				await LamTac.say(game, "d_nhan_cay")
				_notify("kiem_lam_nui")
			else:
				await LamTac.say(game, "nhac_cay")
		"plot":
			var pl2 := _state()
			var i: int = int(t.index)
			if i == int(pl2.next):
				plots[i]["pending"] = _pulse # the sapling stands at once; the quest book catches up
				_apply_state()
				game._toast("Đã trồng cây con (%d/%d)." % [i + 1, PLOTS])
				await LamTac.say(game, "d_trong_%d" % (i + 1))
				_notify("o_cay_%d" % (i + 1))
			else:
				await LamTac.say(game, "cay_non")
	_busy = false

extends Node3D
# game/story/props/NhaBia.gd (plan 6, S6): the small memorial house (nhà bia) by the
# footbridge: a low plinth, four wooden posts under a tiled roof, a stone stele with the
# names of the village's sons carved in gilt (Label3D, like the cave numerals) and an altar
# with an incense bowl. E at the stele reads the names (the legend's step "find his name"),
# E at the bowl lights incense (its last step). It is the same place the whole year; the
# incense burns from the moment the legend has been lit.
#
# Words are data (assets/data/stories/cay_gao.json: bia_doc, thap_huong); only the names on
# the stone live here (they are the prop's carving, not a line of the story).

const Places = preload("res://game/Places.gd")
const CayGao = preload("res://game/story/props/CayGao.gd")

const HEADING := "GHI ƠN NHỮNG NGƯỜI CON CỦA LÀNG"
const HUSBAND := "Trần Văn Sáu"
const NAMES := [
	"Nguyễn Văn Ba", "Lê Đình Bảy", "Phạm Văn Hòa", HUSBAND, "Đỗ Văn Tám",
	"Vũ Đức Chín", "Hoàng Văn Nhất", "Bùi Văn Lộc", "Ngô Văn Tân", "Đặng Văn Út",
]
const BUILD_DELAY := 4
const REACH := 2.5
const CLEAR_R := 5.5
const QUEST := "story_cay_gao_4"
const STELE := Color(0.24, 0.26, 0.25)
const GILT := Color(0.9, 0.78, 0.5)

var game
var centre := Vector3.INF
var lit := false
var smoke: CPUParticles3D = null

var _wait := BUILD_DELAY
var _built := false
var _root: Node3D = null
var _tips: Array = []
var _glow: OmniLight3D = null
var _poll := 0.0
var _busy := false


func setup(g) -> Node3D:
	game = g
	name = "NhaBia"
	return self


static func names() -> Array:
	return NAMES.duplicate()


# ------------------------------------------------------------ building

func _physics_process(_delta: float) -> void:
	if _built or game == null or game.get("scene_root") == null:
		return
	_wait -= 1
	if _wait <= 0:
		_built = true
		build_world()


func _mat(c: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material, solid := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.material_override = mat
	parent.add_child(mi)
	if solid:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		body.add_child(cs)
		mi.add_child(body)
	return mi


func build_world() -> void:
	var p := Places.point("nha_bia")
	p.y = CayGao.ground_at(game, p.x, p.z)
	centre = p
	reparent(game.scene_root) # the game holds it until the village exists
	global_position = p
	var removed := CayGao.clear_plants(game, p.x, p.z, CLEAR_R)
	print("NHA BIA at (%.1f, %.1f, %.1f), %d plants cleared" % [p.x, p.y, p.z, removed])
	# local +z is the open front; the house faces the bridge (world -x)
	_root = Node3D.new()
	_root.name = "House"
	_root.rotation.y = -PI * 0.5
	add_child(_root)
	_build_floor()
	_build_frame()
	_build_stele()
	_build_altar()
	_build_light()
	if game.has_method("register_interactable"):
		game.register_interactable(self)
	var svc = game.get("service")
	if svc != null and svc.has_signal("events_emitted"):
		svc.events_emitted.connect(func(_e: Array) -> void: _refresh())
	_refresh()


func _build_floor() -> void:
	var tile := _mat(Color(0.5, 0.42, 0.36), 0.95)
	_box(_root, Vector3(3.6, 0.05, 4.0), Vector3(0.0, 0.03, 0.0), tile)
	_box(_root, Vector3(1.6, 0.05, 0.7), Vector3(0.0, 0.03, 2.35), tile.duplicate())
	# a border of stones
	var edge := _mat(Color(0.38, 0.37, 0.34), 0.95)
	for sz in [-2.0, 2.0]:
		_box(_root, Vector3(3.8, 0.09, 0.14), Vector3(0.0, 0.045, sz), edge)
	for sx in [-1.8, 1.8]:
		_box(_root, Vector3(0.14, 0.09, 4.0), Vector3(sx, 0.045, 0.0), edge)


func _build_frame() -> void:
	var wood := _mat(Color(0.3, 0.2, 0.13), 0.85)
	var plaster := _mat(Color(0.78, 0.74, 0.64), 0.95)
	var tiles := _mat(Color(0.5, 0.2, 0.13), 0.8)
	var dark := _mat(Color(0.22, 0.13, 0.09), 0.85)
	for sx in [-1.55, 1.55]:
		for sz in [-1.75, 1.75]:
			_box(_root, Vector3(0.2, 2.7, 0.2), Vector3(sx, 1.35, sz), wood, true)
	# back wall and two low side walls
	_box(_root, Vector3(3.5, 2.5, 0.2), Vector3(0.0, 1.25, -1.85), plaster, true)
	for sx in [-1.65, 1.65]:
		_box(_root, Vector3(0.16, 1.05, 3.4), Vector3(sx, 0.52, 0.0), plaster, true)
	# beams and the roof: two slopes and a ridge
	_box(_root, Vector3(3.9, 0.16, 0.16), Vector3(0.0, 2.75, -1.75), dark)
	_box(_root, Vector3(3.9, 0.16, 0.16), Vector3(0.0, 2.75, 1.75), dark)
	for side in [-1.0, 1.0]:
		var slope := _box(_root, Vector3(4.3, 0.1, 2.5), Vector3(0.0, 3.2, side * 1.0), tiles)
		slope.rotation.x = side * 0.42
		for k in 5: # rows of tiles
			var row := _box(slope, Vector3(4.3, 0.05, 0.05), Vector3(0.0, 0.07, -1.0 + 0.5 * float(k)), dark)
			row.name = "TileRow%d" % k
	var ridge := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.11
	cm.bottom_radius = 0.11
	cm.height = 4.4
	cm.radial_segments = 8
	ridge.mesh = cm
	ridge.rotation.z = PI * 0.5
	ridge.position = Vector3(0.0, 3.68, 0.0)
	ridge.material_override = dark
	_root.add_child(ridge)
	# a gable board over the front, with a line of writing
	var sign := Label3D.new()
	sign.text = "NHÀ BIA"
	sign.font_size = 40
	sign.pixel_size = 0.004
	sign.modulate = GILT
	sign.outline_size = 0
	sign.position = Vector3(0.0, 2.55, 1.85)
	_root.add_child(sign)
	_box(_root, Vector3(1.2, 0.3, 0.05), Vector3(0.0, 2.55, 1.82), dark)


func _build_stele() -> void:
	var stone := _mat(STELE, 0.7)
	var base := _mat(Color(0.42, 0.41, 0.38), 0.9)
	var stele := Node3D.new()
	stele.name = "Stele"
	_root.add_child(stele)
	stele.position = Vector3(0.0, 0.0, -1.5)
	_box(stele, Vector3(1.8, 0.28, 0.6), Vector3(0.0, 0.14, 0.0), base, true)
	_box(stele, Vector3(1.5, 2.0, 0.18), Vector3(0.0, 1.28, -0.04), stone, true)
	var cap := _box(stele, Vector3(1.66, 0.14, 0.26), Vector3(0.0, 2.35, -0.04), base)
	cap.rotation.z = 0.0
	# the heading and the names, carved in gilt on the front face (+z)
	var head := Label3D.new()
	head.text = "GHI ƠN\nNHỮNG NGƯỜI CON\nCỦA LÀNG"
	head.font_size = 36
	head.pixel_size = 0.0028
	head.modulate = GILT
	head.outline_size = 0
	head.position = Vector3(0.0, 2.03, 0.06)
	stele.add_child(head)
	for i in NAMES.size():
		var l := Label3D.new()
		l.name = "Ten %d" % (i + 1)
		l.text = str(NAMES[i])
		l.font_size = 32
		l.pixel_size = 0.0027
		l.modulate = GILT.lerp(Color(1, 1, 1), 0.15) if str(NAMES[i]) == HUSBAND else GILT.darkened(0.12)
		l.outline_size = 0
		l.position = Vector3(0.0, 1.66 - 0.105 * float(i), 0.06)
		stele.add_child(l)


func _build_altar() -> void:
	var wood := _mat(Color(0.33, 0.21, 0.13), 0.85)
	var bronze := _mat(Color(0.5, 0.36, 0.16), 0.4)
	bronze.metallic = 0.6
	var altar := Node3D.new()
	altar.name = "Altar"
	_root.add_child(altar)
	altar.position = Vector3(0.0, 0.0, -0.8)
	_box(altar, Vector3(1.1, 0.06, 0.55), Vector3(0.0, 0.72, 0.0), wood, true)
	for sx in [-0.48, 0.48]:
		for sz in [-0.22, 0.22]:
			_box(altar, Vector3(0.06, 0.7, 0.06), Vector3(sx, 0.35, sz), wood)
	# the incense bowl
	var bowl := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.17
	cm.bottom_radius = 0.11
	cm.height = 0.14
	cm.radial_segments = 16
	bowl.mesh = cm
	bowl.material_override = bronze
	bowl.position = Vector3(0.0, 0.82, 0.0)
	altar.add_child(bowl)
	var ash := MeshInstance3D.new()
	var am := CylinderMesh.new()
	am.top_radius = 0.15
	am.bottom_radius = 0.15
	am.height = 0.02
	ash.mesh = am
	ash.material_override = _mat(Color(0.55, 0.54, 0.5), 1.0)
	ash.position = Vector3(0.0, 0.885, 0.0)
	altar.add_child(ash)
	# three sticks; they glow at the tip once lit
	for i in 3:
		var stick := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.006
		sm.bottom_radius = 0.006
		sm.height = 0.32
		stick.mesh = sm
		stick.material_override = _mat(Color(0.5, 0.15, 0.1), 0.9)
		stick.position = Vector3((float(i) - 1.0) * 0.05, 1.03, 0.0)
		stick.rotation.z = (float(i) - 1.0) * -0.08
		altar.add_child(stick)
		var tip := MeshInstance3D.new()
		var tm := SphereMesh.new()
		tm.radius = 0.014
		tm.height = 0.028
		tip.mesh = tm
		var em := StandardMaterial3D.new()
		em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		em.albedo_color = Color(1.0, 0.45, 0.12)
		tip.material_override = em
		tip.position = stick.position + Vector3(stick.rotation.z * -0.16, 0.16, 0.0)
		tip.visible = false
		altar.add_child(tip)
		_tips.append(tip)
	# two small vases of flowers and an oil lamp
	for sx in [-0.4, 0.4]:
		var vase := MeshInstance3D.new()
		var vm := CylinderMesh.new()
		vm.top_radius = 0.05
		vm.bottom_radius = 0.035
		vm.height = 0.16
		vase.mesh = vm
		vase.material_override = _mat(Color(0.75, 0.72, 0.62), 0.6)
		vase.position = Vector3(sx, 0.83, 0.0)
		altar.add_child(vase)
		var flowers := MeshInstance3D.new()
		var fm := SphereMesh.new()
		fm.radius = 0.09
		fm.height = 0.16
		fm.radial_segments = 8
		fm.rings = 4
		flowers.mesh = fm
		flowers.material_override = _mat(Color(0.95, 0.72, 0.15) if sx < 0.0 else Color(0.92, 0.9, 0.85), 0.9)
		flowers.position = Vector3(sx, 0.98, 0.0)
		altar.add_child(flowers)
	smoke = CPUParticles3D.new()
	smoke.name = "IncenseSmoke"
	smoke.emitting = false
	smoke.amount = 26
	smoke.lifetime = 4.5
	smoke.direction = Vector3(0.0, 1.0, 0.0)
	smoke.spread = 8.0
	smoke.initial_velocity_min = 0.14
	smoke.initial_velocity_max = 0.24
	smoke.gravity = Vector3(0.03, 0.02, 0.0)
	smoke.scale_amount_min = 0.5
	smoke.scale_amount_max = 1.4
	var sq := SphereMesh.new()
	sq.radius = 0.05
	sq.height = 0.1
	sq.radial_segments = 6
	sq.rings = 3
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(0.85, 0.85, 0.85, 0.16)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sq.material = smat
	smoke.mesh = sq
	smoke.position = Vector3(0.0, 1.2, 0.0)
	altar.add_child(smoke)


func _build_light() -> void:
	_glow = OmniLight3D.new()
	_glow.name = "LampLight"
	_glow.light_color = Color(1.0, 0.78, 0.45)
	_glow.light_energy = 0.55
	_glow.omni_range = 5.0
	_glow.shadow_enabled = false
	_glow.position = Vector3(0.0, 1.4, -0.3)
	_root.add_child(_glow)


# ------------------------------------------------------------ state

func incense_spot() -> Vector3:
	var p := Places.point("huong")
	return Vector3(p.x, CayGao.ground_at(game, p.x, p.z), p.z)


func stele_spot() -> Vector3:
	var p := Places.point("bia_da")
	return Vector3(p.x, CayGao.ground_at(game, p.x, p.z), p.z)


func _refresh() -> void:
	if not _built:
		return
	var q := CayGao.quest_of(CayGao.states(game), QUEST)
	var want: bool = str(q.get("s", "")) == "done"
	set_lit(want)


func set_lit(on: bool) -> void:
	lit = on
	for t in _tips:
		t.visible = on
	if smoke != null:
		smoke.emitting = on


func _process(delta: float) -> void:
	if not _built:
		return
	_poll += delta
	if _poll >= 1.5:
		_poll = 0.0
		_refresh()


# ------------------------------------------------------------ interactable

func priority() -> int:
	return 12


func _player_pos():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


# "stele", "bowl" or "" (the closer of the two within reach).
func near_what() -> String:
	var pp = _player_pos()
	if pp == null or not _built:
		return ""
	var ds := Vector2(pp.x - stele_spot().x, pp.z - stele_spot().z).length()
	var db := Vector2(pp.x - incense_spot().x, pp.z - incense_spot().z).length()
	if minf(ds, db) > REACH:
		return ""
	var step := _step()
	if step == 0 and ds <= REACH:
		return "stele"
	if step == 3 and db <= REACH:
		return "bowl"
	return "bowl" if db <= ds else "stele"


func prompt() -> String:
	if _busy or CayGao.talking(game):
		return ""
	match near_what():
		"stele":
			return "E · Đọc tên trên bia"
		"bowl":
			return "E · Thắp hương"
	return ""


func interact() -> bool:
	if _busy or CayGao.talking(game):
		return false
	var what := near_what()
	if what == "":
		return false
	_use.call(what)
	return true


func _lady_here() -> bool:
	var folk = game.get("story_folk")
	return folk == null or folk.lady.is_empty() or folk.lady_at_memorial()


# The quest step the child is on in the last quest (-1 when it is not active).
func _step() -> int:
	var q := CayGao.quest_of(CayGao.states(game), QUEST)
	return int(q.get("step", 0)) if str(q.get("s", "")) == "active" else -1


func _use(what: String) -> void:
	_busy = true
	var tr = game.get("quest_tracker")
	var step := _step()
	if what == "stele":
		if step == 0:
			await CayGao.say(game, "bia_doc")
			if tr != null:
				tr.notify({"type": "talk", "target": "bia_da"})
		else:
			game._toast(HEADING.capitalize() + ".")
	else:
		if step == 3 and not _lady_here():
			game._toast("Bà Lụa còn đang đi tới, cháu chờ bà một chút nhé.")
		elif step == 3:
			await CayGao.say(game, "thap_huong")
			if tr != null:
				tr.notify({"type": "talk", "target": "huong"})
		elif step >= 0:
			game._toast("Cháu nên đưa bà Lụa tới cùng rồi hãy thắp hương.")
		else:
			game._toast("Cháu thắp một nén hương, cúi đầu thật khẽ.")
	_busy = false

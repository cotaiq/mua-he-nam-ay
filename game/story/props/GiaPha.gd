extends Node3D
# game/story/props/GiaPha.gd (plan 6, S7): the family book of the old owners in Dinh thự hoang.
# A small table in the ground-floor room beside the west windows, with an oil lamp and the book
# lying open (item gia_pha_cu). E takes the book while the investigation quest asks for it; the
# quest sees the bag (QuestTracker) and the story reads it out (dinh_thu.json: d_doc_gia_pha).
# The lamp is the odd light the friends see from the gate: it burns from the night of the dare
# until the jade has been found (Gieng.lamp_lit) and lights the room from inside.
# Nothing here writes state. Words are data (assets/data/stories/dinh_thu.json).

const Places = preload("res://game/Places.gd")
const Gieng = preload("res://game/story/props/Gieng.gd")

const ITEM := "gia_pha_cu"
const BUILD_DELAY := 4
const REACH := 2.0

var game
var centre := Vector3.INF
var book: Node3D = null
var lamp_light: OmniLight3D = null

var _wait := BUILD_DELAY
var _built := false
var _busy := false
var _poll := 0.0
var _t := 0.0
var _st: Dictionary = {"quests": {}, "story": {}}
var _flame: MeshInstance3D = null
var _window_glow: MeshInstance3D = null
var window_light: OmniLight3D = null
var _lit := false


func setup(g) -> Node3D:
	game = g
	name = "GiaPha"
	return self


func _physics_process(_delta: float) -> void:
	if _built or game == null or game.get("scene_root") == null or game.get("player") == null:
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
	var p := Places.point("gia_pha")
	p.y = Gieng.ground_at(game, p.x, p.z)
	centre = p
	global_position = p
	var wood := _mat(Color(0.28, 0.18, 0.11), 0.85)
	# a low old table, a little crooked
	var top := _box(self, Vector3(1.15, 0.06, 0.72), Vector3(0.0, 0.78, 0.0), wood)
	top.rotation.y = 0.05
	for sx in [-0.5, 0.5]:
		for sz in [-0.3, 0.3]:
			_box(self, Vector3(0.07, 0.78, 0.07), Vector3(sx, 0.39, sz), wood)
	var solid := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.15, 0.84, 0.72)
	cs.shape = bs
	cs.position = Vector3(0.0, 0.42, 0.0)
	solid.add_child(cs)
	add_child(solid)
	# the book, open: a dark cloth cover and two cream pages, with a ribbon
	book = Node3D.new()
	book.name = "Sach"
	book.position = Vector3(-0.15, 0.82, 0.02)
	book.rotation.y = 0.3
	add_child(book)
	_box(book, Vector3(0.62, 0.03, 0.4), Vector3.ZERO, _mat(Color(0.32, 0.12, 0.1), 0.9))
	for sx in [-0.15, 0.15]:
		var page := _box(book, Vector3(0.28, 0.03, 0.34), Vector3(sx, 0.03, 0.0), _mat(Color(0.86, 0.8, 0.66), 1.0))
		page.rotation.z = sx * -0.25
	_box(book, Vector3(0.02, 0.005, 0.2), Vector3(0.12, 0.05, 0.12), _mat(Color(0.6, 0.15, 0.12), 0.9))
	# the oil lamp: a glass chimney on a small brass base
	var brass := _mat(Color(0.5, 0.36, 0.16), 0.4)
	brass.metallic = 0.6
	var lamp := Node3D.new()
	lamp.name = "Den"
	lamp.position = Vector3(0.36, 0.81, -0.12)
	add_child(lamp)
	var base := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.06
	bm.bottom_radius = 0.08
	bm.height = 0.1
	bm.radial_segments = 12
	base.mesh = bm
	base.material_override = brass
	base.position.y = 0.05
	lamp.add_child(base)
	var glass := MeshInstance3D.new()
	var gm := CylinderMesh.new()
	gm.top_radius = 0.04
	gm.bottom_radius = 0.05
	gm.height = 0.16
	gm.radial_segments = 12
	glass.mesh = gm
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.9, 0.85, 0.7, 0.28)
	gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gmat.roughness = 0.1
	glass.material_override = gmat
	glass.position.y = 0.18
	lamp.add_child(glass)
	_flame = MeshInstance3D.new()
	var fm := SphereMesh.new()
	fm.radius = 0.022
	fm.height = 0.06
	fm.radial_segments = 8
	fm.rings = 4
	_flame.mesh = fm
	var flm := StandardMaterial3D.new()
	flm.albedo_color = Color(1.0, 0.8, 0.4)
	flm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flame.material_override = flm
	_flame.position.y = 0.17
	_flame.visible = false
	lamp.add_child(_flame)
	lamp_light = OmniLight3D.new()
	lamp_light.light_color = Color(1.0, 0.72, 0.4)
	lamp_light.light_energy = 0.0
	lamp_light.omni_range = 6.5
	lamp_light.shadow_enabled = false
	lamp_light.position = Vector3(0.36, 1.05, -0.12)
	add_child(lamp_light)
	_build_window_glow()
	if game.has_method("register_interactable"):
		game.register_interactable(self)
	var svc = game.get("service")
	if svc != null and svc.has_signal("events_emitted"):
		svc.events_emitted.connect(func(_e: Array) -> void: _refresh())
	_refresh()
	print("GIA PHA at (%.1f, %.1f, %.1f)" % [p.x, p.y, p.z])


# The lamp seen from the yard and the gate: a warm glow behind the boarded west window nearest
# the table, and a little warm light spilling on the wall and the grass in front of it.
func _build_window_glow() -> void:
	var w := Places.point("cua_so_den")
	var y := Gieng.ground_at(game, w.x, w.z) + 1.65
	_window_glow = MeshInstance3D.new()
	_window_glow.name = "AnhDenCuaSo"
	var qm := QuadMesh.new()
	qm.size = Vector2(0.8, 1.1)
	_window_glow.mesh = qm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.6, 0.22, 0.5)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	_window_glow.material_override = m
	_window_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_window_glow.rotation.y = -PI * 0.5 # faces the yard (west)
	add_child(_window_glow)
	_window_glow.global_position = Vector3(w.x, y, w.z)
	_window_glow.visible = false
	window_light = OmniLight3D.new()
	window_light.light_color = Color(1.0, 0.68, 0.32)
	window_light.light_energy = 0.0
	window_light.omni_range = 4.5
	window_light.shadow_enabled = false
	add_child(window_light)
	window_light.global_position = Vector3(w.x - 0.8, y + 0.1, w.z)


# ------------------------------------------------------------ state

func has_book() -> bool:
	var inv = game.get("inventory") if game != null else null
	return inv != null and int(inv.count(ITEM)) > 0


# Is the book still on the table? Not once it is in the bag or handed over; it is put back on the
# table if the story still needs it and the bag no longer has it (thrown away, lost).
static func book_on_table(st: Dictionary, in_bag: bool) -> bool:
	if in_bag:
		return false
	var step := Gieng.story_step(st)
	return step < 0 or step <= Gieng.S_GIA_PHA or Gieng.book_needed(st)


func _refresh() -> void:
	if not _built:
		return
	_st = Gieng.states(game)
	_lit = Gieng.lamp_lit(_st)
	if book != null:
		book.visible = book_on_table(_st, has_book())
	if _flame != null:
		_flame.visible = _lit
	if _window_glow != null:
		_window_glow.visible = _lit


func _process(delta: float) -> void:
	if not _built:
		return
	_t += delta
	_poll += delta
	if _poll >= 1.0:
		_poll = 0.0
		_refresh()
	if lamp_light != null:
		var flick := 0.85 + 0.15 * sin(_t * 9.0) * sin(_t * 5.3)
		lamp_light.light_energy = 1.1 * flick if _lit else 0.0
	if window_light != null:
		window_light.light_energy = 1.3 * (0.85 + 0.15 * sin(_t * 7.0) * sin(_t * 3.7)) if _lit else 0.0


# ------------------------------------------------------------ interactable

func priority() -> int:
	return 12


func _player_pos():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


func near() -> bool:
	var pp = _player_pos()
	if pp == null or not _built:
		return false
	# the same storey only: the manor has five
	if absf(pp.y - centre.y) > 2.0:
		return false
	return Vector2(pp.x - centre.x, pp.z - centre.z).length() <= REACH


func _wants_book() -> bool:
	return Gieng.book_needed(_st) and not has_book()


func prompt() -> String:
	if _busy or not near() or Gieng.talking(game) or not book_on_table(_st, has_book()):
		return ""
	return "E · Lấy cuốn gia phả cũ" if _wants_book() else "E · Xem cuốn sổ cũ"


func interact() -> bool:
	if _busy or not near() or Gieng.talking(game) or not book_on_table(_st, has_book()):
		return false
	_busy = true
	if _wants_book():
		var got: int = game.give_item(ITEM, 1, false)
		if got <= 0:
			game._toast("Túi đầy rồi, không cầm thêm cuốn sổ được.")
		else:
			game._toast("Lấy được một cuốn gia phả cũ.")
			if book != null:
				book.visible = false
	else:
		_read.call()
	_busy = false
	return true


func _read() -> void:
	_busy = true
	await Gieng.say(game, "d_so_cu")
	_busy = false

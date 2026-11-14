extends Node3D
# game/quest/Litter.gd (plan 3, Q6): the five bags of rubbish that lie along the
# stream for the forest ranger's quest (kl_nhat_rac). They sit on the bank of the
# stream between the waterfall and the village: the places are found from the
# water map of ValleyDressing (1 m cells under every water surface) round the
# named place bai_rac (assets/places.json), one bag about every SPACING metres
# along the stream, alternately on the west and east bank. F picks one up
# (SceneRebuilder._pickup / _prompt ask this node): a Túi rác ("rac", a quest
# item) goes into the bag through game.give_item, like the herbs and the map
# fragment. Once the ranger has his rubbish (the quest is done) the bags are gone.
# Nothing here is saved: bags picked and not handed in come back on the next start.

const Places = preload("res://game/Places.gd")

const COUNT := 5
const SPACING := 16.0 # m between two bags along the stream
const BANK := 1.6 # m from the water's edge
const REACH := 1.9 # m: F picks up from here
const BUILD_DELAY := 4 # physics frames: the water map and the terrain must exist
const QUEST_ID := "kl_nhat_rac"
const ITEM := "rac"

var game
var bags: Array = [] # {node: Node3D, pos: Vector3, taken: bool}
var _wait := BUILD_DELAY
var _built := false
var _check_t := 0.0
var _gone := false


func setup(g) -> Node3D:
	game = g
	name = "Litter"
	return self


# ------------------------------------------------------------ where they lie

# Bank spots for the bags, west then east: [{x, z}] found from the water map of
# `is_water` (a Callable x, z -> bool) round `centre`. Pure: tests give a stream.
static func bank_spots(is_water: Callable, centre: Vector2, count := COUNT, spacing := SPACING, reach := 30.0) -> Array:
	var out: Array = []
	for i in count:
		var z := centre.y + (float(i) - float(count - 1) * 0.5) * spacing + (0.7 if i % 2 == 0 else -0.7)
		# the water on this row: the run of wet cells nearest the centre
		var lo := INF
		var hi := -INF
		var best := INF
		var x := centre.x - reach
		while x <= centre.x + reach:
			if is_water.call(x, z):
				var d := absf(x - centre.x)
				if d < best:
					best = d
					lo = x
					hi = x
				elif absf(x - hi) <= 1.01:
					hi = x
			x += 0.5
		if lo == INF:
			continue
		# extend the run both ways over the wet cells
		while is_water.call(lo - 0.5, z):
			lo -= 0.5
		while is_water.call(hi + 0.5, z):
			hi += 0.5
		var west: bool = i % 2 == 0
		var bx := lo - BANK if west else hi + BANK
		if is_water.call(bx, z): # a pond or a bend: the other bank
			bx = hi + BANK if west else lo - BANK
		if is_water.call(bx, z):
			continue
		out.append({"x": bx, "z": z})
	return out


func _water(x: float, z: float) -> bool:
	var vd = game.get("valley_dressing") if game != null else null
	return vd != null and vd.is_water(x, z)


func _ground(x: float, z: float) -> float:
	return game._ground_height(x, z) if game != null and game.has_method("_ground_height") else 0.0


# ------------------------------------------------------------ building

func _physics_process(_delta: float) -> void:
	if _built or game == null or game.get("scene_root") == null:
		return
	_wait -= 1
	if _wait <= 0:
		_built = true
		build_world()


func build_world() -> void:
	var c := Places.point("bai_rac")
	for s in bank_spots(_water, Vector2(c.x, c.z)):
		var pos := Vector3(float(s.x), _ground(float(s.x), float(s.z)), float(s.z))
		var node := _make_bag(bags.size())
		game.scene_root.add_child(node)
		node.global_position = pos
		bags.append({"node": node, "pos": pos, "taken": false})
	print("LITTER: %d bags along the stream" % bags.size())


func _mat(c: Color, rough: float, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


# A knotted rubbish bag, a torn sheet of paper and a can beside it, ~0.5 m across.
func _make_bag(index: int) -> Node3D:
	var root := Node3D.new()
	root.name = "Litter%d" % index
	root.rotation.y = float(index) * 1.9
	var plastic := _mat(Color(0.14, 0.2, 0.34), 0.28)
	var body := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.3
	sm.height = 0.5
	sm.radial_segments = 14
	sm.rings = 8
	body.mesh = sm
	body.material_override = plastic
	body.position = Vector3(0.0, 0.2, 0.0)
	body.scale = Vector3(1.0, 0.85, 0.9)
	root.add_child(body)
	var lump := MeshInstance3D.new() # a second bulge: a bag stuffed full is not a drop
	var lm := SphereMesh.new()
	lm.radius = 0.2
	lm.height = 0.34
	lump.mesh = lm
	lump.material_override = plastic
	lump.position = Vector3(0.17, 0.14, 0.1)
	lump.scale = Vector3(1.0, 0.8, 1.0)
	root.add_child(lump)
	var knot := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.02
	cm.bottom_radius = 0.1
	cm.height = 0.12
	knot.mesh = cm
	knot.material_override = plastic
	knot.position = Vector3(0.0, 0.43, 0.0)
	knot.rotation.z = 0.25
	root.add_child(knot)
	var paper := MeshInstance3D.new()
	var pm := BoxMesh.new()
	pm.size = Vector3(0.24, 0.008, 0.17)
	paper.mesh = pm
	paper.material_override = _mat(Color(0.86, 0.84, 0.78), 0.9)
	paper.position = Vector3(0.38, 0.01, 0.12)
	paper.rotation.y = 0.6
	root.add_child(paper)
	var can := MeshInstance3D.new()
	var km := CylinderMesh.new()
	km.top_radius = 0.035
	km.bottom_radius = 0.035
	km.height = 0.12
	can.mesh = km
	can.material_override = _mat(Color(0.72, 0.72, 0.74), 0.35, 0.8)
	can.position = Vector3(-0.36, 0.04, -0.15)
	can.rotation.z = 1.4
	root.add_child(can)
	return root


# ------------------------------------------------------------ picking up

func _nearest(ppos: Vector3) -> int:
	var best := -1
	var bd := REACH
	for i in bags.size():
		var b: Dictionary = bags[i]
		if b.taken:
			continue
		var d := Vector2(ppos.x - b.pos.x, ppos.z - b.pos.z).length()
		if d < bd:
			bd = d
			best = i
	return best


func bags_left() -> int:
	var n := 0
	for b in bags:
		if not b.taken:
			n += 1
	return n


# "F · Nhặt túi rác" beside a bag, else "".
func prompt(ppos: Vector3) -> String:
	if _gone or _nearest(ppos) < 0:
		return ""
	return "F · Nhặt túi rác"


# F beside a bag: it goes into the bag (a full bag leaves it lying there).
func pickup(ppos: Vector3) -> bool:
	if _gone:
		return false
	var i := _nearest(ppos)
	if i < 0:
		return false
	var got: int = game.give_item(ITEM, 1, false)
	if got <= 0:
		game._toast("Túi đầy rồi, không xách thêm túi rác được.")
		return true
	var b: Dictionary = bags[i]
	b.taken = true
	if is_instance_valid(b.node):
		b.node.visible = false
	if game.get("player_skills") != null:
		game.player_skills.play_clip("Farm_Harvest", 1.0)
	game._toast("Nhặt được một túi rác (%d/%d)." % [mini(int(game.inventory.count(ITEM)), COUNT), COUNT])
	return true


# ------------------------------------------------------------ the quest is over

func _process(delta: float) -> void:
	_check_t += delta
	if _check_t < 1.0 or _gone or game == null or game.get("service") == null:
		return
	_check_t = 0.0
	if str(game.service.state.get_at("quests/%s/s" % QUEST_ID, "")) == "done":
		_gone = true
		for b in bags:
			if is_instance_valid(b.node):
				b.node.visible = false

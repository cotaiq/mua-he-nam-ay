extends Node3D
# game/life/base/TreeHouse.gd — R2-G3: the player's base camp, a tree house
# by the football ground (PRD.md W3.4: "chòi trên cây gần sân bóng, hình khối
# theo cấp"). One tree, then a silhouette per saved level of profile/base
# (AC-11.2: every level changes the shape a player can see from the ground,
# AC-11.5: a reload shows the saved level). The blocks come from the pure
# blocks_for(level) table below — the unit test compares levels through it
# without rendering. Two E points, both registered through the router: the
# ladder's foot opens BasePanel (UI-UX-R2 §2 rule 1) and, from level 3, the
# bed under the deck sleeps the child through the same chain as the bed at
# home (G4, AR6 — game/life/Sleep.gd).
#
# State is read-only here: the level is BaseRules.level_of(profile/base) and
# the shape follows it — never the other way round. A slow poll notices an
# upgrade the service applied while the panel was open (the game is paused
# then, so the next tick after closing rebuilds the camp) and a save loaded
# mid-play (AC-11.5 on the world side).

const BaseRules = preload("res://game/core/BaseRules.gd")

const SPOT := Vector2(-25.0, -136.0) # just west of the football ground's brick goal, clear of the pitch
const DOOR_OFFSET := Vector3(2.35, 0.0, 0.55) # the ladder's foot, toward the field
const RANGE := 2.6 # metres the child stands in to reach the ladder
# R2-G4 (AR6): the bed stands on the deck from level 3 (blocks_for); its E
# point is the ground spot right under the bed side — the child looks up at
# the plank they sleep on, the prompt says "E · Ngủ" word for word like the
# bed at home (UI-UX-R2 §4).
const BED_OFFSET := Vector3(-0.6, 0.0, 0.85)
const BED_RANGE := 1.6
const POLL := 0.5 # seconds between level reads

const TRUNK_H := 7.4
const TRUNK_R := 0.5
const DECK_Y := 4.35 # the platform sits on the trunk's fork

# Colours: plain unshaded house palette, close to the village's wood and
# thatch so the camp reads as built by the child, not as a new building set.
const C_TRUNK := Color(0.36, 0.28, 0.2)
const C_LEAF := Color(0.25, 0.42, 0.2)
const C_WOOD := Color(0.55, 0.42, 0.27)
const C_PLANK := Color(0.62, 0.5, 0.33)
const C_THATCH := Color(0.62, 0.52, 0.26)
const C_DARK := Color(0.4, 0.3, 0.18)
const C_BED := Color(0.75, 0.66, 0.5)
const C_TANK := Color(0.45, 0.55, 0.6)

var game
var level := -1 # what is built right now; -1 = nothing yet
var door := Vector3.INF # world position of the ladder's foot
var bed := Vector3.INF # world position under the bed side (G4, level 3+)
var _t := 0.0


# The camp's blocks for a level, pure (the test's door): each entry
# {p: Vector3 offset from the tree's base, s: Vector3 size, c: Color,
# cyl: true for a cylinder on y}. Level 0 is the "Một tấm ván và một ước
# mơ" of the panel's empty state: one plank in the fork, nothing else —
# the tree itself is drawn on top of these whatever the level. Every level
# strictly adds blocks, so two levels can never share a silhouette
# (AC-11.2) and the test can tell them apart by counting.
static func blocks_for(level: int) -> Array:
	var out: Array = []
	# level 0: the one plank
	out.append(_b(Vector3(0, DECK_Y, 0), Vector3(2.4, 0.12, 1.2), C_PLANK))
	if level >= 1:
		# the deck, four posts under it, a thatch roof, ladder rails
		out.append(_b(Vector3(0, DECK_Y + 0.08, 0), Vector3(3.3, 0.14, 2.7), C_WOOD))
		for x in [-1.35, 1.15]:
			for z in [-1.05, 0.95]:
				out.append(_b(Vector3(x, DECK_Y - 0.9, z), Vector3(0.16, 1.8, 0.16), C_WOOD))
		out.append(_b(Vector3(0, DECK_Y + 2.75, 0), Vector3(3.9, 0.18, 3.3), C_THATCH))
		out.append(_b(Vector3(0, DECK_Y + 3.0, 0), Vector3(0.35, 0.22, 0.35), C_DARK))
		for z in [-0.35, 0.35]:
			out.append(_b(Vector3(2.1, DECK_Y * 0.5, z), Vector3(0.09, DECK_Y, 0.09), C_WOOD))
	if level >= 2:
		# the workshop wing: a wider floor to the west, a bench and a tool wall
		out.append(_b(Vector3(-2.6, DECK_Y + 0.08, 0), Vector3(2.4, 0.14, 2.4), C_WOOD))
		out.append(_b(Vector3(-2.6, DECK_Y + 0.55, -0.8), Vector3(1.8, 0.1, 0.7), C_PLANK))
		out.append(_b(Vector3(-3.6, DECK_Y + 0.9, 0.7), Vector3(0.12, 1.5, 2.2), C_DARK))
	if level >= 3:
		# the cabinet and the bed on the main deck (AC-13's shelf comes with G4)
		out.append(_b(Vector3(1.0, DECK_Y + 0.62, -0.85), Vector3(0.9, 0.95, 0.5), C_DARK))
		out.append(_b(Vector3(-0.6, DECK_Y + 0.3, 0.85), Vector3(1.7, 0.35, 0.8), C_BED))
		out.append(_b(Vector3(-1.25, DECK_Y + 0.55, 0.85), Vector3(0.35, 0.15, 0.7), Color(0.9, 0.87, 0.8)))
	if level >= 4:
		# the loft: a half floor over the bed side on two columns
		out.append(_b(Vector3(-0.4, DECK_Y + 1.85, 0.55), Vector3(2.6, 0.12, 1.6), C_PLANK))
		for x in [-1.55, 0.75]:
			out.append(_b(Vector3(x, DECK_Y + 1.25, 1.2), Vector3(0.14, 1.2, 0.14), C_WOOD))
		for x in [-1.4, -0.4, 0.6]:
			out.append(_b(Vector3(x, DECK_Y + 2.25, 1.25), Vector3(0.1, 0.7, 0.1), C_WOOD))
	if level >= 5:
		# the second roof over the loft and the water tank
		out.append(_b(Vector3(-0.4, DECK_Y + 2.95, 0.4), Vector3(3.0, 0.16, 2.6), C_THATCH))
		out.append(_b(Vector3(-0.4, DECK_Y + 3.2, 0.4), Vector3(0.3, 0.2, 0.3), C_DARK))
		out.append(_b(Vector3(-2.6, DECK_Y + 0.75, 1.35), Vector3(0.85, 1.1, 0.85), C_TANK, true))
	return out


static func _b(p: Vector3, s: Vector3, c: Color, cyl := false) -> Dictionary:
	return {"p": p, "s": s, "c": c, "cyl": cyl}


# The saved level, read defensively (BaseRules.level_of already maps garbage
# to 0): through the scene's core when there is one, else the service's
# state — the headless tests inject either.
func saved_level() -> int:
	var st = _state()
	if st == null or not st.has_method("get_at"):
		return 0
	return BaseRules.level_of(st.get_at(BaseRules.PATH, null))


func _state():
	if game == null:
		return null
	var core = game.get("core")
	if core != null and core.has_method("get_at"):
		return core
	var svc = game.get("service")
	if svc != null and svc.get("state") != null:
		return svc.state
	return null


func setup(g) -> Node3D:
	game = g
	name = "TreeHouse"
	return self


func _ready() -> void:
	var y := _ground(SPOT.x, SPOT.y)
	position = Vector3(SPOT.x, y, SPOT.y)
	door = position + DOOR_OFFSET
	bed = position + BED_OFFSET
	_build_tree()
	refresh()
	set_process(true)


func _ground(x: float, z: float) -> float:
	if game != null and game.has_method("_ground_height"):
		return float(game._ground_height(x, z))
	return 0.0


# Reads the saved level and rebuilds the camp when it moved (the upgrade
# happened behind the paused panel, the save loaded mid-play). Returns the
# level now built. Safe to call any time; the test drives it directly.
func refresh() -> int:
	var want := saved_level()
	if want == level and get_node_or_null("Camp") != null:
		return level
	level = want
	var old := get_node_or_null("Camp")
	if old != null:
		remove_child(old)
		old.queue_free()
	var camp := Node3D.new()
	camp.name = "Camp"
	add_child(camp)
	var blocks := blocks_for(level)
	for b in blocks:
		_block(camp, b)
	return level


func _process(delta: float) -> void:
	_t += delta
	if _t < POLL:
		return
	_t = 0.0
	refresh()


# --- the tree and the blocks -------------------------------------------------

func _build_tree() -> void:
	var trunk := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = TRUNK_R * 0.7
	cyl.bottom_radius = TRUNK_R
	cyl.height = TRUNK_H
	trunk.mesh = cyl
	trunk.position = Vector3(0, TRUNK_H * 0.5, 0)
	trunk.material_override = _mat(C_TRUNK)
	add_child(trunk)
	var body := StaticBody3D.new()
	body.name = "Trunk body"
	add_child(body)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = TRUNK_R
	shape.height = TRUNK_H
	cs.shape = shape
	cs.position = Vector3(0, TRUNK_H * 0.5, 0)
	body.add_child(cs)
	for i in 3: # the crown: three leaf blobs round the fork
		var blob := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = 1.7 - 0.25 * float(i % 2)
		s.height = s.radius * 2.0
		blob.mesh = s
		var a := TAU * i / 3.0 + 0.4
		blob.position = Vector3(cos(a) * 1.1, DECK_Y + 2.1 + 0.4 * float(i % 2), sin(a) * 1.1)
		blob.material_override = _mat(C_LEAF)
		add_child(blob)


func _block(parent: Node3D, b: Dictionary) -> void:
	var mi := MeshInstance3D.new()
	var size: Vector3 = b.s
	if b.get("cyl", false):
		var m := CylinderMesh.new()
		m.top_radius = size.x * 0.5
		m.bottom_radius = size.x * 0.5
		m.height = size.y
		mi.mesh = m
	else:
		var m := BoxMesh.new()
		m.size = size
		mi.mesh = m
	mi.position = b.p
	mi.material_override = _mat(b.c)
	parent.add_child(mi)


var _mats := {}


func _mat(c: Color) -> StandardMaterial3D:
	if _mats.has(c):
		return _mats[c]
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	_mats[c] = m
	return m


# --- the door (InteractionRouter's E) ---------------------------------------

func priority() -> int:
	return 10 # the ladder beats the generic world when standing right at it


# The router calls prompt() with no arguments (InteractionRouter._prompt's
# duck type, like every registered interactable): the camp measures its own
# distance to game.player. The ladder first, then the bed (from level 3).
func prompt() -> String:
	var p := _player_at()
	if not p.is_finite():
		return ""
	if _near(p):
		return "E · Căn cứ"
	if _near_bed(p):
		return "E · Ngủ"
	return ""


# The player's feet, INF when the scene has no player yet (a bare test rig).
func _player_at() -> Vector3:
	if game == null:
		return Vector3.INF
	var pl = game.get("player")
	if pl == null or not (pl is Node3D):
		return Vector3.INF
	return (pl as Node3D).position


func _near(player_pos: Vector3) -> bool:
	return Vector2(player_pos.x - door.x, player_pos.z - door.z).length() <= RANGE


func _near_bed(player_pos: Vector3) -> bool:
	# below level 3 there is no bed on the deck (blocks_for), so no prompt
	if level < 3 or not bed.is_finite():
		return false
	return Vector2(player_pos.x - bed.x, player_pos.z - bed.z).length() <= BED_RANGE


func interact() -> bool:
	var p := _player_at()
	if not p.is_finite():
		return false
	if _near(p):
		var hud = game.get_node_or_null("HUD") if game.has_method("get_node_or_null") else null
		if hud != null and hud.has_method("open_base"):
			hud.open_base()
			return true
		if game.has_method("_toast"):
			game._toast("Sổ căn cứ chưa mở được ở đây.")
		return true
	if _near_bed(p):
		_sleep_ask()
		return true
	return false


# AR6 / AC-14.1: the bed asks once (UI-UX-R2 §4's ConfirmSheet), then runs
# the SAME sleep chain Home runs — game/life/Sleep.gd, raised there for
# exactly this call. Without a HUD to ask on (a headless rig), it sleeps at
# once: the chain's own no-fade path, the one Home's tests already use.
func _sleep_ask() -> void:
	var hud = game.get_node_or_null("HUD") if game.has_method("get_node_or_null") else null
	var root = hud.get("root") if hud != null else null
	if root == null:
		preload("res://game/life/Sleep.gd").go(game, self)
		return
	var sheet := preload("res://game/ui/ConfirmSheet.gd").new()
	sheet.answered.connect(func(ok: bool):
		if ok:
			preload("res://game/life/Sleep.gd").go(game, self))
	sheet.ask(root, "Ngủ đến sáng mai? Tiến trình sẽ được lưu.", "Ngủ")

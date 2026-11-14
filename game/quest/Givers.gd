extends Node3D
# game/quest/Givers.gd (plan 3, Q3): the places in the village that give
# quests, from assets/data/givers.json: the notice board by the spawn (sheets
# of paper show how many jobs can still be taken today), a sign over the door
# of the elder's house, the police post, the vet and forestry stations, the
# post office and the community hall, and an adult standing at the door of the
# stations. One object serves them all: register_interactable(givers) gives
# prompt() / interact() for whichever is within NEAR of the player.
# interact() is synchronous: it tells the quest tracker the player talked to
# the giver, then opens a small panel (pauses nothing) that lists what the giver
# offers now (QuestRules); "Nhận" sends quest_accept. Nothing on offer: the
# giver's greeting. The panel closes with Esc or when the player walks > 4 m
# away. Mẹ (`me`) is only declared here: Home builds and serves her; a "place"
# giver (bai_tap_cung) likewise belongs to its own system (ArcheryRange).

const QuestRules = preload("res://game/core/QuestRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const WorldSigns = preload("res://game/life/village/WorldSigns.gd")
const UiKit = preload("res://game/life/UiKit.gd")

const NEAR := 2.5 # m: the prompt shows
const PANEL_AWAY := 4.0 # m: the panel closes
const SHEETS := 3
const SIGN_Y := 2.5 # m above the ground: the middle of a door sign
const BUILD_DELAY := 3 # physics frames: the village colliders must exist for the facade rays
const REFRESH_EVERY := 3.0 # s between notice-board sheet updates
const SIGN_COLOURS := {
	"truong_thon": "#a98a52", "cong_an": "#4d72a8", "thu_y": "#5f9d70", "kiem_lam": "#4f8a45",
	"buu_dien": "#c04a3a", "nha_van_hoa": "#c9a64b",
}
const GameClock = preload("res://game/life/GameClock.gd")
const WOOD := Color(0.36, 0.25, 0.16)

var game
var entries: Array = []
var panel: Control = null
var panel_id := ""

var sign_ats: Dictionary = {} # id -> Vector3 where its sign hangs (set when built)
var _pos_cache: Dictionary = {} # id -> ground-snapped Vector3, computed once
var _by_id: Dictionary = {}
var _npcs: Dictionary = {} # id -> {node, rig, yaw}
var _sheets: Array = [] # the board's paper sheets (MeshInstance3D)
var _wait := BUILD_DELAY
var _refresh_t := 0.0
var _built := false
var _pick: Array = [] # quest ids the panel shows, by number key


func setup(g) -> Node3D:
	game = g
	name = "Givers"
	var t := DataStore.table("givers")
	var list = t.get("givers", [])
	if list is Array:
		for e in list:
			if e is Dictionary and str(e.get("id", "")) != "":
				entries.append(e)
				_by_id[str(e.id)] = e
	return self


# ------------------------------------------------------------ pure helpers

# How many sheets of paper hang on the board: the jobs on offer, no more than
# the board still has to give today, at most SHEETS.
static func sheet_count(n_offers: int, used_today: int, cap: int) -> int:
	return clampi(mini(n_offers, cap - used_today), 0, SHEETS)


static func _colour(v, fallback := Color.WHITE) -> Color:
	if v is String and Color.html_is_valid(v):
		return Color(v)
	if v is Color:
		return v
	return fallback


static func _outfit(d: Dictionary) -> Dictionary:
	var out := {"soft": true} # staff are grown-ups without the base body's muscle relief
	for k in d:
		var v = d[k]
		if k in ["shirt", "pants", "hair"] and v is String:
			out[k] = _colour(v)
		else:
			out[k] = v
	return out


# ------------------------------------------------------------ lookups

func entry(id: String) -> Dictionary:
	return _by_id.get(id, {})


func _ground(x: float, z: float) -> float:
	if game != null and game.has_method("_ground_height"):
		return game._ground_height(x, z)
	return 0.0


# Where the giver is (y on the ground when the file says 0).
func pos_of(id: String) -> Vector3:
	if _pos_cache.has(id):
		return _pos_cache[id]
	var e := entry(id)
	var p = e.get("pos")
	if not (p is Array) or p.size() < 3:
		return Vector3.INF # not cached: the entry may not exist yet
	var y := float(p[1])
	if y == 0.0:
		y = _ground(float(p[0]), float(p[2]))
	var v := Vector3(float(p[0]), y, float(p[2]))
	_pos_cache[id] = v
	return v


func _player_pos():
	var pl = game.get("player") if game != null else null
	if pl == null or not (pl is Node3D):
		return null
	return pl.global_position if pl.is_inside_tree() else pl.position


func _is_night() -> bool:
	var c = game.get("clock") if game != null else null
	return c != null and c.has_method("is_night") and bool(c.is_night())


# Is this giver one of ours? Me is Home's; the elder (plan 3, Q5) is his own
# person once game.elder exists (his door sign stays ours).
func _serves(e: Dictionary) -> bool:
	var id := str(e.get("id", ""))
	if id == "truong_thon" and game != null and game.get("elder") != null:
		return false
	# a "place" giver (the archery range) is served by its own owner (ArcheryRange's board)
	return id != "me" and str(e.get("kind", "")) != "place"


# A station with staff is closed while it is night (same rule that hides the staff).
func _closed(e: Dictionary) -> bool:
	return e.get("npc") is Dictionary and _is_night()


static func _hhmm(minute: float) -> String:
	return "%d:%02d" % [floori(minute / 60.0), int(minute) % 60]


# "Trạm thú y đóng cửa rồi. Sáng mai cháu quay lại nhé (5:30–18:30)."
func closed_text(e: Dictionary) -> String:
	var sg = e.get("sign")
	if sg is String and sg != "":
		return "%s đóng cửa rồi. Sáng mai cháu quay lại nhé (%s–%s)." % [_sentence(sg), _hhmm(GameClock.NIGHT_END), _hhmm(GameClock.NIGHT_START)]
	return "%s đã về rồi. Sáng mai cháu quay lại nhé (%s–%s)." % [str(e.get("name", "")), _hhmm(GameClock.NIGHT_END), _hhmm(GameClock.NIGHT_START)]


# "TRẠM THÚ Y" -> "Trạm thú y"
static func _sentence(s: String) -> String:
	var low := s.to_lower()
	return low.substr(0, 1).to_upper() + low.substr(1) if low != "" else low


# The nearest giver within `reach` of the player, or {}.
func _nearest(reach: float) -> Dictionary:
	var pp = _player_pos()
	if pp == null:
		return {}
	var best := {}
	var bd := reach
	for e in entries:
		if not _serves(e):
			continue
		var p := pos_of(str(e.id))
		if not is_finite(p.x):
			continue
		var d := Vector2(pp.x - p.x, pp.z - p.z).length()
		if d < bd:
			bd = d
			best = e
	return best


func _low_first(s: String) -> String:
	return s.substr(0, 1).to_lower() + s.substr(1) if s != "" else s


# ------------------------------------------------------------ interactable

# Before the city vendors and the bus signs when both are in reach (I3: the
# post-office letter is handed in to the market seller, who stands among stalls).
func priority() -> int:
	return 10


func prompt() -> String:
	var e := _nearest(NEAR)
	if e.is_empty():
		return ""
	if str(e.get("kind", "")) == "board":
		return "E · Xem bảng tin"
	if _closed(e):
		return "E · Đọc biển" if e.get("sign") is String else "E · Nói chuyện"
	if e.get("npc") is Dictionary:
		return "E · Nói chuyện với %s" % _low_first(str(e.get("name", "")))
	return "E · Hỏi việc: %s" % str(e.get("name", ""))


func interact() -> bool:
	var e := _nearest(NEAR)
	if e.is_empty():
		return false
	var id := str(e.id)
	var tr = game.get("quest_tracker") if game != null else null
	if _closed(e):
		# C1: knocking at a closed station still counts as the visit for a quest
		# step; only the offer panel stays shut.
		if tr != null:
			tr.notify({"type": "talk", "target": id})
		if game.has_method("_toast"):
			game._toast(closed_text(e))
		return true
	if tr != null:
		tr.notify({"type": "talk", "target": id})
	open_panel(id)
	return true


# ------------------------------------------------------------ offers

func _levelled() -> Array:
	var svc = game.get("service")
	var lvl := int(svc.level.call()) if svc.level.is_valid() else 1
	var flags = svc.state.get_at("profile/flags", {})
	var qs = svc.state.get_at("quests", {})
	return [qs if qs is Dictionary else {}, lvl, flags if flags is Dictionary else {}, svc.day()]


# The quests this giver has on offer now, in file order (QuestRules.can_accept
# over the tracker's cached defs). The notice board also stops at its daily cap.
func offers_for(id: String) -> Array[String]:
	var out: Array[String] = []
	if game == null or game.get("service") == null:
		return out
	var tr = game.get("quest_tracker")
	var book: Dictionary = tr.defs() if tr != null else QuestRules.defs(bool(game.service.get_meta("include_test", false)))
	var st := _levelled()
	for qid in book:
		var d: Dictionary = book[qid]
		if str(d.get("giver", "")) == id and not bool(d.get("auto", false)) and QuestRules.can_accept(d, st[0], st[1], st[2], st[3]) == "":
			out.append(str(qid))
	if id == "bang_tin":
		var left := PriceRules.cap("board", 3) - DailyRules.used(game.service.state.data.get("daily", {}), "board")
		if left <= 0:
			out.clear()
	return out


func _board_left() -> int:
	return PriceRules.cap("board", 3) - DailyRules.used(game.service.state.data.get("daily", {}), "board")


# ------------------------------------------------------------ the panel

func open_panel(id: String) -> void:
	close_panel()
	var e := entry(id)
	if e.is_empty():
		return
	panel_id = id
	var hud: Node = game.get_node_or_null("HUD") if game != null and game.has_method("get_node_or_null") else null
	var root: Control = hud.root if hud != null and "root" in hud else null
	var pc := PanelContainer.new()
	pc.name = "GiverPanel"
	pc.add_theme_stylebox_override("panel", UiKit.glass(hud, 16, Color(0.06, 0.08, 0.1, 0.9), 22, 18))
	pc.set_anchors_preset(Control.PRESET_CENTER)
	pc.position = Vector2(-260, -220)
	pc.custom_minimum_size = Vector2(520, 0)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	pc.add_child(vb)
	vb.add_child(UiKit.label(hud, str(e.get("name", "")), 24, Color(1, 0.92, 0.7), 700))
	var offers := offers_for(id)
	_pick = []
	var defs: Dictionary = game.quest_tracker.defs() if game.get("quest_tracker") != null else {}
	if offers.is_empty():
		var greet := UiKit.label(hud, str(e.get("greet", "")), 16, Color(0.9, 0.92, 0.94))
		greet.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		greet.custom_minimum_size = Vector2(470, 0)
		vb.add_child(greet)
	else:
		vb.add_child(UiKit.label(hud, "Việc đang cần người (phím số để nhận)", 15, Color(0.85, 0.88, 0.9)))
		for i in offers.size():
			var qid: String = offers[i]
			_pick.append(qid)
			var d: Dictionary = defs.get(qid, {})
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			var col := VBoxContainer.new()
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			col.add_child(UiKit.label(hud, "%s · %s" % [str(i + 1) if i < 9 else " ", str(d.get("title", qid))], 18, Color(1, 1, 1), 700))
			var line := _describe(d)
			if line != "":
				var sub := UiKit.label(hud, line, 14, Color(0.8, 0.84, 0.86))
				sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				sub.custom_minimum_size = Vector2(360, 0)
				col.add_child(sub)
			row.add_child(col)
			var b := Button.new()
			b.name = "Accept_" + qid
			b.text = "Nhận"
			b.focus_mode = Control.FOCUS_NONE
			b.custom_minimum_size = Vector2(90, 40)
			UiKit.skin(hud, b, 10)
			b.pressed.connect(func(): accept(qid))
			row.add_child(b)
			vb.add_child(row)
	var close := Button.new()
	close.name = "Close"
	close.text = "Thôi (Esc)"
	close.focus_mode = Control.FOCUS_NONE
	UiKit.skin(hud, close, 10)
	close.pressed.connect(close_panel)
	vb.add_child(close)
	if root != null:
		root.add_child(pc)
	else:
		game.add_child(pc)
	panel = pc


# One line about a quest: the first step and the rewards.
func _describe(d: Dictionary) -> String:
	var steps := QuestRules.steps_of(d)
	var parts: Array[String] = []
	if not steps.is_empty() and steps[0] is Dictionary and str(steps[0].get("text", "")) != "":
		parts.append(str(steps[0].text))
	var rw: Array[String] = []
	for r in d.get("rewards", []):
		if not (r is Dictionary):
			continue
		match str(r.get("kind", "")):
			"xu":
				rw.append("%d xu" % int(r.get("n", 0)))
			"xp":
				rw.append("%d kinh nghiệm" % int(r.get("n", 0)))
			_:
				rw.append("%d %s" % [int(r.get("n", 1)), str(r.get("id", r.get("kind", "")))])
	if not rw.is_empty():
		parts.append("Thưởng: " + ", ".join(rw))
	return " · ".join(parts)


func close_panel() -> void:
	if panel != null and is_instance_valid(panel):
		if panel.is_inside_tree():
			panel.queue_free()
		else:
			panel.free()
	panel = null
	panel_id = ""
	_pick = []


func _panel_open() -> bool:
	return panel != null and is_instance_valid(panel) and not panel.is_queued_for_deletion()


# What the player reads when quest_accept says no.
static func accept_error_text(err: String) -> String:
	match err:
		"board_full":
			return "Hôm nay bảng tin hết việc rồi, mai quay lại nhé."
		"locked":
			return "Cháu chưa làm xong việc trước đó nên chưa nhận được việc này."
		"level":
			return "Cháu chưa đủ cấp để nhận việc này."
		"active":
			return "Cháu đang làm việc này rồi."
		"done":
			return "Cháu đã làm xong việc này rồi."
		"no_quest":
			return "Việc này không còn nữa."
	return "Chưa nhận được việc này."


# Nhận: quest_accept through the service, then the list is shown again.
func accept(qid: String) -> void:
	if game == null or game.get("service") == null:
		return
	var id := panel_id
	var r = await game.service.request("quest_accept", {"id": qid})
	if not (r is Dictionary) or not bool(r.get("ok", false)):
		var err := str(r.get("error", "")) if r is Dictionary else ""
		if game.has_method("_toast"):
			game._toast(accept_error_text(err))
	if _panel_open() and panel_id == id and id != "":
		open_panel(id)


# Closes the panel when the player has walked away.
func check_panel() -> void:
	if not _panel_open():
		return
	var pp = _player_pos()
	var p := pos_of(panel_id)
	if pp == null or not is_finite(p.x):
		return
	if Vector2(pp.x - p.x, pp.z - p.z).length() > PANEL_AWAY:
		close_panel()


func _unhandled_input(event: InputEvent) -> void:
	if not _panel_open() or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		close_panel()
		get_viewport().set_input_as_handled()
		return
	var n: int = int(event.keycode) - KEY_1
	if n >= 0 and n < mini(9, _pick.size()):
		accept(_pick[n])
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	check_panel()
	if not _built:
		return
	_refresh_t += delta
	if _refresh_t >= REFRESH_EVERY:
		_refresh_t = 0.0
		refresh_sheets()
	_face_players(delta)


func _physics_process(_delta: float) -> void:
	if _built or game == null or game.get("scene_root") == null:
		return
	_wait -= 1
	if _wait <= 0:
		_built = true
		build_world()


# ------------------------------------------------------------ the world

func build_world() -> void:
	for e in entries:
		if str(e.get("kind", "")) == "board":
			_build_board(e)
		if e.get("sign") is String:
			_build_sign(e)
		if e.get("npc") is Dictionary:
			_build_npc(e)
	refresh_sheets()


func _out_of(e: Dictionary) -> Vector3:
	var yaw := float(e.get("yaw", 0.0))
	return Vector3(sin(yaw), 0.0, cos(yaw))


func refresh_sheets() -> void:
	if _sheets.is_empty() or game == null or game.get("service") == null:
		return
	var n := sheet_count(offers_for("bang_tin").size(), PriceRules.cap("board", 3) - _board_left(), PriceRules.cap("board", 3))
	for i in _sheets.size():
		if is_instance_valid(_sheets[i]):
			_sheets[i].visible = i < n


# The notice board: a wooden frame 1.6 x 1.1 m on two posts under a small
# roof, three sheets of paper on a cork face, facing the road.
func _build_board(e: Dictionary) -> void:
	var p := pos_of(str(e.id))
	var root := Node3D.new()
	root.name = "NoticeBoard"
	root.rotation.y = float(e.get("yaw", 0.0))
	game.scene_root.add_child(root)
	root.global_position = p
	var wood := _mat(WOOD)
	var dark := _mat(WOOD.darkened(0.3))
	var cork := _mat(Color(0.5, 0.37, 0.24))
	var paper := _mat(Color(0.95, 0.93, 0.86))
	var ink := _mat(Color(0.25, 0.25, 0.3))
	var bottom := 1.0
	var h := 1.1
	var w := 1.6
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(0.11, 2.45, 0.11), Vector3(sx * (w * 0.5 + 0.04), 1.225, 0.0), wood)
	_box(root, Vector3(w, h, 0.05), Vector3(0.0, bottom + h * 0.5, 0.0), cork)
	_box(root, Vector3(w + 0.16, 0.07, 0.1), Vector3(0.0, bottom + h + 0.035, 0.03), wood)
	_box(root, Vector3(w + 0.16, 0.07, 0.1), Vector3(0.0, bottom - 0.035, 0.03), wood)
	for sx in [-1.0, 1.0]:
		_box(root, Vector3(0.07, h, 0.1), Vector3(sx * (w * 0.5 + 0.035), bottom + h * 0.5, 0.03), wood)
	# a header plank with the title, and the roof over it
	_box(root, Vector3(w + 0.16, 0.3, 0.1), Vector3(0.0, bottom + h + 0.18, 0.03), dark)
	for sz in [-1.0, 1.0]:
		var pl := _box(root, Vector3(w + 0.5, 0.05, 0.42), Vector3(0.0, 2.5, sz * 0.19), dark)
		pl.rotation.x = sz * 0.38
	var title := Label3D.new()
	title.text = "BẢNG TIN"
	title.font_size = 64
	title.pixel_size = 0.0034
	title.modulate = Color(0.98, 0.94, 0.8)
	title.outline_size = 0
	title.position = Vector3(0.0, bottom + h + 0.18, 0.085)
	root.add_child(title)
	# the sheets, a little crooked; stripes for the writing
	var spots := [Vector3(-0.5, bottom + 0.6, 0.033), Vector3(0.0, bottom + 0.52, 0.033), Vector3(0.5, bottom + 0.6, 0.033)]
	var tilt := [0.05, -0.03, 0.04]
	for i in SHEETS:
		var sheet := Node3D.new()
		sheet.name = "Sheet%d" % i
		sheet.position = spots[i]
		sheet.rotation.z = tilt[i]
		root.add_child(sheet)
		_box(sheet, Vector3(0.38, 0.54, 0.01), Vector3.ZERO, paper)
		for k in 4: # stripes for the writing
			_box(sheet, Vector3(0.28, 0.02, 0.004), Vector3(0.0, 0.17 - 0.09 * k, 0.007), ink)
		_sheets.append(sheet)
	# solid posts (the sheets are not collidable)
	var body := StaticBody3D.new()
	body.name = "BoardBody"
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w + 0.3, 2.3, 0.25)
	cs.shape = bs
	cs.position = Vector3(0.0, 1.15, 0.0)
	body.add_child(cs)
	root.add_child(body)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = at
	mi.material_override = mat
	parent.add_child(mi)
	return mi


# A signboard over the door, mounted like the shop signs (WorldSigns._board):
# hung in front of whatever stands out furthest at the facade.
func _build_sign(e: Dictionary) -> void:
	var id := str(e.id)
	var out := _out_of(e)
	if e.has("sign_yaw"): # the sign may face another way than the person
		out = Vector3(sin(float(e.sign_yaw)), 0.0, cos(float(e.sign_yaw)))
	var p := pos_of(id)
	var door = e.get("door")
	if door is Array and door.size() >= 2:
		p = Vector3(float(door[0]), _ground(float(door[0]), float(door[1])), float(door[1]))
	var y: float = p.y + float(e.get("sign_y", SIGN_Y))
	var at := Vector3(p.x - out.x * 0.7, y, p.z - out.z * 0.7)
	var label := Label3D.new()
	label.text = str(e.sign)
	label.modulate = _colour(SIGN_COLOURS.get(id, "#a98a52"))
	label.font_size = int(e.get("sign_font", 64)) # a narrower board where the facade is crowded (givers.json)
	label.outline_size = 12
	label.name = "Sign " + id
	add_child(label)
	label.global_position = at
	var font: Font = label.font if label.font != null else ThemeDB.fallback_font
	var half := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, -1, label.font_size) * WorldSigns.PIXEL * 0.5 + WorldSigns.MARGIN
	var side := Vector3(out.z, 0.0, -out.x)
	var space: PhysicsDirectSpaceState3D = get_viewport().world_3d.direct_space_state
	var reach := 1.6 # m: the rays start this far in front of the door and look back at the facade
	var near := INF
	for i in 9:
		for j in 9:
			var off := side * half.x * (float(i) - 4.0) * 0.25 + Vector3(0.0, half.y * (float(j) - 4.0) * 0.3, 0.0)
			var a := at + off + out * reach
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, at + off - out * 3.0, 1))
			if not hit.is_empty():
				near = minf(near, (a - (hit.position as Vector3)).length())
	var mount := at
	if near < INF:
		mount = at + out * (reach - near + 0.07)
	sign_ats[id] = mount
	WorldSigns._board(game, label, mount, out, false)


func _build_npc(e: Dictionary) -> void:
	var id := str(e.id)
	if game.get("realism") == null or game.realism.characters == null:
		return
	var cfg: Dictionary = e.npc
	var path := "res://assets/models/%s.glb" % str(cfg.get("model", "00003_Person_003"))
	if not ResourceLoader.exists(path):
		return
	var wrapper := (load(path) as PackedScene).instantiate() as Node3D
	if wrapper == null:
		return
	wrapper.name = "Giver_" + id
	game.scene_root.add_child(wrapper)
	wrapper.global_position = pos_of(id)
	wrapper.rotation.y = float(e.get("yaw", 0.0))
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		return
	var body := legs[0].get_parent() as Node3D
	var outfit := _outfit(cfg.get("outfit", {}))
	var rig: Dictionary = game.realism.characters.build(body, false, 300 + id.hash() % 100, outfit)
	body.set_meta("retargeted", true)
	if rig.is_empty():
		return
	_hide_hat(rig)
	if bool(cfg.get("cap", false)):
		var Police = preload("res://game/life/village/Police.gd")
		var helper = Police.new()
		helper._add_cap(rig)
		helper.free()
	var clip := str(cfg.get("anim", "Idle"))
	var ap: AnimationPlayer = rig.get("anim")
	if ap == null or not ap.has_animation(clip):
		clip = "Idle"
	game.realism.characters.play(rig, clip, 1.0)
	_npcs[id] = {"node": wrapper, "rig": rig, "yaw": float(e.get("yaw", 0.0))}


# Staff do not wear the villagers' nón lá.
func _hide_hat(rig: Dictionary) -> void:
	var model: Node3D = rig.get("model")
	if model == null:
		return
	for sk in model.find_children("", "Skeleton3D", true, false):
		for holder in sk.find_children("", "BoneAttachment3D", false, false):
			if (holder as BoneAttachment3D).bone_name == "Head":
				for m in holder.find_children("", "MeshInstance3D", true, false):
					m.visible = false


# Staff stand at their door; at night they are indoors, and they turn to the
# player who comes near.
func _face_players(delta: float) -> void:
	var pp = _player_pos()
	var night := _is_night()
	for id in _npcs:
		var n: Dictionary = _npcs[id]
		var node: Node3D = n.node
		if not is_instance_valid(node):
			continue
		node.visible = not night
		var want: float = n.yaw
		if pp != null and not night:
			var d: Vector3 = pp - node.global_position
			if Vector2(d.x, d.z).length() < 5.0:
				want = atan2(d.x, d.z)
		node.rotation.y = lerp_angle(node.rotation.y, want, clampf(delta * 5.0, 0.0, 1.0))

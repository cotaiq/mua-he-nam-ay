extends Control
# game/quest/QuestHud.gd (plan 3, Q4): the one-line quest tracker under the
# time panel (top-left) and the compass pill under it. The line shows the
# pinned quest (profile/flags/pinned_quest, set by the quest_pin action) or,
# with no pin, the first active one: "<title> — <current step>". The compass
# is game/mountain/TreasureCompass.gd with its title left out:
#   marker "exact"  -> points straight at the place, real distance;
#   marker "coarse" -> the bearing leans up to 25 deg one way or the other
#                      (fixed by the quest id, so it does not wander) and the
#                      pill only says "Gần rồi" / "Còn xa".
# `updated` fires when a quest is taken / moves a step / is done (the HUD lights
# the red dot on the Sổ tay button); the first look and the first second of the
# game (the save loads) are the baseline, not news. Nothing here writes state.
# A destination chosen on the map (MapPanel -> set_waypoint) takes the compass
# over from the quest, named and with a coral needle, until the child gets
# within WAYPOINT_ARRIVE of it (a toast says so) or it is cleared on the map.

signal updated

const QuestRules = preload("res://game/core/QuestRules.gd")
const HudIcons = preload("res://game/HudIcons.gd")
const UiKit = preload("res://game/life/UiKit.gd")
const JournalPanel = preload("res://game/quest/JournalPanel.gd")
const TreasureCompass = preload("res://game/mountain/TreasureCompass.gd")

const INK := Color(0.96, 0.97, 0.95)
const ACCENT := Color(0.93, 0.8, 0.55)
const PANEL_BG := Color(0.025, 0.03, 0.03, 0.58)
const COARSE_DEG := 25.0
const COARSE_NEAR := 120.0 # m: a coarse marker says "near" inside this
const EXACT_NEAR := 15.0 # m: the exact compass shows its ring inside this
const LINE_MAX_W := 356.0
const HudArt = preload("res://game/ui/HudArt.gd")
# the quest card, measured on the reference picture (reference px)
const CARD_TOP := 153.5
const CARD_H := 78.0
const CARD_LEFT := 1325.0 # where its fade starts
const CARD_RIGHT := 1672.0
const CARD_FADE := 55.0
const CARD_COLOUR := Color(0.04, 0.16, 0.2, 0.63)
const TITLE_GOLD := Color("f3d47a") # the same gold as the level badge in the picture
const TITLE_X := 1405.0 # the title's ink starts here
const TITLE_Y := 160.0
const TITLE_H := 27.0
const BODY_X := 1399.0
const BODY_Y := 196.0
const BODY_H := 25.0
const RING_X := 1633.5
const RING_R := 11.5
const WAYPOINT_ARRIVE := 10.0 # m: the map destination is reached and cleared
const WAYPOINT_ACCENT := Color(1.0, 0.5, 0.42)
const POLL := 1.0 # s between looks when nothing was announced (a daily quest expires)

var game
var hud
var settle := 1.0 # s after start during which changes are the loaded save, not news
var compass: Control = null # TreasureCompass

var _panel: Control
var _text: Label
var _objective: Label
var _secondary: Control
var _secondary_text: Label
var _secondary_objective: Label
var _current: Dictionary = {}
var _compass: Dictionary = {"shown": false, "mode": "", "angle": 0.0, "dist": 0.0, "near": false}
var waypoint: Dictionary = {} # {pos: Vector3, name} chosen on the map, {} for none
var _snap := {} # quest id -> "s|step|n" at the last look
var _legacy := Vector2i(-1, -1) # (lines, done) of the summits at the last look
var _have_snap := false
var _dirty := true
var _night_only := false # the shown quest is a night_only story step
var _poll := 0.0
var _connected := false
var _last_line := "\u0001"


func setup(g, h = null) -> Control:
	game = g
	hud = h
	name = "QuestHud"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	# the card's right end is the screen's right edge, its top where the picture has it
	position = Vector2(-LINE_MAX_W - 10.0, HudArt.ref(CARD_TOP))
	size = Vector2(LINE_MAX_W + 10.0, 300.0)
	var made := _card("Line", "NHIỆM VỤ", "Mở sổ tay để chọn mục tiêu", TITLE_GOLD)
	_panel = made[0]
	_text = made[1]
	_objective = made[2]
	_panel.visible = false
	var made2 := _card("Second", "KHÁM PHÁ", "Dạo quanh làng và gặp mọi người", Color(0.93, 0.95, 0.96))
	_secondary = made2[0]
	_secondary_text = made2[1]
	_secondary_objective = made2[2]
	_secondary.visible = false
	compass = TreasureCompass.new()
	compass.title = ""
	compass.corner = Vector2(0.0, 178.0)
	add_child(compass)
	return self


# One quest card as in the reference picture (reference px, the card's right
# end at x 1672): a dark translucent band 78 px tall fading in over its left
# 55 px, the yellow "!" mark, the title in gold, an empty ring on the right,
# the step in white under it. Returns [card, title, objective].
func _card(card_name: String, title: String, step: String, title_colour: Color) -> Array:
	var card := Control.new()
	card.name = card_name
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.draw.connect(func():
		preload("res://GameHUD.gd")._draw_fade_rect(card, CARD_COLOUR, HudArt.ref(CARD_FADE)))
	add_child(card)
	var mark := TextureRect.new()
	mark.name = "Mark"
	mark.texture = HudArt.tex("warn")
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.stretch_mode = TextureRect.STRETCH_SCALE
	mark.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(mark)
	var t := _card_label(title, 17, title_colour, 500)
	card.add_child(t)
	var ring := Control.new()
	ring.name = "Ring"
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.size = Vector2.ONE * HudArt.ref(RING_R * 2.0 + 4.0)
	ring.draw.connect(func():
		var c := ring.size * 0.5
		ring.draw_circle(c, HudArt.ref(RING_R), Color(0, 0.05, 0.08, 0.15), true, -1.0, true)
		ring.draw_arc(c, HudArt.ref(RING_R), 0.0, TAU, 40, Color(1, 1, 1, 0.85), 1.3, true))
	card.add_child(ring)
	var o := _card_label(step, 13, Color.WHITE, 400)
	o.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(o)
	return [card, t, o]


func _card_label(value: String, font_size: int, color: Color, weight: int) -> Label:
	var keep = hud.hud_text if hud != null else false
	if hud != null:
		hud.hud_text = true
	var label := UiKit.label(hud, value, font_size, color, weight)
	if hud != null:
		hud.hud_text = keep
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	return label


# Lays a card out from the picture's measures (card-local: x 0 = where its
# fade starts), growing it to the left when its words need more room and
# wrapping the step past LINE_MAX_W.
func _fit_card(panel: Control, title: Label, objective: Label) -> void:
	var k := HudArt.K
	var font := objective.get_theme_font("font")
	var title_w := font.get_string_size(title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title.get_theme_font_size("font_size")).x if font != null else 0.0
	var body_w := font.get_string_size(objective.text, HORIZONTAL_ALIGNMENT_LEFT, -1, objective.get_theme_font_size("font_size")).x if font != null else 0.0
	var base := (CARD_RIGHT - CARD_LEFT) * k
	var room_title := (RING_X - RING_R - 10.0 - TITLE_X) * k
	var room_body := (CARD_RIGHT - 12.0 - BODY_X) * k
	var extra := clampf(maxf(title_w - room_title, body_w - room_body), 0.0, size.x - base)
	var w := base + extra
	var mark: Control = panel.get_node("Mark")
	var mr := HudArt.rect("warn")
	mark.position = Vector2(mr.position.x - CARD_LEFT * k, mr.position.y - CARD_TOP * k)
	mark.size = mr.size
	title.position = Vector2((TITLE_X - CARD_LEFT) * k - 1.0, (TITLE_Y - CARD_TOP) * k)
	title.size = Vector2(maxf(title_w, room_title + extra), TITLE_H * k)
	var ring: Control = panel.get_node("Ring")
	ring.position = Vector2(w - (CARD_RIGHT - RING_X) * k, (TITLE_Y - CARD_TOP + TITLE_H * 0.5) * k) - ring.size * 0.5
	var body_room := minf(body_w + 2.0, room_body + extra)
	objective.position = Vector2((BODY_X - CARD_LEFT) * k - 1.0, (BODY_Y - CARD_TOP) * k)
	objective.custom_minimum_size = Vector2(body_room, BODY_H * k)
	objective.size = Vector2(body_room, 0.0)
	objective.reset_size()
	panel.position.x = size.x - w
	panel.size = Vector2(w, maxf(CARD_H * k, objective.position.y + objective.size.y + 8.0 * k))
	panel.queue_redraw()


func _layout_cards() -> void:
	_fit_card(_panel, _text, _objective)
	_fit_card(_secondary, _secondary_text, _secondary_objective)
	_secondary.position.y = _panel.size.y + 4.0
	if compass != null:
		compass.corner.x = size.x - compass.size.x
		compass.corner.y = (_secondary.position.y + _secondary.size.y + 8.0) if _secondary.visible else (_panel.size.y + 8.0)


# ------------------------------------------------------------ what to show

func service_node():
	return game.get("service") if game != null else null


func pinned_id() -> String:
	var svc = service_node()
	if svc == null:
		return ""
	return str(svc.state.get_at("profile/flags/pinned_quest", ""))


# The step entry shown: the pinned quest's, else the first active quest's.
# (QuestTracker.active_steps() entry, or {} when nothing is active.)
func current() -> Dictionary:
	return _current


func _pick() -> Dictionary:
	var qt = game.get("quest_tracker") if game != null else null
	if qt == null:
		return {}
	var steps: Array = qt.active_steps()
	if steps.is_empty():
		return {}
	var pin := pinned_id()
	if pin != "":
		for s in steps:
			if str(s.id) == pin:
				return s
	return steps[0]


func line_text() -> String:
	if _current.is_empty():
		return ""
	var t := str(_current.title)
	var step_text := str(_current.text)
	if step_text != "":
		var prog := _progress(_current)
		t += " — " + step_text + ((" (" + prog + ")") if prog != "" else "")
	return t


func _progress(entry: Dictionary) -> String:
	var svc = service_node()
	var st: Dictionary = entry.get("_step", {})
	var q = svc.state.get_at("quests/" + str(entry.id), {}) if svc != null else {}
	var inv = game.get("inventory")
	var have: Callable = inv.count if inv != null else func(_i: String) -> int: return 0
	return JournalPanel.progress_text(st, q if q is Dictionary else {}, have)


func line_visible() -> bool:
	return _panel != null and _panel.visible


func compass_state() -> Dictionary:
	return _compass


# ------------------------------------------------------------ map destination

func set_waypoint(pos: Vector3, label: String) -> void:
	waypoint = {"pos": Vector3(pos.x, 0.0, pos.z), "name": label, "marker": "exact", "id": "waypoint"}
	_update_compass()


func clear_waypoint() -> void:
	waypoint = {}
	_update_compass()


func has_waypoint() -> bool:
	return not waypoint.is_empty()


# ------------------------------------------------------------ looking

# Re-reads the quest state; `quiet` re-baselines without announcing anything.
func refresh(quiet := false) -> void:
	_dirty = false
	_current = _pick()
	_read_night_only()
	var line := line_text()
	if line != _last_line:
		_last_line = line
		_text.text = str(_current.get("title", "NHIỆM VỤ"))
		_objective.text = str(_current.get("text", "Mở sổ tay để chọn mục tiêu"))
		if not _current.is_empty():
			var progress := _progress(_current)
			if progress != "":
				_objective.text += " (" + progress + ")"
		_panel.visible = line != ""
		# Fixed card width keeps wrapped objectives inside the right margin.
		_layout_cards()
	_secondary_text.text = "KHÁM PHÁ"
	_secondary_objective.text = "Dạo quanh làng và gặp mọi người"
	_secondary.visible = false
	var tracker = game.get("quest_tracker") if game != null else null
	if tracker != null:
		for entry in tracker.active_steps():
			if str(entry.id) != str(_current.get("id", "")):
				_secondary_text.text = str(entry.title)
				_secondary_objective.text = str(entry.text)
				_secondary.visible = true
				break
	_update_compass()
	var news := _look_for_news()
	if news and not quiet:
		updated.emit()


# Compares with the last look; true when a quest is new / moved on / done, or
# the summits list grew.
func _look_for_news() -> bool:
	var svc = service_node()
	var now := {}
	if svc != null:
		var states = svc.state.get_at("quests", {})
		if states is Dictionary:
			for id in states:
				var q = states[id]
				if q is Dictionary and str(q.get("s", "")) in ["active", "done"]: # a posted sheet is not news
					now[str(id)] = "%s|%d|%d" % [str(q.get("s", "")), int(q.get("step", 0)), int(q.get("n", 0))]
	var lc := _legacy_counts()
	var news := false
	if _have_snap:
		for id in now:
			if _snap.get(id, "") != now[id]:
				news = true
		if lc.x > _legacy.x or lc.y > _legacy.y:
			news = true
	_snap = now
	_legacy = lc
	_have_snap = true
	return news


func _legacy_counts() -> Vector2i:
	var lines := 0
	var done := 0
	for src in ["summits"]:
		var o = game.get(src) if game != null else null
		if o != null and o.has_method("quest_lines"):
			for line in o.quest_lines():
				lines += 1
				done += 1 if str(line).strip_edges().begins_with("✓") else 0
	return Vector2i(lines, done)


func _connect_service() -> void:
	var svc = service_node()
	if svc != null and not _connected:
		_connected = true
		svc.events_emitted.connect(func(_ev: Array) -> void: _dirty = true)


# The timers: settle, announced changes, the slow poll, the compass.
func tick(delta: float) -> void:
	_connect_service()
	if settle > 0.0:
		settle -= delta
		refresh(true)
	else:
		_poll += delta
		if _dirty or _poll >= POLL:
			_poll = 0.0
			refresh()
	_update_compass()


func _process(delta: float) -> void:
	tick(delta)
	_layout_cards()


# ------------------------------------------------------------ the compass

# Radians to turn from `forward` (the camera's horizontal heading) to face `to`
# from `from`: 0 = ahead, + = to the right.
static func bearing(forward: Vector3, from: Vector3, to: Vector3) -> float:
	var f := Vector3(forward.x, 0.0, forward.z)
	var d := Vector3(to.x - from.x, 0.0, to.z - from.z)
	if f.length() < 0.01 or d.length() < 0.01:
		return 0.0
	f = f.normalized()
	d = d.normalized()
	return -atan2(f.cross(d).y, f.dot(d))


# The lean of a coarse marker, fixed by the quest: -25 .. +25 deg in radians.
static func coarse_offset(id: String) -> float:
	var h := absi(("quest_coarse_" + id).hash()) % 2001
	return (float(h) / 1000.0 - 1.0) * deg_to_rad(COARSE_DEG)


# What the compass shows for an active-step entry ({pos, marker, id}) seen from
# `from` with the camera heading `forward`.
static func compass_for(entry: Dictionary, from: Vector3, forward: Vector3) -> Dictionary:
	var out := {"shown": false, "mode": "", "angle": 0.0, "dist": 0.0, "near": false}
	var pos = entry.get("pos", Vector3.INF)
	if not (pos is Vector3) or not is_finite(pos.x) or not is_finite(pos.z):
		return out
	var dist := Vector2(pos.x - from.x, pos.z - from.z).length()
	var mode := "coarse" if str(entry.get("marker", "exact")) == "coarse" else "exact"
	var ang := bearing(forward, from, pos)
	var near := dist < EXACT_NEAR
	if mode == "coarse":
		ang += coarse_offset(str(entry.get("id", "")))
		near = dist < COARSE_NEAR
	out.shown = true
	out.mode = mode
	out.angle = ang
	out.dist = dist
	out.near = near
	return out


# A night_only quest (a story step, plan 6) shows its compass marker only 19:00-05:00.
# `def` is the quest def, `minute` the minute of the day.
static func marker_allowed(def: Dictionary, minute: float) -> bool:
	if not bool(def.get("night_only", false)):
		return true
	return minute >= 19.0 * 60.0 or minute < 5.0 * 60.0


func _marker_ok() -> bool:
	if not _night_only:
		return true
	var clock = game.get("clock") if game != null else null
	if clock == null:
		return true
	return marker_allowed({"night_only": true}, float(clock.minute()))


# Read once per look (refresh), not per frame.
func _read_night_only() -> void:
	_night_only = false
	if _current.is_empty():
		return
	var qt = game.get("quest_tracker") if game != null else null
	if qt == null:
		return
	var def = qt.defs().get(str(_current.get("id", "")), {})
	_night_only = def is Dictionary and bool(def.get("night_only", false))


func _update_compass() -> void:
	var pl = game.get("player") if game != null else null
	var cam = game.get("camera") if game != null else null
	var overview: bool = game != null and bool(game.get("overview"))
	var to_wp := not waypoint.is_empty()
	var target: Dictionary = waypoint if to_wp else _current
	if target.is_empty() or pl == null or cam == null or overview or not (pl is Node3D) or not (cam is Node3D) or (not to_wp and not _marker_ok()):
		_compass = compass_for({}, Vector3.ZERO, Vector3.FORWARD)
	else:
		var p: Vector3 = pl.global_position if pl.is_inside_tree() else pl.position
		var fwd: Vector3 = -(cam.global_transform.basis.z if cam.is_inside_tree() else cam.transform.basis.z)
		_compass = compass_for(target, p, fwd)
		if to_wp and float(_compass.dist) < WAYPOINT_ARRIVE:
			var where := str(waypoint.name)
			waypoint = {}
			if game.has_method("_toast"):
				game._toast("Đã tới " + where)
			_update_compass()
			return
	_compass["waypoint"] = to_wp and bool(_compass.shown)
	if compass != null:
		compass.visible = bool(_compass.shown)
		if compass.visible:
			compass.title = str(waypoint.name) if to_wp else ""
			compass.accent = WAYPOINT_ACCENT if to_wp else TreasureCompass.ACCENT
			compass.coarse = _compass.mode == "coarse"
			compass.set_bearing(float(_compass.angle), float(_compass.dist), bool(_compass.near))

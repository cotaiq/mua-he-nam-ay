extends Control
# game/quest/JournalPanel.gd (plan 3, Q4): the Sổ tay, opened with J (or the
# Nhật ký round button) and closed with J or Esc. Pauses the game while open,
# like ShopPanel. Three tabs:
#   Đang làm    each active quest: title, who gave it, its steps (✓ for the
#               ones done, the current one in bold, a Ghim / Bỏ ghim button),
#               (the notice board's jobs are quests too), then a read-only
#               "Đỉnh núi" section (Summits.quest_lines, until it becomes a quest);
#   Đã xong     finished quests;
#   Bộ sưu tập  the materials in profile/materials, room for plan 11's pages.
# It only reads the state; pinning goes through the quest_pin action.

signal closed

const QuestRules = preload("res://game/core/QuestRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const MenuTheme = preload("res://game/menu/RpgMenuTheme.gd")
const MenuFrame = preload("res://game/menu/RpgMenuFrame.gd")
const UiKit = preload("res://game/life/UiKit.gd")

const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.62)
const FAINT := Color(0.96, 0.97, 0.95, 0.42)
const ACCENT := Color(0.93, 0.8, 0.55)
const TABS := ["Đang làm", "Đã xong", "Bộ sưu tập"]
const CARD_BG := Color(1, 1, 1, 0.045)

var game: Node
var hud
var tab := 0

var _open := false
var _body: VBoxContainer
var _tab_buttons: Array[Button] = []


# ------------------------------------------------------------ pure data

# Splits the quest states into {"active": [...], "done": [...]}. An entry:
# {id, title, giver, pinned, rewards, steps: [{text, mark: "done"|"now"|"todo",
# progress}]}. A daily quest from an earlier day that was not finished has
# expired and is left out. have.call(item) -> how many the bag holds.
static func entries(defs: Dictionary, states: Dictionary, day: int, pinned: String, have: Callable) -> Dictionary:
	var out := {"active": [], "done": []}
	for id in defs:
		var q = states.get(id, {})
		if not (q is Dictionary):
			continue
		var s := str(q.get("s", ""))
		if s != "active" and s != "done":
			continue
		var def: Dictionary = defs[id]
		if s == "active" and str(def.get("repeat", "once")) == "daily" and int(q.get("day", -1)) != day:
			continue
		var cur := int(q.get("step", 0))
		var steps: Array = []
		var list := QuestRules.steps_of(def)
		for i in list.size():
			var st = list[i]
			if not (st is Dictionary):
				continue
			var mark := "done" if s == "done" or i < cur else ("now" if i == cur else "todo")
			steps.append({"text": str(st.get("text", "")), "mark": mark,
				"progress": progress_text(st, q, have) if mark == "now" else ""})
		out[s if s == "done" else "active"].append({"id": str(id), "title": str(def.get("title", id)),
			"giver": str(def.get("giver", "")), "pinned": str(id) == pinned,
			"rewards": rewards_text(def), "steps": steps})
	return out


# "1/2" for a counting step (kills, items), "" for the others.
static func progress_text(step: Dictionary, q: Dictionary, have: Callable) -> String:
	var n := maxi(1, int(step.get("n", 1)))
	match str(step.get("type", "")):
		"subdue":
			return "%d/%d" % [mini(n, int(q.get("n", 0))), n]
		"collect", "deliver":
			return "%d/%d" % [mini(n, int(have.call(str(step.get("item", ""))))), n]
	return ""


# "20 xu · 30 KN" from the quest's rewards.
static func rewards_text(def: Dictionary) -> String:
	var parts: Array[String] = []
	var list = def.get("rewards", [])
	if list is Array:
		for r in list:
			if not (r is Dictionary) or int(r.get("n", 0)) <= 0:
				continue
			match str(r.get("kind", "")):
				"xu":
					parts.append("%d xu" % int(r.n))
				"xp":
					parts.append("%d KN" % int(r.n))
				_:
					parts.append("%d %s" % [int(r.n), _material_name(str(r.get("id", "")))])
	return " · ".join(parts)


static func _material_name(id: String) -> String:
	var items = DataStore.table("materials").get("items", {})
	if items is Dictionary and items.has(id):
		return str(items[id].get("name", id))
	return id


# giver id -> the name to show ("Trưởng thôn"), from givers.json.
static func giver_name(id: String) -> String:
	var list = DataStore.table("givers").get("givers", [])
	if list is Array:
		for e in list:
			if e is Dictionary and str(e.get("id", "")) == id:
				return str(e.get("name", id))
	return id


# ------------------------------------------------------------ open / close

func open(g: Node, h = null) -> void:
	game = g
	hud = h if h != null else (game.get_node_or_null("HUD") if game != null and game.has_method("get_node_or_null") else null)
	name = "Journal"
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	_open = true
	show_tab(0)
	Engine.time_scale = 1.0 # don't let a mid hit-stop pause leave the game at 8% speed
	if game != null and "dragging" in game:
		game.dragging = false
	if is_inside_tree():
		get_tree().paused = true


func is_open() -> bool:
	return _open


func close() -> void:
	if not _open:
		return
	_open = false
	if is_inside_tree():
		get_tree().paused = false
	closed.emit()
	if is_inside_tree():
		queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	var key: bool = event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo 			and (event as InputEventKey).physical_keycode == KEY_J
	if event.is_action_pressed("ui_cancel") or key:
		close()
		if is_inside_tree():
			get_viewport().set_input_as_handled()


# ------------------------------------------------------------ UI

func _label(text: String, size: int, colour: Color = INK, weight: int = 400) -> Label:
	var l := UiKit.label(hud, text, size, colour, weight)
	l.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _build() -> void:
	theme = MenuTheme.make()
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.015, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := MenuFrame.new()
	panel.custom_minimum_size = Vector2(960, 624)

	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)
	var title := MenuTheme.heading("Sổ tay", 29)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_label("J · Esc để đóng", 12, FAINT))
	var close_button := Button.new()
	close_button.text = "Đóng"
	close_button.focus_mode = Control.FOCUS_NONE
	MenuTheme.skin(close_button)
	close_button.pressed.connect(close)
	head.add_child(close_button)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	col.add_child(tabs)
	for i in TABS.size():
		var b := Button.new()
		b.text = TABS[i]
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(170, 42)
		MenuTheme.skin(b)
		b.pressed.connect(show_tab.bind(i))
		tabs.add_child(b)
		_tab_buttons.append(b)

	var body_frame := PanelContainer.new()
	body_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_frame.add_theme_stylebox_override("panel", MenuTheme.steel(16))
	col.add_child(body_frame)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 360)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_frame.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	scroll.add_child(_body)
	var footer := Label.new()
	footer.text = "Ghim một nhiệm vụ để theo dõi trong làng."
	footer.custom_minimum_size.y = 42
	footer.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	footer.add_theme_color_override("font_color", MenuTheme.MUTED)
	footer.add_theme_font_size_override("font_size", 14)
	col.add_child(footer)


func show_tab(i: int) -> void:
	tab = clampi(i, 0, TABS.size() - 1)
	for k in _tab_buttons.size():
		_tab_buttons[k].set_pressed_no_signal(k == tab)
	refresh()


func refresh() -> void:
	if _body == null:
		return
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	var svc = game.get("service") if game != null else null
	var e := {"active": [], "done": []}
	if svc != null:
		var qt = game.get("quest_tracker")
		var defs: Dictionary = qt.defs() if qt != null else QuestRules.defs(bool(svc.get_meta("include_test", false)))
		var states = svc.state.get_at("quests", {})
		var inv = game.get("inventory")
		var have: Callable = inv.count if inv != null else func(_i: String) -> int: return 0
		e = entries(defs, states if states is Dictionary else {}, int(svc.day()), pinned_id(), have)
	match tab:
		0:
			_build_active(e.active)
		1:
			_build_done(e.done)
		2:
			_build_collection()


func pinned_id() -> String:
	var svc = game.get("service") if game != null else null
	return str(svc.state.get_at("profile/flags/pinned_quest", "")) if svc != null else ""


# Pin the quest to the HUD line, or unpin it when it already is.
func pin(id: String) -> void:
	var svc = game.get("service") if game != null else null
	if svc == null:
		return
	await svc.request("quest_pin", {"id": "" if pinned_id() == id else id})
	if is_instance_valid(self):
		refresh()


func _build_active(list: Array) -> void:
	if list.is_empty():
		_body.add_child(_label("Chưa có nhiệm vụ nào. Ra bảng tin, hỏi Trưởng thôn hay ghé các trạm trong làng xem nhé.", 14, MUTED))
	for q in list:
		_body.add_child(_card(q, true))
	_section("Đỉnh núi", "summits")


func _build_done(list: Array) -> void:
	if list.is_empty():
		_body.add_child(_label("Chưa xong nhiệm vụ nào.", 14, MUTED))
	for q in list:
		_body.add_child(_card(q, false))


func _card(q: Dictionary, with_pin: bool) -> Control:
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := MenuTheme.metal(16)
	card.add_theme_stylebox_override("panel", style)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	card.add_child(v)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	v.add_child(top)
	var t := _label(str(q.title), 17, ACCENT if q.pinned else INK, 600)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	if with_pin:
		var b := Button.new()
		b.text = "Bỏ ghim" if q.pinned else "Ghim"
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(76, 28)
		MenuTheme.skin(b)
		b.pressed.connect(func() -> void: await pin(str(q.id)))
		top.add_child(b)
	var who := giver_name(str(q.giver))
	v.add_child(_label(("Giao bởi: " + who) if who != "" else "", 12, MUTED))
	for st in q.steps:
		var text := str(st.text)
		var l: Label
		match str(st.mark):
			"done":
				l = _label("✓  " + text, 14, MUTED)
			"now":
				var prog := (" (%s)" % st.progress) if str(st.progress) != "" else ""
				l = _label("▶  " + text + prog, 14, INK, 700)
				l.set_meta("current", true)
			_:
				l = _label("·  " + text, 14, FAINT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)
	if str(q.rewards) != "":
		v.add_child(_label("Thưởng: " + str(q.rewards), 12, ACCENT if not with_pin else MUTED))
	return card


# A read-only list from a system that has not become quests yet (Summits.quest_lines()).
func _section(heading: String, source: String) -> void:
	var o = game.get(source) if game != null else null
	if o == null or not o.has_method("quest_lines"):
		return
	var lines: Array = o.quest_lines()
	if lines.is_empty():
		return
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	_body.add_child(box)
	# a single row named like its heading ("Đỉnh núi   0/5") needs no heading over it
	var first := str(lines[0]).strip_edges()
	if first.begins_with("✓") or first.begins_with("·"):
		first = first.substr(1).strip_edges()
	var cut0 := first.rfind("   ")
	if cut0 > 0:
		first = first.substr(0, cut0).strip_edges()
	if not (lines.size() == 1 and first == heading):
		box.add_child(hud._caps(heading, 12, ACCENT) if hud != null else _label(heading, 12, ACCENT, 600))
	for raw in lines:
		var line := str(raw).strip_edges()
		var done := line.begins_with("✓")
		if done or line.begins_with("·"):
			line = line.substr(1).strip_edges()
		var count := ""
		var cut := line.rfind("   ")
		if cut > 0:
			count = line.substr(cut).strip_edges()
			line = line.substr(0, cut).strip_edges()
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		box.add_child(row)
		var name_label := _label(("✓  " if done else "·  ") + line, 14, MUTED if done else INK)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(name_label)
		if count != "":
			row.add_child(_label(count, 13, ACCENT if done else MUTED, 500))


# ------------------------------------------------------------ collection

# [{id, name, desc, n}] for the materials the player owns, by id.
func collection_rows() -> Array:
	var svc = game.get("service") if game != null else null
	var out: Array = []
	if svc == null:
		return out
	var mats = svc.state.get_at("profile/materials", {})
	if not (mats is Dictionary):
		return out
	var items = DataStore.table("materials").get("items", {})
	var ids: Array = mats.keys()
	ids.sort()
	for id in ids:
		var n := int(mats[id])
		if n <= 0:
			continue
		var info: Dictionary = items[id] if items is Dictionary and items.has(id) and items[id] is Dictionary else {}
		out.append({"id": str(id), "name": str(info.get("name", id)), "desc": str(info.get("desc", "")), "n": n})
	return out


func _build_collection() -> void:
	var rows := collection_rows()
	_body.add_child(hud._caps("Vật liệu", 12, ACCENT) if hud != null else _label("Vật liệu", 12, ACCENT, 600))
	if rows.is_empty():
		_body.add_child(_label("Chưa có vật liệu nào. Nhặt ở hang, bờ suối và trên núi.", 14, MUTED))
	for r in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_body.add_child(row)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)
		col.add_child(_label(str(r.name), 15, INK, 600))
		if str(r.desc) != "":
			var d := _label(str(r.desc), 12, MUTED)
			d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			col.add_child(d)
		row.add_child(_label("×%d" % int(r.n), 15, ACCENT, 600))
	var album_button := Button.new()
	album_button.text = "Mở Album"
	album_button.focus_mode = Control.FOCUS_NONE
	MenuTheme.skin(album_button)
	album_button.pressed.connect(func() -> void:
		close() # đóng Sổ tay trước để không chồng 2 panel (_album_free() chặn khi journal còn mở)
		if hud != null and hud.has_method("open_album"):
			hud.open_album()
	)
	_body.add_child(album_button)

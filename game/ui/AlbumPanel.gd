extends Control
# game/ui/AlbumPanel.gd — W1.12: the Sổ lưu niệm (Album), one more paper page
# of the same notebook as the Sổ tay. A vertical rail of 6 tabs — the 5
# collection groups (ca, hoa, con_trung, vat_pham_hang, tem) plus Nhật ký —
# over a RpgMenuFrame, built by code in the house pattern (JournalPanel /
# MapPanel): pauses while open, Esc / J / the close button shut it, opening
# never blocks gameplay after closing. Design: docs/UI-ALBUM.md; content:
# docs/R1-ALBUM-DIARY-SPEC.md (5 tabs x 8 entries = 40, Nhật ký 1 line/day).
#
# Data: the album table comes through DataStore's one door — the same
# AlbumRules will serve it once SWE's rules land; when that script exists its
# table() is preferred. The file may be missing (it is being written in
# parallel): then the panel opens on its "cannot open the album" paper state
# instead of crashing, and never hardcodes the 40 entries. The seen state is
# read-only: profile/album/<tab>/<id> = {day, place} through the service,
# exactly the shape JournalPanel reads profile/materials in. Tests inject the
# table (and diary templates) through open()'s parameters.

signal closed
signal tab_changed(id: String)

const MenuTheme = preload("res://game/menu/RpgMenuTheme.gd")
const MenuFrame = preload("res://game/menu/RpgMenuFrame.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const SeasonRules = preload("res://game/core/SeasonRules.gd")
const Items = preload("res://game/life/shops/Items.gd")

# Palette (UI-ALBUM §2.1): two inks on paper, one rule colour, one wax red.
# GOLD/MUTED/CREAM belong to the dark bands only — on the paper #b79860 they
# are nearly invisible, hierarchy on paper is size + weight, not colour.
const INK := Color("2b2016")
const INK_SOFT := Color("422e1d")
const RULE := Color("8a7350")
const WAX := Color("7d2620")
const MAT := Color("e9ddc2")
const MAT_EMPTY := Color("a68f68")
const PAPER := Color("b79860")
const DIM := Color(0.04, 0.07, 0.06, 0.62)
const TIER_DOT := {"tot": Color("6fcf5a"), "hiem": Color("4aa3ff"), "quy": Color("b36bff"), "huyen_thoai": Color("ffc933")}
const WEATHER_WORD := {"nang": "nắng", "mua": "mưa", "nom": "gió nồm", "bao": "bão"}

const DIARY_ID := "nhat_ky"
const DIARY_TITLE := "Nhật ký"
const FRAME_SIZE := Vector2(1120, 648)
const RAIL_W := 200.0
const CARD_SIZE := Vector2(190, 182)
const STAMP_SIZE := Vector2(240, 150)
const CARD_ROTATION := [-1.2, 0.8, -0.6, 1.2] # fixed per index: no re-shuffle on tab change

var game: Node
var hud
var album := {}          # the album table actually used
var seen := {}           # profile/album state, read once on open
var diary: Array = []    # profile/diary lines, newest last
var diary_templates := {}
var season_cfg := {}
var core_day := 0
var tab := 0

var _open := false
var _was_paused := false
var _title_font: Font
var _season_chip: Label
var _rail: VBoxContainer
var _rail_total: Label
var _rail_buttons: Array[Button] = []
var _page_title: Label
var _page_count: Label
var _page_note: Label
var _progress: ProgressBar
var _badge: Label
var _body: VBoxContainer
var _caption: Label


# ------------------------------------------------------------ pure data

# The tab rail: the album's own tabs (order ascending) plus Nhật ký last.
# Every entry: {id, name, note, columns, order}.
static func tab_defs(album: Dictionary) -> Array:
	var out: Array = []
	var tabs = album.get("tabs", [])
	if tabs is Array:
		for t in tabs:
			if t is Dictionary and str(t.get("id", "")) != "":
				out.append({"id": str(t.get("id")), "name": str(t.get("name", t.get("id"))),
					"note": str(t.get("note", "")), "columns": maxi(1, int(t.get("columns", 4))),
					"order": int(t.get("order", 0))})
	out.sort_custom(func(a, b): return int(a["order"]) < int(b["order"]))
	out.append({"id": DIARY_ID, "name": DIARY_TITLE, "note": "", "columns": 4, "order": 999})
	return out


# One tab's entries, printed order (order ascending, ties by id) — never
# re-sorted by "seen": a new photo appears at its printed place (§5.1).
# Every entry: {id, tab, name, desc, tier, hint, art, order}.
static func entries_for(album: Dictionary, tab_id: String) -> Array:
	var out: Array = []
	var items = album.get("items", {})
	if items is Dictionary:
		for id in items:
			var e = items[id]
			if e is Dictionary and str(e.get("tab", "")) == tab_id:
				out.append({"id": str(id), "tab": tab_id, "name": str(e.get("name", "")),
					"desc": str(e.get("desc", "")), "tier": str(e.get("tier", "thuong")),
					"hint": str(e.get("hint", "")), "art": str(e.get("art", "")),
					"order": int(e.get("order", 0))})
	out.sort_custom(func(a, b):
		if int(a["order"]) != int(b["order"]):
			return int(a["order"]) < int(b["order"])
		return str(a["id"]) < str(b["id"]))
	return out


# "ngày 12" — the day inside the season, not the core day index (§14 Q2).
static func day_in_season(cfg: Dictionary, day: int) -> int:
	var length := maxi(1, int(cfg.get("length_days", 35)))
	var since := maxi(0, day - int(cfg.get("epoch_day", 0)))
	return since % length + 1


# {weather} is the one shared placeholder: the day's own weather word.
static func weather_word(cfg: Dictionary, day: int) -> String:
	var info := SeasonRules.info(cfg, day)
	return str(WEATHER_WORD.get(str(info.get("weather", "")), ""))


# Fill a diary template: typed placeholders from args, {weather} from the
# season, ids of items / materials through their names, other strings as-is.
static func fill_template(text: String, args: Dictionary, weather: String, namer: Callable) -> String:
	var out := text
	for k in args:
		var v = args[k]
		var s := ""
		if v is float and not (v is int):
			s = "%.1f" % float(v)
		elif v is int:
			s = str(v)
		else:
			s = str(namer.call(str(v)))
		out = out.replace("{%s}" % str(k), s)
	return out.replace("{weather}", weather)


# The id a diary line mentions -> the name the player knows it by.
static func name_of(id: String) -> String:
	if Items.has(id):
		return Items.name_of(id)
	var m := str(DataStore.table("materials").get("items", {}).get(id, {}).get("name", ""))
	if m != "":
		return m
	return id.replace("_", " ")


# The diary page rows, newest first: {kind: "line", day, text} for a written
# day, "dot" for 1–2 quiet days kept in the rhythm, "silent" for a gap of 3+
# days (at most two per page, §6.2).
static func diary_rows(diary: Array, templates: Dictionary, cfg: Dictionary, namer: Callable) -> Array:
	var rows: Array = []
	var days: Array = []
	for e in diary:
		if e is Dictionary and int(e.get("day", 0)) > 0:
			days.append(e)
	days.sort_custom(func(a, b): return int(a["day"]) > int(b["day"]))
	var silent := 0
	var prev := -1
	for e in days:
		var day := int(e["day"])
		if prev > 0 and day < prev:
			var gap := prev - day - 1
			if gap >= 3:
				if silent < 2: # at most two silence marks a page (§6.2)
					rows.append({"kind": "silent", "n": gap})
					silent += 1
			else:
				for i in gap:
					rows.append({"kind": "dot", "day": prev - 1 - i})
		var tpl := str(templates.get(str(e.get("key", "")), {}).get("text", "")) if templates.get(str(e.get("key", ""))) is Dictionary else ""
		var text := "·"
		if tpl != "":
			text = fill_template(tpl, e.get("args", {}), weather_word(cfg, day), namer)
		rows.append({"kind": "line", "day": day, "text": text})
		prev = day
	return rows


# The album table: AlbumRules' door (W1.11) when the script is there, the
# same file through DataStore otherwise — and a missing file means {} and the
# "cannot open" paper state, never a crash. The 40 entries are never
# hardcoded here.
static func load_album() -> Dictionary:
	var path := "res://game/core/AlbumRules.gd"
	if ResourceLoader.exists(path):
		var rules: GDScript = load(path)
		if rules != null:
			for m in rules.get_script_method_list():
				if str(m.get("name")) == "table":
					var t = rules.table()
					if t is Dictionary and not (t as Dictionary).is_empty():
						return t
	return DataStore.table("album")


# ------------------------------------------------------------ open / close

func open(g: Node, h = null, inject := {}, templates := {}) -> void:
	game = g
	hud = h
	name = "Album"
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	album = inject if inject is Dictionary and not (inject as Dictionary).is_empty() else load_album()
	# R1 §4.2: opening the album is one of album_tem_sync's two moments — it
	# stamps tem_khai_so on the first open and re-derives the other milestone
	# stamps from state the player already has (idempotent, and the one request
	# the panel makes: the stamps cannot exist without it).
	var svc0 = game.get("service") if game != null else null
	if svc0 != null and svc0.has_method("request"):
		svc0.request("album_tem_sync", {})
	_load_state(templates)
	season_cfg = DataStore.table("seasons")
	_title_font = load("res://ui/fonts/Baloo2.ttf")
	_build()
	_open = true
	Engine.time_scale = 1.0 # don't let a mid hit-stop pause leave the game at 8% speed
	if game != null and "dragging" in game:
		game.dragging = false
	if is_inside_tree():
		_was_paused = get_tree().paused
		get_tree().paused = true
	show_tab(0)


func is_open() -> bool:
	return _open


func close() -> void:
	if not _open:
		return
	_open = false
	if is_inside_tree():
		get_tree().paused = _was_paused
	closed.emit()
	if is_inside_tree():
		queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if not _open:
		return
	var j: bool = event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and (event as InputEventKey).physical_keycode == KEY_J
	if event.is_action_pressed("ui_cancel") or j:
		close()
		if is_inside_tree():
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_left"):
		show_tab(tab - 1)
		if is_inside_tree():
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_right"):
		show_tab(tab + 1)
		if is_inside_tree():
			get_viewport().set_input_as_handled()


# Seen state and the diary, read once while open (the game is paused, the
# state cannot change under the panel). No request is ever sent from here.
func _load_state(templates := {}) -> void:
	var svc = game.get("service") if game != null else null
	if svc != null:
		var st = svc.state
		var s = st.get_at("profile/album", {}) if st != null and st.has_method("get_at") else {}
		seen = s if s is Dictionary else {}
		var d = st.get_at("profile/diary", []) if st != null and st.has_method("get_at") else []
		diary = d if d is Array else []
		core_day = int(svc.day()) if svc.has_method("day") else 0
	diary_templates = templates if templates is Dictionary and not (templates as Dictionary).is_empty() else DataStore.table("diary").get("events", {})


# ------------------------------------------------------------ UI

func _ink_label(text: String, size: int, colour: Color = INK, weight: int = 400) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	if weight != 400:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Segoe UI", "Noto Sans", "Arial"])
		f.font_weight = weight
		l.add_theme_font_override("font", f)
	return l


func _build() -> void:
	theme = MenuTheme.make()
	var dim := ColorRect.new()
	dim.color = DIM
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var frame := MenuFrame.new()
	frame.custom_minimum_size = FRAME_SIZE
	center.add_child(frame)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	frame.add_child(col)

	# header, on the frame's dark band: title, season chip, close
	var head := HBoxContainer.new()
	head.custom_minimum_size = Vector2(0, 48)
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	var title := _ink_label("SỔ LƯU NIỆM", 30, MenuTheme.CREAM, 700)
	title.add_theme_font_override("font", _title_font)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	_season_chip = _ink_label(_season_text(), 13, Color(MenuTheme.CREAM, 0.8))
	_season_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_season_chip)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var close_button := Button.new()
	close_button.text = "Đóng"
	close_button.focus_mode = Control.FOCUS_NONE
	MenuTheme.skin(close_button)
	close_button.pressed.connect(close)
	head.add_child(close_button)

	# body: the rail of 6 tabs + the page
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	col.add_child(body)
	_rail = VBoxContainer.new()
	_rail.custom_minimum_size = Vector2(RAIL_W, 0)
	_rail.add_theme_constant_override("separation", 8)
	body.add_child(_rail)

	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 8)
	body.add_child(page)

	var page_head := HBoxContainer.new()
	page_head.custom_minimum_size = Vector2(0, 44)
	page_head.add_theme_constant_override("separation", 12)
	page.add_child(page_head)
	_page_title = _ink_label("", 22, INK, 700)
	_page_title.add_theme_font_override("font", _title_font)
	_page_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	page_head.add_child(_page_title)
	_page_count = _ink_label("", 13, INK, 600)
	_page_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	page_head.add_child(_page_count)
	var mid_spacer := Control.new()
	mid_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_head.add_child(mid_spacer)
	_progress = ProgressBar.new()
	_progress.custom_minimum_size = Vector2(160, 6)
	_progress.show_percentage = false
	_progress.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_progress.add_theme_stylebox_override("background", _bar_style(Color(0, 0, 0, 0.12)))
	_progress.add_theme_stylebox_override("fill", _bar_style(INK_SOFT))
	page_head.add_child(_progress)
	_badge = _ink_label("ĐỦ BỘ", 12, INK, 700)
	_badge.rotation_degrees = -8
	_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_badge.visible = false
	page_head.add_child(_badge)

	_page_note = _ink_label("", 13, INK_SOFT)
	page.add_child(_page_note)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 20)
	scroll.add_child(_body)

	_caption = _ink_label("", 14, INK_SOFT)
	_caption.custom_minimum_size = Vector2(0, 28)
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	page.add_child(_caption)

	# footer, on the frame's dark band
	var footer := _ink_label("←/→ đổi tab · ↑/↓ chọn · Enter xem · Esc đóng", 13, Color(MenuTheme.CREAM, 0.75))
	footer.custom_minimum_size = Vector2(0, 40)
	footer.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	col.add_child(footer)

	_build_rail()


func _bar_style(colour: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = colour
	s.set_corner_radius_all(2)
	s.content_margin_top = 1
	s.content_margin_bottom = 1
	return s


func _season_text() -> String:
	var info := SeasonRules.info(season_cfg, core_day)
	return "%s · ngày %d/%d" % [str(info.get("name", "Mùa hè năm ấy")), int(info.get("day", 1)), int(info.get("length", 35))]


func _build_rail() -> void:
	for c in _rail.get_children():
		_rail.remove_child(c)
		c.queue_free()
	_rail_buttons.clear()
	var defs := tab_defs(album)
	var items = album.get("items", {})
	var has_data: bool = items is Dictionary and not (items as Dictionary).is_empty()
	for i in defs.size():
		var d: Dictionary = defs[i]
		var b := Button.new()
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_ALL
		b.custom_minimum_size = Vector2(RAIL_W, 52)
		b.disabled = not has_data
		MenuTheme.skin(b)
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 12
		row.offset_right = -10
		row.offset_top = 4
		row.offset_bottom = -4
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 8)
		b.add_child(row)
		var nm := _ink_label(str(d["name"]), 16, MenuTheme.CREAM)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(nm)
		var count := _ink_label(_rail_count(str(d["id"])), 13, MenuTheme.CREAM, 600)
		row.add_child(count)
		var wax := ColorRect.new()
		wax.color = WAX
		wax.anchor_top = 0.0
		wax.anchor_bottom = 1.0
		wax.offset_left = 0
		wax.offset_right = 3
		wax.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(wax)
		wax.hide()
		b.toggled.connect(func(on: bool):
			wax.visible = on
			count.add_theme_color_override("font_color", MenuTheme.GOLD if on else MenuTheme.CREAM))
		b.pressed.connect(show_tab.bind(i))
		_rail.add_child(b)
		_rail_buttons.append(b)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rail.add_child(spacer)
	_rail_total = _ink_label(_total_text(), 15, INK, 600)
	_rail.add_child(_rail_total)


func _rail_count(tab_id: String) -> String:
	if tab_id == DIARY_ID:
		return str(diary_rows(diary, {}, season_cfg, func(id: String) -> String: return name_of(id)).size())
	var total := entries_for(album, tab_id).size()
	var n := _seen_count(tab_id)
	return "%d/%d" % [n, total]


func _seen_count(tab_id: String) -> int:
	var n := 0
	var group = seen.get(tab_id, {})
	if group is Dictionary:
		for id in group:
			if group[id] is Dictionary:
				n += 1
	return n


func _total_text() -> String:
	var total := 0
	var n := 0
	for d in tab_defs(album):
		if str(d["id"]) != DIARY_ID:
			total += entries_for(album, str(d["id"])).size()
			n += _seen_count(str(d["id"]))
	var text := "%d/%d" % [n, total]
	if total > 0 and n == total:
		text += " · ĐỦ BỘ"
	return text


func show_tab(i: int) -> void:
	var defs := tab_defs(album)
	if defs.is_empty():
		return
	tab = clampi(i, 0, defs.size() - 1)
	var d: Dictionary = defs[tab]
	var tab_id := str(d["id"])
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	if album.get("items", {}) == null or not (album.get("items") is Dictionary) or (album.get("items") as Dictionary).is_empty():
		_error_state()
		return
	for k in _rail_buttons.size():
		_rail_buttons[k].set_pressed_no_signal(k == tab)
	if tab_id == DIARY_ID:
		_diary_state(d)
	else:
		_grid_state(d)
	tab_changed.emit(tab_id)


# S4: the album table is missing — the rail is disabled and the page says so,
# on paper, with nothing invented.
func _error_state() -> void:
	_page_title.text = "Sổ lưu niệm"
	_page_count.text = ""
	_page_note.text = ""
	_progress.value = 0
	_badge.visible = false
	_caption.text = ""
	for k in _rail_buttons.size():
		_rail_buttons[k].set_pressed_no_signal(false)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(box)
	box.add_child(_centred_ink("Không mở được cuốn sổ.", 16, INK, 600))
	box.add_child(_centred_ink("Để mai mở lại nhé.", 13, INK_SOFT))


func _centred_ink(text: String, size: int, colour: Color, weight: int = 400) -> Label:
	var l := _ink_label(text, size, colour, weight)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _grid_state(d: Dictionary) -> void:
	var tab_id := str(d["id"])
	var list := entries_for(album, tab_id)
	var total := list.size()
	var n := _seen_count(tab_id)
	_page_title.text = str(d["name"]).to_upper()
	_page_count.text = "%d/%d" % [n, total]
	_progress.value = (100.0 * n / total) if total > 0 else 0.0
	_progress.add_theme_stylebox_override("fill", _bar_style(WAX if n == total and total > 0 else INK_SOFT))
	_badge.visible = total > 0 and n == total
	var note := str(d["note"])
	if note == "":
		if total > 0 and n == total:
			note = "Đủ bộ rồi!"
		elif total > 0:
			note = "Còn %d mục chưa gặp." % (total - n)
	_page_note.text = note
	_caption.text = ""
	var group = seen.get(tab_id, {})
	if list.is_empty():
		_body.add_child(_centred_ink("Nhóm này chưa có mục nào.", 14, INK_SOFT))
		return
	var grid := GridContainer.new()
	grid.columns = int(d["columns"])
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 20)
	_body.add_child(grid)
	var first: Control = null
	for i in list.size():
		var e: Dictionary = list[i]
		var s: Dictionary = group.get(e["id"], {}) if group is Dictionary and group.get(e["id"]) is Dictionary else {}
		e["seen"] = s
		e["new"] = not s.is_empty() and int(s.get("day", -1)) == core_day
		e["day_label"] = day_in_season(season_cfg, int(s.get("day", 0)))
		var card := EntryCard.new(e, tab_id == "tem", _title_font)
		card.focus_entered.connect(_set_caption.bind(card.caption_text))
		card.pressed.connect(_set_caption.bind(card.caption_text))
		grid.add_child(card)
		if first == null:
			first = card
	if is_inside_tree() and first != null:
		first.grab_focus()


func _diary_state(d: Dictionary) -> void:
	_page_title.text = DIARY_TITLE
	_page_count.text = "%d dòng" % diary.size()
	_progress.value = 0
	_badge.visible = false
	_page_note.text = "Mỗi ngày một dòng. Càng xuống càng cũ."
	_caption.text = ""
	var rows := diary_rows(diary, diary_templates, season_cfg, func(id: String) -> String: return name_of(id))
	if rows.is_empty():
		_body.add_child(_centred_ink("Cuốn nhật ký còn trắng.", 16, INK_SOFT))
		_body.add_child(_centred_ink("Ngày mai, sau khi con chơi, trang đầu sẽ có chữ.", 13, INK_SOFT))
		return
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	_body.add_child(box)
	for r in rows:
		box.add_child(_diary_row(r))


func _diary_row(r: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var day := _ink_label("ngày %02d" % day_in_season(season_cfg, int(r.get("day", 0))), 12, INK_SOFT, 600)
	if str(r["kind"]) == "silent":
		var quiet := _ink_label("— %d ngày không ghi gì —" % int(r["n"]), 13, INK_SOFT)
		quiet.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		quiet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(quiet)
		return row
	day.custom_minimum_size = Vector2(96, 34)
	day.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	day.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(day)
	var text := _ink_label(str(r.get("text", "·")), 17, INK)
	text.add_theme_font_override("font", _hand_font())
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(text)
	return row


# The closest thing to handwriting without a new font asset (§2.2): Baloo2,
# leaned a little, slightly loose.
func _hand_font() -> FontVariation:
	var hand := FontVariation.new()
	hand.base_font = _title_font
	hand.variation_transform = Transform2D(Vector2(1, 0), Vector2(0.055, 1), Vector2.ZERO)
	hand.spacing_glyph = 0.4
	return hand


func _set_caption(text: String) -> void:
	_caption.text = text


# ------------------------------------------------------------ the entry card

class EntryCard:
	extends Button
	# One pasted photo (or one stamp): the mat, the print, the "?" of a slot
	# never filled. All drawn in _draw; the name and the meta line are Labels
	# so they clip and ellipsize like everywhere else. Unseen slots never show
	# the name, not even blurred (AC-06.3): name = "" is the contract.

	var entry := {}
	var stamp := false
	var is_new := false
	var caption_text := ""
	var _font: Font

	const CARD := Vector2(190, 182)
	const STAMP := Vector2(240, 150)
	const INK := Color("2b2016")
	const INK_SOFT := Color("422e1d")
	const RULE := Color("8a7350")
	const WAX := Color("7d2620")
	const MAT := Color("e9ddc2")
	const MAT_EMPTY := Color("a68f68")
	const PAPER := Color("b79860")
	const TIER_DOT := {"tot": Color("6fcf5a"), "hiem": Color("4aa3ff"), "quy": Color("b36bff"), "huyen_thoai": Color("ffc933")}
	const ROT := [-1.2, 0.8, -0.6, 1.2]

	func _init(e: Dictionary, is_stamp: bool, font: Font) -> void:
		entry = e
		stamp = is_stamp
		_font = font
		is_new = bool(e.get("new", false))
		var s: Dictionary = e.get("seen", {})
		var name_text := ""
		var meta_text := ""
		if s.is_empty():
			var hint := str(e.get("hint", ""))
			meta_text = hint
			caption_text = "Chưa gặp · gợi ý: %s" % hint if hint != "" else "Chưa gặp"
		else:
			name_text = str(e.get("name", ""))
			var place := str(s.get("place", ""))
			if place.length() > 18:
				place = place.substr(0, 18) + "…"
			var day := int(e.get("day_label", 0))
			meta_text = place if place != "" else "ngày %d" % day
			if place != "":
				meta_text = "%s · ngày %d" % [place, day]
			caption_text = "%s · %s" % [name_text, meta_text]
		custom_minimum_size = STAMP if stamp else CARD
		focus_mode = Control.FOCUS_ALL
		if name_text != "":
			var nm := Label.new()
			nm.text = name_text
			nm.position = Vector2(8, 142)
			nm.size = Vector2(174, 20)
			nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
			nm.add_theme_font_size_override("font_size", 15)
			nm.add_theme_color_override("font_color", INK)
			var f := SystemFont.new()
			f.font_names = PackedStringArray(["Segoe UI", "Noto Sans", "Arial"])
			f.font_weight = 600
			nm.add_theme_font_override("font", f)
			nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			add_child(nm)
		if meta_text != "" or name_text != "":
			var meta := Label.new()
			meta.text = meta_text
			meta.position = Vector2(8, 162)
			meta.size = Vector2(170, 16)
			meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
			meta.add_theme_font_size_override("font_size", 12)
			meta.add_theme_color_override("font_color", INK_SOFT)
			meta.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			add_child(meta)
		tooltip_text = caption_text

	func _ready() -> void:
		if not is_new:
			return
		# the one "dropped onto the page" landing of a photo seen today: a
		# single 0.22 s tween, never looping, never glowing (§5.2)
		pivot_offset = size * 0.5
		modulate.a = 0.0
		scale = Vector2(1.06, 1.06)
		var tw := create_tween()
		tw.tween_property(self, "scale", Vector2.ONE, 0.22)
		tw.parallel().tween_property(self, "modulate:a", 1.0, 0.22)

	func _draw() -> void:
		if stamp:
			_draw_stamp()
		else:
			_draw_photo()
		if has_focus():
			draw_rect(Rect2(Vector2.ONE, size - Vector2(2, 2)), WAX, false, 2.0)
			draw_rect(Rect2(Vector2(3, 3), size - Vector2(6, 6)), Color("f4e6c7"), false, 1.0)

	func _draw_photo() -> void:
		var s: Dictionary = entry.get("seen", {})
		var rect := Rect2(Vector2(9, 6), Vector2(172, 132))
		var angle := deg_to_rad(ROT[get_index() % ROT.size()])
		var centre := rect.position + rect.size * 0.5
		draw_set_transform(centre, angle, Vector2.ONE)
		var local := Rect2(-rect.size * 0.5, rect.size)
		draw_rect(Rect2(local.position + Vector2(0, 2), local.size + Vector2(3, 3)), Color(0, 0, 0, 0.18))
		draw_rect(local, MAT_EMPTY if s.is_empty() else MAT)
		if s.is_empty():
			_draw_hatch(local)
			draw_string(_font, Vector2(local.position.x, 22), "?", HORIZONTAL_ALIGNMENT_CENTER, local.size.x, 44, Color(INK_SOFT, 0.35))
		else:
			var photo := local.grow(-6)
			var tex := _art_texture()
			if tex != null:
				_draw_cover(tex, photo)
			else:
				# no art pack yet: the photo slot is a pressed-paper frame, the
				# name and the day still show (S5 keeps name and date readable)
				draw_rect(photo, Color("d9c9a8"))
				draw_rect(photo.grow(-5), RULE, false, 1.0)
				draw_rect(photo.grow(-10), RULE, false, 1.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if is_new:
			_draw_wax_seal(Vector2(14, 12))
		if not s.is_empty() and TIER_DOT.has(str(entry.get("tier", ""))):
			draw_circle(Vector2(size.x - 8, 170), 3.0, TIER_DOT[str(entry.get("tier", ""))])

	func _draw_stamp() -> void:
		var s: Dictionary = entry.get("seen", {})
		var rect := Rect2(Vector2(8, 6), Vector2(size.x - 16, size.y - 12))
		draw_rect(Rect2(rect.position + Vector2(0, 2), rect.size + Vector2(3, 3)), Color(0, 0, 0, 0.18))
		draw_rect(rect, MAT_EMPTY if s.is_empty() else MAT)
		if not s.is_empty():
			draw_rect(rect.grow(-6), Color(WAX, 0.12))
			draw_string(_font, Vector2(rect.position.x, rect.position.y + 34), str(entry.get("name", "")), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 16, INK)
			draw_string(_font, Vector2(rect.position.x, rect.position.y + rect.size.y * 0.62), "đã dán", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12, INK_SOFT)
		else:
			draw_string(_font, Vector2(rect.position.x, rect.position.y + 40), "?", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 26, Color(INK_SOFT, 0.5))
			draw_string(_font, Vector2(rect.position.x, rect.position.y + rect.size.y * 0.62), "(chưa có tem)", HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12, INK_SOFT)
		# the perforation: paper-coloured bites along the four edges (§5.7)
		var step := 12
		var x := rect.position.x + step * 0.5
		while x < rect.end.x:
			draw_circle(Vector2(x, rect.position.y), 3.0, PAPER)
			draw_circle(Vector2(x, rect.end.y), 3.0, PAPER)
			x += step
		var y := rect.position.y + step * 0.5
		while y < rect.end.y:
			draw_circle(Vector2(rect.position.x, y), 3.0, PAPER)
			draw_circle(Vector2(rect.end.x, y), 3.0, PAPER)
			y += step
		if is_new:
			_draw_wax_seal(Vector2(14, 12))

	# 45° pencil hatching, sparse enough to read as "an empty slot" (§5.2)
	func _draw_hatch(local: Rect2) -> void:
		var col := Color(RULE, 0.10)
		var y0 := local.position.y
		var x := local.position.x
		while x < local.end.x:
			var run := mini(int(local.end.x - x), int(local.size.y))
			draw_line(Vector2(x, y0), Vector2(x + run, y0 + run), col, 1.0)
			x += 10
		var yy := local.position.y + 10
		while yy < local.end.y:
			var run2 := mini(int(local.end.x - local.position.x), int(local.end.y - yy))
			draw_line(Vector2(local.position.x, yy), Vector2(local.position.x + run2, yy + run2), col, 1.0)
			yy += 10

	func _draw_cover(tex: Texture2D, rect: Rect2) -> void:
		# 4:3 cover crop: never squashed (§5.2)
		var img := tex.get_size()
		var src := Rect2(Vector2.ZERO, img)
		var want := rect.size.aspect()
		var have := img.aspect()
		if have > want:
			src.size.x = img.y * want
			src.position.x = (img.x - src.size.x) * 0.5
		else:
			src.size.y = img.x / want
			src.position.y = (img.y - src.size.y) * 0.5
		draw_texture_rect_region(tex, rect, src)

	func _draw_wax_seal(at: Vector2) -> void:
		draw_circle(at + Vector2(1, 1), 7.0, Color(0, 0, 0, 0.25))
		draw_circle(at, 7.0, WAX)
		draw_circle(at + Vector2(-1, -1), 5.5, Color(WAX, 0.8).lightened(0.08))
		draw_circle(at + Vector2(2, 1), 1.2, Color("f4e6c7", 0.7))

	func _art_texture() -> Texture2D:
		var art := str(entry.get("art", ""))
		if art == "":
			return null
		var path := "res://assets/%s.png" % art
		if not ResourceLoader.exists(path):
			return null
		var t: Texture2D = load(path)
		return t

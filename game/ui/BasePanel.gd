extends Control
# game/ui/BasePanel.gd — R2-G3: the Sổ căn cứ (BasePanel), one paper panel
# with a vertical rail of 3 tabs (UI-UX-R2 §3): Nâng cấp (AC-11.1/11.2),
# Xưởng chế (G2's recipes, AC-12.1..12.5) and Trưng bày (locked until G4
# installs the Album-reading shelf). Design: docs/UI-UX-R2.md — frame
# 1080×624, two inks on paper, no colour-only signal, Tab/←→/Enter/Esc only.
#
# The panel never writes state and never decides affordability: it reads
# profile/base + profile/materials to draw, sends only {}/known-id requests
# (base_upgrade {}, base_craft {id}) and lets the service answer (AR2, the
# E2 rule). A refusal repaints from the response's own "missing" list. The
# level's silhouette is drawn from TreeHouse.blocks_for — the world and the
# panel share one pure shape table, so a level can never look different in
# the book and on the field (AC-11.2).

signal closed

const MenuTheme = preload("res://game/menu/RpgMenuTheme.gd")
const MenuFrame = preload("res://game/menu/RpgMenuFrame.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")
const CraftRules = preload("res://game/core/CraftRules.gd")
const TreeHouse = preload("res://game/life/base/TreeHouse.gd")

const INK := Color("2b2016")
const INK_SOFT := Color("422e1d")
const RULE := Color("8a7350")
const WAX := Color("7d2620")
const PAPER := Color("b79860")
const DIM := Color(0.04, 0.07, 0.06, 0.62)
const OK_GREEN := Color("4d7c2f") # the ✓ mark on paper (always with text, UI-UX §8)
const BAD_RED := Color("a63b30") # the ✗ mark on paper
const FRAME_SIZE := Vector2(1080, 624)
const RAIL_W := 176.0
const DISPLAY_MIN_LEVEL := 3 # AC-13.1: the shelf opens at level 3 (its content is G4's)
const SIL_SIZE := Vector2(320, 200)
# Where a short material says it can be found (UI-UX-R2 §3.2's hint line —
# provisional wording until hints.json carries it; the row never hides it).
const WHERE := {
	"tre": "bờ suối", "go": "bờ suối", "day_thung": "chòi đồ",
	"sat_vun": "bãi phế liệu", "da_mau": "hang tầng 1", "ngoc_hang": "hang tầng 1",
}

var game: Node
var hud
var level := 0
var tab := 0
var _open := false
var _was_paused := false
var _title_font: Font
var _level_chip: Label
var _rail: VBoxContainer
var _rail_buttons: Array[Button] = []
var _page: VBoxContainer
var _caption: Label
var _confirm_layer: Control


# The rail: Nâng cấp always, Xưởng chế at the workshop's own data level,
# Trưng bày at level 3 (UI-UX-R2 §2's table).
static func tab_defs() -> Array:
	return [
		{"id": "nang_cap", "name": "Nâng cấp", "min": 0},
		{"id": "xuong", "name": "Xưởng chế", "min": CraftRules.workshop_level()},
		{"id": "trung_bay", "name": "Trưng bày", "min": DISPLAY_MIN_LEVEL},
	]


# The tab the level unlocks, in rail order — the pure gate the test drives.
static func unlocked_tabs(for_level: int) -> Array:
	var out: Array = []
	for t in tab_defs():
		if for_level >= int(t.min):
			out.append(str(t.id))
	return out


# The 2D silhouette of a level, drawn from the same pure block table the
# world builds with: each block becomes a side-view rectangle. Two levels
# can never share a shape because every level strictly adds blocks.
static func silhouette(level: int) -> Array:
	var out: Array = []
	for b in TreeHouse.blocks_for(level):
		var p: Vector3 = b.p
		var s: Vector3 = b.s
		out.append(Rect2(p.x - s.x * 0.5, -(p.y + s.y * 0.5), s.x, s.y))
	return out


# The level's name from the data table (never hardcoded — the erratum's
# names live in base.json alone); "" at level 0, where the panel shows the
# "Một tấm ván và một ước mơ" copy instead.
static func level_name(level: int) -> String:
	if level <= 0:
		return ""
	var d = BaseRules.levels().get(str(level))
	if d is Dictionary:
		return str(d.get("name", ""))
	return ""


static func material_name(id: String) -> String:
	var d = DataStore.table("materials").get("items", {}).get(id, {})
	if d is Dictionary and str(d.get("name", "")) != "":
		return str(d.get("name"))
	return id.replace("_", " ")


# ------------------------------------------------------------ open / close

func open(g: Node, h = null) -> void:
	game = g
	hud = h
	name = "BasePanel"
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var svc = game.get("service") if game != null else null
	var st = svc.get("state") if svc != null and svc.get("state") != null else null
	level = BaseRules.level_of(st.get_at(BaseRules.PATH, null)) if st != null and st.has_method("get_at") else 0
	_title_font = load("res://ui/fonts/Baloo2.ttf")
	_build()
	_open = true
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
	if event.is_action_pressed("ui_cancel"):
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


# ------------------------------------------------------------ UI scaffolding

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
	col.add_theme_constant_override("separation", 10)
	frame.add_child(col)

	# header, on the frame's dark band
	var head := HBoxContainer.new()
	head.custom_minimum_size = Vector2(0, 46)
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	var title := _ink_label("SỔ CĂN CỨ", 28, MenuTheme.CREAM, 700)
	title.add_theme_font_override("font", _title_font)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_level_chip = _ink_label("cấp %d/5" % level, 14, Color(MenuTheme.CREAM, 0.85))
	_level_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_level_chip)
	var close_button := Button.new()
	close_button.text = "Đóng"
	MenuTheme.skin(close_button)
	close_button.pressed.connect(close)
	head.add_child(close_button)

	# body: the tab rail + the page
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	col.add_child(body)
	_rail = VBoxContainer.new()
	_rail.custom_minimum_size = Vector2(RAIL_W, 0)
	_rail.add_theme_constant_override("separation", 8)
	body.add_child(_rail)
	var page_wrap := VBoxContainer.new()
	page_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page_wrap.add_theme_constant_override("separation", 8)
	body.add_child(page_wrap)
	_page = VBoxContainer.new()
	_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 10)
	page_wrap.add_child(_page)
	_caption = _ink_label("", 13, INK_SOFT)
	_caption.custom_minimum_size = Vector2(0, 26)
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	page_wrap.add_child(_caption)

	# footer, on the frame's dark band
	var footer := _ink_label("←/→ đổi tab · Enter chọn · Esc đóng", 13, Color(MenuTheme.CREAM, 0.75))
	footer.custom_minimum_size = Vector2(0, 36)
	footer.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	col.add_child(footer)
	_build_rail()


func _build_rail() -> void:
	for b in _rail_buttons:
		b.free()
	_rail_buttons.clear()
	for i in tab_defs().size():
		var t: Dictionary = tab_defs()[i]
		var b := Button.new()
		b.text = str(t.name)
		b.custom_minimum_size = Vector2(0, 48) # UI-UX §3.1's rail item
		MenuTheme.skin(b)
		var idx := i
		b.pressed.connect(func(): show_tab(idx))
		_rail.add_child(b)
		_rail_buttons.append(b)


func show_tab(idx: int) -> void:
	var n := tab_defs().size()
	tab = clampi(idx, 0, n - 1)
	for i in _rail_buttons.size():
		var locked: bool = level < int(tab_defs()[i].min)
		_rail_buttons[i].modulate = Color(1, 1, 1, 0.45) if locked or i != tab else Color(1, 1, 1, 1)
		_rail_buttons[i].disabled = false # the tab itself is pressable; its page explains the lock
	for c in _page.get_children():
		_page.remove_child(c)
		c.queue_free()
	_caption.text = ""
	_tab_page(tab)


# ------------------------------------------------------------ tab pages

func _locked_banner(need: int, what: String) -> void:
	var line := _ink_label("Cần căn cứ cấp %d — %s" % [need, what], 16, INK_SOFT, 600)
	line.custom_minimum_size = Vector2(0, 40)
	line.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_page.add_child(line)
	_caption.text = "Nâng cấp căn cứ ở tab Nâng cấp để mở."


func _tab_page(idx: int) -> void:
	var t: Dictionary = tab_defs()[idx]
	if level < int(t.min):
		var what := "nâng cấp để mở xưởng" if str(t.id) == "xuong" else "nâng cấp để mở tủ trưng bày"
		_locked_banner(int(t.min), what)
		return
	match str(t.id):
		"nang_cap":
			_upgrade_page()
		"xuong":
			_craft_page()
		"trung_bay":
			_display_page()


# --- tab Nâng cấp (AC-11.1/11.2/11.5) ---------------------------------------

func _upgrade_page() -> void:
	var name_line := level_name(level)
	var head := _ink_label(("CĂN CỨ CẤP %d — %s" % [level, name_line]) if level > 0 else "CĂN CỨ — Một tấm ván và một ước mơ", 20, INK, 700)
	_page.add_child(head)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	_page.add_child(row)
	# the silhouette, ink on paper (UI-UX §3.2)
	var sil := Control.new()
	sil.custom_minimum_size = SIL_SIZE
	sil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sil.draw.connect(func():
		var blocks := silhouette(level)
		if blocks.is_empty():
			return
		var left := INF
		var right := -INF
		var top := INF
		var bottom := -INF
		for r: Rect2 in blocks:
			left = minf(left, r.position.x)
			right = maxf(right, r.end.x)
			top = minf(top, r.position.y)
			bottom = maxf(bottom, r.end.y)
		var sc := minf(SIL_SIZE.x / (right - left + 1.0), SIL_SIZE.y / (bottom - top + 1.0))
		var origin := Vector2((SIL_SIZE.x - (right - left) * sc) * 0.5 - left * sc, (SIL_SIZE.y - (bottom - top) * sc) * 0.5 - top * sc)
		for r: Rect2 in blocks:
			var q := Rect2(Vector2(r.position.x, r.position.y) * sc + origin, r.size * sc)
			sil.draw_rect(q, Color(INK_SOFT, 0.35))
			sil.draw_rect(q, Color(WAX, 0.8), false, 1.5, true))
	row.add_child(sil)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 8)
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(side)

	var next := level + 1
	var cost := BaseRules.cost(next)
	if cost.is_empty(): # level 5: "Đã đủ đẹp", no empty disable (UI-UX §8)
		side.add_child(_ink_label("Đã đủ đẹp — căn cứ hoàn thiện", 17, INK, 700))
	else:
		var have_xu := _have("xu")
		var pill := _ink_label("Lên cấp %d — %s xu" % [next, _group(int(cost.xu))], 17, INK, 700)
		side.add_child(pill)
		var xu_line := _ink_label("Đang có %s xu" % _group(have_xu), 13, INK_SOFT)
		side.add_child(xu_line)
		var rows := VBoxContainer.new()
		rows.add_theme_constant_override("separation", 4)
		side.add_child(rows)
		var mats: Dictionary = cost.get("materials", {})
		var missing := _missing_of(cost)
		for id in mats:
			rows.add_child(_cost_row(str(id), int(mats[id]), missing.has(str(id))))
		if missing.is_empty():
			var up := Button.new()
			up.text = "Nâng cấp — %s xu" % _group(int(cost.xu))
			up.custom_minimum_size = Vector2(96, 34)
			MenuTheme.skin(up)
			up.pressed.connect(func(): _ask_upgrade(next, int(cost.xu)))
			side.add_child(up)
		else:
			var up := Button.new()
			up.text = "Nâng cấp — %s xu" % _group(int(cost.xu))
			up.custom_minimum_size = Vector2(96, 34)
			MenuTheme.skin(up)
			up.disabled = true # muted, never silent: the reason sits right below
			side.add_child(up)
			var parts: Array[String] = []
			if missing.has("xu"):
				parts.append("%s xu" % _group(_need("xu") - _have("xu")))
			for id in missing:
				if str(id) != "xu":
					parts.append("%d %s" % [_need(str(id)) - _have(str(id)), material_name(str(id))])
					break
			side.add_child(_ink_label("Còn thiếu " + ", ".join(parts), 13, BAD_RED))


func _cost_row(id: String, need: int, short: bool) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 10)
	var have := _have(id)
	var name_l := _ink_label(material_name(id), 15, INK)
	name_l.custom_minimum_size = Vector2(120, 0)
	r.add_child(name_l)
	r.add_child(_ink_label("đang có %d / cần %d" % [have, need], 14, INK_SOFT))
	if short:
		var miss := _ink_label("✗ thiếu %d" % (need - have), 14, BAD_RED)
		r.add_child(miss)
		r.add_child(_ink_label("· lấy ở %s" % str(WHERE.get(id, "ngoài kia")), 13, INK_SOFT))
	else:
		r.add_child(_ink_label("✓ đủ", 14, OK_GREEN))
	return r


# AC-11.1: the xu is only spent after the player confirms — the request
# leaves the panel strictly after the "Nâng cấp" of the sheet, never on the
# tab's own button.
func _ask_upgrade(next: int, xu: int) -> void:
	_confirm("Nâng cấp lên cấp %d? Tiêu %s xu và nguyên liệu." % [next, _group(xu)], "Nâng cấp", func(): _do_upgrade())


func _do_upgrade() -> void:
	var r: Dictionary = await _request("base_upgrade", {})
	if r.get("ok", false):
		level = _read_level()
		_level_chip.text = "cấp %d/5" % level
		show_tab(tab) # repaint from the state the service just left
		_caption.text = "Nâng cấp xong! Căn cứ cấp %d" % level
	else:
		show_tab(tab) # repaint from the refusal's own missing list
		_caption.text = _error_text(r, "Không nâng cấp được")


# --- tab Xưởng chế (G2's recipes through the same service) ------------------

func _craft_page() -> void:
	_page.add_child(_ink_label("XƯỞNG CHẾ", 20, INK, 700))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_page.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	var ids := CraftRules.recipes().keys()
	ids.sort()
	var n := 0
	for id in ids:
		var d: Dictionary = CraftRules.recipes()[id]
		if CraftRules.materials_of(d).is_empty() or CraftRules.result_of(d) == "":
			continue # a broken row problems() already names: skip, never crash (AC-12.5)
		list.add_child(_recipe_row(str(id), d))
		n += 1
	if n == 0:
		_page.add_child(_ink_label("Chưa có công thức nào — nâng cấp căn cứ để mở xưởng", 15, INK_SOFT))


func _recipe_row(id: String, d: Dictionary) -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 10)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	r.add_child(col)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	col.add_child(top)
	top.add_child(_ink_label(str(d.get("name", id)), 15, INK, 600))
	var made := _made_of(id)
	if made > 0:
		top.add_child(_ink_label("đã chế %d" % made, 13, INK_SOFT))
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override("separation", 8)
	col.add_child(chips)
	var mats := CraftRules.materials_of(d)
	var short_all: Array[String] = []
	for mat in mats:
		var have := _have(str(mat))
		var need := int(mats[mat])
		var short := have < need
		if short:
			short_all.append(str(mat))
		chips.add_child(_ink_label("%d %s%s" % [need, material_name(str(mat)), (" (thiếu %d)" % (need - have)) if short else ""], 13, BAD_RED if short else INK_SOFT))
	var craft := Button.new()
	craft.text = "Chế"
	craft.custom_minimum_size = Vector2(88, 0)
	MenuTheme.skin(craft)
	craft.pressed.connect(func(): _do_craft(id, short_all))
	r.add_child(craft)
	return r


func _do_craft(id: String, short: Array[String]) -> void:
	var r: Dictionary = await _request("base_craft", {"id": id})
	show_tab(tab) # the chips re-read the state the service just left
	if r.get("ok", false):
		_caption.text = "Chế được: %s" % str(CraftRules.recipes().get(id, {}).get("name", id))
	else:
		_caption.text = _error_text(r, "Không chế được")


# --- tab Trưng bày (the shelf itself is G4; the tab holds its place) -------

func _display_page() -> void:
	_page.add_child(_ink_label("TỦ TRƯNG BÀY", 20, INK, 700))
	_page.add_child(_ink_label("Chưa có gì để trưng bày — ra ngoài sưu tầm rồi quay lại nhé", 15, INK_SOFT))
	_caption.text = "Tủ đọc thẳng từ Album; phần trưng bày sẽ mở ở gói sau."


# ------------------------------------------------------------ service door

func _request(action: String, params: Dictionary) -> Dictionary:
	var svc = game.get("service") if game != null else null
	if svc == null or not svc.has_method("request"):
		return {"ok": false, "error": "no_service"}
	var r: Dictionary = await svc.request(action, params)
	# toasts ride the service's own events; the wiring shows them
	return r


func _error_text(r: Dictionary, fallback: String) -> String:
	var err := str(r.get("error", ""))
	match err:
		"cannot_afford", "no_materials":
			var parts: Array[String] = []
			for id in r.get("missing", []):
				parts.append(material_name(str(id)) if str(id) != "xu" else "xu")
			return "Không đủ: " + ", ".join(parts) if not parts.is_empty() else "Không đủ nguyên liệu"
		"max_level":
			return "Căn cứ đã đủ 5 cấp."
		"locked":
			return "Căn cứ chưa đủ cấp."
		"bag_full":
			return "Túi đã đầy."
		"bad_recipe":
			return "Công thức lạ."
		_:
			return fallback


# --- state readers (display only; the service remains the gate) -------------

func _state():
	var svc = game.get("service") if game != null else null
	return svc.get("state") if svc != null and svc.get("state") != null else null


func _read_level() -> int:
	var st = _state()
	if st == null or not st.has_method("get_at"):
		return 0
	return BaseRules.level_of(st.get_at(BaseRules.PATH, null))


func _have(id: String) -> int:
	var st = _state()
	if st == null or not st.has_method("get_at"):
		return 0
	if id == "xu":
		return int(st.get_at("profile/xu", 0))
	return int(st.get_at("profile/materials/" + id, 0))


func _need(id: String) -> int:
	var cost := BaseRules.cost(level + 1)
	if id == "xu":
		return int(cost.get("xu", 0))
	return int(cost.get("materials", {}).get(id, 0))


func _missing_of(cost: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if int(cost.get("xu", 0)) > _have("xu"):
		out.append("xu")
	var mats: Dictionary = cost.get("materials", {})
	for id in mats:
		if int(mats[id]) > _have(str(id)):
			out.append(str(id))
	return out


func _made_of(id: String) -> int:
	var st = _state()
	if st == null or not st.has_method("get_at"):
		return 0
	return CraftRules.made_of(st, id)


func _group(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "." + s.substr(s.length() - 3) + out
		s = s.left(s.length() - 3)
	return s + out


# --- ConfirmSheet (UI-UX C15): one modal layer inside the panel -------------

func _confirm(text: String, ok_label: String, on_ok: Callable) -> void:
	if _confirm_layer != null:
		_confirm_layer.queue_free()
	var layer := Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(layer)
	_confirm_layer = layer
	var dim := ColorRect.new()
	dim.color = Color(0.04, 0.07, 0.06, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)
	var sheet := PanelContainer.new()
	sheet.custom_minimum_size = Vector2(480, 200)
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(2)
	sb.border_color = Color("caa254")
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 20
	sb.content_margin_bottom = 20
	sheet.add_theme_stylebox_override("panel", sb)
	center.add_child(sheet)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	sheet.add_child(col)
	col.add_child(_ink_label(text, 17, INK, 600))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(buttons)
	var later := Button.new()
	later.text = "Để sau"
	MenuTheme.skin(later)
	later.pressed.connect(func():
		remove_child(layer)
		layer.queue_free()
		if _confirm_layer == layer:
			_confirm_layer = null)
	buttons.add_child(later)
	var ok := Button.new()
	ok.text = ok_label
	MenuTheme.skin(ok)
	ok.pressed.connect(func():
		remove_child(layer)
		layer.queue_free()
		if _confirm_layer == layer:
			_confirm_layer = null
		on_ok.call())
	buttons.add_child(ok)
	if is_inside_tree():
		ok.grab_focus()

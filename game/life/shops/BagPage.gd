extends VBoxContainer
# game/life/BagPage.gd — the pause-menu "Túi đồ" tab (spec A5): a 6-column
# grid of 30 slot tiles, a coins line and a detail box with Dùng / Vứt 1.

const MenuTheme = preload("res://game/menu/RpgMenuTheme.gd")
const ItemIcons = preload("res://game/menu/MenuItemIcons.gd")
const Items = preload("res://game/life/shops/Items.gd")
const UiKit = preload("res://game/life/UiKit.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.62)
const ACCENT := Color(0.93, 0.8, 0.55)

const KIND_COLOURS := {
	"fish": Color(0.42, 0.6, 0.86, 0.55),
	"crop": Color(0.52, 0.78, 0.4, 0.55),
	"fruit": Color(0.93, 0.55, 0.26, 0.55),
	"seed": Color(0.72, 0.62, 0.34, 0.55),
	"food": Color(0.86, 0.62, 0.42, 0.55),
	"tool": Color(0.6, 0.62, 0.68, 0.55),
	"ammo": Color(0.68, 0.54, 0.4, 0.55),
	"material": Color(0.58, 0.5, 0.64, 0.55),
	"school": Color(0.48, 0.68, 0.8, 0.55),
}
const EMPTY_COLOUR := Color("343735")

var game: Node
var hud
var coins_label: Label
var grid: GridContainer
var slot_buttons: Array = []
var detail_name: Label
var detail_desc: Label
var use_button: Button
var drop_button: Button
var selected_id := ""
var materials_title: Label
var materials_label: Label


func setup(g: Node, h) -> void:
	game = g
	hud = h
	_build()
	refresh()


func _mk_label(text: String, size: int, colour: Color = INK, weight: int = 400) -> Label:
	return UiKit.label(hud, text, size, colour, weight)


func _tile_style(colour: Color, selected: bool = false) -> StyleBoxFlat:
	var style := MenuTheme.metal(4)
	style.bg_color = EMPTY_COLOUR.lerp(Color(colour, 1), 0.3) if colour != EMPTY_COLOUR else EMPTY_COLOUR
	style.border_color = MenuTheme.GOLD if selected else Color("797a71")
	style.set_corner_radius_all(1)
	return style

func _build() -> void:
	add_theme_constant_override("separation", 14)
	coins_label = _mk_label("Xu: 0", 16, ACCENT, 600)
	add_child(coins_label)

	var layout := HBoxContainer.new()
	layout.add_theme_constant_override("separation", 18)
	add_child(layout)
	grid = GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	layout.add_child(grid)
	for i in 30:
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(60, 60)
		btn.focus_mode = Control.FOCUS_NONE
		btn.clip_text = true
		btn.add_theme_font_size_override("font_size", 14)
		btn.add_theme_stylebox_override("normal", _tile_style(EMPTY_COLOUR))
		btn.add_theme_stylebox_override("hover", _tile_style(EMPTY_COLOUR))
		btn.add_theme_stylebox_override("pressed", _tile_style(EMPTY_COLOUR))
		btn.pressed.connect(func(): _select(i))
		var art := TextureRect.new()
		art.name = "Art"
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		btn.add_child(art)
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		art.offset_left = 6
		art.offset_right = -6
		art.offset_top = 4
		art.offset_bottom = -13
		var count := Label.new()
		count.name = "Count"
		count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		count.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
		count.add_theme_font_size_override("font_size", 13)
		count.add_theme_color_override("font_color", MenuTheme.CREAM)
		btn.add_child(count)
		count.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		count.offset_right = -5
		count.offset_bottom = -3
		grid.add_child(btn)
		slot_buttons.append(btn)

	var detail_box := PanelContainer.new()
	detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_box.custom_minimum_size.x = 240
	detail_box.add_theme_stylebox_override("panel", MenuTheme.box(Color("242622"), Color("665b43"), 14))
	layout.add_child(detail_box)
	var detail_col := VBoxContainer.new()
	detail_col.add_theme_constant_override("separation", 4)
	detail_box.add_child(detail_col)
	detail_name = _mk_label("Chọn vật phẩm", 20, ACCENT, 600)
	detail_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_col.add_child(detail_name)
	detail_desc = _mk_label("Chọn một ô trong túi để xem mô tả và sử dụng vật phẩm.", 15, MUTED)
	detail_desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_col.add_child(detail_desc)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 14)
	detail_col.add_child(actions)
	use_button = Button.new()
	use_button.text = "Dùng"
	use_button.focus_mode = Control.FOCUS_NONE
	use_button.disabled = true
	use_button.pressed.connect(func():
		if selected_id != "" and game != null and game.has_method("use_item"):
			game.use_item(selected_id))
	actions.add_child(use_button)
	drop_button = Button.new()
	drop_button.text = "Vứt 1"
	drop_button.focus_mode = Control.FOCUS_NONE
	drop_button.disabled = true
	drop_button.pressed.connect(func():
		if selected_id != "" and game != null and game.inventory != null and not Items.keeps(selected_id):
			game.inventory.remove(selected_id, 1))
	actions.add_child(drop_button)
	MenuTheme.skin(use_button)
	MenuTheme.skin(drop_button)

	materials_title = _mk_label("Vật liệu", 15, ACCENT, 600)
	detail_col.add_child(materials_title)
	materials_label = _mk_label("", 13, INK)
	materials_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_col.add_child(materials_label)


func _select(i: int) -> void:
	if game == null or game.inventory == null:
		return
	var slots: Array = game.inventory.slots()
	if i >= slots.size():
		return
	selected_id = str(slots[i].id)
	refresh()


func _show_detail() -> void:
	if selected_id == "" or not Items.has(selected_id) or game == null or game.inventory == null or not game.inventory.has(selected_id):
		selected_id = ""
		detail_name.text = "Chọn vật phẩm"
		detail_desc.text = "Chọn một ô trong túi để xem mô tả và sử dụng vật phẩm."
		use_button.disabled = true
		drop_button.disabled = true
		return
	var data: Dictionary = Items.DATA[selected_id]
	detail_name.text = str(data.name)
	detail_desc.text = str(data.get("desc", ""))
	use_button.disabled = str(data.get("kind", "")) != "food"
	drop_button.disabled = Items.keeps(selected_id) # the fan and the like stay in the bag


func refresh() -> void:
	if game == null or game.inventory == null:
		return
	if not game.inventory.changed.is_connected(refresh):
		game.inventory.changed.connect(refresh)
	coins_label.text = "Xu: %d" % int(game.inventory.coins)
	var slots: Array = game.inventory.slots()
	for i in slot_buttons.size():
		var btn: Button = slot_buttons[i]
		if i < slots.size():
			var s: Dictionary = slots[i]
			var id: String = str(s.id)
			var data: Dictionary = Items.DATA.get(id, {})
			btn.get_node("Art").texture = ItemIcons.texture(str(data.get("kind", "")), id)
			btn.get_node("Count").text = "×%d" % int(s.n)
			btn.tooltip_text = str(data.get("name", id))
			var colour: Color = KIND_COLOURS.get(str(data.get("kind", "")), EMPTY_COLOUR)
			btn.add_theme_stylebox_override("normal", _tile_style(colour, id == selected_id))
			btn.add_theme_stylebox_override("hover", _tile_style(colour, id == selected_id))
			btn.add_theme_stylebox_override("pressed", _tile_style(colour, id == selected_id))
		else:
			btn.get_node("Art").texture = null
			btn.get_node("Count").text = ""
			btn.tooltip_text = "Ô trống"
			btn.add_theme_stylebox_override("normal", _tile_style(EMPTY_COLOUR))
			btn.add_theme_stylebox_override("hover", _tile_style(EMPTY_COLOUR))
			btn.add_theme_stylebox_override("pressed", _tile_style(EMPTY_COLOUR))
	_show_detail()
	_refresh_materials()


# The "Vật liệu" section: crafting materials live in the gameplay state
# (profile.materials), not in the bag grid; the mailbox holds what did not fit.
func _refresh_materials() -> void:
	var core = game.get("core") if game != null else null
	var show := core != null
	materials_title.visible = show
	materials_label.visible = show
	if not show:
		return
	var profile: Dictionary = core.data.get("profile", {})
	var lines: Array[String] = []
	var mats: Dictionary = profile.get("materials", {})
	for id in mats:
		if int(mats[id]) > 0:
			lines.append("%s × %d" % [DataStore.material_name(str(id)), int(mats[id])])
	if lines.is_empty():
		lines.append("Chưa có vật liệu.")
	var mailbox_n := 0
	for id in profile.get("mailbox", {}):
		mailbox_n += maxi(0, int(profile.mailbox[id]))
	if mailbox_n > 0:
		lines.append("Hộp thư ở nhà: %d món" % mailbox_n)
	materials_label.text = "
".join(lines)

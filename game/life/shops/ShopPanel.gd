extends Control
# game/life/ShopPanel.gd — smoked-glass shop panel (spec A3): two columns,
# Mua (buy) and Bán (sell), a − n + stepper on buy rows, and Bán 1 / Bán hết
# on sell rows. Pauses the tree while open; Esc or "Đóng" closes it.

signal closed

const Items = preload("res://game/life/shops/Items.gd")
const Prices = preload("res://game/life/shops/Prices.gd")
const Shops = preload("res://game/life/shops/Shops.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const ShopActions = preload("res://game/core/actions/ShopActions.gd")
const UiKit = preload("res://game/life/UiKit.gd")
const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.62)
const ACCENT := Color(0.93, 0.8, 0.55)

var game: Node
var def: Dictionary = {}
var hud
var title_label: Label
var buy_list: VBoxContainer
var sell_list: VBoxContainer
var buy_rows: Dictionary = {} # id -> {qty:int, qty_label, price_label, buy_button}


func open(g: Node, d: Dictionary) -> void:
	game = g
	def = d
	hud = game.get_node_or_null("HUD") if game != null and game.has_method("get_node_or_null") else null
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	if game != null and game.inventory != null and not game.inventory.changed.is_connected(refresh):
		game.inventory.changed.connect(refresh)
	refresh()
	Engine.time_scale = 1.0 # don't let a mid hit-stop pause leave the game at 8% speed
	if game != null and "dragging" in game:
		game.dragging = false
	if game != null and game.has_method("_release_mouse"):
		game._release_mouse()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if is_inside_tree():
		get_tree().paused = true


func close() -> void:
	if is_inside_tree():
		get_tree().paused = false
	if game != null and game.has_method("_capture_mouse"):
		game._capture_mouse()
	if game != null and game.inventory != null and game.inventory.changed.is_connected(refresh):
		game.inventory.changed.disconnect(refresh)
	closed.emit()
	if is_inside_tree():
		queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()


# --- Trade logic (also used directly by tests and Task 8) ---

# Both go through the GameService (shop_buy / shop_sell), so they are
# coroutines: call them with await.
func buy(id: String, n: int) -> bool:
	if game == null or game.get("service") == null:
		return false
	var r: Dictionary = await game.service.request("shop_buy", {"shop": str(def.get("id", "")), "id": id, "n": n, "discount": _discount()})
	if not r.ok:
		if is_instance_valid(self):
			_refused(str(r.error), id)
		return false
	if not is_instance_valid(self):
		return true
	refresh()
	return true


func sell(id: String, n: int) -> bool:
	if game == null or game.get("service") == null:
		return false
	var r: Dictionary = await game.service.request("shop_sell", {"shop": str(def.get("id", "")), "id": id, "n": n})
	if not r.ok:
		if is_instance_valid(self):
			_refused(str(r.error), id)
		return false
	if not is_instance_valid(self):
		return true
	refresh()
	return true


# Why the counter said no, in words (the success toast comes with the events).
func _refused(error: String, id: String) -> void:
	if not game.has_method("_toast"):
		return
	match error:
		"owned":
			game._toast("Em có %s rồi, không cần mua thêm." % Items.name_of(id))
		"bag_full":
			game._toast("Túi đầy!")
		"cannot_afford":
			game._toast("Không đủ xu.")


# The day the prices are drawn for: the service's (the one the counter charges
# by), else the clock's.
func _day() -> int:
	if game != null and game.get("service") != null:
		return int(game.service.day())
	return game.clock.day_index() if game != null and game.clock != null else 0


# Units of this item already sold today (each one pays a little less).
func _sold_today(id: String) -> int:
	if game != null and game.get("service") != null:
		return ShopActions.sold_today(game.service, id)
	return 0


# --- UI ---

func _glass_style(radius: int, colour: Color, px: int = 12, py: int = 8) -> StyleBoxFlat:
	return UiKit.glass(hud, radius, colour, px, py)


func _mk_label(text: String, size: int, colour: Color = INK, weight: int = 400) -> Label:
	return UiKit.label(hud, text, size, colour, weight)


func _skin(button: Button) -> void:
	UiKit.skin(hud, button, 8)


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.015, 0.015, 0.55)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(640, 420)
	panel.add_theme_stylebox_override("panel", _glass_style(16, Color(0.04, 0.05, 0.05, 0.9), 22, 18))
	center.add_child(panel)
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 12)
	panel.add_child(main)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	main.add_child(header)
	title_label = _mk_label(str(def.get("name", "")), 20, INK, 600)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_label)
	var close_btn := Button.new()
	close_btn.text = "Đóng"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(72, 34)
	_skin(close_btn)
	close_btn.pressed.connect(close)
	header.add_child(close_btn)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 18)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(columns)

	var buy_col := VBoxContainer.new()
	buy_col.add_theme_constant_override("separation", 8)
	buy_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(buy_col)
	buy_col.add_child(_mk_label("MUA", 13, ACCENT, 600))
	var buy_scroll := ScrollContainer.new()
	buy_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	buy_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	buy_col.add_child(buy_scroll)
	buy_list = VBoxContainer.new()
	buy_list.add_theme_constant_override("separation", 6)
	buy_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buy_scroll.add_child(buy_list)

	var sell_col := VBoxContainer.new()
	sell_col.add_theme_constant_override("separation", 8)
	sell_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(sell_col)
	sell_col.add_child(_mk_label("BÁN", 13, ACCENT, 600))
	var sell_scroll := ScrollContainer.new()
	sell_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sell_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sell_col.add_child(sell_scroll)
	sell_list = VBoxContainer.new()
	sell_list.add_theme_constant_override("separation", 6)
	sell_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sell_scroll.add_child(sell_list)

	for id in def.get("sells", []):
		_add_buy_row(str(id))


func _max_qty(id: String) -> int:
	return int(Items.DATA[id].stack) if Items.has(id) else 1


func _add_buy_row(id: String) -> void:
	if not Items.has(id):
		return
	var data: Dictionary = Items.DATA[id]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	buy_list.add_child(row)
	var name_label := _mk_label(str(data.name), 13)
	name_label.clip_text = true
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var price_label := _mk_label("", 12, ACCENT)
	price_label.clip_text = true
	price_label.custom_minimum_size.x = 40
	row.add_child(price_label)
	var minus := Button.new()
	minus.text = "−"
	minus.custom_minimum_size = Vector2(20, 22)
	minus.focus_mode = Control.FOCUS_NONE
	row.add_child(minus)
	var qty_label := _mk_label("1", 13)
	qty_label.custom_minimum_size.x = 14
	qty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(qty_label)
	var plus := Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2(20, 22)
	plus.focus_mode = Control.FOCUS_NONE
	row.add_child(plus)
	var buy_btn := Button.new()
	buy_btn.text = "Mua"
	buy_btn.custom_minimum_size = Vector2(46, 26)
	buy_btn.add_theme_font_size_override("font_size", 12)
	buy_btn.focus_mode = Control.FOCUS_NONE
	row.add_child(buy_btn)
	for b in [minus, plus, buy_btn]:
		_skin(b)
	buy_rows[id] = {"qty": 1, "qty_label": qty_label, "price_label": price_label, "buy_button": buy_btn}
	minus.pressed.connect(func():
		buy_rows[id].qty = maxi(1, int(buy_rows[id].qty) - 1)
		refresh())
	plus.pressed.connect(func():
		buy_rows[id].qty = mini(_max_qty(id), int(buy_rows[id].qty) + 1)
		refresh())
	buy_btn.pressed.connect(func() -> void:
		await buy(id, int(buy_rows[id].qty)))


# Buy-price factor (3c Task 4): 0.9 when this shop's bound clerk likes the
# player (affinity ≥ 60), else 1.0. Sell prices never change.
func _discount() -> float:
	if game != null and game.has_method("aff_shop_discount"):
		return float(game.aff_shop_discount(def))
	return 1.0


func _coins() -> int:
	return int(game.inventory.coins) if game != null and game.inventory != null else 0


func _would_fit(id: String, n: int) -> bool:
	if game == null or game.inventory == null or not Items.has(id):
		return false
	var stack: int = int(Items.DATA[id].stack)
	var free := 0
	for s in game.inventory.slots():
		if s.id == id and int(s.n) < stack:
			free += stack - int(s.n)
	var empty_slots: int = int(game.inventory.max_slots) - game.inventory.slots().size()
	free += maxi(0, empty_slots) * stack
	return free >= n


func refresh() -> void:
	if not is_instance_valid(title_label):
		return
	var slots_used: int = game.inventory.slots().size() if (game != null and game.inventory != null) else 0
	var max_s: int = int(game.inventory.max_slots) if (game != null and game.inventory != null) else 30
	var is_full: bool = slots_used >= max_s
	var bag_status := "  ·  Túi: %d/%d" % [slots_used, max_s]
	if is_full:
		bag_status = "  ·  [TÚI ĐỒ ĐÃ ĐẦY %d/%d]" % [slots_used, max_s]
	title_label.text = "%s  ·  Xu: %d%s" % [str(def.get("name", "")), _coins(), bag_status]
	if _discount() < 1.0:
		title_label.text += "  ·  Người quen: giảm 10%"
	var day: int = _day()
	for id in buy_rows.keys():
		var row: Dictionary = buy_rows[id]
		var qty: int = int(row.qty)
		var unit_price: int = Prices.buy(id, day, _discount())
		row.qty_label.text = str(qty)
		row.price_label.text = "%d xu" % unit_price
		var can_afford := _coins() >= unit_price * qty
		var can_fit := _would_fit(id, qty)
		row.buy_button.disabled = not (can_afford and can_fit)
		if not can_fit:
			row.buy_button.tooltip_text = "Túi đồ đã đầy (%d/%d ô)! Hãy bán bớt đồ ở cột BÁN bên phải." % [slots_used, max_s]
		elif not can_afford:
			row.buy_button.tooltip_text = "Không đủ xu! (Có %d xu / Cần %d xu)" % [_coins(), unit_price * qty]
		else:
			row.buy_button.tooltip_text = "Mua với giá %d xu" % (unit_price * qty)
	_rebuild_sell_rows(day)


func _rebuild_sell_rows(day: int) -> void:
	if sell_list == null:
		return
	for c in sell_list.get_children():
		c.queue_free()
	if game == null or game.inventory == null:
		return
	var seen := {}
	for s in game.inventory.slots():
		var id: String = str(s.id)
		if seen.has(id) or not Shops.buys_item(def, id):
			continue
		seen[id] = true
		_add_sell_row(id, day)


func _add_sell_row(id: String, day: int) -> void:
	if not Items.has(id):
		return
	var data: Dictionary = Items.DATA[id]
	var held: int = game.inventory.count(id)
	var price: int = PriceRules.sell_unit(id, day, _sold_today(id))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	sell_list.add_child(row)
	var name_label := _mk_label("%s  x%d" % [str(data.name), held], 13)
	name_label.clip_text = true
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var price_label := _mk_label("%d xu" % price, 12, ACCENT)
	price_label.clip_text = true
	price_label.custom_minimum_size.x = 40
	row.add_child(price_label)
	var sell1 := Button.new()
	sell1.text = "Bán 1"
	sell1.custom_minimum_size = Vector2(48, 26)
	sell1.add_theme_font_size_override("font_size", 12)
	sell1.focus_mode = Control.FOCUS_NONE
	sell1.pressed.connect(func() -> void: await sell(id, 1))
	row.add_child(sell1)
	var sell_all := Button.new()
	sell_all.text = "Bán hết"
	sell_all.custom_minimum_size = Vector2(58, 26)
	sell_all.add_theme_font_size_override("font_size", 12)
	sell_all.focus_mode = Control.FOCUS_NONE
	sell_all.pressed.connect(func() -> void: await sell(id, held))
	row.add_child(sell_all)
	for b in [sell1, sell_all]:
		_skin(b)

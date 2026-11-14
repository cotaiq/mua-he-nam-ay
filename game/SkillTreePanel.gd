extends VBoxContainer
# Pause-menu page: three branch columns, rank pips, + buttons, difficulty.

const MenuTheme = preload("res://game/menu/RpgMenuTheme.gd")

var game
var header: Label
var rows := {}


func setup(scene) -> void:
	game = scene
	add_theme_constant_override("separation", 8)
	header = Label.new()
	header.add_theme_font_size_override("font_size", 14)
	add_child(header)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	add_child(columns)
	var Skills = preload("res://game/Skills.gd")
	for b in Skills.BRANCHES.size():
		var frame := PanelContainer.new()
		frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		frame.add_theme_stylebox_override("panel", MenuTheme.box(Color("242622"), Color("665b43"), 12))
		columns.add_child(frame)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 8)
		col.custom_minimum_size.x = 196
		var scroll := ScrollContainer.new()
		scroll.custom_minimum_size.y = 244
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		frame.add_child(scroll)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(col)
		var title := Label.new()
		title.text = Skills.BRANCHES[b].to_upper()
		title.add_theme_font_size_override("font_size", 18)
		title.add_theme_color_override("font_color", Color(0.93, 0.8, 0.55))
		col.add_child(title)
		for id in Skills.ORDER:
			if int(Skills.DEFS[id].branch) != b:
				continue
			var row := HBoxContainer.new()
			row.custom_minimum_size.y = 36
			row.tooltip_text = "%s (%s)\n%s" % [Skills.DEFS[id].name, Skills.DEFS[id].key, Skills.DEFS[id].desc]
			col.add_child(row)
			var name_label := Label.new()
			name_label.add_theme_font_size_override("font_size", 14)
			name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			name_label.mouse_filter = Control.MOUSE_FILTER_PASS
			row.add_child(name_label)
			var plus := Button.new()
			plus.text = "+"
			plus.focus_mode = Control.FOCUS_NONE
			plus.custom_minimum_size = Vector2(32, 32)
			MenuTheme.skin(plus)
			plus.pressed.connect(func():
				if game.skills.upgrade(id, game.stats):
					var skill_name: String = Skills.DEFS[id].name
					var new_rank: int = game.skills.rank(id)
					if new_rank == 1:
						game._toast("Mở khóa: %s" % skill_name)
					else:
						game._toast("%s lên bậc %d" % [skill_name, new_rank])
				game.save_now()
				refresh())
			row.add_child(plus)
			rows[id] = [name_label, plus]
	var diff_row := HBoxContainer.new()
	add_child(diff_row)
	var dl := Label.new()
	dl.text = "Độ khó"
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diff_row.add_child(dl)
	var diff := OptionButton.new()
	diff.focus_mode = Control.FOCUS_NONE
	for n in preload("res://game/PlayerStats.gd").DIFFICULTY_NAMES:
		diff.add_item(n)
	diff.select(game.stats.difficulty)
	diff.item_selected.connect(func(i: int):
		game.stats.difficulty = i
		game.save_now())
	diff_row.add_child(diff)
	refresh()


func refresh() -> void:
	if game == null:
		return
	header.text = "Cấp %d  ·  %d điểm kỹ năng  ·  rê chuột vào kỹ năng để xem mô tả" % [game.stats.level, game.stats.points]
	var Skills = preload("res://game/Skills.gd")
	for id in rows:
		var r: int = game.skills.rank(id)
		var pips := "●".repeat(r) + "○".repeat(3 - r)
		var block: String = game.skills.upgrade_block(id, game.stats)
		rows[id][0].text = "%s  %s" % [Skills.DEFS[id].name, pips]
		rows[id][0].modulate = Color.WHITE if r > 0 else Color(1, 1, 1, 0.5)
		rows[id][1].disabled = block != ""
		rows[id][1].tooltip_text = "Nâng bậc" if block == "" else block

extends "res://tests/TestCase.gd"
# tests/test_album_panel.gd — W1.12: the Sổ lưu niệm (game/ui/AlbumPanel.gd).
# Six tabs on the rail, the 40 entries of the album table rendered from data
# (never hardcoded), the unseen contract (hint yes, name never), the seen
# name / place / day line, the missing-table paper state, the diary rows and
# the HUD gate that refuses to open over a dialogue / puzzle / paintball.

const AlbumPanel = preload("res://game/ui/AlbumPanel.gd")
const GameHUD = preload("res://GameHUD.gd")
const Items = preload("res://game/life/shops/Items.gd")


class FakeState:
	extends RefCounted
	var data := {}
	func get_at(path: String, fallback = null):
		var cur = data
		for key in path.split("/", false):
			if not (cur is Dictionary) or not (cur as Dictionary).has(key):
				return fallback
			cur = cur[key]
		return cur


class FakeService:
	extends RefCounted
	var state := FakeState.new()
	var today := 286 # core day: season day 16 of the first season
	var requests: Array = [] # [action, params] pairs, in order
	func day() -> int:
		return today
	func request(_action: String, _params := {}) -> Dictionary:
		requests.append([_action, _params])
		return {"ok": true}


class FakeGame:
	extends Node3D
	var audio = null
	var dragging := true # open() must clear this, like the panels' open path
	var service: FakeService = FakeService.new()
	var movement_locked := false
	var puzzle_host = null
	var paintball_gun = null


class FakePuzzle:
	extends RefCounted
	func is_open() -> bool:
		return true


class FakeGun:
	extends RefCounted
	func active() -> bool:
		return true


# The album table of R1's shape: 5 tabs, 8 entries each = 40 (1.3–1.7).
func _album() -> Dictionary:
	var tabs := [
		{"id": "ca", "name": "Cá", "order": 1, "columns": 4, "note": ""},
		{"id": "hoa", "name": "Hoa & cây", "order": 2, "columns": 4, "note": ""},
		{"id": "con_trung", "name": "Côn trùng", "order": 3, "columns": 4,
			"note": "Nhìn thấy là ghi. Không cần bắt."},
		{"id": "vat_pham_hang", "name": "Vật phẩm hang", "order": 4, "columns": 4, "note": ""},
		{"id": "tem", "name": "Tem", "order": 5, "columns": 3, "note": ""},
	]
	var items := {}
	for t in tabs:
		for i in 8:
			var id := "%s_%02d" % [str(t["id"]), i]
			items[id] = {"tab": str(t["id"]), "name": "Mục %s" % id, "desc": "Một dòng mô tả.",
				"source": "catch", "unlock": {"event": "fishing_land", "detail": "ao làng"},
				"order": (i + 1) * 10, "tier": "thuong", "hint": "ao làng", "art": ""}
	return {"version": 1, "tabs": tabs, "items": items}


func _make(data: Dictionary, seen := {}, diary := []) -> Array:
	var g := FakeGame.new()
	g.service.state.data = {"profile": {"album": seen, "diary": diary}}
	var p := AlbumPanel.new()
	p.open(g, null, data) # not in the tree: builds without pausing, like ShopPanel's tests
	return [p, g]


func _cards(p) -> Array:
	var out: Array = []
	for c in p._body.find_children("*", "Button", true, false):
		if c.get_script() == AlbumPanel.EntryCard:
			out.append(c)
	return out


func _teardown(p, g) -> void:
	p.free()
	g.free()


func test_six_tabs_in_order() -> void:
	var made := _make(_album())
	var p = made[0]
	var ids: Array[String] = []
	for d in AlbumPanel.tab_defs(p.album):
		ids.append(str(d["id"]))
	check(ids == ["ca", "hoa", "con_trung", "vat_pham_hang", "tem", "nhat_ky"],
		"the rail holds the five collection tabs then Nhật ký (got %s)" % str(ids))
	check(p._rail_buttons.size() == 6, "six rail buttons built")
	check(p.tab == 0, "opens on the first collection tab")
	_teardown(p, made[1])


func test_renders_forty_entries_across_the_five_collection_tabs() -> void:
	var made := _make(_album())
	var p = made[0]
	var total := 0
	for i in 5:
		p.show_tab(i)
		var cards := _cards(p)
		check(cards.size() == 8, "tab %d renders its 8 entries (got %d)" % [i, cards.size()])
		total += cards.size()
	check(total == 40, "40 cards across the five collection tabs (got %d)" % total)
	p.show_tab(4) # tem
	var grid: Array = p._body.find_children("*", "GridContainer", true, false)
	check(not grid.is_empty() and grid[0].columns == 3, "the stamp tab keeps its 3-column grid")
	_teardown(p, made[1])


func test_locked_entries_show_hint_but_never_the_name() -> void:
	var made := _make(_album()) # no seen state at all
	var p = made[0]
	p.show_tab(0)
	for card in _cards(p):
		var e: Dictionary = card.entry
		check((e["seen"] as Dictionary).is_empty(), "the slot is empty for %s" % str(e["id"]))
		check(card.caption_text.begins_with("Chưa gặp"), "caption says not met yet")
		check("ao làng" in card.caption_text, "caption carries the hint")
		var leaked := false
		for c in card.get_children():
			if c is Label and str((c as Label).text) == str(e["name"]):
				leaked = true
		check(not leaked, "the name is never drawn on an unseen card (%s)" % str(e["id"]))
	_teardown(p, made[1])


func test_seen_entries_show_name_place_and_season_day() -> void:
	var seen := {"ca": {"ca_00": {"day": 286, "place": "ao làng"}}}
	var made := _make(_album(), seen)
	var p = made[0]
	p.show_tab(0)
	var name_shown := ""
	var meta_shown := ""
	for card in _cards(p):
		if str(card.entry["id"]) == "ca_00":
			for c in card.get_children():
				if c is Label:
					if (c as Label).position.y < 150.0:
						name_shown = str((c as Label).text)
					else:
						meta_shown = str((c as Label).text)
	check(name_shown == "Mục ca_00", "the seen entry's name shows")
	check(meta_shown == "ao làng · ngày 16", "place and season day (core 286 -> ngày 16), got '%s'" % meta_shown)
	check(p._rail_count("ca") == "1/8", "the rail counts seen/total")
	check(p._total_text() == "1/40", "the rail foot counts the whole album")
	_teardown(p, made[1])


func test_new_today_entry_is_marked_once() -> void:
	var seen := {"ca": {
		"ca_00": {"day": 286, "place": "ao làng"}, # today (FakeService.today = 286)
		"ca_01": {"day": 280, "place": "kênh"},   # an older day
	}}
	var made := _make(_album(), seen)
	var p = made[0]
	p.show_tab(0)
	var new_count := 0
	for card in _cards(p):
		if bool(card.entry["new"]):
			new_count += 1
			check(str(card.entry["id"]) == "ca_00", "only today's entry is marked new")
	check(new_count == 1, "exactly one new-today card (got %d)" % new_count)
	_teardown(p, made[1])


func test_missing_album_table_shows_the_paper_error_state() -> void:
	# an explicit empty table: the disk file exists now (W1.11), the panel
	# must survive a checkout where it does not
	var made := _make({"version": 1, "tabs": [], "items": {}})
	var p = made[0]
	var said := false
	for c in p._body.find_children("*", "Label", true, false):
		if "Không mở được cuốn sổ." in str((c as Label).text):
			said = true
	check(said, "the page says the album cannot be opened, on paper")
	var disabled := 0
	for b in p._rail_buttons:
		if b.disabled:
			disabled += 1
	check(disabled == p._rail_buttons.size(),
		"without data the rail is disabled (got %d/%d)" % [disabled, p._rail_buttons.size()])
	check(p.tab == 0, "the panel stays on its first tab without data")
	_teardown(p, made[1])


func test_opening_fires_album_tem_sync() -> void:
	# R1 §4.2: the album's open is one of album_tem_sync's two moments — the
	# tem_khai_so stamp cannot land without it.
	var made := _make(_album())
	var g = made[1]
	check(g.service.requests.size() == 1, "opening fires exactly one request (got %d)" % g.service.requests.size())
	if not g.service.requests.is_empty():
		check(str(g.service.requests[0][0]) == "album_tem_sync", "the request is album_tem_sync")
	_teardown(made[0], g)


func test_arrow_keys_switch_tabs_and_escape_closes() -> void:
	var made := _make(_album())
	var p = made[0]
	var right := InputEventAction.new()
	right.action = "ui_right"
	right.pressed = true
	p._unhandled_input(right)
	check(p.tab == 1, "→ moves to the next tab")
	var left := InputEventAction.new()
	left.action = "ui_left"
	left.pressed = true
	p._unhandled_input(left)
	p._unhandled_input(left)
	check(p.tab == 0, "← moves back and clamps at the first tab")
	var j := InputEventKey.new()
	j.pressed = true
	j.physical_keycode = KEY_J
	p._unhandled_input(j)
	check(not p.is_open(), "J closes the album like the Sổ tay")
	p.free()
	(made[1] as Node).free()


func test_open_pauses_and_close_releases_the_pause() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var p := AlbumPanel.new()
	tree.root.add_child(p)
	await tree.process_frame # only after a frame is the node really in the tree (headless)
	var made_game := FakeGame.new()
	p.open(made_game, null, _album())
	check(tree.paused, "opening pauses the game like the Sổ tay")
	check(not made_game.dragging, "open() clears game.dragging like open_menu()")
	p.close()
	check(not tree.paused, "closing releases the pause")
	p.free()
	made_game.free()


func test_empty_diary_tab_shows_the_blank_page() -> void:
	var made := _make(_album())
	var p = made[0]
	p.show_tab(5)
	var blank := false
	for c in p._body.find_children("*", "Label", true, false):
		if "Cuốn nhật ký còn trắng." in str((c as Label).text):
			blank = true
	check(blank, "an empty diary keeps its paper state, not an error")
	_teardown(p, made[1])


func test_diary_rows_fill_templates_and_mark_the_gaps() -> void:
	var cfg := {"epoch_day": 271, "length_days": 35}
	var templates := {
		"caught_fish": {"text": "Câu được {n} con {fish}."},
		"picked_herb": {"text": "Hái được {herb} trên vách đá."},
	}
	var rows := AlbumPanel.diary_rows(
		[{"day": 275, "key": "picked_herb", "args": {"herb": "linh_chi"}},
		 {"day": 280, "key": "caught_fish", "args": {"n": 3, "fish": "ca_ro"}},
		 {"day": 279, "key": "caught_fish", "args": {"n": 1, "fish": "ca_diec"}}],
		templates, cfg, func(id: String) -> String: return AlbumPanel.name_of(id))
	check(rows.size() == 4, "line, line, one silence mark, line — got %d rows" % rows.size())
	check(str(rows[0]["kind"]) == "line" and int(rows[0]["day"]) == 280, "newest first")
	check("Câu được 3 con %s." % Items.name_of("ca_ro") == str(rows[0]["text"]), "template filled with the item's name")
	check(str(rows[1]["kind"]) == "line" and int(rows[1]["day"]) == 279, "consecutive days keep no gap marker")
	check(str(rows[2]["kind"]) == "silent" and int(rows[2]["n"]) == 3, "a 3-day gap becomes one silence mark")
	check(str(rows[3]["kind"]) == "line" and int(rows[3]["day"]) == 275, "oldest last")
	# the third big gap no longer adds silence marks: at most two a page
	var capped := AlbumPanel.diary_rows(
		[{"day": 250, "key": "picked_herb", "args": {}},
		 {"day": 270, "key": "picked_herb", "args": {}},
		 {"day": 290, "key": "picked_herb", "args": {}},
		 {"day": 310, "key": "picked_herb", "args": {}}],
		templates, cfg, func(id: String) -> String: return AlbumPanel.name_of(id))
	var silences := 0
	for r in capped:
		if str(r["kind"]) == "silent":
			silences += 1
	check(silences == 2, "silence marks are capped at two (got %d)" % silences)


func test_fill_template_types_placeholders() -> void:
	var text := AlbumPanel.fill_template("Trời {weather}. Con to nhất {kg} kg, {n} con.", {"kg": 2.4, "n": 3}, "nắng", func(id: String) -> String: return id)
	check(text == "Trời nắng. Con to nhất 2.4 kg, 3 con.", "floats keep one decimal, ints stay whole, got '%s'" % text)


func test_hud_gate_blocks_the_album_while_the_screen_is_busy() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var hud := GameHUD.new()
	tree.root.add_child(hud)
	await tree.process_frame
	hud.set_process(false)
	var g := FakeGame.new()
	hud.game = g
	tree.paused = false
	hud.open_album()
	check(hud.album_open(), "the album opens from the HUD when the screen is free")
	if hud.album_open():
		check(tree.paused, "opening from the HUD pauses the game")
		hud.album.close()
	check(not hud.album_open() and not tree.paused, "closing hands the screen back")
	g.movement_locked = true # Dialogue and the cutscenes hold this flag
	hud.open_album()
	check(not hud.album_open(), "no album over a dialogue (movement_locked)")
	g.movement_locked = false
	g.puzzle_host = FakePuzzle.new()
	hud.open_album()
	check(not hud.album_open(), "no album over a chest's mini-game")
	g.puzzle_host = null
	g.paintball_gun = FakeGun.new()
	hud.open_album()
	check(not hud.album_open(), "no album while the paint gun is out")
	g.paintball_gun = null
	tree.paused = true
	hud.open_album()
	check(not hud.album_open(), "no album over another paused panel")
	tree.paused = false
	hud.free()
	g.free()


# A SceneRebuilder that skips the world build and the frame callbacks so the
# headless probe exercises the real _ui_menu_active() without booting the game.
class MenuScene:
	extends "res://SceneRebuilder.gd"
	func _ready() -> void:
		pass
	func _process(_delta: float) -> void:
		pass
	func _physics_process(_delta: float) -> void:
		pass
	func _input(_event: InputEvent) -> void:
		pass
	func _unhandled_input(_event: InputEvent) -> void:
		pass
	func _notification(_what: int) -> void:
		pass


func test_open_album_counts_as_a_ui_menu() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var scene := MenuScene.new()
	tree.root.add_child(scene)
	var hud := GameHUD.new()
	hud.name = "HUD"
	scene.add_child(hud)
	await tree.process_frame
	hud.set_process(false)
	var g := FakeGame.new()
	hud.game = g
	tree.paused = false
	hud.open_album()
	check(hud.album_open(), "the album opens over the scene")
	check(scene._ui_menu_active(), "SceneRebuilder._ui_menu_active() sees the open album")
	if hud.album_open():
		hud.album.close()
	check(not hud.album_open() and not scene._ui_menu_active(), "closing the album frees the menu check")
	hud.free()
	g.free()
	scene.free()

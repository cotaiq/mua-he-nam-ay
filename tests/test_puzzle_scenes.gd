extends "res://tests/TestCase.gd"
# Plan 4b M4: the four chest mini-game scenes, the shared PuzzlePanel frame and
# PuzzleHost (asks the service for a chest's puzzle, shows it, sends the answer).

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const ChestActions = preload("res://game/core/actions/ChestActions.gd")
const PuzzleRules = preload("res://game/core/PuzzleRules.gd")
const NoiOngRules = preload("res://game/core/puzzles/NoiOng.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const KhoaSoScene = preload("res://game/puzzle/KhoaSoScene.gd")
const CanhNhipScene = preload("res://game/puzzle/CanhNhipScene.gd")
const ChuongDaScene = preload("res://game/puzzle/ChuongDaScene.gd")
const NoiOngScene = preload("res://game/puzzle/NoiOngScene.gd")
const PuzzlePanel = preload("res://game/puzzle/PuzzlePanel.gd")
const PuzzleHost = preload("res://game/puzzle/PuzzleHost.gd")

const TIERS := ["thuong", "tot", "hiem"]
const SEED := 4242


class FakeGame extends Node:
	var service
	var toasts: Array = []

	func _toast(message: String, _priority := false) -> void:
		toasts.append(message)


func _root() -> Node:
	return (Engine.get_main_loop() as SceneTree).root


func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	return e


func _mount(scene: Control) -> void:
	_root().add_child(scene)


func _unmount(node: Node) -> void:
	if is_instance_valid(node):
		_root().remove_child(node)
		node.free()


func _full(kind: String, tier: String, part := 0) -> Dictionary:
	return PuzzleRules.generate(kind, tier, ["ui", kind, tier, part])


func _solution(full: Dictionary):
	for k in ["_solution", "_targets", "_sequence"]:
		if full.has(k):
			return full[k]
	return null


# The scene for a kind, set up with the public puzzle; returns [scene, full, got]
# where got collects every submitted answer.
func _make(script: GDScript, kind: String, tier: String, part := 0) -> Array:
	var full := _full(kind, tier, part)
	var scene: Control = script.new()
	_mount(scene)
	scene.setup(ChestActions.public_puzzle(full))
	var got: Array = []
	scene.submitted.connect(func(a): got.append(a))
	return [scene, full, got]


# --- the four scenes: setup + demo_answer verify ---

func test_khoa_so_demo_answer_verifies() -> void:
	for tier in TIERS:
		var m := _make(KhoaSoScene, "khoa_so", tier)
		var scene: Control = m[0]
		var full: Dictionary = m[1]
		var got: Array = m[2]
		check(scene.wheel_count() == int(full.digits), "khoa_so %s: one wheel per digit" % tier)
		scene.demo_answer(_solution(full))
		check(got.size() == 1, "khoa_so %s: demo_answer submitted once" % tier)
		check(got.size() == 1 and PuzzleRules.verify(full, got[0]), "khoa_so %s: the answer verifies" % tier)
		_unmount(scene)


func test_khoa_so_keys_and_wheel() -> void:
	var m := _make(KhoaSoScene, "khoa_so", "thuong")
	var scene: Control = m[0]
	var got: Array = m[2]
	check(scene.digits_now() == [0, 0, 0], "wheels start at 0")
	scene.handle_event(_key(KEY_DOWN))
	check(scene.digits_now()[0] == 9, "down from 0 wraps to 9")
	scene.handle_event(_key(KEY_UP))
	scene.handle_event(_key(KEY_UP))
	check(scene.digits_now()[0] == 1, "up twice from 9 -> 0 -> 1")
	scene.handle_event(_key(KEY_RIGHT))
	scene.handle_event(_key(KEY_UP))
	check(scene.digits_now() == [1, 1, 0], "right selects the next wheel")
	scene.handle_event(_key(KEY_LEFT))
	scene.handle_event(_key(KEY_LEFT))
	check(scene.selected() == 0, "left stops at the first wheel")
	scene.handle_event(_key(KEY_ENTER))
	check(got.size() == 1 and got[0] == [1, 1, 0], "Enter submits the digits")
	_unmount(scene)


func test_khoa_so_lists_clues_not_code() -> void:
	var m := _make(KhoaSoScene, "khoa_so", "tot")
	var scene: Control = m[0]
	var full: Dictionary = m[1]
	var text := ""
	for l in scene.find_children("*", "Label", true, false):
		text += (l as Label).text + "\n"
	check("Manh mối ở trong phòng" in text, "the scene says the clues are in the room")
	check(str(full.clues[0].text) in text, "a clue wording is listed")
	_unmount(scene)


func test_khoa_so_explains_the_roman_numerals() -> void:
	# plan 4b I2: the list is shuffled and holds a decoy; the wheel order is on the walls
	var m := _make(KhoaSoScene, "khoa_so", "tot")
	var scene: Control = m[0]
	var note := scene.find_child("OrderNote", true, false) as Label
	check(note != null, "an order note is shown")
	if note != null:
		check("La Mã" in note.text and "bánh thứ mấy" in note.text, "it says the numerals give the wheel (%s)" % note.text)
		check("manh mối giả" in note.text, "and that a group without a numeral is a decoy")
	_unmount(scene)


func test_canh_nhip_demo_answer_verifies() -> void:
	for tier in TIERS:
		var m := _make(CanhNhipScene, "canh_nhip", tier)
		var scene: Control = m[0]
		var full: Dictionary = m[1]
		var got: Array = m[2]
		scene.demo_answer(_solution(full))
		check(got.size() == 1, "canh_nhip %s: submitted once" % tier)
		check(got.size() == 1 and PuzzleRules.verify(full, got[0]), "canh_nhip %s: the answer verifies" % tier)
		_unmount(scene)


func test_canh_nhip_wrong_stop_retries_the_pin() -> void:
	var m := _make(CanhNhipScene, "canh_nhip", "thuong")
	var scene: Control = m[0]
	var full: Dictionary = m[1]
	var got: Array = m[2]
	var marks: Array = full.marks
	var w: float = full.window
	# a stop well outside the gold: nothing is sent, the pin stays
	var bad: float = float(marks[0]) + w * 3.0
	if bad > 0.95:
		bad = float(marks[0]) - w * 3.0
	scene.set_needle(bad)
	scene.stop()
	check(got.is_empty() and scene.pin_index() == 0, "a miss neither submits nor advances")
	check(scene.shake_time() > 0.0, "a miss shakes the bar")
	scene.set_needle(float(marks[0]) + w * 0.5)
	scene.stop()
	check(scene.pin_index() == 1 and got.is_empty(), "a hit advances to the next pin")
	check(scene.stops().size() == 1, "one stop is kept")
	_unmount(scene)


func test_canh_nhip_needle_bounces() -> void:
	var m := _make(CanhNhipScene, "canh_nhip", "hiem")
	var scene: Control = m[0]
	var full: Dictionary = m[1]
	scene.set_needle(0.98)
	scene.advance(0.5)
	check(scene.needle() >= 0.0 and scene.needle() <= 1.0, "the needle stays on the bar")
	var was: float = scene.needle()
	scene.advance(0.05)
	check(scene.needle() < was, "after the end it runs back (speed %s)" % full.speed)
	_unmount(scene)


func test_canh_nhip_space_and_esc() -> void:
	var m := _make(CanhNhipScene, "canh_nhip", "thuong")
	var scene: Control = m[0]
	var full: Dictionary = m[1]
	var n_cancel: Array = [0]
	scene.cancelled.connect(func(): n_cancel[0] += 1)
	scene.set_needle(float(full.marks[0]))
	scene.handle_event(_key(KEY_SPACE))
	check(scene.pin_index() == 1, "Space stops the needle")
	scene.handle_event(_key(KEY_ESCAPE))
	check(n_cancel[0] == 1, "Esc cancels")
	_unmount(scene)


func test_chuong_da_demo_answer_verifies() -> void:
	for tier in TIERS:
		var m := _make(ChuongDaScene, "chuong_da", tier)
		var scene: Control = m[0]
		var full: Dictionary = m[1]
		var got: Array = m[2]
		check(scene.bell_count() == int(full.bells), "chuong_da %s: one button per bell" % tier)
		scene.demo_answer(_solution(full))
		check(got.size() == 1, "chuong_da %s: submitted once" % tier)
		check(got.size() == 1 and PuzzleRules.verify(full, got[0]), "chuong_da %s: the answer verifies" % tier)
		_unmount(scene)


func test_chuong_da_wrong_bell_replays() -> void:
	var m := _make(ChuongDaScene, "chuong_da", "thuong")
	var scene: Control = m[0]
	var full: Dictionary = m[1]
	var got: Array = m[2]
	var seq: Array = full._sequence
	check(scene.mode() == "listen", "the sequence plays first")
	scene.press(0)
	check(scene.entered().is_empty(), "bells are silent while listening")
	scene.skip_listen()
	check(scene.mode() == "repeat", "then the player repeats")
	var wrong: int = (int(seq[0]) + 1) % int(full.bells)
	scene.press(wrong)
	check(got.is_empty(), "a wrong bell is not sent")
	check(scene.mode() == "listen" and scene.entered().is_empty(), "a wrong bell starts the sequence again")
	scene.skip_listen()
	scene.press(int(seq[0]))
	check(scene.entered() == [seq[0]], "a right bell is kept")
	_unmount(scene)


func test_chuong_da_sequence_timing() -> void:
	var m := _make(ChuongDaScene, "chuong_da", "thuong")
	var scene: Control = m[0]
	var full: Dictionary = m[1]
	var lit_order: Array = []
	# run the listen phase in 0.05 s steps and note every bell that lights up
	var last := -1
	for i in 2000:
		scene.advance(0.05)
		var lit: int = scene.lit_bell()
		if lit != last and lit >= 0:
			lit_order.append(lit)
		last = lit
		if scene.mode() == "repeat":
			break
	check(scene.mode() == "repeat", "the sequence ends and hands over")
	check(lit_order == full._sequence, "the bells light in the sequence order: %s vs %s" % [str(lit_order), str(full._sequence)])
	check(is_equal_approx(scene.note_seconds(), 0.6), "0.6 s a note")
	_unmount(scene)


func test_noi_ong_demo_answer_and_water() -> void:
	for tier in TIERS:
		for part in 3:
			var m := _make(NoiOngScene, "noi_ong", tier, part)
			var scene: Control = m[0]
			var full: Dictionary = m[1]
			var got: Array = m[2]
			var n: int = full.size
			check(not scene.is_wet(int(full.dst), n - 1), "noi_ong %s/%d: the destination is dry at the start" % [tier, part])
			check(not scene.connected(), "noi_ong %s/%d: not connected at the start" % [tier, part])
			scene.demo_answer(_solution(full))
			check(got.size() == 1 and PuzzleRules.verify(full, got[0]), "noi_ong %s/%d: the answer verifies" % [tier, part])
			check(scene.is_wet(int(full.dst), n - 1), "noi_ong %s/%d: the destination cell is filled with water" % [tier, part])
			check(scene.connected(), "noi_ong %s/%d: connected" % [tier, part])
			_unmount(scene)


func _l_puzzle() -> Dictionary:
	# 2x2: source west of (0,0), destination east of (1,1). The path is
	# (0,0) L S|W  ->  (1,0) L N|E  ->  (1,1) I W|E.  (0,0) starts at rot 1 (E|S):
	# one clockwise turn makes it S|W.
	return {"kind": "noi_ong", "tier": "thuong", "size": 2, "src": 0, "dst": 1,
		"grid": [{"shape": "L", "rot": 1}, {"shape": "-", "rot": 0}, {"shape": "L", "rot": 0}, {"shape": "I", "rot": 1}]}


func test_noi_ong_click_rotates_clockwise() -> void:
	var puzzle := _l_puzzle()
	var scene: Control = NoiOngScene.new()
	_mount(scene)
	scene.setup(puzzle)
	var got: Array = []
	scene.submitted.connect(func(a): got.append(a))
	var s: int = NoiOngRules.S
	var w: int = NoiOngRules.W
	check(scene.mask_at(0) == (NoiOngRules.E | s), "cell 0 starts as E|S")
	check(not scene.connected(), "not connected before the click")
	scene.click_cell(0, MOUSE_BUTTON_LEFT)
	check(scene.mask_at(0) == (s | w), "one click turns E|S into S|W (clockwise)")
	check(scene.connected(), "the water now runs through")
	check(scene.is_wet(1, 1), "and reaches the last cell")
	scene.open_valve()
	check(got.size() == 1 and got[0] == [1, 0, 0, 0], "the valve sends the turn counts")
	check(PuzzleRules.verify(puzzle, got[0]), "PuzzleRules.verify accepts the UI answer")
	check(not PuzzleRules.verify(puzzle, [0, 0, 0, 0]), "and rejects no turn")
	# an anticlockwise turn (right click) undoes it
	scene.click_cell(0, MOUSE_BUTTON_RIGHT)
	check(scene.mask_at(0) == (NoiOngRules.E | s), "right click turns back")
	_unmount(scene)


func test_noi_ong_water_is_the_rules_wet_cells() -> void:
	# the cells the scene paints wet are exactly NoiOng.wet_cells for the same turns,
	# and connected() is "destination wet with its east port open"
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for round in 40:
		var full := _full("noi_ong", TIERS[round % 3], round)
		var public := ChestActions.public_puzzle(full)
		var scene: Control = NoiOngScene.new()
		_mount(scene)
		scene.setup(public)
		var n: int = full.size
		for k in rng.randi_range(0, 3 * n * n):
			scene.click_cell(rng.randi_range(0, n * n - 1), MOUSE_BUTTON_LEFT)
		var want: Array = NoiOngRules.wet_cells(public, scene.turns_now())
		var got: Array = []
		for i in n * n:
			if scene.is_wet(i / n, i % n):
				got.append(i)
		check(got == want, "round %d: scene wet %s vs rules %s" % [round, str(got), str(want)])
		var idx: int = int(full.dst) * n + n - 1
		var flows: bool = (idx in want) and (scene.mask_at(idx) & NoiOngRules.E) != 0
		check(scene.connected() == flows, "round %d: connected() == destination wet + east port" % round)
		check(NoiOngRules._flows(scene.masks_now(), n, int(full.src), int(full.dst)) == flows, "round %d: _flows built on wet_cells" % round)
		_unmount(scene)
	# a known small case
	var p := _l_puzzle()
	check(NoiOngRules.wet_cells(p, [0, 0, 0, 0]).is_empty(), "no water before the turn (E|S has no west port)")
	check(NoiOngRules.wet_cells(p, [1, 0, 0, 0]) == [0, 2, 3], "after the turn the water runs 0 -> 2 -> 3")


func test_noi_ong_keyboard() -> void:
	var puzzle := _l_puzzle()
	var scene: Control = NoiOngScene.new()
	_mount(scene)
	scene.setup(puzzle)
	var got: Array = []
	scene.submitted.connect(func(a): got.append(a))
	check(scene.cursor() == 0, "the cursor starts on the first cell")
	scene.handle_event(_key(KEY_SPACE))
	check(scene.connected(), "Space turns the cursor cell")
	scene.handle_event(_key(KEY_RIGHT))
	check(scene.cursor() == 1, "right moves the cursor")
	scene.handle_event(_key(KEY_DOWN))
	check(scene.cursor() == 3, "down moves a row")
	scene.handle_event(_key(KEY_ENTER))
	check(got.size() == 1, "Enter opens the valve")
	_unmount(scene)


func test_every_scene_esc_cancels() -> void:
	for pair in [["khoa_so", KhoaSoScene], ["canh_nhip", CanhNhipScene], ["chuong_da", ChuongDaScene], ["noi_ong", NoiOngScene]]:
		var m := _make(pair[1], pair[0], "thuong")
		var scene: Control = m[0]
		var n_cancel: Array = [0]
		scene.cancelled.connect(func(): n_cancel[0] += 1)
		scene.handle_event(_key(KEY_ESCAPE))
		check(n_cancel[0] == 1, "%s: Esc emits cancelled" % pair[0])
		_unmount(scene)


# --- PuzzlePanel ---

# The tests run inside SceneTree._initialize, before the tree runs: a node added
# to the root is not "inside the tree" yet, so _ready / _exit_tree never fire.
# The panel tests call them by hand; the pausing itself is the real thing.
func test_panel_pauses_and_always_unpauses() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	tree.paused = false
	var panel: Control = PuzzlePanel.new()
	panel.setup("Khóa số xoay", "hiem", "Gợi ý")
	_root().add_child(panel)
	panel._ready()
	check(tree.paused, "the open panel pauses the game")
	check(panel.process_mode == Node.PROCESS_MODE_ALWAYS, "and keeps running while paused")
	var content := Control.new()
	panel.set_content(content)
	panel.set_status("Thử lại", "warn")
	check(panel.status_text() == "Thử lại", "status line")
	panel._exit_tree()
	check(not tree.paused, "leaving the tree unpauses")
	panel.free()
	# close() unpauses too, and twice is harmless
	var p2: Control = PuzzlePanel.new()
	p2.setup("Chuông đá", "thuong", "")
	_root().add_child(p2)
	p2._ready()
	check(tree.paused, "second panel pauses")
	p2.close()
	p2.close()
	check(not tree.paused, "close() unpauses")
	# a panel that never opened must not unpause a game somebody else paused
	tree.paused = true
	var p3: Control = PuzzlePanel.new()
	p3.setup("x", "tot", "")
	p3._exit_tree()
	check(tree.paused, "an unopened panel leaves the pause alone")
	tree.paused = false
	p3.free()
	_unmount(p2)


func test_panel_cancel_button_and_tier_name() -> void:
	var panel: Control = PuzzlePanel.new()
	panel.setup("Nối ống dẫn nước", "hiem", "")
	_root().add_child(panel)
	panel._ready()
	var n: Array = [0]
	panel.cancelled.connect(func(): n[0] += 1)
	panel.give_up()
	check(n[0] == 1, "the Bỏ button cancels")
	check(panel.tier_label_text() == "Hiếm", "tier shown in words")
	panel._exit_tree()
	_unmount(panel)
	(Engine.get_main_loop() as SceneTree).paused = false


# --- PuzzleHost with a real LocalService + ChestActions ---

func _host_env() -> Array:
	var svc = LocalService.new().setup(CoreState.new(), Inventory.new())
	svc.state.set_at("profile/seed", SEED)
	svc.today = func() -> int: return 7
	var clock: Array = [1000000]
	svc.now = func() -> int: return clock[0]
	ChestActions.register(svc)
	var game := FakeGame.new()
	game.service = svc
	_root().add_child(game)
	var host: Node = PuzzleHost.new()
	_root().add_child(host)
	return [svc, game, host, clock]


func _host_free(env: Array) -> void:
	(Engine.get_main_loop() as SceneTree).paused = false
	_unmount(env[2])
	_unmount(env[1])


# Opens chest `id` and starts the panel's _ready by hand (see the note above the
# panel tests), so the pause is real.
func _open_paused(host, game, id: String) -> void:
	await host.open(game, id)
	if host.is_open():
		host.panel()._ready()


func _paused() -> bool:
	return (Engine.get_main_loop() as SceneTree).paused


func _c1_full(attempt := 0) -> Dictionary:
	# c1 is {"puzzle": "chuong_da", "tier": "thuong"} in chests.json
	return PuzzleRules.generate("chuong_da", "thuong", [SEED, "c1", attempt])


func test_host_right_answer_opens() -> void:
	var env := _host_env()
	var svc = env[0]
	var game = env[1]
	var host = env[2]
	var opened: Array = []
	host.opened.connect(func(id): opened.append(id))
	await host.open(game, "c1")
	check(host.is_open(), "the host shows the puzzle")
	host.panel()._ready() # the test tree is not running: see the note above test_panel_pauses...
	check((Engine.get_main_loop() as SceneTree).paused, "the game is paused")
	var scene = host.scene()
	check(scene != null and scene.get_script() == ChuongDaScene, "chuong_da chest -> ChuongDaScene")
	scene.demo_answer(_c1_full()._sequence)
	check(opened == ["c1"], "opened(c1) after the right answer")
	check(not host.is_open(), "the panel is closed")
	check(not (Engine.get_main_loop() as SceneTree).paused, "the game is running again")
	check(ChestActions.chest_state(svc, "c1").opened, "the service marks the chest opened")
	_host_free(env)


func test_host_wrong_answer_locks_and_toasts() -> void:
	var env := _host_env()
	var svc = env[0]
	var game = env[1]
	var host = env[2]
	var opened: Array = []
	host.opened.connect(func(id): opened.append(id))
	await _open_paused(host, game, "c1")
	check(_paused(), "the game is paused while the puzzle is up")
	var seq: Array = _c1_full()._sequence
	# a complete but wrong answer: the scene itself only sends full sequences, so
	# send one straight from the scene's signal
	var bad: Array = seq.duplicate()
	bad[0] = (int(bad[0]) + 1) % 4
	host.scene().submitted.emit(bad)
	check(opened.is_empty(), "no opened signal")
	check(not host.is_open(), "the panel closes after a wrong answer")
	check(not _paused(), "and the game runs again")
	check("Sai rồi! Hòm khóa lại 60 giây." in game.toasts, "toast: %s" % str(game.toasts))
	check(ChestActions.chest_state(svc, "c1").attempt == 1, "the attempt counter moved")
	# and opening again is refused with the wait
	await host.open(game, "c1")
	check(not host.is_open(), "a locked chest shows no puzzle")
	var last: String = game.toasts[-1] if not game.toasts.is_empty() else ""
	check(last.begins_with("Hòm đang khóa, chờ ") and last.ends_with(" giây"), "locked toast: %s" % last)
	check(not (Engine.get_main_loop() as SceneTree).paused, "still unpaused")
	_host_free(env)


func test_host_cancel_is_free() -> void:
	var env := _host_env()
	var svc = env[0]
	var game = env[1]
	var host = env[2]
	await _open_paused(host, game, "c1")
	check(_paused(), "paused while open")
	host.scene().cancelled.emit()
	check(not host.is_open(), "cancelled closes")
	check(not _paused(), "and unpauses")
	check(ChestActions.chest_state(svc, "c1").attempt == 0, "no penalty")
	check(game.toasts.is_empty(), "no toast")
	# the same chest can be tried again at once
	await _open_paused(host, game, "c1")
	check(host.is_open() and _paused(), "reopens")
	# the panel's Bỏ button
	host.panel().give_up()
	check(not host.is_open() and not _paused(), "the Bỏ button closes and unpauses")
	# host.close() with the panel open
	await _open_paused(host, game, "c1")
	check(_paused(), "paused again")
	host.close()
	check(not host.is_open() and not _paused(), "host.close() unpauses")
	# the host leaving the tree closes an open panel
	await _open_paused(host, game, "c1")
	host._exit_tree()
	check(not host.is_open() and not _paused(), "the host's _exit_tree unpauses")
	_host_free(env)


func test_host_opened_chest_is_refused() -> void:
	var env := _host_env()
	var game = env[1]
	var host = env[2]
	await host.open(game, "c1")
	host.scene().demo_answer(_c1_full()._sequence)
	game.toasts.clear()
	await host.open(game, "c1")
	check(not host.is_open(), "an opened chest shows no puzzle")
	check(game.toasts == ["Hòm đã mở rồi."], "opened toast: %s" % str(game.toasts))
	_host_free(env)


func test_host_shows_a_kind_hint_for_every_chest() -> void:
	# plan 4b I1: the elder's "how" for each puzzle is one line in the panel
	var env := _host_env()
	var game = env[1]
	var host = env[2]
	var seen := {}
	for id in ["c1", "c2", "c3", "c4", "c5"]:
		await host.open(game, id)
		check(host.is_open(), "%s opens" % id)
		if host.is_open():
			var hint: String = host.panel()._hint
			check(hint != "" and hint.length() < 220, "%s has a short hint (%s)" % [id, hint])
			check(host.panel()._hint_label.visible, "and it is shown")
			seen[hint] = true
		host.close()
	check(seen.size() == 4, "one hint per puzzle kind (%d)" % seen.size())
	for kind in PuzzleHost.HINTS:
		check(str(PuzzleHost.HINTS[kind]) != "", "%s: a hint" % kind)
	_host_free(env)


func test_host_every_kind_gets_its_scene() -> void:
	var env := _host_env()
	var game = env[1]
	var host = env[2]
	var want := {"c1": ChuongDaScene, "c2": KhoaSoScene, "c3": NoiOngScene, "c4": CanhNhipScene, "c5": NoiOngScene}
	for id in want:
		await host.open(game, id)
		check(host.is_open() and host.scene().get_script() == want[id], "%s -> its scene" % id)
		host.close()
	await host.open(game, "no_such_chest")
	check(not host.is_open(), "an unknown chest opens nothing")
	_host_free(env)

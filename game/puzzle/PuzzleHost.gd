extends Node
# game/puzzle/PuzzleHost.gd: opens a cave chest's mini-game (plan 4b M4). It asks
# the service for the chest's puzzle (chest_puzzle), shows it in a PuzzlePanel
# with the scene for the puzzle's kind, pauses the game while it is up, and
# sends the answer (chest_try). Right: the panel closes and `opened(chest_id)`
# is emitted (the loot events come through the service as usual). Wrong: a
# toast, the panel closes and the chest stays locked (the service wrote the
# lock). Esc or "Bỏ": the panel closes, no penalty.
#
# open() is a coroutine (it awaits the service): call it with `await`, or start
# it from a signal handler. M5 creates the host in the scene.

const Ui = preload("res://game/puzzle/PuzzleUi.gd")
const PuzzlePanel = preload("res://game/puzzle/PuzzlePanel.gd")

signal opened(chest_id: String)
signal closed(chest_id: String)

const SCENES := {
	"khoa_so": preload("res://game/puzzle/KhoaSoScene.gd"),
	"canh_nhip": preload("res://game/puzzle/CanhNhipScene.gd"),
	"chuong_da": preload("res://game/puzzle/ChuongDaScene.gd"),
	"noi_ong": preload("res://game/puzzle/NoiOngScene.gd"),
}
const KIND_NAMES := {
	"khoa_so": "Khóa số xoay",
	"canh_nhip": "Khóa ổ canh nhịp",
	"chuong_da": "Chuông đá nhớ nhịp",
	"noi_ong": "Nối ống dẫn nước",
}
# One kind line per puzzle (plan 4b I1): how the lock is opened, in a child's
# words. The elder says the same things over three asks (hints.json, hom_bau).
const HINTS := {
	"khoa_so": "Ông trưởng thôn bảo: đứng giữa phòng, đếm cho kỹ. Số La Mã khắc cạnh mỗi nhóm cho biết bánh thứ mấy.",
	"canh_nhip": "Ông trưởng thôn bảo: cứ bình tĩnh, bấm khi kim nằm trong vạch vàng. Hụt thì làm lại chốt đó, không mất gì.",
	"chuong_da": "Ông trưởng thôn bảo: nghe chuông kêu lần lượt rồi bấm lại đúng thứ tự. Quên thì bấm R nghe lại.",
	"noi_ong": "Ông trưởng thôn bảo: xoay ống cho nước chảy liền một đường từ nguồn sang van, rồi mới mở van.",
}

var game
var chest_id := ""
var _panel: Control
var _scene: Control
var _busy := false
var _opening := false


func is_open() -> bool:
	return _panel != null and is_instance_valid(_panel)


func scene() -> Control:
	return _scene if is_open() else null


func panel() -> Control:
	return _panel if is_open() else null


func open(g, id: String) -> void:
	if is_open() or _opening:
		return
	_opening = true
	game = g
	chest_id = id
	var service = game.get("service") if game != null else null
	if service == null:
		_opening = false
		return
	var r: Dictionary = await service.request("chest_puzzle", {"id": id})
	_opening = false
	if not r.get("ok", false):
		_refused(r)
		return
	var puzzle: Dictionary = r.get("puzzle", {})
	var kind := str(puzzle.get("kind", ""))
	if not SCENES.has(kind):
		_toast("Không mở được hòm này.")
		return
	_show(kind, puzzle)


func _refused(r: Dictionary) -> void:
	match str(r.get("error", "")):
		"locked":
			_toast("Hòm đang khóa, chờ %d giây" % int(r.get("wait", 0)))
		"opened":
			_toast("Hòm đã mở rồi.")
		_:
			_toast("Không mở được hòm này.")


func _show(kind: String, puzzle: Dictionary) -> void:
	_panel = PuzzlePanel.new()
	_panel.setup(KIND_NAMES.get(kind, "Hòm khóa"), str(puzzle.get("tier", "thuong")), str(HINTS.get(kind, "")))
	_scene = SCENES[kind].new()
	_scene.setup(puzzle)
	_panel.set_content(_scene)
	_scene.submitted.connect(_on_submitted)
	_scene.cancelled.connect(close)
	_panel.cancelled.connect(close)
	var hud = game.get_node_or_null("HUD") if game != null and game.has_method("get_node_or_null") else null
	if hud != null and "root" in hud and hud.root != null:
		hud.root.add_child(_panel)
	elif game is Node:
		(game as Node).add_child(_panel)
	else:
		add_child(_panel)
	if game != null and "dragging" in game:
		game.dragging = false


func _on_submitted(answer) -> void:
	if _busy or not is_open():
		return
	_busy = true
	var id := chest_id
	var r: Dictionary = await game.service.request("chest_try", {"id": id, "answer": answer})
	_busy = false
	if r.get("ok", false):
		close()
		opened.emit(id)
		return
	match str(r.get("error", "")):
		"wrong":
			_toast("Sai rồi! Hòm khóa lại %d giây." % int(r.get("wait", 60)))
		"locked":
			_toast("Hòm đang khóa, chờ %d giây" % int(r.get("wait", 0)))
		"opened":
			_toast("Hòm đã mở rồi.")
		_:
			_toast("Không mở được hòm này.")
	close()


# Closes the panel (unpauses); safe to call when nothing is open.
func close() -> void:
	if _panel != null and is_instance_valid(_panel):
		var p := _panel
		_panel = null
		_scene = null
		p.close()
		closed.emit(chest_id)
	else:
		_panel = null
		_scene = null


func _toast(message: String) -> void:
	if game != null and game.has_method("_toast"):
		game._toast(message)


func _exit_tree() -> void:
	close()

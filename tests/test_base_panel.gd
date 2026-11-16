extends "res://tests/TestCase.gd"
# tests/test_base_panel.gd — R2-G3: the Sổ căn cứ (game/ui/BasePanel.gd).
# The panel is data-driven from base.json/crafts.json (nothing hardcoded), the
# xu only leaves after the ConfirmSheet (AC-11.1), the tabs gate on the saved
# level (AC-12.1 / AC-13.1), the level chip re-reads state (AC-11.5) and the
# level names come from the erratum's data (41f9342).

const BasePanel = preload("res://game/ui/BasePanel.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")
const CraftRules = preload("res://game/core/CraftRules.gd")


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
	var requests: Array = [] # [action, params] in order
	var responses: Array = [] # scripted replies, consumed in order
	func request(action: String, params := {}) -> Dictionary:
		requests.append([action, params])
		# a successful base_upgrade is "applied" the way the real service
		# would: the panel must redraw from state, not from its own guess
		if action == "base_upgrade" and responses.is_empty():
			var next := BaseRules.level_of(state.get_at(BaseRules.PATH, null)) + 1
			state.data["profile"]["base"] = {"level": next, "built_day": 1}
		if not responses.is_empty():
			var r: Dictionary = responses.pop_front()
			if action == "base_upgrade" and bool(r.get("ok", false)):
				var next := BaseRules.level_of(state.get_at(BaseRules.PATH, null)) + 1
				state.data["profile"]["base"] = {"level": next, "built_day": 1}
			return r
		return {"ok": true}


class FakeGame:
	extends Node
	var audio = null
	var dragging := true
	var service: FakeService = FakeService.new()


# Enough xu and materials for level `n` (read from the table, never hardcoded).
func _afford(g: FakeGame, n: int) -> void:
	var c: Dictionary = BaseRules.cost(n)
	g.service.state.data["profile"]["xu"] = int(c.xu)
	for id in c.materials:
		g.service.state.data["profile"]["materials"][str(id)] = int(c.materials[id])


func _make(state := {}, responses := []) -> Array:
	var g := FakeGame.new()
	if state is Dictionary and not (state as Dictionary).is_empty():
		g.service.state.data = state
	var p := BasePanel.new()
	for r in responses:
		g.service.responses.append(r)
	p.open(g, null) # not in the tree: builds without pausing, like the album's tests
	return [p, g]


func _texts(node: Node, out: Array = []) -> Array:
	for c in node.get_children():
		var t := ""
		if c is Label:
			t = str((c as Label).text)
		elif c is Button:
			t = str((c as Button).text)
		if t != "":
			out.append(t)
		_texts(c, out)
	return out


func _buttons(node: Node, out: Array = []) -> Array:
	for c in node.get_children():
		if c is Button:
			out.append(c)
		_buttons(c, out)
	return out


func _free(p, g) -> void:
	p.free()
	g.free()


# --- tabs gate on the saved level (UI-UX-R2 §2's table) ---------------------

func test_tab_gates_follow_the_level() -> void:
	check(BasePanel.unlocked_tabs(0) == ["nang_cap"], "level 0 unlocks only Nâng cấp")
	check("xuong" in BasePanel.unlocked_tabs(2), "level 2 unlocks the workshop")
	check("trung_bay" in BasePanel.unlocked_tabs(3), "level 3 unlocks the display tab")
	var t := _make({"profile": {"base": {"level": 0}}})
	var p = t[0]
	p.show_tab(1)
	var texts: Array = _texts(p._page)
	check(texts.any(func(s): return s.contains("Cần căn cứ cấp 2")), "the workshop tab locks at level 0 with its reason (%s)" % str(texts))
	p.show_tab(2)
	texts = _texts(p._page)
	check(texts.any(func(s): return s.contains("Cần căn cứ cấp 3")), "the display tab locks with its reason")
	_free(p, t[1])


# --- the upgrade tab draws from the data tables ------------------------------

func test_upgrade_tab_reads_base_json() -> void:
	var t := _make({"profile": {"base": {"level": 0}, "materials": {}}})
	var p = t[0]
	var c: Dictionary = BaseRules.cost(1)
	var texts: Array = _texts(p._page)
	check(texts.any(func(s): return s == "Lên cấp 1 — %d xu" % int(c.xu)), "the pill shows level 1's own price from base.json")
	for id in c.materials:
		check(texts.any(func(s): return s.contains("đang có 0 / cần %d" % int(c.materials[id]))), "material %s shows the table's need" % str(id))
	check(texts.any(func(s): return s.contains(BasePanel.material_name(str(c.materials.keys()[0])))), "the material's name comes from materials.json")
	_free(p, t[1])


func test_short_material_mutes_with_reason() -> void:
	var state := {"profile": {"base": {"level": 0}}}
	var c: Dictionary = BaseRules.cost(1)
	var first := str(c.materials.keys()[0])
	state.profile.materials = {first: int(c.materials[first]) - 1}
	var t := _make(state)
	var p = t[0]
	var texts: Array = _texts(p._page)
	check(texts.any(func(s): return s.contains("thiếu 1")), "the short row names how many are missing")
	check(texts.any(func(s): return s.contains("Còn thiếu")), "the button's reason sits right below it")
	var up: Button = null
	for b in _buttons(p):
		if str((b as Button).text).begins_with("Nâng cấp —"):
			up = b
	check(up != null and up.disabled, "the upgrade button is muted while short")
	check((t[1] as FakeGame).service.requests.is_empty(), "opening and being short sent no request")
	_free(p, t[1])


# AC-11.1: the service is only asked after the sheet's own "Nâng cấp".
func test_confirm_sheet_gates_the_request() -> void:
	var t := _make({"profile": {"base": {"level": 0}, "materials": {}}})
	var g: FakeGame = t[1]
	_afford(g, 1)
	var p: BasePanel = t[0]
	p.show_tab(0) # re-read now that the state can pay
	var up: Button = null
	for b in _buttons(p):
		if str((b as Button).text).begins_with("Nâng cấp —") and not (b as Button).disabled:
			up = b
	check(up != null, "the upgrade button is pressable when the state can pay")
	up.pressed.emit()
	check(g.service.requests.is_empty(), "pressing the tab's button alone asks nothing yet")
	var sheet_ok: Button = null
	for b in _buttons(p._confirm_layer):
		if str((b as Button).text) == "Nâng cấp":
			sheet_ok = b
	check(sheet_ok != null, "the ConfirmSheet shows the real action")
	sheet_ok.pressed.emit()
	check(g.service.requests.size() == 1, "exactly one request left the panel")
	check(str(g.service.requests[0][0]) == "base_upgrade", "it is base_upgrade")
	check((g.service.requests[0][1] as Dictionary).is_empty(), "it carries no params (AR2: base_upgrade {})")
	_free(p, g)


func test_success_redraws_from_state() -> void:
	var t := _make({"profile": {"base": {"level": 0}, "materials": {}}})
	var g: FakeGame = t[1]
	_afford(g, 1)
	var p: BasePanel = t[0]
	p.show_tab(0)
	var up: Button = null
	for b in _buttons(p):
		if str((b as Button).text).begins_with("Nâng cấp —") and not (b as Button).disabled:
			up = b
	up.pressed.emit()
	for b in _buttons(p._confirm_layer):
		if str((b as Button).text) == "Nâng cấp":
			(b as Button).pressed.emit()
	check(int(BaseRules.level_of(g.service.state.get_at(BaseRules.PATH, null))) == 1, "the (fake) service applied the level")
	check(p.level == 1, "the panel re-read the level from state")
	check(str(p._level_chip.text) == "cấp 1/5", "the chip shows the new level (got %s)" % p._level_chip.text)
	check(str(p._caption.text).contains("cấp 1"), "the caption confirms the new level")
	_free(p, g)


func test_max_level_is_complete_not_disabled() -> void:
	var t := _make({"profile": {"base": {"level": 5}}})
	var p = t[0]
	var texts: Array = _texts(p._page)
	check(texts.any(func(s): return s.contains("Đã đủ đẹp")), "level 5 shows the completion line")
	check(not texts.any(func(s): return s.contains("Lên cấp")), "no next price is invented at the top")
	var up := false
	for b in _buttons(p):
		up = up or str((b as Button).text).begins_with("Nâng cấp —")
	check(not up, "no upgrade button at level 5")
	_free(p, t[1])


# AC-11.5 on the panel side + the erratum's names (data, never code).
func test_level_and_name_come_from_state_and_data() -> void:
	var t := _make({"profile": {"base": {"level": 3}}})
	var p = t[0]
	check(str(p._level_chip.text) == "cấp 3/5", "the chip reads the saved level (got %s)" % p._level_chip.text)
	var texts: Array = _texts(p._page)
	check(texts.any(func(s): return s.contains("Nhà sàn")), "the title carries base.json's erratum name for level 3")
	check(not texts.any(func(s): return s.contains("cá sàn")), "the old mistaken name is gone")
	_free(p, t[1])
	var t2 := _make({"profile": {"base": {"level": 2}}})
	var p2 = t2[0]
	var texts2: Array = _texts(p2._page)
	check(texts2.any(func(s): return s.contains("Chòi câu cá")), "level 2 shows its erratum name")
	_free(p2, t2[1])


# --- the workshop tab sends base_craft and survives a refusal ---------------

func test_craft_tab_lists_data_and_sends_the_id() -> void:
	var t := _make({"profile": {"base": {"level": 2}, "materials": {}}, },
			[{"ok": false, "error": "no_materials", "missing": ["tre"]}])
	var g: FakeGame = t[1]
	var p: BasePanel = t[0]
	p.show_tab(1)
	var craft_buttons: Array = []
	for b in _buttons(p._page):
		if str((b as Button).text) == "Chế":
			craft_buttons.append(b)
	var n_valid := 0
	for id in CraftRules.recipes():
		var d: Dictionary = CraftRules.recipes()[id]
		if not CraftRules.materials_of(d).is_empty() and CraftRules.result_of(d) != "":
			n_valid += 1
	check(craft_buttons.size() == n_valid, "every valid recipe of crafts.json gets a row (%d vs %d)" % [craft_buttons.size(), n_valid])
	check(craft_buttons.size() > 0, "crafts.json has recipes to show")
	(craft_buttons[0] as Button).pressed.emit()
	check(g.service.requests.size() == 1, "pressing Chế sends exactly one request")
	check(str(g.service.requests[0][0]) == "base_craft", "it is base_craft")
	check(str((g.service.requests[0][1] as Dictionary).get("id", "")) != "", "it carries the recipe's own id")
	check(str(p._caption.text).contains("Không đủ"), "the refusal is said in plain words (got %s)" % p._caption.text)
	_free(p, g)


# Every level's silhouette differs: the shape table adds blocks strictly
# (AC-11.2's "đổi hình khối nhìn thấy được").
func test_silhouettes_differ_per_level() -> void:
	var counts := []
	for l in 6:
		counts.append(BasePanel.silhouette(l).size())
	for i in counts.size():
		for j in range(i + 1, counts.size()):
			check(int(counts[i]) != int(counts[j]), "levels %d and %d have different silhouettes" % [i, j])

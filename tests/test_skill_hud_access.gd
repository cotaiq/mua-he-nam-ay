extends "res://tests/TestCase.gd"

const CombatHUD = preload("res://game/CombatHUD.gd")
const GameHUD = preload("res://GameHUD.gd")

class PlayableGame:
	extends Node3D
	var skills = preload("res://game/Skills.gd").new()
	var inventory = preload("res://game/life/shops/Inventory.gd").new()
	var audio = null
	var player = null

class Menu:
	extends RefCounted
	var closed := 0
	func close_menu() -> void:
		closed += 1

class Signals:
	extends RefCounted
	signal player_hurt(amount)
	signal fainted
	signal respawned

class Game:
	extends RefCounted
	var combat = Signals.new()

class SkillGame:
	extends RefCounted
	var combat = Signals.new()
	var audio = null

# The skill discs (W1.8d, plan A): the attack orb plus five everyday techniques
# on the fan, and the other nine on the page behind the "...". Every one is a
# 90 px (45 dp) disc, learnt or not (locked ones show a padlock); no two discs
# of the same visible set overlap, and a disc takes taps only on its face.
func test_every_technique_is_a_disc_of_the_picture() -> void:
	var hud := CombatHUD.new()
	hud.setup(SkillGame.new())
	check(hud.slots.size() == 15, "all techniques including fan have a slot")
	check(hud.more_button != null and hud.more_button.size.x >= 87.5, "the ... button opens the page")
	check(hud.find_child("SkillSwap", true, false) == null, "no page swap button")
	var fan: Array = []
	var page: Array = []
	for si in hud.slots.size():
		var slot = hud.slots[si][0]
		var glyph := str(slot.glyph)
		var on_page: bool = slot.get_parent() == hud.page
		if on_page:
			page.append(slot)
		else:
			fan.append(slot)
		check(_ancestors_visible(slot, hud) == (not on_page), "%s %s" % [glyph, "waits on the page" if on_page else "is always visible"])
		var face: float = slot.hit_radius()
		check(face * 2.0 >= 88.0 - 0.01, "%s is a 45 dp target (%.1f px)" % [glyph, face * 2.0])
		check(slot._has_point(slot.size * 0.5), "%s takes a tap in its middle" % glyph)
		check(not slot._has_point(slot.size * 0.5 + Vector2(face + 1.0, 0)), "%s takes no tap past its face" % glyph)
	check(fan.size() == 6 and page.size() == 9, "the fan has the orb + five and the page the other nine (%d / %d)" % [fan.size(), page.size()])
	for group in [fan, page]:
		var discs: Array = []
		for slot in group:
			discs.append([slot.position + slot.size * 0.5, slot.hit_radius(), str(slot.glyph)])
		for i in discs.size():
			for j in range(i + 1, discs.size()):
				var gap: float = (discs[i][0] as Vector2).distance_to(discs[j][0]) - float(discs[i][1]) - float(discs[j][1])
				check(gap >= 0.0, "discs %s/%s do not overlap (gap %.1f)" % [discs[i][2], discs[j][2], gap])
	hud.free()


# The fan sits on the 3 x 3 grid hung from the bottom-right corner (W1.8d): one
# cell per disc (CELL), EDGE off both edges, the corner cell exactly on the
# MID_DEG 225 diagonal and the five cells round it from 155 to 295 deg. The
# "..." button is a 44 dp target on the same grid above the fan.
func test_fan_on_the_corner_grid() -> void:
	var hud := CombatHUD.new()
	hud.setup(SkillGame.new())
	var art = preload("res://game/ui/HudArt.gd")
	var origin: Vector2 = Vector2(art.W, art.H) - hud.hotbar.size
	var orb := CombatHUD.orb_centre()
	check(orb.distance_to(Vector2(art.W - CombatHUD.ORB_OFF, art.H - CombatHUD.ORB_OFF)) < 0.01, "the orb keeps its corner place (%s)" % orb)
	var r := CombatHUD.DISC_D * 0.5
	var lo := INF
	var hi := -INF
	for entry in hud.slots:
		var slot = entry[0]
		if slot.get_parent() == hud.page:
			continue
		var glyph := str(slot.glyph)
		if glyph == "stick":
			continue
		var c: Vector2 = origin + slot.position + slot.size * 0.5
		var k: float = (art.W - CombatHUD.EDGE - r - c.x) / CombatHUD.CELL
		var m: float = (art.H - CombatHUD.EDGE - r - c.y) / CombatHUD.CELL
		check(absf(k - roundf(k)) < 0.01 and absf(m - roundf(m)) < 0.01, "%s sits on the corner grid (%.2f, %.2f)" % [glyph, k, m])
		check(absf(float(slot.disc_r) - r) < 0.01, "%s is a 90 px disc" % glyph)
		var a := fposmod(rad_to_deg((c - orb).angle()), 360.0)
		lo = minf(lo, a)
		hi = maxf(hi, a)
	check(absf((lo + hi) * 0.5 - CombatHUD.MID_DEG) < 1.0, "the fan is symmetric about MID_DEG 225 (%.1f..%.1f)" % [lo, hi])
	check(hi - lo > 130.0 and hi - lo < 150.0, "the fan spans the corner's quarter (%.1f deg)" % (hi - lo))
	var corner := CombatHUD._cell_centre(2, 2)
	check(absf(fposmod(rad_to_deg((corner - orb).angle()), 360.0) - CombatHUD.MID_DEG) < 0.5, "the corner disc sits on the 225 deg diagonal")
	check(absf(corner.x - (art.W - CombatHUD.EDGE - r - 2.0 * CombatHUD.CELL)) < 0.01, "the fan keeps EDGE off the right edge")
	check(absf(corner.y - (art.H - CombatHUD.EDGE - r - 2.0 * CombatHUD.CELL)) < 0.01, "the fan keeps EDGE off the bottom edge")
	check(absf(hud.more_button.size.x - CombatHUD.MORE_D) < 0.01, "the ... button is 88 px (%.0f)" % hud.more_button.size.x)
	var mc: Vector2 = origin + hud.more_button.position + hud.more_button.size * 0.5
	var mk: float = (art.W - CombatHUD.EDGE - r - mc.x) / CombatHUD.CELL
	check(absf(mk - roundf(mk)) < 0.01, "... sits on the same grid column")
	check(mc.y <= corner.y - CombatHUD.CELL + 0.01, "... sits above the fan's top row")
	hud.free()

func _ancestors_visible(node: Control, root: Control) -> bool:
	var current_node: Node = node
	while current_node != root:
		if current_node is CanvasItem and not current_node.visible:
			return false
		current_node = current_node.get_parent()
	return true

func test_j_does_not_pause_an_unlocked_star_leap() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var hud := GameHUD.new()
	tree.root.add_child(hud)
	await tree.process_frame
	hud.set_process(false)
	var game := PlayableGame.new()
	game.skills.ranks["star_leap"] = 3
	hud.game = game
	var event := InputEventKey.new()
	event.pressed = true
	event.physical_keycode = KEY_J
	hud._unhandled_input(event)
	check(not hud.journal_open() and not tree.paused, "J opens the journal and pauses instead of casting Bước Nhảy Sao")
	if hud.journal_open():
		hud.journal.close()
	hud.free()

func test_touch_skill_casts_without_opening_a_panel() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var hud := CombatHUD.new()
	hud.process_mode = Node.PROCESS_MODE_DISABLED
	tree.root.add_child(hud)
	hud.setup(Game.new())
	for entry in hud.slots:
		var slot = entry[0]
		if entry[2] not in ["fan", "star_leap", "whirlwind", "water_bridge", "heal_aura", "fireflies", "shield", "kame"]:
			continue
		slot.set_state(false, false)
		var touch := InputEventScreenTouch.new()
		touch.index = 1
		touch.pressed = true
		slot._gui_input(touch)
		check(Input.is_action_pressed(slot.action), "%s touches actual gameplay action" % entry[2])
		touch = touch.duplicate()
		touch.pressed = false
		slot._gui_input(touch)
		check(not Input.is_action_pressed(slot.action), "%s releases on finger lift" % entry[2])
	hud.free()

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

# The skill discs: the attack disc plus twelve techniques, learnt or not; the two the picture does
# not show (Định thân, Lốc gió) only once learnt. No two discs overlap, all stay
# inside the corner box, each is a fair touch target and takes taps only on
# its face.
func test_every_technique_is_a_disc_of_the_picture() -> void:
	var hud := CombatHUD.new()
	hud.setup(SkillGame.new())
	check(hud.find_child("ExtraSkillsToggle", true, false) == null, "no tray opener")
	check(hud.find_child("SkillSwap", true, false) == null, "no page swap button: nothing is hidden")
	check(hud.slots.size() == 15, "all techniques including fan have a slot")
	var orb: Control = hud.slots[0][0]
	check(orb.size.x >= 100.0, "the attack disc is big (%.0f)" % orb.size.x)
	var discs: Array = []
	for si in hud.slots.size():
		var slot = hud.slots[si][0]
		var glyph := str(slot.glyph)
		var extra: bool = CombatHUD.EXTRA_DISCS.has(glyph)
		check(_ancestors_visible(slot, hud) == (not extra), "%s %s" % [glyph, "hidden until learnt" if extra else "always visible"])
		var box := Rect2(slot.position, slot.size)
		check(box.position.x >= -0.5 and box.position.y >= -0.5 and box.end.x <= hud.hotbar.size.x + 0.5 and box.end.y <= hud.hotbar.size.y + 0.5, "%s stays inside the corner box (%s)" % [glyph, box])
		var face: float = slot.hit_radius()
		check(face >= 21.0, "%s is a fair touch target (r %.1f)" % [glyph, face])
		check(slot._has_point(slot.size * 0.5), "%s takes a tap in its middle" % glyph)
		check(not slot._has_point(slot.size * 0.5 + Vector2(face + 1.0, 0)), "%s takes no tap past its face" % glyph)
		discs.append([slot.position + slot.size * 0.5, face, glyph])
	for i in discs.size():
		for j in range(i + 1, discs.size()):
			var gap: float = (discs[i][0] as Vector2).distance_to(discs[j][0]) - float(discs[i][1]) - float(discs[j][1])
			check(gap >= 0.0, "discs %s/%s do not overlap (gap %.1f)" % [discs[i][2], discs[j][2], gap])
	hud.free()


# The discs sit on two even arcs round the orb: one radius per arc, the same
# gap orb to arc and arc to arc, the same spacing along an arc, and the outer
# arc's ends EDGE off the screen edges.
func test_discs_on_even_arcs() -> void:
	var hud := CombatHUD.new()
	hud.setup(SkillGame.new())
	var art = preload("res://game/ui/HudArt.gd")
	var origin: Vector2 = Vector2(art.W, art.H) - hud.hotbar.size
	var at := {}
	for entry in hud.slots:
		var slot = entry[0]
		at[str(slot.glyph)] = [origin + slot.position + slot.size * 0.5, float(slot.disc_r)]
	var orb: Vector2 = at["stick"][0]
	var ring_r: float = float(at["stick"][1]) + CombatHUD.GAP
	var low := Vector2(INF, INF)
	for ring in CombatHUD.RINGS:
		var dr: float = ring[0]
		var glyphs: Array = ring[2]
		ring_r += dr
		var spacing := -1.0
		for i in glyphs.size():
			var g: String = glyphs[i]
			var c: Vector2 = at[g][0]
			check(absf(float(at[g][1]) - dr) < 0.01, "%s has its arc's radius" % g)
			check(absf(c.distance_to(orb) - ring_r) < 0.01, "%s sits on its arc (%.1f vs %.1f)" % [g, c.distance_to(orb), ring_r])
			low = low.min(Vector2(art.W - c.x - dr, art.H - c.y - dr))
			if i > 0:
				var d: float = c.distance_to(at[glyphs[i - 1]][0])
				if spacing < 0.0:
					spacing = d
				check(absf(d - spacing) < 0.01 and d - 2.0 * dr >= 6.0, "%s/%s evenly spaced, apart (%.2f)" % [glyphs[i - 1], g, d - 2.0 * dr])
		ring_r += dr + CombatHUD.GAP
	check(absf(low.x - CombatHUD.EDGE) < 0.05 and absf(low.y - CombatHUD.EDGE) < 0.05, "the outer arc keeps EDGE off both edges (%s)" % low)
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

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
	check(orb.size.x >= 88.0, "the attack disc is a 44 dp tap target (%.0f)" % orb.size.x)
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


# The discs sit on the honeycomb lattice of UI-HUD-CORNER §2 (R1, 15/11): the
# orb takes the corner prime spot, four rows step up-left from it — even rows
# on the orb's column, odd rows offset half a step — every neighbour
# CombatHUD.STEP_X / STEP_Y apart, every face CombatHUD.EDGE off the right and
# bottom edges. The positions below are the doc's verified table, so any
# re-shuffle of the lattice turns this test red.
func test_discs_on_the_corner_lattice() -> void:
	var hud := CombatHUD.new()
	hud.setup(SkillGame.new())
	var art = preload("res://game/ui/HudArt.gd")
	var origin: Vector2 = Vector2(art.W, art.H) - hud.hotbar.size
	var at := {}
	for entry in hud.slots:
		var slot = entry[0]
		at[str(slot.glyph)] = [origin + slot.position + slot.size * 0.5, float(slot.disc_r)]
	var want := {
		"stick": [Vector2(1190, 630), CombatHUD.ORB_R],
		"kame": [Vector2(1100, 630), CombatHUD.FACE_R], "heal": [Vector2(1010, 630), CombatHUD.FACE_R], "water": [Vector2(920, 630), CombatHUD.FACE_R],
		"dash": [Vector2(1145, 552), CombatHUD.FACE_R], "kick": [Vector2(1055, 552), CombatHUD.FACE_R], "meditate": [Vector2(965, 552), CombatHUD.FACE_R], "fan": [Vector2(875, 552), CombatHUD.FACE_R],
		"parry": [Vector2(1190, 474), CombatHUD.FACE_R], "shield": [Vector2(1100, 474), CombatHUD.FACE_R], "quake": [Vector2(1010, 474), CombatHUD.FACE_R], "fireflies": [Vector2(920, 474), CombatHUD.FACE_R],
		"star_leap": [Vector2(1145, 396), CombatHUD.FACE_R], "dinh_than": [Vector2(1055, 396), CombatHUD.FACE_R], "whirlwind": [Vector2(965, 396), CombatHUD.FACE_R],
	}
	check(want.size() == at.size(), "every glyph is on the lattice (%d)" % at.size())
	var orb: Vector2 = at["stick"][0]
	check(absf(orb.x - (art.W - CombatHUD.EDGE - CombatHUD.ORB_R)) < 0.05, "the orb keeps EDGE off the right edge")
	check(absf(orb.y - (720.0 - CombatHUD.EDGE - CombatHUD.ORB_R)) < 0.05, "the orb keeps EDGE off the bottom edge")
	var min_face := INF
	var min_tap := INF
	for g in want:
		if not at.has(g):
			check(false, "%s is on the lattice" % g)
			continue
		var c: Vector2 = at[g][0]
		var w: Vector2 = want[g][0]
		check(c.distance_to(w) < 0.05, "%s sits at its lattice place (%.1f,%.1f vs %.1f,%.1f)" % [g, c.x, c.y, w.x, w.y])
		check(absf(float(at[g][1]) - float(want[g][1])) < 0.05, "%s keeps its face radius" % g)
		for h in want:
			if h == g or not at.has(h):
				continue
			var other: Vector2 = at[h][0]
			var dist: float = c.distance_to(other)
			if dist > 0.01:
				min_face = min(min_face, dist - float(at[g][1]) - float(at[h][1]))
				min_tap = min(min_tap, dist - 88.0)
	check(min_face >= 12.0, "no two faces closer than 12 px (%.1f)" % min_face)
	check(min_tap >= 2.0, "no two tap circles closer than 2 px (%.1f)" % min_tap)
	# the rare discs sit furthest from the thumb: EXTRA_DISCS on the top row,
	# the fan at row B's far end
	for g in ["dinh_than", "whirlwind"]:
		check(absf(float(at[g][0].y) - 396.0) < 0.05, "%s stays on the top row" % g)
	check(absf(float(at["fan"][0].x) - 875.0) < 0.05, "the fan keeps row B's far end")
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

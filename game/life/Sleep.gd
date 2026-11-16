extends RefCounted
# game/life/Sleep.gd — the game's ONE sleep flow (AR6, R2-G4). Raised out of
# Home.gd — where it was born as the bed at "Nhà em" — so the base camp's bed
# (TreeHouse) can call the exact same chain: lock, lie down, fade to black,
# restore vitals, jump the clock to 06:00, save, the one toast, wake. No
# second sleep logic exists anywhere (AC-14.1: ngủ ở căn cứ = ngủ ở nhà; E5:
# no date is special-cased, so a future festival day behaves like any day —
# the UI-UX §4 rule "hai cái giường nói cùng một câu" holds by construction).
#
# `node` is the bed's owner (Home or TreeHouse): it lends its tree for the
# fade timer and emits its own "slept" signal when it has one (Home's
# bedtime story; the base camp has none to tell yet).

static func go(game, node: Node) -> void:
	if game == null:
		return
	if "movement_locked" in game:
		game.movement_locked = true
	if "player_skills" in game and game.player_skills != null:
		game.player_skills.play_clip("LayToIdle", 1.2)
	var hud = game.get_node_or_null("HUD") if game.has_method("get_node_or_null") else null
	var combat_hud = hud.combat_hud if hud != null and "combat_hud" in hud else null
	if combat_hud != null and node.is_inside_tree():
		combat_hud._fade_target = 1.0
		node.get_tree().create_timer(0.9).timeout.connect(func(): _wake(game, node, combat_hud))
	else:
		_wake(game, node, combat_hud)


static func _wake(game, node: Node, combat_hud) -> void:
	if "movement_locked" in game:
		game.movement_locked = false
	if game.has_method("notify_teleport"):
		game.notify_teleport() # the clock jumps to morning: relight from scratch
	# The player can faint mid-fade (a stray hit while the screen is dark):
	# don't restore vitals/save/toast over Combat's own faint-and-respawn
	# flow, and leave combat_hud._fade_target alone — Combat owns the fade
	# from here and lifts it after its respawn (3b Task 0).
	if "stats" in game and game.stats != null and game.stats.dead:
		return
	if "stats" in game and game.stats != null:
		game.stats.hp = game.stats.max_hp()
		game.stats.stamina = game.stats.max_stamina()
		game.stats.chi = game.stats.max_chi()
		game.stats.changed.emit()
	if "clock" in game and game.clock != null and game.clock.mode == "free":
		if game.clock.free_minute > 360.0:
			game.clock.free_day += 1
		game.clock.free_minute = 360.0
	if game.has_method("save_now"):
		game.save_now()
	if game.has_method("_toast"):
		game._toast("Ngủ một giấc ngon lành. Đã lưu.")
	if combat_hud != null and is_instance_valid(combat_hud):
		combat_hud._fade_target = 0.0
	if node.has_signal("slept"):
		node.slept.emit()

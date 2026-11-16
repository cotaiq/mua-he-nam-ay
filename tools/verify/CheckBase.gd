extends RefCounted

# tools/verify/CheckBase.gd — R2-G3 (AR7): the base camp domain of VerifyGame
# (tag `base`). The tree house by the football ground, the level the state
# saves (AC-11.5), the silhouette that changes per level (AC-11.2) and the
# ladder's E into the Sổ căn cứ. `v` = the VerifyGame tree; the panel's own
# behaviour is locked by tests/test_base_panel.gd — here it is the world side
# that gets checked on screen.


static func run(v, scene) -> void:
	var th = scene.get_node_or_null("TreeHouse")
	v._check(th != null, "Base: the tree house is spawned by the scene hook")
	if th == null:
		return
	var field: Vector2 = preload("res://game/life/school/FootballField.gd").CENTRE
	var d := Vector2(th.position.x - field.x, th.position.z - field.y).length()
	v._check(d < 40.0, "Base: the camp sits by the football ground (%.1f m away)" % d)
	v._check(th.door.is_finite(), "Base: the ladder's door point exists")
	# every level adds blocks: two levels can never look the same (AC-11.2)
	var counts: Array[int] = []
	var growing := true
	for l in 6:
		var n: int = th.blocks_for(l).size()
		if counts.size() > 0 and counts[counts.size() - 1] >= n:
			growing = false
		counts.append(n)
	v._check(growing, "Base: every level adds blocks over the last (%s)" % str(counts))
	# the camp follows the saved level — a reload in place (AC-11.5)
	var saved: Dictionary = scene.core.get_at("profile/base", {"level": 0})
	var before: int = int(saved.get("level", 0))
	scene.core.set_at("profile/base", {"level": 3, "built_day": scene.service.day()})
	th.refresh()
	await v._frames(2)
	v._check(th.level == 3, "Base: the camp rebuilds at level 3 from state (got %d)" % th.level)
	v._check(th.get_node("Camp").get_child_count() == th.blocks_for(3).size(),
			"Base: level 3's camp draws its whole block table")
	await v._capture("godot-base-level3.png")
	# back to the saved level before the E walk
	scene.core.set_at("profile/base", {"level": before, "built_day": int(saved.get("built_day", 1))})
	th.refresh()
	# the ladder: prompt then the real E opens the panel and pauses
	await v._place(scene, th.door)
	var prompt: String = scene._prompt()
	v._check(prompt == "E · Căn cứ", "Base: the ladder shows the camp prompt (got '%s')" % prompt)
	await v._tap("act_interact")
	var hud = scene.get_node_or_null("HUD")
	v._check(hud != null and hud.base_open(), "Base: E at the ladder opens the Sổ căn cứ")
	v._check(scene.get_tree().paused, "Base: the Sổ căn cứ pauses the game")
	await v._capture("godot-base-panel.png")
	if hud != null and hud.base_open():
		hud.base.close()
	await v._frames(2)
	v._check(not scene.get_tree().paused, "Base: closing the panel resumes the game")

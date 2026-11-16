extends RefCounted

# tools/verify/CheckBase.gd — R2-G3 (AR7): the base camp domain of VerifyGame
# (tag `base`). The tree house by the football ground, the level the state
# saves (AC-11.5), the silhouette that changes per level (AC-11.2) and the
# ladder's E into the Sổ căn cứ. R2-G5 adds the day's visitor (US-15): the
# afternoon friend at the camp, outside the shapes, his own words.
# `v` = the VerifyGame tree; the panel's own behaviour is locked by
# tests/test_base_panel.gd — here it is the world side that gets checked
# on screen.


static func run(v, scene) -> void:
	var TH = preload("res://game/life/base/TreeHouse.gd")
	var Cast = preload("res://game/story/Cast.gd")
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
	# R2-G5 [G]: the day's visitor (US-15) — the afternoon's friend comes to
	# the level 3 camp above, stands outside its shapes and talks his own
	# words (AC-15.1/15.4; the +Affinity cap is locked by the suite).
	var saved_pin: float = scene.clock.override_unix
	var now: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": now.year, "month": now.month, "day": now.day, "hour": 15, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	var friends = scene.friends
	v._check(friends != null, "Base: the friends are in the scene")
	if friends != null:
		friends.step_override = {"id": "verify", "party": false} # a saved story step must not own him
		var who: String = friends.visitor_of(int(scene.clock.core_day_index()))
		var k: Dictionary = friends.kid(who)
		if not k.is_empty():
			k.pos = Vector3(friends.visit_spot().x + 1.0, 0.0, friends.visit_spot().y + 1.0)
			await v._frames(90)
			v._check(friends.is_visiting(who), "Base: %s is the day's visitor at the camp" % who)
			var vp: Vector3 = friends.pos_of(who)
			var vd := Vector2(vp.x - th.position.x, vp.z - th.position.z).length()
			v._check(vd < 9.0, "Base: the visitor stands by the camp (%.1f m from the tree)" % vd)
			v._check(vd > TH.TRUNK_R + 0.4, "Base: he is clear of the trunk")
			var inside := false
			for b in th.blocks_for(3):
				var c := Vector3(th.position.x + b.p.x, th.position.y + b.p.y, th.position.z + b.p.z)
				var h: Vector3 = b.s * 0.5
				if absf(vp.x - c.x) < h.x + 0.4 and absf(vp.z - c.z) < h.z + 0.4 \
						and vp.y + 1.6 > c.y - h.y and vp.y < c.y + h.y + 0.4:
					inside = true
			v._check(not inside, "Base: he stands inside no block of the camp (E1)")
			await v._place(scene, vp + Vector3(1.2, 0.0, 0.6))
			var fp: String = friends.prompt()
			v._check(fp.length() > 0 and fp.contains(Cast.full_name(who)),
					"Base: the visitor answers E (got '%s')" % fp)
			await v._tap("act_interact")
			v._check(friends.dialogue != null and friends.dialogue.is_playing(),
					"Base: E talks with the visitor in his own words")
			await v._capture("godot-base-visit.png")
			if friends.dialogue != null and is_instance_valid(friends.dialogue) and friends.dialogue.is_playing():
				friends.dialogue.skip()
			friends.step_override = {}
	scene.clock.override_unix = saved_pin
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

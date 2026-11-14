extends "res://tests/TestCase.gd"
# SchoolDay + LessonPanel (3c Task 3) without a scene: class hours, the
# cooldown toast, rewards, the daily quest reset, the seat/panel flow and the
# save key.

const SchoolDayScript = preload("res://game/life/school/SchoolDay.gd")
const LessonPanelScript = preload("res://game/life/school/LessonPanel.gd")
const SaveGame = preload("res://game/SaveGame.gd")
const PlayerStats = preload("res://game/PlayerStats.gd")
const Skills = preload("res://game/Skills.gd")
const Inventory = preload("res://game/life/shops/Inventory.gd")
const Clock = preload("res://game/life/GameClock.gd")

const T0 := 1790000000.0


class FakeSkills:
	extends RefCounted
	var clips: Array = []
	func play_clip(anim: String, seconds: float) -> void:
		clips.append([anim, seconds])


class FakeGame:
	extends Node
	var audio = null # AudioManager stub: absent by default, like a real Node before AudioManager.setup()
	var stats
	var skills
	var enemies = null
	var inventory
	var chest = null
	var clock
	var player: CharacterBody3D
	var player_visual = null
	var player_skills
	var movement_locked := false
	var heading_angle := 0.0
	var toasts: Array = []
	var saves := 0
	var school
	var last_safe_pos := Vector3.ZERO
	var books_taken := 0
	var fruit_taken := 0
	var talk_count := 0
	var school_done := false
	var climb_done := false
	var books: Array = []
	var pick_fruits: Array = []
	var minute := 540.0
	var night := false
	var home_id := "nha_em"
	var home = null
	func _toast(msg: String, _priority := false) -> void:
		toasts.append(msg)
	func _refresh_quests() -> void: # SaveGame.apply() ends by asking the HUD line to refresh
		pass
	func save_now() -> void:
		saves += 1
	func give_item(id: String, n: int, _toast := true) -> int:
		return inventory.add(id, n)


func _make() -> Array:
	var g := FakeGame.new()
	g.stats = PlayerStats.new()
	g.skills = Skills.new()
	g.inventory = Inventory.new()
	g.clock = Clock.new()
	g.clock.set_mode("free")
	g.clock.free_minute = 540.0 # 09:00
	g.player = CharacterBody3D.new()
	g.player_skills = FakeSkills.new()
	var s := SchoolDayScript.new()
	s.game = g
	s.now_override = T0
	g.school = s
	return [g, s]


func _free(pair: Array) -> void:
	pair[0].player.free()
	pair[1].free()
	pair[0].free()


func test_class_hours() -> void:
	check(not SchoolDayScript.is_open(389.9), "closed before 06:30")
	check(SchoolDayScript.is_open(390.0), "open at 06:30")
	check(SchoolDayScript.is_open(1019.0), "open at 16:59")
	check(not SchoolDayScript.is_open(1020.0), "closed at 17:00")
	var pair := _make()
	var g: FakeGame = pair[0]
	var s = pair[1]
	g.clock.free_minute = 1200.0 # 20:00
	g.player.position = s.seat_point()
	check(s.interact(g.player.position), "E at the seat is handled")
	check(not s.seated, "no sitting out of hours")
	check(g.toasts.back() == "Giờ này lớp nghỉ rồi.", "out-of-hours toast (got %s)" % str(g.toasts))
	_free(pair)


func test_cooldown_toast() -> void:
	var pair := _make()
	var g: FakeGame = pair[0]
	var s = pair[1]
	s.finish_lesson(3)
	s.now_override = T0 + 60.0
	check(s.refusal() == "Em vừa học xong, nghỉ chút đã (còn 29 phút).", "cooldown toast with minutes left (got %s)" % s.refusal())
	g.player.position = s.seat_point()
	s.interact(g.player.position)
	check(not s.seated and str(g.toasts.back()).begins_with("Em vừa học xong"), "no sitting during the cooldown")
	s.now_override = T0 + 1799.5
	check(s.refusal().find("còn 1 phút") != -1, "the last half minute still reads 1 phút")
	s.now_override = T0 + 1800.0
	check(s.refusal() == "", "free again after 30 minutes")
	_free(pair)


func test_rewards() -> void:
	var pair := _make()
	var g: FakeGame = pair[0]
	var s = pair[1]
	var coins0: int = g.inventory.coins
	var xp0: int = g.stats.xp
	var r: Dictionary = s.finish_lesson(4)
	check(r.xp == 32 and r.xu == 8 and r.vo == 0, "4/5 pays 32 KN, 8 xu, no Vở (%s)" % r)
	check(g.inventory.coins == coins0 + 8, "coins added")
	check(g.stats.xp == xp0 + 32 or g.stats.level > 1, "XP added")
	check(g.inventory.count("vo") == 0, "no Vở below 5/5")
	check(s.lesson_done_today(), "Học một tiết done today")
	check(g.saves == 1, "saved after the lesson")
	s.now_override = T0 + 4000.0
	var r2: Dictionary = s.finish_lesson(5)
	check(r2.xp == 40 and r2.xu == 10 and r2.vo == 1, "5/5 pays 40 KN, 10 xu and a Vở (%s)" % r2)
	check(g.inventory.count("vo") == 1, "Vở in the bag")
	_free(pair)


func test_daily_quest_resets() -> void:
	var pair := _make()
	var s = pair[1]
	check(not s.lesson_done_today(), "no lesson yet: not done")
	s.finish_lesson(2)
	check(s.lesson_done_today(), "still done the same day")
	s.now_override = T0 + 86400.0
	check(not s.lesson_done_today(), "not done the next day")
	_free(pair)


func test_sit_answer_and_stand() -> void:
	var pair := _make()
	var g: FakeGame = pair[0]
	var s = pair[1]
	g.player.position = s.seat_point() + Vector3(0.7, 0.0, 0.0)
	check(s.prompt(g.player.position) == "E · Vào học", "prompt at the seat (got %s)" % s.prompt(g.player.position))
	check(s.interact(g.player.position), "E handled")
	check(s.seated and g.movement_locked and s.blocks_input(), "seated, locked, action keys off")
	check(g.player_skills.clips.size() > 0 and g.player_skills.clips[0][0] == "Sitting_Idle", "Sitting_Idle plays")
	check(Vector2(g.player.position.x - s.seat_point().x, g.player.position.z - s.seat_point().z).length() < 0.01, "snapped to the seat")
	check(is_equal_approx(g.heading_angle, PI), "facing the board")
	var panel = s.panel
	check(panel != null, "LessonPanel opened")
	if panel == null:
		_free(pair)
		return
	check(panel.questions.size() == 5, "5 questions")
	for i in 5:
		var q: Dictionary = panel.current()
		var wrong := (int(q.answer_index) + 1) % 4
		var pick := int(q.answer_index) if i < 4 else wrong
		check(panel.answer(pick) == (i < 4), "answer %d scored" % i)
		check(not panel.answer(q.answer_index), "a second answer is ignored")
		panel.advance()
	check(panel.finished and panel.correct == 4, "finished with 4/5")
	check(panel.result.xp == 32 and panel.result.xu == 8, "panel shows the payout")
	check(s.lesson_done_today(), "quest done")
	panel.advance() # results: E/Enter closes
	check(not s.seated and not g.movement_locked, "stood up after closing")
	check(s.blocks_input(), "keys stay off for a beat after standing")
	check(s.refusal().begins_with("Em vừa học xong"), "cooldown started")
	panel.free()
	_free(pair)


func test_closing_early_pays_nothing() -> void:
	var pair := _make()
	var g: FakeGame = pair[0]
	var s = pair[1]
	g.player.position = s.seat_point()
	s.interact(g.player.position)
	var panel = s.panel
	var coins0: int = g.inventory.coins
	panel.answer(int(panel.current().answer_index))
	panel.close()
	check(not s.seated and g.inventory.coins == coins0 and s.cooldown_left() == 0.0, "Esc mid-lesson: stand up, no payout, no cooldown")
	panel.free()
	_free(pair)


func test_save_round_trip() -> void:
	var pair := _make()
	var g: FakeGame = pair[0]
	var s = pair[1]
	s.lesson_last_unix = T0 - 100.0
	var d: Dictionary = SaveGame.collect(g)
	check(is_equal_approx(float(d.get("lesson_last_unix", 0.0)), T0 - 100.0), "lesson_last_unix saved")
	s.lesson_last_unix = -1.0
	SaveGame.apply(g, d)
	check(is_equal_approx(s.lesson_last_unix, T0 - 100.0), "lesson_last_unix restored")
	d.erase("lesson_last_unix")
	SaveGame.apply(g, d)
	check(s.lesson_last_unix == -1.0, "old saves default to -1 (no lesson yet)")
	_free(pair)

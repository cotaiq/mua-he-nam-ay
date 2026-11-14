extends "res://tests/TestCase.gd"
# Plan 6, Task S5: the three friends (game/story/Friends.gd) and the cast table
# (assets/data/cast.json, game/story/Cast.gd). Driven without frames: tick() is one
# simulation step, `game` is a small fake with a real player node and clock.

const Friends = preload("res://game/story/Friends.gd")
const Cast = preload("res://game/story/Cast.gd")
const Dialogue = preload("res://game/story/Dialogue.gd")
const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")
const RC = preload("res://RealismCharacters.gd")

const KIDS := ["ti", "hoa", "teo"]


class FakeClock:
	extends RefCounted
	var m := 600.0
	var day := 3 # a Sunday: (3 + 3) % 7 == 6 is off school; 4 is a school day

	func minute() -> float:
		return m

	func day_index() -> int:
		return day

	func is_night() -> bool:
		return m >= 1110.0 or m < 330.0


class FakeTracker:
	extends RefCounted
	var events: Array = []

	func notify(e: Dictionary) -> void:
		events.append(e)


class FakeGame:
	extends Node
	var movement_locked := false
	var player: Node3D
	var clock = FakeClock.new()
	var quest_tracker = FakeTracker.new()
	var camera = null


func _root() -> Node:
	return Engine.get_main_loop().root


func _make(school_day := false, minute := 600.0):
	var g := FakeGame.new()
	g.player = Node3D.new()
	g.clock.m = minute
	g.clock.day = 4 if school_day else 3
	_root().add_child(g)
	g.add_child(g.player)
	var f = Friends.new().setup(g)
	g.add_child(f)
	return [f, g]


func _free(pair: Array) -> void:
	(pair[1] as Node).free()


func _dist(f, g, id: String) -> float:
	var p: Vector3 = f.pos_of(id)
	return Vector2(p.x - g.player.position.x, p.z - g.player.position.z).length()


# ------------------------------------------------------------ the cast table

func test_cast_table_is_valid() -> void:
	var bad := Cast.problems()
	check(bad.is_empty(), "cast.json problems: %s" % str(bad))
	for id in ["ba", "ti", "hoa", "teo"]:
		check(Cast.ids().has(id), "cast has %s" % id)
		check(Cast.name_of(id) != "", "%s has a name" % id)
		check(Color.html_is_valid(Cast.entry(id).get("color", "")), "%s has a colour" % id)
	for id in KIDS:
		var n: int = Cast.entry(id).get("lines_idle", []).size()
		check(n >= 3 and n <= 5, "%s has 3-5 idle lines (%d)" % [id, n])
		check(Cast.entry(id).get("lines_party", []).size() >= 2, "%s has lines for the road" % id)
		check(Cast.entry(id).get("spots", {}).size() >= 4, "%s has its places" % id)
		check(Cast.outfit(id).get("build", "") != "" or id != "ti", "Tí has a build")
	check(Cast.outfit("ti").get("build") == "chubby", "Cu Tí is chubby")
	check(Cast.outfit("ba").get("age") == "old" and Cast.outfit("ba").get("soft") == true, "Bà is a soft old woman")
	check(Cast.outfit("ba").get("female") == true, "Bà is a woman")
	check(Cast.outfit("ti").get("shirt") is Color and Cast.outfit("ti").shirt.r > Cast.outfit("ti").shirt.b, "Tí wears orange")
	check(Cast.outfit("teo").get("sleeve", 1.0) < 0.1, "Tèo wears a singlet (no sleeves)")


func test_dialogue_cast_carries_names_and_colours() -> void:
	var c := Cast.dialogue_cast()
	for id in ["ba", "ti", "hoa", "teo"]:
		check(c.has(id) and str(c[id].get("name", "")) != "", "%s is in the dialogue cast" % id)
		check(Color.html_is_valid(str(c[id].get("color", ""))), "%s colour" % id)


func test_dialogue_reads_the_cast_table_when_no_cast_is_passed() -> void:
	var d = Dialogue.new()
	_root().add_child(d)
	check(d.speaker_name("ti") == Cast.name_of("ti"), "Tí's name comes from cast.json (%s)" % d.speaker_name("ti"))
	check(d.speaker_color("hoa").is_equal_approx(Color(Cast.entry("hoa").color)), "Hoa's colour comes from cast.json")
	check(d.speaker_name("teo", {"teo": {"name": "Tèo con"}}) == "Tèo con", "a passed cast still wins")
	check(d.speaker_name("khong_co_ai") == "khong_co_ai", "unknown ids stay as they are")
	d.free()


# ------------------------------------------------------------ chubby Cu Tí

class FakeRealism:
	extends RefCounted
	var albedo_layers = null
	var pack_layers = null

	func _adjust(c: Color, _s: float, _v: float) -> Color:
		return c


func _body() -> Node3D:
	var body := Node3D.new()
	var leg := Node3D.new()
	leg.name = "T_Leg_L"
	leg.position.y = 0.4
	body.add_child(leg)
	var torso := Node3D.new()
	body.add_child(torso)
	var arm := Node3D.new()
	arm.name = "T_Arm_L"
	torso.add_child(arm)
	return body


# Widest x extent of the torso-weighted vertices, and the stature.
func _girth(info: Dictionary) -> Array:
	var sk: Skeleton3D = info.skeleton
	var mesh: ArrayMesh = null
	for c in sk.get_children():
		if c is MeshInstance3D and c.mesh != null and c.mesh.get_aabb().size.y > 1.0:
			mesh = c.mesh
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per := bones.size() / verts.size()
	var lo := INF
	var hi := -INF
	var front := -INF
	var back := INF
	for v in verts.size():
		var best := 0.0
		var best_b := -1
		for k in per:
			if weights[v * per + k] > best:
				best = weights[v * per + k]
				best_b = bones[v * per + k]
		var nm := sk.get_bone_name(best_b)
		if best > 0.6 and nm.begins_with("spine") and verts[v].y > 1.05 and verts[v].y < 1.25:
			lo = minf(lo, verts[v].x)
			hi = maxf(hi, verts[v].x)
			front = maxf(front, verts[v].z)
			back = minf(back, verts[v].z)
	return [(hi - lo) * float(info.scale), (front - back) * float(info.scale), mesh.get_aabb().size.y * float(info.scale)]


func test_chubby_build_widens_the_body_not_the_height() -> void:
	var rc = RC.new(FakeRealism.new())
	var plain_body := _body()
	var chub_body := _body()
	var plain: Dictionary = rc.build(plain_body, true, 3, {"shirt": Color("#e8802a"), "npc": ""})
	var chub: Dictionary = rc.build(chub_body, true, 3, {"shirt": Color("#e8802a"), "build": "chubby", "npc": ""})
	check(not plain.is_empty() and not chub.is_empty(), "both children build")
	if plain.is_empty() or chub.is_empty():
		plain_body.free()
		chub_body.free()
		return
	var p := _girth(plain)
	var c := _girth(chub)
	print("plain ", p, " chubby ", c)
	check(c[0] > p[0] * 1.15, "the chubby child is broader (%.3f vs %.3f)" % [c[0], p[0]])
	check(c[1] > p[1] * 1.15, "and deeper (%.3f vs %.3f)" % [c[1], p[1]])
	check(absf(c[2] - p[2]) < 0.03, "at the same height (%.2f vs %.2f)" % [c[2], p[2]])
	plain_body.free()
	chub_body.free()


# ------------------------------------------------------------ where they are

func test_schedule_by_the_clock() -> void:
	check(Friends.place_at(120.0, true) == "house", "asleep at 02:00")
	check(Friends.place_at(420.0, true) == "school", "at school on a school morning")
	check(Friends.place_at(420.0, false) == "village", "at the village head when there is no school")
	check(Friends.place_at(780.0, true) == "village", "the noon break")
	check(Friends.place_at(900.0, true) == "field", "the football ground in the afternoon")
	check(Friends.place_at(1080.0, true) == "village", "the village head at dusk")
	check(Friends.place_at(1200.0, true) == "house", "indoors at 20:00")
	check(Friends.is_school_day(4) and not Friends.is_school_day(3), "Sunday is a holiday, other days are school days")


func test_they_start_where_the_clock_puts_them() -> void:
	var pr: Array = _make(true, 900.0)
	var f = pr[0]
	for id in KIDS:
		var want: Vector2 = Cast.spot(id, "field")
		var p: Vector3 = f.pos_of(id)
		check(Vector2(p.x, p.z).distance_to(want) < 12.0, "%s is near the field at 15:00 (%s vs %s)" % [id, str(p), str(want)])
		check(not f.is_indoors(id), "%s is outside" % id)
	_free(pr)


func test_they_go_indoors_at_night() -> void:
	var pr: Array = _make(true, 1250.0)
	var f = pr[0]
	for id in KIDS:
		check(f.is_indoors(id), "%s is indoors at 20:50" % id)
	pr[1].clock.m = 600.0
	pr[1].player.position = Vector3(500, 0, 500) # far away: the day begins without a walk to be seen
	for i in 40:
		f.tick(1.0)
	for id in KIDS:
		check(not f.is_indoors(id), "%s came out in the morning" % id)
	_free(pr)


func test_they_wander_but_stay_near_their_place() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	pr[1].player.position = Vector3(40, 0, 40)
	for id in KIDS:
		var spot: Vector2 = Cast.spot(id, "village")
		var moved := false
		var start: Vector3 = f.pos_of(id)
		for i in 400:
			f.tick(0.25)
			var p: Vector3 = f.pos_of(id)
			if p.distance_to(start) > 0.5:
				moved = true
			check(Vector2(p.x, p.z).distance_to(spot) < 8.0, "%s stays within 8 m of the village head (%s)" % [id, str(p)])
		check(moved, "%s wanders" % id)
	_free(pr)


# ------------------------------------------------------------ following

func test_follow_keeps_the_three_within_two_to_four_metres() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	var g = pr[1]
	var sp: Vector2 = Cast.spot("ti", "village")
	g.player.position = Vector3(sp.x + 6.0, 0.0, sp.y)
	f.follow(true)
	check(f.following, "follow(true) sets the flag")
	# a few steps standing still: they come to the player
	for i in 120:
		f.tick(0.1)
	for id in KIDS:
		var d := _dist(f, g, id)
		check(d >= 2.0 and d <= 4.0, "%s is 2-4 m from the player when standing (%.2f)" % [id, d])
	# the player runs 60 m; they keep up
	var worst := 0.0
	for i in 100:
		g.player.position += Vector3(0.62, 0, 0.0)
		f.tick(0.1)
		for id in KIDS:
			worst = maxf(worst, _dist(f, g, id))
	check(worst < 6.0, "while running nobody falls further than 6 m behind (%.2f)" % worst)
	for i in 60:
		f.tick(0.1)
	for id in KIDS:
		var d := _dist(f, g, id)
		check(d >= 2.0 and d <= 4.0, "%s is 2-4 m from the player after the run (%.2f)" % [id, d])
	# they do not stand on top of each other
	for i in KIDS.size():
		for j in range(i + 1, KIDS.size()):
			var a: Vector3 = f.pos_of(KIDS[i])
			var b: Vector3 = f.pos_of(KIDS[j])
			check(Vector2(a.x - b.x, a.z - b.z).length() >= 0.9, "%s and %s keep apart (%.2f)" % [KIDS[i], KIDS[j], Vector2(a.x - b.x, a.z - b.z).length()])
	_free(pr)


func test_a_friend_left_far_behind_catches_up_unseen() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	var g = pr[1]
	g.player.position = Vector3(300, 0, 300) # far from anyone
	f.follow(true)
	for i in 4:
		f.tick(0.1)
	for id in KIDS:
		check(_dist(f, g, id) <= 4.5, "%s is beside the player after a moment (%.2f)" % [id, _dist(f, g, id)])
	_free(pr)


func test_follow_off_sends_them_back_to_their_day() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	var g = pr[1]
	g.player.position = Vector3(300, 0, 300)
	f.follow(true)
	for i in 10:
		f.tick(0.1)
	f.follow(false)
	check(not f.following, "follow(false) clears the flag")
	g.player.position = Vector3(-300, 0, -300)
	for i in 60:
		f.tick(1.0)
	for id in KIDS:
		var spot: Vector2 = Cast.spot(id, "village")
		var p: Vector3 = f.pos_of(id)
		check(Vector2(p.x, p.z).distance_to(spot) < 10.0, "%s went back to the village head (%s)" % [id, str(p)])
	_free(pr)


func test_the_story_step_switches_following() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	f.step_override = {"id": "x", "kind": "quest", "party": true}
	f.sync_party()
	check(f.following, "a party step starts following")
	f.step_override = {"id": "y", "kind": "quest"}
	f.sync_party()
	check(not f.following, "a step without party stops it")
	f.step_override = {}
	f.sync_party()
	check(not f.following, "no story, no party")
	_free(pr)


# ------------------------------------------------------------ talking

func test_hints_come_from_the_story_step() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	f.step_override = {"id": "x", "kind": "quest", "hint": {"hoa": "Nhìn lên bức tranh, có một con số đấy.", "ti": "Ối, tối quá!"}}
	check(f.lines_for("hoa") == ["Nhìn lên bức tranh, có một con số đấy."], "Hoa gives the step's hint (%s)" % str(f.lines_for("hoa")))
	check(f.lines_for("ti") == ["Ối, tối quá!"], "Tí has his own")
	check(Cast.entry("teo").lines_idle.has(f.lines_for("teo")[0]) or Cast.entry("teo").lines_party.has(f.lines_for("teo")[0]), "Tèo has none: he says his own line")
	f.step_override = {"id": "x", "kind": "quest", "hint": "Thử đếm số bậc thang xem."}
	check(f.lines_for("hoa") == ["Thử đếm số bậc thang xem."], "a plain hint is Hoa's, the puzzle girl")
	check(f.lines_for("ti") != ["Thử đếm số bậc thang xem."], "Tí does not repeat it")
	f.step_override = {}
	check(Cast.entry("ti").lines_idle.has(f.lines_for("ti")[0]), "no story: an idle line")
	_free(pr)


func test_idle_lines_do_not_repeat_at_once() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	var last := ""
	for i in 12:
		var l: String = f.lines_for("ti")[0]
		check(l != last, "the same line twice in a row: %s" % l)
		last = l
	_free(pr)


func test_party_lines_when_following() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	pr[1].player.position = Vector3(300, 0, 300)
	f.follow(true)
	var l: String = f.lines_for("ti")[0]
	check(Cast.entry("ti").lines_party.has(l), "on the road Tí says a road line (%s)" % l)
	_free(pr)


func test_prompt_and_interact_near_a_friend() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	var g = pr[1]
	var p: Vector3 = f.pos_of("hoa")
	g.player.position = p + Vector3(1.5, 0, 0)
	check(f.prompt().contains(Cast.entry("hoa").full_name), "the prompt names the nearest friend (%s)" % f.prompt())
	g.player.position = p + Vector3(60, 0, 0)
	check(f.prompt() == "", "no prompt far away")
	check(not f.interact(), "and E does nothing")
	g.player.position = p + Vector3(1.5, 0, 0)
	check(f.interact(), "E near a friend talks")
	check(f.dialogue != null and f.dialogue.is_playing(), "the dialogue box is up")
	check(g.quest_tracker.events.has({"type": "talk", "target": "hoa"}), "the quest tracker hears the talk (%s)" % str(g.quest_tracker.events))
	check(f.prompt() == "", "no prompt while a passage runs")
	f.dialogue.skip()
	_free(pr)


func test_a_friend_indoors_cannot_be_talked_to() -> void:
	var pr: Array = _make(false, 1250.0)
	var f = pr[0]
	var g = pr[1]
	var door: Vector2 = Cast.spot("ti", "house")
	g.player.position = Vector3(door.x, 0, door.y)
	check(f.prompt() == "", "nobody outside at night")
	check(not f.interact(), "and E does nothing")
	_free(pr)


func test_step_of_reads_the_current_step() -> void:
	var defs := {"s1": {"id": "s1", "steps": [{"id": "a", "kind": "bedtime"}, {"id": "b", "kind": "quest", "party": true}]}}
	var st := Cast.step_of(defs, {"s1": {"step": 1, "done": false}})
	check(st.get("id") == "b" and st.get("story") == "s1", "the running story's step (%s)" % str(st))
	check(Cast.step_of(defs, {"s1": {"step": 1, "done": true}}).is_empty(), "a finished story has no step")
	check(Cast.step_of(defs, {}).is_empty(), "nothing started, no step")


# ------------------------------------------------------------ water, the lot, the camera

# A canal across x 20..30 with a 3 m wide bridge along z = 0.
func _canal(x: float, z: float) -> bool:
	return x > 20.0 and x < 30.0 and absf(z) > 1.5


func test_followers_never_wade_and_use_the_players_path() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	var g = pr[1]
	f.wet_check = Callable(self, "_canal")
	g.player.position = Vector3(8.0, 0.0, 0.0)
	for id in KIDS:
		f.kid(id).pos = Vector3(6.0 + KIDS.find(id), 0.0, 0.0)
	f.follow(true)
	var wet := 0
	var worst := 0.0
	for i in 400:
		if i > 20 and i < 300:
			g.player.position += Vector3(0.09, 0.0, 0.0) # 0.9 m/s over the bridge, then it stops
		f.tick(0.1)
		for id in KIDS:
			var p: Vector3 = f.pos_of(id)
			if _canal(p.x, p.z):
				wet += 1
			worst = maxf(worst, _dist(f, g, id))
	check(wet == 0, "no follower stood in the canal (%d samples)" % wet)
	check(worst < 7.0, "and they were never lost (%.1f m at worst)" % worst)
	for id in KIDS:
		var d := _dist(f, g, id)
		check(d >= 2.0 and d <= 4.2, "%s ends 2-4 m from the player on the far bank (%.2f)" % [id, d])
	_free(pr)


func test_a_slot_in_the_water_is_replaced_by_a_dry_one() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	var g = pr[1]
	f.wet_check = Callable(self, "_canal")
	g.player.position = Vector3(31.0, 0.0, 0.0) # on the far bank, right at the water's edge
	f._back = Vector2(-1.0, 0.0) # the slots would be behind him, in the canal
	for id in KIDS:
		f.kid(id).pos = Vector3(33.0 + float(KIDS.find(id)), 0.0, 0.0)
	f.follow(true)
	for i in 30:
		g.player.position = Vector3(31.0 - 0.05 * float(i), 0.0, 0.0) # arriving from the east
		f.tick(0.1)
	var t: Vector3 = f._follow_target(f.kid("ti"))
	check(t.is_finite() and not _canal(t.x, t.z), "the target is dry (%s)" % str(t))
	check(f._crosses_wet(Vector2(25.0, 4.0), Vector2(25.0, -4.0)), "a line over the canal is wet")
	check(not f._crosses_wet(Vector2(25.0, 0.5), Vector2(25.0, -0.5)), "a line along the bridge is dry")
	_free(pr)


func test_followers_do_not_follow_into_the_home_lot() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	var g = pr[1]
	var lot := HouseBuilder.lot_rect()
	var c := lot.get_center()
	g.player.position = Vector3(c.x, 0.0, c.y)
	f.follow(true)
	for i in 300:
		f.tick(0.1)
		for id in KIDS:
			var p: Vector3 = f.pos_of(id)
			if lot.has_point(Vector2(p.x, p.z)):
				check(false, "%s entered the lot at step %d" % [id, i])
				_free(pr)
				return
	for id in KIDS:
		var p: Vector3 = f.pos_of(id)
		check(Vector2(p.x, p.z).distance_to(c) < 22.0, "%s waits near the house (%s)" % [id, str(p)])
	# the player comes out and they close up again
	g.player.position = Vector3(lot.position.x - 3.0, 0.0, c.y)
	for i in 100:
		f.tick(0.1)
	for id in KIDS:
		var d := _dist(f, g, id)
		check(d <= 4.5, "%s is back beside the player (%.2f)" % [id, d])
	_free(pr)


var _sees := true


func _in_view(_p: Vector3) -> bool:
	return _sees


func test_a_friend_the_camera_sees_runs_instead_of_vanishing() -> void:
	var pr: Array = _make(false, 600.0)
	var f = pr[0]
	var g = pr[1]
	f.seen_check = Callable(self, "_in_view")
	g.player.position = Vector3(0.0, 0.0, 0.0)
	for id in KIDS:
		f.kid(id).pos = Vector3(0.0, 0.0, -30.0 - float(KIDS.find(id)))
	_sees = true
	f.follow(true)
	var before: float = _dist(f, g, "ti")
	f.tick(0.1)
	var after: float = _dist(f, g, "ti")
	check(after > before - 2.0 and after < before, "in view he ran a step (%.2f -> %.2f) instead of being put beside the player" % [before, after])
	# out of sight the same friend is put beside the player at once
	_sees = false
	f.tick(0.1)
	check(_dist(f, g, "ti") <= 4.5, "unseen, he is beside the player (%.2f)" % _dist(f, g, "ti"))
	_free(pr)

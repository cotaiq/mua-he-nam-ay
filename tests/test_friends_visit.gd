extends "res://tests/TestCase.gd"
# R2-G5 (US-15, AC-15.x): the friends' daily visit at the player's camp — one
# of the three each afternoon from camp level 2, the visit marker in the
# daily counter, his own words, the once-a-day affinity greeting, the
# geometry (never inside the camp's shapes, never on the player) and the
# leave at night. Pure rules + cast.json/base.json only: it runs on a clean
# checkout too, so it is NOT in tests/needs_assets.txt.

const Friends = preload("res://game/story/Friends.gd")
const Cast = preload("res://game/story/Cast.gd")
const TreeHouse = preload("res://game/life/base/TreeHouse.gd")
const BaseRules = preload("res://game/core/BaseRules.gd")
const DailyRules = preload("res://game/core/DailyRules.gd")
const Affinity = preload("res://game/life/npc/Affinity.gd")

const KIDS := ["ti", "hoa", "teo"]


class FakeClock:
	extends RefCounted
	var m := 900.0
	var day := 10
	func minute() -> float:
		return m
	func day_index() -> int:
		return day
	func core_day_index() -> int:
		return day
	func is_night() -> bool:
		return m >= 1110.0 or m < 330.0


class FakeTracker:
	extends RefCounted
	var events: Array = []
	func notify(e: Dictionary) -> void:
		events.append(e)


class FakeCore:
	extends RefCounted
	var data := {"daily": {"day": -1, "counters": {}}, "profile": {}}
	func get_at(path: String, fallback = null):
		var cur = data
		for part in path.split("/"):
			if cur is Dictionary and cur.has(part):
				cur = cur[part]
			else:
				return fallback
		return cur


class FakeDialogue:
	extends RefCounted
	var playing := false
	var said: Array = []
	func is_playing() -> bool:
		return playing
	func play(say, _cast) -> void:
		playing = true
		said.append((say as Array).duplicate(true))
		playing = false


class FakeAudio:
	extends RefCounted
	var played: Array = []
	func play(what, _vol := 1.0, _pitch := 1.0) -> void:
		played.append(what)


class FakeGame:
	extends Node
	var movement_locked := false
	var player: Node3D
	var clock = FakeClock.new()
	var quest_tracker = FakeTracker.new()
	var core = FakeCore.new()
	var affinity = Affinity.new()
	var audio = FakeAudio.new()
	var camera = null
	func _aff_day() -> int:
		return clock.day


func _root() -> Node:
	return Engine.get_main_loop().root


func _make(level := 0, minute := 900.0, day := 10):
	var g := FakeGame.new()
	g.player = Node3D.new()
	g.clock.m = minute
	g.clock.day = day
	g.core.data["profile"]["base"] = {"level": level, "built_day": day}
	_root().add_child(g)
	g.add_child(g.player)
	var f = Friends.new().setup(g)
	g.add_child(f)
	return [f, g]


func _free(pair: Array) -> void:
	(pair[1] as Node).free()


func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


func _markers(g) -> Dictionary:
	return (g.core as FakeCore).data.daily.counters


# The camp's shapes: the trunk cylinder and the block boxes of `level`, in
# world ground coordinates (the headless ground is y = 0). A child is 1.6 m
# tall and 0.4 m wide, counted with that clearance.
func _inside_camp(p: Vector3, level: int) -> bool:
	if _flat(p).distance_to(TreeHouse.SPOT) <= TreeHouse.TRUNK_R + 0.4:
		return true
	for b in TreeHouse.blocks_for(level):
		var c := Vector3(TreeHouse.SPOT.x + b.p.x, b.p.y, TreeHouse.SPOT.y + b.p.z)
		var h: Vector3 = b.s * 0.5
		if absf(p.x - c.x) < h.x + 0.4 and absf(p.z - c.z) < h.z + 0.4 \
				and p.y + 1.6 > c.y - h.y and p.y < c.y + h.y + 0.4:
			return true
	return false


# ------------------------------------------------------------ the data

func test_the_cast_table_has_visit_words() -> void:
	var bad := Cast.problems()
	check(bad.is_empty(), "cast.json problems: %s" % str(bad))
	for id in KIDS:
		var n: int = Cast.entry(id).get("lines_visit", []).size()
		check(n >= 3 and n <= 5, "%s has 3-5 visit lines (%d)" % [id, n])
		for t in Cast.entry(id).lines_visit:
			check(str(t).strip_edges() != "", "%s has an empty visit line" % id)


# ------------------------------------------------------------ whose turn

func test_one_of_the_three_each_day_in_turn() -> void:
	var seen := {}
	for d in 3:
		var v := Friends.visitor_of(10 + d)
		check(not seen.has(v), "%s is the visitor of day %d only once" % [v, 10 + d])
		seen[v] = true
	check(seen.size() == 3, "three days, three different visitors")
	check(Friends.visitor_of(13) == Friends.visitor_of(10), "the turn comes back round")


# ------------------------------------------------------------ the gate

func test_no_visit_without_a_level_two_camp() -> void:
	for level in [0, 1]:
		var pr: Array = _make(level, 900.0, 10)
		var f = pr[0]
		for i in 200:
			f.tick(0.25)
		check(f.base_level() == level, "the camp level reads %d (got %d)" % [level, f.base_level()])
		for id in KIDS:
			check(not f.is_visiting(id), "level %d: %s does not visit" % [level, id])
		check(_markers(pr[1]).is_empty(), "level %d: no visit marker spent" % level)
		_free(pr)


# ------------------------------------------------------------ the visit (AC-15.1)

func test_the_days_visitor_walks_to_the_camp() -> void:
	var pr: Array = _make(2, 900.0, 10) # core day 10 -> hoa
	var f = pr[0]
	var g = pr[1]
	g.player.position = Vector3(300.0, 0.0, 300.0) # far away: nothing to dodge
	for i in 400:
		f.tick(0.25)
	check(f.is_visiting("hoa"), "day 10 is hoa's visit")
	check(not f.is_visiting("ti") and not f.is_visiting("teo"), "only she comes")
	check(_flat(f.pos_of("hoa")).distance_to(Friends.visit_spot()) < 6.0,
			"she stands by the camp (%s)" % str(f.pos_of("hoa")))
	check(int(_markers(g).get("visit_hoa", 0)) == 1, "her visit marker is spent once")
	for id in ["ti", "teo"]:
		check(_flat(f.pos_of(id)).distance_to(Cast.spot(id, "field")) < 12.0,
				"%s keeps his day at the football ground" % id)
	_free(pr)


func test_the_visitor_never_stands_inside_the_camps_shapes() -> void:
	var spot := Friends.visit_spot()
	for l in 6:
		check(not _inside_camp(Vector3(spot.x, 0.0, spot.y), l),
				"the visit spot is clear of the level %d shapes" % l)
	var pr: Array = _make(2, 900.0, 10)
	var f = pr[0]
	var bad := ""
	for i in 400:
		f.tick(0.25)
		var p: Vector3 = f.pos_of("hoa")
		for l in 6:
			if _inside_camp(p, l):
				bad = "level %d at tick %d (%s)" % [l, i, str(p)]
	check(bad == "", "hoa stood inside a camp shape: " + bad)
	_free(pr)


# ------------------------------------------------------------ leaving (AC-15.4)

func test_he_leaves_on_time_at_night() -> void:
	var pr: Array = _make(2, 900.0, 10)
	var f = pr[0]
	var g = pr[1]
	for i in 400:
		f.tick(0.25)
	check(f.is_visiting("hoa"), "she visits in the afternoon")
	g.clock.m = 1145.0
	g.player.position = Vector3(500.0, 0.0, 500.0) # far and unseen: the walk home may snap
	for i in 40:
		f.tick(1.0)
	check(not f.is_visiting("hoa"), "the visit is over at 19:05")
	check(f.is_indoors("hoa"), "she is home for the night")
	# the same day coming back into the window never spends a second marker
	g.clock.m = 900.0
	for i in 200:
		f.tick(0.25)
	check(int(_markers(g).get("visit_hoa", 0)) == 1, "still one marker on the same day")
	_free(pr)


func test_the_next_day_is_someone_else() -> void:
	var pr: Array = _make(2, 900.0, 10)
	var f = pr[0]
	var g = pr[1]
	g.player.position = Vector3(300.0, 0.0, 300.0)
	for i in 400:
		f.tick(0.25)
	check(int(_markers(g).get("visit_hoa", 0)) == 1, "day 10 is hoa's")
	g.clock.day = 11
	g.clock.m = 900.0
	for i in 400:
		f.tick(0.25)
	check(f.is_visiting("teo"), "day 11 is teo's turn")
	check(int(_markers(g).get("visit_teo", 0)) == 1, "his marker")
	check(int(_markers(g).get("visit_hoa", 0)) == 0, "yesterday's marker rolled away with the day")
	_free(pr)


# ------------------------------------------------------------ talking (AC-15.1/15.2/15.3)

func test_visit_words_only_while_visiting() -> void:
	var pr: Array = _make(2, 900.0, 10)
	var f = pr[0]
	for i in 400:
		f.tick(0.25)
	check(Cast.entry("hoa").lines_visit.has(f.lines_for("hoa")[0]),
			"hoa's line at the camp is one of her visit lines")
	check(not Cast.entry("ti").lines_visit.has(f.lines_for("ti")[0]),
			"ti at the field keeps his idle words")
	_free(pr)


func test_talking_to_the_visitor_gives_affinity_once_a_day() -> void:
	var pr: Array = _make(2, 900.0, 10)
	var f = pr[0]
	var g = pr[1]
	for i in 400:
		f.tick(0.25)
	f.dialogue = FakeDialogue.new()
	g.player.position = f.pos_of("hoa") + Vector3(1.5, 0.0, 0.0)
	await f.talk("hoa")
	check(g.affinity.value("hoa") == 23, "the first talk of the day is +3 (got %d)" % g.affinity.value("hoa"))
	var said: Array = (f.dialogue as FakeDialogue).said
	check(said.size() == 1 and Cast.entry("hoa").lines_visit.has(said[0][0].get("text", "")),
			"she says her own visit words (%s)" % str(said))
	await f.talk("hoa")
	check(g.affinity.value("hoa") == 23, "the second talk the same day adds nothing (AC-15.3)")
	await f.talk("teo") # a friend who is not the visitor never greets for affinity
	check(g.affinity.value("teo") == 20, "teo at the field greets nobody (got %d)" % g.affinity.value("teo"))
	check((g.quest_tracker as FakeTracker).events.has({"type": "talk", "target": "hoa"}), "the tracker still hears the talk")
	_free(pr)


# ------------------------------------------------------------ the edges (E1, E19)

func test_an_upgrade_mid_visit_never_touches_the_player() -> void:
	var pr: Array = _make(2, 900.0, 10)
	var f = pr[0]
	var g = pr[1]
	for i in 400:
		f.tick(0.25)
	g.player.position = f.pos_of("hoa") + Vector3(2.0, 0.0, 0.0)
	var before: Vector3 = g.player.position
	var aff_before: int = g.affinity.value("hoa")
	(g.core as FakeCore).data["profile"]["base"] = {"level": 3, "built_day": 10}
	for i in 80:
		f.tick(0.25)
	check(f.is_visiting("hoa"), "the visit carries on through the rebuild")
	check(f.base_level() == 3, "the camp reads its new level")
	var p: Vector3 = f.pos_of("hoa")
	for l in 6:
		check(not _inside_camp(p, l), "she is clear of the level %d shapes (%s)" % [l, str(p)])
	check(g.player.position == before, "the player was not moved")
	check(g.affinity.value("hoa") == aff_before, "nothing else changed")
	check((g.audio as FakeAudio).played.is_empty(), "the visit plays no sound")
	_free(pr)


func test_no_spawn_on_the_player_and_a_missed_day_waits() -> void:
	# the child lies right where the visitor would stand (E19)
	var pr: Array = _make(2, 900.0, 10)
	var f = pr[0]
	var g = pr[1]
	var spot := Friends.visit_spot()
	g.player.position = Vector3(spot.x, 0.0, spot.y)
	var closest := 999.0
	for i in 400:
		f.tick(0.25)
		closest = minf(closest, _flat(f.pos_of("hoa")).distance_to(_flat(g.player.position)))
	check(f.is_visiting("hoa"), "she still comes")
	check(closest >= 0.8, "she never stood on the sleeping player (%.2f m)" % closest)
	check(_flat(f.pos_of("hoa")).distance_to(_flat(g.player.position)) >= 1.2,
			"and ends clear of him (%.2f m)" % _flat(f.pos_of("hoa")).distance_to(_flat(g.player.position)))
	_free(pr)
	# a day the window never opens: no marker spent, nobody came
	var q: Array = _make(2, 1200.0, 10)
	var f2 = q[0]
	var g2 = q[1]
	for i in 100:
		f2.tick(0.25)
	check(_markers(g2).is_empty(), "the slept-through day spent no marker")
	check(not f2.is_visiting("hoa"), "nobody came at night")
	_free(q)
	# the next day the turn has moved on
	var r: Array = _make(2, 900.0, 11)
	var f3 = r[0]
	var g3 = r[1]
	g3.player.position = Vector3(300.0, 0.0, 300.0)
	for i in 400:
		f3.tick(0.25)
	check(f3.is_visiting("teo"), "the next day it is teo who comes")
	check(int(_markers(g3).get("visit_hoa", 0)) == 0, "hoa's missed day stays unspent")
	_free(r)

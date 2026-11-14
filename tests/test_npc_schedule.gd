extends "res://tests/TestCase.gd"
# NPC daily schedules (village life): NpcSchedule's seeded day plans and the
# VillageNav road graph.

const S = preload("res://game/life/npc/NpcSchedule.gd")
const Nav = preload("res://game/life/npc/VillageNav.gd")

const INFO := {"home": "H95_68", "fields": ["field:0", "field:1"], "houses": ["H83_84", "S36", "V10_4"], "markets": 3, "rooms": ["1C", "4A", "5A"], "group": "g1"}


func test_same_day_is_reproducible() -> void:
	for role in S.ROLES:
		var a := S.day_plan(role, "Person_004", 120, INFO)
		var b := S.day_plan(role, "Person_004", 120, INFO)
		check(str(a) == str(b), "%s: same id + day gives the same plan" % role)


func test_days_and_people_differ() -> void:
	var differ_days := 0
	var differ_people := 0
	for role in ["farmer", "villager", "pupil", "walker", "clerk", "mother"]:
		if str(S.day_plan(role, "Person_004", 120, INFO)) != str(S.day_plan(role, "Person_004", 121, INFO)):
			differ_days += 1
		if str(S.day_plan(role, "Person_004", 120, INFO)) != str(S.day_plan(role, "Person_007", 120, INFO)):
			differ_people += 1
	check(differ_days == 6, "every role's plan changes from one day to the next (%d/6)" % differ_days)
	check(differ_people == 6, "two NPCs of a role have different days (%d/6)" % differ_people)


func test_rand_is_in_range_and_spread() -> void:
	var lo := 1.0
	var hi := 0.0
	var sum := 0.0
	for i in 400:
		var r := S.rand("Person_%03d" % i, 7, "x")
		lo = minf(lo, r)
		hi = maxf(hi, r)
		sum += r
	check(lo >= 0.0 and hi < 1.0, "rand stays in [0, 1)")
	check(lo < 0.05 and hi > 0.95 and absf(sum / 400.0 - 0.5) < 0.06, "rand is spread over [0, 1) (lo %.3f hi %.3f mean %.3f)" % [lo, hi, sum / 400.0])


func test_plans_are_sorted_and_start_at_midnight() -> void:
	for role in S.ROLES:
		for day in [0, 5, 300]:
			var plan := S.day_plan(role, "Person_010", day, INFO)
			check(float(plan[0].start) == 0.0, "%s day %d: the plan starts at 00:00" % [role, day])
			for i in range(1, plan.size()):
				check(float(plan[i].start) >= float(plan[i - 1].start), "%s day %d: segments are in time order" % [role, day])
				check(float(plan[i].start) < 1440.0, "%s: every segment starts within the day" % role)


func test_pupils_go_to_school_and_home() -> void:
	for day in range(0, 30):
		for id in ["Person_023", "Person_031", "Person_039"]:
			var early := S.plan_at("pupil", id, day, 300.0, INFO)
			check(early.act == "indoors" and early.dest == "home", "a pupil is at home asleep at 05:00")
			var morning := S.plan_at("pupil", id, day, 420.0, INFO) # 07:00
			check(morning.dest == "school_yard" or str(morning.dest).begins_with("class:"), "at 07:00 a pupil is bound for school (%s)" % morning.dest)
			var lesson := S.plan_at("pupil", id, day, 600.0, INFO)
			check(lesson.dest == "school_yard" or str(lesson.dest).begins_with("class:"), "at 10:00 a pupil is at school")
			var evening := S.plan_at("pupil", id, day, 1050.0, INFO) # 17:30
			check(evening.dest == "yard", "after 17:00 a pupil has gone home (%s)" % evening.dest)
			var night := S.plan_at("pupil", id, day, 1260.0, INFO)
			check(night.act == "indoors" and night.dest == "home", "at 21:00 a pupil is indoors at home")


func test_pupil_leave_times_vary_20_to_40_minutes() -> void:
	var lo := INF
	var hi := -INF
	for day in 60:
		var plan := S.day_plan("pupil", "Person_025", day, {"group": "g%d" % (day % 3)})
		var leave := float(plan[1].start)
		lo = minf(lo, leave)
		hi = maxf(hi, leave)
	check(lo >= 380.0 and hi <= 418.0, "pupils leave home between 06:20 and 06:58 (%.0f..%.0f)" % [lo, hi])
	check(hi - lo >= 20.0, "the leave time varies by 20+ minutes over the days (%.0f)" % (hi - lo))


func test_pupils_of_a_group_leave_together() -> void:
	var a := float(S.day_plan("pupil", "Person_023", 44, {"group": "town_w"})[1].start)
	var b := float(S.day_plan("pupil", "Person_027", 44, {"group": "town_w"})[1].start)
	check(absf(a - b) <= 2.0, "two pupils of one group set off within 2 min (%.0f / %.0f)" % [a, b])


func test_some_pupils_are_in_class() -> void:
	var in_class := 0
	var in_yard := 0
	for i in 12:
		var seg := S.plan_at("pupil", "Person_%03d" % (22 + i), 9, 560.0, INFO)
		if str(seg.dest).begins_with("class:"):
			in_class += 1
		elif seg.dest == "school_yard":
			in_yard += 1
	check(in_class > 0 and in_yard > 0, "during a lesson some pupils are in class and some in the yard (%d / %d)" % [in_class, in_yard])


func test_farmers_work_the_fields() -> void:
	for day in 40:
		var seg := S.plan_at("farmer", "Person_005", day, 540.0, INFO) # 09:00
		check(seg.act == "work" and str(seg.dest).begins_with("field:"), "at 09:00 a farmer works a field (%s %s)" % [seg.act, seg.dest])
		var night := S.plan_at("farmer", "Person_005", day, 1260.0, INFO)
		check(night.act == "indoors", "at 21:00 a farmer is indoors")
		var dawn := S.plan_at("farmer", "Person_005", day, 320.0, INFO)
		check(dawn.act == "indoors", "at 05:20 a farmer is still at home")


func test_farmers_fields_vary_by_day() -> void:
	var seen := {}
	for day in 20:
		seen[S.plan_at("farmer", "Person_006", day, 540.0, INFO).dest] = true
	check(seen.size() == 2, "a farmer works both of their fields on different days (%s)" % [seen.keys()])


func test_villagers_go_out_and_come_home() -> void:
	var dests := {}
	for day in 20:
		for role in ["villager", "walker"]:
			var night := S.plan_at(role, "Person_002", day, 1260.0, INFO)
			check(night.act == "indoors" and night.dest == "home", "%s: at 21:00 indoors at home" % role)
			for m in [480.0, 540.0, 600.0, 840.0, 900.0]:
				dests[str(S.plan_at(role, "Person_002", day, m, INFO).act)] = true
	for act in ["market", "visit", "stroll"]:
		check(dests.has(act), "villagers' errands include %s (%s)" % [act, dests.keys()])


func test_clerk_shift() -> void:
	for day in 20:
		check(S.plan_at("clerk", "Person_036", day, 540.0).act == "shop", "a clerk is at the counter at 09:00")
		check(S.plan_at("clerk", "Person_036", day, 1000.0).act == "shop", "a clerk is at the counter at 16:40")
		check(S.plan_at("clerk", "Person_036", day, 1200.0).act == "indoors", "a clerk has shut up shop by 20:00")
		check(S.plan_at("clerk", "Person_036", day, 300.0).act == "indoors", "a clerk is not at work at 05:00")


func test_mother_stays_home() -> void:
	var acts := {}
	for day in 10:
		for m in range(0, 1440, 20):
			var seg := S.plan_at("mother", "me", day, float(m))
			check(seg.dest in ["door", "yard", "garden"], "Mẹ stays at home (%s)" % seg.dest)
			acts[seg.act] = true
	check(acts.has("garden") and acts.has("yard") and acts.has("door"), "Mẹ moves between the door, the yard and the garden")


func test_cyclists() -> void:
	for day in 10:
		var kid := S.plan_at("cyclist_kid", "Xe_0", day, 600.0, INFO)
		check(kid.dest == "school_gate_in", "a kid on a bike is at school at 10:00")
		check(S.plan_at("cyclist_kid", "Xe_0", day, 1260.0, INFO).act == "indoors", "a kid on a bike is home at 21:00")
		check(S.plan_at("cyclist_adult", "Xe_3", day, 1300.0, INFO).dest == "home", "an adult cyclist is home at night")
	var rides := 0
	for m in range(420, 1080, 10):
		if S.plan_at("cyclist_adult", "Xe_3", 3, float(m), INFO).act == "ride":
			rides += 1
	check(rides > 3, "an adult cyclist rides several errands in a day (%d samples)" % rides)


# --- VillageNav ---

func _nav() -> Nav:
	var n := Nav.new()
	n.build()
	return n


func test_nav_every_place_is_reachable() -> void:
	var n := _nav()
	var missing: Array = n.unreachable_from("school_gate")
	check(missing.is_empty(), "every place is reachable from the school gate (missing %s)" % [missing])
	check(n.places.size() > 40, "the graph has the houses, shops, fields and school (%d places)" % n.places.size())
	for key in ["market:0", "market:1", "market:2", "field:0", "field:2", "school_yard", "class:4A", "S23", "V12_16", "H95_68"]:
		check(n.has_place(key), "place %s exists" % key)


func test_nav_routes_stay_on_roads() -> void:
	var n := _nav()
	var froms := [Vector2(-98.2, -32.0), Vector2(-53.3, 48.0), Vector2(-10.0, 31.3), Vector2(-8.7, -16.0)]
	var worst := 0.0
	for from in froms:
		for key in ["school_gate", "market:1", "field:2", "H69_116"]:
			var line: PackedVector2Array = n.route(from, n.places[key], Nav.PED_GAP)
			check(line.size() >= 2, "a route from %s to %s exists" % [from, key])
			check(line[line.size() - 1].distance_to(n.place_pos(key)) < 0.01, "the route ends at %s" % key)
			# every metre of it (but the first and last legs: door / place) is on a road
			for i in range(1, line.size() - 2):
				var seg := line[i].distance_to(line[i + 1])
				var k := 0.0
				while k <= seg:
					worst = maxf(worst, n.dist_to_road(line[i].lerp(line[i + 1], k / maxf(seg, 0.001))))
					k += 1.0
	check(worst <= 3.5, "routes keep within the road's width (worst %.2f m off a centreline)" % worst)


func test_nav_keeps_right() -> void:
	var n := _nav()
	# along the top road westward: the right-hand edge is north (-z)
	var west: PackedVector2Array = n.route(Vector2(-10.5, 23.8), n.places["market:0"], Nav.PED_GAP)
	var mid := Nav.point_along(west, 8.0)
	check(mid.y > 26.0, "walking west past the shops keeps to the south verge, not through the shopfronts (z %.2f)" % mid.y)
	var grid: PackedVector2Array = n.route(Vector2(-76.0, 40.0), n.places["H83_68"], Nav.PED_GAP)
	var mid3 := Nav.point_along(grid, 10.0)
	check(mid3.x > -76.0 + 2.5, "walking north (-z) up a town road keeps to its east edge (x %.2f)" % mid3.x)
	var east: PackedVector2Array = n.route(Vector2(-44.0, 23.6), n.places["market:2"], Nav.PED_GAP)
	var mid2 := Nav.point_along(east, 8.0)
	check(mid2.y > 24.3, "walking east keeps to the south edge (z %.2f)" % mid2.y)


func test_nav_offset_line_and_along() -> void:
	var line := Nav.offset_line([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)], [0.0, 2.0, 0.0])
	check(line.size() == 3, "offset keeps the corner")
	near(line[1].x, 8.0, "corner pushed right of travel (x)", 0.01)
	near(line[1].y, 2.0, "corner pushed right of travel (z)", 0.01)
	var p := Nav.point_along(PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)]), 6.0)
	check(p.distance_to(Vector2(4, 2)) < 0.001, "point_along walks the polyline")
	near(Nav.length_of(PackedVector2Array([Vector2(0, 0), Vector2(3, 4)])), 5.0, "length_of")


func test_nav_off_traffic() -> void:
	# the bus's lane on the town road (x -50.25): out to its edge
	var p := Nav.off_traffic(Vector2(-51.5, 10.0))
	check(absf(p.x + 50.25) >= 3.45 and absf(p.y - 10.0) < 0.01, "a spot in the town road moves out of the traffic (%s)" % p)
	check(Nav.in_traffic(Vector2(-10.0, 23.0)), "the top road's lane is traffic")
	check(not Nav.in_traffic(Vector2(-10.0, 20.4)), "the shop counter strip is clear of it")
	var q := Vector2(-30.0, 5.0)
	check(Nav.off_traffic(q) == q, "a yard away from the roads stays put")
	check(not Nav.in_traffic(Vector2(Nav.SHOP_X[1], Nav.SHOP_STAND_Z[0])) and not Nav.in_traffic(Vector2(Nav.SHOP_X[1], Nav.SHOP_STAND_Z[1])), "customers stand clear of the traffic")
	for h in Nav.houses():
		check(not Nav.in_traffic(Vector2(h[1], h[2])), "house %s's door is clear of the traffic" % h[0])

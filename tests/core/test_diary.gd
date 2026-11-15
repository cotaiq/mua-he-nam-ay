extends "res://tests/TestCase.gd"
# W1.14: the diary — the 9 templates live in diary.json (AC-08.4), the day
# buffer keeps exactly one line per day with the most notable event
# (AC-08.1), empty days have none (AC-08.2), history keeps 30 (AC-08.3), and
# the three-day case of §3.4 renders right (AC-08.5). diary_note / diary_write
# run through the real LocalService.

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const DiaryActions = preload("res://game/core/actions/DiaryActions.gd")
const DiaryRules = preload("res://game/core/DiaryRules.gd")
const DataStore = preload("res://game/core/DataStore.gd")


func _svc(day := 812):
	var s = LocalService.new().setup(CoreState.new(), null)
	s.today = func() -> int: return day
	DiaryActions.register(s)
	return s


func _note(s, key: String, args):
	return s.request_now("diary_note", {"key": key, "args": args})


func _buffer(s) -> Dictionary:
	var v = s.state.get_at("profile/diary_day", null)
	return v if v is Dictionary else {}


func _history(s) -> Array:
	var v = s.state.get_at("profile/diary", [])
	return v if v is Array else []


# ---- the data (AC-08.4): the sentences are data, not code

func test_templates_in_data() -> void:
	DataStore.clear_cache()
	var keys := DiaryRules.events().keys()
	check(keys.size() == 9, "9 templates (%s)" % str(keys))
	for wanted in ["story_done", "caught_fish", "opened_chest", "fainted", "picked_herb",
			"harvested", "school_day", "picked_fruit", "new_album"]:
		check(DiaryRules.events().has(wanted), "%s in diary.json" % wanted)
	check(DiaryRules.keep() == 30, "keep is 30")
	# the sentences live in the data: no template text is hardcoded in game/
	for key in DiaryRules.events():
		var frag: String = str(DiaryRules.events()[key].get("text", "")).substr(16, 24)
		for path in _game_scripts():
			if FileAccess.get_file_as_string(path).contains(frag):
				check(false, "%s's text is also in %s (it must live only in diary.json)" % [key, path])
	check(true, "no template text in code")


func _game_scripts() -> Array[String]:
	var out: Array[String] = []
	_scan("res://game", out)
	return out


func _scan(dir_path: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir_path.path_join(f))
	for sub in d.get_directories():
		_scan(dir_path.path_join(sub), out)


func _broken_table(kind: int) -> Dictionary:
	var t: Dictionary = DataStore.table("diary").duplicate(true)
	match kind:
		0:
			t["keep"] = 29
		1:
			t["events"] = {"caught_fish": {"priority": 900, "merge": "count", "text": "x", "args": {}}}
		2:
			t["events"] = {"caught_fish": {"priority": 90, "merge": "sums", "text": "x", "args": {}}}
		3:
			t["events"] = {"caught_fish": {"priority": 90, "merge": "count", "text": "Trời {weather}. {fish}.", "args": {"fish": "float2"}}}
		4:
			t["events"] = {"caught_fish": {"priority": 90, "merge": "count", "text": "Trời {weather}. {n} {fish} {kg}.", "args": {"n": "int", "fish": "item"}}}
	return t


func test_data_has_no_problems() -> void:
	DataStore.clear_cache()
	var p := DiaryRules.diary_problems_in(DataStore.table("diary"))
	check(p.is_empty(), "diary.json clean (%s)" % str(p))
	for kind in 5:
		check(not DiaryRules.diary_problems_in(_broken_table(kind)).is_empty(), "broken diary kind %d flagged" % kind)


# ---- the buffer: one line per day, the most notable event (AC-08.1)

func test_one_line_next_morning() -> void:
	var s = _svc(812)
	_note(s, "caught_fish", {"n": 1, "fish": "ca_loc", "kg": 1.2})
	_note(s, "caught_fish", {"n": 1, "fish": "ca_chep", "kg": 2.4})
	_note(s, "picked_herb", {"herb": "linh_chi"})
	_note(s, "new_album", {"n": 1, "first": "ca_loc"})
	s.today = func() -> int: return 813 # the rollover is the next morning
	var w: Dictionary = s.request_now("diary_write")
	check(bool(w.get("added", false)), "yesterday closed")
	check(_history(s).size() == 1, "one line for the whole day (%d)" % _history(s).size())
	var line: Dictionary = _history(s)[0]
	check(int(line.day) == 812 and str(line.key) == "caught_fish", "the 90-priority catch beats the herb and the album (%s)" % str(line))
	check(int(line.args.n) == 2 and absf(float(line.args.kg) - 2.4) < 0.01 and str(line.args.fish) == "ca_chep", "merged: n sums, kg max and its fish (%s)" % str(line.args))


func test_empty_day_no_line() -> void:
	var s = _svc(812)
	var w: Dictionary = s.request_now("diary_write")
	check(w.ok and not bool(w.get("added", true)), "an empty day adds nothing")
	check(_history(s).is_empty(), "no line")


func test_keep_30() -> void:
	var s = _svc(812)
	for d in 31:
		s.today = func() -> int: return 800 + d
		_note(s, "school_day", {"correct": 5, "total": 10})
		s.today = func() -> int: return 801 + d # the next 6:00
		s.request_now("diary_write")
	var lines := _history(s)
	check(lines.size() == 30, "30 lines kept (%d)" % lines.size())
	check(int(lines[0].day) == 801, "the oldest (800) was cut (%d)" % int(lines[0].day))
	check(int(lines[-1].day) == 830, "the newest stays (%d)" % int(lines[-1].day))


func test_three_days() -> void:
	var s = _svc(812)
	# day 812: three fish, the heaviest 2.4 kg, plus a basket of rau muống
	_note(s, "caught_fish", {"n": 2, "fish": "ca_loc", "kg": 1.0})
	_note(s, "caught_fish", {"n": 1, "fish": "ca_loc", "kg": 2.4})
	_note(s, "harvested", {"n": 3, "crop": "rau_muong"})
	s.today = func() -> int: return 813
	s.request_now("diary_write") # 813 itself: nothing happened
	s.today = func() -> int: return 814
	_note(s, "opened_chest", {"loot": "1 trang Định thân"})
	s.today = func() -> int: return 815
	s.request_now("diary_write")
	var lines := _history(s)
	check(lines.size() == 2, "two lines for three days (%d)" % lines.size())
	check(int(lines[0].day) == 812 and int(lines[1].day) == 814, "the empty day has none, the order holds")
	var t0: String = DiaryRules.render(lines[0])
	var t1: String = DiaryRules.render(lines[1])
	check(t0.begins_with("Trời ") and t0.contains("Câu được 3 con cá; con to nhất là Cá lóc, 2.4 kg."), "day 812 rendered (%s)" % t0)
	check(t1.contains("Mở hòm trong hang, nhận được 1 trang Định thân."), "day 814 rendered (%s)" % t1)


# ---- handler edges

func test_bad_key_and_args() -> void:
	var s = _svc(812)
	check(_note(s, "bit_mat", {}).error == "bad_key", "unknown key")
	check(_note(s, "caught_fish", "rác").error == "bad_args", "args must be an object")
	check(s.request_now("diary_note", {"args": {}}).error == "bad_key", "no key")
	check(_buffer(s).is_empty(), "nothing buffered on refusals")


func test_lower_priority_loses_silently() -> void:
	var s = _svc(812)
	_note(s, "caught_fish", {"n": 1, "fish": "ca_ro", "kg": 0.2})
	var r: Dictionary = _note(s, "new_album", {"n": 1, "first": "ca_ro"})
	check(r.ok and not bool(r.get("stored", true)), "the weaker event does not displace the day")
	check(str(_buffer(s).get("key", "")) == "caught_fish", "the catch keeps the day")
	# equal priority: the earlier arrival wins
	var r2: Dictionary = _note(s, "new_album", {"n": 1, "first": "ca_ro"})
	check(not bool(r2.get("stored", true)), "a same-key note merges, a lower priority never does")


func test_write_twice_and_today_waits() -> void:
	var s = _svc(812)
	_note(s, "fainted", {"enemy": "Chó dữ"})
	s.today = func() -> int: return 813 # next morning
	var first: Dictionary = s.request_now("diary_write")
	check(bool(first.get("added", false)), "first write adds")
	var again: Dictionary = s.request_now("diary_write")
	check(not bool(again.get("added", true)), "second write the same morning adds nothing")
	# a buffer of TODAY is not closed by a same-day write
	_note(s, "picked_fruit", {"fruit": "xoai"})
	var same_day: Dictionary = s.request_now("diary_write")
	check(not bool(same_day.get("added", true)), "today's buffer waits for tomorrow")
	check(str(_buffer(s).get("key", "")) == "picked_fruit", "today's buffer is kept")


func test_weather_and_names_render() -> void:
	var line := {"day": 0, "key": "harvested", "args": {"n": 4, "crop": "bi_ngo"}}
	var text: String = DiaryRules.render(line)
	check(text.contains("thu được 4 Bí ngô"), "an album id renders its Vietnamese name (%s)" % text)
	for code in ["nang", "mua", "nom", "bao"]:
		check(DiaryRules.weather_text(code) != code, "%s is translated" % code)
	var page_line := {"day": 5, "key": "opened_chest", "args": {"loot": "1 trang Định thân"}}
	check(DiaryRules.render(page_line).contains("nhận được 1 trang Định thân."), "text args pass through")


func test_new_album_notes_through_the_album_door() -> void:
	# note() buffers a new_album line when the album grows (spec §3.2).
	var AlbumActions = preload("res://game/core/actions/AlbumActions.gd")
	var s = LocalService.new().setup(CoreState.new(), null)
	s.today = func() -> int: return 812
	AlbumActions.register(s)
	DiaryActions.register(s)
	var game := {"service": s}
	AlbumActions.note(game, "ca", "ca_tre", "ao làng")
	check(str(_buffer(s).get("key", "")) == "new_album", "a first encounter buffers new_album")
	AlbumActions.note(game, "ca", "ca_tre", "ao làng") # already met: no diary line
	check(int(_buffer(s).get("args", {}).get("n", 0)) == 1, "the second encounter does not double it")
	var text: String = DiaryRules.render(_buffer(s))
	check(text.contains("Dán thêm 1 mục vào sổ, có Cá trê."), "rendered (%s)" % text)

extends "res://tests/TestCase.gd"
# QA adversarial (W1.13, AC-07.3 / spec §2.4): the one-door guard around
# profile/album and profile/diary — rewritten 15/11/2026 per the W1 verdict
# (game-review-w1/verdict-w1.md, mục (c)): the 13 old red checks demanded
# more than the spec does, the product code was right. Three groups:
#
#   1. Runtime: LocalService validates PATHS, not callers — every handler
#      registered on it is equal before _validate, which cannot see which
#      file a handler lives in. §2.4 chose the source-scan door for exactly
#      that reason. A rogue handler's writes DO land; pinned below as a
#      known limitation, and the paths refused today stay covered as
#      regression.
#   2. Scan-guard blind spots a text grep cannot see (split string,
#      variable path): known limitations accepted by the spec — asserted as
#      such, covered by code review, not by this test.
#   3. Forms a text scan CAN catch (space between call and paren, dot
#      access): real checks that run the REAL guard. RED until the guard's
#      regex upgrade lands on main (@SWE-Builder), GREEN right after —
#      do not relax them.
#
# The guard is probed through its own code (tests/core/test_album_guards.gd):
# no copy of its patterns lives here, so these checks can never drift from
# what actually runs on main.

const CoreState = preload("res://game/core/CoreState.gd")
const LocalService = preload("res://game/core/LocalService.gd")
const Events = preload("res://game/core/Events.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")
const DiaryActions = preload("res://game/core/actions/DiaryActions.gd")
# The real §2.4 guard, not a mirror of it.
const Guard = preload("res://tests/core/test_album_guards.gd")

const PROBE := "res://game/core/actions/_qa_guard_probe.gd"


func _svc():
	var s = LocalService.new().setup(CoreState.new(), null)
	s.today = func() -> int: return 812
	AlbumActions.register(s)
	DiaryActions.register(s)
	return s


func _reg(s, events: Array) -> void:
	s.register("rogue", func(_svc, _p: Dictionary) -> Dictionary: return {"ok": true, "events": events})


# ---- 1. the runtime cannot tell callers apart (known limitation, §2.4) ----

# Every registered handler is equal before _validate, which checks paths
# only — the runtime cannot refuse "a handler from outside AlbumActions.gd".
# This test pins that documented limitation (verdict (c), row 1) by
# asserting what a rogue handler CAN do today; what is still refused is the
# regression in test_other_state_paths_stay_blocked below.
func test_runtime_cannot_tell_callers_apart() -> void:
	var s = _svc()
	# a sighting nobody saw, forged by a handler from another file
	_reg(s, [Events.put("profile/album/ca/rogue_id", {"day": 1, "place": "forged"})])
	var r: Dictionary = s.request_now("rogue")
	check(r.ok, "KNOWN LIMITATION (verdict (c) F2): the request is accepted — the runtime checks paths, not callers")
	check(s.state.get_at("profile/album/ca/rogue_id", null) is Dictionary, "KNOWN LIMITATION: the forged sighting lands (the scan guard is the §2.4 door)")
	# the whole tab can be replaced from another file
	_reg(s, [Events.put("profile/album/ca", {})])
	r = s.request_now("rogue")
	check(r.ok and s.state.get_at("profile/album/ca/rogue_id", null) == null, "KNOWN LIMITATION: another file's handler can wipe the whole tab")
	# the one legal door still works after all of that
	var honest: Dictionary = s.request_now("album_see", {"kind": "ca", "id": "ca_loc"})
	check(honest.ok and bool(honest.get("is_new", false)), "AlbumActions itself still writes through its door")
	# a story stamp nobody earned
	_reg(s, [Events.put("profile/album/tem/tem_truyen_soi", {"day": 1, "place": ""})])
	r = s.request_now("rogue")
	check(r.ok and (s.state.get_at("profile/album/tem/tem_truyen_soi", null) is Dictionary), "KNOWN LIMITATION: a story stamp nobody earned can be forged")
	# the diary's two whole-state paths (writable-exact, W1.14)
	s.state.set_at("profile/diary", [{"day": 811, "key": "fainted", "args": {"enemy": "Chó dữ"}}])
	_reg(s, [Events.put("profile/diary", [])])
	r = s.request_now("rogue")
	check(r.ok and (s.state.get_at("profile/diary", []) as Array).is_empty(), "KNOWN LIMITATION: the whole diary history can be wiped (profile/diary is writable-exact)")
	_reg(s, [Events.put("profile/diary_day", {"day": 812, "key": "fainted", "args": {"enemy": "x"}})])
	r = s.request_now("rogue")
	check(r.ok and (s.state.get_at("profile/diary_day", {}) is Dictionary), "KNOWN LIMITATION: the day buffer can be written (profile/diary_day is writable-exact)")


# ---- the reads that must stay open ----

func test_reads_stay_open() -> void:
	var s = _svc()
	s.request_now("album_see", {"kind": "ca", "id": "ca_ro"})
	s.request_now("diary_note", {"key": "fainted", "args": {"enemy": "x"}})
	check(s.state.get_at("profile/album/ca/ca_ro", null) is Dictionary, "any file may read the album through get_at")
	check(s.state.get_at("profile/diary", []) is Array, "any file may read the diary")
	check(s.state.get_at("profile/diary_day", {}) is Dictionary, "any file may read the day buffer")


# ---- what is blocked today stays blocked (regression) ----

func test_other_state_paths_stay_blocked() -> void:
	var s = _svc()
	for p in ["season/stamps", "profile/xu", "version", "profile/album", "profile/album/", "profile/diary2/x", ""]:
		_reg(s, [Events.put(p, 5)])
		var r: Dictionary = s.request_now("rogue")
		check(not r.ok and r.error == "bad_path", "path [%s] refused (%s)" % [p, str(r.error)])


# ---- 2/3. the source-scan guard itself ----

func _write_probe(content: String) -> bool:
	var f := FileAccess.open(PROBE, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string("extends RefCounted\nfunc evil():\n\t" + content + "\n")
	f.close()
	return true


func _remove_probe() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PROBE))


# Runs the REAL §2.4 guard — tests/core/test_album_guards.gd, the same code
# the main suite runs — against the tree with the probe in place, and says
# whether it flags the probe file. No pattern copy lives here: when the
# guard's regex upgrade lands on main, the checks below follow it alone.
func _guard_flags_probe() -> bool:
	var g = Guard.new()
	g.current = "album_guards::adv_probe"
	g.test_no_direct_album_state_access()
	g.test_state_path_lives_in_album_actions_alone()
	g.test_album_see_is_requested_from_album_actions_alone()
	for failure in g.failures:
		if failure.contains("_qa_guard_probe"):
			return true
	return false


# A new file in game/ that writes the album path — the real guard must flag
# it (the runtime cannot know the caller, so the scan is the only door).
func test_source_guard_catches_a_real_violator() -> void:
	if not _write_probe("Events.put(\"profile/album/ca/x\", 1)"):
		check(false, "cannot write the probe file (res:// read-only here)")
		return
	check(_guard_flags_probe(), "the scan guard flags a new writer in game/")
	if not _write_probe("core.data[\"profile\"][\"album\"] = {}"):
		check(false, "cannot write the probe file")
		return
	check(_guard_flags_probe(), "the scan guard flags a direct core.data write")
	_remove_probe()
	check(not _guard_flags_probe(), "the tree is clean again after the probe")


# Group 3 (verdict (c), row 2): the forms a text scan CAN catch — a space
# between the call and its paren, and dot access instead of brackets. The
# guard must catch both once its regex upgrade (put\s*\(\s*"profile/album"
# for all five calls, plus a core.data.profile.album pattern) is on main.
# RED until @SWE-Builder pushes that upgrade — GREEN the moment it lands.
func test_source_guard_catches_space_and_dot_forms() -> void:
	var forms := {
		"space between call and paren": "Events.put( \"profile/album/ca/x\", 1)",
		"dot access": "core.data.profile.album = {}",
	}
	for label in forms:
		if not _write_probe(forms[label]):
			check(false, "cannot write the probe file")
			return
		check(_guard_flags_probe(), "the guard catches the '%s' form (needs the §2.4 regex upgrade on main)" % label)
	_remove_probe()


# Group 2 (verdict (c), row 3): a text grep has no constant folding, so a
# path split across strings or built through a variable is invisible to it.
# §2.4 accepted that blind spot when it chose a source scan as the door;
# the residual risk is mitigated by code review, not by this test. Pinned
# here as known limitations: if a future guard upgrade starts catching
# these forms, this test turns red and spec §2.4 + verdict (c) must be
# revisited first.
func test_source_guard_blind_spots_are_known_limitations() -> void:
	var forms := {
		"split string": "Events.put(\"profile/\" + \"album/ca/x\", 1)",
		"variable path": "var p := \"profile/album/ca/x\"\n\tEvents.put(p, 1)",
	}
	for label in forms:
		if not _write_probe(forms[label]):
			check(false, "cannot write the probe file")
			return
		check(not _guard_flags_probe(), "KNOWN LIMITATION (§2.4, verdict (c) F3): the '%s' form is beyond a text scan — accepted, covered by code review" % label)
	_remove_probe()


# GDScript has no privacy: a direct core.data write lands at runtime. The
# scan guard above is the only door — documented, not fixable at runtime.
func test_direct_core_data_write_cannot_be_runtime_blocked() -> void:
	var core := CoreState.new()
	core.data["profile"]["album"] = {"ca": {"rogue": {"day": 1, "place": ""}}}
	check(core.get_at("profile/album/ca/rogue", null) is Dictionary, "a direct write lands — the scan guard is the only door")

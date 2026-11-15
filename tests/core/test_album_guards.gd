extends "res://tests/TestCase.gd"
# W1.13: the one-door guards of R1-ALBUM-DIARY-SPEC §2.4, as source greps over
# game/**/*.gd (AC-07.3):
#   1. nobody outside AlbumActions.gd touches core.data["profile"]["album"];
#   2. the state path "profile/album/" is named in AlbumActions.gd alone;
#   3. the album_see request is issued from AlbumActions.gd alone (every
#      hook goes through its note()).

const ALBUM_ACTIONS := "res://game/core/actions/AlbumActions.gd"
# Writes name the path through these calls; AlbumActions.gd alone may use them
# (spec §2.4 row 2). Reads are not banned: the panel displays the album once
# on open (get_at, W1.12) and CONTRACTS.md lets everyone read state — the one
# door rule (AC-07.3) is about writes.
# F3 (verdict (c)): regexes, not literals — whitespace between the call and
# the paren ('put ( "profile/album…') must not slip the grep.
const WRITE_PATTERNS := [
	"put\\s*\\(\\s*\"profile/album", "add\\s*\\(\\s*\"profile/album", "set_at\\s*\\(\\s*\"profile/album",
	"add_int\\s*\\(\\s*\"profile/album", "erase\\s*\\(\\s*\"profile/album",
]


func _scripts() -> Array[String]:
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


func _text(path: String) -> String:
	return FileAccess.get_file_as_string(path)


# F3 (verdict (c)): returns the matched write, "" when the text holds no
# album write — the patterns allow whitespace between call and paren.
func _album_write_in(text: String) -> String:
	for pattern in WRITE_PATTERNS:
		var re := RegEx.new()
		if re.compile(pattern) != OK:
			check(false, "bad WRITE_PATTERN regex: %s" % pattern)
			continue
		var m := re.search(text)
		if m != null:
			return m.get_string()
	return ""


func _is_direct_album_access(text: String) -> bool:
	# F3 (verdict (c)): dot access joins the banned bracket form.
	return text.contains("core.data[\"profile\"][\"album\"]") or text.contains("core.data.profile.album")


func test_no_direct_album_state_access() -> void:
	for path in _scripts():
		if _is_direct_album_access(_text(path)):
			check(false, "%s reads the album state directly (AC-07.3)" % path)
	check(true, "no direct profile album access")


func test_state_path_lives_in_album_actions_alone() -> void:
	for path in _scripts():
		if path == ALBUM_ACTIONS:
			continue
		var hit := _album_write_in(_text(path))
		if hit != "":
			check(false, "%s writes the album state with '%s' (only AlbumActions.gd may)" % [path, hit])
	check(true, "album writes are AlbumActions.gd's alone")


func test_album_see_is_requested_from_album_actions_alone() -> void:
	for path in _scripts():
		if path == ALBUM_ACTIONS:
			continue
		if _text(path).contains("album_see"):
			check(false, "%s calls album_see itself (go through AlbumActions.note)" % path)
	check(true, "album_see goes through the one door")


# F3 (verdict (c)) locks: the two forms the old literal grep missed must stay
# caught — these go red if someone reverts the patterns to plain literals.


func test_write_guard_catches_whitespace_between_call_and_paren() -> void:
	var hit := _album_write_in("	core.data.put (\"profile/album/stamps/1\", true)")
	check(hit != "", "a write split by whitespace ('put ( \"profile/album…') is caught")


func test_direct_access_guard_catches_dot_access() -> void:
	check(_is_direct_album_access("	core.data.profile.album[\"tem\"] = {}"), "dot access core.data.profile.album is caught like the bracket form")

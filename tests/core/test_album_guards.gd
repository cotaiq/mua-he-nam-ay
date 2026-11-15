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
const WRITE_PATTERNS := [
	"put(\"profile/album", "add(\"profile/album", "set_at(\"profile/album",
	"add_int(\"profile/album", "erase(\"profile/album",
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


func test_no_direct_album_state_access() -> void:
	for path in _scripts():
		if _text(path).contains("core.data[\"profile\"][\"album\"]"):
			check(false, "%s reads the album state directly (AC-07.3)" % path)
	check(true, "no direct profile album access")


func test_state_path_lives_in_album_actions_alone() -> void:
	for path in _scripts():
		if path == ALBUM_ACTIONS:
			continue
		var text := _text(path)
		for pattern in WRITE_PATTERNS:
			if text.contains(pattern):
				check(false, "%s writes the album state with '%s' (only AlbumActions.gd may)" % [path, pattern])
	check(true, "album writes are AlbumActions.gd's alone")


func test_album_see_is_requested_from_album_actions_alone() -> void:
	for path in _scripts():
		if path == ALBUM_ACTIONS:
			continue
		if _text(path).contains("album_see"):
			check(false, "%s calls album_see itself (go through AlbumActions.note)" % path)
	check(true, "album_see goes through the one door")

extends RefCounted
# game/core/actions/ProfileActions.gd (plan 6, S4): who the child is.
#
#   profile_set {name, gender}: the character creation screen. name is 1-16
#   characters (letters of any script, digits and spaces; the edges are
#   trimmed), gender is "boy" or "girl". Errors: bad_name, bad_gender. Events:
#   put profile/name, put profile/gender (the only two profile fields a handler
#   may write besides reputation: LocalService.WRITABLE_EXACT). Nothing else in
#   params is read.

const Events = preload("res://game/core/Events.gd")

const NAME_MIN := 1
const NAME_MAX := 16
const GENDERS := ["boy", "girl"]

static var _letters: RegEx = null


static func register(service) -> void:
	service.register("profile_set", _profile_set)


# The name as it would be stored ("" when it is not a usable name).
static func clean_name(raw) -> String:
	if not (raw is String):
		return ""
	for i in (raw as String).length():
		var code := (raw as String).unicode_at(i)
		if code < 32 or code == 127: # tabs, new lines, anything a keyboard does not type into a name
			return ""
	var n := (raw as String).strip_edges()
	if n.length() < NAME_MIN or n.length() > NAME_MAX:
		return ""
	if _letters == null:
		_letters = RegEx.new()
		_letters.compile("^(?=.*[\\p{L}\\p{N}])[\\p{L}\\p{M}\\p{N} ]+$")
	if _letters.search(n) == null:
		return ""
	return n


static func name_ok(raw) -> bool:
	return clean_name(raw) != ""


static func gender_ok(raw) -> bool:
	return raw is String and GENDERS.has(raw)


static func _profile_set(_svc, p: Dictionary) -> Dictionary:
	var n := clean_name(p.get("name"))
	if n == "":
		return {"ok": false, "error": "bad_name"}
	if not gender_ok(p.get("gender")):
		return {"ok": false, "error": "bad_gender"}
	return {"ok": true, "events": [Events.put("profile/name", n), Events.put("profile/gender", str(p.gender))]}

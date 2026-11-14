extends RefCounted
# Wave 4, Task 4: the treasure chain's rules (pure data, headless tested).
#
# Three chests, opened in order. The first map fragment (manh_ban_do) is
# found at the mouth of Hang Dơi, tied to the sign-post; it points to chest 1
# at the far end of the cave. Chest 1 holds the fragment to chest 2 (under a
# rock ledge beside the waterfall's plunge pool), chest 2 the one to chest 3
# (among boulders on the summit ridge), and chest 3 the pith helmet (mũ cối).
# A chest further down the chain stays locked until the ones before it are
# open, and an open chest never pays twice. Opening a chest uses up the
# fragment that led to it.

const CHESTS := [
	{"id": "hang_doi", "name": "Rương trong Hang Dơi", "coins": 60, "items": {"manh_ban_do": 1, "lan_rung": 1}},
	{"id": "chan_thac", "name": "Rương dưới chân thác", "coins": 90, "items": {"manh_ban_do": 1, "linh_chi": 2}},
	{"id": "song_nui", "name": "Rương trên sống núi", "coins": 120, "items": {"mu_coi": 1}},
]

# What the fragment leading to chest i says.
const HINTS := [
	"Mảnh bản đồ: “Rương thứ nhất nằm tận cùng Hang Dơi, đi qua gian đá lớn là thấy.”",
	"Mảnh bản đồ: “Rương thứ hai giấu dưới gờ đá, bên hồ nước chân thác.”",
	"Mảnh bản đồ: “Rương cuối cùng nằm giữa đám đá tảng trên sống núi, phía đông đỉnh cao nhất.”",
]

const FUZZ_M := 12.0 # the compass points at a spot this close to the chest (inside the ±15 m circle)
const NEAR_M := 15.0 # within this of that spot, the compass says the chest is around here


static func count() -> int:
	return CHESTS.size()


static func fresh() -> Array:
	var out: Array = []
	for i in CHESTS.size():
		out.append(false)
	return out


# The next chest along the chain, or -1 when all are open.
static func next_chest(opened: Array) -> int:
	for i in CHESTS.size():
		if i >= opened.size() or not bool(opened[i]):
			return i
	return -1


static func is_open(opened: Array, i: int) -> bool:
	return i >= 0 and i < opened.size() and bool(opened[i])


# Chest i can be opened when it is still closed and every chest before it
# in the chain is open.
static func can_open(opened: Array, i: int) -> bool:
	if i < 0 or i >= CHESTS.size() or is_open(opened, i):
		return false
	for j in i:
		if not is_open(opened, j):
			return false
	return true


# Opens chest i in `opened` (in place) and returns what it pays:
# {"coins", "items", "hint" (the next fragment's text, or ""), "last"}.
# An empty dict when it can't be opened (locked, already open): nothing is
# paid twice.
static func open(opened: Array, i: int) -> Dictionary:
	if not can_open(opened, i):
		return {}
	while opened.size() < CHESTS.size():
		opened.append(false)
	opened[i] = true
	var c: Dictionary = CHESTS[i]
	var nxt := i + 1
	return {
		"coins": int(c.coins),
		"items": (c.items as Dictionary).duplicate(),
		"hint": HINTS[nxt] if nxt < HINTS.size() else "",
		"last": nxt >= CHESTS.size(),
	}


static func hint_for(i: int) -> String:
	return HINTS[i] if i >= 0 and i < HINTS.size() else ""


# A fixed spot within FUZZ_M of the chest: the compass points "roughly"
# there, never straight at the chest.
static func fuzzy_target(chest_pos: Vector3, i: int) -> Vector3:
	var a := float(i) * 2.39996 + 0.7
	var r := FUZZ_M * (0.55 + 0.4 * fposmod(sin(float(i) * 12.9898 + 1.3) * 43758.5453, 1.0))
	return chest_pos + Vector3(cos(a) * r, 0.0, sin(a) * r)


static func to_dict(opened: Array, sign_taken: bool, helmet_on: bool) -> Dictionary:
	return {"opened": opened.duplicate(), "sign_taken": sign_taken, "helmet_on": helmet_on}


# Reads a save dict (defaults for old saves: nothing opened, the fragment
# still at the sign, the helmet worn once owned).
static func from_dict(d: Dictionary) -> Dictionary:
	var opened := fresh()
	var src = d.get("opened", [])
	if src is Array:
		for i in mini(src.size(), opened.size()):
			opened[i] = bool(src[i])
	return {"opened": opened, "sign_taken": bool(d.get("sign_taken", false)), "helmet_on": bool(d.get("helmet_on", true))}

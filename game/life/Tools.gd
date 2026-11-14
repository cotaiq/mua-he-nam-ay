extends RefCounted
# The held-tool cycle (wave 3b Task 1): bare hands, the picked-up stick, then
# the four bag tools the player can hold in the right hand. Only one is ever
# visible at a time; SceneRebuilder.equip() swaps the held mesh.

const CYCLE := ["tay_khong", "gay", "can_cau", "cung", "cung_sung", "cuoc", "binh_tuoi", "den_pin", "kiem_go", "gay_tam_vong", "na_cao_su", "quat_ba_tieu", "sung_son"]

# the tools that live in the bag (bought, found) rather than picked up
const BAG_TOOLS := ["can_cau", "cung", "cung_sung", "sung_son", "cuoc", "binh_tuoi", "den_pin", "kiem_go", "gay_tam_vong", "na_cao_su", "quat_ba_tieu"]

const NAMES := {
	"tay_khong": "Tay không",
	"gay": "Gậy",
	"can_cau": "Cần câu",
	"cung": "Cung tre",
	"cung_sung": "Cung sừng",
	"sung_son": "Súng sơn",
	"cuoc": "Cái cuốc",
	"binh_tuoi": "Bình tưới",
	"den_pin": "Đèn pin",
	"kiem_go": "Kiếm gỗ",
	"gay_tam_vong": "Gậy tầm vông",
	"na_cao_su": "Ná cao su",
	"quat_ba_tieu": "Quạt Ba Tiêu",
}


# Tools the player actually has right now: "tay_khong" is always available,
# "gay" needs a picked-up stick, and each of the four bag tools needs its
# item in the inventory.
static func available(inventory, has_stick: bool) -> Array:
	var out: Array = ["tay_khong"]
	if has_stick:
		out.append("gay")
	for id in BAG_TOOLS:
		if inventory != null and inventory.has(id):
			out.append(id)
	return out


# The next tool after `current` in CYCLE order, wrapping around and skipping
# anything not in `available`. Returns `current` unchanged if nothing else
# is available.
static func next(current: String, available: Array) -> String:
	if available.is_empty():
		return current
	var idx: int = CYCLE.find(current)
	if idx == -1:
		idx = 0
	for step in range(1, CYCLE.size() + 1):
		var candidate: String = CYCLE[(idx + step) % CYCLE.size()]
		if candidate in available:
			return candidate
	return current


# Same as next(), stepping backwards through CYCLE (for the optional
# tool_prev action).
static func prev(current: String, available: Array) -> String:
	if available.is_empty():
		return current
	var idx: int = CYCLE.find(current)
	if idx == -1:
		idx = 0
	for step in range(1, CYCLE.size() + 1):
		var candidate: String = CYCLE[(idx - step + CYCLE.size()) % CYCLE.size()]
		if candidate in available:
			return candidate
	return current


static func name_of(id: String) -> String:
	return str(NAMES.get(id, id))


# `current` if it's still in `available`, otherwise the safe fallback
# ("tay_khong" is always available). Used whenever the bag changes — a sale,
# a drop, a move to the chest, a consumed use — so an equipped bag tool that
# is no longer owned doesn't stay visibly held.
static func validate(current: String, available: Array) -> String:
	return current if current in available else "tay_khong"


# Pure toggle for the stow key (dedicated "put the tool away" key, distinct
# from tool_next/tool_prev cycling): with a tool in hand, stows it to
# tay_khong and remembers it; bare-handed with something remembered (and
# still owned), re-equips it. Returns {"equipped": ..., "stowed": ...} so
# SceneRebuilder can call equip() with the result and keep `stowed` around
# for the next press. Pressing it while already bare-handed with nothing
# remembered (or the remembered tool is gone — sold, dropped) is a no-op.
static func toggle_stow(equipped: String, stowed: String, available: Array) -> Dictionary:
	if equipped != "tay_khong":
		return {"equipped": "tay_khong", "stowed": equipped}
	if stowed != "" and stowed in available:
		return {"equipped": stowed, "stowed": ""}
	return {"equipped": equipped, "stowed": stowed}

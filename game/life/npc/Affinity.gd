extends RefCounted
# game/life/Affinity.gd — how fond each villager is of the player (3c Task 4).
# Pure data + rules: SceneRebuilder owns one instance and calls greet/gift/
# job_done from its hooks (the _aff_* functions); SaveGame stores
# to_dict() under the key "affinity". Ids are the villager node names
# ("Person_004" …) plus "me" for Mẹ.

const Items = preload("res://game/life/shops/Items.gd")

const START := 20
const MIN := 0
const MAX := 100
const GREET := 3
const JOB := 10
const STORY_AT := 40
const DISCOUNT_AT := 60
const DISCOUNT := 0.9
const SMALL_GIFT_AT := 60
const SMALL_GIFT_CHANCE := 0.1
const THANKS_AT := 80
const GIFT_KINDS := ["fruit", "crop", "fish"]
const SMALL_GIFTS := ["xoai", "banh_mi", "che", "nuoc_mia", "keo_lac"]
const PER_HEART := 20
const HEARTS := 5
const HEART_FULL := "♥"
const HEART_EMPTY := "♡"

# Villager names by gender, picked by the Person_ number (the village has no
# names of its own). "Bác" is used by grown-ups of either sex up north.
const NAMES_M := ["Bác Tư", "Chú Ba", "Ông Bảy", "Chú Tám", "Bác Thìn", "Ông Chín", "Bác Mười", "Chú Sơn", "Bác Khang", "Ông Lộc", "Chú Tùng", "Bác Hải"]
const NAMES_F := ["Cô Hoa", "Bà Sáu", "Cô Nhung", "Bà Hai", "Cô Mai", "Bác Nga", "Bà Tý", "Cô Thắm", "Bác Hiền", "Cô Liên", "Bà Năm", "Cô Duyên"]

# Told once a villager likes the player (affinity ≥ 40), picked by id hash.
const STORIES := [
	"Hồi bác bằng tuổi cháu, làng mình chưa có điện đâu.\nTối nào cả xóm cũng ngồi quanh ngọn đèn dầu, nghe ông trưởng thôn đọc báo Nhân Dân.",
	"Năm lụt ấy nước lên tận bậc thềm nhà bác.\nCả làng chèo thuyền thúng đi đưa cơm nắm cho nhau, chẳng nhà nào bỏ nhà nào.",
	"Cây đa đầu làng là ông nội bác trồng đấy, từ thời còn Tây.\nMùa hè bọn trẻ trèo lên hóng mát, có đứa ngủ quên trên cành đến tận tối.",
	"Mùa gặt năm ngoái được mùa, thóc phơi vàng cả sân kho hợp tác.\nTối đến trai gái trong làng ra đập lúa, vừa làm vừa hát đối đáp vui lắm.",
	"Con trâu nhà bác đi cày mười mấy năm rồi, hiền như đất.\nSáng nó tự ra đồng, chiều lại tự về đứng chờ ở cổng, chẳng cần ai dắt.",
	"Tết năm nào cả xóm cũng góp gạo, góp lá dong gói bánh chưng chung.\nĐêm ba mươi ngồi canh nồi bánh, ông cụ đầu xóm kể chuyện Thánh Gióng cho lũ trẻ nghe.",
	"Ngày xưa bác đi học phải lội qua con kênh kia, vở giơ cao lên đầu.\nBây giờ có cầu rồi, các cháu sướng hơn nhiều. Nhớ chăm học nhé!",
	"Tuần trước có đội chiếu bóng lưu động về làng.\nCả xóm mang chiếu ra sân đình ngồi xem, trẻ con trèo cả lên đống rơm cho cao.",
	"Ao sen sau đình mùa này nở đẹp nhất đấy.\nNgày xưa bà bác hái lá sen về gói xôi, cái mùi thơm ấy đến giờ bác vẫn nhớ.",
	"Cái xe đạp Phượng Hoàng này bác đạp từ hồi mới cưới.\nChở thóc đi xay, chở con đi trạm xá, chưa lần nào nó bỏ bác giữa đường.",
]
const MOTHER_STORIES := [
	"Hồi con mới tập đi, con cứ lẫm chẫm ra bờ ao đòi bắt cá.\nBố con phải rào cả lối đi bằng tre, thế mà con vẫn chui qua được.",
	"Ngày mẹ còn con gái, mẹ cũng học lớp ba ở ngôi trường ấy.\nCô giáo mẹ ngày đó nghiêm lắm, nhưng thương học trò như con.",
]

var points: Dictionary = {} # id -> int
var greet_day: Dictionary = {} # id -> real day index of the last greeting
var gift_day: Dictionary = {} # id -> real day index of the last gift
var thanked: Dictionary = {} # id -> true once the ≥ 80 thank-you gift was given
var memory: Dictionary = {} # id -> {deed, day}: the last deed this villager saw the child do (Witness.gd)

# What a witnessed deed does to a villager's fondness, and what they say about it
# at the next greeting (within MEMORY_DAYS days of seeing it).
const DEED_POINTS := {"rescue": 6, "pest": 3, "vandal": -8}
const MEMORY_DAYS := 3
const DEED_LINES := {
	"rescue": "Hôm trước bác thấy cháu tóm được tên gian, giỏi quá!",
	"pest": "Nhờ cháu mà bọn thú phá hoại bớt hẳn, bác cảm ơn nhé.",
	"vandal": "Cháu làm vỡ đồ nhà người ta rồi đấy, lần sau cẩn thận hơn nhé!",
}


func value(id: String) -> int:
	return int(points.get(id, START))


func add(id: String, delta: int) -> int:
	points[id] = clampi(value(id) + delta, MIN, MAX)
	return int(points[id])


# +3 on the first greeting of the day only; true if it counted.
func greet(id: String, day_index: int) -> bool:
	if int(greet_day.get(id, -999999)) == day_index:
		return false
	greet_day[id] = day_index
	add(id, GREET)
	return true


func job_done(id: String) -> int:
	return add(id, JOB)


static func is_giftable(item_id: String) -> bool:
	return Items.has(item_id) and str(Items.DATA[item_id].get("kind", "")) in GIFT_KINDS


# Points a gift is worth: clamp(5 + price / 5, 5, 12); 0 if it isn't giftable.
static func gift_value(item_id: String) -> int:
	if not is_giftable(item_id):
		return 0
	return clampi(5 + int(Items.DATA[item_id].price) / 5, 5, 12)


func can_gift(id: String, day_index: int) -> bool:
	return int(gift_day.get(id, -999999)) != day_index


# Gives one item: the points gained, or 0 if it isn't giftable or this
# villager already got a gift today (then nothing changes).
func gift(id: String, item_id: String, day_index: int) -> int:
	var v := gift_value(item_id)
	if v <= 0 or not can_gift(id, day_index):
		return 0
	gift_day[id] = day_index
	var before := value(id)
	return add(id, v) - before


func story_unlocked(id: String) -> bool:
	return value(id) >= STORY_AT


# Buy-price factor for a shopkeeper: 0.9 at ≥ 60, else 1.0.
func discount(id: String) -> float:
	return DISCOUNT if value(id) >= DISCOUNT_AT else 1.0


# `roll` in [0, 1) (randf() in game, fixed in tests): an item id to hand the
# player on a greeting at ≥ 60 with a 10 % chance, else "".
func small_gift_roll(id: String, roll: float, pick: int = 0) -> String:
	if value(id) < SMALL_GIFT_AT or roll >= SMALL_GIFT_CHANCE:
		return ""
	return SMALL_GIFTS[absi(pick) % SMALL_GIFTS.size()]


# The once-only thank-you at ≥ 80: {items: {id: n}, coins: n} (Mẹ gives the
# khăn quàng), or {} if not reached or already given. Marks it given.
func thanks_gift(id: String) -> Dictionary:
	if value(id) < THANKS_AT or thanked.get(id, false):
		return {}
	thanked[id] = true
	if id == "me":
		return {"items": {"khan_quang": 1}, "coins": 0}
	return {"items": {"vo": 1, "but": 1}, "coins": 30}


static func story_for(id: String) -> String:
	if id == "me":
		return MOTHER_STORIES[absi(hash(id)) % MOTHER_STORIES.size()]
	return STORIES[absi(hash(id)) % STORIES.size()]


static func display_name(id: String, female := false) -> String:
	if id == "me":
		return "Mẹ"
	var n := int(id.get_slice("_", 1)) if id.begins_with("Person_") else absi(hash(id))
	var names: Array = NAMES_F if female else NAMES_M
	return str(names[n % names.size()])


# 5 hearts, one filled per 20 points: 45 -> "♥♥♡♡♡".
func hearts(id: String) -> String:
	var full := clampi(value(id) / PER_HEART, 0, HEARTS)
	return HEART_FULL.repeat(full) + HEART_EMPTY.repeat(HEARTS - full)


# A villager saw the child do `deed` (DEED_POINTS): fondness moves and they
# remember it for the next greeting. Returns the change.
func witness(id: String, deed: String, day_index: int) -> int:
	if not DEED_POINTS.has(deed):
		return 0
	var before := value(id)
	add(id, int(DEED_POINTS[deed]))
	memory[id] = {"deed": deed, "day": day_index}
	return value(id) - before


# The line a villager says about what they saw, once (it is forgotten after
# being told or after MEMORY_DAYS days); "" when there is nothing to say.
func take_memory_line(id: String, day_index: int) -> String:
	var m = memory.get(id, null)
	if not (m is Dictionary):
		return ""
	memory.erase(id)
	if day_index - int(m.get("day", -99)) > MEMORY_DAYS:
		return ""
	return str(DEED_LINES.get(str(m.get("deed", "")), ""))


func to_dict() -> Dictionary:
	return {"points": points.duplicate(), "greet_day": greet_day.duplicate(), "gift_day": gift_day.duplicate(), "thanked": thanked.duplicate(), "memory": memory.duplicate(true)}


func from_dict(d: Dictionary) -> void:
	points = {}
	greet_day = {}
	gift_day = {}
	thanked = {}
	var p: Dictionary = d.get("points", {})
	for k in p:
		points[str(k)] = clampi(int(p[k]), MIN, MAX)
	var g: Dictionary = d.get("greet_day", {})
	for k in g:
		greet_day[str(k)] = int(g[k])
	var gd: Dictionary = d.get("gift_day", {})
	for k in gd:
		gift_day[str(k)] = int(gd[k])
	var t: Dictionary = d.get("thanked", {})
	for k in t:
		if bool(t[k]):
			thanked[str(k)] = true
	memory = {}
	var m = d.get("memory", {})
	if m is Dictionary:
		for k in m:
			if m[k] is Dictionary and DEED_POINTS.has(str(m[k].get("deed", ""))):
				memory[str(k)] = {"deed": str(m[k].deed), "day": int(m[k].get("day", 0))}

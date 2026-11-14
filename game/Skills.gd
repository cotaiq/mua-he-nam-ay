extends RefCounted
# Skill tree definitions (from the spec) and per-player ranks/cooldowns.

signal changed

const BRANCHES := ["Võ gậy", "Nội công", "Thân pháp"]
const KAME_CHARGE := [0.4, 1.0, 1.6]
const KAME_COST := [25.0, 40.0, 60.0]
const KAME_DMG := [40.0, 70.0, 110.0]
const KAME_WIDTH := [1.0, 1.6, 2.2]
# Flight stamina (feedback 2026-09-27). Rates are per second at rank 1 and
# scale with FLIGHT_RANK_MULT; Shift while moving is a small speed boost.
const FLIGHT_TAKEOFF := 8.0
const FLIGHT_HOVER := 3.5
const FLIGHT_ASCEND := 6.0
const FLIGHT_BOOST_DRAIN := 0.5
const FLIGHT_BOOST_SPEED := 1.15
const FLIGHT_RANK_MULT := [1.0, 0.8, 0.6]
const ORDER := ["combo", "spin", "parry", "launch", "iron", "kame", "chi_ball", "meditate", "shield", "quake", "dash", "double_jump", "flight", "dive", "climb", "kick", "star_leap", "whirlwind", "water_bridge", "heal_aura", "fireflies"]

const DEFS := {
	"combo": {"branch": 0, "name": "Combo gậy", "key": "Q", "owned": true, "unlock": [1, 4, 8], "cooldown": [0.0, 0.0, 0.0], "cost": [4.0, 4.0, 4.0], "dmg": [24.0, 30.0, 40.0],
		"desc": "Nhấn Q liên tiếp: 3 đòn, đòn cuối mạnh nhất. Bậc 3 đánh ngã."},
	"spin": {"branch": 0, "name": "Đòn xoáy", "key": "giữ Q", "unlock": [3, 7, 12], "cooldown": [5.0, 4.0, 3.0], "cost": [25.0, 25.0, 25.0], "dmg": [24.0, 34.0, 46.0],
		"desc": "Giữ Q: quét gậy vòng tròn 3 m."},
	"parry": {"branch": 0, "name": "Đỡ đòn", "key": "R", "unlock": [2, 6, 11], "cooldown": [0.6, 0.6, 0.6], "cost": [10.0, 10.0, 10.0], "window": [0.25, 0.25, 0.35], "counter": [0.0, 30.0, 30.0],
		"desc": "Nhấn R đúng lúc bị đánh: chặn đòn và làm choáng. Bậc 2 phản đòn 30."},
	"launch": {"branch": 0, "name": "Hất tung", "key": "Q khi lướt", "unlock": [6, 10, 14], "cooldown": [4.0, 4.0, 4.0], "cost": [18.0, 18.0, 18.0], "dmg": [26.0, 36.0, 50.0],
		"desc": "Đang lướt thì nhấn Q: hất kẻ địch lên không."},
	# Thiết bì (skills pass 2026-09-28): passive, takes the edge off every hit.
	"iron": {"branch": 0, "name": "Thiết bì", "key": "bị động", "unlock": [3, 7, 12], "cooldown": [0.0, 0.0, 0.0], "cut": [0.08, 0.14, 0.2],
		"desc": "Luyện da thịt: giảm 8 / 14 / 20% sát thương phải chịu."},
	"kame": {"branch": 1, "name": "Kamehameha", "key": "giữ K", "owned": true, "unlock": [1, 5, 9], "cooldown": [6.0, 6.0, 6.0], "mult": [1.0, 1.3, 1.6],
		"desc": "Giữ K tụ khí 3 cấp (0.4 / 1.0 / 1.6 giây), thả ra để bắn. Tốn 25 / 40 / 60 nội lực."},
	"chi_ball": {"branch": 1, "name": "Chưởng nhanh", "key": "nhấn K", "owned": true, "unlock": [2, 6, 10], "cooldown": [0.8, 0.6, 0.4], "cost": [8.0, 8.0, 8.0], "dmg": [14.0, 20.0, 28.0],
		"desc": "Nhấn nhanh K: bắn viên khí. Bậc 3 xuyên thấu."},
	"meditate": {"branch": 1, "name": "Thiền hồi khí", "key": "giữ H", "unlock": [4, 8, 13], "cooldown": [0.0, 0.0, 0.0], "chi": [12.0, 18.0, 26.0], "hp": [0.0, 3.0, 6.0],
		"desc": "Đứng yên giữ H: hồi nội lực nhanh (bậc 2 trở lên hồi cả máu)."},
	"shield": {"branch": 1, "name": "Lá Chắn Tre Xanh", "key": "G", "scroll": true, "unlock": [1, 8, 14], "cooldown": [18.0, 18.0, 18.0], "cost": [30.0, 30.0, 30.0], "absorb": [40.0, 70.0, 110.0],
		"desc": "Cần bí kíp nhận được khi giải thoát Oan hồn dinh thự. Dựng lá chắn tre quanh người, chặn 40 / 70 / 110 sát thương trong 5 giây."},
	# Chấn địa: slam the ground, a shock ring knocks everything round you off its feet.
	"quake": {"branch": 1, "name": "Chấn địa", "key": "B", "unlock": [4, 8, 12], "cooldown": [8.0, 7.0, 6.0], "cost": [20.0, 22.0, 24.0], "dmg": [30.0, 45.0, 62.0], "radius": [5.0, 5.8, 6.8],
		"desc": "Nhấn B: dồn nội lực đập xuống đất, sóng chấn bán kính 5 / 5.8 / 6.8 m làm choáng và hất văng kẻ địch."},
	"dash": {"branch": 2, "name": "Lướt né", "key": "C", "owned": true, "unlock": [1, 4, 9], "cooldown": [0.6, 0.6, 0.6], "cost": [20.0, 17.0, 14.0], "dist": [4.0, 5.5, 7.0],
		"desc": "Lướt nhanh, bất tử 0.3 giây."},
	"double_jump": {"branch": 2, "name": "Nhảy kép", "key": "Space ×2", "unlock": [3, 7, 12], "cooldown": [0.0, 0.0, 0.0], "cost": [12.0, 12.0, 12.0], "power": [0.7, 0.85, 1.0],
		"desc": "Nhảy thêm một lần trên không."},
	"flight": {"branch": 2, "name": "Bay", "key": "V", "owned": true, "unlock": [1, 5, 10], "cooldown": [2.0, 2.0, 2.0], "drain": [3.5, 2.8, 2.1],
		"desc": "Cất cánh tốn 8 thể lực. Lượn tốn khoảng 3.5 / 2.8 / 2.1 mỗi giây, bay vút lên tốn hơn. Hết thể lực thì từ từ hạ cánh."},
	"dive": {"branch": 2, "name": "Lao xuống", "key": "C khi bay", "unlock": [5, 9, 13], "cooldown": [5.0, 5.0, 5.0], "cost": [20.0, 20.0, 20.0], "dmg": [30.0, 45.0, 65.0],
		"desc": "Đang bay cao nhấn C: lao xuống đập đất bán kính 4 m."},
	# Phi cước: a flying somersault kick along the heading.
	"kick": {"branch": 2, "name": "Phi cước", "key": "Z", "unlock": [2, 6, 11], "cooldown": [3.0, 2.6, 2.2], "cost": [16.0, 16.0, 16.0], "dmg": [22.0, 32.0, 44.0], "dist": [5.0, 6.0, 7.0],
		"desc": "Nhấn Z: lộn người lao tới rồi tung cước, đá văng kẻ địch phía trước."},
	"climb": {"branch": 2, "name": "Leo trèo", "key": "E ở gốc cây", "owned": true, "unlock": [1, 3, 6], "cooldown": [0.0, 0.0, 0.0], "speed": [1.0, 1.4, 1.8], "drain": [6.0, 4.0, 2.0],
		"desc": "Leo nhanh hơn và đỡ tốn thể lực."},
	"star_leap": {"branch": 2, "name": "Bước Nhảy Sao", "key": "J", "unlock": [3, 7, 11], "cooldown": [7.0, 6.0, 5.0], "cost": [22.0, 22.0, 22.0], "dmg": [28.0, 40.0, 56.0], "dist": [6.0, 7.5, 9.0], "radius": [3.0, 3.5, 4.0],
		"desc": "Nhấn J: nhảy vọt lên cao theo hướng nhìn rồi lao xuống như sao sa, hất văng kẻ địch quanh điểm tiếp đất."},
	"whirlwind": {"branch": 1, "name": "Lốc Gió Đồng Quê", "key": "L", "unlock": [5, 9, 13], "cooldown": [10.0, 9.0, 8.0], "cost": [30.0, 32.0, 34.0], "dmg": [12.0, 17.0, 24.0], "radius": [3.5, 4.0, 4.6], "duration": [2.5, 2.5, 3.0],
		"desc": "Nhấn L: xoay người tạo lốc gió quanh mình 2,5 giây, cuốn kẻ địch xung quanh và hất văng khi tan."},
	"water_bridge": {"branch": 1, "name": "Cầu Nước", "key": "U", "unlock": [3, 7, 11], "cooldown": [6.0, 5.5, 5.0], "cost": [18.0, 20.0, 22.0], "dmg": [26.0, 38.0, 52.0], "reach": [9.0, 10.0, 11.0],
		"desc": "Nhấn U: triệu dòng nước phun thẳng về phía trước, đẩy lùi kẻ địch. Gần ao, kênh, biển thì mạnh hơn 30%."},
	"heal_aura": {"branch": 1, "name": "Hào Quang Hồi Phục", "key": "P", "unlock": [4, 8, 12], "cooldown": [25.0, 22.0, 20.0], "cost": [35.0, 35.0, 35.0], "hp": [30.0, 45.0, 65.0], "buff": [1.15, 1.25, 1.35],
		"desc": "Nhấn P: tỏa hào quang ấm hồi 30 / 45 / 65 máu trong 3 giây và tăng sát thương 15 / 25 / 35% trong 10 giây."},
	"fireflies": {"branch": 1, "name": "Triệu Hồi Đom Đóm", "key": "M", "unlock": [6, 10, 14], "cooldown": [20.0, 18.0, 16.0], "cost": [28.0, 28.0, 28.0], "dmg": [6.0, 9.0, 13.0], "duration": [8.0, 10.0, 12.0], "range": [7.0, 8.0, 9.0],
		"desc": "Nhấn M: gọi bầy đom đóm bay quanh người 8 / 10 / 12 giây. Chúng soi sáng xung quanh (nhất là ban đêm) và mỗi giây có một con tự bay tới đốt kẻ địch gần nhất (trong 7 / 8 / 9 m) rồi quay về bầy. Không dẫn đường."},
}

var ranks := {}
var scrolls := {}
var cooldowns := {}


func _init() -> void:
	for id in DEFS:
		ranks[id] = 1 if DEFS[id].get("owned", false) else 0


func rank(id: String) -> int:
	return int(ranks.get(id, 0))


# Empty string when the upgrade is allowed, otherwise the reason.
func upgrade_block(id: String, stats) -> String:
	if not DEFS.has(id):
		return "Không có kỹ năng này"
	var r := rank(id)
	if r >= 3:
		return "Đã tối đa"
	if DEFS[id].get("scroll", false) and not scrolls.has(id):
		return "Cần bí kíp"
	var need: int = DEFS[id].unlock[r]
	if stats.level < need:
		return "Cần cấp %d" % need
	if stats.points <= 0:
		return "Hết điểm kỹ năng"
	return ""


func upgrade(id: String, stats) -> bool:
	if upgrade_block(id, stats) != "":
		return false
	ranks[id] = rank(id) + 1
	stats.points -= 1
	stats.changed.emit()
	changed.emit()
	return true


func v(id: String, key: String) -> float:
	var r := rank(id)
	if r <= 0 or not DEFS[id].has(key):
		return 0.0
	return float(DEFS[id][key][r - 1])


func is_ready(id: String) -> bool:
	return rank(id) > 0 and float(cooldowns.get(id, 0.0)) <= 0.0


func trigger(id: String) -> void:
	cooldowns[id] = v(id, "cooldown")
	changed.emit()


func tick(delta: float) -> void:
	for id in cooldowns.keys():
		cooldowns[id] = maxf(0.0, float(cooldowns[id]) - delta)


func cooldown_left(id: String) -> float:
	return float(cooldowns.get(id, 0.0))


func cooldown_ratio(id: String) -> float:
	var full := v(id, "cooldown")
	return clampf(cooldown_left(id) / full, 0.0, 1.0) if full > 0.0 else 0.0


func grant_scroll(id: String) -> void:
	scrolls[id] = true
	changed.emit()


# Stamina per second while flying at `flight_rank` (1..3).
static func flight_drain(flight_rank: int, ascending: bool, boosting: bool) -> float:
	var base := FLIGHT_ASCEND if ascending else FLIGHT_HOVER
	if boosting:
		base += FLIGHT_BOOST_DRAIN
	return base * float(FLIGHT_RANK_MULT[clampi(flight_rank, 1, 3) - 1])


func kame_level(hold_seconds: float) -> int:
	var level := 0
	for i in KAME_CHARGE.size():
		if hold_seconds >= KAME_CHARGE[i]:
			level = i + 1
	return level


func to_dict() -> Dictionary:
	return {"ranks": ranks.duplicate(), "scrolls": scrolls.keys()}


func from_dict(d: Dictionary) -> void:
	var saved: Dictionary = d.get("ranks", {})
	for id in DEFS:
		var base := 1 if DEFS[id].get("owned", false) else 0
		ranks[id] = clampi(int(saved.get(id, base)), base, 3)
	scrolls.clear()
	for id in d.get("scrolls", []):
		scrolls[str(id)] = true
	changed.emit()

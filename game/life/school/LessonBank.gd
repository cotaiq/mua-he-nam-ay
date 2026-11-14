extends RefCounted
# game/life/LessonBank.gd — the question bank for a lớp 3 lesson (3c Task 3).
# Pure: make_lesson(rng) returns 5 questions {subject, q, choices[4],
# answer_index}, each subject picked at random. Toán is generated (addition
# and subtraction within 1000, the 2–9 times tables, exact division); the
# other three subjects draw from the fixed banks below. Every bank item is
# [prompt, correct, [three wrong choices]]; the answer's position is shuffled.

const QUESTIONS := 5
const TOAN := "Toán"
const CHINH_TA := "Chính tả"
const TIENG_VIET := "Tiếng Việt"
const TNXH := "Tự nhiên – Xã hội"
const SUBJECTS := [TOAN, CHINH_TA, TIENG_VIET, TNXH]

# Chính tả: the correct word and three misspellings (s/x, ch/tr, d/gi/r,
# dấu hỏi/ngã).
const CHINH_TA_BANK := [
	["sạch sẽ", ["xạch sẽ", "sạch xẽ", "sạch sẻ"]],
	["xinh xắn", ["sinh xắn", "xinh sắn", "sinh sắn"]],
	["sản xuất", ["xản xuất", "sản suất", "xản suất"]],
	["chăm chỉ", ["trăm chỉ", "chăm trỉ", "chăm chĩ"]],
	["trong trẻo", ["chong chẻo", "trong chẻo", "trong trẽo"]],
	["che chở", ["tre chở", "che trở", "che chỡ"]],
	["giữ gìn", ["dữ gìn", "giữ dìn", "giử gìn"]],
	["dạy dỗ", ["dạy giỗ", "rạy dỗ", "dạy dổ"]],
	["rực rỡ", ["dực rỡ", "rực dỡ", "rực rở"]],
	["gió rét", ["dó rét", "gió dét", "gió giét"]],
	["rộn ràng", ["dộn ràng", "rộn dàng", "giộn giàng"]],
	["dịu dàng", ["rịu ràng", "giịu dàng", "dịu giàng"]],
	["suy nghĩ", ["xuy nghĩ", "suy nghỉ", "xuy nghỉ"]],
	["sung sướng", ["xung xướng", "sung xướng", "xung sướng"]],
	["xôn xao", ["sôn sao", "xôn sao", "sôn xao"]],
	["sáng sủa", ["xáng sủa", "sáng xủa", "sáng sũa"]],
	["mãi mãi", ["mải mải", "mãi mải", "mải mãi"]],
	["sữa chua", ["sửa chua", "sữa trua", "xữa chua"]],
	["trồng trọt", ["chồng chọt", "trồng chọt", "chồng trọt"]],
	["cái chổi", ["cái trổi", "cái chỗi", "cái trỗi"]],
	["sửa chữa", ["xửa chữa", "sửa trữa", "sữa chửa"]],
	["giản dị", ["dản dị", "giản rị", "giãn dị"]],
	["chải tóc", ["trải tóc", "chãi tóc", "trãi tóc"]],
	["sẵn sàng", ["sẳn sàng", "xẵn xàng", "sẵn xàng"]],
	["xấu xí", ["sấu xí", "xấu sí", "sấu sí"]],
]

# Tiếng Việt: proverbs and sayings (tục ngữ, ca dao) with one word blanked.
const TIENG_VIET_BANK := [
	["Ăn quả nhớ kẻ ___ cây", "trồng", ["hái", "bán", "tưới"]],
	["Uống nước nhớ ___", "nguồn", ["sông", "giếng", "mưa"]],
	["Có công mài sắt, có ngày nên ___", "kim", ["dao", "cuốc", "búa"]],
	["Lá lành đùm lá ___", "rách", ["khô", "xanh", "vàng"]],
	["Anh em như thể tay ___", "chân", ["mắt", "đầu", "vai"]],
	["Công cha như ___ Thái Sơn", "núi", ["đồi", "đá", "rừng"]],
	["Tốt gỗ hơn tốt ___ sơn", "nước", ["màu", "vỏ", "lớp"]],
	["Học ăn, học nói, học gói, học ___", "mở", ["buộc", "viết", "làm"]],
	["Đi một ngày đàng, học một sàng ___", "khôn", ["gạo", "chữ", "thóc"]],
	["Gần ___ thì đen, gần đèn thì rạng", "mực", ["nước", "bếp", "cây"]],
	["Không thầy đố mày làm ___", "nên", ["được", "xong", "gì"]],
	["Tiên học lễ, hậu học ___", "văn", ["toán", "chữ", "bài"]],
	["Chuồn chuồn bay thấp thì mưa, bay cao thì nắng, bay vừa thì ___", "râm", ["mát", "gió", "tạnh"]],
	["Ở hiền gặp ___", "lành", ["may", "tốt", "vui"]],
	["Nước chảy đá ___", "mòn", ["trôi", "tan", "vỡ"]],
	["Kiến tha lâu cũng đầy ___", "tổ", ["hang", "nhà", "bát"]],
	["Một con ngựa đau, cả tàu bỏ ___", "cỏ", ["nước", "cơm", "lúa"]],
	["Bầu ơi thương lấy bí cùng, tuy rằng khác giống nhưng chung một ___", "giàn", ["nhà", "vườn", "cây"]],
	["Tấc đất tấc ___", "vàng", ["bạc", "tiền", "ngọc"]],
	["Một cây làm chẳng nên non, ba cây chụm lại nên hòn núi ___", "cao", ["to", "xanh", "lớn"]],
]

# Tự nhiên – Xã hội: village-life facts for lớp 3.
const TNXH_BANK := [
	["Con vật nào giúp nhà nông cày ruộng?", "Con trâu", ["Con mèo", "Con gà", "Con vịt"]],
	["Hạt gạo được làm ra từ cây gì?", "Cây lúa", ["Cây ngô", "Cây mía", "Cây tre"]],
	["Con vật nào gáy báo sáng mỗi ngày?", "Con gà trống", ["Con vịt", "Con chó", "Con mèo"]],
	["Con vật nào hay sủa khi có người lạ đến nhà?", "Con chó", ["Con trâu", "Con gà", "Con lợn"]],
	["Nhà nuôi con vật nào để bắt chuột?", "Con mèo", ["Con gà", "Con trâu", "Con vịt"]],
	["Mặt Trời mọc ở hướng nào?", "Hướng Đông", ["Hướng Tây", "Hướng Nam", "Hướng Bắc"]],
	["Ở miền Bắc, mùa nào trời rét nhất?", "Mùa đông", ["Mùa hè", "Mùa thu", "Mùa xuân"]],
	["Loài cá sống ở đâu?", "Dưới nước", ["Trên cây", "Trong hang đất", "Trên núi"]],
	["Trước khi ăn cơm, em cần làm gì?", "Rửa tay sạch", ["Đi ngủ", "Chạy nhảy", "Tưới cây"]],
	["Con ong làm ra thứ gì?", "Mật ong", ["Sữa", "Tơ", "Muối"]],
	["Con tằm nhả ra thứ gì?", "Tơ", ["Mật", "Sữa", "Len"]],
	["Bác nông dân gặt lúa bằng dụng cụ gì?", "Cái liềm", ["Cái cuốc", "Cái chổi", "Cái kéo"]],
	["Cây nào mọc thành lũy quanh làng quê?", "Cây tre", ["Cây bàng", "Cây phượng", "Cây xoài"]],
	["Nhà em thường lấy nước sạch để ăn uống từ đâu?", "Giếng nước", ["Ao bèo", "Ruộng lúa", "Mương nước"]],
	["Rễ cây có nhiệm vụ gì?", "Hút nước nuôi cây", ["Làm cây ra hoa", "Tạo ra quả", "Che nắng cho cây"]],
	["Trăng tròn nhất vào ngày nào âm lịch?", "Ngày rằm", ["Ngày mùng một", "Ngày mùng mười", "Ngày ba mươi"]],
	["Trái Đất quay quanh cái gì?", "Mặt Trời", ["Mặt Trăng", "Ngôi sao", "Đám mây"]],
	["Con vật nào có sáu chân?", "Con kiến", ["Con gà", "Con chó", "Con nhện"]],
	["Con vật nào đẻ trứng cho em ăn hằng ngày?", "Con gà mái", ["Con trâu", "Con chó", "Con mèo"]],
]


static func make_lesson(rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	var used := {}
	while out.size() < QUESTIONS:
		var subject: String = SUBJECTS[rng.randi() % SUBJECTS.size()]
		var q: Dictionary
		if subject == TOAN:
			q = make_toan(rng)
			if used.has(q.q):
				continue
			used[q.q] = true
		else:
			var bank: Array = bank_for(subject)
			var i := rng.randi() % bank.size()
			var key := "%s#%d" % [subject, i]
			if used.has(key):
				continue # no repeated bank item in one lesson
			used[key] = true
			q = from_bank(subject, bank[i], rng)
		out.append(q)
	return out


static func bank_for(subject: String) -> Array:
	match subject:
		CHINH_TA:
			return CHINH_TA_BANK
		TIENG_VIET:
			return TIENG_VIET_BANK
		TNXH:
			return TNXH_BANK
	return []


# One bank item as a question. Chính tả items are [correct, wrongs]; the
# others are [prompt, correct, wrongs].
static func from_bank(subject: String, item: Array, rng: RandomNumberGenerator) -> Dictionary:
	var prompt: String
	var correct: String
	var wrong: Array
	if subject == CHINH_TA:
		prompt = "Từ nào viết đúng chính tả?"
		correct = item[0]
		wrong = item[1]
	elif subject == TIENG_VIET:
		prompt = "Điền từ còn thiếu:\n" + str(item[0])
		correct = item[1]
		wrong = item[2]
	else:
		prompt = item[0]
		correct = item[1]
		wrong = item[2]
	return _question(subject, prompt, correct, wrong, rng)


static func _question(subject: String, prompt: String, correct: String, wrong: Array, rng: RandomNumberGenerator) -> Dictionary:
	var choices: Array = [correct]
	for w in wrong:
		choices.append(str(w))
	# Fisher–Yates with the caller's rng, so a seeded lesson is reproducible
	for i in range(choices.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = choices[i]
		choices[i] = choices[j]
		choices[j] = t
	return {"subject": subject, "q": prompt, "choices": choices, "answer_index": choices.find(correct)}


# --- Toán ---

# A grade-3 sum: "a + b = ?", "a - b = ?", "a × b = ?" or "a : b = ?".
static func make_toan(rng: RandomNumberGenerator) -> Dictionary:
	var a: int
	var b: int
	var answer: int
	var op: String
	match rng.randi() % 4:
		0:
			a = rng.randi_range(100, 899)
			b = rng.randi_range(10, 1000 - a)
			answer = a + b
			op = "+"
		1:
			a = rng.randi_range(120, 999)
			b = rng.randi_range(10, a - 10)
			answer = a - b
			op = "-"
		2:
			a = rng.randi_range(2, 9)
			b = rng.randi_range(2, 10)
			answer = a * b
			op = "×"
		_:
			b = rng.randi_range(2, 9)
			answer = rng.randi_range(2, 10)
			a = b * answer
			op = ":"
	var wrong := distractors(answer, rng)
	return _question(TOAN, "%d %s %d = ?" % [a, op, b], str(answer), wrong, rng)


# Three plausible wrong answers, unique and not negative: ±1, ±10 and the
# answer with two digits swapped first, then wider misses to fill up.
static func distractors(answer: int, rng: RandomNumberGenerator) -> Array:
	var pool: Array = [answer + 1, answer - 1, answer + 10, answer - 10]
	var s := str(answer)
	if s.length() >= 2:
		var swapped := s.substr(0, s.length() - 2) + s[s.length() - 1] + s[s.length() - 2]
		pool.append(int(swapped))
		if s.length() == 3:
			pool.append(int(s[1] + s[0] + s[2]))
	var picked: Array = []
	var candidates: Array = []
	for n in pool:
		if n >= 0 and n != answer and not candidates.has(n) and str(n).length() >= 1:
			candidates.append(n)
	while picked.size() < 3 and not candidates.is_empty():
		var i := rng.randi() % candidates.size()
		picked.append(candidates[i])
		candidates.remove_at(i)
	var extra := 2
	while picked.size() < 3:
		for n in [answer + extra, answer - extra]:
			if picked.size() < 3 and n >= 0 and n != answer and not picked.has(n):
				picked.append(n)
		extra += 1
	var out: Array = []
	for n in picked:
		out.append(str(n))
	return out

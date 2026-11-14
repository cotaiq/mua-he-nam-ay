extends "res://tests/TestCase.gd"
# LessonBank (3c Task 3): lesson shape, unique choices, correct Toán answers,
# and one correct choice per bank item.

const LessonBank = preload("res://game/life/school/LessonBank.gd")


func _rng(seed: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	return r


func _unique(a: Array) -> bool:
	var seen := {}
	for x in a:
		if seen.has(x):
			return false
		seen[x] = true
	return true


func test_lesson_has_five_questions() -> void:
	for s in 20:
		var lesson: Array = LessonBank.make_lesson(_rng(s))
		check(lesson.size() == 5, "5 questions per lesson (seed %d)" % s)
		for q in lesson:
			check(q.subject in LessonBank.SUBJECTS, "known subject: %s" % q.subject)
			check(str(q.q) != "", "question text")


func test_four_unique_choices_with_answer() -> void:
	var rng := _rng(7)
	for n in 300:
		for q in LessonBank.make_lesson(rng):
			var choices: Array = q.choices
			check(choices.size() == 4, "4 choices: %s" % q.q)
			check(_unique(choices), "choices unique: %s %s" % [q.q, choices])
			var ai: int = q.answer_index
			check(ai >= 0 and ai < 4, "answer among the choices: %s" % q.q)


func test_answer_position_is_shuffled() -> void:
	var rng := _rng(3)
	var seen := {}
	for n in 60:
		for q in LessonBank.make_lesson(rng):
			seen[int(q.answer_index)] = true
	check(seen.size() == 4, "the answer lands in every position")


func _toan_value(q: String) -> int:
	var parts := q.replace(" = ?", "").split(" ")
	var a := int(parts[0])
	var b := int(parts[2])
	match parts[1]:
		"+":
			return a + b
		"-":
			return a - b
		"×":
			return a * b
		":":
			check(b != 0 and a % b == 0, "division is exact: %s" % q)
			return a / b if b != 0 else -1
	check(false, "unknown operator in " + q)
	return -1


func test_toan_answers_are_correct() -> void:
	var rng := _rng(11)
	var toan := 0
	for n in 500:
		for q in LessonBank.make_lesson(rng):
			if q.subject != LessonBank.TOAN:
				continue
			toan += 1
			var text: String = q.q
			var parts := text.replace(" = ?", "").split(" ")
			var a := int(parts[0])
			var b := int(parts[2])
			var want := _toan_value(text)
			check(str(q.choices[q.answer_index]) == str(want), "%s -> %s (got %s)" % [text, want, q.choices[q.answer_index]])
			match parts[1]:
				"+":
					check(want <= 1000, "sum within 1000: " + text)
				"-":
					check(want >= 0 and a <= 1000, "difference within 1000: " + text)
				"×":
					check(a >= 2 and a <= 9, "times tables 2-9: " + text)
				":":
					check(b >= 2 and b <= 9 and want <= 10, "division within the tables: " + text)
			for c in q.choices:
				check(int(c) >= 0 and str(int(c)) == str(c), "choice is a whole number: %s" % c)
	check(toan > 300, "500 lessons include plenty of Toán (%d)" % toan)


func test_bank_sizes() -> void:
	check(LessonBank.CHINH_TA_BANK.size() >= 20, "at least 20 Chính tả items")
	check(LessonBank.TIENG_VIET_BANK.size() >= 15, "at least 15 proverbs")
	check(LessonBank.TNXH_BANK.size() >= 15, "at least 15 Tự nhiên – Xã hội facts")


func test_every_bank_item_has_one_correct_choice() -> void:
	var rng := _rng(5)
	for subject in [LessonBank.CHINH_TA, LessonBank.TIENG_VIET, LessonBank.TNXH]:
		var bank: Array = LessonBank.bank_for(subject)
		var prompts := {}
		for item in bank:
			var correct: String = item[0] if subject == LessonBank.CHINH_TA else item[1]
			var wrong: Array = item[1] if subject == LessonBank.CHINH_TA else item[2]
			check(wrong.size() == 3, "%s: three wrong choices for %s" % [subject, correct])
			check(not wrong.has(correct), "%s: %s is not also a wrong choice" % [subject, correct])
			check(_unique(wrong), "%s: wrong choices unique for %s" % [subject, correct])
			var key: String = str(item[0])
			check(not prompts.has(key), "%s: no duplicate item %s" % [subject, key])
			prompts[key] = true
			if subject == LessonBank.TIENG_VIET:
				check(str(item[0]).count("___") == 1, "one blank in: " + str(item[0]))
			var q: Dictionary = LessonBank.from_bank(subject, item, rng)
			var hits := 0
			for c in q.choices:
				if c == correct:
					hits += 1
			check(hits == 1 and q.choices[q.answer_index] == correct, "%s: exactly one correct choice for %s" % [subject, correct])


func test_distractors_small_answers() -> void:
	var rng := _rng(9)
	for answer in [0, 1, 2, 3, 9, 10, 11, 100, 1000]:
		var d: Array = LessonBank.distractors(answer, rng)
		check(d.size() == 3 and _unique(d) and not d.has(str(answer)), "3 unique distractors for %d: %s" % [answer, d])
		for x in d:
			check(int(x) >= 0, "no negative distractor for %d" % answer)

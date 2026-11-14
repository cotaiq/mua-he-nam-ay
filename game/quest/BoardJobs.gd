extends RefCounted
# game/quest/BoardJobs.gd (plan 3, Q6): the notice board's daily jobs (the old
# "việc làng") as quests. JobRules stays the source of the rules and of the
# Vietnamese text; this turns a deal of JobRules.daily_jobs into
#   * posting records  quests/job_<day>_<i> = {s: "posted", day, step, n, job: {...}}
#     (written by the board_post action each morning; quest_accept turns "posted"
#     into "active", quest_event finishes it), and
#   * quest defs generated from those records (QuestRules.defs merges them the
#     way it merges the story quests), giver "bang_tin", repeat "daily".
# The job mechanics (buffalo, hen, letter) stay in VillageJobs, which tells the
# quest book what happened. Pure: nothing here touches state.

const JobRules = preload("res://game/life/village/JobRules.gd")

const PREFIX := "job_"
const GIVER := "bang_tin"
const POSTED := "posted"
const MAX_POSTINGS := 3
const MAX_NAME := 30


static func quest_id(day: int, index: int) -> String:
	return "%s%d_%d" % [PREFIX, day, index]


static func is_id(id: String) -> bool:
	return id.begins_with(PREFIX)


# The day and slot in "job_<day>_<i>", or [-1, -1].
static func parse_id(id: String) -> Array:
	if not is_id(id):
		return [-1, -1]
	var parts := id.substr(PREFIX.length()).split("_")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return [-1, -1]
	return [int(parts[0]), int(parts[1])]


# A villager id the client may name: letters, digits and _ only.
static func clean_id(v) -> String:
	var s := str(v)
	if s.length() < 1 or s.length() > 24:
		return ""
	for i in s.length():
		var c := s.unicode_at(i)
		var ok: bool = (c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95
		if not ok:
			return ""
	return s


# The villager ids and display names the client sent, cleaned: [ids sorted, {id: name}].
static func clean_cast(villagers, names) -> Array:
	var ids: Array = []
	if villagers is Array:
		for v in villagers:
			var id := clean_id(v)
			if id != "" and id != JobRules.MOTHER and not id in ids and ids.size() < 80:
				ids.append(id)
	ids.sort()
	var out := {JobRules.MOTHER: "Mẹ"}
	if names is Dictionary:
		for k in names:
			var id := clean_id(k)
			if id == "" or id == JobRules.MOTHER:
				continue
			var n := str(names[k]).replace("\n", " ").replace("\t", " ").strip_edges()
			if n != "":
				out[id] = n.substr(0, MAX_NAME)
	return [ids, out]


static func _name(names: Dictionary, id: String) -> String:
	return str(names.get(id, "Mẹ" if id == JobRules.MOTHER else id))


# The one-line description of what to do (the step text).
static func step_text(job: Dictionary, names: Dictionary) -> String:
	var p: Dictionary = job.get("params", {})
	var g := _name(names, str(job.get("giver", "")))
	match str(job.get("template", "")):
		"dat_trau":
			return "Dắt con trâu ngoài ruộng về chuồng giúp %s" % g
		"tim_ga":
			return "Tìm con gà mái lạc, đưa về cho %s" % g
		"mang_thu":
			return "Đưa lá thư của %s tới %s" % [g, _name(names, str(p.get("to", "")))]
		"hai_xoai":
			return "Hái %d quả xoài đưa cho %s" % [int(p.get("n", JobRules.MANGOES)), g]
		"mua_do":
			return "%s, rồi đưa cho %s" % [JobRules.title(job, func(id): return _name(names, str(id))), g]
		"cau_ca":
			return "%s, đưa cho %s" % [JobRules.title(job, func(id): return _name(names, str(id))), g]
	return JobRules.title(job)


# The record of one posting: a fresh job (JobRules.make_job) in state "posted".
static func record(day: int, job: Dictionary, names: Dictionary) -> Dictionary:
	var j := {
		"template": str(job.get("template", "")),
		"giver": str(job.get("giver", "")),
		"xu": int(job.get("xu", JobRules.XU_MIN)),
		"xp": int(job.get("xp", JobRules.XP_MIN)),
		"params": (job.get("params", {}) as Dictionary).duplicate(true),
		"title": JobRules.title(job, func(id): return _name(names, str(id))),
		"text": step_text(job, names),
	}
	return {"s": POSTED, "day": day, "step": 0, "n": 0, "job": j}


# The day's postings for the villagers of the scene: [{id, rec}], up to MAX_POSTINGS.
static func deal(day: int, villagers: Array, names: Dictionary) -> Array:
	var out: Array = []
	var jobs := JobRules.daily_jobs(day, villagers)
	for i in mini(jobs.size(), MAX_POSTINGS):
		out.append({"id": quest_id(day, i), "rec": record(day, jobs[i], names)})
	return out


# A job dictionary (JobRules shape) back from a record; state from the record.
static func job_of(rec: Dictionary) -> Dictionary:
	var j = rec.get("job", {})
	if not (j is Dictionary):
		return {}
	var out: Dictionary = (j as Dictionary).duplicate(true)
	match str(rec.get("s", "")):
		"active":
			out["state"] = JobRules.ACTIVE
		"done":
			out["state"] = JobRules.DONE
		_:
			out["state"] = JobRules.OFFERED
	var p = out.get("params", {})
	if p is Dictionary:
		for k in ["shop", "n", "spot"]:
			if p.has(k):
				p[k] = int(p[k])
	out["xu"] = int(out.get("xu", JobRules.XU_MIN))
	out["xp"] = int(out.get("xp", JobRules.XP_MIN))
	return out


# The quest def generated from a posting record (id, record): a deliver step for
# the bag jobs and the letter, a win step (target = the quest id, sent by
# VillageJobs) for the buffalo and the hen.
static func def_of(id: String, rec: Dictionary) -> Dictionary:
	var job := job_of(rec)
	if job.is_empty() or not JobRules.TEMPLATES.has(str(job.get("template", ""))):
		return {}
	var text := str(job.get("text", ""))
	var step := {"type": "win", "target": id, "text": text}
	var on_accept: Array = []
	match str(job.template):
		"mang_thu":
			var to := clean_id(job.params.get("to", ""))
			if to == "":
				return {}
			step = {"type": "deliver", "item": "thu", "n": 1, "target": to, "text": text}
			on_accept = [{"kind": "item", "id": "thu", "n": 1}]
		"hai_xoai", "mua_do", "cau_ca":
			var need := JobRules.needs(job)
			var giver := clean_id(job.get("giver", ""))
			if need.is_empty() or str(need.item) == "" or giver == "":
				return {}
			step = {"type": "deliver", "item": str(need.item), "n": int(need.n), "target": giver, "text": text}
	var rewards: Array = []
	if int(job.xu) > 0:
		rewards.append({"kind": "xu", "id": "", "n": int(job.xu)})
	if int(job.xp) > 0:
		rewards.append({"kind": "xp", "id": "", "n": int(job.xp)})
	return {
		"id": id, "title": str(job.get("title", "")) if str(job.get("title", "")) != "" else JobRules.title(job),
		"giver": GIVER, "repeat": "daily", "requires": {}, "auto": false, "marker": "exact",
		"steps": [step], "rewards": rewards, "on_accept": on_accept,
		"board": true, "job_giver": str(job.get("giver", "")), "template": str(job.template),
	}


# id -> def for every posting record in the quest states.
static func defs_from_state(qstates: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for id in qstates:
		var sid := str(id)
		if not is_id(sid):
			continue
		var rec = qstates[id]
		if not (rec is Dictionary):
			continue
		var d := def_of(sid, rec)
		if not d.is_empty():
			out[sid] = d
	return out


# A signature of the posting records, to tell when defs_from_state would differ.
static func signature(qstates: Dictionary) -> String:
	var keys: Array = []
	for id in qstates:
		var sid := str(id)
		if is_id(sid) and qstates[id] is Dictionary and (qstates[id] as Dictionary).get("job") is Dictionary:
			keys.append(sid + ":" + str((qstates[id] as Dictionary).get("job").hash()))
	keys.sort()
	return ",".join(keys)

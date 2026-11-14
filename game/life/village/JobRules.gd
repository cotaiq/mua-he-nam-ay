extends RefCounted
# game/life/JobRules.gd — villager jobs (3c Task 5), pure rules and data.
# daily_jobs() deals the day's three jobs (3 distinct templates, 3 distinct
# givers, Mẹ always in the giver pool) deterministically from the real day
# index; each job then runs offered → active → done. VillageJobs.gd owns the
# world side (followers, markers, turn-ins); SaveGame stores to_dict() under
# the key "jobs".

const Items = preload("res://game/life/shops/Items.gd")
const Shops = preload("res://game/life/shops/Shops.gd")

const OFFERED := "offered"
const ACTIVE := "active"
const DONE := "done"
const PER_DAY := 3
const XU_MIN := 15
const XU_MAX := 40
const XP_MIN := 30
const XP_MAX := 60
const MANGOES := 3
const MOTHER := "me"

const TEMPLATES := {
	"dat_trau": {"name": "Dắt trâu về chuồng"},
	"tim_ga": {"name": "Tìm gà mái lạc"},
	"mang_thu": {"name": "Đưa thư"},
	"hai_xoai": {"name": "Hái 3 quả xoài"},
	"mua_do": {"name": "Mua đồ giúp"},
	"cau_ca": {"name": "Câu cá"},
}
const ORDER := ["dat_trau", "tim_ga", "mang_thu", "hai_xoai", "mua_do", "cau_ca"]
# cau_ca asks for one of the everyday species (not the rare cá lóc)
const FISH := ["ca_ro", "ca_diec", "ca_tre", "ca_chep"]
const ERRAND_MAX_PRICE := 10 # mua_do: cheap things only, the reward pays it back


# Everything a shop sells that suits an errand: [[shop index, item id], ...]
static func errands() -> Array:
	var out := []
	for i in Shops.DEFS.size():
		for id in Shops.DEFS[i].sells:
			if Items.has(id) and str(Items.DATA[id].kind) != "tool" and int(Items.DATA[id].price) <= ERRAND_MAX_PRICE:
				out.append([i, str(id)])
	return out


static func _rng(day_index: int, salt: int = 0) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("viec_lang_%d_%d" % [day_index, salt])
	return rng


static func _shuffled(list: Array, rng: RandomNumberGenerator) -> Array:
	var out := list.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = out[i]
		out[i] = out[j]
		out[j] = t
	return out


# The giver pool: Mẹ plus the villagers, de-duplicated and sorted so the
# deal never depends on the order the scene listed them in.
static func giver_pool(villager_ids: Array) -> Array:
	var ids: Array = []
	for v in villager_ids:
		var s := str(v)
		if s != MOTHER and not s in ids:
			ids.append(s)
	ids.sort()
	return [MOTHER] + ids


# The day's jobs: up to 3 (fewer only if the pool is smaller), each
# {template, giver, state, xu, xp, params}. params by template:
#   mang_thu {to: villager id}, mua_do {shop: index, item: id},
#   cau_ca {fish: id}, hai_xoai {item: "xoai", n: 3}, tim_ga {spot: seed}.
static func daily_jobs(day_index: int, villager_ids: Array) -> Array:
	var rng := _rng(day_index)
	var pool := giver_pool(villager_ids)
	var givers := _shuffled(pool, rng)
	var templates := _shuffled(ORDER, rng)
	var villagers: Array = pool.slice(1)
	var jobs := []
	for i in mini(PER_DAY, givers.size()):
		var t: String = templates[i]
		var giver: String = givers[i]
		# a letter needs someone else to carry it to: swap in another template
		if t == "mang_thu" and _others(villagers, giver).is_empty():
			t = templates[PER_DAY] if templates.size() > PER_DAY else "hai_xoai"
		jobs.append(make_job(t, giver, rng, villagers))
	return jobs


static func _others(villagers: Array, giver: String) -> Array:
	return villagers.filter(func(v): return str(v) != giver)


static func make_job(template: String, giver: String, rng: RandomNumberGenerator, villagers: Array = []) -> Dictionary:
	var params := {}
	match template:
		"mang_thu":
			var others := _others(villagers, giver)
			params.to = str(others[rng.randi_range(0, others.size() - 1)]) if not others.is_empty() else ""
		"mua_do":
			var list := errands()
			var pick: Array = list[rng.randi_range(0, list.size() - 1)]
			params.shop = int(pick[0])
			params.item = str(pick[1])
		"cau_ca":
			params.fish = str(FISH[rng.randi_range(0, FISH.size() - 1)])
		"hai_xoai":
			params.item = "xoai"
			params.n = MANGOES
		"tim_ga":
			params.spot = rng.randi_range(0, 1 << 20)
	return {
		"template": template,
		"giver": giver,
		"state": OFFERED,
		"xu": rng.randi_range(XU_MIN, XU_MAX),
		"xp": rng.randi_range(XP_MIN, XP_MAX),
		"params": params,
	}


# --- state machine: offered → active → done, nothing else ---

static func can_step(job: Dictionary, to_state: String) -> bool:
	var from := str(job.get("state", ""))
	return (from == OFFERED and to_state == ACTIVE) or (from == ACTIVE and to_state == DONE)


static func step(job: Dictionary, to_state: String) -> bool:
	if not can_step(job, to_state):
		return false
	job.state = to_state
	return true


static func accept(job: Dictionary) -> bool:
	return step(job, ACTIVE)


static func complete(job: Dictionary) -> bool:
	return step(job, DONE)


# The item turn-in a job needs, {item, n}, or {} if it isn't a bag job.
static func needs(job: Dictionary) -> Dictionary:
	var p: Dictionary = job.get("params", {})
	match str(job.get("template", "")):
		"hai_xoai":
			return {"item": str(p.get("item", "xoai")), "n": int(p.get("n", MANGOES))}
		"mua_do":
			return {"item": str(p.get("item", "")), "n": 1}
		"cau_ca":
			return {"item": str(p.get("fish", "")), "n": 1}
	return {}


# "Hái 3 quả xoài", "Mua Bánh mì ở Quán nước Bến Lúa", "Đưa thư cho Bác Tư"…
# `name_of` maps a villager id to a display name (defaults to the id).
static func title(job: Dictionary, name_of: Callable = Callable()) -> String:
	var p: Dictionary = job.get("params", {})
	match str(job.get("template", "")):
		"mang_thu":
			var to := str(p.get("to", ""))
			return "Đưa thư cho " + (str(name_of.call(to)) if name_of.is_valid() else to)
		"mua_do":
			var shop := int(p.get("shop", 0))
			var shop_name: String = str(Shops.DEFS[shop].name) if shop >= 0 and shop < Shops.DEFS.size() else ""
			return "Mua %s ở %s" % [Items.name_of(str(p.get("item", ""))).to_lower(), shop_name]
		"cau_ca":
			return "Câu một con " + Items.name_of(str(p.get("fish", ""))).to_lower()
	return str(TEMPLATES.get(str(job.get("template", "")), {}).get("name", ""))


# The completion toast (spec wording).
static func done_toast(job: Dictionary, name_of: Callable = Callable()) -> String:
	return "Xong việc: %s +%d xu +%d KN" % [title(job, name_of), int(job.get("xu", 0)), int(job.get("xp", 0))]


# How the giver speaks: "Bác Tư" -> ["bác", "Cháu"], Mẹ -> ["mẹ", "Con"].
static func pronouns(giver: String, display: String) -> Array:
	if giver == MOTHER:
		return ["mẹ", "Con"]
	var first := display.get_slice(" ", 0).to_lower()
	return [first if first in ["bác", "cô", "chú", "ông", "bà"] else "bác", "Cháu"]


# The giver's line when handing the job over (1991 northern village speech).
static func offer_line(job: Dictionary, display: String, name_of: Callable = Callable()) -> String:
	var pr := pronouns(str(job.get("giver", "")), display)
	var ta: String = pr[0]
	var chau: String = pr[1]
	var cl := chau.to_lower()
	var p: Dictionary = job.get("params", {})
	match str(job.get("template", "")):
		"dat_trau":
			return "%s ơi, dắt giùm %s con trâu về chuồng nhé!\nTrâu đang gặm cỏ ngoài ruộng bên kia kênh, chuồng ở bãi có vòng rơm ấy. Lại gần là nó theo %s thôi." % [chau, ta, cl]
		"tim_ga":
			return "%s ơi, con gà mái nhà %s sổng chuồng từ sáng, chẳng biết lạc đâu.\n%s tìm rồi đưa nó về đây giùm %s nhé!" % [chau, ta, chau, ta]
		"mang_thu":
			var to := str(p.get("to", ""))
			var to_name := str(name_of.call(to)) if name_of.is_valid() else to
			return "%s cầm lá thư này sang đưa tận tay %s giùm %s nhé.\nCất cẩn thận, đừng để rơi mất đấy!" % [chau, to_name, ta]
		"hai_xoai":
			return "%s ơi, hái giùm %s ba quả xoài chín nhé.\nMai rằm, %s muốn có mâm quả cúng ông bà." % [chau, ta, ta]
		"mua_do":
			var shop := int(p.get("shop", 0))
			var shop_name: String = str(Shops.DEFS[shop].name) if shop >= 0 and shop < Shops.DEFS.size() else "chợ"
			return "%s chạy ra %s mua giùm %s %s nhé.\nMang về đây, %s gửi lại tiền công cho." % [chau, shop_name, ta, Items.name_of(str(p.get("item", ""))).to_lower(), ta]
		"cau_ca":
			return "Tối nay nhà %s định nấu nồi canh chua.\n%s câu giùm %s một con %s nhé!" % [ta, chau, ta, Items.name_of(str(p.get("fish", ""))).to_lower()]
	return "%s ơi, giúp %s một việc nhé!" % [chau, ta]


# What is said when the job is handed in: by the giver, or for mang_thu by
# the letter's recipient (`display` is then the recipient's name and
# `giver_name` the sender's).
static func thanks_line(job: Dictionary, display: String, giver_name: String = "") -> String:
	var pr := pronouns(str(job.get("giver", "")), display)
	match str(job.get("template", "")):
		"tim_ga":
			return "Ôi, con mái nhà %s đây rồi! Giỏi quá, %s cảm ơn %s nhé." % [pr[0], pr[0], pr[1].to_lower()]
		"mang_thu":
			var to_pr := pronouns(str(job.get("params", {}).get("to", "")), display)
			var sender := "mẹ cháu" if str(job.get("giver", "")) == MOTHER else giver_name
			return "Thư %s gửi à? Cảm ơn %s nhé, trời nắng thế mà chịu khó mang sang tận nơi." % [sender if sender != "" else "nhà bên", to_pr[1].to_lower()]
	return "%s ngoan quá, %s cảm ơn nhé!" % [pr[1], pr[0]]


# --- save ---

static func to_dict(day: int, jobs: Array) -> Dictionary:
	return {"day": day, "list": jobs.duplicate(true)}


# The saved jobs if they're from `day`, else a fresh deal for `day`.
static func from_dict(d: Dictionary, day: int, villager_ids: Array) -> Array:
	if int(d.get("day", -999999)) != day:
		return daily_jobs(day, villager_ids)
	var out := []
	for j in d.get("list", []):
		if j is Dictionary and TEMPLATES.has(str(j.get("template", ""))) and str(j.get("state", "")) in [OFFERED, ACTIVE, DONE]:
			var job: Dictionary = (j as Dictionary).duplicate(true)
			job.xu = int(job.get("xu", XU_MIN))
			job.xp = int(job.get("xp", XP_MIN))
			var p: Dictionary = job.get("params", {})
			for k in ["shop", "n", "spot"]:
				if p.has(k):
					p[k] = int(p[k])
			job.params = p
			out.append(job)
	return out

extends RefCounted
# game/life/RaceRules.gd — pure race rules (wave 4 Task 2): the courses'
# fixed data, gate crossing (in order only), the countdown and timer, lap
# counting, best records, medal thresholds, rewards, the race position and
# the NPC riders' rubber band. No scene access, so the headless tests can
# run it; game/life/Races.gd owns the scene side.
#
# A gate is a Dictionary:
#   p: Vector2   centre on the ground (world x, z)
#   d: Vector2   unit direction the racer must pass it in (along the course)
#   w: float     half-width that counts as through the gate
#   r: float     > 0 makes it a goal instead: reaching within r of p counts
# A run is a Dictionary made by new_run(); advance() moves it on.

const COUNTDOWN := 3.0
const MISS_BAND := 14.0 # passing the gate's line this far beside it is a miss
const OFF_COURSE := 40.0 # further than this from the course cancels the run
const RUBBER := 0.08 # NPC riders speed up / ease off by up to ±8 %
const RUBBER_GAP := 30.0 # metres of gap for the full rubber band

enum Cross { NONE, PASS, MISS }

# Medal thresholds are [vàng, bạc, đồng] seconds.
const COURSES := {
	"do_deo": {"name": "Đổ đèo", "bike": true, "laps": 1, "medals": [44.0, 53.0, 66.0], "item": ["che", 2]},
	"vong_lang": {"name": "Vòng quanh làng", "bike": true, "laps": 2, "medals": [46.0, 53.0, 66.0], "item": ["nuoc_mia", 2]},
	"leo_dinh": {"name": "Leo đỉnh", "bike": false, "laps": 1, "medals": [70.0, 88.0, 115.0], "item": ["banh_mi", 2]},
}

const MEDAL_NAMES := ["", "Đồng", "Bạc", "Vàng"]
const FIRST_COINS := 30
const FIRST_XP := 50
const RECORD_COINS := 20


static func gate(p: Vector2, d: Vector2, w: float, r := 0.0) -> Dictionary:
	return {"p": p, "d": d.normalized() if d.length() > 1e-6 else Vector2(0.0, 1.0), "w": w, "r": r}


# How the move a -> b meets the gate: PASS through it (forwards, inside its
# half-width, or into a goal's radius), MISS (forwards across its line but
# beside it), or NONE.
static func cross(g: Dictionary, a: Vector2, b: Vector2) -> int:
	var p: Vector2 = g.p
	if float(g.get("r", 0.0)) > 0.0:
		return Cross.PASS if b.distance_to(p) <= float(g.r) else Cross.NONE
	var d: Vector2 = g.d
	var sa := (a - p).dot(d)
	var sb := (b - p).dot(d)
	if not (sa < 0.0 and sb >= 0.0):
		return Cross.NONE # not crossing, or crossing it backwards
	var t := sa / (sa - sb)
	var x := a.lerp(b, t)
	var side := absf((x - p).dot(Vector2(-d.y, d.x)))
	if side <= float(g.w):
		return Cross.PASS
	if side <= float(g.w) + MISS_BAND:
		return Cross.MISS
	return Cross.NONE


static func new_run(course: String, gate_count: int, laps := 1) -> Dictionary:
	return {
		"course": course, "n": gate_count, "laps": maxi(laps, 1), "total": gate_count * maxi(laps, 1),
		"passed": 0, "time": 0.0, "count": COUNTDOWN, "state": "countdown", "misses": 0,
	}


# The countdown, then the timer. Returns "3" / "2" / "1" as each number
# comes up, "go" on the start, else "".
static func tick(run: Dictionary, dt: float) -> String:
	if run.state == "countdown":
		var before := ceili(float(run.count))
		run.count = float(run.count) - dt
		if float(run.count) <= 0.0:
			run.state = "running"
			run.time = -float(run.count) # the rest of this tick already counts
			run.count = 0.0
			return "go"
		var now := ceili(float(run.count))
		return str(now) if now != before else ""
	if run.state == "running":
		run.time = float(run.time) + dt
	return ""


static func countdown_text(run: Dictionary) -> String:
	return str(ceili(float(run.count))) if run.state == "countdown" else ""


# The gate the racer must pass next (index into the course's gates).
static func next_gate(run: Dictionary) -> int:
	return int(run.passed) % maxi(int(run.n), 1)


# Moves the run on for the racer's move a -> b. Returns "gate", "lap",
# "finish", "miss" (beside the next gate, or through a later one first:
# only the gates in order count) or "".
static func advance(run: Dictionary, gates: Array, a: Vector2, b: Vector2) -> String:
	if run.state != "running" or gates.is_empty():
		return ""
	var g: Dictionary = gates[next_gate(run)]
	var c := cross(g, a, b)
	if c == Cross.PASS:
		run.passed = int(run.passed) + 1
		if int(run.passed) >= int(run.total):
			run.state = "done"
			return "finish"
		return "lap" if int(run.passed) % int(run.n) == 0 else "gate"
	if c == Cross.MISS:
		run.misses = int(run.misses) + 1
		return "miss"
	if int(run.passed) + 1 < int(run.total) and gates.size() > 1:
		var later: Dictionary = gates[(int(run.passed) + 1) % int(run.n)]
		if float(later.get("r", 0.0)) <= 0.0 and cross(later, a, b) == Cross.PASS:
			run.misses = int(run.misses) + 1
			return "miss"
	return ""


# Current lap, 1-based (the last lap once finished).
static func lap(run: Dictionary) -> int:
	return mini(int(run.laps), int(run.passed) / maxi(int(run.n), 1) + 1)


# Gate n of N within the lap (the gates already passed this lap).
static func gate_in_lap(run: Dictionary) -> int:
	if run.state == "done":
		return int(run.n)
	return int(run.passed) % maxi(int(run.n), 1)


static func cancel(run: Dictionary) -> void:
	if run.state == "countdown" or run.state == "running":
		run.state = "cancelled"


static func active(run: Dictionary) -> bool:
	return not run.is_empty() and (run.state == "countdown" or run.state == "running")


# --- records, medals, rewards ---------------------------------------------------

static func is_improvement(best: float, t: float) -> bool:
	return best <= 0.0 or t < best - 1e-6


# Records a finish in `records` ({course: {best, runs, medal}}). Returns
# {first: the first finish of the course, improved: beat an older record,
# record: the best time is now t}.
static func record(records: Dictionary, course: String, t: float, medal_won: int) -> Dictionary:
	var r: Dictionary = records.get(course, {})
	var best := float(r.get("best", -1.0))
	var first := int(r.get("runs", 0)) == 0
	var better := is_improvement(best, t)
	var out := {"first": first, "improved": better and not first and best > 0.0, "record": better}
	r["runs"] = int(r.get("runs", 0)) + 1
	if better:
		r["best"] = t
	r["medal"] = maxi(int(r.get("medal", 0)), medal_won)
	records[course] = r
	return out


static func best(records: Dictionary, course: String) -> float:
	return float(records.get(course, {}).get("best", -1.0))


# 3 = Vàng, 2 = Bạc, 1 = Đồng, 0 = none, from [gold, silver, bronze] limits.
static func medal(t: float, thresholds: Array) -> int:
	if thresholds.size() < 3:
		return 0
	if t <= float(thresholds[0]):
		return 3
	if t <= float(thresholds[1]):
		return 2
	if t <= float(thresholds[2]):
		return 1
	return 0


static func medal_name(m: int) -> String:
	return MEDAL_NAMES[clampi(m, 0, 3)]


# First finish: 30 xu + 50 KN; a beaten record: +20 xu; gold: the course's
# item. {coins, xp, item: [id, n] or []}.
static func rewards(course: String, first: bool, improved: bool, medal_won: int) -> Dictionary:
	var coins := 0
	var xp := 0
	if first:
		coins += FIRST_COINS
		xp += FIRST_XP
	if improved:
		coins += RECORD_COINS
	var item: Array = []
	if medal_won == 3:
		item = COURSES.get(course, {}).get("item", [])
	return {"coins": coins, "xp": xp, "item": item}


# mm:ss.s
static func fmt(t: float) -> String:
	if t < 0.0:
		return "--:--.-"
	var tenths := int(floor(t * 10.0 + 0.0001))
	return "%02d:%02d.%d" % [tenths / 600, (tenths / 10) % 60, tenths % 10]


# --- position and the NPC riders' rubber band --------------------------------------

# 1-based place of a racer with progress `me` (metres along the course,
# laps included) among the others' progress.
static func place(me: float, others: Array) -> int:
	var p := 1
	for o in others:
		if float(o) > me:
			p += 1
	return p


# Speed factor for an NPC rider `gap` metres ahead of the player (negative:
# behind): behind catches up (up to +8 %), ahead eases off (down to -8 %).
static func rubber(gap: float) -> float:
	return 1.0 - clampf(gap / RUBBER_GAP, -1.0, 1.0) * RUBBER


# Progress along a closed loop from the gates passed and the distance along
# the lap: whole laps plus the arc length s (0..lap_len).
static func loop_progress(laps_done: int, s: float, lap_len: float) -> float:
	return float(laps_done) * lap_len + s

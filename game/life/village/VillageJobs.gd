extends Node3D
# game/life/VillageJobs.gd — villager jobs in the world (3c Task 5), now the
# world side of the notice board's quests (plan 3, Q6).
# JobRules.gd deals the day's three jobs and BoardJobs turns them into quests
# (quests/job_<day>_<i>, posted each morning by the board_post action; taken at
# the notice board or by E on the giver; paid by the quest book). This node runs
# what happens in the world: the yellow "!" / "?" billboards over givers, E
# offers / turn-ins (called through SceneRebuilder's _jobs_* hooks and Home.gd
# for Mẹ), the buffalo and the lost hen following the player, the buffalo pen.
# `jobs` is a view of today's posting records, kept in step by _sync(); a job
# is finished by telling the service what happened (quest_event), never by
# paying it here.
#
# mang_thu completes on delivery: E on the recipient hands the letter over
# and pays out at once (no trip back to the sender).
# Followers are never saved: on load the buffalo is back on its grazing loop
# and an active hen job's hen is back at its lost spot.

const LEGACY_RAY_MASK := 0xFFFFFFFF & ~(1 << 18) # all but the ray-only ground cover (SceneRebuilder.GROUND_COVER_LAYER)
const JobRules = preload("res://game/life/village/JobRules.gd")
const BoardJobs = preload("res://game/quest/BoardJobs.gd")
const Items = preload("res://game/life/shops/Items.gd")
const Geo = preload("res://RealismGeo.gd")

# The buffalo pen ("chuồng"): the straw-ring pasture the old "Chăn trâu"
# activity already used, east of the buffalo's grazing loop, now with a
# bamboo fence and a 2 m gap in its west side.
const PEN_CENTRE := Vector2(31.0, -8.0)
const PEN_HALF := Vector2(3.0, 3.0)
const PEN_GAP := 2.0
const FOLLOW_START := 3.0 # within this the buffalo / hen start to follow
const FOLLOW_LOSE := 25.0 # farther than this they stop and wait
const BUFFALO_NEAR := 2.0 # the buffalo keeps 2–3 m behind the player
const BUFFALO_FAR := 3.0
const BUFFALO_SPEED := 3.2 # a led buffalo walks; a running player leaves it behind
const BUFFALO_WALK_REF := 1.2 # RealismAnimals speed ref while led (walk clip rate = speed / ref)
const BUFFALO_REACH := 1.4 # nose ahead of the node origin (a 2.5 m buffalo)
const BUFFALO_HALF_W := 0.4
const BUFFALO_EYE := 0.7
const BUFFALO_HOME_SPEED := 1.3
const PEN_LEAVE := 40.0 # a penned buffalo goes home once the player is this far off
const BLOCKED_TELEPORT := 4.0
const HEN_REACH := 0.25
const HEN_HALF_W := 0.1
const HEN_EYE := 0.25
const HEN_HOME_SPEED := 2.0
const HEN_NEAR := 1.2
const HEN_FAR := 2.0
const HEN_SPEED := 4.6
const HEN_MIN_AWAY := 60.0 # the hen is lost at least this far from its owner
const HEN_HANDOVER := 5.0 # the hen must be this close to the giver on E
const MARKER_RANGE := 70.0
const MARKER_HEIGHT := 2.2 # above the feet: clear of a grown-up's head and nón lá
const MARKER_GROW_FROM := 12.0 # beyond this the marker grows with distance (constant screen size)
const MARKER_MAX_SCALE := 4.0
const MARKER_COLOUR := Color(1.0, 0.82, 0.18)

# Where a hen gets lost: [x, z, hint]. Dry open ground, checked again at
# spawn time (water / roofs nudge it to a nearby clear spot).
const HEN_SPOTS := [
	[-20.0, -66.0, "sân trường"],
	[-44.0, -50.0, "bãi cỏ sau trường"],
	[-20.0, -47.0, "cổng trường"],
	[0.7, 35.8, "bờ kênh"],
	[18.0, 64.0, "ao sen cuối làng"],
	[40.0, 30.0, "bờ ao phía đông"],
	[-5.0, 70.0, "bãi cỏ cuối làng"],
	[58.0, 12.0, "ruộng bên kia kênh"],
]

var game: Node = null
var jobs: Array = [] # today's postings as job dicts (JobRules shape + qid), from the quest state
var day := -999999 # the core day the jobs are of
var pen: Node3D = null
var markers := {} # speaker id -> Label3D
var buffalo_held := false # taken off its grazing loop (following, waiting or penned)
var buffalo_following := false
var hen: Node3D = null
var hen_following := false
var hen_home := Vector3.ZERO
var hen_hint := ""
var _speed := {} # follower -> current speed (m/s)
var _time := 0.0
var _sync_check := 0.0
var _quest_sig := ""
var _seen_day := false # the first new_day (game start) has come
var _buffalo_ref := -1.0
var _buffalo_gallop := ""
var buffalo_returning := false # walking back to its grazing loop (faint / job done)
var buffalo_penned := false # job done, standing in the pen
var hen_returning := false # walking back to its lost spot after a faint
var hen_leaving := false # its job ended at midnight: walking home to its owner, then gone
var hen_leave_to := Vector3.ZERO
const NEW_DAY_TOAST := "Sang ngày mới: việc làng đã đổi."
var teleports := 0 # stuck followers put back behind the player (test hook)
var _blocked := {} # follower -> seconds blocked
var _steer := {} # follower -> last side that worked (+1 / -1)


func setup(g: Node) -> void:
	game = g
	day = _today()
	jobs = []
	_build_pen()
	var combat = game.get("combat")
	if combat != null and combat.has_signal("fainted"):
		combat.fainted.connect(_on_fainted)
	if game.has_signal("new_day"):
		game.new_day.connect(_on_game_new_day)
	var svc = game.get("service")
	if svc != null:
		svc.events_emitted.connect(_on_service_events)


# --- ids, names, nodes ---

# The core day (rolls at 6:00): the day the board's postings are of.
func _today() -> int:
	var svc = game.get("service") if game != null else null
	if svc != null:
		return int(svc.day())
	return int(game._aff_day()) if game != null and game.has_method("_aff_day") else 0


# Grown-up villagers who can give jobs or receive letters: not pupils and
# not the shop clerks (their E opens the shop).
func villager_ids() -> Array:
	var out := []
	if game == null:
		return out
	for p in game.people:
		if not game._aff_is_villager(p):
			continue
		if str(game.npc_states.get(p, {}).get("role", "")) == "clerk":
			continue
		out.append(str(p.name))
	return out


func node_of(id: String) -> Node3D:
	if game == null:
		return null
	if id == JobRules.MOTHER:
		return game.home.mother if game.home != null else null
	for p in game.people:
		if str(p.name) == id:
			return p
	return null


func name_of(id: String) -> String:
	if id == JobRules.MOTHER:
		return "Mẹ"
	var n := node_of(id)
	return str(game.aff_name(n)) if n != null and game.has_method("aff_name") else id


func _names() -> Callable:
	return func(id): return name_of(str(id))


# --- queries & test hooks (Task 6) ---

func job_for(giver: String) -> Dictionary:
	for j in jobs:
		if str(j.giver) == giver:
			return j
	return {}


func state_of(giver: String) -> String:
	return str(job_for(giver).get("state", ""))


func active(template: String) -> Dictionary:
	for j in jobs:
		if str(j.template) == template and str(j.state) == JobRules.ACTIVE:
			return j
	return {}


# Items the active bag jobs still need, {item id: n} (T won't gift these,
# final fix FI2).
func needed_items() -> Dictionary:
	var out := {}
	for j in jobs:
		if str(j.get("state", "")) != JobRules.ACTIVE:
			continue
		var need := JobRules.needs(j)
		if not need.is_empty() and str(need.item) != "":
			out[str(need.item)] = int(out.get(str(need.item), 0)) + int(need.n)
	return out


# Test hook: replaces the giver's job (or the job with that template, else adds one)
# with a fresh offered `template` job (params merged over the dealt ones) by writing
# its posting record; returns the job. The day's cap of taken board jobs is reset
# so that a hook can take as many as it likes.
func force_job(template: String, giver: String, params := {}) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(template + giver)
	var job := JobRules.make_job(template, giver, rng, villager_ids())
	for k in params:
		job.params[k] = params[k]
	var svc = game.service
	var names := {}
	for id in villager_ids():
		names[id] = name_of(str(id))
	names[JobRules.MOTHER] = "Mẹ"
	var qid := ""
	for j in jobs:
		if str(j.giver) == giver:
			qid = str(j.qid)
	if qid == "":
		for j in jobs:
			if str(j.template) == template:
				qid = str(j.qid)
	var old := job_by_qid(qid)
	if not old.is_empty():
		_drop_job(old)
	if qid == "":
		var top := -1
		for j in jobs:
			top = maxi(top, int(BoardJobs.parse_id(str(j.qid))[1]))
		qid = BoardJobs.quest_id(_today(), top + 1)
	svc.state.set_at("quests/" + qid, BoardJobs.record(_today(), job, names))
	svc.state.set_at("daily/counters/board", 0)
	_sync()
	_refresh_quests()
	return job_by_qid(qid)


func job_by_qid(qid: String) -> Dictionary:
	for j in jobs:
		if str(j.get("qid", "")) == qid:
			return j
	return {}


# Where the compass points for a job whose step is a `win` (I4): the buffalo while
# it is still in the field, the pen once it follows; the lost hen, and its owner
# once the hen follows. Vector3.INF when there is nothing to point at.
func guide_pos(qid: String) -> Vector3:
	var j := job_by_qid(qid)
	if j.is_empty() or str(j.get("state", "")) != JobRules.ACTIVE:
		return Vector3.INF
	match str(j.get("template", "")):
		"dat_trau":
			if buffalo_following or (buffalo_held and not buffalo_penned):
				return Vector3(PEN_CENTRE.x, _ground(PEN_CENTRE.x, PEN_CENTRE.y), PEN_CENTRE.y)
			var b = game.get("buffalo") if game != null else null
			return b.position if b != null and b is Node3D else Vector3.INF
		"tim_ga":
			if hen_following or hen == null or not is_instance_valid(hen):
				var g := node_of(str(j.get("giver", "")))
				return g.global_position if g != null and g.is_inside_tree() else (g.position if g != null else Vector3.INF)
			return hen.position
	return Vector3.INF


func pen_contains(pos: Vector3) -> bool:
	return absf(pos.x - PEN_CENTRE.x) < PEN_HALF.x - 0.3 and absf(pos.z - PEN_CENTRE.y) < PEN_HALF.y - 0.3


func pen_centre() -> Vector3:
	return Vector3(PEN_CENTRE.x, _ground(PEN_CENTRE.x, PEN_CENTRE.y), PEN_CENTRE.y)


# --- E: offer, deliver, turn in ---

# What E would do at `id` ("E · Nhận việc" …), or "" (then E just greets).
func e_action(id: String) -> String:
	if _letter_for(id) != {}:
		return "E · Đưa thư"
	var j := job_for(id)
	if j.is_empty():
		return ""
	if str(j.state) == JobRules.OFFERED:
		return "E · Nhận việc"
	if str(j.state) == JobRules.ACTIVE:
		if can_turn_in(j):
			return "E · Trả việc"
		if str(j.template) == "mang_thu" and game.inventory != null and not game.inventory.has("thu"):
			return "E · Xin lại thư"
	return ""


# E at `id`. True if a job handled it (no greeting then).
func interact(id: String) -> bool:
	var letter := _letter_for(id)
	if not letter.is_empty():
		_finish(letter, JobRules.thanks_line(letter, name_of(id), name_of(str(letter.giver)))) # the quest book takes the letter
		return true
	var j := job_for(id)
	if j.is_empty():
		return false
	match str(j.state):
		JobRules.OFFERED:
			_accept(j)
			return true
		JobRules.ACTIVE:
			if can_turn_in(j):
				_turn_in(j)
				return true
			if str(j.template) == "mang_thu" and game.inventory != null and not game.inventory.has("thu"):
				if game.give_item("thu", 1, false) > 0:
					_toast("Thư đâu rồi? Thôi, %s đưa lá khác đây, lần này cất cho kỹ nhé." % JobRules.pronouns(id, name_of(id))[0])
				else:
					_toast("Túi đầy rồi, bỏ bớt đồ ra rồi hẵng cầm thư.")
				return true
	return false


# The active letter job addressed to `id` while the player carries the letter.
func _letter_for(id: String) -> Dictionary:
	var j := active("mang_thu")
	if j.is_empty() or str(j.params.get("to", "")) != id:
		return {}
	if game.inventory == null or not game.inventory.has("thu"):
		return {}
	return j


# Can this active job be handed in to its giver right now?
func can_turn_in(j: Dictionary) -> bool:
	if str(j.get("state", "")) != JobRules.ACTIVE:
		return false
	match str(j.template):
		"tim_ga":
			var g := node_of(str(j.giver))
			return hen != null and hen_following and g != null and _flat(hen.global_position, g.global_position) <= HEN_HANDOVER
		"dat_trau", "mang_thu":
			return false # the pen / the recipient finish these
	var need := JobRules.needs(j)
	return not need.is_empty() and game.inventory != null and game.inventory.count(str(need.item)) >= int(need.n)


# E on the giver of an offered job: the same quest_accept as at the board. What
# the accepted job does in the world starts in _started() when _sync() sees it.
func _accept(j: Dictionary) -> void:
	if str(j.get("state", "")) != JobRules.OFFERED:
		return
	var r = await game.service.request("quest_accept", {"id": str(j.qid)})
	if not (r is Dictionary) or not bool(r.get("ok", false)):
		var err := str(r.get("error", "")) if r is Dictionary else ""
		_toast(_refusal(err), 3.5)
		return
	_sync()


func _refusal(err: String) -> String:
	match err:
		"board_full":
			return "Hôm nay cháu nhận đủ ba việc rồi, mai quay lại nhé."
		"expired":
			return "Việc này hôm qua rồi, giờ không còn nữa."
	return "Chưa nhận được việc này."


# A job just went from offered to active: the giver's words, the letter in the
# bag (the quest book handed it over), the lost hen out in the world.
func _started(j: Dictionary) -> void:
	var id := str(j.giver)
	var line := JobRules.offer_line(j, name_of(id), _names())
	match str(j.template):
		"mang_thu":
			if game.inventory != null and not game.inventory.has("thu"):
				line += "\n(Túi đầy — thư gửi về nhà rồi, dọn bớt đồ ra rồi hẵng xin lại thư.)"
		"tim_ga":
			_spawn_hen(j)
			line += "\nHình như gà chạy về phía %s rồi." % hen_hint
	_toast(line, 6.5)
	_refresh_quests()
	if game.has_method("save_now"):
		game.save_now()


func _turn_in(j: Dictionary) -> void:
	if str(j.template) == "tim_ga":
		_remove_hen()
	_finish(j, JobRules.thanks_line(j, name_of(str(j.giver))))


# The event that finishes the job in the quest book: the buffalo and the hen are
# "win <quest id>", the bag jobs a talk with the giver (which hands the items in),
# the letter a talk with its recipient.
func _finish_event(j: Dictionary) -> Dictionary:
	match str(j.template):
		"dat_trau", "tim_ga":
			return {"type": "win", "target": str(j.qid)}
		"mang_thu":
			return {"type": "talk", "target": str(j.params.get("to", ""))}
	return {"type": "talk", "target": str(j.giver)}


# Finishes a job: tells the quest book (which spends the items and pays xu and KN
# once), then the thanks toast, the giver's affinity +10 and a save. A coroutine
# that is started and left running (the service answers at once).
func _finish(j: Dictionary, thanks: String) -> void:
	if str(j.get("state", "")) != JobRules.ACTIVE:
		return
	await game.service.request("quest_event", _finish_event(j))
	_sync()
	if str(j.get("state", "")) != JobRules.DONE:
		return # the quest book did not finish it (the items were not there)
	var id := str(j.giver)
	_toast(JobRules.done_toast(j, _names()) + "\n" + thanks, 5.0)
	if game.affinity != null:
		game.affinity.job_done(id)
		if game.has_method("_aff_thanks"):
			game._aff_thanks(id, name_of(id))
	_refresh_quests()
	if game.has_method("save_now"):
		game.save_now()


func _toast(text: String, hold := 2.6) -> void:
	if game == null or not game.has_method("_toast"):
		return
	game._toast(text)
	if "toast_time" in game and game.toast_label != null and game.toast_label.text == text:
		game.toast_time = maxf(float(game.toast_time), hold)


# --- the day ---

# The game's new_day (at start and at each 6:00): today's postings.
func _on_game_new_day(_season := {}) -> void:
	var live := _seen_day
	_seen_day = true
	_new_day(_today(), live)


# `live` (the rollover while playing, final fix M-midnight): the followers walk
# off instead of jumping or vanishing, and a toast says why. The board posts the
# new day's sheets (board_post) and yesterday's jobs are gone from the quest book.
func _new_day(d: int, live := false) -> void:
	# I2: the first new_day after a load finds today's jobs just rebuilt from the
	# quest state (an active letter job carries its letter in the bag): keep them
	# and only post and sync; anything else is yesterday's.
	var keep := not live and day == d and not jobs.is_empty()
	if not keep:
		for j in jobs:
			if live:
				_let_go_job(j)
			else:
				_drop_job(j)
		jobs = []
	day = d
	await _post_board()
	_sync(true)
	_drop_stale_letter()
	_refresh_quests()
	if live and game != null and game.has_method("_toast"):
		game._toast(NEW_DAY_TOAST, true) # priority: it explains the vanished jobs
		if "toast_time" in game:
			game.toast_time = maxf(float(game.toast_time), 4.0)


# board_post: the villagers of the scene and their names are the words on the sheet.
func _post_board() -> void:
	var svc = game.get("service") if game != null else null
	if svc == null:
		return
	var ids := villager_ids()
	var names := {}
	for id in ids:
		names[str(id)] = name_of(str(id))
	await svc.request("board_post", {"day": svc.day(), "villagers": ids, "names": names})


# The midnight version of _drop_job: a led buffalo walks back to its
# grazing loop (as after a faint), a following hen walks home to its owner
# and is gone once there; the letter is taken back.
func _let_go_job(j: Dictionary) -> void:
	match str(j.get("template", "")):
		"dat_trau":
			if buffalo_following or (buffalo_held and not buffalo_penned):
				buffalo_following = false
				buffalo_returning = true
				if game.buffalo != null:
					_speed[game.buffalo] = 0.0
		"tim_ga":
			if hen != null and is_instance_valid(hen):
				var g := node_of(str(j.get("giver", "")))
				hen_following = false
				hen_returning = false
				hen_leaving = true
				hen_leave_to = g.global_position if g != null else hen_home
				_blocked.erase(hen)
		_:
			_drop_job(j)


# A letter in the bag with no quest waiting for it (no active mang_thu job, no
# active quest with a deliver step for a letter) after a new day, live or on
# load, is stale: take it back.
func _drop_stale_letter() -> void:
	if game == null or game.inventory == null or not game.inventory.has("thu"):
		return
	if active("mang_thu").is_empty() and not _letter_wanted():
		game.inventory.remove("thu", game.inventory.count("thu"))


# Is any active quest (the post office's, say) waiting for a letter to be handed in?
func _letter_wanted() -> bool:
	var qt = game.get("quest_tracker") if game != null else null
	if qt == null:
		return false
	for s in qt.active_steps():
		var st: Dictionary = s.get("_step", {})
		if str(st.get("type", "")) == "deliver" and str(st.get("item", "")) == "thu":
			return true
	return false


# Undo a job's world state (followers home, the letter taken back).
func _drop_job(j: Dictionary) -> void:
	match str(j.get("template", "")):
		"dat_trau":
			if str(j.get("state", "")) != JobRules.OFFERED: # an offered sheet never held the buffalo
				_release_buffalo()
		"tim_ga":
			_remove_hen()
		"mang_thu":
			if str(j.get("state", "")) == JobRules.ACTIVE and game.inventory != null and game.inventory.has("thu") and not _letter_wanted_besides(j):
				game.inventory.remove("thu", game.inventory.count("thu"))


# Another active quest than this job waits for a letter.
func _letter_wanted_besides(j: Dictionary) -> bool:
	var qt = game.get("quest_tracker") if game != null else null
	if qt == null:
		return false
	for s in qt.active_steps():
		var st: Dictionary = s.get("_step", {})
		if str(s.get("id", "")) != str(j.get("qid", "")) and str(st.get("type", "")) == "deliver" and str(st.get("item", "")) == "thu":
			return true
	return false


# --- the postings, from the quest state ---

func _on_service_events(events: Array) -> void:
	for e in events:
		if e is Dictionary and str(e.get("type", "")) == "set" and str(e.get("path", "")).begins_with("quests/"):
			call_deferred("_sync")
			return


# Brings `jobs` in line with today's posting records: new ones appear, changed
# ones are updated in place (a held dictionary stays valid), a job that went from
# offered to active starts (_started), one that vanished is dropped. `initial`:
# a load or a new day, nothing is announced (a hen for an active tim_ga job is
# put back without a word).
func _sync(initial := false) -> void:
	var svc = game.get("service") if game != null else null
	if svc == null:
		return
	var states = svc.state.get_at("quests", {})
	if not (states is Dictionary):
		return
	var today := _today()
	var seen := {}
	var order: Array = []
	for key in states:
		var rec = states[key]
		if BoardJobs.is_id(str(key)) and rec is Dictionary and rec.get("job") is Dictionary and int(rec.get("day", -1)) == today:
			order.append(str(key))
	order.sort_custom(func(a, b): return int(BoardJobs.parse_id(a)[1]) < int(BoardJobs.parse_id(b)[1]))
	var started: Array = []
	for key in order:
		var fresh := BoardJobs.job_of(states[key])
		if fresh.is_empty():
			continue
		fresh["qid"] = key
		seen[key] = true
		var j := job_by_qid(key)
		if j.is_empty():
			jobs.append(fresh)
			if str(fresh.state) == JobRules.ACTIVE and str(fresh.template) == "tim_ga":
				_spawn_hen(fresh)
			continue
		var was := str(j.state)
		if str(j.template) != str(fresh.template) or str(j.giver) != str(fresh.giver) or j.params != fresh.params:
			_drop_job(j) # a forced replacement
			j.clear()
			j.merge(fresh)
			if str(fresh.state) == JobRules.ACTIVE and str(fresh.template) == "tim_ga":
				_spawn_hen(fresh)
			continue
		j["state"] = fresh.state
		j["xu"] = fresh.xu
		j["xp"] = fresh.xp
		if was == JobRules.OFFERED and str(fresh.state) == JobRules.ACTIVE and not initial:
			started.append(j)
	for j in jobs.duplicate():
		if not seen.has(str(j.get("qid", ""))):
			_drop_job(j)
			jobs.erase(j)
	day = today
	for j in started:
		_started(j)
	_quest_sig = "\n".join(quest_lines())


# The jobs live in the quest state (saved with the core); the save keeps only
# the day for older readers.
func to_dict() -> Dictionary:
	return {"day": day}


func from_dict(_d: Dictionary) -> void:
	for j in jobs:
		_drop_job(j)
	jobs = []
	day = _today()
	_sync(true)
	_drop_stale_letter() # a letter saved on an earlier day (M5)
	_refresh_quests()


# --- frame ---

func _physics_process(delta: float) -> void:
	if game == null or game.player == null:
		return
	_time += delta
	_sync_check -= delta
	if _sync_check <= 0.0:
		_sync_check = 1.0
		_sync() # a safety net: the events_emitted hook does the work
	_update_buffalo(delta)
	_update_hen(delta)


func _process(_delta: float) -> void:
	if game != null and game.player != null:
		_update_markers()


# A follower's step toward `target`: speeds up past `far`, eases off inside
# it and stands still within `near`, turning to face where it goes. Solid
# world colliders (walls, the pen fence) are felt for with rays ahead: when
# the way is blocked it steers sideways (the last good side first, then the
# other); `radius` is how far ahead its nose reaches, `half_w` its half
# width, `eye` the ray height. A follower that makes no headway past a
# blocked path for BLOCKED_TELEPORT s is put back just behind the player
# (only when `rescue`). Returns the distance to the target.
func _follow(node: Node3D, target: Vector3, near: float, far: float, max_speed: float, delta: float, radius := 0.3, half_w := 0.1, eye := 0.3, rescue := false) -> float:
	var to := Vector2(target.x - node.position.x, target.z - node.position.z)
	var d := to.length()
	var want := 0.0
	if d > far:
		want = clampf(1.0 + (d - far) * 1.6, 0.0, max_speed)
	elif d > near:
		want = clampf((d - near) * 1.2, 0.0, max_speed)
	var spd := move_toward(float(_speed.get(node, 0.0)), want, max_speed * 2.0 * delta)
	_speed[node] = spd
	var stuck := false
	if d > 0.01 and spd > 0.0:
		var dir := to / d
		var step := minf(spd * delta, maxf(d - near * 0.5, 0.0))
		var go := _clear_dir(node, dir, radius + step, half_w, eye)
		stuck = go != dir
		if go != Vector2.ZERO:
			node.position.x += go.x * step
			node.position.z += go.y * step
			node.rotation.y = lerp_angle(node.rotation.y, atan2(go.x, go.y), minf(1.0, delta * 5.0))
		else:
			_speed[node] = 0.0
		node.rotation.x = 0.0
		node.rotation.z = 0.0
	node.position.y = _ground(node.position.x, node.position.z)
	if stuck and d > far:
		_blocked[node] = float(_blocked.get(node, 0.0)) + delta
	else:
		_blocked[node] = 0.0
	if rescue and float(_blocked.get(node, 0.0)) > BLOCKED_TELEPORT:
		_blocked[node] = 0.0
		_teleport_behind_player(node, far, half_w, eye)
	return d


# The direction to move in: `dir` if clear, else the first clear of 45 and
# 90 degrees either side (the side that last worked first), else ZERO.
func _clear_dir(node: Node3D, dir: Vector2, reach: float, half_w: float, eye: float) -> Vector2:
	if not _blocked_ray(node.position, dir, reach, half_w, eye):
		return dir
	var side := float(_steer.get(node, 1.0))
	for ang in [0.785, 1.571]:
		for sgn in [side, -side]:
			var cand := dir.rotated(float(ang) * float(sgn))
			if not _blocked_ray(node.position, cand, reach, half_w, eye):
				_steer[node] = sgn
				return cand
	return Vector2.ZERO


# True if a wall / fence / other solid is within `reach` along `dir` (a centre
# ray and one each side at `half_w`); floors and gentle slopes don't count.
func _blocked_ray(at: Vector3, dir: Vector2, reach: float, half_w: float, eye: float) -> bool:
	if game == null or not game.is_inside_tree():
		return false
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state
	var fwd := Vector3(dir.x, 0.0, dir.y)
	var side := Vector3(-dir.y, 0.0, dir.x) * half_w
	var exclude: Array[RID] = []
	if game.player != null:
		exclude.append(game.player.get_rid())
	for off in [Vector3.ZERO, side, -side]:
		var from: Vector3 = at + Vector3(0.0, eye, 0.0) + off
		var q := PhysicsRayQueryParameters3D.create(from, from + fwd * reach, LEGACY_RAY_MASK)
		q.exclude = exclude
		var hit := space.intersect_ray(q)
		if not hit.is_empty() and (hit.normal as Vector3).y < 0.6:
			return true
	return false


# Puts a stuck follower 1 m past `far` from the player, on a clear spot the
# player can walk to: out of the camera's view if any such spot is, else as
# near straight behind the player as possible.
func _teleport_behind_player(node: Node3D, far: float, half_w: float, eye: float) -> void:
	var p: Vector3 = game.player.position
	var h: float = float(game.get("heading_angle")) if game.get("heading_angle") != null else 0.0
	var behind := Vector2(-sin(h), -cos(h))
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	var best := Vector3.INF
	var best_score := INF
	for k in 12:
		var dir := behind.rotated(TAU * float(k) / 12.0)
		var q := Vector3(p.x + dir.x * (far + 1.0), 0.0, p.z + dir.y * (far + 1.0))
		q.y = _ground(q.x, q.z)
		# reachable from the player in a straight line, with room to stand
		if _blocked_ray(Vector3(p.x, q.y, p.z), dir, far + 1.0 + half_w, half_w, eye):
			continue
		var score := float(k if k <= 6 else 12 - k)
		if cam != null and cam.is_position_in_frustum(q + Vector3(0.0, eye, 0.0)):
			score += 20.0
		if score < best_score:
			best_score = score
			best = q
	if best == Vector3.INF:
		return
	node.position = best
	node.rotation.y = atan2(p.x - best.x, p.z - best.z)
	_speed[node] = 0.0
	teleports += 1


func _ground(x: float, z: float) -> float:
	return maxf(float(game._ground_height(x, z)), -0.2) if game != null else 0.0


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- the buffalo (dat_trau) ---

func _update_buffalo(delta: float) -> void:
	var b: Node3D = game.buffalo
	if b == null:
		return
	var job := active("dat_trau")
	var p: Vector3 = game.player.position
	var d := _flat(p, b.position)
	if not job.is_empty():
		# the job wins over the old "Chăn trâu" herding game
		if str(game.activity.get("id", "")) == "buffalo" and game.has_method("_end_activity"):
			game._end_activity(false)
		if not buffalo_following and not _dead() and d <= FOLLOW_START:
			_hold_buffalo()
			buffalo_following = true
			buffalo_returning = false
			buffalo_penned = false
			_toast("Trâu ngoan ngoãn đi theo rồi. Dắt nó về chuồng có vòng rơm nhé!")
	elif buffalo_penned and d > PEN_LEAVE:
		# job done and the player gone: it ambles back to its grazing loop
		buffalo_penned = false
		buffalo_returning = true
	if buffalo_following:
		if d > FOLLOW_LOSE:
			buffalo_following = false
			_speed[b] = 0.0
			_toast("Trâu đứng lại gặm cỏ rồi. Quay lại dắt nó đi tiếp nhé.")
			return
		_follow(b, p, BUFFALO_NEAR, BUFFALO_FAR, BUFFALO_SPEED, delta, BUFFALO_REACH, BUFFALO_HALF_W, BUFFALO_EYE, true)
		if pen_contains(b.position):
			buffalo_following = false
			buffalo_penned = true
			_speed[b] = 0.0
			_finish(job, "Trâu vào chuồng rồi! %s giỏi lắm." % JobRules.pronouns(str(job.giver), name_of(str(job.giver)))[1])
	elif buffalo_returning:
		var home := buffalo_loop_pos()
		var hd := _follow(b, home, 0.2, 0.6, BUFFALO_HOME_SPEED, delta, BUFFALO_REACH, BUFFALO_HALF_W, BUFFALO_EYE)
		if hd < 0.8 or float(_blocked.get(b, 0.0)) > BLOCKED_TELEPORT:
			_release_buffalo() # back on the loop (a stuck walk home just rejoins it)
	else:
		_speed[b] = 0.0


# Where the ambient grazing loop (SceneRebuilder._update_life) has the
# buffalo right now: walking there hands it back without a jump.
func buffalo_loop_pos() -> Vector3:
	var b: Node3D = game.buffalo
	var base: Vector3 = game.entity_bases.get(b, b.position)
	var angle: float = float(game.elapsed) * 0.055
	return Vector3(base.x + sin(angle) * 5.5, base.y, base.z + cos(angle) * 3.3)


# The job's own prompt beside the buffalo while dat_trau is active, or "".
func buffalo_prompt() -> String:
	var b: Node3D = game.buffalo
	if b == null or game.player == null or active("dat_trau").is_empty():
		return ""
	if _flat(game.player.position, b.position) > FOLLOW_START + 1.0:
		return ""
	return "Dắt trâu về chuồng · " + ("trâu đang theo, đi về chuồng có vòng rơm" if buffalo_following else "lại gần để dắt trâu")


# The old herding station stays hidden while a job has the buffalo.
func buffalo_busy() -> bool:
	return buffalo_held or not active("dat_trau").is_empty()


func _dead() -> bool:
	return game.stats != null and bool(game.stats.dead)


# Fainting (Combat.fainted): followers let go; the buffalo walks home, the
# hen goes back to where it was lost. The jobs stay active.
func _on_fainted() -> void:
	if buffalo_following or (buffalo_held and not buffalo_penned):
		buffalo_following = false
		buffalo_returning = true
		if game.buffalo != null:
			_speed[game.buffalo] = 0.0
	if hen != null and hen_following:
		hen_following = false
		hen_returning = true


func _hold_buffalo() -> void:
	var b: Node3D = game.buffalo
	if b == null or buffalo_held:
		return
	buffalo_held = true
	b.set_meta("job_hold", true)
	# led, it walks: the Walk clip at any speed (no Gallop while held)
	var entry := _fauna_entry(b)
	if not entry.is_empty():
		_buffalo_ref = float(entry.ref)
		entry.ref = BUFFALO_WALK_REF
		if entry.clips.has("Gallop"):
			_buffalo_gallop = str(entry.clips.Gallop)
			entry.clips.erase("Gallop")


# Back to its grazing loop at home (SceneRebuilder's ambient buffalo code).
func _release_buffalo() -> void:
	var b: Node3D = game.buffalo if game != null else null
	buffalo_following = false
	buffalo_returning = false
	buffalo_penned = false
	if b == null or not buffalo_held:
		return
	buffalo_held = false
	b.remove_meta("job_hold")
	var entry := _fauna_entry(b)
	if not entry.is_empty() and _buffalo_ref > 0.0:
		entry.ref = _buffalo_ref
		if _buffalo_gallop != "":
			entry.clips["Gallop"] = _buffalo_gallop


func _fauna_entry(node: Node3D) -> Dictionary:
	var r = game.realism
	if r == null or r.get("fauna") == null:
		return {}
	for a in r.fauna.animals:
		if a.node == node:
			return a
	return {}


func _build_pen() -> void:
	if game == null or game.scene_root == null:
		return
	pen = Node3D.new()
	pen.name = "BuffaloPen"
	game.scene_root.add_child(pen)
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.045
	post_mesh.bottom_radius = 0.055
	post_mesh.height = 1.15
	post_mesh.radial_segments = 8
	var mat := _material(Color(0.62, 0.56, 0.34), "WOOD")
	var hx := PEN_HALF.x
	var hz := PEN_HALF.y
	var corners := [Vector2(-hx, -hz), Vector2(hx, -hz), Vector2(hx, hz), Vector2(-hx, hz)]
	for side in 4:
		var a: Vector2 = corners[side]
		var b: Vector2 = corners[(side + 1) % 4]
		var west := side == 3 # (-hx, hz) -> (-hx, -hz): the gap faces the grazing loop
		var runs := [[a, b]]
		if west:
			var mid := (a + b) * 0.5
			var half_gap := (b - a).normalized() * (PEN_GAP * 0.5)
			runs = [[a, mid - half_gap], [mid + half_gap, b]]
		for run in runs:
			var r0: Vector2 = PEN_CENTRE + run[0]
			var r1: Vector2 = PEN_CENTRE + run[1]
			var n := maxi(1, int(ceil(r0.distance_to(r1) / 1.0)))
			for k in n + 1:
				var q := r0.lerp(r1, float(k) / float(n))
				var post := MeshInstance3D.new()
				post.mesh = post_mesh
				post.material_override = mat
				post.position = Vector3(q.x, _ground(q.x, q.y) + post_mesh.height * 0.5 - 0.08, q.y)
				post.rotation = Vector3(sin(q.x * 3.1) * 0.04, 0.0, cos(q.y * 2.7) * 0.04)
				pen.add_child(post)
			var body := StaticBody3D.new()
			body.name = "FenceRun"
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(0.12, 1.2, r0.distance_to(r1) + 0.12)
			shape.shape = box
			body.add_child(shape)
			var mid_run := (r0 + r1) * 0.5
			body.position = Vector3(mid_run.x, _ground(mid_run.x, mid_run.y) + 0.6, mid_run.y)
			body.rotation.y = atan2((r1 - r0).x, (r1 - r0).y)
			pen.add_child(body)
			for h in [0.45, 0.88]:
				var rail := MeshInstance3D.new()
				var rm := CylinderMesh.new()
				rm.top_radius = 0.03
				rm.bottom_radius = 0.03
				rm.height = r0.distance_to(r1) + 0.16
				rm.radial_segments = 6
				rail.mesh = rm
				rail.material_override = mat
				var m := (r0 + r1) * 0.5
				rail.position = Vector3(m.x, (_ground(r0.x, r0.y) + _ground(r1.x, r1.y)) * 0.5 + h, m.y)
				var dir := (r1 - r0).normalized()
				# a cylinder's axis is y: lay it along the run
				rail.basis = Basis.looking_at(Vector3(dir.x, 0.0, dir.y), Vector3.UP) * Basis(Vector3.RIGHT, PI * 0.5)
				pen.add_child(rail)


func _material(c: Color, layer: String) -> Material:
	var r = game.realism
	if r != null and r.albedo_layers != null:
		var l: int = r.WOOD if layer == "WOOD" else r.FABRIC
		return r._surface({"base": c, "top": l, "side": l, "tint": 0.9, "rough": 0.75, "object_space": true, "tile": 0.35, "macro": 0.0})
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.8
	return m


# --- the hen (tim_ga) ---

# Picks the day's lost spot (deterministic from the job, ≥ 60 m from the
# giver) and puts the hen there.
func _spawn_hen(j: Dictionary) -> void:
	_remove_hen()
	var g := node_of(str(j.giver))
	var from: Vector3 = g.global_position if g != null else game.player.position
	var far: Array = []
	var best: Array = HEN_SPOTS[0]
	var best_d := -1.0
	for s in HEN_SPOTS:
		var d := Vector2(float(s[0]) - from.x, float(s[1]) - from.z).length()
		if d >= HEN_MIN_AWAY:
			far.append(s)
		if d > best_d:
			best_d = d
			best = s
	var seed_i := int(j.params.get("spot", 0))
	var spot: Array = far[seed_i % far.size()] if not far.is_empty() else best
	hen_hint = str(spot[2])
	var at := _clear_spot(Vector2(float(spot[0]), float(spot[1])))
	hen_home = at
	hen = _build_hen()
	hen.position = at
	hen.rotation.y = float(seed_i % 628) / 100.0
	game.scene_root.add_child(hen)
	hen_following = false
	_speed[hen] = 0.0


# Nudges a spot off water and out from under roofs / props.
func _clear_spot(xz: Vector2) -> Vector3:
	var space: PhysicsDirectSpaceState3D = game.get_world_3d().direct_space_state if game.is_inside_tree() else null
	for r in [0.0, 2.5, 5.0, 8.0, 12.0]:
		for k in (1 if r == 0.0 else 8):
			var ang := TAU * float(k) / 8.0
			var q: Vector2 = xz + Vector2(cos(ang), sin(ang)) * float(r)
			var y := _ground(q.x, q.y)
			var p := Vector3(q.x, y, q.y)
			if y < -0.05:
				continue
			if game.fishing != null and game.fishing.near_water(p):
				continue
			if space != null:
				var ray := PhysicsRayQueryParameters3D.create(p + Vector3(0.0, 6.0, 0.0), p + Vector3(0.0, 0.05, 0.0), LEGACY_RAY_MASK)
				if not space.intersect_ray(ray).is_empty():
					continue
			return p
	return Vector3(xz.x, _ground(xz.x, xz.y), xz.y)


func _remove_hen() -> void:
	if hen != null and is_instance_valid(hen):
		_speed.erase(hen)
		hen.queue_free()
	hen = null
	hen_following = false
	hen_returning = false
	hen_leaving = false


func _update_hen(delta: float) -> void:
	if hen == null or not is_instance_valid(hen):
		return
	var body: Node3D = hen.get_node_or_null("Body")
	var p: Vector3 = game.player.position
	var d := _flat(p, hen.position)
	var moving := false
	if hen_leaving:
		# yesterday's hen: it trots home to its owner, then is gone
		var ld := _follow(hen, hen_leave_to, 0.6, 1.2, HEN_HOME_SPEED, delta, HEN_REACH, HEN_HALF_W, HEN_EYE)
		moving = float(_speed.get(hen, 0.0)) > 0.1
		if ld < 1.3 or float(_blocked.get(hen, 0.0)) > BLOCKED_TELEPORT or d > PEN_LEAVE:
			_remove_hen()
			return
	elif not hen_following and not _dead() and d <= FOLLOW_START:
		hen_following = true
		hen_returning = false
		_toast("Bắt được gà rồi! Nó lon ton chạy theo, mang về cho %s thôi." % name_of(str(active("tim_ga").get("giver", ""))))
	elif hen_following and d > FOLLOW_LOSE:
		hen_following = false
		_toast("Gà lạc mất rồi, quay lại tìm nó đi.")
	if hen_leaving:
		pass # stepped above
	elif hen_following:
		_follow(hen, p, HEN_NEAR, HEN_FAR, HEN_SPEED, delta, HEN_REACH, HEN_HALF_W, HEN_EYE, true)
		moving = float(_speed.get(hen, 0.0)) > 0.1
	elif hen_returning:
		var hd := _follow(hen, hen_home, 0.2, 0.5, HEN_HOME_SPEED, delta, HEN_REACH, HEN_HALF_W, HEN_EYE)
		moving = float(_speed.get(hen, 0.0)) > 0.1
		if hd < 0.6 or float(_blocked.get(hen, 0.0)) > BLOCKED_TELEPORT:
			hen_returning = false
			if hd >= 0.6:
				hen.position = hen_home # stuck on the way: it found its own way back
	else:
		# pottering about its spot, pecking
		var t := _time * 0.35
		var target := hen_home + Vector3(sin(t) * 1.2, 0.0, cos(t * 0.8) * 0.9)
		_follow(hen, target, 0.05, 0.4, 0.6, delta, HEN_REACH, HEN_HALF_W, HEN_EYE)
		moving = float(_speed.get(hen, 0.0)) > 0.1
	if body != null:
		if moving:
			var s := float(_speed.get(hen, 0.0))
			body.position.y = absf(sin(_time * (10.0 + s * 2.0))) * 0.03
			body.rotation = Vector3(0.12, 0.0, sin(_time * (10.0 + s * 2.0)) * 0.1)
		else:
			var peck := maxf(0.0, sin(_time * 3.1)) if fmod(_time, 4.0) < 1.6 else 0.0
			body.position.y = 0.0
			body.rotation = Vector3(peck * 0.55, 0.0, 0.0)


# A brown hen (gà mái ta) built from ellipsoids and lofts, ~0.45 m tall,
# facing +z: body, tail, neck and head, comb and wattle, beak, legs.
func _build_hen() -> Node3D:
	var root := Node3D.new()
	root.name = "LostHen"
	var body_root := Node3D.new()
	body_root.name = "Body"
	root.add_child(body_root)
	var parts := {"feather": Geo.new(), "dark": Geo.new(), "comb": Geo.new(), "beak": Geo.new()}
	var f: Geo = parts.feather
	f.ellipsoid(Vector3(0.0, 0.25, 0.0), Vector3(0.12, 0.12, 0.17))
	f.ring_loft([
		[Vector3(0.0, 0.29, 0.1), Vector3(0.065, 0.0, 0.0), Vector3(0.0, 0.05, 0.03)],
		[Vector3(0.0, 0.37, 0.14), Vector3(0.045, 0.0, 0.0), Vector3(0.0, 0.0, 0.04)],
		[Vector3(0.0, 0.42, 0.15), Vector3(0.04, 0.0, 0.0), Vector3(0.0, 0.0, 0.04)]], false, false)
	f.ellipsoid(Vector3(0.0, 0.44, 0.16), Vector3(0.045, 0.045, 0.055))
	var dk: Geo = parts.dark
	dk.ellipsoid(Vector3(0.0, 0.34, -0.15), Vector3(0.045, 0.1, 0.06))
	for side in [-1.0, 1.0]:
		dk.ellipsoid(Vector3(side * 0.07, 0.275, -0.03), Vector3(0.06, 0.07, 0.14)) # folded wing, tucked into the flank
		(parts.beak as Geo).ring_loft([[Vector3(side * 0.025, 0.14, 0.0), Vector3(0.008, 0.0, 0.0), Vector3(0.0, 0.0, 0.008)], [Vector3(side * 0.03, 0.0, 0.01), Vector3(0.007, 0.0, 0.0), Vector3(0.0, 0.0, 0.007)]], false, true)
		(parts.beak as Geo).ring_loft([[Vector3(side * 0.03, 0.005, -0.01), Vector3(0.006, 0.0, 0.0), Vector3(0.0, 0.004, 0.0)], [Vector3(side * 0.03, 0.005, 0.06), Vector3(0.002, 0.0, 0.0), Vector3(0.0, 0.002, 0.0)]], true, true)
	var cb: Geo = parts.comb
	cb.ellipsoid(Vector3(0.0, 0.495, 0.165), Vector3(0.012, 0.025, 0.04))
	cb.ellipsoid(Vector3(0.0, 0.405, 0.2), Vector3(0.01, 0.022, 0.012))
	(parts.beak as Geo).ring_loft([[Vector3(0.0, 0.44, 0.205), Vector3(0.014, 0.0, 0.0), Vector3(0.0, 0.01, 0.0)], [Vector3(0.0, 0.435, 0.245), Vector3(0.002, 0.0, 0.0), Vector3(0.0, 0.002, 0.0)]], true, true)
	var colours := {"feather": Color(0.62, 0.36, 0.17), "dark": Color(0.42, 0.24, 0.12), "comb": Color(0.78, 0.12, 0.1), "beak": Color(0.86, 0.68, 0.28)}
	var mesh := ArrayMesh.new()
	for key in parts:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, (parts[key] as Geo).to_arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, _hen_material(colours[key]))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body_root.add_child(mi)
	# eyes
	var eye_mesh := SphereMesh.new()
	eye_mesh.radius = 0.008
	eye_mesh.height = 0.016
	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color(0.05, 0.04, 0.03)
	for side in [-1.0, 1.0]:
		var e := MeshInstance3D.new()
		e.mesh = eye_mesh
		e.material_override = eye_mat
		e.position = Vector3(side * 0.04, 0.455, 0.185)
		body_root.add_child(e)
	return root


func _hen_material(c: Color) -> Material:
	var r = game.realism
	if r != null and r.albedo_layers != null:
		return r._surface({"base": c, "top": r.FABRIC, "side": r.FABRIC, "tint": 1.0, "rough": 0.95, "object_space": true, "tile": 0.12, "macro": 0.0})
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	return m


# --- markers ---

# speaker id -> "!" (a job on offer) or "?" (something to hand in).
func marker_texts() -> Dictionary:
	var out := {}
	for j in jobs:
		var id := str(j.giver)
		match str(j.state):
			JobRules.OFFERED:
				if not out.has(id):
					out[id] = "!"
			JobRules.ACTIVE:
				if can_turn_in(j):
					out[id] = "?"
				if str(j.template) == "mang_thu" and game.inventory != null and game.inventory.has("thu"):
					out[str(j.params.get("to", ""))] = "?"
	return out


func _update_markers() -> void:
	var want := marker_texts()
	for id in markers.keys():
		if not want.has(id):
			var old: Label3D = markers[id]
			if is_instance_valid(old):
				old.queue_free()
			markers.erase(id)
	var p: Vector3 = game.player.position
	var hidden: bool = bool(game.get("overview"))
	for id in want:
		var n := node_of(str(id))
		if n == null or not is_instance_valid(n):
			continue
		var label: Label3D = markers.get(id, null)
		if label == null or not is_instance_valid(label):
			label = _make_marker()
			markers[id] = label
		label.text = str(want[id])
		label.global_position = n.global_position + Vector3(0.0, MARKER_HEIGHT + sin(_time * 2.6 + float(hash(id) % 7)) * 0.06, 0.0)
		var d := _flat(p, n.global_position)
		var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
		if cam != null:
			d = cam.global_position.distance_to(label.global_position)
		label.scale = Vector3.ONE * clampf(d / MARKER_GROW_FROM, 1.0, MARKER_MAX_SCALE)
		# (a giver indoors for the night — NpcLife hides them — shows no marker)
		label.visible = not hidden and n.is_visible_in_tree() and _flat(p, n.global_position) <= MARKER_RANGE



func _make_marker() -> Label3D:
	var l := Label3D.new()
	l.name = "JobMarker"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.font_size = 128
	l.pixel_size = 0.0042
	l.outline_size = 26
	l.modulate = MARKER_COLOUR
	l.outline_modulate = Color(0.24, 0.14, 0.04, 0.95)
	l.double_sided = true
	l.no_depth_test = false
	l.fixed_size = false
	l.render_priority = 2
	l.outline_render_priority = 1
	add_child(l)
	return l


# --- journal ---

# One line per active / finished job for the quest card and the Nhật ký.
func quest_lines() -> Array[String]:
	var out: Array[String] = []
	for j in jobs:
		var st := str(j.state)
		if st == JobRules.OFFERED:
			continue
		var head := "%s  %s (%s)" % ["✓" if st == JobRules.DONE else "·", JobRules.title(j, _names()), name_of(str(j.giver))]
		out.append(head + ("" if st == JobRules.DONE else "   " + progress(j)))
	return out


func progress(j: Dictionary) -> String:
	if str(j.state) == JobRules.DONE:
		return "xong"
	match str(j.template):
		"dat_trau":
			return "trâu đang theo" if buffalo_following else "tìm trâu"
		"tim_ga":
			return "gà đang theo" if hen_following else "tìm gà"
		"mang_thu":
			return "0/1"
	var need := JobRules.needs(j)
	if need.is_empty():
		return ""
	var have: int = game.inventory.count(str(need.item)) if game.inventory != null else 0
	return "%d/%d" % [mini(have, int(need.n)), int(need.n)]


func _refresh_quests() -> void:
	_quest_sig = "\n".join(quest_lines())
	if game != null and game.has_method("_refresh_quests"):
		game._refresh_quests()

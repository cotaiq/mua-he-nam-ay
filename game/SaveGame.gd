extends RefCounted
# Versioned JSON save of progression, quests and position.

const PATH := "user://save.json"
# v5 (W1.15, AC-09.1): the album and the diary. Their state lives inside the
# core block (profile/album/<kind>/<id>, profile/diary, profile/diary_day),
# which older saves simply do not have — the handlers and the readers treat
# a missing key as "nothing collected yet", so the migration is only the
# version gate itself.
# v6 (R2-G6, AC-16.1→16.3): the base camp and the workshop (profile/base,
# profile/crafts, AR1). Same story as v5 — the readers already treat a
# missing key as "no base yet" — but this time the migration also ENSURES
# the two keys exist (AC-16.2): every v6 save in the wild carries the
# camp's shape, and a damaged one is visible in one log line.
const VERSION := 6


# K7 (R2-G6): a real player's previous save is kept as <path>.bak before
# every overwrite (ADR-05 rule 4), so a bug in a newer build can never be
# the thing that destroyed the last good save. Best-effort: a backup that
# cannot be written must not block the save itself. Same name and meaning
# as the .bak the unreadable-read path keeps - what was there before.
static func write(data: Dictionary, path: String = PATH) -> bool:
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".bak"))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	return true


static func _migrate_v1(parsed: Dictionary) -> void:
	parsed["v"] = 2
	parsed["inventory"] = {"coins": 120, "slots": []}
	parsed["chest"] = {"coins": 0, "slots": []}
	parsed["clock"] = {"mode": "system"}
	parsed["home_id"] = "nha_em"
	parsed["farm"] = {"tiles": []}


# v3 (Outer World): the streamed world's per-cell deltas. A v2 save has none;
# its position (always inside the old 390 m radius) stays valid as is.
static func _migrate_v2(parsed: Dictionary) -> void:
	parsed["v"] = 3
	if not (parsed.get("world_state", null) is Dictionary):
		parsed["world_state"] = {}


# v4 (gameplay backbone): the core state (game/core/CoreState.gd). Older saves
# get the default one; its seed is filled in when the save is applied.
static func _migrate_v3(parsed: Dictionary) -> void:
	parsed["v"] = 4
	if not (parsed.get("core", null) is Dictionary):
		parsed["core"] = preload("res://game/core/CoreState.gd").default_data()


# v5 (album + diary, W1.15): nothing to move — the three paths live in the
# core block and every reader treats a missing key as empty. The bump is the
# gate: a v4 save keeps every xu, level, item, quest and story (AC-09.1).
static func _migrate_v4(parsed: Dictionary) -> void:
	parsed["v"] = 5


# v6 (the base camp + the workshop, R2-G6): the bump itself is the gate, and
# the two AR1 keys are ensured to exist afterwards — the one thing this
# migration changes about the data (AC-16.2).
static func _migrate_v5(parsed: Dictionary) -> void:
	parsed["v"] = 6
	_migrate_v6(parsed)


# The v6 shape itself (PRD-R2 §6, ADR-05 rule 3): a missing or wrongly-typed
# profile/base / profile/crafts is filled with its default, nothing else is
# touched. Also run on saves that already say v6 (M5: a hand-edited or
# half-written file can lack the keys), which keeps it idempotent — healing
# twice changes nothing. Pure dict work (ADR-05 rule 1); one log line, so a
# damaged save is never silently papered over.
static func _migrate_v6(parsed: Dictionary) -> void:
	var core = parsed.get("core")
	if not (core is Dictionary):
		return # a coreless save is healed by _apply_core's own defaults
	var profile = core.get("profile")
	if not (profile is Dictionary):
		return # ditto: apply heals a junk profile; the fill needs a real one
	var filled: Array[String] = []
	if not (profile.get("base") is Dictionary):
		profile["base"] = {"level": 0, "built_day": 0}
		filled.append("profile/base")
	if not (profile.get("crafts") is Dictionary):
		profile["crafts"] = {"made": {}}
		filled.append("profile/crafts")
	elif not ((profile.crafts as Dictionary).get("made") is Dictionary):
		profile.crafts["made"] = {}
		filled.append("profile/crafts.made")
	if not filled.is_empty():
		print("save v6: bù mặc định %s" % ", ".join(filled))


# The player's body: "girl" only when the profile says so; old saves (no gender)
# and anything unknown stay a boy.
static func gender_of(core) -> String:
	if core == null:
		return "boy"
	return "girl" if str(core.get_at("profile/gender", "")) == "girl" else "boy"


static func _apply_core(game, d: Dictionary) -> void:
	var core = game.get("core")
	if core == null:
		return
	var c = d.get("core", {})
	core.from_dict(c if c is Dictionary else {})
	core.ensure_seed()
	# Load-time migration (allowed outside the service): before the chest state
	# lived in core, the opened chests were only in the "treasure" block. Copy
	# them once so the handler, which reads core, agrees with the old save.
	var old = d.get("treasure", {})
	if old is Dictionary and old.get("opened", null) is Array and core.get_at("profile/flags/treasure_opened", null) == null:
		var opened: Array = []
		for k in 3:
			opened.append(bool(old.opened[k]) if k < old.opened.size() else false)
		core.set_at("profile/flags/treasure_opened", opened)


# A save that exists but cannot be used is kept as <path>.bak before read()
# gives up on it, so a bug or a newer game version cannot destroy progress.
static func _keep_unreadable(path: String) -> void:
	DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".bak"))


static func read(path: String = PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		_keep_unreadable(path)
		return {}
	var parsed = json.data
	if not (parsed is Dictionary):
		_keep_unreadable(path)
		return {}
	var v: int = int(parsed.get("v", -1))
	if v < 1 or v > VERSION:
		_keep_unreadable(path)
		return {}
	if v <= 1:
		_migrate_v1(parsed)
	if v <= 2:
		_migrate_v2(parsed)
	if v <= 3:
		_migrate_v3(parsed)
	if v <= 4:
		_migrate_v4(parsed)
	if v <= 5:
		_migrate_v5(parsed)
	elif v == 6:
		_migrate_v6(parsed)
	return parsed


static func collect(game) -> Dictionary:
	var p: Vector3 = game.last_safe_pos
	var result := {
		"v": VERSION,
		"stats": game.stats.to_dict(),
		"skills": game.skills.to_dict(),
		"boss_defeated": game.enemies.boss_defeated if game.enemies != null else false,
		"counters": {"books": game.books_taken, "fruit": game.fruit_taken, "talk": game.talk_count, "school": game.school_done, "climb": game.climb_done},
		"pos": [p.x, p.y, p.z],
		"minute": game.minute,
		"night": game.night,
	}
	# Tree fruit picked today (FI3): the day and which fruit; a later day
	# loads with every tree full again.
	if game.has_method("fruit_picked_indices"):
		result["fruit_day"] = int(game.fruit_day)
		result["fruit_picked"] = game.fruit_picked_indices()
	var inv = game.get("inventory")
	if inv != null:
		result["inventory"] = inv.to_dict()
	var chest = game.get("chest")
	if chest != null:
		result["chest"] = chest.to_dict()
	var clock = game.get("clock")
	if clock != null:
		result["clock"] = clock.to_dict()
	var home_id = game.get("home_id")
	if home_id != null:
		result["home_id"] = home_id
	else:
		result["home_id"] = "nha_em"
	var home = game.get("home")
	if home != null:
		result["home"] = home.to_dict()
	# The home garden (3c Task 2): every bed/paddy tile; an empty tile list
	# (no Farming node) loads as the default all-wild garden.
	var farming = game.get("farming")
	result["farm"] = farming.to_dict() if farming != null else {"tiles": []}
	var equipped = game.get("equipped")
	result["equipped"] = str(equipped) if equipped != null else "tay_khong"
	# School lessons (3c Task 3): when the last lesson ended (unix), for the
	# 30-minute cooldown and the daily "Học một tiết" quest.
	var school = game.get("school")
	result["lesson_last_unix"] = float(school.lesson_last_unix) if school != null else -1.0
	# Villager affinity (3c Task 4): points, last greet/gift day, thank-yous.
	var affinity = game.get("affinity")
	result["affinity"] = affinity.to_dict() if affinity != null else {}
	# Villager jobs (3c Task 5): the day's deal and each job's state.
	var village_jobs = game.get("village_jobs")
	if village_jobs != null:
		result["jobs"] = village_jobs.to_dict()
	# Summit flags (wave 4 Task 3): which of the 5 summits were reached, and
	# whether the "Nhà leo núi nhí" title was already given.
	var summits = game.get("summits")
	result["summits"] = summits.to_dict() if summits != null else {}
	# Rare herbs on cliff ledges (wave 4 Task 6): today's real_day_index and
	# which linh chi / lan rừng spots are already picked (regrows next day).
	var herbs = game.get("herbs")
	result["herbs"] = herbs.to_dict() if herbs != null else {}
	# The treasure chain (wave 4 Task 4): which chests are open, whether the
	# first map fragment was taken from the cave sign, the mũ cối worn.
	var treasure = game.get("treasure")
	result["treasure"] = treasure.to_dict() if treasure != null else {}
	# The wolves (wave 4 Task 5): when Sói đầu đàn was last beaten (unix
	# seconds, -1 = never), for its 3-real-day return.
	var wolf_pack = game.get("wolf_pack")
	result["wolves"] = wolf_pack.to_dict() if wolf_pack != null else {}
	# The player's bicycle (wave 4 Task 1): where it was left, and its yaw.
	var bike = game.get("bike")
	if bike != null:
		var bp: Vector3 = bike.global_position if bike.is_inside_tree() else bike.position
		result["bike"] = {"pos": [bp.x, bp.y, bp.z], "yaw": float(bike.heading)}
		if bike.has_method("riding_or_mounting") and bike.riding_or_mounting():
			result["bike"]["riding"] = true # loads parked there, the player stepped off beside it
	# Race records (wave 4 Task 2): {course: {best, runs, medal}} per course.
	var races = game.get("races")
	result["race_records"] = races.to_dict() if races != null else {}
	# The streamed outer world (v3): every cell's removed / changed / spawned
	# delta. Live cells write theirs first, so a save mid-stream has the latest.
	var world_state = game.get("world_state")
	if world_state != null:
		var streamer = game.get("world_streamer")
		if streamer != null and streamer.has_method("flush_state"):
			streamer.flush_state()
		result["world_state"] = world_state.to_dict()
	var core = game.get("core")
	if core != null:
		result["core"] = core.to_dict()
	return result


static func apply(game, d: Dictionary) -> void:
	if d.is_empty():
		return
	game.stats.from_dict(d.get("stats", {}))
	game.skills.from_dict(d.get("skills", {}))
	_apply_core(game, d)
	if game.enemies != null:
		game.enemies.boss_defeated = bool(d.get("boss_defeated", false))
	# an older save's "quests" (the daily objectives list) is ignored: quest state is core.quests now
	var c: Dictionary = d.get("counters", {})
	game.books_taken = int(c.get("books", 0))
	game.fruit_taken = int(c.get("fruit", 0))
	game.talk_count = int(c.get("talk", 0))
	game.school_done = bool(c.get("school", false))
	game.climb_done = bool(c.get("climb", false))
	for i in mini(game.books_taken, game.books.size()):
		if is_instance_valid(game.books[i]):
			game.books[i].visible = false
	# Picked tree fruit: only today's picks stay picked (FI3). Older saves
	# have no fruit_day, so their fruit has grown back too.
	var picked: Array = d.get("fruit_picked", []) if typeof(d.get("fruit_picked", [])) == TYPE_ARRAY else []
	var today := -1
	if game.has_method("_aff_day"):
		today = int(game._aff_day())
	if game.get("fruit_day") != null:
		game.fruit_day = today
	var keep := {}
	if int(d.get("fruit_day", -2)) == today:
		for v in picked:
			keep[int(v)] = true
	for i in game.pick_fruits.size():
		var f: Dictionary = game.pick_fruits[i]
		f.taken = keep.has(i)
		f.node.visible = not f.taken
		if not f.taken and f.has("home"):
			f.node.position = f.home # a shaken-down fruit is back in its crown
			f.baseY = f.home.y
	# The outer world's deltas (v3) before the position: cells that stream in
	# around a restored position (possibly outside the core) apply them.
	var world_state = game.get("world_state")
	if world_state != null:
		var ws = d.get("world_state", {})
		world_state.from_dict(ws if ws is Dictionary else {})
	var pos: Array = d.get("pos", [])
	if pos.size() == 3:
		game.player.position = Vector3(float(pos[0]), float(pos[1]) + 0.3, float(pos[2]))
		game.last_safe_pos = game.player.position
		if game.has_method("notify_teleport"):
			game.notify_teleport()
	game.minute = float(d.get("minute", game.minute))
	# Same effect as game._set_time(night) (sets night + the time-of-day) but
	# without the toast, and without clobbering the precise saved minute.
	game.night = bool(d.get("night", game.night))
	var inv = game.get("inventory")
	if inv != null:
		inv.from_dict(d.get("inventory", {}))
	var chest = game.get("chest")
	if chest != null:
		chest.from_dict(d.get("chest", {}))
	var clock = game.get("clock")
	if clock != null:
		# settings.cfg is the source of truth for clock mode (Task 2): restore
		# free_minute/free_day from the save but keep whatever mode the clock
		# already has (SceneRebuilder re-applies settings.cfg's mode right
		# after this anyway, but don't rely on caller ordering here either).
		var kept_mode: String = str(clock.mode)
		clock.from_dict(d.get("clock", {}))
		clock.set_mode(kept_mode)
	if d.has("home_id"):
		game.home_id = d.get("home_id")
	var home = game.get("home")
	if home != null:
		home.from_dict(d.get("home", {}))
	var farming = game.get("farming")
	if farming != null:
		farming.from_dict(d.get("farm", {"tiles": []}))
	# Default "tay_khong" when missing (old saves), silently — the held-tool
	# mesh is picked up once the player rig's hand exists (Task 1).
	if game.has_method("equip"):
		game.equip(str(d.get("equipped", "tay_khong")), false)
	var school = game.get("school")
	if school != null:
		# default -1: no lesson yet (older saves); the lesson's "done today"
		# comes from lesson_last_unix
		school.from_dict({"lesson_last_unix": float(d.get("lesson_last_unix", -1.0))})
	var affinity = game.get("affinity")
	if affinity != null:
		# default {}: everyone back at the starting 20 (older saves)
		affinity.from_dict(d.get("affinity", {}))
	var village_jobs = game.get("village_jobs")
	if village_jobs != null:
		# default {}: today's fresh deal; a save from another day deals anew
		village_jobs.from_dict(d.get("jobs", {}))
	var summits = game.get("summits")
	if summits != null:
		# default {}: no summits reached yet (also covers older saves)
		summits.from_dict(d.get("summits", {}))
	var herbs = game.get("herbs")
	if herbs != null:
		# default {}: older saves have no "herbs" key, so from_dict's own
		# same_day check (today vs -2) is always false and every spot loads full
		herbs.from_dict(d.get("herbs", {}))
	var treasure = game.get("treasure")
	if treasure != null:
		# default {}: older saves have no "treasure": no chest open, the
		# fragment still tied to the cave sign
		treasure.from_dict(d.get("treasure", {}))
	var wolf_pack = game.get("wolf_pack")
	if wolf_pack != null:
		# default {}: older saves have no "wolves": the alpha was never beaten
		var wd = d.get("wolves", {})
		wolf_pack.from_dict(wd if wd is Dictionary else {})
	# default: older saves have no "bike", so it stays parked in the yard
	var bike = game.get("bike")
	var bd = d.get("bike", {})
	if bike != null and bd is Dictionary and bd.get("pos", null) is Array and (bd.pos as Array).size() == 3:
		var bpos: Array = bd.pos
		if bike.has_method("riding_or_mounting") and bike.riding_or_mounting():
			bike.dismount(true) # loading mid-ride: off the bike before it is parked
		bike.place(Vector3(float(bpos[0]), float(bpos[1]), float(bpos[2])), float(bd.get("yaw", 0.0)))
		# saved while riding: the bike is parked where it was and the player
		# stands beside it, not inside its (now solid) box collider
		if bool(bd.get("riding", false)) and bike.has_method("beside_spot") and game.player != null:
			game.player.position = bike.beside_spot()
			game.player.velocity = Vector3.ZERO
			game.last_safe_pos = game.player.position
			if game.has_method("notify_teleport"):
				game.notify_teleport()
	# default {}: no race finished yet (also covers older saves)
	var races = game.get("races")
	if races != null:
		var rr = d.get("race_records", {})
		races.from_dict(rr if rr is Dictionary else {})
	game._refresh_quests()

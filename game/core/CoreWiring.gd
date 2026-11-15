extends Node
# W1.5 S4 (ADR-04): the core wiring moved out of SceneRebuilder.gd - the
# combat/service setup and its action registrations, the day/quest hooks
# (_core_day_check, _quests_new_day, _bike_new_day, _cave2_first_entry),
# _on_core_events and _toast. Shared state (service, core, clock, inventory,
# the toast labels, ...) stays on the game node and is reached through
# `game`; SceneRebuilder keeps same-name one-line forwarders. No
# expression was changed.

var game  # SceneRebuilder.gd

func _setup_combat() -> void:
	game.auto_quality = preload("res://game/AutoQuality.gd").new()
	game.add_child(game.auto_quality)
	game.auto_quality.setup(game) # graphics fitted to the device while playing, no menu level
	game.fx = preload("res://game/Fx.gd").new()
	game.add_child(game.fx)
	game.fx.setup(game)
	game.skill_forces = preload("res://game/world/SkillForces.gd").new()
	game.add_child(game.skill_forces)
	game.skill_forces.setup(game)
	game.stats = preload("res://game/PlayerStats.gd").new()
	game.skills = preload("res://game/Skills.gd").new()
	game.combat = preload("res://game/Combat.gd").new()
	game.combat.setup(game, game.stats, game.skills)
	game.add_child(game.combat)
	game.enemies = preload("res://game/Enemies.gd").new()
	game.enemies.setup(game, game.combat)
	game.add_child(game.enemies)
	game.player_skills = preload("res://game/PlayerSkills.gd").new()
	game.player_skills.setup(game, game.stats, game.skills, game.combat)
	game.add_child(game.player_skills)
	game.clock = preload("res://game/life/GameClock.gd").new()
	game.clock.set_mode(game._load_clock_mode())
	game.inventory = preload("res://game/life/shops/Inventory.gd").new()
	game.core = preload("res://game/core/CoreState.gd").new()
	game.core.ensure_seed()
	game.service = preload("res://game/core/LocalService.gd").new().setup(game.core, game.inventory)
	game.service.on_xp = func(n: int, reason: String) -> void: game.award_xp(n, reason)
	game.service.today = func() -> int: return game.clock.core_day_index()
	game.service.level = func() -> int: return game.stats.level
	game.service.events_emitted.connect(_on_core_events)
	preload("res://game/core/actions/ShopActions.gd").register(game.service)
	preload("res://game/core/actions/HomeActions.gd").register(game.service)
	preload("res://game/core/actions/TreasureActions.gd").register(game.service)
	preload("res://game/core/actions/CombatActions.gd").register(game.service) # arrest_reward, faint_drop, pouch_pickup
	preload("res://game/core/actions/QuestActions.gd").register(game.service) # quest_accept, quest_event, quest_abandon
	preload("res://game/core/actions/ChestActions.gd").register(game.service) # chest_puzzle, chest_try, chest_key
	preload("res://game/core/actions/ArcheryActions.gd").register(game.service) # archery_result
	preload("res://game/core/actions/PaintballActions.gd").register(game.service) # paintball_result
	preload("res://game/core/actions/StoryActions.gd").register(game.service) # story_start, story_step
	preload("res://game/core/actions/ProfileActions.gd").register(game.service) # profile_set (character creation)
	preload("res://game/core/actions/WorldActions.gd").register(game.service) # world_subdue, world_new_day, witness
	preload("res://game/core/actions/AlbumActions.gd").register(game.service) # the album's one door (W1.11)
	preload("res://game/core/actions/DiaryActions.gd").register(game.service) # diary_note, diary_write (W1.14)
	game.police = preload("res://game/life/village/Police.gd").new().setup(game)
	game.camera_crew = preload("res://game/meme/CameraCrew.gd").new().setup(game) # Chú Camera, the ally against Bồn cầu nhảy
	game.add_child(game.police)
	game.register_interactable(game.police)
	game.quest_tracker = preload("res://game/quest/QuestTracker.gd").new().setup(game)
	game.add_child(game.quest_tracker)
	game.world_pulse = preload("res://game/world/WorldPulse.gd").new().setup(game)
	game.add_child(game.world_pulse) # game.stimuli, the witnesses, world_subdue / world_new_day / quest_repair
	game.story_runner = preload("res://game/story/StoryRunner.gd").new().setup(game)
	game.add_child(game.story_runner) # the first available legend starts itself; bedtime waits for Home.slept
	game.givers = preload("res://game/quest/Givers.gd").new().setup(game)
	game.add_child(game.givers)
	game.register_interactable(game.givers) # E at the board / a station: what they offer
	game.elder = preload("res://game/quest/Elder.gd").new().setup(game)
	game.add_child(game.elder)
	game.register_interactable(game.elder) # E at ông trưởng thôn: ask for a hint / his quests
	game.friends = preload("res://game/story/Friends.gd").new().setup(game)
	game.add_child(game.friends)
	game.register_interactable(game.friends) # E on a friend: the story step's hint or a line of his own
	game.cay_gao = preload("res://game/story/props/CayGao.gd").new().setup(game)
	game.add_child(game.cay_gao) # builds itself once the village exists (and moves under scene_root)
	game.nha_bia = preload("res://game/story/props/NhaBia.gd").new().setup(game)
	game.add_child(game.nha_bia)
	game.story_folk = preload("res://game/story/props/WhiteLady.gd").new().setup(game)
	game.add_child(game.story_folk)
	game.lam_tac = preload("res://game/story/props/LamTac.gd").new().setup(game)
	game.add_child(game.lam_tac) # builds itself once the village exists (and moves under scene_root)
	game.cay_con = preload("res://game/story/props/CayCon.gd").new().setup(game)
	game.add_child(game.cay_con)
	game.bike_recall = preload("res://game/quest/BikeRecall.gd").new().setup(game)
	game.add_child(game.bike_recall)
	game.register_interactable(game.bike_recall) # E at the board by the bus stop: pay 10 xu, the game.bike comes home (priority() puts it before Transit's sign)
	game.new_day.connect(_quests_new_day) # the intro begins at the first start (quest_auto)
	game.litter = preload("res://game/quest/Litter.gd").new().setup(game)
	game.add_child(game.litter)
	# A sale/drop/game.chest-move/consumed use all go through Inventory.add/remove,
	# which emit this — revalidate the equipped tool whenever they do (Task 1
	# fix round 1).
	game.inventory.changed.connect(game._validate_equipped)
	game.inventory.coins_gained.connect(func(_n): if game.audio != null: game.audio.play_sfx("coin"))
	game.chest = preload("res://game/life/shops/Inventory.gd").new()
	game.chest.max_slots = 40
	game.chest.coins = 0
	game.stats.leveled_up.connect(func(l: int):
		if game.audio != null:
			game.audio.play_sfx("level_up")
		_toast("Lên cấp %d! Có điểm kỹ năng mới (Tạm dừng → Kỹ năng)." % l, true)
		game.save_now())
	game.combat.player_hurt.connect(func(_a):
		game.player_skills.hurt_anim()
		if game.audio != null:
			game.audio.play_sfx("player_hurt", game.player))
	var hud: Node = game.get_node_or_null("HUD")
	if hud != null and hud.has_method("attach_combat"):
		hud.attach_combat(game)


# The old daily objectives list is gone (plan 3, Q4): the Sổ tay and the pinned
# quest line (GameHUD.quest_hud) show the quest book. This shim stays for callers
# that were not touched: _refresh_quests() (VillageJobs, Summits, SaveGame) re-reads
# the HUD line, quietly while it is still settling (a load is not news).
func _refresh_quests() -> void:
	var hud: Node = game.get_node_or_null("HUD")
	if hud != null and hud.get("quest_hud") != null:
		hud.quest_hud.refresh(float(hud.quest_hud.settle) > 0.0)


# game.new_day (game start and each 6:00): the intro chain begins if it has not (the
# board's postings are VillageJobs' business). Fire and forget: the game.service answers at once.
func _quests_new_day(_season := {}) -> void:
	if game.service != null:
		await game.service.request("quest_auto")
		await game.service.request("technique_items") # the Quạt Ba Tiêu, if it was lost (plan 4b I3)
	_bike_new_day()


# game.new_day: a lost game.bike (400 m from home, or in water) that nobody rides is brought home;
# Mẹ says the game.police did it (Bicycle.on_new_day, plan 3 Q7).
func _bike_new_day() -> void:
	if game.bike != null and game.bike.has_method("on_new_day"):
		game.bike.on_new_day()


var _cave2_entry_sent := false


# The game.player stands inside the secret cave: profile/flags/cave2_entered (once).
func _cave2_first_entry() -> void:
	if _cave2_entry_sent or game.service == null:
		return
	_cave2_entry_sent = true
	await game.service.request("cave2_enter")



func _build_hud() -> void:
	var hud := preload("res://GameHUD.gd").new()
	hud.name = "HUD"
	hud.game = game
	game.add_child(hud)
	game.toast_label = hud.toast_label
	game.prompt_label = hud.prompt_label
	game.clock_label = hud.clock_label


# Once per gameplay day (6:00 local, and at start): roll the daily counters and tell every
# system that listens that today's board, pocket money, chests ... reset.
func _core_day_check() -> void:
	if game.clock == null or game.core == null:
		return
	var today: int = game.clock.core_day_index()
	if today == game._core_day:
		return
	var first: bool = game._core_day == -2
	game._core_day = today
	game.season = game.clock.season_info()
	preload("res://game/core/DailyRules.gd").roll(game.core.data["daily"], today)
	if first:
		for p in preload("res://game/core/DataStore.gd").problems():
			push_warning("DATA: " + p)
	game.new_day.emit(game.season)
	if not first:
		_toast("Ngày mới · %s, ngày %d" % [game.season.get("name", ""), int(game.season.get("day", 1))], true)


# What the GameService did, told to the game.player: toasts as they are, and the
# new kinds of reward the old HUD does not show (coins and items already
# make their own sound and bag update).
func _on_core_events(events: Array) -> void:
	# A cave game.chest (ChestActions) words every grant and unlock in its own toasts,
	# with the page count: the generic ones below would say it a second time.
	var own_toasts := false
	for e in events:
		if str(e.get("type", "")) == "set" and str(e.get("path", "")).begins_with("profile/flags/chests/"):
			own_toasts = true
	for e in events:
		match str(e.get("type", "")):
			"set":
				if str(e.get("path", "")) == "profile/flags/pouch":
					game._pouch_sync()
			"toast":
				_toast(str(e.text), bool(e.get("big", false))) # a "big" toast (a technique learnt) is not replaced by the next
			"grant":
				if own_toasts:
					continue
				match str(e.kind):
					"material":
						_toast("+%d %s" % [int(e.n), preload("res://game/core/DataStore.gd").material_name(str(e.id))])
					"page":
						_toast("+%d %s" % [int(e.n), str(e.id)])
					"stamp":
						_toast("+%d tem mùa" % int(e.n))
			"unlock":
				if not own_toasts:
					_toast("Mở khóa: %s" % str(e.id), true)


# Priority toasts (level up, faint, boss) stay up for their full time;
# ordinary toasts raised meanwhile wait in a short queue instead of
# replacing them.
func _toast(message: String, priority := false) -> void:
	if game.toast_label == null:
		return
	if game.toast_priority and game.toast_time > 0.0 and not priority:
		if game.toast_queue.size() < 3 and not message in game.toast_queue:
			game.toast_queue.append(message)
		return
	if priority and game.toast_time > 0.0 and not game.toast_priority and game.toast_label.text != "":
		game.toast_queue.push_front(game.toast_label.text)
	game.toast_label.text = message
	game.toast_label.modulate.a = 1.0
	game.toast_time = 2.6
	game.toast_priority = priority

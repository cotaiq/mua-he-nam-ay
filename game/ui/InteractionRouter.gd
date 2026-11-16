extends Node
# W1.5 S3 (ADR-04): the interaction router moved out of SceneRebuilder.gd -
# interactable registration (priority order), the E key's dispatch, the F
# key's pickup, the HUD prompt and the menu-open check. Shared state
# (interactables, activity, climbing, books, ...) stays on the game node and
# is reached through `game`; SceneRebuilder keeps same-name one-line
# forwarders that create this node on demand (tests drive subclasses whose
# _ready skips the world build). No expression was changed.

var game  # SceneRebuilder.gd

# E: drop from tree, end/start an game.activity, pick up a branch, climb, or greet.
# An interactable may declare `priority() -> int` (default 0): a higher one is asked
# first by E and the prompt, whatever the order of registration (plan 3 final
# fix I3: the quest givers beat the city vendors standing at the same spot; the
# recall board beats the bus ticket sign). Equal priorities keep registration order.
func register_interactable(o) -> void:
	if o == null or (o in game.interactables):
		return
	var pr := _interactable_priority(o)
	var at: int = game.interactables.size()
	for i in game.interactables.size():
		if _interactable_priority(game.interactables[i]) < pr:
			at = i
			break
	game.interactables.insert(at, o)


func _interactable_priority(o) -> int:
	if o != null and is_instance_valid(o) and o.has_method("priority"):
		return int(o.priority())
	return 0


var _interact_busy := false


# E. A coroutine inside (Mẹ's chat and the chests ask the service), but the
# per-frame callers do not wait for it: a second E press while one is pending
# is ignored.
func _interact() -> void:
	if _interact_busy:
		return
	_interact_busy = true
	await _interact_run()
	_interact_busy = false


func _interact_run() -> void:
	# the race start and the bike come first: the village bus station
	# stands right on the road where the bike is ridden and parked
	if game._race_interact():
		return
	if game._bike_interact():
		return
	for o in game.interactables:
		if is_instance_valid(o) and o.interact():
			return
	if game.fishing != null and game.fishing.active():
		game.fishing.cancel("Thôi câu.")
		return
	if not game.climbing.is_empty():
		game._drop_from_tree()
		return
	if not game.activity.is_empty():
		if game.activity.id == "bees":
			var p: Vector3 = game.player.position
			var tree: Dictionary = game._nearest_tree(2.1)
			if (not tree.is_empty() and (tree.get("kind") == "bamboo" or tree.get("hide", false))) or Vector2(p.x + 2.6, p.z + 24.0).length() < 2.1 or Vector2(p.x - 3.5, p.z + 23.0).length() < 2.1:
				game._end_activity(true)
				return
		game._end_activity(game.activity.get("id") == "bees" and game.activity.get("elapsed", 0.0) > 4.0)
		return
	if game.home != null and await game.home.interact(game.player.position):
		return
	if game._manor_interact(): # a door of Dinh thự hoang (same place in _prompt())
		return
	if game._farm_interact():
		return
	if game._school_interact():
		return
	if await game._treasure_interact():
		return
	# A villager with a job E action beats the places around them (final
	# fix M-prompt); _prompt() asks the same question at the same point.
	var giver: Node3D = game._job_giver_first()
	if giver != null and game._jobs_interact(str(giver.name)):
		return
	var station: Dictionary = game._nearest_station()
	if not station.is_empty():
		game._begin_activity(station)
		return
	var stick: Node3D = game._nearest_loose_stick()
	if stick != null:
		game._pick_up_stick(stick)
		return
	# A clerk in range beats the tree by the counter (3b Task 0): standing
	# at the shop, E trades rather than game.climbing the shade tree beside it.
	var shop_i: int = game._nearest_shop_index()
	if shop_i != -1:
		if not game._shop_is_open(shop_i):
			game._toast(game._shop_closed_text())
			return
		game.shops_open(shop_i)
		return
	var tree: Dictionary = game._nearest_tree(1.55)
	if not tree.is_empty() and tree.get("climbable", false):
		game._start_climb(tree)
		return
	if game._jobs_interact_nearest():
		return
	game._greet_nearest()


# F: act inside an game.activity, otherwise pick a fruit or a floating book.
func _pickup() -> void:
	if not game.activity.is_empty():
		if game.activity.id == "kite":
			game.activity.height = minf(22.0, game.activity.height + 1.2)
		else:
			game._act_in_activity()
		return
	# A bag of rubbish on the stream bank (the ranger's quest, plan 3 Q6) beats casting
	# from the same bank, unless a line is already out.
	if game.litter != null and (game.fishing == null or not game.fishing.active()) and game.litter.pickup(game.player.position):
		return
	# Rod in hand (3b Task 3): F casts near water, hooks, reels.
	if game.equipped == "can_cau" and game.fishing != null and game.fishing.press():
		return
	# Stuck arrows and shot birds (3b Task 5), whatever is in hand.
	if game.archery != null and game.archery.try_pickup():
		return
	# The pouch left where the game.player fainted.
	if game._pouch_near(game.POUCH_REACH):
		game._pouch_collect()
		return
	var fruit: Dictionary = game._nearest_fruit(2.2)
	if not fruit.is_empty():
		game._pick_fruit(fruit)
		return
	# Rare herbs on cliff ledges (wave 4 Task 6): linh chi / lan rừng.
	if game._herb_pickup():
		return
	# The map fragment at Hang Dơi's sign-post (wave 4 Task 4).
	if game._treasure_pickup():
		return
	# A Chìa vạn năng at one of the secret cave's common / good chests (plan 4b M5).
	if game.cave_chests != null and game.cave_chests.use_key():
		return
	# A bag of rubbish on the stream bank (the ranger's quest, plan 3 Q6).
	if game.litter != null and game.litter.pickup(game.player.position):
		return
	var p: Vector3 = game.player.position
	for book in game.books:
		if not is_instance_valid(book) or not book.visible:
			continue
		var d := Vector2(p.x - book.position.x, p.z - book.position.z).length()
		if d < 2.4:
			book.visible = false
			game.books_taken += 1
			# Flavor toast first so "+N KN" wins last.
			game._toast("Đủ sách rồi. Đến trường thôi!" if game.books_taken >= game.books.size() else "Đã nhặt một quyển sách.")
			game.award_xp(15, "Nhặt sách")
			return
	# Nothing to pick up: F switches the flashlight in hand (wave 4 Task 4).
	game._cave_flashlight_toggle()




func _prompt() -> String:
	var race_prompt: String = game._race_prompt()
	if race_prompt != "":
		return race_prompt
	var bike_prompt: String = game._bike_prompt()
	if bike_prompt != "":
		return bike_prompt
	if game._bike_riding():
		return "" # no bus tickets from the saddle
	for o in game.interactables:
		if is_instance_valid(o):
			var reg_prompt: String = o.prompt()
			if reg_prompt != "":
				return reg_prompt
	if not game.climbing.is_empty():
		return "Leo cây · Space lên · C xuống · E nhảy xuống"
	if not game.activity.is_empty():
		var extra := " · %d/120 m" % int(game.activity.distance) if game.activity.id == "dog" else (" · " + str(game.activity.hint) if str(game.activity.get("hint", "")) != "" else "")
		return str(game.activity.name) + extra + " · E để dừng"
	if game.home != null:
		var home_prompt: String = game.home.prompt(game.player.position)
		if home_prompt != "":
			return home_prompt
	var manor_prompt: String = game._manor_prompt()
	if manor_prompt != "":
		return manor_prompt
	var farm_prompt: String = game._farm_prompt()
	if farm_prompt != "":
		return farm_prompt
	var school_prompt: String = game._school_prompt()
	if school_prompt != "":
		return school_prompt
	var treasure_prompt: String = game._treasure_prompt()
	if treasure_prompt != "":
		return treasure_prompt
	var giver: Node3D = game._job_giver_first()
	if giver != null:
		return game.aff_prompt_label(str(giver.name), game.aff_name(giver), game.village_jobs.e_action(str(giver.name)))
	# a rubbish bag in reach before the game.fishing hints (the bags lie by the water)
	if game.litter != null and game.player != null and (game.fishing == null or not game.fishing.active()):
		var bag_prompt: String = game.litter.prompt(game.player.position)
		if bag_prompt != "":
			return bag_prompt
	if game.fishing != null:
		var fishing_prompt: String = game.fishing.prompt()
		if fishing_prompt != "":
			return fishing_prompt
	if game.archery != null:
		var archery_prompt: String = game.archery.prompt()
		if archery_prompt != "":
			return archery_prompt
	var station: Dictionary = game._nearest_station()
	if not station.is_empty():
		return "E · " + str(station.name)
	if game._nearest_loose_stick() != null:
		return "E · Nhặt cành cây"
	# Same order as _interact(): a clerk in range beats the tree beside the
	# counter (3b Task 0).
	var shop_i: int = game._nearest_shop_index()
	if shop_i != -1:
		if not game._shop_is_open(shop_i):
			return str(game.Shops.DEFS[shop_i].name) + " · " + game._shop_closed_text()
		return "E · Mua bán — " + str(game.Shops.DEFS[shop_i].name)
	if game._pouch_near(game.POUCH_REACH):
		return "F · Nhặt túi xu"
	if not game._nearest_fruit(2.2).is_empty():
		return "F · Hái quả"
	var herb_prompt: String = game._herb_prompt()
	if herb_prompt != "":
		return herb_prompt
	var fragment_prompt: String = game._treasure_pickup_prompt()
	if fragment_prompt != "":
		return fragment_prompt
	if game.litter != null and game.player != null:
		var litter_prompt: String = game.litter.prompt(game.player.position)
		if litter_prompt != "":
			return litter_prompt
	var tree: Dictionary = game._nearest_tree(1.55)
	if not tree.is_empty():
		if tree.get("climbable", false):
			return "E · Leo cây"
		if tree.get("kind") == "bamboo":
			return "E · Nấp vào tre"
	var p: Vector3 = game.player.position
	for book in game.books:
		if is_instance_valid(book) and book.visible and Vector2(p.x - book.position.x, p.z - book.position.z).length() < 2.4:
			return "F · Nhặt sách"
	var jobs_prompt: String = game._jobs_prompt()
	if jobs_prompt != "":
		return jobs_prompt
	var aff_prompt: String = game._aff_prompt()
	if aff_prompt != "":
		return aff_prompt
	if game.held_stick != null and game.equipped == "gay":
		return "Q · Vung gậy / rung cây"
	var torch_prompt: String = game._cave_flashlight_prompt()
	if torch_prompt != "":
		return torch_prompt
	if game.equipped != "tay_khong":
		return "X · Cất đồ"
	return ""




func _ui_menu_active() -> bool:
	if game.movement_locked:
		return true
	if game.shop_panel != null and is_instance_valid(game.shop_panel):
		return true
	var hud = game.get_node_or_null("HUD")
	if hud != null:
		if hud.get("overlay") != null and hud.overlay.visible:
			return true
		if hud.has_method("journal_open") and hud.journal_open():
			return true
		if hud.has_method("album_open") and hud.album_open():
			return true
		if hud.has_method("_shop_open") and hud._shop_open():
			return true
		if hud.has_method("_puzzle_open") and hud._puzzle_open():
			return true
		if hud.has_method("map_open") and hud.map_open():
			return true
		if hud.has_method("base_open") and hud.base_open():
			return true # the Sổ căn cứ (R2-G3) is a UI menu too
	return false

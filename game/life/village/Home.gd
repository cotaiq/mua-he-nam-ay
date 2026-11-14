extends Node3D
# game/life/Home.gd — the player's home (spec A4 + 3b amendment): "Nhà em", a
# procedural nhà ngói ba gian built by HouseBuilder on its own lot, with the
# bed (phản gỗ, left bay) and chest (rương, right bay) interactions inside and
# the mother NPC (Mẹ) standing in the brick yard by the door. `setup(game)`
# builds everything; `interact()`/`prompt()` are polled from
# SceneRebuilder._interact()/_prompt() ahead of every other interaction.

const Items = preload("res://game/life/shops/Items.gd")
const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")
const PriceRules = preload("res://game/core/PriceRules.gd")
const INTERACT_RANGE := 2.2

signal slept # the child slept and woke up (StoryRunner tells the bedtime story now)
const MOTHER_LINES := [
	"Ăn sáng chưa con? Nhớ ăn no rồi hẵng đi chơi.",
	"Nhớ tưới rau giúp mẹ nhé, trời hôm nay nắng đấy.",
	"Con chơi vừa thôi, kẻo mệt lại ốm ra đấy.",
	"Học hành chăm chỉ vào, mẹ tin con làm được.",
	"Đi đâu thì đi, nhớ về nhà trước khi trời tối nghe con.",
]

var game: Node = null
var house = null # HouseBuilder
var mother: Node3D = null
var grandma: Node3D = null # game/story/Grandma.gd: Bà nội (plan 6)
var chest_panel: Node = null

var _door := Vector3.ZERO
var _bed := Vector3.ZERO
var _chest := Vector3.ZERO
var _mother_info: Dictionary = {}
var _mother_last_day := -1


func setup(g: Node) -> void:
	game = g
	house = HouseBuilder.new()
	house.build(game)
	_door = HouseBuilder.to_world(HouseBuilder.GATE)
	_bed = HouseBuilder.to_world(HouseBuilder.BED)
	_chest = HouseBuilder.to_world(HouseBuilder.CHEST)
	if "home_floor" in game:
		game.home_floor = HouseBuilder.plinth_rect()
		game.home_floor_y = HouseBuilder.FLOOR_Y
	_clear_lot()
	_build_mother()
	_build_grandma()
	if game.has_method("_make_world_label"):
		game._make_world_label("NHÀ EM", HouseBuilder.to_world(HouseBuilder.LABEL), Color("#e8b23d"), 30.0)


# Keeps the lot clear of the village's own life: the grass stops at the
# floors/yard/plot, and any villager whose stand or walk loop falls on the lot
# (Person_041 wanders at x ~ -31) is shifted just east of the fence.
func _clear_lot() -> void:
	var rl = game.realism if "realism" in game else null
	if rl != null and rl.grass != null and "exclusions" in rl.grass:
		rl.grass.exclusions.append_array(HouseBuilder.grass_free_rects())
	var lot := HouseBuilder.lot_rect().grow(1.0)
	var east := lot.end.x + 0.2
	if not ("people" in game) or not ("npc_states" in game):
		return
	for person in game.people:
		if lot.has_point(Vector2(person.position.x, person.position.z)):
			person.position.x = east
		var state: Dictionary = game.npc_states.get(person, {})
		for pt in state.get("points", []):
			var pz: float = pt[2] if pt.size() > 2 else pt[1]
			if lot.has_point(Vector2(float(pt[0]), pz)):
				pt[0] = east


# Third-person camera inside the house: keep it under the ceiling and inside
# the walls (there's no camera collision), and never straight above the
# player. Returns `desired` unchanged when the player isn't indoors.
func camera_clamp(target: Vector3, desired: Vector3) -> Vector3:
	var room := HouseBuilder.interior_rect()
	var level := HouseBuilder.indoor_level(target)
	if level.is_empty():
		return desired
	var inner := room.grow(-0.25)
	var p := Vector2(clampf(desired.x, inner.position.x, inner.end.x), clampf(desired.z, inner.position.y, inner.end.y))
	var t := Vector2(target.x, target.z)
	if p.distance_to(t) < 1.3:
		var away := inner.get_center() - t
		if away.length() < 0.1:
			away = Vector2(1.0, 0.0)
		p = t + away.normalized() * 1.3
		p = Vector2(clampf(p.x, inner.position.x, inner.end.x), clampf(p.y, inner.position.y, inner.end.y))
	# between this floor and its ceiling (the upper slab over the ground floor)
	var y := clampf(desired.y, float(level.floor) + 0.9, float(level.ceiling) - 0.3)
	return Vector3(p.x, y, p.y)


func _process(_delta: float) -> void:
	if house == null or house.fill == null:
		return
	var nb: float = game.realism.night_blend if game != null and "realism" in game and game.realism != null else 0.0
	for f in [house.fill, house.fill_up]:
		if f == null:
			continue
		f.light_energy = lerpf(HouseBuilder.FILL_DAY, HouseBuilder.FILL_NIGHT, nb)
		f.visible = nb < 0.95 # off at night: the hanging lamps take over


func door_point() -> Vector3:
	# The gate (respawn after fainting). +0.5 lift, matching
	# SceneRebuilder.spawn_point's baked-in y so a respawn/save there never
	# leaves the player half-buried (Task 6).
	return _door + Vector3(0.0, 0.5, 0.0)


# Where the player's bicycle is parked (wave 4 Task 1): on the brick yard
# between the well and the door path, pointing along the house front.
const BIKE_SPOT := Vector3(-5.6, 0.0, 2.6) # HouseBuilder local frame


func bike_point() -> Vector3:
	var p := HouseBuilder.to_world(BIKE_SPOT)
	if game != null and game.has_method("_ground_height"):
		p.y = game._ground_height(p.x, p.z)
	return p


# Facing local +x (world +z): heading 0.
func bike_yaw() -> float:
	return 0.0


func bed_point() -> Vector3:
	return _bed


func chest_point() -> Vector3:
	return _chest


# --- Save (spec A5's "home" key: just Mẹ's once-per-day pocket money). ---

func to_dict() -> Dictionary:
	return {"mother_last_day": _mother_last_day}


func from_dict(d: Dictionary) -> void:
	_mother_last_day = int(d.get("mother_last_day", -1))


# E near a point: sleep, open the chest, or talk to Mẹ — whichever point is
# nearest the player, not a fixed priority order. Returns true if it did
# something, so SceneRebuilder._interact() can stop looking further.
func interact(player_pos: Vector3) -> bool:
	if game == null:
		return false
	match _nearest(player_pos):
		"bed":
			sleep()
			return true
		"chest":
			_open_chest()
			return true
		"grandma":
			return grandma.interact() # her words are data (cast.json); at night with a story waiting she sends the child to bed through sleep()
		"mother":
			# a villager job from Mẹ (3c Task 5) takes E before the chat
			if game.has_method("_jobs_interact") and game._jobs_interact("me"):
				return true
			await talk_mother()
			return true
	return false


func prompt(player_pos: Vector3) -> String:
	if game == null:
		return ""
	match _nearest(player_pos):
		"bed":
			return "E · Ngủ"
		"chest":
			return "E · Mở rương"
		"grandma":
			return grandma.prompt()
		"mother":
			if game.has_method("aff_prompt_label"):
				var e_action: String = game._jobs_e_action("me", "E · Nói chuyện") if game.has_method("_jobs_e_action") else "E · Nói chuyện"
				return game.aff_prompt_label("me", "Mẹ", e_action)
			return "E · Nói chuyện với Mẹ"
	return ""


# The nearest interaction point within range ("bed"/"chest"/"mother"), or ""
# if the player isn't near any of them.
func _nearest(player_pos: Vector3) -> String:
	var best := ""
	var best_d := INTERACT_RANGE
	var bed_d := _dist(player_pos, _bed)
	if bed_d <= best_d:
		best_d = bed_d
		best = "bed"
	var chest_d := _dist(player_pos, _chest)
	if chest_d <= best_d:
		best_d = chest_d
		best = "chest"
	if mother != null:
		var mother_d := _dist(player_pos, mother.position)
		if mother_d <= best_d:
			best_d = mother_d
			best = "mother"
	if grandma != null and is_instance_valid(grandma):
		var grandma_d := _dist(player_pos, grandma.position_now())
		if grandma_d <= best_d and grandma_d <= grandma.RANGE:
			best_d = grandma_d
			best = "grandma"
	return best


# Flat distance to the nearest interaction point in range, INF if none (the
# parked bike's E yields to a nearer one: SceneRebuilder._bike_mount_first).
func nearest_dist(player_pos: Vector3) -> float:
	var best := INF
	for pt in [_bed, _chest] + ([mother.position] if mother != null else []) + ([grandma.position_now()] if grandma != null and is_instance_valid(grandma) else []):
		var d := _dist(player_pos, pt)
		if d <= INTERACT_RANGE:
			best = minf(best, d)
	return best


func _dist(player_pos: Vector3, point: Vector3) -> float:
	return Vector2(player_pos.x - point.x, player_pos.z - point.z).length()


# --- Bed (Giường): spec A4 — lay down, fade to black, restore vitals and
# save while the screen is dark, then fade back. Same fade-then-mutate
# pattern as Combat's faint/respawn. When there's no fade to wait on (no
# HUD, or Home isn't in a live tree — e.g. a headless test), the mutation
# happens immediately instead, so the result doesn't depend on waiting.

func sleep() -> void:
	if game == null:
		return
	if "movement_locked" in game:
		game.movement_locked = true
	if "player_skills" in game and game.player_skills != null:
		game.player_skills.play_clip("LayToIdle", 1.2)
	var hud = game.get_node_or_null("HUD") if game.has_method("get_node_or_null") else null
	var combat_hud = hud.combat_hud if hud != null and "combat_hud" in hud else null
	if combat_hud != null and is_inside_tree():
		combat_hud._fade_target = 1.0
		get_tree().create_timer(0.9).timeout.connect(func():
			_sleep_wake(combat_hud))
	else:
		_sleep_wake(combat_hud)


func _sleep_wake(combat_hud) -> void:
	if "movement_locked" in game:
		game.movement_locked = false
	if game.has_method("notify_teleport"):
		game.notify_teleport() # the clock jumps to morning: relight from scratch
	# The player can faint mid-fade (e.g. a stray hit while the screen is
	# dark): don't restore vitals/save/toast over Combat's own faint-and-
	# respawn flow, and leave combat_hud._fade_target alone — Combat owns the
	# fade from here and lifts it after its respawn (3b Task 0).
	if "stats" in game and game.stats != null and game.stats.dead:
		return
	if "stats" in game and game.stats != null:
		game.stats.hp = game.stats.max_hp()
		game.stats.stamina = game.stats.max_stamina()
		game.stats.chi = game.stats.max_chi()
		game.stats.changed.emit()
	if "clock" in game and game.clock != null and game.clock.mode == "free":
		if game.clock.free_minute > 360.0:
			game.clock.free_day += 1
		game.clock.free_minute = 360.0
	if game.has_method("save_now"):
		game.save_now()
	if game.has_method("_toast"):
		game._toast("Ngủ một giấc ngon lành. Đã lưu.")
	if combat_hud != null and is_instance_valid(combat_hud):
		combat_hud._fade_target = 0.0
	slept.emit()


# --- Chest (Rương): a 40-slot transfer panel between bag and chest. ---

func _open_chest() -> void:
	if chest_panel != null and is_instance_valid(chest_panel):
		return
	if "player_skills" in game and game.player_skills != null:
		game.player_skills.play_clip("Chest_Open", 0.9)
	# The panel pauses the tree, which freezes the AnimationPlayer too, so
	# opening it in the same frame the clip starts would only ever show a
	# single frozen pose. Let Chest_Open actually play for a beat first
	# (Task 13), then open the panel; skip the wait when there's no live
	# tree to run a timer on (e.g. a headless unit test).
	if is_inside_tree():
		get_tree().create_timer(0.45).timeout.connect(_open_chest_panel)
	else:
		_open_chest_panel()


func _open_chest_panel() -> void:
	if game == null or (chest_panel != null and is_instance_valid(chest_panel)):
		return
	var panel := preload("res://game/life/shops/ChestPanel.gd").new()
	var hud = game.get_node_or_null("HUD") if game.has_method("get_node_or_null") else null
	if hud != null:
		hud.root.add_child(panel)
	else:
		add_child(panel)
	chest_panel = panel
	panel.closed.connect(func():
		if chest_panel == panel:
			chest_panel = null)
	panel.open(game, self)


# Moves n of id from the bag to the chest. False (nothing moved) if the bag
# doesn't hold n, or the chest can't fit all n (e.g. full/stacks capped).
func move_to_chest(id: String, n: int) -> bool:
	return _transfer(game.inventory if game != null else null, game.chest if game != null else null, id, n)


# Moves n of id from the chest to the bag; same rules as move_to_chest.
func move_to_bag(id: String, n: int) -> bool:
	return _transfer(game.chest if game != null else null, game.inventory if game != null else null, id, n)


func _transfer(src, dst, id: String, n: int) -> bool:
	if src == null or dst == null or not Items.has(id) or n <= 0:
		return false
	if src.count(id) < n:
		return false
	var added: int = dst.add(id, n)
	if added < n:
		if added > 0:
			dst.remove(id, added)
		return false
	src.remove(id, n)
	return true


# --- Mẹ: greets the player and gives 10 xu pocket money once per day. ---

func talk_mother() -> String: # a coroutine: call it with await
	# The once-per-day rule lives in the GameService "pocket_money" action (on
	# the 6:00 core day, so switching clock mode can't re-trigger it);
	# _mother_last_day is only kept so old saves still load.
	var line: String
	var paid := false
	if game != null and game.get("service") != null:
		var r: Dictionary = await game.service.request("pocket_money")
		paid = r.ok
	if paid:
		line = "Mẹ cho con %d xu mua quà sáng." % int(PriceRules.cfg().get("pocket_money", 10))
	else:
		line = MOTHER_LINES[randi() % MOTHER_LINES.size()]
	# what a full bag sent home waits with Mẹ
	if game != null and game.get("service") != null:
		var m: Dictionary = await game.service.request("mailbox_claim")
		if m.ok:
			line += "\nMẹ đưa con mấy thứ để quên ở nhà."
	# affinity (3c Task 4): +3 once a day, her story from 40, the khăn quàng at 80
	if game != null and game.has_method("aff_greet_line"):
		line = game.aff_greet_line("me", line, "Mẹ", true)
	if game != null and game.has_method("_toast"):
		game._toast(line)
		if line.find("\n") != -1 and "toast_time" in game:
			game.toast_time = maxf(float(game.toast_time), 6.0)
	if game != null and game.get("quest_tracker") != null:
		game.quest_tracker.notify({"type": "talk", "target": "me"})
	return line


# --- Bà nội (plan 6): the grandmother who keeps the village's stories. She sits at the
# tea table by day and by the bed with an oil lamp at night; game/story/Grandma.gd builds
# her and holds her words (assets/data/cast.json). Her evening invitation ends in sleep().
func _build_grandma() -> void:
	grandma = preload("res://game/story/Grandma.gd").new().setup(game, self)
	add_child(grandma)


# --- Mẹ ---

# Mẹ: an adult female body (áo bà ba), built from the same GLB the village
# uses for Person_002, standing in the yard by the door, facing the gate and
# the road (world -x).
func _build_mother() -> void:
	if game == null or not ("scene_root" in game) or game.scene_root == null:
		return
	var packed: PackedScene = load("res://assets/models/00002_Person_002.glb")
	if packed == null:
		return
	# The GLB imports with an extra "AuxScene" wrapper around the actual
	# "Person_002" node; that wrapper is what gets the world transform (same
	# as _instantiate_asset()), while characters.build() needs the inner
	# node whose direct child ends in "Leg_L" (same as retarget_people()).
	var wrapper := packed.instantiate() as Node3D
	if wrapper == null:
		return
	wrapper.name = "Me"
	wrapper.position = HouseBuilder.to_world(HouseBuilder.MOTHER)
	wrapper.rotation.y = atan2(-1.0, 0.0) # faces -x: the gate and the road
	game.scene_root.add_child(wrapper)
	mother = wrapper
	var legs: Array = wrapper.find_children("*Leg_L", "Node3D", true, false)
	if legs.is_empty():
		return
	var body := legs[0].get_parent() as Node3D
	if body != null and "realism" in game and game.realism != null and game.realism.characters != null:
		var outfit_override := {"shirt": Color("#56708a"), "pants": Color("#1e1e22"), "npc": "mother"} # faded-blue áo bà ba
		_mother_info = game.realism.characters.build(body, false, 2, outfit_override)
		if not _mother_info.is_empty():
			var rig_anim: AnimationPlayer = _mother_info.get("anim", null)
			game.realism.characters.play(_mother_info, "Idle_FoldArms_Loop" if rig_anim != null and rig_anim.has_animation("Idle_FoldArms_Loop") else "Idle")

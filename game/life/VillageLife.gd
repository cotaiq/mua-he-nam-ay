extends Node
# W1.5 S5b (ADR-04, the extension regions no slice had claimed): the shop
# clerks block (binding, fill lights, facing, the open/closed queries and the
# panel door) and the ambient life loop (actors collection, NPC/car routes,
# the per-frame _update_life) moved out of SceneRebuilder.gd. Shared state
# (people, npc_states, scene_data, ...) stays on the game node and is reached
# through `game`; SceneRebuilder keeps same-name one-line forwarders that
# create this node on demand (tests drive a bare SceneRebuilder). No
# expression was changed.

var game  # SceneRebuilder.gd
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")

# One-time pairing of each shop counter to its nearest clerk NPC (Task 10):
# binding by *initial* position, not "is a clerk currently within 5 m",
# means a clerk knocked back by combat still keeps their shop open.
func _bind_shop_clerks() -> void:
	var shops: Array = game.scene_data.get("gameplay", {}).get("shops", [])
	game.shop_clerks.resize(shops.size())
	game.shop_clerk_homes.resize(shops.size())
	for i in shops.size():
		game.shop_clerks[i] = null
		game.shop_clerk_homes[i] = Vector3.ZERO
	var clerks: Array = []
	for person in game.people:
		if str(game.npc_states.get(person, {}).get("role", "")) == "clerk":
			clerks.append(person)
	for i in mini(shops.size(), game.Shops.DEFS.size()):
		var pos: Array = shops[i].get("position", [0.0, 0.0, 0.0])
		var shop_xz := Vector2(float(pos[0]), float(pos[2]))
		var best: Node3D = null
		var best_d := INF
		for person in clerks:
			var d := Vector2(person.position.x, person.position.z).distance_to(shop_xz)
			if d < best_d:
				best_d = d
				best = person
		if best != null:
			game.shop_clerks[i] = best
			game.shop_clerk_homes[i] = best.position
			clerks.erase(best) # each clerk staffs exactly one shop
			# the counter's recorded position is the open shopfront, on the
			# road side: the clerk faces it, not the shelves (final fix M-clerk)
			game.shop_clerk_face[best] = atan2(shop_xz.x - best.position.x, shop_xz.y - best.position.z)
			best.rotation.y = game.shop_clerk_face[best]


# A warm, shadowless lamp-and-bounce fill inside each shop (final fix
# M-shopdark): without it the roofed room is black at dawn and dusk. It sits
# between the clerk and the shopfront, fades with distance, and brightens as
# game.night falls (an oil lamp) — _update_shop_lights() lerps it by night_blend.
func _build_shop_lights() -> void:
	if not game.shop_lights.is_empty():
		return
	var shops: Array = game.scene_data.get("gameplay", {}).get("shops", [])
	for i in mini(shops.size(), game.shop_clerk_homes.size()):
		var pos: Array = shops[i].get("position", [0.0, 0.0, 0.0])
		var front := Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		var inner: Vector3 = game.shop_clerk_homes[i] if game.shop_clerks[i] != null else front
		var at := Vector3(front.x, front.y, lerpf(front.z, inner.z, 0.6)) # mid-room, off the side walls
		var light := OmniLight3D.new()
		light.name = "Shop fill %d" % i
		light.position = Vector3(at.x, maxf(front.y, 0.0) + 2.2, at.z)
		light.light_color = Color(1.0, 0.88, 0.74)
		light.omni_range = 5.5
		light.omni_attenuation = 1.3
		light.light_energy = game.SHOP_FILL_DAY
		light.light_specular = 0.15
		light.shadow_enabled = false
		light.distance_fade_enabled = true
		light.distance_fade_begin = 30.0
		light.distance_fade_length = 10.0
		game.scene_root.add_child(light)
		game.shop_lights.append(light)


func _update_shop_lights() -> void:
	if game.shop_lights.is_empty():
		return
	var nb: float = game.realism.night_blend if game.realism != null else (1.0 if game.night else 0.0)
	for light in game.shop_lights:
		light.light_energy = lerpf(game.SHOP_FILL_DAY, game.SHOP_FILL_NIGHT, nb)


# Bound clerks stand facing their shopfront, and turn to a game.player within
# game.CLERK_TURN_RANGE (final fix M-clerk).
func _face_clerk(person: Node3D, delta: float) -> void:
	if not game.shop_clerk_face.has(person):
		return
	var want: float = game.shop_clerk_face[person]
	if game.player != null:
		var d := Vector2(game.player.position.x - person.position.x, game.player.position.z - person.position.z)
		if d.length() < game.CLERK_TURN_RANGE and d.length() > 0.2:
			want = atan2(d.x, d.y)
	person.rotation.y = lerp_angle(person.rotation.y, want, minf(1.0, delta * 5.0))


# Index into game.Shops.DEFS / game.scene_data.gameplay.shops for the shop whose
# clerk the game.player can currently trade with (spec A3), or -1: within 2.2 m of
# that shop's bound clerk (the counter's recorded position sits ~3 m off the
# clerk, so measuring from it missed a game.player standing right at the clerk —
# 3b Task 0). A clerk knocked more than 5 m from where they were bound is
# measured at that bound spot instead, so combat never closes a shop (Task 10).
func _nearest_shop_index() -> int:
	var shops: Array = game.scene_data.get("gameplay", {}).get("shops", [])
	var p := Vector2(game.player.position.x, game.player.position.z)
	for i in mini(shops.size(), game.Shops.DEFS.size()):
		if i >= game.shop_clerks.size() or game.shop_clerks[i] == null or not is_instance_valid(game.shop_clerks[i]):
			continue
		# 3.2 m: the clerk stands behind the counter, the customer in front of it
		if p.distance_to(_shop_clerk_at(i)) <= 3.2:
			return i
	return -1


# Where shop i's clerk serves from (flat): the clerk, or their post when
# they have wandered more than 5 m off it.
func _shop_clerk_at(i: int) -> Vector2:
	var clerk: Node3D = game.shop_clerks[i]
	var at := Vector2(clerk.position.x, clerk.position.z)
	if i < game.shop_clerk_homes.size():
		var bound: Vector3 = game.shop_clerk_homes[i]
		var bound_xz := Vector2(bound.x, bound.z)
		# off their post, or in the back room after closing (NpcLife)
		if at.distance_to(bound_xz) > 5.0 or not clerk.visible:
			at = bound_xz
	return at


# Shop i is open while its clerk is on shift at the counter (NpcLife's
# schedule); closed, E at the counter only says so, in _prompt and _interact
# alike.
func _shop_is_open(i: int) -> bool:
	return game.npc_life == null or game.npc_life.shop_open(i)


func _shop_closed_text() -> String:
	return game.npc_life.closed_text() if game.npc_life != null else ""


# Opens (and returns) the ShopPanel for game.Shops.DEFS[index], reusing one
# already open. Task 8 also calls this directly.
func shops_open(index: int) -> Node:
	if index < 0 or index >= game.Shops.DEFS.size():
		return null
	return open_shop_def(game.Shops.DEFS[index])


# Any shop definition (a village counter or a city market stall, game.Shops.WORLD).
func open_shop_def(def: Dictionary) -> Node:
	if game.shop_panel != null and is_instance_valid(game.shop_panel):
		return game.shop_panel
	var panel := preload("res://game/life/shops/ShopPanel.gd").new()
	var hud: Node = game.get_node_or_null("HUD")
	if hud != null:
		hud.root.add_child(panel)
	else:
		game.add_child(panel)
	game.shop_panel = panel
	game._release_mouse()
	panel.closed.connect(func():
		if game.shop_panel == panel:
			game.shop_panel = null
		game._capture_mouse())
	panel.open(game, def)
	return panel




# --- Actors / ambient life ---

func _collect_actors() -> void:
	var people_meta := {}
	for item in game.scene_data.get("gameplay", {}).get("people", []):
		people_meta[str(item.get("name", ""))] = item
	for asset in game.scene_data.get("assets", []):
		var asset_name := str(asset.get("name", ""))
		var node: Node = game.scene_root.find_child(asset_name, false, false)
		if node == null or asset.get("kind") == "instancedPrefab":
			continue
		game.entity_bases[node] = node.position
		if asset_name == "Player":
			continue
		if asset_name.begins_with("Person_"):
			game.people.append(node)
			game.npc_rigs[node] = {
				"legs": [node.find_child(asset_name + "_Leg_L", true, false), node.find_child(asset_name + "_Leg_R", true, false)],
				"arms": [node.find_child(asset_name + "_Arm_L", true, false), node.find_child(asset_name + "_Arm_R", true, false)]
			}
			var numeric := int(asset_name.get_slice("_", 1))
			var meta: Dictionary = people_meta.get(asset_name, {})
			var role := str(meta.get("role", "student" if (numeric >= 23 and numeric <= 33) or numeric == 39 or numeric == 40 else ("clerk" if numeric >= 34 and numeric <= 36 else ("farmer" if numeric < 11 else "villager"))))
			game.npc_states[node] = _create_npc_state(node.position, role, game.people.size() - 1)
		elif asset_name.begins_with("Car_"):
			game.cars.append(node)
			game.car_states[node] = _create_car_state(game.cars.size() - 1)
		elif asset_name == "Dog":
			game.dog = node # AnimalLife (R4) gives it a brain; home = the game.Places "dog_home" spot
		elif asset_name == "Buffalo":
			game.buffalo = node
		elif asset_name == "VillageFlag":
			game.flag = node
		elif asset_name == "Kite":
			game.kite = node
		elif asset_name.begins_with("Bee_"):
			game.bees.append(node)
		elif asset_name.begins_with("Rat_"):
			game.rats.append(node)
		elif asset_name.begins_with("Bird_"):
			game.birds.append(node)
			game.bird_wings[node] = [node.find_child(asset_name + "_Wing_L", true, false), node.find_child(asset_name + "_Wing_R", true, false)]
		elif asset_name.begins_with("Fish_"):
			game.fishes.append(node)
			game.fish_tails[node] = node.find_child(asset_name + "_Tail", true, false)
		elif asset_name.begins_with("Wild_"):
			game.wildlife.append(node)
			var legs := []
			for leg_i in 4:
				legs.append(node.find_child(asset_name + "_Leg_" + str(leg_i), true, false))
			game.wildlife_parts[node] = {
				"legs": legs,
				"head": node.find_child(asset_name + "_Head", true, false),
				"tail": node.find_child(asset_name + "_Tail", true, false)
			}
		elif asset_name.begins_with("Cloud_"):
			game.clouds.append(node)
		elif asset_name.begins_with("Book_"):
			game.books.append(node)


func _create_npc_state(base: Vector3, role: String, index: int) -> Dictionary:
	var points: Array
	if role == "student":
		var loops := [
			[[-20.0, -0.16, -48.0], [-20.0, 0.16, -59.0], [-14.0, 0.16, -68.0], [-20.0, 0.16, -75.0], [-27.0, 0.16, -69.0], [-20.0, 0.16, -61.0]],
			[[-12.0, 0.16, -67.0], [-10.0, 0.16, -75.0], [-17.0, 0.16, -78.0], [-22.0, 0.16, -72.0], [-17.0, 0.16, -67.0]],
			[[-28.0, 0.16, -67.0], [-30.0, 0.16, -76.0], [-23.0, 0.16, -79.0], [-18.0, 0.16, -73.0], [-23.0, 0.16, -67.0]]
		]
		points = loops[index % loops.size()]
	else:
		var reach := 4.2 if role == "farmer" else (0.25 if role == "clerk" else 2.3 + index % 3)
		points = [
			[base.x + reach, base.y, base.z],
			[base.x, base.y, base.z + reach * 0.7],
			[base.x - reach, base.y, base.z],
			[base.x, base.y, base.z - reach * 0.7]
		]
	var nearest := 0
	var nearest_distance := INF
	for i in points.size():
		var d := Vector2(base.x - points[i][0], base.z - points[i][2]).length()
		if d < nearest_distance:
			nearest_distance = d
			nearest = i
	var speed := 0.9 + index % 3 * 0.12 if role == "student" else (0.58 if role == "farmer" else (0.0 if role == "clerk" else 0.48 + index % 4 * 0.08))
	return {"role": role, "points": points, "target": nearest, "speed": speed}


func _create_car_state(index: int) -> Dictionary:
	var routes := [
		[[-98, -40], [-54, -40], [-50, -36], [-50, 52], [-54, 56], [-98, 56], [-102, 52], [-102, -36]],
		[[-72, -8], [-54, -8], [-50, -4], [-50, 20], [-54, 24], [-72, 24], [-76, 20], [-76, -4]]
	]
	return {"points": routes[0 if index < 4 else 1], "target": index % 8, "speed": 2.25 + index % 3 * 0.28}


func _follow_points(node: Node3D, state: Dictionary, delta: float) -> bool:
	var points: Array = state.get("points", [])
	if points.is_empty() or state.get("speed", 0.0) <= 0.0:
		return false
	var position := node.position
	var goal: Array = points[state.target]
	var dx: float = goal[0] - position.x
	var dz: float = (goal[2] if goal.size() > 2 else goal[1]) - position.z
	var length := Vector2(dx, dz).length()
	if length < 0.28:
		state.target = (state.target + 1) % points.size()
		goal = points[state.target]
		dx = goal[0] - position.x
		dz = (goal[2] if goal.size() > 2 else goal[1]) - position.z
		length = Vector2(dx, dz).length()
	if length < 0.001:
		return false
	dx /= length
	dz /= length
	node.position.x += dx * minf(length, state.speed * delta)
	node.position.z += dz * minf(length, state.speed * delta)
	node.rotation.y = atan2(dx, dz)
	return true


func _update_life(delta: float, time: float) -> void:
	if game.vehicles != null:
		game.vehicles.update(delta) # the legacy Car_ boxes are hidden; Vehicles.gd drives the traffic
	var daytime: bool = game.minute >= 330.0 and game.minute < 1200.0
	var index := 0
	if game.npc_life != null:
		game.npc_life.update(delta) # schedules, routes and poses (knocked NPCs: below)
	if game.animal_life != null:
		game.animal_life.update(delta, time) # the animals' brains (R4)
	for person in game.people:
		var state: Dictionary = game.npc_states[person]
		var knock: Dictionary = game.npc_knocked.get(person, {})
		if not knock.is_empty():
			if knock.down > 0.0:
				knock.down -= delta
				if knock.down <= 0.0:
					person.rotation.x = 0.0
					person.rotation.z = 0.0
					game.npc_knocked.erase(person)
			else:
				knock.vel.y -= game.GRAVITY * 1.35 * delta
				person.position += knock.vel * delta
				person.position.x = clampf(person.position.x, -142.0, 142.0)
				person.position.z = clampf(person.position.z, -122.0, 112.0)
				person.rotate_object_local(Vector3.RIGHT, knock.spin * delta)
				var fall_ground := maxf(game._ground_height(person.position.x, person.position.z), 0.0)
				if person.position.y <= fall_ground and knock.vel.y < 0.0:
					person.position.y = fall_ground
					knock.down = 1.5
					person.rotation.x = (PI * 0.5 if randf() < 0.5 else -PI * 0.5)
			game._animate_character(game.npc_rigs[person], time + index * 0.37, true)
			index += 1
			continue
		if game.npc_life != null:
			index += 1
			continue
		var moving: bool = daytime and state.get("role") != "clerk" and _follow_points(person, state, delta)
		game._animate_character(game.npc_rigs[person], time + index * 0.37, moving)
		var rig: Dictionary = game.npc_rigs[person]
		if game.realism != null and state.get("role") == "farmer" and not moving:
			game.realism.animate(rig, "Fixing_Kneeling")
		elif game.realism != null and state.get("role") == "clerk":
			game.realism.animate(rig, "Idle_Talking")
		if state.get("role") == "clerk":
			_face_clerk(person, delta)
		if state.get("role") == "farmer" and not moving:
			var side := 0
			for arm in rig.get("arms", []):
				if arm != null:
					arm.rotation_degrees = Vector3(-30.0 + sin(time * 2.4 + side) * 24.0, 0.0, -12.0 if side else 12.0)
				side += 1
		if state.get("role") == "clerk" and rig.get("arms", []).size() > 0 and rig.arms[0] != null:
			rig.arms[0].rotation_degrees = Vector3(-22.0 + sin(time * 1.7 + index) * 18.0, 0.0, 16.0)
		index += 1

	if game.audio != null and game.minute > 270.0 and game.minute < 330.0 and randf() < delta * 0.02:
		game.audio.play_sfx("rooster", game.Places.point("rooster")) # dawn, near the school yard
	if game.audio != null and not game.night and randf() < delta * 0.004:
		game.audio.play_sfx("hen_cluck", game.Places.point("hen_yard")) # sparse clucks near the shop yard
	if game.activity.get("id") != "bees":
		var bee_index := 0
		for bee in game.bees:
			var angle := time * (1.7 + bee_index % 5 * 0.08) + bee_index * 2.1
			bee.position = Vector3(game.BEE_TREE.x + sin(angle) * (1.1 + bee_index % 4 * 0.18), 3.25 + sin(time * 3.0 + bee_index) * 0.45, game.BEE_TREE.y + cos(angle) * (1.0 + bee_index % 3 * 0.2))
			bee_index += 1
		if game.audio != null and not game.bees.is_empty():
			game.audio.play_loop("bee_hive", "bees_buzz", Vector3(game.BEE_TREE.x, 3.25, game.BEE_TREE.y))
		# W1.13: standing under the bee tree by day notes ong mật (spec
		# §2.2-6, 8 m, once per session).
		if not game._bee_seen and not game.bees.is_empty() and not game.night and game.player != null:
			if Vector2(game.player.position.x - game.BEE_TREE.x, game.player.position.z - game.BEE_TREE.y).length() <= 8.0:
				game._bee_seen = true
				AlbumActions.note(game, "con_trung", "ong_mat", "cây ong")
	if game.rat_hunt != null:
		game.rat_hunt.update(delta) # the game.rats sniff, scurry, flee and hide (RatHunt)
	index = 0
	for cloud in game.clouds:
		var base: Vector3 = game.entity_bases[cloud]
		var drift := fmod(time * (0.8 + index % 4 * 0.13) + index * 31.0, 360.0) - 180.0
		cloud.position = Vector3(base.x + drift, base.y + sin(time * 0.08 + index) * 2.0, base.z + sin(time * 0.05 + index) * 10.0)
		index += 1
	if game.kite != null and game.activity.get("id") != "kite":
		game.kite.rotation_degrees = Vector3(8.0 + sin(time * 0.7) * 4.0, sin(time * 0.45) * 11.0, sin(time * 0.9) * 7.0)
	# (the game.flag is cloth in the wind now: game/life/VillageFlags.gd)
	index = 0
	for book in game.books:
		if not is_instance_valid(book) or not book.visible:
			continue
		var base: Vector3 = game.entity_bases[book]
		book.position = Vector3(base.x, 0.6 + sin(time * 2.0 + index) * 0.12, base.z)
		book.rotation_degrees.y = time * 46.0 + index * 30.0
		index += 1

extends SceneTree
# Renders a fixed set of camera views to artifacts/realism/<prefix>-<view>.png.
# Usage: godot --path . --script res://tools/CaptureViews.gd -- <prefix> [night|day|x] [view[,view...]] [equip=<tool_id>] [fish=wait|fight]
# fish=wait|fight (3b Task 3) stands the player on the lotus pond's south
# bank with the rod and bait, casts for real, and (fight) forces the bite and
# hooks it with the scripted reel policy; the "fishing*" views then frame
# the player, line and bobber from where the cast actually landed.
# bow=draw|hit (3b Task 5): draw stands the player with the bow drawn (the
# real right-mouse path, held by Archery.hold_override) and captures the
# over-the-shoulder aim view with the crosshair plus close views of the bow
# in the left hand; hit freezes the birds, shoots an arrow into the ground
# (captured in flight and stuck) and one into a bird (captured falling and
# lying on the ground), then picks both up.
# at=HH:MM pins the clock to today at that local time (final fix wave: the
# shop interiors at dawn). "shop_customer" stands the player at the Tạp hóa
# counter (within the clerk's 4 m turn range) and looks past them at the
# clerk; the other views keep the player where they are.
# farm=demo|stage0..stage3 (3c Task 2) fills the home garden (Farming.demo)
# for the "garden*" views; "garden_water" then plays a real watering action
# (E with the can) beside bed 1 and captures the spray mid-clip. Pass
# --fresh as well so the demo garden is never autosaved.

const VIEWS := {
	"follow": [],
	"face": [Vector3(0.9, 1.75, 14.4), Vector3(0.0, 1.45, 16.0)],
	"road": [Vector3(-4.0, 1.8, 20.0), Vector3(-6.0, 1.0, 4.0)],
	"canal": [Vector3(4.0, 2.4, 10.0), Vector3(8.0, 0.4, -6.0)],
	"houses": [Vector3(-18.0, 3.0, 30.0), Vector3(-30.0, 2.0, 18.0)],
	"school": [Vector3(-20.0, 3.0, -40.0), Vector3(-20.0, 3.0, -60.0)],
	"waterfall": [Vector3(43.0, 22.0, -135.0), Vector3(43.0, 20.0, -175.0)],
	"mountain": [Vector3(60.0, 40.0, -150.0), Vector3(120.0, 45.0, -220.0)],
	"yard": [Vector3(-16.0, 2.2, -62.0), Vector3(-19.0, 0.9, -70.0)],
	"field": [Vector3(20.0, 3.5, 0.0), Vector3(40.0, 0.0, -20.0)],
	"buffalo": [Vector3(17.0, 2.2, 1.0), Vector3(22.0, 0.6, -4.0)],
	"dog": [Vector3(3.0, 1.5, 11.0), Vector3(1.4, 0.3, 8.0)],
	"aerial": [Vector3(-9.0, 120.0, 150.0), Vector3(-9.0, 4.0, -14.0)],
	# rugged mountains (RealismMountains): the river under the slope beside
	# the waterfall from the valley floor (the user's report view), a wide
	# aerial of the ridges, and dynamic views placed from the baked footpath
	"mtn_river": [Vector3(24.0, 2.2, -128.0), Vector3(52.0, 14.0, -178.0)],
	"mtn_river2": [Vector3(36.0, 1.8, -140.0), Vector3(72.0, 16.0, -172.0)],
	"mtn_aerial": [Vector3(-60.0, 150.0, 60.0), Vector3(30.0, 30.0, -230.0)],
	"mtn_close": [],
	"mtn_trail": [],
	"mtn_summit": [],
	"mtn_summit_view": [],
	"mtn_summit_flag": [], # wave 4 Task 3: close on a summit flag, cairn and name board
	"herb_linh_chi": [], # wave 4 Task 6: close on a linh chi shelf fungus on the rock
	"herb_orchid": [], # wave 4 Task 6: a lan rừng orchid spray hanging on the cliff
	"shop": [Vector3(-12.0, 1.7, 26.0), Vector3(-12.0, 1.2, 19.5)],
	# Nhà em (3b Task 0): the lot faces the west road (world -x).
	"home": [Vector3(-49.0, 3.2, 12.5), Vector3(-36.0, 1.6, 3.5)],
	"home_front": [Vector3(-51.0, 2.3, -1.5), Vector3(-36.5, 1.9, 4.2)],
	"home_yard": [Vector3(-43.2, 1.6, 7.2), Vector3(-37.4, 1.6, 2.2)],
	"home_inside": [Vector3(-36.3, 1.7, 3.3), Vector3(-30.95, 1.0, 3.3)],
	"home_bed": [Vector3(-35.4, 1.9, 5.6), Vector3(-31.5, 0.6, -0.4)],
	"home_chest": [Vector3(-35.4, 1.9, 1.2), Vector3(-31.5, 0.6, 7.2)],
	"home_back": [Vector3(-24.0, 4.0, 14.0), Vector3(-35.0, 2.0, 5.0)],
	# kitchen smoke (3b Task 5 fix round 2): the kitchen hut at (-13.9, 2.9)
	"smoke_near": [Vector3(-16.4, 2.5, 24.0), Vector3(-13.4, 7.0, 2.1)],
	"smoke_near2": [Vector3(-40.0, 1.7, 60.0), Vector3(-32.0, 7.0, 33.1)],
	"smoke_far": [Vector3(-40.0, 1.7, 60.0), Vector3(-18.0, 6.0, 12.0)],
	# lớp 3A (3c Task 3): from the back of the room toward the board, the
	# teacher and the pupils at their desks; "lesson" sits the player at the
	# desk with the lesson panel open (follow camera). Both pin 09:00.
	"classroom": [Vector3(-39.0, 2.25, -84.1), Vector3(-41.3, 1.05, -92.6)],
	"lesson": [],
	# the home garden (3c Task 2), beside Nhà em: world = LOT_CENTRE + (-z, y, x) of the lot frame
	"garden": [Vector3(-43.85, 2.6, 6.9), Vector3(-40.55, 0.1, 11.6)],
	"garden_close": [Vector3(-39.4, 1.0, 8.3), Vector3(-38.65, 0.12, 11.3)],
	"garden_pumpkin": [Vector3(-39.4, 0.9, 12.7), Vector3(-38.6, 0.12, 13.7)],
	"garden_paddy": [Vector3(-41.45, 1.3, 10.9), Vector3(-42.55, 0.3, 12.9)],
	"garden_water": [],
	# aff=<points> (3c Task 4): the player beside a villager with gifts in
	# the bag, follow camera, so the prompt shows the name, hearts and gift key
	"villager": [],
	# jobs=demo (3c Task 5): the buffalo led toward its pen, then "!" over givers
	"jobs_follow": [],
	"jobs_follow_close": [],
	"jobs_markers": [],
	"jobs_marker_close": [],
	"jobs_me": [],
	"jobs_pen": [],
	"jobs_hen": [],
	# the Tạp hóa Cô Lan clerk (shop 2, Person_036 at -10.5, 18.8), 3c Task 4
	"clerk2": [Vector3(-11.4, 1.6, 17.3), Vector3(-10.5, 1.15, 18.8)],
	"shop_front": [Vector3(-12.0, 1.6, 24.5), Vector3(-11.2, 1.1, 18.9)],
	"shop_customer": [],
	# dynamic (fish=...): placed around the player and the bobber at capture time
	"fishing": [],
	"fishing_side": [],
	"fishing_bobber": [],
	"fishing_rod": [],
	"fishing_fish": [],
	"fishing_hand": [],
	# bike=demo (wave 4 Task 1): the player's bicycle, ridden with scripted
	# input on the west village road, the camera travelling with it
	"bike_parked": [],
	"bike_side": [],
	"bike_side2": [],
	"bike_close": [],
	"bike_ride": [],
	"bike_turn": [],
	"bike_turn_front": [],
	"bike_sprint": [],
	# bike=footdown: stopped with a foot on the road, and walking it back (S)
	"bike_stop": [],
	"bike_stop_front": [],
	"bike_stop_back": [],
	"bike_stop_close": [],
	"bike_back": [],
	"bike_back_side": [],
	# race=demo (wave 4 Task 2): the three race courses (see _start_race)
	"race_downhill": [],
	"race_downhill_ride": [],
	"race_start": [],
	"race_start_side": [],
	"race_hud": [],
	"race_pack": [],
	"race_climb": [],
	# village life (NPC schedules): pass at=HH:MM. Dynamic: the camera finds
	# the busiest group (pupils walking to school, a farmer at work, a
	# cyclist) at capture time; npc_market / npc_night are fixed.
	"npc_morning": [],
	"npc_school": [Vector3(-12.0, 4.5, -56.5), Vector3(-21.0, 0.6, -70.0)],
	"npc_market": [Vector3(-19.5, 2.5, 27.8), Vector3(-30.0, 0.9, 20.5)],
	"npc_field": [],
	"npc_evening": [],
	"npc_cyclists": [],
	"npc_road": [Vector3(-52.6, 2.2, 45.0), Vector3(-50.0, 0.8, 10.0)],
	"npc_night": [Vector3(-19.5, 2.5, 27.8), Vector3(-30.0, 0.9, 20.5)],
	"npc_close": [],
	"npc_mother": [Vector3(-47.5, 2.4, 9.5), Vector3(-39.0, 0.8, 5.0)],
}
const FARM_DYNAMIC := ["garden_water"]
const DYNAMIC := ["fishing", "fishing_side", "fishing_bobber", "fishing_rod", "fishing_fish", "fishing_hand"]
const GhostVisualScript = preload("res://game/GhostVisual.gd")


# Village life captures: frame the NPC group the view is about.
func _npc_cam(scene, view: String) -> Dictionary:
	var life = scene.npc_life
	if life == null:
		return {}
	var best = null
	var best_score := -1.0
	for n in life.npcs:
		var node: Node3D = n.node
		if not node.visible:
			continue
		var ok := false
		match view:
			"npc_morning":
				ok = n.role == "pupil" and n.mode == "travel"
			"npc_evening":
				ok = n.mode == "travel" and n.bike == null
			"npc_field":
				ok = str(n.seg.get("act", "")) == "work" and n.mode == "at"
			"npc_cyclists":
				ok = n.bike != null and n.mode == "travel"
			"npc_close":
				ok = n.bike == null and n.mode == "travel" and n.role in ["villager", "walker", "farmer"]
		if not ok:
			continue
		var score := 0.0
		for m in life.npcs:
			if m != n and m.node.visible and m.node.global_position.distance_to(node.global_position) < 14.0:
				score += 1.0
		if score > best_score:
			best_score = score
			best = n
	if best == null:
		print("NPC capture %s: nobody to frame" % view)
		return {}
	var p: Vector3 = best.node.global_position
	var dir: Vector2 = best.get("dir", Vector2(0.0, 1.0))
	var fwd := Vector3(dir.x, 0.0, dir.y)
	var side := Vector3(-fwd.z, 0.0, fwd.x)
	var cam: Vector3
	if view == "npc_field":
		cam = p + Vector3(5.0, 2.6, 6.0)
	elif view == "npc_close":
		cam = p + fwd * 3.2 - side * 1.2 + Vector3(0.0, 1.5, 0.0)
	elif view == "npc_cyclists":
		cam = p + fwd * 6.5 - side * 2.6 + Vector3(0.0, 1.6, 0.0)
	else:
		cam = p + fwd * 9.0 + side * 3.0 + Vector3(0.0, 2.4, 0.0)
	print("NPC capture %s: %s (%s %s) at %s, %d nearby" % [view, best.id, best.role, best.seg.get("dest", ""), p, int(best_score)])
	# pulled in front of any wall between it and them
	var look := p + Vector3(0.0, 1.0, 0.0)
	var q := PhysicsRayQueryParameters3D.create(look, cam)
	q.exclude = [scene.player.get_rid()]
	var hit: Dictionary = scene.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		cam = hit.position + (look - cam).normalized() * 0.5
	return _safe_cam(scene, cam, look)


func _fishing_cam(scene, view: String) -> Dictionary:

	var f = scene.fishing
	var p: Vector3 = scene.player.global_position
	var b: Vector3 = f.bobber_pos if f.bobber.visible else f.target
	var fwd := Vector3(b.x - p.x, 0.0, b.z - p.z).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	match view:
		"fishing":
			return {"pos": p - fwd * 3.4 + right * 1.3 + Vector3(0.0, 2.1, 0.0), "look": p.lerp(b, 0.55) + Vector3(0.0, 0.4, 0.0)}
		"fishing_side":
			return {"pos": p.lerp(b, 0.45) + right * 5.5 + Vector3(0.0, 1.5, 0.0), "look": p.lerp(b, 0.45) + Vector3(0.0, 0.7, 0.0)}
		"fishing_bobber":
			return {"pos": b - fwd * 1.3 + right * 0.9 + Vector3(0.0, 0.55, 0.0), "look": b}
		"fishing_fish":
			var fp: Vector3 = f.fish_pos if f.fish != null else b
			return {"pos": fp + right * 0.9 - fwd * 0.9 + Vector3(0.0, 1.1, 0.0), "look": fp}
		"fishing_hand":
			return {"pos": p + right * 0.9 + fwd * 1.3 + Vector3(0.0, 1.0, 0.0), "look": p + Vector3(0.0, 0.75, 0.0)}
		"fishing_rod":
			# over the water, three-quarter front: clear of the bank's reed cards
			return {"pos": p + right * 2.6 + fwd * 2.4 + Vector3(0.0, 1.5, 0.0), "look": p + fwd * 0.9 + Vector3(0.0, 1.2, 0.0)}
	return {}


func _start_fishing(scene, mode: String) -> void:
	scene.inventory.add("can_cau", 1)
	scene.inventory.add("moi_giun", 5)
	scene.equip("can_cau", false)
	scene.fishing.stand_at_water(Vector2(33.0, 42.0), Vector2(0.0, -1.0))
	await _frames(20)
	scene.fishing.start_cast()
	for i in 240:
		await process_frame
		if scene.fishing.state == 3: # Fishing.State.WAIT
			break
	print("FISHING cast landed: state=%d target=%s water_y=%s bank=%s tip=%s" % [scene.fishing.state, scene.fishing.target, scene.fishing.water_height(scene.fishing.target.x, scene.fishing.target.z), scene.fishing.bank, scene.fishing._tip()])
	scene.fishing.bite_at = 999.0 # hold the wait for the captures
	await _frames(90)
	if "debug" in OS.get_cmdline_user_args():
		for q in scene.fishing.points:
			print("ROPE ", q, " surf=", scene.fishing.surface_y(q.x, q.z), " water=", scene.fishing.water_height(q.x, q.z), " ground=", scene._ground_height(q.x, q.z))
	if mode == "land":
		scene.fishing.weight = 0.3
		scene.fishing.force_bite()
		scene.fishing.hook()
		scene.fishing.auto_reel = true
		for i in 3000:
			await process_frame
			if scene.fishing.result_kind == "landed":
				break
		await _frames(20)
		var sf = scene.fishing.shown_fish
		if sf != null:
			print("FISHING shown: pos=%s player=%s kids=%d meshes=%d box=%s vis=%s" % [sf.global_position, scene.player.global_position, sf.get_child_count(), sf.find_children("", "MeshInstance3D", true, false).size(), scene.fishing._box(sf), sf.is_visible_in_tree()])
		print("FISHING land: result=%s toast=%s ca=%d bait=%d" % [scene.fishing.result_kind, scene.toast_label.text, scene.inventory.count("ca_ro") + scene.inventory.count("ca_diec"), scene.inventory.count("moi_giun")])
	if mode == "fight":
		scene.fishing.weight = 2.6 # a heavy carp: a long fight, the line well out
		scene.fishing.force_bite()
		scene.fishing.hook()
		scene.fishing.auto_reel = true
		await _frames(60)
		print("FISHING fight: tension=%.1f distance=%.1f bend=%.2f" % [scene.fishing.sim.tension, scene.fishing.sim.distance, scene.fishing.bend])


# Held-tool grip + carry pose fix (2026-09-27): the rod/hoe used to be glued
# to hand_r at a fixed forward/down tilt and swing with the raw walk-cycle
# arm — HeldToolModifier.gd now curls the right-hand fingers around the grip
# and, while just carrying (not casting/digging), bends the arm so long
# tools rest up on the shoulder. Flat, open ground so the walk shots aren't
# confused by slopes or clutter.
func _start_grip(scene, prefix: String) -> void:
	scene.player.position = Vector3(20.0, scene._ground_height(20.0, 20.0) + 0.2, 20.0)
	scene.player.velocity = Vector3.ZERO
	scene.heading_angle = 0.0
	scene.notify_teleport()
	await _frames(10)

	# --- fishing rod: walking from behind / from the side, then a close-up
	# on the hand so the finger curl actually reads ---
	scene.inventory.add("can_cau", 1)
	scene.equip("can_cau", false)
	await _frames(10)
	Input.action_press("move_forward")
	await _frames(50) # well into a full walk-cycle swing
	var p: Vector3 = scene.player.global_position
	var h: float = scene.heading_angle
	var fwd := Vector3(sin(h), 0.0, cos(h))
	var right := fwd.cross(Vector3.UP).normalized()
	scene.free_cam = _safe_cam(scene, p - fwd * 3.0 + Vector3(0.0, 1.5, 0.0), p + Vector3(0.0, 1.2, 0.0))
	await _frames(2)
	await _save(prefix, "walk_behind")
	scene.free_cam = _safe_cam(scene, p + right * 3.0 + Vector3(0.0, 1.4, 0.0), p + Vector3(0.0, 1.2, 0.0))
	await _frames(2)
	await _save(prefix, "walk_side")
	var hand: Node3D = scene._player_hand()
	if hand != null:
		var hp: Vector3 = hand.global_position
		scene.free_cam = _safe_cam(scene, hp + right * 0.35 - fwd * 0.15 + Vector3(0.0, 0.05, 0.0), hp)
		await _frames(2)
		await _save(prefix, "hand_close")
	Input.action_release("move_forward")
	scene.player.velocity = Vector3.ZERO
	await _frames(5)

	# --- hoe carried the same way ---
	scene.inventory.add("cuoc", 1)
	scene.equip("cuoc", false)
	await _frames(10)
	Input.action_press("move_forward")
	await _frames(50)
	p = scene.player.global_position
	scene.free_cam = _safe_cam(scene, p - fwd * 3.0 + Vector3(0.0, 1.5, 0.0), p + Vector3(0.0, 1.2, 0.0))
	await _frames(2)
	await _save(prefix, "hoe_carry")
	Input.action_release("move_forward")
	scene.player.velocity = Vector3.ZERO
	await _frames(5)

	# --- watering can (hangs from the hand) and bow (idle, not drawn) ---
	scene.inventory.add("binh_tuoi", 1)
	scene.equip("binh_tuoi", false)
	await _frames(15)
	p = scene.player.global_position
	scene.free_cam = _safe_cam(scene, p + fwd * 2.0 + right * 1.2 + Vector3(0.0, 1.4, 0.0), p + Vector3(0.0, 1.0, 0.0))
	await _frames(2)
	await _save(prefix, "can_carry")
	scene.inventory.add("cung", 1)
	scene.equip("cung", false)
	await _frames(15)
	scene.free_cam = _safe_cam(scene, p + fwd * 2.0 + right * 1.2 + Vector3(0.0, 1.4, 0.0), p + Vector3(0.0, 1.0, 0.0))
	await _frames(2)
	await _save(prefix, "bow_idle")
	scene.free_cam = {}

	# --- fishing still casts and lands the line on the water (regression) ---
	scene.equip("tay_khong", false)
	await _start_fishing(scene, "wait")
	scene.free_cam = _safe_cam(scene, scene.player.global_position + Vector3(-2.5, 1.6, 1.5), scene.player.global_position + Vector3(0.0, 1.0, 0.0))
	await _frames(2)
	await _save(prefix, "fishing_cast")
	scene.free_cam = {}


func _save(prefix: String, view: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := ProjectSettings.globalize_path("res://artifacts/realism/%s-%s.png" % [prefix, view])
	image.save_png(path)
	print("CAPTURED ", path)


func _bow_cam(scene, view: String) -> Dictionary:
	var raw := _bow_cam_raw(scene, view)
	return raw if raw.is_empty() else _safe_cam(scene, raw.pos, raw.look)


func _bow_cam_raw(scene, view: String) -> Dictionary:
	var p: Vector3 = scene.player.global_position
	var h: float = scene.heading_angle
	var fwd := Vector3(sin(h), 0.0, cos(h))
	var right := fwd.cross(Vector3.UP).normalized()
	var arch = scene.archery
	var chest := p + Vector3(0.0, 1.0, 0.0)
	match view:
		"bow_front": # in front, off the bow side: bow in the left hand, string to the right
			return {"pos": chest + fwd * 2.2 - right * 1.3 + Vector3(0.0, 0.25, 0.0), "look": chest + Vector3(0.0, 0.08, 0.0)}
		"bow_side": # from the archer's left, level with the arrow
			return {"pos": chest - right * 2.4 + fwd * 0.4 + Vector3(0.0, 0.15, 0.0), "look": chest + fwd * 0.25 + Vector3(0.0, 0.1, 0.0)}
		"bow_hand": # close on the hands, string and nock
			var mid: Vector3 = (arch.grip_world + arch.nock_world) * 0.5
			return {"pos": mid - right * 0.9 + fwd * 0.35 + Vector3(0.0, 0.25, 0.0), "look": mid}
		"bow_back": # behind the draw shoulder, wide
			return {"pos": chest - fwd * 2.0 + right * 1.1 + Vector3(0.0, 0.5, 0.0), "look": chest + fwd * 1.0}
	return {}


# Keeps a capture camera out of the ground (Task 5 fix round 1): at least
# 0.6 m above the terrain under it, and lifted until its sight line to the
# look target clears the terrain (sampled every half metre), so a pinned
# camera never sits inside or looks through a hill.
func _clear_of_ground(scene, pos: Vector3, look: Vector3) -> Vector3:
	var margin := 0.6
	pos.y = maxf(pos.y, scene._ground_height(pos.x, pos.z) + margin)
	for lift in 20:
		var blocked := false
		var n := int(ceil(pos.distance_to(look) / 0.5))
		for i in range(1, n):
			var q := pos.lerp(look, float(i) / float(n))
			if q.y < scene._ground_height(q.x, q.z) + 0.05:
				blocked = true
				break
		if not blocked:
			break
		pos.y += 0.5
	return pos


func _safe_cam(scene, pos: Vector3, look: Vector3) -> Dictionary:
	return {"pos": _clear_of_ground(scene, pos, look), "look": look}


# Freezes the whole game (tree paused) and pins the camera: the frame shows
# the arrow or bird exactly where the simulation had it.
func _pin(scene, pos: Vector3, look: Vector3) -> void:
	pos = _clear_of_ground(scene, pos, look)
	paused = true
	scene.free_cam = {"pos": pos, "look": look}
	scene.camera.global_position = pos
	scene.camera.look_at(look)
	await _frames(3)


func _bow_place(scene, x: float, z: float, yaw: float) -> void:
	var y: float = maxf(scene._ground_height(x, z), 0.0)
	scene.player.global_position = Vector3(x, y + 0.05, z)
	scene.player.velocity = Vector3.ZERO
	scene.cam_yaw = yaw
	scene.heading_angle = yaw
	if scene.player_visual != null:
		scene.player_visual.rotation = Vector3(0.0, yaw, 0.0)


func _start_bow(scene, mode: String, prefix: String) -> void:
	var arch = scene.archery
	scene.inventory.add("cung", 1)
	scene.inventory.add("mui_ten", 10)
	scene.equip("cung", false)
	var birds: Array = scene.birds
	var n := 0
	for b in birds:
		if n < 60:
			print("BIRD ", b.name, " at ", b.global_position, " ground=", scene._ground_height(b.global_position.x, b.global_position.z))
		n += 1
	if mode == "draw":
		_bow_place(scene, 2.0, 12.0, PI * 0.82)
		scene.cam_pitch = 0.2
		await _frames(20)
		arch.hold_override = 1
		await _frames(100) # Bow_Draw 0.8 s, then Bow_Hold
		print("BOW draw: state=%d draw=%.2f blend=%.2f anim=%s fov=%.1f grip=%s nock=%s tip=%s" % [arch.state, arch.draw, arch.aim_blend, scene.player_rig.realism.current, scene.camera.fov, arch.grip_world, arch.nock_world, arch.tip_world])
		scene.free_cam = {}
		await _frames(30)
		await _save(prefix, "bow")
		var arrow_dir: Vector3 = (arch.tip_world - arch.nock_world).normalized()
		var cam_dir: Vector3 = -scene.camera.global_basis.z
		print("BOW aim: arrow_dir=%s cam_dir=%s angle=%.1f deg aim_pitch=%.1f arrow_pitch=%.1f" % [arrow_dir, cam_dir, rad_to_deg(arrow_dir.angle_to(cam_dir)), rad_to_deg(arch.aim_pitch()), rad_to_deg(asin(arrow_dir.y))])
		scene.cam_pitch = -0.2 # look up: the spine should pitch the bow up with it
		await _frames(30)
		arrow_dir = (arch.tip_world - arch.nock_world).normalized()
		print("BOW aim up: angle=%.1f deg aim_pitch=%.1f arrow_pitch=%.1f" % [rad_to_deg(arrow_dir.angle_to(-scene.camera.global_basis.z)), rad_to_deg(arch.aim_pitch()), rad_to_deg(asin(arrow_dir.y))])
		await _save(prefix, "bow_up")
		scene.cam_pitch = 0.2
		await _frames(30)
		for v in ["bow_front", "bow_side", "bow_hand", "bow_back"]:
			scene.free_cam = _bow_cam(scene, v)
			await _frames(8)
			await _save(prefix, v)
		# mid-draw and the loose, from the front
		arch.hold_override = 0
		await _frames(10)
		arch.hold_override = 1
		await _frames(24) # ~0.4 s into Bow_Draw
		scene.free_cam = _bow_cam(scene, "bow_front")
		await _frames(2)
		await _save(prefix, "bow_mid")
		await _frames(50)
		var before: int = scene.inventory.count("mui_ten")
		arch.request_shot()
		await _frames(5)
		print("BOW shot: state=%d arrows %d -> %d flying=%d" % [arch.state, before, scene.inventory.count("mui_ten"), arch.flying.size()])
		scene.free_cam = _bow_cam(scene, "bow_front")
		await _frames(1)
		await _save(prefix, "bow_release")
		arch.hold_override = 0
		await _frames(60)
		print("BOW after: state=%d anim=%s" % [arch.state, scene.player_rig.realism.current])
		return
	# hit: arrows into the ground and into a (frozen) bird
	arch.birds_frozen = true
	await _frames(5)
	# a bird with a clear line of sight from open, dry ground 13 m away
	var target: Node3D = null
	var stand := Vector3.ZERO
	var away := Vector3.FORWARD
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var best := 1e9
	for b in birds:
		var bp: Vector3 = b.global_position
		for k in 8:
			var ang := TAU * float(k) / 8.0
			var dir := Vector3(sin(ang), 0.0, cos(ang))
			var sp := Vector3(bp.x, 0.0, bp.z) - dir * 13.0
			var gy: float = scene._ground_height(sp.x, sp.z)
			if gy < -0.05 or scene.fishing.near_water(sp):
				continue # water or a ditch
			if sp.x > -48.0 and sp.x < 8.0 and sp.z > -104.0 and sp.z < -52.0:
				continue # the school yard's paving sits above the terrain
			sp.y = gy
			var eye := sp + Vector3(0.0, 1.1, 0.0)
			var q := PhysicsRayQueryParameters3D.create(eye, bp)
			if not space.intersect_ray(q).is_empty():
				continue
			var q2 := PhysicsRayQueryParameters3D.create(eye + Vector3(0.0, 0.5, 0.0), eye - Vector3(0.0, 0.5, 0.0) + dir.rotated(Vector3.UP, 0.9) * 16.0)
			var score := absf(bp.y - gy - 6.0) + (0.0 if space.intersect_ray(q2).is_empty() else 4.0)
			if score < best:
				best = score
				target = b
				stand = sp
				away = dir
	var tp: Vector3 = target.global_position
	_bow_place(scene, stand.x, stand.z, atan2(away.x, away.z))
	await _frames(30)
	print("BOW hit: bird %s at %s, player %s" % [target.name, tp, scene.player.global_position])
	# 1) a light-draw lob into open ground ~30 m off: in flight, then stuck
	var h: float = scene.heading_angle + 0.9
	for k in 12:
		var hk: float = scene.heading_angle + 0.9 + TAU * float(k) / 12.0
		var gk: Vector3 = scene.player.global_position + Vector3(sin(hk), 0.0, cos(hk)) * 30.0
		gk.y = scene._ground_height(gk.x, gk.z)
		var up_q := PhysicsRayQueryParameters3D.create(scene.player.global_position + Vector3(0.0, 1.2, 0.0), gk + Vector3(0.0, 1.0, 0.0))
		up_q.exclude = [scene.player.get_rid()]
		if gk.y > -0.05 and not scene.fishing.near_water(gk) and space.intersect_ray(up_q).is_empty():
			h = hk
			break
	var gp: Vector3 = scene.player.global_position + Vector3(sin(h), 0.0, cos(h)) * 30.0
	gp.y = scene._ground_height(gp.x, gp.z)
	print("BOW ground shot ok=", arch.draw_and_shoot(gp, 0.1))
	arch.hold_override = 0
	for i in 200:
		await process_frame
		if arch.flying.is_empty() or float(arch.flying[0].t) > 0.9:
			break
	if not arch.flying.is_empty():
		var an: Node3D = arch.flying[0].node
		var av: Vector3 = arch.flying[0].vel
		var side := av.cross(Vector3.UP).normalized()
		await _pin(scene, an.global_position + side * 1.6 - av.normalized() * 0.6 + Vector3(0.0, 0.15, 0.0), an.global_position + av.normalized() * 0.3)
		await _save(prefix, "bow_flight")
		await _pin(scene, scene.player.global_position + Vector3(0.0, 1.6, 0.0) - Vector3(sin(h), 0.0, cos(h)) * 3.0 + Vector3(cos(h), 0.0, -sin(h)) * 2.5, an.global_position)
		await _save(prefix, "bow_flight_wide")
		paused = false
	for i in 240:
		await process_frame
		if arch.flying.is_empty():
			break
	var st: Node3D = arch.last_stuck
	if st != null:
		var sp: Vector3 = st.global_position
		print("BOW stuck at %s ground=%.2f" % [sp, scene._ground_height(sp.x, sp.z)])
		var sd: Vector3 = st.global_basis.z
		var sside := sd.cross(Vector3.UP).normalized()
		scene.free_cam = _safe_cam(scene, sp + sside * 1.1 + sd * 0.6 + Vector3(0.0, 0.45, 0.0), sp + sd * 0.25)
		await _frames(4)
		await _save(prefix, "bow_stuck")
	# 2) a full-draw shot into the bird
	scene.free_cam = {}
	_bow_place(scene, stand.x, stand.z, atan2(away.x, away.z))
	await _frames(20)
	print("BOW bird shot ok=", arch.draw_and_shoot(target.global_position, 1.0))
	arch.hold_override = 0
	var fall_shot := false
	for i in 600:
		await process_frame
		if arch.downed.has(target):
			var d: Dictionary = arch.downed[target]
			if not fall_shot and float(d.t) > 0.5 and not d.landed:
				fall_shot = true
				var bp: Vector3 = target.global_position
				await _pin(scene, bp + Vector3(2.0, 0.5, 2.0), bp)
				await _save(prefix, "bow_fall")
				await _pin(scene, bp + Vector3(0.9, 0.25, 0.9), bp)
				await _save(prefix, "bow_fall_close")
				await _pin(scene, scene.player.global_position + Vector3(0.0, 1.7, 0.0) - away * 3.0 + away.cross(Vector3.UP) * 2.0, bp)
				await _save(prefix, "bow_fall_wide")
				paused = false
			if d.landed:
				break
	if arch.downed.has(target):
		var d: Dictionary = arch.downed[target]
		var bp: Vector3 = target.global_position
		print("BOW bird down: landed=%s at %s ground=%.2f scatter=%d" % [d.landed, bp, scene._ground_height(bp.x, bp.z), arch.scatter.size()])
		await _frames(30)
		scene.free_cam = _safe_cam(scene, bp + Vector3(1.3, 0.8, 1.0), bp)
		await _frames(4)
		await _save(prefix, "bow_bird")
		scene.free_cam = _safe_cam(scene, bp + Vector3(0.45, 0.75, -0.35), bp)
		await _frames(4)
		await _save(prefix, "bow_bird_close")
		scene.free_cam = _safe_cam(scene, bp + Vector3(4.0, 2.2, 3.0), bp + Vector3(0.0, 0.3, 0.0))
		await _frames(4)
		await _save(prefix, "bow_bird_wide")
		# walk up and pick it up
		_bow_place(scene, bp.x + 0.8, bp.z + 0.6, 0.0)
		await _frames(5)
		var feathers_before: int = scene.inventory.count("long_chim")
		var ok: bool = arch.try_pickup()
		print("BOW pickup bird ok=%s feathers %d -> %d toast=%s xp=%d" % [ok, feathers_before, scene.inventory.count("long_chim"), scene.toast_label.text, scene.stats.xp])
	else:
		var ls: Node3D = arch.last_stuck
		print("BOW bird MISSED: target=%s last_stuck=%s flying=%d" % [target.global_position, ls.global_position if ls != null else Vector3.ZERO, arch.flying.size()])
	if st != null and is_instance_valid(st):
		var sp2: Vector3 = st.global_position
		_bow_place(scene, sp2.x + 0.7, sp2.z, 0.0)
		await _frames(5)
		var arrows_before: int = scene.inventory.count("mui_ten")
		print("BOW pickup arrow ok=%s arrows %d -> %d" % [arch.try_pickup(), arrows_before, scene.inventory.count("mui_ten")])




# Class hours (3c Task 3): pin the clock to today 09:00 local so the teacher
# and pupils are in, and stand the player at the 3A door.
func _school_pin(scene) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 9, "minute": 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	scene.combat.invulnerable_until = 1e9
	scene.player.position = Vector3(-36.6, 0.3, -89.0)
	scene.notify_teleport()
	await _frames(10)
	if scene.school != null:
		scene.school._update_presence(true)
	await _frames(20)


func _school_lesson(scene) -> void:
	var sd = scene.school
	scene.free_cam = {} # the game's own (seated) camera
	sd.lesson_last_unix = -1.0
	scene.player.position = sd.seat_point() + Vector3(0.7, 0.1, 0.0)
	scene.notify_teleport()
	await _frames(10)
	print("SCHOOL prompt: ", scene._prompt())
	scene._interact()
	await _frames(90)
	print("SCHOOL seated=%s panel=%s anim=%s" % [sd.seated, sd.panel != null, scene.player_rig.realism.current if scene.player_rig.has("realism") else "?"])


# Stands the player on the path beside bed 1 facing it, with the can, and
# presses E for real (Farming.interact): returns a camera on the spray.
func _farm_water(scene) -> Dictionary:
	var F = scene.farming
	scene.inventory.add("binh_tuoi", 1)
	scene.equip("binh_tuoi", false)
	var c: Vector3 = F.tile_world_centre(1)
	# local lot frame: bed 1's south path (z - 0.75) -> world x + 0.75
	var stand := c + Vector3(0.72, 0.0, 0.0)
	stand.y = maxf(scene._ground_height(stand.x, stand.z), 0.0) + 0.05
	scene.player.global_position = stand
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(20)
	var ok: bool = F.interact(stand)
	print("FARM water: ok=%s busy=%s locked=%s anim=%s" % [ok, F.busy(), scene.movement_locked, scene.player_rig.get("realism", {}).get("current", "")])
	await _frames(40)
	var sp: Vector3 = F.spout_position()
	print("FARM spout at ", sp, " emitting=", F._spray != null and F._spray.emitting)
	if "debug" in OS.get_cmdline_user_args():
		for mi in scene.find_children("", "GeometryInstance3D", true, false):
			var gi := mi as GeometryInstance3D
			if gi.is_visible_in_tree() and gi.global_position.distance_to(stand) < 1.6:
				print("FARM near: ", gi.get_path(), " ", gi.global_position, " ", gi.get_aabb().size)
	return {"pos": stand + Vector3(-0.45, 1.0, 1.75), "look": stand.lerp(c, 0.4) + Vector3(0.0, 0.5, 0.0)}


# aff=<points> (3c Task 4): stands the player 1.6 m from a grown-up villager
# (frozen in place), sets that villager's affinity and puts a mango and a
# fish in the bag, facing the villager with the follow camera behind.
func _aff_setup(scene, pts: int) -> void:
	var target: Node3D = null
	for person in scene.people:
		if scene._aff_is_villager(person) and str(scene.npc_states.get(person, {}).get("role", "")) == "villager":
			target = person
			break
	if target == null:
		print("AFF no villager found")
		return
	scene.npc_states[target].speed = 0.0
	scene.affinity.points[str(target.name)] = pts
	scene.give_item("xoai", 2, false)
	scene.give_item("ca_ro", 1, false)
	var at: Vector3 = target.position + Vector3(1.1, 0.0, 1.1)
	scene.player.position = Vector3(at.x, scene._ground_height(at.x, at.z) + 0.3, at.z)
	scene.player.velocity = Vector3.ZERO
	var d: Vector3 = target.position - scene.player.position
	scene.cam_yaw = atan2(d.x, d.z)
	scene.heading_angle = scene.cam_yaw
	scene.notify_teleport()
	await _frames(30)
	print("AFF villager ", target.name, " at ", target.position, " prompt=", scene._prompt())


# jobs=demo (3c Task 5): leads the buffalo for real (VillageJobs follow
# code, the player walked toward the pen) and captures it; then forces
# offered jobs on two villagers and Mẹ for the "!" markers, spawns a lost
# hen, and finally walks the buffalo into the pen.
func _jobs_demo(scene, prefix: String) -> void:
	var vj = scene.village_jobs
	scene.combat.invulnerable_until = 1e9
	var ids: Array = vj.villager_ids()
	var job: Dictionary = vj.force_job("dat_trau", str(ids[0]))
	vj._accept(job)
	var b: Node3D = scene.buffalo
	await _jobs_walk(scene, b.position + Vector3(-1.2, 0.0, 1.6), Vector3(25.5, 0.0, -6.2), 2.4, 160)
	var entry: Dictionary = vj._fauna_entry(b)
	print("JOBS follow: following=%s held=%s dist=%.2f clip=%s speed=%.2f" % [vj.buffalo_following, vj.buffalo_held, vj._flat(scene.player.position, b.position), entry.get("current", "?"), float(vj._speed.get(b, 0.0))])
	var p: Vector3 = scene.player.position
	var fwd := (p - b.position).normalized()
	var side := fwd.cross(Vector3.UP).normalized()
	scene.free_cam = _safe_cam(scene, p.lerp(b.position, 0.5) + side * 7.5 + Vector3(0.0, 2.6, 0.0), p.lerp(b.position, 0.5) + Vector3(0.0, 0.8, 0.0))
	await _frames(2)
	await _save(prefix, "jobs_follow")
	await _jobs_walk(scene, scene.player.position, scene.player.position + fwd * 3.0, 2.4, 40, false)
	p = scene.player.position
	scene.free_cam = _safe_cam(scene, p - fwd * 7.0 + side * 3.2 + Vector3(0.0, 1.8, 0.0), b.position + Vector3(0.0, 0.8, 0.0))
	await _frames(2)
	await _save(prefix, "jobs_follow_close")
	# "!" markers: offered jobs on two villagers standing near each other
	var pair := _jobs_pair(scene, ids.slice(1))
	for v in pair:
		scene.npc_states[v].speed = 0.0
		vj.force_job("hai_xoai" if v == pair[0] else "cau_ca", str(v.name))
	await _frames(10)
	var c: Vector3 = (pair[0].position + pair[1].position) * 0.5
	var sep: Vector3 = pair[1].position - pair[0].position
	var across := sep.cross(Vector3.UP).normalized() if sep.length() > 0.1 else Vector3.FORWARD
	var cam_pos: Vector3 = c + across * maxf(9.0, sep.length() * 1.1) + Vector3(0.0, 2.4, 0.0)
	# the most open of 16 directions: no collider in the way, fewest trees near the sight lines
	var space: PhysicsDirectSpaceState3D = scene.get_world_3d().direct_space_state
	var best_score := INF
	for k in 16:
		var ang := TAU * float(k) / 16.0
		var dir := Vector3(sin(ang), 0.0, cos(ang))
		var cp: Vector3 = c + dir * maxf(9.0, sep.length() * 1.2) + Vector3(0.0, 2.6, 0.0)
		var score := absf(dir.dot(sep.normalized())) * 6.0 # side-on keeps both in frame
		for v in pair:
			var m: Vector3 = v.position + Vector3(0.0, 2.2, 0.0)
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(cp, m)).is_empty():
				score += 50.0
			for t in scene.live_trees:
				var tp := Vector3(float(t.x), m.y, float(t.z))
				if Geometry3D.get_closest_point_to_segment(tp, Vector3(cp.x, m.y, cp.z), m).distance_to(tp) < 3.0:
					score += 4.0
		if score < best_score:
			best_score = score
			cam_pos = cp
			across = dir
	scene.player.position = Vector3(cam_pos.x, scene._ground_height(cam_pos.x, cam_pos.z) + 0.3, cam_pos.z) - across * 2.0
	scene.notify_teleport()
	await _frames(20)
	print("JOBS markers: %s at %s / %s at %s, texts=%s" % [pair[0].name, pair[0].position, pair[1].name, pair[1].position, vj.marker_texts()])
	scene.free_cam = _safe_cam(scene, cam_pos, c + Vector3(0.0, 1.6, 0.0))
	await _frames(10)
	await _save(prefix, "jobs_markers")
	scene.free_cam = _safe_cam(scene, pair[0].position + across * 4.0 + Vector3(0.0, 1.8, 0.0), pair[0].position + Vector3(0.0, 1.8, 0.0))
	await _frames(6)
	await _save(prefix, "jobs_marker_close")
	# Mẹ with a job on offer, and the prompt next to her
	var hen_job: Dictionary = vj.force_job("tim_ga", "me")
	var me: Node3D = scene.home.mother
	var mp: Vector3 = me.global_position + Vector3(-1.6, 0.0, 0.4)
	scene.player.position = Vector3(mp.x, scene._ground_height(mp.x, mp.z) + 0.3, mp.z)
	scene.notify_teleport()
	await _frames(20)
	print("JOBS me prompt: ", scene._prompt())
	scene.free_cam = _safe_cam(scene, me.global_position + Vector3(-5.5, 2.0, 2.0), me.global_position + Vector3(0.0, 1.5, 0.0))
	await _frames(8)
	await _save(prefix, "jobs_me")
	scene.home.interact(scene.player.position)
	await _frames(5)
	print("JOBS me accept: state=%s toast=%s hen=%s at %s" % [hen_job.state, scene.toast_label.text, vj.hen != null, vj.hen.position if vj.hen != null else Vector3.ZERO])
	if vj.hen != null:
		var hp: Vector3 = vj.hen.position
		scene.player.position = Vector3(hp.x + 6.0, scene._ground_height(hp.x + 6.0, hp.z) + 0.3, hp.z)
		scene.notify_teleport()
		await _frames(20)
		scene.free_cam = _safe_cam(scene, hp + Vector3(1.1, 0.55, 0.9), hp + Vector3(0.0, 0.25, 0.0))
		await _frames(8)
		await _save(prefix, "jobs_hen")
	# the buffalo into the pen: the job completes there
	scene.free_cam = {}
	var bp: Vector3 = b.position
	scene.player.position = Vector3(bp.x + 1.5, scene._ground_height(bp.x + 1.5, bp.z) + 0.3, bp.z)
	scene.notify_teleport()
	await _frames(10)
	await _jobs_walk(scene, scene.player.position, Vector3(26.4, 0.0, -8.0), 2.4, 400, false)
	await _jobs_walk(scene, scene.player.position, Vector3(33.2, 0.0, -8.0), 2.4, 400, false)
	for i in 120:
		await process_frame
		if job.state == "done":
			break
	print("JOBS pen: state=%s in_pen=%s toast=%s coins=%d" % [job.state, vj.pen_contains(b.position), scene.toast_label.text, scene.inventory.coins])
	scene.free_cam = _safe_cam(scene, Vector3(24.0, 3.6, -1.0), Vector3(31.0, 0.6, -8.0))
	await _frames(8)
	await _save(prefix, "jobs_pen")
	print("JOBS quests: ", " | ".join(scene.village_jobs.quest_lines()))


# Walks the player from `from` to `to` at `speed` m/s for up to `n` frames.
func _jobs_walk(scene, from: Vector3, to: Vector3, speed: float, n: int, place := true) -> void:
	var at := from
	if place:
		scene.player.position = Vector3(at.x, scene._ground_height(at.x, at.z) + 0.05, at.z)
		scene.notify_teleport()
		await _frames(5)
	for i in n:
		var d := Vector2(to.x - at.x, to.z - at.z)
		if d.length() < 0.05:
			break
		var step := d.normalized() * minf(d.length(), speed / 60.0)
		at += Vector3(step.x, 0.0, step.y)
		scene.player.position = Vector3(at.x, scene._ground_height(at.x, at.z) + 0.05, at.z)
		scene.player.velocity = Vector3.ZERO
		scene.heading_angle = atan2(d.x, d.y)
		if scene.player_visual != null:
			scene.player_visual.rotation = Vector3(0.0, scene.heading_angle, 0.0)
		await process_frame


# Two job-capable villagers standing close together (3–9 m apart).
func _jobs_pair(scene, ids: Array) -> Array:
	var vs: Array = []
	for p in scene.people:
		if str(p.name) in ids:
			vs.append(p)
	var best := [vs[0], vs[1]]
	var best_d := INF
	for i in vs.size():
		for j in range(i + 1, vs.size()):
			var d: float = vs[i].position.distance_to(vs[j].position)
			if d >= 3.0 and d < best_d:
				best_d = d
				best = [vs[i], vs[j]]
	return best


# Mountain views placed from the baked footpath (RealismMountains.trail):
# a mid-slope close-up across the rocks and plants, the path itself, and the
# main summit (looking back over the ridge and out over the valley).
func _mountain_cam(scene, view: String) -> Dictionary:
	var m = scene.mountains
	if m == null or not m.ok or m.trail.is_empty():
		return {}
	var tr: Array = m.trail
	var ground := func(p: Vector3) -> Vector3: return Vector3(p.x, m.height(p.x, p.z), p.z)
	match view:
		"mtn_close":
			var a: Vector3 = tr[int(tr.size() * 0.3)]
			var b: Vector3 = tr[mini(int(tr.size() * 0.3) + 6, tr.size() - 1)]
			var along := (b - a).normalized()
			var side := along.cross(Vector3.UP).normalized()
			var eye: Vector3 = ground.call(a - side * 3.0) + Vector3(0.0, 1.7, 0.0)
			return _safe_cam(scene, eye, ground.call(a + side * 14.0 + along * 10.0) + Vector3(0.0, 0.5, 0.0))
		"mtn_trail":
			var i := int(tr.size() * 0.55)
			var a: Vector3 = tr[i]
			var b: Vector3 = tr[mini(i + 12, tr.size() - 1)]
			return _safe_cam(scene, ground.call(a) + Vector3(0.0, 1.6, 0.0), ground.call(b) + Vector3(0.0, 1.0, 0.0))
		"mtn_summit", "mtn_summit_view":
			var top: Vector3 = m.goals[m.goals.size() - 1] if not m.goals.is_empty() else tr[tr.size() - 1]
			top = ground.call(top)
			if view == "mtn_summit":
				var back: Vector3 = tr[maxi(tr.size() - 25, 0)]
				var dir := (top - back)
				dir.y = 0.0
				dir = dir.normalized()
				return _safe_cam(scene, ground.call(top - dir * 24.0) + Vector3(0.0, 3.0, 0.0), top + Vector3(0.0, 1.0, 0.0))
			return _safe_cam(scene, top + Vector3(0.0, 1.7, 0.0), Vector3(-8.0, 0.0, -25.0))
		"mtn_summit_flag":
			var s = scene.get("summits")
			if s == null or s.points.is_empty():
				return {}
			var p: Vector3 = s.points[0].pos
			return _safe_cam(scene, p + Vector3(3.2, 1.1, 3.2), p + Vector3(0.0, 2.3, 0.0))
		"herb_linh_chi":
			var h = scene.get("herbs")
			if h == null or h.linh_chi.is_empty():
				return {}
			var node: Node3D = h.linh_chi[0].node
			if node == null:
				return {}
			# The cluster's local Y is the cliff's own outward surface normal
			# (Herbs._basis_from_normal); the rock knob sits toward local -Z
			# and the cap cluster (Herbs._build_linh_chi's offsets) fans out
			# over local +Z/+Y from it, so frame from along the normal with a
			# +Z bias toward the caps, looking at the cluster's centre.
			return _safe_cam(scene, node.to_global(Vector3(0.16, 0.5, 0.08)), node.to_global(Vector3(0.0, 0.08, 0.06)))
		"herb_orchid":
			var h2 = scene.get("herbs")
			if h2 == null or h2.lan_rung.is_empty():
				return {}
			var node2: Node3D = h2.lan_rung[1].node
			if node2 == null:
				return {}
			# The clump is built in the world frame with every point kept clear
			# of the heightfield (Herbs._build_lan_rung), so frame the middle
			# of the first spray from out in front of the cliff, a little above.
			var sum := Vector3.ZERO
			var cnt := 0
			for c in node2.get_children():
				if str(c.name).begins_with("Flower"):
					sum += (c as Node3D).global_position
					cnt += 1
			var root3: Vector3 = node2.global_transform.origin
			var target3: Vector3 = sum / float(cnt) if cnt > 0 else root3
			var out_dir: Vector3 = target3 - root3
			out_dir.y = 0.0
			out_dir = out_dir.normalized() if out_dir.length() > 0.001 else Vector3.FORWARD
			var side3: Vector3 = out_dir.cross(Vector3.UP).normalized()
			var look3 := target3.lerp(root3, 0.3)
			return _safe_cam(scene, look3 + out_dir * 0.85 + side3 * 0.35 + Vector3.UP * 0.3, look3)
	return {}


# --- bike=demo (wave 4 Task 1) ------------------------------------------------

const BIKE_ROAD_START := Vector3(-46.6, 0.0, -8.0) # the west village road, riding north (+z)
const BIKE_ROAD_YAW := 0.0


func _bike_cam(scene, view: String) -> Dictionary:
	var b = scene.bike
	var c: Vector3 = b.global_position
	var f: Vector3 = Vector3(sin(b.heading), 0.0, cos(b.heading))
	var l: Vector3 = Vector3(cos(b.heading), 0.0, -sin(b.heading))
	var up := Vector3.UP
	match view:
		"bike_parked":
			return _safe_cam(scene, c - l * 1.9 + f * 1.2 + up * 1.1, c + up * 0.45)
		"bike_side", "bike_side2", "bike_sprint":
			return _safe_cam(scene, c - l * 2.7 + f * 0.1 + up * 0.85, c + up * 0.62)
		"bike_close":
			return _safe_cam(scene, c - l * 1.25 + f * 0.25 + up * 0.62, c + up * 0.5 + f * 0.05)
		"bike_ride":
			return _safe_cam(scene, c - f * 3.0 - l * 0.7 + up * 1.55, c + f * 1.2 + up * 0.75)
		"bike_turn":
			return _safe_cam(scene, c + f * 3.4 - l * 0.9 + up * 0.9, c + up * 0.65)
		"bike_turn_front":
			return _safe_cam(scene, c - f * 3.2 + up * 1.0, c + f * 0.8 + up * 0.7)
		"bike_stop", "bike_back_side":
			return _safe_cam(scene, c + l * 2.4 + f * 0.2 + up * 0.8, c + up * 0.5)
		"bike_stop_front", "bike_back":
			return _safe_cam(scene, c + f * 2.6 + l * 0.5 + up * 0.9, c + up * 0.5)
		"bike_stop_back":
			return _safe_cam(scene, c - f * 2.6 + l * 0.4 + up * 0.9, c + up * 0.5)
		"bike_stop_close":
			return _safe_cam(scene, c + l * 1.1 + f * 0.6 + up * 0.35, c + l * 0.25 + up * 0.15 - f * 0.1)
	return {}


# Travels the camera with the bike for n frames (free_cam is re-pinned each
# frame), then freezes the tree and saves the frame it drew.
func _bike_shot(scene, view: String, n: int, prefix: String, only: String) -> void:
	for i in n:
		scene.free_cam = _bike_cam(scene, view)
		await process_frame
	if only.begins_with("bike_") and not (view in only.split(",")):
		return
	paused = true
	scene.free_cam = _bike_cam(scene, view)
	scene.camera.global_position = scene.free_cam.pos
	scene.camera.look_at(scene.free_cam.look)
	await _frames(2)
	await _save(prefix, view)
	var b = scene.bike
	print("BIKE %s: speed=%.2f crank=%.0f deg wheel=%.0f deg lean=%.1f deg steer=%.1f deg pitch=%.1f deg stand=%.2f feet=[%.3f, %.3f] hands=[%.3f, %.3f] pos=%s" % [view, b.speed, rad_to_deg(b.crank), rad_to_deg(b.wheel_angle), rad_to_deg(b.lean), rad_to_deg(b.steer), rad_to_deg(b.pitch), b.stand, b.modifier.foot_error[0] if b.modifier else -1.0, b.modifier.foot_error[1] if b.modifier else -1.0, b.modifier.hand_error[0] if b.modifier else -1.0, b.modifier.hand_error[1] if b.modifier else -1.0, b.global_position])
	paused = false


# ground=demo (wave 4 Task 1 fix round 2): ground-level close-ups of the
# tyres on the road and the soles on grass, the footpath and a slope.
func _ground_shot(scene, prefix: String, view: String, pos: Vector3, look: Vector3) -> void:
	scene.free_cam = {"pos": pos, "look": look}
	await _frames(30)
	paused = true
	scene.camera.global_position = pos
	scene.camera.look_at(look)
	await _frames(2)
	await _save(prefix, view)
	paused = false


func _ground_demo(scene, prefix: String) -> void:
	scene.combat.invulnerable_until = 1e9
	var b = scene.bike
	var m = scene.mountains
	# the bike rolling on the village road
	var start := Vector3(-46.6, 0.0, -8.0)
	start.y = scene._ground_height(start.x, start.z)
	b.place(start, 0.0)
	scene.player.global_position = start + Vector3(0.6, 0.3, 0.0)
	scene.notify_teleport()
	await _frames(20)
	b.mount()
	await _frames(35)
	b.input_override = {"throttle": 1.0}
	await _frames(90)
	b.input_override = {"throttle": 0.0, "hard": true}
	await _frames(60)
	var c: Vector3 = b.global_position
	await _ground_shot(scene, prefix, "ground_bike", c + Vector3(-0.45, 0.1, 1.9), c + Vector3(0.0, 0.06, 0.45))
	await _ground_shot(scene, prefix, "ground_bike_rear", c + Vector3(-0.45, 0.1, -2.0), c + Vector3(0.0, 0.06, -0.45))
	b.dismount(true)
	await _frames(10)
	var spots := {"ground_grass": Vector3(-30.0, 0.0, 30.0), "ground_road": Vector3(-47.8, 0.0, 0.0), "ground_path": m.trail[60]}
	var slope := Vector3.ZERO
	for k in 4000:
		var x := -8.0 + cos(float(k) * 0.37) * (130.0 + float(k % 60))
		var z := -25.0 + sin(float(k) * 0.37) * (130.0 + float(k % 60))
		if m.in_zone(x, z) and m.mask_at(x, z).a < 0.2 and rad_to_deg(atan(m.slope_at(x, z))) > 15.0 and rad_to_deg(atan(m.slope_at(x, z))) < 22.0:
			slope = Vector3(x, 0.0, z)
			break
	spots["ground_slope"] = slope
	for view in spots:
		var p: Vector3 = spots[view]
		p.y = scene._ground_height(p.x, p.z)
		scene.player.global_position = p + Vector3(0.0, 0.3, 0.0)
		scene.heading_angle = 0.0
		scene.notify_teleport()
		await _frames(60)
		var q: Vector3 = scene.player.global_position
		await _ground_shot(scene, prefix, view, q + Vector3(-1.2, 0.18, 0.5), q + Vector3(0.0, 0.08, 0.0))


# --- feet=demo (feet fix 2026-09-27): close, low views of the soles on the
# drawn ground where they used to sink (GroundCover.gd): standing, then
# frozen mid-stride walking. <prefix>-feet_<spot>_stand / _walk.
func _feet_demo(scene, prefix: String) -> void:
	scene.combat.invulnerable_until = 1e9
	if scene.ground_cover != null:
		scene.ground_cover.finish()
	var stones := Vector3(-102.004, 0.0, 17.214) # a road-stone spot on the west road (VerifyGame's seeded spot)
	# [spot, walk yaw]: the main road (mesh_312, 12 cm under before), the
	# home yard (House_soil), a ground patch (mesh_867), a kerb (the
	# mesh_858 family) and the stones
	var spots := {"road": [Vector3(0.2137, 0.0, -37.7834), 0.0], "yard": [Vector3(-40.9338, 0.0, 9.7487), PI * 0.5], "patch": [Vector3(-0.9908, 0.0, 5.2661), 0.0], "kerb": [Vector3(39.7188, 0.0, -71.9030), PI * 0.5], "stones": [stones, 0.0]}
	for key in spots:
		var p: Vector3 = spots[key][0]
		var yaw: float = spots[key][1]
		scene.player.global_position = Vector3(p.x, scene._ground_height(p.x, p.z) + 0.3, p.z)
		scene.player.velocity = Vector3.ZERO
		scene.heading_angle = yaw
		scene.notify_teleport()
		await _frames(60)
		var q: Vector3 = scene.player.global_position
		var side := Vector3(cos(yaw), 0.0, -sin(yaw)) # the player's right
		await _ground_shot(scene, prefix, "feet_%s_stand" % key, q + side * 1.1 + Vector3(0.0, 0.16, 0.35), q + Vector3(0.0, 0.1, 0.0))
		scene.cam_yaw = yaw
		Input.action_press("move_forward")
		await _frames(22)
		paused = true
		q = scene.player.global_position
		scene.camera.global_position = q + side * 1.1 + Vector3(0.0, 0.16, 0.0)
		scene.camera.look_at(q + Vector3(0.0, 0.1, 0.0))
		await _frames(2)
		await _save(prefix, "feet_%s_walk" % key)
		paused = false
		Input.action_release("move_forward")
		await _frames(10)


func _bike_crank_at(scene, view: String, target: float) -> void:
	for i in 120:
		if absf(wrapf(scene.bike.crank - target, -PI, PI)) < 0.12:
			return
		scene.free_cam = _bike_cam(scene, view)
		await process_frame


func _start_bike(scene, mode: String, prefix: String, only: String) -> void:
	var b = scene.bike
	scene.combat.invulnerable_until = 1e9
	if mode == "footdown":
		await _bike_footdown(scene, prefix, only)
		return
	# parked in the yard first
	scene.player.global_position = b.global_position + Vector3(cos(b.heading), 0.0, -sin(b.heading)) * 1.0 + Vector3(0.0, 0.3, 0.0)
	scene.notify_teleport()
	await _frames(60)
	await _bike_shot(scene, "bike_parked", 5, prefix, only)
	# out on the road
	var start := BIKE_ROAD_START
	start.y = scene._ground_height(start.x, start.z)
	b.place(start, BIKE_ROAD_YAW)
	scene.player.global_position = start + Vector3(cos(BIKE_ROAD_YAW), 0.0, -sin(BIKE_ROAD_YAW)) * 0.6 + Vector3(0.0, 0.3, 0.0)
	scene.cam_yaw = BIKE_ROAD_YAW
	scene.notify_teleport()
	await _frames(30)
	print("BIKE mount: prompt=%s" % scene._prompt())
	scene._interact() # E beside the bike
	b.input_override = {"throttle": 1.0, "steer": 0.0}
	if mode == "sprint":
		b.input_override["sprint"] = true
	await _frames(20)
	await _bike_shot(scene, "bike_ride", 60, prefix, only)
	await _bike_shot(scene, "bike_side", 20, prefix, only)
	await _bike_crank_at(scene, "bike_side", PI * 0.5) # mid-pedal: right crank forward
	await _bike_shot(scene, "bike_side", 0, prefix, only)
	await _bike_shot(scene, "bike_side2", 4, prefix, only)
	await _bike_shot(scene, "bike_close", 20, prefix, only)
	b.input_override = {"throttle": 1.0, "steer": 0.0, "sprint": true}
	await _bike_shot(scene, "bike_sprint", 40, prefix, only)
	b.input_override = {"throttle": 1.0, "steer": -1.0}
	await _bike_shot(scene, "bike_turn", 50, prefix, only)
	await _bike_shot(scene, "bike_turn_front", 12, prefix, only)
	b.input_override = {"throttle": 0.0, "steer": 0.0, "hard": true}
	await _frames(40)
	scene._interact() # E: get off
	await _frames(40)
	print("BIKE end: riding=%s state=%d prompt=%s player=%s bike=%s falls=%d" % [b.riding(), b.state, scene._prompt(), scene.player.global_position, b.global_position, b.fall_count])


# bike=footdown: rides a little up the west village road, stops with Space
# (a foot goes down, the bike tilts onto it), then holds S (the real key)
# to walk the bike back, both feet stepping on the road.
func _bike_footdown(scene, prefix: String, only: String) -> void:
	var b = scene.bike
	var start := BIKE_ROAD_START
	start.y = scene._ground_height(start.x, start.z)
	b.place(start, BIKE_ROAD_YAW)
	scene.player.global_position = start + Vector3(cos(BIKE_ROAD_YAW), 0.0, -sin(BIKE_ROAD_YAW)) * 0.6 + Vector3(0.0, 0.3, 0.0)
	scene.cam_yaw = BIKE_ROAD_YAW
	scene.notify_teleport()
	await _frames(30)
	scene._interact()
	await _frames(40)
	b.input_override = {"throttle": 1.0, "steer": 0.0}
	await _frames(80)
	b.input_override = {"throttle": 0.0, "steer": 0.0, "hard": true}
	await _frames(40)
	b.input_override = {}
	await _bike_shot(scene, "bike_stop", 40, prefix, only)
	var pl: int = 0 if b.foot_side > 0.0 else 1
	var bw: Vector3 = b.modifier.ball_world[pl]
	var gq := PhysicsRayQueryParameters3D.create(bw + Vector3(0.0, 0.5, 0.0), bw - Vector3(0.0, 1.0, 0.0))
	gq.exclude = [scene.player.get_rid()]
	var gh: Dictionary = scene.player.get_world_3d().direct_space_state.intersect_ray(gq)
	print("BIKE foot_down=%.2f side=%.0f tilt=%.1f deg sole-ground=%.3f m (ground %s, hit %s)" % [b.foot_down, b.foot_side, rad_to_deg(b.lean), bw.y - b.SOLE_GROUND - float(gh.get("position", Vector3.ZERO).y), float(gh.get("position", Vector3.ZERO).y), gh.get("collider")])
	await _bike_shot(scene, "bike_stop_front", 2, prefix, only)
	await _bike_shot(scene, "bike_stop_back", 2, prefix, only)
	await _bike_shot(scene, "bike_stop_close", 2, prefix, only)
	Input.action_press("move_back")
	await _bike_shot(scene, "bike_back", 70, prefix, only)
	await _bike_shot(scene, "bike_back_side", 25, prefix, only)
	Input.action_release("move_back")
	await _frames(40)
	print("BIKE after walk: speed=%.2f walk=%.2f foot_down=%.2f" % [b.speed, b.walk, b.foot_down])


# --- race=demo (wave 4 Task 2) ---------------------------------------------------
# Starts each race for real at its start board (E), rides the bike races with
# Races.autopilot (it only sets the bike's input_override), and captures:
# race_downhill_ride (chase, with the RaceHUD) and race_downhill (arches down
# the footpath), race_start / race_start_side (the loop's grid with the 2
# pupils on their bikes during the countdown), race_hud (mid-race, the HUD
# with the timer, gate, record and place), race_pack (beside the NPC riders)
# and race_climb (the climb's cloth markers).

func _race_view(scene, view: String, only: String) -> bool:
	return only == "" or view in only.split(",")


func _race_pin_shot(scene, view: String, pos: Vector3, look: Vector3, prefix: String, only: String) -> void:
	if not _race_view(scene, view, only):
		return
	var cam := _safe_cam(scene, pos, look)
	paused = true
	scene.free_cam = cam
	scene.camera.global_position = cam.pos
	scene.camera.look_at(cam.look)
	await _frames(3)
	await _save(prefix, view)
	paused = false


func _race_chase(scene, frames: int, back: float, side: float, up: float) -> void:
	for i in frames:
		var p: Vector3 = scene.player.global_position
		var h: float = scene.bike.heading if scene.bike.riding_or_mounting() else scene.heading_angle
		var f := Vector3(sin(h), 0.0, cos(h))
		var l := Vector3(cos(h), 0.0, -sin(h))
		scene.free_cam = _safe_cam(scene, p - f * back + l * side + Vector3.UP * up, p + f * 2.5 + Vector3.UP * 0.9)
		await process_frame


func _race_begin(scene, id: String) -> bool:
	var r = scene.races
	var c = r.courses.get(id)
	if c == null:
		return false
	var at: Vector3 = c.board
	var t: Vector3 = r._dir_at(c, r.project(c, at)[0])
	scene.player.global_position = at + t * 1.2 + Vector3(0.0, 0.3, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.notify_teleport()
	await _frames(20)
	print("RACE %s prompt: %s" % [id, scene._prompt()])
	scene._interact() # E at the start board
	return r.racing()


const DOWNHILL_VIEW_GATE := 6

func _start_race(scene, prefix: String, only: String) -> void:
	var r = scene.races
	scene.combat.invulnerable_until = 1e9
	for w in scene.scene_root.find_children("", "WorldEnvironment", true, false):
		w.camera_attributes = null # no depth of field on the far arches
	# 1. Đổ đèo: ride down from the summit through the first arches
	var want_dh := _race_view(scene, "race_downhill", only) or _race_view(scene, "race_downhill_ride", only)
	if want_dh and await _race_begin(scene, "do_deo"):
		var c = r.courses["do_deo"]
		r.autopilot = true # it only rides once the countdown is over
		await _race_chase(scene, 200, 4.2, 0.8, 1.9) # the countdown
		for i in 1800:
			await _race_chase(scene, 1, 4.2, 0.8, 1.9)
			if int(r.run.get("passed", 0)) >= 2 or not r.racing():
				break
		await _race_chase(scene, 25, 4.2, 0.8, 1.9)
		if _race_view(scene, "race_downhill_ride", only):
			paused = true
			await _frames(2)
			await _save(prefix, "race_downhill_ride")
			paused = false
		print("RACE do_deo: state=%s passed=%d t=%.1f speed=%.1f falls=%d fall=%s at=%s" % [r.run.get("state"), int(r.run.get("passed", 0)), float(r.run.get("time", 0.0)), scene.bike.speed, scene.bike.fall_count, scene.bike.last_fall, scene.bike.global_position])
		# the arches down the footpath: from the path behind an arch, looking
		# down the course over it and the next ones
		for k in [DOWNHILL_VIEW_GATE]:
			var g: Dictionary = c.gates[k]
			var eye: Vector3 = r._pos_at(c, float(g.s) - 10.0)
			var side: Vector3 = r._dir_at(c, float(g.s) - 10.0).cross(Vector3.UP)
			await _race_pin_shot(scene, "race_downhill", eye + side * 1.2 + Vector3.UP * 2.3, r._pos_at(c, float(g.s) + 14.0) + Vector3.UP * 0.6, prefix, only)
		r.autopilot = false
		r.cancel("Đã hủy cuộc đua.")
		scene.bike.input_override = {}
		scene.bike.dismount(true)
		await _frames(20)
	# 2. Vòng quanh làng: the grid during the countdown, then mid-race
	var want_loop := _race_view(scene, "race_start", only) or _race_view(scene, "race_start_side", only) or _race_view(scene, "race_hud", only) or _race_view(scene, "race_pack", only)
	if want_loop and await _race_begin(scene, "vong_lang"):
		var c = r.courses["vong_lang"]
		r.autopilot = true
		await _frames(30) # "2"
		var p: Vector3 = c.start
		var f: Vector3 = Vector3(sin(c.yaw), 0.0, cos(c.yaw))
		var l: Vector3 = Vector3(cos(c.yaw), 0.0, -sin(c.yaw))
		await _race_pin_shot(scene, "race_start", p + f * 10.5 - l * 1.4 + Vector3.UP * 2.1, p + Vector3.UP * 0.8, prefix, only)
		await _race_pin_shot(scene, "race_start_side", p - l * 5.5 + f * 1.5 + Vector3.UP * 1.3, p + Vector3.UP * 0.7, prefix, only)
		print("RACE vong_lang grid: riders=%d states=%s feet=%s" % [r.riders.size(), r.riders.map(func(x): return x.bike.state), r.riders.map(func(x): return x.bike.modifier.foot_error if x.bike.modifier != null else [])])
		for i in 60 * 40:
			await _race_chase(scene, 1, 4.6, 0.0, 2.0)
			if not r.racing() or float(r.run.time) > 21.0: # mid-race, lap 1
				break
		if _race_view(scene, "race_hud", only):
			paused = true
			await _frames(2)
			await _save(prefix, "race_hud")
			paused = false
		# beside the nearest NPC rider
		var best = r.riders[0]
		for x in r.riders:
			if x.bike.global_position.distance_to(scene.player.global_position) < best.bike.global_position.distance_to(scene.player.global_position):
				best = x
		var bp: Vector3 = best.bike.global_position
		var bf := Vector3(sin(best.bike.heading), 0.0, cos(best.bike.heading))
		var bl := Vector3(cos(best.bike.heading), 0.0, -sin(best.bike.heading))
		await _race_pin_shot(scene, "race_pack", bp + bf * 3.2 - bl * 2.4 + Vector3.UP * 1.2, bp + Vector3.UP * 0.7, prefix, only)
		print("RACE vong_lang mid: t=%.1f place=%d player_s=%.1f npc=%s speeds=%s feet=%s hands=%s" % [float(r.run.get("time", 0.0)), r.race_place(), r.player_s, r.rider_progress(), r.riders.map(func(x): return snappedf(x.speed, 0.1)), r.riders.map(func(x): return x.bike.modifier.foot_error if x.bike.modifier != null else []), r.riders.map(func(x): return x.bike.modifier.hand_error if x.bike.modifier != null else [])])
		r.autopilot = false
		r.cancel("Đã hủy cuộc đua.")
		scene.bike.input_override = {}
		scene.bike.dismount(true)
		await _frames(20)
	# 3. Leo đỉnh: the cloth markers up the footpath
	if _race_view(scene, "race_climb", only) and r.courses.has("leo_dinh"):
		var c = r.courses["leo_dinh"]
		var g: Dictionary = c.gates[2]
		var s0: float = float(g.s) - 7.0
		var eye: Vector3 = r._pos_at(c, s0)
		var d: Vector3 = r._dir_at(c, s0)
		var side := Vector3(d.z, 0.0, -d.x)
		scene.player.global_position = eye + Vector3(0.0, 0.3, 0.0)
		scene.notify_teleport()
		await _frames(240)
		await _race_pin_shot(scene, "race_climb", eye - d * 2.0 + side * 1.2 + Vector3.UP * 1.7, g.pos + Vector3.UP * 0.8, prefix, only)


func _frames(count: int) -> void:
	for i in count:
		await process_frame


# --- cave=demo (wave 4 Task 4) -------------------------------------------------
# Views of Hang Dơi: the mouth by day, the tunnel with the flashlight off
# (black) and on, the big chamber, a chest opening, looking back out, and
# the other two chests, the compass and the mũ cối.

func _cave_place(scene, p: Vector3, heading: float, settle: int) -> void:
	scene.player.global_position = p + Vector3(0.0, 0.25, 0.0)
	scene.player.velocity = Vector3.ZERO
	scene.heading_angle = heading
	scene.cam_yaw = heading
	scene.cam_pitch = 0.2
	if scene.player_visual != null:
		scene.player_visual.rotation = Vector3(0.0, heading, 0.0)
	scene.free_cam = {}
	scene.notify_teleport()
	await _frames(settle)


func _cave_save(scene, prefix: String, only: String, view: String, cam := {}) -> void:
	if only != "" and only != "all" and not (view in only.split(",")):
		return
	if not cam.is_empty():
		scene.free_cam = cam
		scene.camera.global_position = cam.pos
		scene.camera.look_at(cam.look)
		await _frames(20)
	await _save(prefix, view)
	scene.free_cam = {}


# The jungle round the mouth (CaveJungle.gd): walking in on the side trail
# (the follow camera), a wide view over the forest, the vines and moss on
# the rim close up; jungle_perf times frames with the jungle shown / hidden.
func _cave_jungle_views(scene, prefix: String, only: String) -> void:
	var c = scene.cave
	var j = c.jungle
	if j == null or not j.ok:
		return
	var f: Vector3 = c.fwd
	var r: Vector3 = c.right
	var m: Vector3 = c.mouth
	var tr: Array = c.side_trail
	var wants := func(v: String) -> bool: return only == "" or only == "all" or v in only.split(",")
	if wants.call("cave_trail") or wants.call("jungle_perf"):
		var tp: Vector3 = tr[maxi(tr.size() - 12, 0)]
		var to := (m - tp)
		await _cave_place(scene, tp, atan2(to.x, to.z), 120)
		scene.cam_pitch = 0.12
		await _frames(40)
		await _cave_save(scene, prefix, only, "cave_trail")
	if wants.call("jungle_perf"):
		# the scene paused and the camera pinned at the follow camera's place:
		# every configuration draws exactly the same frame. Configurations
		# alternate; each one's figure is the least of its repeats' medians
		# (the least disturbed by other GPU work on this PC).
		var rid: RID = root.get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(rid, true)
		var cam_pos: Vector3 = scene.camera.global_position
		var cam_look: Vector3 = cam_pos - scene.camera.global_transform.basis.z * 10.0
		scene.free_cam = {"pos": cam_pos, "look": cam_look}
		await _frames(5)
		paused = true
		var groups := ["Mountain canopy jungle", "Jungle tree shadow", "Mountain bamboo jungle", "Jungle shrub", "Jungle elephant", "Jungle fern", "Jungle tuft", "Jungle moss", "Jungle fallen", "Cave vines", "Sương rừng"]
		var configs: Array = ["all", "none"] + groups
		var best := {}
		for rep_i in 4:
			for rd in configs:
				j.root.visible = rd != "none"
				for ch in j.root.get_children():
					if ch is VisualInstance3D:
						ch.visible = rd == "all" or rd == "none" or not str(ch.name).begins_with(rd)
				await _frames(8)
				var samples: Array[float] = []
				for i in 40:
					await process_frame
					samples.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
				samples.sort()
				var med: float = samples[samples.size() / 2]
				var prims := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
				if not best.has(rd) or med < best[rd][0]:
					best[rd] = [med, prims]
		for rd in configs:
			print("JUNGLE PERF %s: gpu %.2f ms, %d primitives" % [rd if rd in ["all", "none"] else "without " + rd, best[rd][0], best[rd][1]])
		paused = false
		for ch in j.root.get_children():
			if ch is VisualInstance3D:
				ch.visible = true
		j.root.visible = true
		scene.free_cam = {}
		await _frames(10)
	var high := m - f * 34.0 - r * 6.0 + Vector3(0, 16.0, 0)
	await _cave_save(scene, prefix, only, "cave_jungle", _safe_cam(scene, high, m + Vector3(0, 3.0, 0)))
	var low := m - f * 12.0 + r * 7.5
	low.y = scene.mountains.height(low.x, low.z) + 1.6
	await _cave_save(scene, prefix, only, "cave_jungle_low", _safe_cam(scene, low, m + Vector3(0, 2.0, 0)))
	await _cave_save(scene, prefix, only, "cave_vines", {"pos": m - f * 3.6 + r * 1.6 + Vector3(0, 2.0, 0), "look": m + f * 0.4 + Vector3(0, 2.6, 0)})
	await _cave_save(scene, prefix, only, "cave_rim_moss", {"pos": m - f * 4.5 + r * 1.2 + Vector3(0, 1.6, 0), "look": m + f * 0.6 - r * 0.8 + Vector3(0, 4.2, 0)})


func _start_cave(scene, _mode: String, prefix: String, only: String) -> void:
	var c = scene.cave
	if c == null:
		print("CAVE capture: no cave")
		return
	scene.combat.invulnerable_until = 1e9
	var f: Vector3 = c.fwd
	var r: Vector3 = c.right
	var into := atan2(f.x, f.z)
	# the mouth by day, the player on the apron by the sign
	await _cave_place(scene, c.apron_point() - f * 1.5 + r * 1.2, into, 240)
	var m: Vector3 = c.mouth
	await _cave_save(scene, prefix, only, "cave_mouth", _safe_cam(scene, m - f * 13.0 + r * 3.5 + Vector3(0, 2.6, 0), m + Vector3(0, 1.8, 0)))
	await _cave_save(scene, prefix, only, "cave_mouth_wide", _safe_cam(scene, m - f * 30.0 - r * 9.0 + Vector3(0, 9.0, 0), m + f * 2.0 + Vector3(0, 3.0, 0)))
	await _cave_save(scene, prefix, only, "cave_mouth_close", {"pos": m - f * 4.2 - r * 1.3 + Vector3(0, 1.45, 0), "look": m + f * 3.0 + Vector3(0, 1.0, 0)})
	await _cave_save(scene, prefix, only, "cave_mouth_side", {"pos": m - f * 3.0 + r * 4.5 + Vector3(0, 1.3, 0), "look": m + f * 0.5 - r * 0.5 + Vector3(0, 1.3, 0)})
	print("CAVE mouth prompt: %s | toast: %s" % [scene._prompt(), scene.toast_label.text])
	await _cave_jungle_views(scene, prefix, only)
	var inside_views := ["cave_dark", "cave_lit", "cave_chamber", "cave_chamber_wide", "chest_closed", "chest_open", "chest_open_after", "cave_out", "helmet", "helmet_side"]
	if only != "" and only != "all" and not Array(only.split(",")).any(func(v): return v in inside_views or v.begins_with("cave_lit") or v.begins_with("treasure_")):
		return
	# the flashlight in hand
	scene.inventory.add("den_pin", 1)
	await _frames(2)
	scene.equip("den_pin", false)
	# inside, torch off: pitch black
	var s_dark := 18.0
	await _cave_place(scene, c.point_at(s_dark, 0.0), atan2(c.tangent_at(s_dark).x, c.tangent_at(s_dark).z), 90)
	c.flashlight_on = false
	await _frames(30)
	await _cave_save(scene, prefix, only, "cave_dark")
	print("CAVE darkness at the camera: %.2f  env ambient %.3f" % [c.darkness, scene.environment_settings.ambient_light_energy])
	c.flashlight_on = true
	await _frames(30)
	await _cave_save(scene, prefix, only, "cave_lit")
	# further in
	for s in [32.0, 44.0]:
		await _cave_place(scene, c.point_at(s, 0.0), atan2(c.tangent_at(s).x, c.tangent_at(s).z), 40)
		await _cave_save(scene, prefix, only, "cave_lit_%d" % int(s))
	# the big chamber
	var s_ch: float = (c.BIG_CHAMBER.x + c.BIG_CHAMBER.y) * 0.5
	await _cave_place(scene, c.point_at(c.BIG_CHAMBER.x - 2.0, 0.0), atan2(c.tangent_at(s_ch).x, c.tangent_at(s_ch).z), 60)
	await _cave_save(scene, prefix, only, "cave_chamber")
	var mid: Vector3 = c.big_chamber_center()
	var t: Vector3 = c.tangent_at(s_ch)
	var rr := Vector3(-t.z, 0.0, t.x)
	await _cave_place(scene, mid + rr * 2.0 - t * 3.0, atan2(t.x, t.z), 40)
	await _cave_save(scene, prefix, only, "cave_chamber_wide", {"pos": mid - t * 8.0 + rr * 5.5 + Vector3(0, 2.4, 0), "look": mid + t * 4.0 + Vector3(0, 1.4, 0)})
	# the chest at the far end
	var cs: Dictionary = c.chest_spot()
	var cp: Vector3 = cs.pos
	var cf: Vector3 = cs.facing
	await _cave_place(scene, cp + cf * 1.3, atan2(-cf.x, -cf.z), 40)
	print("CAVE chest prompt: %s" % scene._prompt())
	await _cave_save(scene, prefix, only, "chest_closed", {"pos": cp + cf * 3.0 - rr * 1.2 + Vector3(0, 1.7, 0), "look": cp + Vector3(0, 0.5, 0)})
	scene._interact()
	await _frames(28)
	await _cave_save(scene, prefix, only, "chest_open", {"pos": cp + cf * 2.6 + Vector3(0, 1.6, 0) - rr * 1.4, "look": cp + Vector3(0, 0.45, 0)})
	await _frames(40)
	await _cave_save(scene, prefix, only, "chest_open_after")
	print("CAVE after chest: coins %d fragment %d toast %s" % [scene.inventory.coins, scene.inventory.count("manh_ban_do"), scene.toast_label.text])
	# looking back out of the cave
	await _cave_place(scene, c.point_at(9.0, 0.0), atan2(-f.x, -f.z), 40)
	await _cave_save(scene, prefix, only, "cave_out")
	# the other two chests, the compass and the helmet
	var tr = scene.treasure
	if tr != null and tr.chests.size() >= 3:
		scene.cave.flashlight_on = false
		scene.equip("tay_khong", false)
		for i in [1, 2]:
			var ch: Dictionary = tr.chests[i]
			var p: Vector3 = ch.pos
			var fc: Vector3 = ch.facing
			await _cave_place(scene, p + fc * 9.0 + Vector3(4, 0, 0), atan2(-fc.x, -fc.z), 240)
			await _cave_save(scene, prefix, only, "treasure_compass_%d" % i)
			await _cave_save(scene, prefix, only, "treasure_chest_%d" % i, _safe_cam(scene, p + fc * 3.2 + Vector3(0.8, 1.3, 0), p + Vector3(0, 0.5, 0)))
			await tr.open_chest(i)
			await _frames(60)
			await _cave_save(scene, prefix, only, "treasure_open_%d" % i, _safe_cam(scene, p + fc * 2.4 + Vector3(0.6, 1.4, 0), p + Vector3(0, 0.45, 0)))
		await _frames(30)
		# the mũ cối: back on open ground by the ridge chest, facing the camera
		var hp: Vector3 = tr.chests[2].pos + tr.chests[2].facing * 2.2
		await _cave_place(scene, hp, atan2(tr.chests[2].facing.x, tr.chests[2].facing.z), 40)
		var pp: Vector3 = scene.player.global_position
		var fw: Vector3 = tr.chests[2].facing
		await _cave_save(scene, prefix, only, "helmet", {"pos": _clear_of_ground(scene, pp + fw * 1.5 + Vector3(0.3, 1.25, 0), pp + Vector3(0, 1.0, 0)), "look": pp + Vector3(0, 1.0, 0)})
		await _cave_save(scene, prefix, only, "helmet_side", {"pos": _clear_of_ground(scene, pp + Vector3(-fw.z, 0, fw.x) * 1.4 + fw * 0.4 + Vector3(0, 1.25, 0), pp + Vector3(0, 1.05, 0)), "look": pp + Vector3(0, 1.05, 0)})

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var prefix := args[0] if args.size() > 0 else "shot"
	var only := args[2] if args.size() > 2 else ""
	var scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/realism"))
	await _frames(20)
	# A tool-equip request for the visual check (3b Task 1): "equip=cung" etc.
	# equip() now refuses tools the player doesn't own (fix round 1), so grant
	# one first — a real inventory item is the honest way to force the pose.
	for a in args:
		if a.begins_with("equip="):
			var tool_id := a.substr(6)
			if scene.inventory != null and tool_id != "tay_khong" and tool_id != "gay":
				scene.inventory.add(tool_id, 1)
			scene.equip(tool_id, false)
	if "night" in args:
		scene._set_time(true)
	elif "day" in args:
		scene._set_time(false)
	for a in args:
		if a.begins_with("at="):
			var hm := a.substr(3).split(":")
			var today: Dictionary = Time.get_date_dict_from_system()
			scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": int(hm[0]), "minute": int(hm[1]) if hm.size() > 1 else 0, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
			scene.clock.preview = -1
			scene.combat.invulnerable_until = 1e9
			if scene.realism != null: # settle the day/night blend at once
				scene.realism.night_blend = 1.0 if scene.clock.is_night() else 0.0
	var env: Environment = scene.environment_settings
	if "nofog" in args: env.fog_enabled = false
	if "novol" in args: env.volumetric_fog_enabled = false
	if "noglow" in args: env.glow_enabled = false
	if "nosdfgi" in args: env.sdfgi_enabled = false
	if "nossil" in args: env.ssil_enabled = false
	if "nodof" in args:
		for w in scene.scene_root.find_children("", "WorldEnvironment", true, false):
			w.camera_attributes = null
	await _frames(40)
	for a in args:
		if a.begins_with("wait="): # extra settle frames before the first view
			scene.combat.invulnerable_until = 1e9 # no stray night enemy tinting the shot red
			await _frames(int(a.substr(5)))
	var farm_mode := ""
	for a in args:
		if a.begins_with("farm=") and scene.farming != null:
			farm_mode = a.substr(5)
			scene.farming.demo(farm_mode)
	if farm_mode != "":
		await _frames(10)
	for a in args:
		if a.begins_with("aff="):
			await _aff_setup(scene, int(a.substr(4)))
	for a in args:
		if a == "jobs=spots": # debug: frame candidate hen spots
			for sp in [[-20.0, -47.0], [-20.0, -66.0], [18.0, 64.0], [2.5, 34.0], [-66.0, 44.0], [-72.0, -18.0], [20.0, -30.0], [-5.0, 70.0], [40.0, 30.0], [55.0, -5.0], [44.0, -34.0], [58.0, 12.0], [-44.0, -50.0]]:
				var q := Vector3(sp[0], 0.0, sp[1])
				q.y = scene._ground_height(q.x, q.z)
				print("SPOT %s ground=%.2f water=%s clear=%s" % [q, q.y, scene.fishing.near_water(q), scene.village_jobs._clear_spot(Vector2(q.x, q.z))])
				scene.player.position = q + Vector3(0.0, 0.3, 0.0)
				scene.notify_teleport()
				scene.free_cam = _safe_cam(scene, q + Vector3(6.0, 5.0, 6.0), q)
				await _frames(40)
				await _save(prefix, "spot_%d_%d" % [int(sp[0]), int(sp[1])])
			quit()
			return
		if a == "jobs=demo":
			await _jobs_demo(scene, prefix)
			quit()
			return
	var fish_mode := ""
	for a in args:
		if a.begins_with("fish="):
			fish_mode = a.substr(5)
	if fish_mode != "":
		await _start_fishing(scene, fish_mode)
	for a in args:
		if a == "ghost=demo": # combat feedback fix 2026-09-27: hit flash, dissolve, flight HUD, portraits
			await _start_ghost(scene, prefix, only, "ghostonly" in args)
			quit()
			return
	for a in args:
		if a.begins_with("wolf="): # wave 4 Task 5: the night pack (pack) / Sói đầu đàn (alpha)
			await _start_wolves(scene, a.substr(5), prefix, only)
			quit()
			return
	for a in args:
		if a.begins_with("cave="): # wave 4 Task 4: Hang Dơi, the flashlight, the chests
			await _start_cave(scene, a.substr(5), prefix, only)
			quit()
			return
	for a in args:
		if a == "ground=demo":
			await _ground_demo(scene, prefix)
			quit()
			return
		if a == "feet=demo": # feet fix 2026-09-27: soles on roads, yards, patches, kerbs and road stones
			await _feet_demo(scene, prefix)
			quit()
			return
		if a.begins_with("bike="):
			await _start_bike(scene, a.substr(5), prefix, only)
			quit()
			return
	for a in args:
		if a == "manor=demo": # bridges/manor fix: the arch bridge and Dinh thự hoang
			await _start_manor(scene, prefix, only)
			quit()
			return
	for a in args:
		if a == "veh=demo": # vehicles fix: the procedural 1991 traffic (see _start_veh)
			await _start_veh(scene, prefix, only)
			quit()
			return
	for a in args:
		if a.begins_with("race="):
			await _start_race(scene, prefix, only)
			quit()
			return
	for a in args:
		if a.begins_with("bow="):
			await _start_bow(scene, a.substr(4), prefix)
			quit()
			return
	for a in args:
		if a == "grip=demo": # held-tool grip + carry pose fix (2026-09-27)
			await _start_grip(scene, prefix)
			quit()
			return
	for a in args:
		if a == "rat=demo": # rat hunt fix: the basket in hand, scurrying rats, a slam, a caught rat
			await _start_rats(scene, prefix, only)
			quit()
			return
	# HUD states for the wave 4 HUD captures: hud=journal opens the Sổ tay,
	# shop=N opens Shops.DEFS[N]'s panel.
	for a in args:
		if a == "hud=journal" and scene.get_node_or_null("HUD") != null:
			scene.get_node("HUD").open_journal()
		if a.begins_with("shop="):
			scene.shops_open(int(a.substr(5)))
	if only != "" and ("classroom" in only.split(",") or "lesson" in only.split(",")):
		await _school_pin(scene)
	for view in VIEWS:
		if only != "" and not (view in only.split(",")):
			continue
		var v: Array = VIEWS[view]
		if view == "lesson":
			await _school_lesson(scene)
			scene.free_cam = {}
		elif view in FARM_DYNAMIC:
			if farm_mode == "":
				continue
			scene.free_cam = await _farm_water(scene)
		elif view in DYNAMIC:
			if fish_mode == "":
				continue
			scene.free_cam = _fishing_cam(scene, view)
		elif (view.begins_with("mtn_") or view.begins_with("herb_")) and v.is_empty():
			scene.free_cam = _mountain_cam(scene, view)
			if scene.free_cam.is_empty():
				continue
		elif view.begins_with("npc_") and v.is_empty():
			scene.player.position = Vector3(-120.0, 1.0, 70.0) # out of the shot
			scene.notify_teleport()
			scene.free_cam = _npc_cam(scene, view)
			# nobody on the road this minute: on a minute or two (at= only)
			var tries := 0
			while scene.free_cam.is_empty() and view in ["npc_morning", "npc_evening", "npc_cyclists", "npc_close"] and tries < 20 and scene.clock.override_unix > 0.0:
				scene.clock.override_unix += 120.0
				await _frames(6)
				scene.free_cam = _npc_cam(scene, view)
				tries += 1
			if scene.free_cam.is_empty():
				continue
			await _frames(40)
			scene.free_cam = _npc_cam(scene, view) # where they have walked to now
			if scene.free_cam.is_empty():
				continue
			await _frames(3)
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/realism/%s-%s.png" % [prefix, view]))
			print("CAPTURED ", view, " fps=", Engine.get_frames_per_second())
			continue
		elif view.begins_with("npc_"):
			scene.player.position = Vector3(-120.0, 1.0, 70.0)
			scene.notify_teleport()
			scene.free_cam = {"pos": v[0], "look": v[1]}
		elif view == "shop_customer":

			var clerk: Node3D = scene.shop_clerks[2]
			var home: Vector3 = scene.shop_clerk_homes[2]
			scene.player.position = Vector3(home.x - 0.6, 0.3, home.z + 2.3)
			scene.player.velocity = Vector3.ZERO
			scene.heading_angle = atan2(home.x - scene.player.position.x, home.z - scene.player.position.z)
			scene.notify_teleport()
			await _frames(60)
			print("SHOP clerk yaw=%.2f toward player=%.2f" % [clerk.rotation.y, atan2(scene.player.position.x - clerk.position.x, scene.player.position.z - clerk.position.z)])
			scene.free_cam = {"pos": scene.player.position + Vector3(-0.9, 1.3, 1.6), "look": clerk.position + Vector3(0.0, 1.0, 0.0)}
		elif v.is_empty():
			scene.free_cam = {}
		else:
			scene.free_cam = {"pos": v[0], "look": v[1]}
		scene.notify_teleport()
		await _frames(45)
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var path := ProjectSettings.globalize_path("res://artifacts/realism/%s-%s.png" % [prefix, view])
		image.save_png(path)
		print("CAPTURED ", path, " fps=", Engine.get_frames_per_second())
	quit()


# --- wolf=pack|alpha (wave 4 Task 5) -----------------------------------------
# pack: night on the first den's slope, the pack circling the player (follow
# camera, a wide low view and a close one on a wolf's paws). alpha: Hang
# Dơi's big chamber with the flashlight on and Sói đầu đàn in its beam.

# A capture camera pulled in front of anything solid (trees, rock) between
# it and what it looks at.
func _wolf_cam(scene, pos: Vector3, look: Vector3) -> Dictionary:
	var cam := _safe_cam(scene, pos, look)
	var q := PhysicsRayQueryParameters3D.create(look, cam.pos)
	q.exclude = [scene.player.get_rid()]
	var hit: Dictionary = scene.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		cam.pos = hit.position + (look - cam.pos).normalized() * 0.4
	return cam


func _wolf_hunt(scene, wp, p: Dictionary, frames: int) -> void:
	for i in frames:
		scene.stats.hp = scene.stats.max_hp()
		await process_frame


func _start_wolves(scene, mode: String, prefix: String, only: String) -> void:
	var wp = scene.wolf_pack
	if wp == null or wp.dens.is_empty():
		print("WOLF capture: no dens")
		return
	scene.combat.invulnerable_until = 1e12
	if mode == "alpha":
		var c = scene.cave
		scene.inventory.add("den_pin", 1)
		await _frames(2)
		scene.equip("den_pin", false)
		var s0: float = c.BIG_CHAMBER.x - 5.0
		var t: Vector3 = c.tangent_at(s0)
		await _cave_place(scene, c.point_at(s0, 0.0), atan2(t.x, t.z), 120)
		c.flashlight_on = true
		for i in 240:
			await process_frame
			if wp.alpha != null and is_instance_valid(wp.alpha):
				break
		var a = wp.alpha
		if a == null:
			print("WOLF capture: no alpha")
			return
		# let it notice and come on; freeze the shot while it stalks in, 3.5-6 m off
		for i in 600:
			await process_frame
			scene.heading_angle = atan2(a.global_position.x - scene.player.global_position.x, a.global_position.z - scene.player.global_position.z)
			scene.cam_yaw = scene.heading_angle
			var dd: float = a.global_position.distance_to(scene.player.global_position)
			if a.role in ["stalk", "withdraw"] and dd < 6.5 and dd > 3.5 and a.noticed:
				break
		paused = true
		print("WOLF alpha role=%s pos=%s dist=%.1f moves=%s" % [a.role, a.global_position, a.global_position.distance_to(scene.player.global_position), a.moves])
		await _cave_save(scene, prefix, only, "wolf_alpha")
		var pp: Vector3 = scene.player.global_position
		var ap: Vector3 = a.global_position
		var side := (ap - pp).cross(Vector3.UP).normalized()
		await _cave_save(scene, prefix, only, "wolf_alpha_side", {"pos": pp + side * 1.2 + Vector3(0, 1.5, 0) - (ap - pp).normalized() * 0.6, "look": ap + Vector3(0, 0.8, 0)})
		paused = false
		# too close: it gives ground facing the player, its walk played backwards
		a.cooldowns["leap"] = 9.0
		a.cooldowns["combo"] = 9.0
		var ap_now: Vector3 = a.global_position
		var toward: Vector3 = scene.player.global_position - ap_now
		toward.y = 0.0
		scene.player.global_position = ap_now + toward.normalized() * 1.5 + Vector3(0, 0.2, 0)
		scene.notify_teleport()
		var rate := 0.0
		for i in 240:
			await process_frame
			for an in scene.realism.fauna.animals:
				if an.node == a.body and an.player != null:
					rate = an.player.speed_scale
			if a.role == "stalk" and rate < 0.0:
				break
		print("WOLF alpha backing off: role=%s speed_scale=%.2f dist=%.2f" % [a.role, rate, a.global_position.distance_to(scene.player.global_position)])
		paused = true
		pp = scene.player.global_position
		ap = a.global_position
		side = (ap - pp).cross(Vector3.UP).normalized()
		await _cave_save(scene, prefix, only, "wolf_alpha_back", {"pos": (pp + ap) * 0.5 + side * 3.2 + Vector3(0, 1.2, 0), "look": (pp + ap) * 0.5 + Vector3(0, 0.6, 0)})
		paused = false
		# the leap slam, mid-air
		a.cooldowns["combo"] = 5.0
		a.cooldowns["leap"] = 0.0
		for i in 300:
			await process_frame
			if a.role == "leap" and a.lunge_phase == 1 and a.role_time > 0.25:
				break
		paused = true
		pp = scene.player.global_position
		ap = a.global_position
		side = (ap - pp).cross(Vector3.UP).normalized()
		await _cave_save(scene, prefix, only, "wolf_alpha_leap", {"pos": pp + side * 2.5 - (ap - pp).normalized() * 2.0 + Vector3(0, 1.4, 0), "look": (pp + ap) * 0.5 + Vector3(0, 0.9, 0)})
		paused = false
		return
	var p: Dictionary = wp.packs[0]
	var den: Vector3 = p.den
	var away := Vector3(den.x - wp.dens[1].x, 0.0, den.z - wp.dens[1].z).normalized()
	var at := den + away * 12.0
	await _bow_place(scene, at.x, at.z, atan2(-away.x, -away.z))
	scene.notify_teleport()
	scene._set_time(true)
	if scene.realism != null:
		scene.realism.night_blend = 1.0
	await _frames(240)
	if p.state == "none":
		wp.spawn_pack(p)
	for i in 600:
		await process_frame
		if p.state == "hunt" and i > 200:
			break
	await _wolf_hunt(scene, wp, p, 120)
	print("WOLF pack state=%s wolves=%d roles=%s" % [p.state, wp.alive(p).size(), str(wp.alive(p).map(func(w): return w.role))])
	await _save(prefix, "wolves_follow")
	var pp: Vector3 = scene.player.global_position
	var h: float = scene.heading_angle
	var fwd := Vector3(sin(h), 0.0, cos(h))
	var right := fwd.cross(Vector3.UP).normalized()
	paused = true
	await _cave_save(scene, prefix, only, "wolves_wide", _wolf_cam(scene, pp - fwd * 5.5 + right * 3.0 + Vector3(0, 2.6, 0), pp + Vector3(0, 0.3, 0)))
	var w0 = null
	for w in wp.alive(p):
		if w0 == null or w.global_position.distance_to(pp) < w0.global_position.distance_to(pp):
			w0 = w
	if w0 != null:
		var wpos: Vector3 = w0.global_position
		var wf := Vector3(sin(w0.rotation.y), 0.0, cos(w0.rotation.y))
		var wr := wf.cross(Vector3.UP).normalized()
		await _cave_save(scene, prefix, only, "wolves_close", _wolf_cam(scene, wpos + wr * 2.6 + wf * 0.8 + Vector3(0, 0.7, 0), wpos + Vector3(0, 0.45, 0)))
		# how the pack reads from 17 m, at a child's eye height
		var back_dir := Vector3(pp.x - wpos.x, 0.0, pp.z - wpos.z).normalized()
		await _cave_save(scene, prefix, only, "wolves_far", _wolf_cam(scene, wpos + back_dir * 17.0 + Vector3(0, 1.4, 0), wpos + Vector3(0, 0.4, 0)))
	paused = false
	# a lunge in progress
	for i in 600:
		await process_frame
		scene.stats.hp = scene.stats.max_hp()
		var lunging := false
		for w in wp.alive(p):
			if w.role == "lunge" and w.lunge_phase == 1:
				lunging = true
		if lunging:
			break
	paused = true
	pp = scene.player.global_position
	await _cave_save(scene, prefix, only, "wolves_lunge", _wolf_cam(scene, pp - fwd * 7.0 - right * 4.0 + Vector3(0, 3.0, 0), pp + Vector3(0, 0.4, 0)))
	paused = false


# --- veh=demo (vehicles fix, 2026-09-27) ------------------------------------------
# The procedural traffic (game/life/Vehicles.gd), frozen where placed:
# veh_road (the town road past Nhà em: two UAZ), veh_street (a Super Cub
# past the shops), veh_bus,
# veh_bus_side, veh_truck, veh_jeep, veh_sedan, veh_moto, veh_moto_side,
# veh_rear (tail lamps, plate), veh_night (run with "night": headlights),
# and veh_stop (live: the jeep brakes for the player standing in its lane).
# Usage: ... CaptureViews.gd -- veh day [views] veh=demo --fresh

const VEH_VIEWS := ["veh_road", "veh_street", "veh_bus", "veh_bus_side", "veh_truck", "veh_jeep", "veh_sedan", "veh_moto", "veh_moto_side", "veh_rear", "veh_night", "veh_moto_stop_side", "veh_moto_stop_front", "veh_moto_ride_side", "veh_moto_ride_front", "veh_stop"]


func _veh_at(vs, i: int, x: float, z: float) -> void:
	var ln: Dictionary = vs.fleet[i].lane
	vs.place(i, preload("res://game/life/vehicles/VehicleRules.gd").nearest_s(ln.path, ln.cum, Vector2(x, z)))


# Camera around vehicle i: `a` metres ahead of its centre, `b` to its left, `h` up.
func _veh_cam(vs, i: int, a: float, b: float, h: float, look_up := 0.9) -> Dictionary:
	var fp: Dictionary = vs.footprint(i)
	var v: Dictionary = vs.fleet[i]
	var fwd := Vector3(sin(fp.yaw), 0.0, cos(fp.yaw))
	var left := Vector3(cos(fp.yaw), 0.0, -sin(fp.yaw))
	var c := Vector3(fp.centre.x, float(v.y), fp.centre.y)
	return {"pos": c + fwd * a + left * b + Vector3(0.0, h, 0.0), "look": c + Vector3(0.0, look_up, 0.0)}


func _veh_shot(scene, prefix: String, view: String, cam: Dictionary) -> void:
	scene.free_cam = _safe_cam(scene, cam.pos, cam.look)
	scene.notify_teleport()
	await _frames(40)
	await _save(prefix, view)


func _start_veh(scene, prefix: String, only: String) -> void:
	var vs = scene.vehicles
	if vs == null:
		print("VEH: no Vehicles node")
		return
	var want := func(v: String) -> bool: return only == "" or v in only.split(",")
	scene.combat.invulnerable_until = 1e9
	# the player out of the way (the yard of Nhà em)
	scene.player.global_position = Vector3(-38.0, scene._ground_height(-38.0, 6.0) + 0.3, 6.0)
	scene.notify_teleport()
	vs.hold = true
	# parked for the portraits: each on its own lane, away from the others
	_veh_at(vs, 0, -76.0, -38.8) # coach, town top road
	_veh_at(vs, 1, -103.6, 10.0) # lorry, town west road
	_veh_at(vs, 2, -76.0, 54.8) # Volga, town bottom road
	_veh_at(vs, 3, -51.7, 2.0) # UAZ southbound past Nhà em
	_veh_at(vs, 4, -48.7, 14.0) # UAZ 2 northbound
	_veh_at(vs, 5, -20.0, 57.6) # Cub eastbound on the bottom road
	_veh_at(vs, 6, -24.0, 22.3) # Cub westbound past the shops
	_veh_at(vs, 7, -103.6, -20.0)
	await _frames(20)
	if want.call("veh_road"):
		await _veh_shot(scene, prefix, "veh_road", {"pos": Vector3(-46.2, 1.7, -9.0), "look": Vector3(-50.5, 1.0, 6.0)})
	if want.call("veh_street"):
		await _veh_shot(scene, prefix, "veh_street", {"pos": Vector3(-13.0, 1.6, 26.6), "look": Vector3(-26.0, 1.0, 22.6)})
	if want.call("veh_bus"):
		await _veh_shot(scene, prefix, "veh_bus", _veh_cam(vs, 0, 9.0, 4.5, 1.8, 1.6))
	if want.call("veh_bus_side"):
		await _veh_shot(scene, prefix, "veh_bus_side", _veh_cam(vs, 0, -1.0, 8.0, 2.4, 1.8))
	if want.call("veh_truck"):
		await _veh_shot(scene, prefix, "veh_truck", _veh_cam(vs, 1, 7.0, -4.0, 1.9, 1.4))
	if want.call("veh_jeep"):
		await _veh_shot(scene, prefix, "veh_jeep", _veh_cam(vs, 3, 5.0, 3.0, 1.5, 1.0))
	if want.call("veh_sedan"):
		await _veh_shot(scene, prefix, "veh_sedan", _veh_cam(vs, 2, 5.0, -3.5, 1.4, 0.8))
	if want.call("veh_moto"):
		await _veh_shot(scene, prefix, "veh_moto", _veh_cam(vs, 5, 2.4, 1.6, 1.2, 0.8))
	if want.call("veh_moto_side"):
		await _veh_shot(scene, prefix, "veh_moto_side", _veh_cam(vs, 6, 0.2, 2.8, 1.0, 0.75))
	if want.call("veh_rear"):
		await _veh_shot(scene, prefix, "veh_rear", _veh_cam(vs, 2, -5.0, 2.0, 1.3, 0.8))
	if want.call("veh_night"):
		if scene.realism != null:
			scene.realism.night_blend = 1.0
		await _veh_shot(scene, prefix, "veh_night", _veh_cam(vs, 4, 12.0, -2.0, 1.6, 0.6))
	# Super Cub close-ups: stopped (foot down) and riding, front and side
	if want.call("veh_moto_stop_side") or want.call("veh_moto_stop_front"):
		for f in 40: # let the foot come down (the rider pose runs per frame)
			await process_frame
		if want.call("veh_moto_stop_side"):
			await _veh_shot(scene, prefix, "veh_moto_stop_side", _veh_cam(vs, 5, 0.1, 2.6, 0.9, 0.7))
		if want.call("veh_moto_stop_front"):
			await _veh_shot(scene, prefix, "veh_moto_stop_front", _veh_cam(vs, 5, 3.0, 0.8, 1.0, 0.75))
	if want.call("veh_moto_ride_side") or want.call("veh_moto_ride_front"):
		vs.hold = false
		_veh_at(vs, 5, -40.0, 57.6)
		vs.fleet[5].v = 7.0
		for f in 90:
			await process_frame
		vs.hold = true
		if want.call("veh_moto_ride_side"):
			await _veh_shot(scene, prefix, "veh_moto_ride_side", _veh_cam(vs, 5, 0.1, 2.6, 0.9, 0.7))
		if want.call("veh_moto_ride_front"):
			await _veh_shot(scene, prefix, "veh_moto_ride_front", _veh_cam(vs, 5, 3.0, 0.8, 1.0, 0.75))
	if want.call("veh_stop"):
		# live: the UAZ drives at a player standing in its lane, stops, honks, waits
		vs.hold = false
		_veh_at(vs, 3, -51.7, -30.0)
		var stand: Vector3 = vs.lane_point(3, 16.0)
		scene.player.global_position = stand + Vector3(0.0, 0.3, 0.0)
		scene.notify_teleport()
		scene.free_cam = {"pos": stand + Vector3(4.5, 2.2, -3.0), "look": stand + Vector3(0.0, 0.8, -6.0)}
		for f in 300:
			await process_frame
		print("VEH stop: v=%.2f free=%.2f blocked=%.1f honks=%d" % [vs.fleet[3].v, vs.fleet[3].free, vs.fleet[3].blocked_for, vs.fleet[3].honks])
		await _save(prefix, "veh_stop")
	print("VEH perf: fps=%s draw_calls=%d prims=%d" % [Engine.get_frames_per_second(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])


# --- rat=demo (rat hunt fix, 2026-09-27) ----------------------------------------------
# "Cầm rổ bắt chuột": the player holding the rổ (rat_hold, rat_hold_side),
# rats scurrying on the plank yard (rat_scurry), a slam mid-swing (rat_slam)
# and a rat trapped under the upside-down basket (rat_caught).

func _rat_shot(scene, prefix: String, only: String, view: String, pos: Vector3, look: Vector3) -> void:
	if only != "" and only != "all" and not (view in only.split(",")):
		return
	scene.free_cam = _safe_cam(scene, pos, look)
	scene.camera.global_position = scene.free_cam.pos
	scene.camera.look_at(look)
	await _frames(2)
	await _save(prefix, view)


func _rat_face(scene, at: Vector2, yaw: float) -> void:
	var y: float = scene.rat_hunt.surface_y(at.x, at.y)
	scene.player.global_position = Vector3(at.x, y + 0.05, at.y)
	scene.player.velocity = Vector3.ZERO
	scene.heading_angle = yaw
	scene.cam_yaw = yaw
	if scene.player_visual != null:
		scene.player_visual.rotation = Vector3(0.0, yaw, 0.0)
	scene.notify_teleport()


func _start_rats(scene, prefix: String, only: String) -> void:
	var rh = scene.rat_hunt
	scene.combat.invulnerable_until = 1e12
	scene._set_time(false)
	_rat_face(scene, Vector2(14.6, -16.6), PI / 2.0)
	await _frames(20)
	var st := {}
	for s in scene.stations:
		if s.id == "rats":
			st = s
	scene._begin_activity(st)
	await _frames(40)
	var p: Vector3 = scene.player.global_position
	var h: float = scene.heading_angle
	var fwd := Vector3(sin(h), 0.0, cos(h))
	var right := Vector3.UP.cross(fwd).normalized() * -1.0 # the player's right
	await _rat_shot(scene, prefix, only, "rat_hold", p + fwd * 2.0 + right * 1.2 + Vector3(0.0, 1.1, 0.0), p + Vector3(0.0, 0.6, 0.0) + right * 0.2)
	await _rat_shot(scene, prefix, only, "rat_hold_side", p + right * 1.8 + fwd * 0.3 + Vector3(0.0, 0.8, 0.0), p + Vector3(0.0, 0.55, 0.0))
	# scurrying: the player walks out onto the planks and the rats run off
	var yard := Vector3(19.0, 0.0, -16.5)
	for r in rh.rats:
		rh._scare(r, Vector2(p.x, p.z))
	await _frames(9)
	await _rat_shot(scene, prefix, only, "rat_scurry", Vector3(22.5, 0.9, -12.8), Vector3(17.5, 0.1, -17.5))
	await _frames(4)
	await _rat_shot(scene, prefix, only, "rat_scurry_low", Vector3(22.8, 0.35, -19.4), Vector3(17.0, 0.05, -14.5))
	scene.free_cam = {}
	# a calm rat, the player 1.2 m behind it facing it
	await _frames(400) # everyone out of the burrows again
	for r in rh.rats:
		r.state = "idle"
		r.timer = 30.0
	var rat = rh.rats[0]
	var centre := Vector2(19.0, -16.0)
	for r in rh.rats:
		if r.pos.distance_to(centre) < rat.pos.distance_to(centre):
			rat = r
	var dir: Vector2 = (rat.pos - centre).normalized() if rat.pos.distance_to(centre) > 0.3 else Vector2(sin(0.6), cos(0.6))
	_rat_face(scene, rat.pos - dir * 1.6, atan2(dir.x, dir.y))
	await _frames(20)
	rat.state = "idle"
	rat.timer = 30.0
	p = scene.player.global_position
	h = scene.heading_angle
	fwd = Vector3(sin(h), 0.0, cos(h))
	right = Vector3.UP.cross(fwd).normalized() * -1.0
	var side := right if Vector2(p.x + right.x * 2.0, p.z + right.z * 2.0).distance_to(centre) < Vector2(p.x - right.x * 2.0, p.z - right.z * 2.0).distance_to(centre) else -right
	rh.press()
	var steps := [0.3]
	if "slamseq" in OS.get_cmdline_user_args():
		steps = [0.06, 0.14, 0.22, 0.3, 0.38, 0.44]
	for ts in steps:
		while rh.slam.get("phase", "") == "slam" and float(rh.slam.get("t", 0.0)) < ts:
			await physics_frame
		var dbg_ap: AnimationPlayer = scene.player_rig.get("realism", {}).get("anim")
		print("RAT slam t=%.2f clip=%s pose=%s speed=%.2f" % [float(rh.slam.get("t", 0.0)), dbg_ap.current_animation if dbg_ap != null else "?", rh.pose_anim(false), dbg_ap.speed_scale if dbg_ap != null else 0.0])
		await _rat_shot(scene, prefix, only, "rat_slam" if steps.size() == 1 else "rat_slam_%02d" % int(ts * 100.0), p + side * 2.4 + fwd * 0.8 + Vector3(0.0, 1.0, 0.0), p + fwd * 0.5 + Vector3(0.0, 0.7, 0.0))
	while rh.slam.get("phase", "") == "slam":
		await physics_frame
	for i in 25:
		await physics_frame
	print("RAT slam result: ", rh.last_result, " phase ", rh.slam.get("phase", ""))
	var at: Vector3 = rh.basket_world.global_position
	if rh.slam.get("rat") != null:
		print("RAT trapped rat at %s, basket origin %s, basket up %s" % [rh.slam.rat.node.global_position, at, rh.basket_world.global_basis.y])
	paused = true
	await _rat_shot(scene, prefix, only, "rat_caught", at + side * 0.9 + fwd * 0.7 + Vector3(0.0, 0.5, 0.0), at + Vector3(0.0, 0.05, 0.0))
	await _rat_shot(scene, prefix, only, "rat_caught_wide", p + side * 2.6 + fwd * 1.8 + Vector3(0.0, 1.4, 0.0), (p + at) * 0.5 + Vector3(0.0, 0.3, 0.0))
	paused = false
	await _frames(120)
	print("RAT score ", rh.score)


# --- ghost=demo (combat feedback fix 2026-09-27) -------------------------------
# <prefix>-ghost_close_front / <prefix>-ghost_close_34: a still portrait of
# the Ma đêm's face and hair, straight-on and from a 3/4 angle, before any
# combat FX. <prefix>-ghost_flash: the same ghost frozen mid hit-flash with
# its HP bar; <prefix>-ghost_dissolve: half-way through its death dissolve.
# <prefix>-ghost_wisp: a close portrait of a manor Hồn ma (the will-o'-the-
# wisp haunting nhà hoang, from Enemies.manor_wisp_points/spawn_manor_wisps).
# <prefix>-ghost_boss: the Oan hồn dinh thự boss. <prefix>-ghost_flight_hud:
# the follow camera and stamina HUD after 15 s of level-1 hovering with
# Shift held (skipped when "ghostonly" is passed). Pass a view list as the
# 3rd arg to capture only some of these (matches the "only" convention used
# by cave=/bike=/wolf=).
func _ghost_want(only: String, view: String) -> bool:
	# "x" is the day/night/x time-slot placeholder (see the usage header),
	# which lands in this 3rd cmdline slot in the documented `ghost night x
	# ghost=demo ...` invocation; treat it like "" / "all" rather than a
	# (non-matching) view filter.
	return only == "" or only == "all" or only == "x" or view in only.split(",")


func _ghost_cam(scene, g) -> void:
	var p: Vector3 = scene.player.global_position
	var gp: Vector3 = g.global_position
	var mid := (p + gp) * 0.5
	var side := (gp - p).cross(Vector3.UP).normalized()
	await _pin(scene, mid + side * 3.2 + Vector3(0.0, 1.5, 0.0) - (gp - p).normalized() * 0.8, gp + Vector3(0.0, 1.0, 0.0))


# Portrait camera: `head` is the exact world landmark (face/orb centre,
# found via visual.to_global so it tracks the mesh's own local origin and
# any boss scale), `dir` is the unit direction from the subject to the
# camera, `dist` the standoff.
func _ghost_portrait_cam(scene, head: Vector3, dir: Vector3, dist: float) -> void:
	await _pin(scene, head + dir * dist, head)


func _start_ghost_portraits(scene, prefix: String, g, only: String) -> void:
	if not (_ghost_want(only, "ghost_close_front") or _ghost_want(only, "ghost_close_34")):
		return
	var p: Vector3 = scene.player.global_position
	var gp: Vector3 = g.global_position
	var to_player: Vector3 = p - gp
	to_player.y = 0.0
	var cam_front: Vector3 = to_player.normalized() # the player (and camera) stand in front of the ghost
	g.rotation.y = atan2(cam_front.x, cam_front.z) # the ghost's local +Z (front) points at the camera
	await _frames(6) # let the wraith shader's sway settle into the new pose
	var head: Vector3 = g.visual.to_global(GhostVisualScript.HEAD)
	var look: Vector3 = head + Vector3(0.0, -0.22, 0.0) # a bit below eye level: head + shoulders in frame
	if _ghost_want(only, "ghost_close_front"):
		await _pin(scene, look + cam_front * 1.7, look)
		await _save(prefix, "ghost_close_front")
		paused = false
	if _ghost_want(only, "ghost_close_34"):
		var ang := deg_to_rad(35.0)
		var side: Vector3 = cam_front.cross(Vector3.UP).normalized()
		var cam_34: Vector3 = (cam_front * cos(ang) + side * sin(ang)).normalized()
		await _pin(scene, look + cam_34 * 1.8, look)
		await _save(prefix, "ghost_close_34")
		paused = false


func _start_ghost_wisp(scene, prefix: String) -> void:
	var pts: Array = scene.enemies.manor_wisp_points()
	var pt: Vector3 = pts[0]
	var ground: float = scene._ground_height(pt.x, pt.z, pt.y + 1.0)
	scene.player.position = Vector3(pt.x, maxf(pt.y, ground) + 0.3, pt.z - 2.4)
	scene.notify_teleport()
	scene.combat.invulnerable_until = 1e9
	var w = null
	for i in 6: # Enemies._process ticks the manor wisp slots once a second
		await _frames(int(Engine.physics_ticks_per_second) * 1.1)
		for e in scene.enemies.wisps():
			if e.global_position.distance_to(pt) < 2.0:
				w = e
				break
		if w != null:
			break
	if w == null:
		print("GHOST wisp: none spawned near ", pt)
		return
	w.rotation.y = 0.0 # forward is local +Z, matching the camera side below
	scene.player.position = pt + Vector3(0.0, 60.0, 0.0) # tucked away: it already did its job (the spawn trigger)
	scene.notify_teleport()
	await _frames(6)
	var head: Vector3 = w.visual.to_global(Vector3(0.0, 0.35, 0.0))
	await _ghost_portrait_cam(scene, head, Vector3(0.0, 0.0, 1.0), 1.3)
	await _save(prefix, "ghost_wisp")
	paused = false


func _start_ghost_boss(scene, prefix: String) -> void:
	var manor: Vector3 = scene.enemies.MANOR
	# The boss is `fly: true` (EnemyTypes "boss"): Enemy._apply_motion lerps
	# it toward _ground_y(x,z) + cfg.hover every physics tick, and its
	# floor_ref is never set (default 0.0, i.e. the ground floor), so its
	# real resting height is near ground level, well below MANOR.y (17.4,
	# its one-off spawn point before that lerp pulls it down).
	var ground: float = scene._ground_height(manor.x, manor.z, 0.0)
	scene.player.position = Vector3(manor.x, ground + 0.9, manor.z + 6.0)
	scene.notify_teleport()
	scene.combat.invulnerable_until = 1e9
	# Call this before _start_ghost_wisp: a manor wisp point sits within the
	# boss's 22 m trigger radius, so visiting one first spawns the boss too
	# and lets it chase the (then-tucked) player through the manor for
	# several unpaused seconds before this function ever runs, landing it
	# who-knows-where. Capturing the boss first, freshly spawned and left to
	# settle onto its own hover height (not force-repositioned), matches the
	# one setup that reliably framed it correctly.
	var b = scene.enemies.boss
	for i in 12:
		if scene.enemies.boss != null and is_instance_valid(scene.enemies.boss) and scene.enemies.boss.is_alive():
			b = scene.enemies.boss
		if b != null and i >= 4: # a few extra ticks so _apply_motion's hover lerp has settled
			break
		await _frames(30)
	if b == null or not is_instance_valid(b):
		print("GHOST boss: not spawned")
		return
	var bp: Vector3 = b.global_position
	var to_player: Vector3 = scene.player.global_position - bp
	to_player.y = 0.0
	var cam_front: Vector3 = to_player.normalized()
	b.rotation.y = atan2(cam_front.x, cam_front.z) # the boss's local +Z (front) points at the camera
	await _frames(6)
	var head: Vector3 = b.visual.to_global(GhostVisualScript.HEAD)
	await _ghost_portrait_cam(scene, head, cam_front, 2.8) # wider: the boss is 2.4x scale
	await _save(prefix, "ghost_boss")
	paused = false


func _start_ghost(scene, prefix: String, only: String, ghostonly: bool) -> void:
	scene.combat.invulnerable_until = 1e9
	var st = scene.stats
	st.level = 1
	st.stamina = st.max_stamina()
	var p: Vector3 = scene.player.global_position
	var fwd := Vector3(sin(scene.heading_angle), 0.0, cos(scene.heading_angle))
	var g = scene.enemies.spawn("ghost", p + fwd * 1.8)
	await _frames(20)
	scene.heading_angle = atan2(g.global_position.x - p.x, g.global_position.z - p.z)
	fwd = Vector3(sin(scene.heading_angle), 0.0, cos(scene.heading_angle))

	await _start_ghost_portraits(scene, prefix, g, only)

	if _ghost_want(only, "ghost_flash"):
		scene.combat.hit_arc(scene.player.global_position, fwd, 2.6, 80.0, 14.0, 0.0, {"stick": true})
		for i in 20:
			await process_frame
			if g._fx_now.x > 0.5:
				break
		print("GHOST flash=%.1f hp=%.0f/%.0f bar=%s" % [g._fx_now.x, g.hp, g.max_hp, g.bar_back.visible])
		await _ghost_cam(scene, g)
		await _save(prefix, "ghost_flash")
		paused = false

	if _ghost_want(only, "ghost_dissolve"):
		scene.combat.hit_sphere(g.global_position, 1.0, 999.0, 0.0, {})
		for i in 200:
			await process_frame
			if g.dissolve >= 0.45:
				break
		print("GHOST dissolve=%.2f" % g.dissolve)
		await _ghost_cam(scene, g)
		await _save(prefix, "ghost_dissolve")
		paused = false
	scene.free_cam = {}

	# Boss before wisp: a manor wisp point sits within the boss's spawn/
	# aggro radius (see _start_ghost_boss), so visiting one first would let
	# the boss chase the player through the manor for several seconds
	# before its own capture ever runs.
	if _ghost_want(only, "ghost_boss"):
		await _start_ghost_boss(scene, prefix)

	if _ghost_want(only, "ghost_wisp"):
		await _start_ghost_wisp(scene, prefix)

	if ghostonly or not _ghost_want(only, "ghost_flight_hud"):
		return
	await _frames(30)
	# the flight HUD: take off (the real V path), rise 1.5 s, then weave
	# forward/back with Shift held until 15 s have passed
	scene.skills.cooldowns["flight"] = 0.0
	st.stamina = st.max_stamina()
	Input.action_press("move_run")
	Input.action_press("act_fly")
	await physics_frame
	await physics_frame
	Input.action_release("act_fly")
	var t0 := Engine.get_physics_frames()
	var tps := float(Engine.physics_ticks_per_second)
	Input.action_press("move_jump")
	while Engine.get_physics_frames() - t0 < int(1.5 * tps):
		await physics_frame
	Input.action_release("move_jump")
	while Engine.get_physics_frames() - t0 < int(15.0 * tps):
		var f := int(float(Engine.get_physics_frames() - t0) / tps) % 2 == 0
		Input.action_press("move_forward" if f else "move_back")
		Input.action_release("move_back" if f else "move_forward")
		await physics_frame
	print("GHOST flight: flying=%s stamina=%.1f/%.0f after %.1f s" % [scene.flying, st.stamina, st.max_stamina(), float(Engine.get_physics_frames() - t0) / tps])
	await _save(prefix, "ghost_flight_hud")
	for a in ["move_forward", "move_back", "move_run"]:
		Input.action_release(a)


# --- manor=demo (bridges/manor fix, 2026-09-27) ------------------------------
# The player on the crown of the arched footbridge, then Dinh thự hoang:
# the front door open, the ground floor, the stairwell mid-flight, an upper
# storey and the roof terrace. The player is stood at each spot (on the new
# colliders) and framed by a fixed camera.

func _manor_stand(scene, at: Vector3, yaw: float) -> void:
	scene.player.global_position = Vector3(at.x, scene._ground_height(at.x, at.z, at.y) + 0.05, at.z)
	scene.player.velocity = Vector3.ZERO
	scene.heading_angle = yaw
	scene.cam_yaw = yaw
	if scene.player_visual != null:
		scene.player_visual.rotation = Vector3(0.0, yaw, 0.0)
	scene.notify_teleport()
	await _frames(50)


func _manor_shot(scene, prefix: String, only: String, view: String, pos: Vector3, look: Vector3) -> void:
	if only != "" and not (view in only.split(",")):
		return
	scene.free_cam = {"pos": pos, "look": look}
	await _frames(40)
	await _save(prefix, view)


func _start_manor(scene, prefix: String, only: String) -> void:
	scene.combat.invulnerable_until = 1e9
	if scene.enemies != null:
		scene.enemies.boss_defeated = true
	if scene.ground_cover != null and not scene.ground_cover.done:
		scene.ground_cover.finish()
	await _manor_stand(scene, Vector3(7.0, 1.6, -1.975), PI * 0.5)
	await _manor_shot(scene, prefix, only, "arch", Vector3(4.2, 2.9, 1.6), Vector3(7.0, 1.9, -1.975))
	var m = scene.manor
	var front: Dictionary = m.door_by_id("front_0")
	if not front.is_empty() and not front.open:
		m.toggle(front, Vector3(45.0, 0.0, -89.2))
	await _manor_stand(scene, Vector3(50.4, 0.0, -88.4), PI * 0.5)
	await _frames(60)
	await _manor_shot(scene, prefix, only, "entrance", Vector3(46.0, 2.1, -86.6), Vector3(52.3, 1.3, -89.2))
	await _manor_stand(scene, Vector3(58.0, 0.0, -91.2), -PI * 0.5)
	await _manor_shot(scene, prefix, only, "inside", Vector3(54.5, 1.7, -93.8), Vector3(59.5, 0.9, -89.6))
	# a west room (storey 0) with the new floor, walls and broken furniture
	await _manor_stand(scene, Vector3(55.0, 0.0, -93.4), PI * 0.25)
	await _manor_shot(scene, prefix, only, "furniture", Vector3(54.5, 2.0, -94.5), Vector3(56.8, 0.9, -91.8))
	# mid-flight on the west lane, storey 1 -> 2
	await _manor_stand(scene, Vector3(70.8, 1.5, -89.5), 0.0)
	await _manor_shot(scene, prefix, only, "stairwell", Vector3(70.85, 3.2, -93.6), Vector3(70.8, 1.9, -88.0))
	await _manor_stand(scene, Vector3(64.0, 6.2, -92.0), PI)
	await _manor_shot(scene, prefix, only, "upper", Vector3(68.8, 8.1, -95.2), Vector3(62.5, 6.7, -90.4))
	await _manor_stand(scene, Vector3(64.5, 15.2, -86.5), -PI * 0.5)
	await _manor_shot(scene, prefix, only, "roof", Vector3(68.5, 17.4, -83.0), Vector3(63.0, 15.3, -88.0))

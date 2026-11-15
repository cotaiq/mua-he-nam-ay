extends Node
# game/life/Farming.gd — the home garden (3c Task 2): six raised vegetable
# beds (luống rau) and one small rice paddy (thửa ruộng) in the cleared
# vegetable plot beside Nhà em (HouseBuilder.VEG_PLOT), with the E actions
# hoe / plant / water / harvest driven by FarmRules, the player clips, a
# water spray from the can, and save/load of the tiles.
#
# Layout (HouseBuilder's local lot frame: x across the house, z towards the
# road; VEG_PLOT is x 2.3..8.25, z 0.8..6.8, flat, no colliders): two rows of
# three 1.6 x 0.9 m beds with 0.5 m paths nearest the yard, and the 3 x 3 m
# paddy in the plot's fence corner behind them (0.5 m path again). The whole
# garden is one Node3D ("Farm") placed exactly like the house root, so the
# layout constants stay in that local frame.
#
# Time is unix seconds (FarmRules integrates growth across app restarts);
# `clock_offset` is added to it — a test hook for fast-forwarding (Task 6).

const FarmRules = preload("res://game/life/farm/FarmRules.gd")
const HouseBuilder = preload("res://game/life/village/HouseBuilder.gd")
const CropMeshes = preload("res://game/life/farm/CropMeshes.gd")
const Items = preload("res://game/life/shops/Items.gd")
const R = preload("res://Realism.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")

const INTERACT_RANGE := 1.6
const ADVANCE_EVERY := 5.0
const BED_SIZE := Vector2(1.6, 0.9)
const PADDY_SIZE := Vector2(3.0, 3.0)
const BEDS := [Vector2(3.175, 1.4), Vector2(5.275, 1.4), Vector2(7.375, 1.4), Vector2(3.175, 2.8), Vector2(5.275, 2.8), Vector2(7.375, 2.8)]
const PADDY := Vector2(6.65, 5.25)
const GROUND_Y := 0.025 # top of HouseBuilder's plot soil slab
const BED_H := 0.12 # raised bed height above the plot soil
const BUND_W := 0.3
const CROP_VISIBLE_RANGE := 60.0 # m; crop meshes fade out beyond this
const BUND_H := 0.15
const WATER_Y := 0.07 # paddy water above the plot soil
const XP_HARVEST := 10
# action -> [clip, seconds, speed]
const CLIPS := {
	"hoe": ["TreeChopping_Loop", 1.6, 0.5],
	"plant": ["Farm_PlantSeed", 2.7, 1.0],
	"water": ["Farm_Watering", 3.7, 1.0],
	"harvest": ["Farm_Harvest", 2.45, 1.0],
}
const DEMO_STAGE_PROGRESS := [0.1, 0.4, 0.8, 1.0]

var game = null
var tiles: Array = []
var clock_offset := 0 # seconds added to the system unix time (test hook)
var root: Node3D = null
var views: Array = []
var rng := RandomNumberGenerator.new()
var _tick := 0.0
var _clip := {}
var _spray: CPUParticles3D = null
var _mats := {}
var _crops = CropMeshes.new()


func setup(g) -> void:
	game = g
	name = "Farming"
	rng.randomize()
	tiles = default_tiles(now())
	if game != null and "scene_root" in game and game.scene_root != null:
		_build()
	advance_all()
	# Fainting mid-clip (a hit, hunger) aborts the action with no payout and
	# releases the movement lock at once, like Fishing/Archery (fix round 1).
	if game != null and "combat" in game and game.combat != null and game.combat.has_signal("fainted"):
		game.combat.fainted.connect(cancel_clip)


func now() -> int:
	return int(Time.get_unix_time_from_system()) + clock_offset


static func default_tiles(t: int) -> Array:
	var out: Array = []
	for i in BEDS.size() + 1:
		out.append({"kind": "bed" if i < BEDS.size() else "paddy", "state": "wild", "crop": "", "planted_unix": 0, "water_unix": 0, "progress": 0.0, "last_unix": t})
	return out


static func is_paddy(i: int) -> bool:
	return i == BEDS.size()


static func tile_size(i: int) -> Vector2:
	return PADDY_SIZE if is_paddy(i) else BED_SIZE


static func tile_local_centre(i: int) -> Vector2:
	return PADDY if is_paddy(i) else BEDS[i]


# World position of the middle of tile i's soil surface.
static func tile_world_centre(i: int) -> Vector3:
	var c := tile_local_centre(i)
	var y := GROUND_Y + (0.01 if is_paddy(i) else BED_H)
	return HouseBuilder.to_world(Vector3(c.x, y, c.y))


# Nearest tile within INTERACT_RANGE of the player (distance to the tile's
# edge, so the 3 m paddy is reachable from its bund), or -1.
func nearest_tile(pos: Vector3) -> int:
	var l := HouseBuilder.to_local(pos)
	var p := Vector2(l.x, l.z)
	var best := -1
	var best_d := INF
	for i in tiles.size():
		var c := tile_local_centre(i)
		var h := tile_size(i) * 0.5
		var dx := maxf(absf(p.x - c.x) - h.x, 0.0)
		var dz := maxf(absf(p.y - c.y) - h.y, 0.0)
		var edge := Vector2(dx, dz).length()
		if edge > INTERACT_RANGE:
			continue
		var score := edge + p.distance_to(c) * 0.01
		if score < best_d:
			best_d = score
			best = i
	return best


func is_wet(t: Dictionary) -> bool:
	return t.state == "planted" and int(t.water_unix) > 0 and now() < int(t.water_unix) + FarmRules.WATER_S


func _equipped() -> String:
	return str(game.equipped) if game != null and "equipped" in game else "tay_khong"


func _inv():
	return game.inventory if game != null and "inventory" in game else null


# The seed E would plant here: the first seed in the bag that grows on this
# kind of tile (beds: rau muống, cải, bí ngô; the paddy: lúa).
func pick_seed(kind: String) -> String:
	var inv = _inv()
	if inv == null:
		return ""
	for crop_id in FarmRules.CROPS:
		var def: Dictionary = FarmRules.CROPS[crop_id]
		if def.bed == kind and inv.count(def.seed) > 0:
			return def.seed
	return ""


# What E does at tile i: {action ("" = nothing, just the hint), id, text}.
func action_for(i: int) -> Dictionary:
	var t: Dictionary = tiles[i]
	FarmRules.advance(t, now())
	var paddy: bool = t.kind == "paddy"
	match str(t.state):
		"wild":
			if _equipped() == "cuoc":
				return {"action": "hoe", "id": "cuoc", "text": "E · Cuốc đất" if not paddy else "E · Cuốc ruộng"}
			return {"action": "", "id": "", "text": ("Ruộng bỏ hoang" if paddy else "Đất hoang") + " · cầm cuốc để cuốc đất"}
		"tilled":
			var seed := pick_seed(str(t.kind))
			if seed != "":
				return {"action": "plant", "id": seed, "text": "E · Gieo " + Items.name_of(seed).to_lower()}
			return {"action": "", "id": "", "text": ("Ruộng đã cuốc · cần hạt lúa giống" if paddy else "Luống đã cuốc · cần hạt giống rau")}
		"planted":
			var crop_name := Items.name_of(str(t.crop))
			if FarmRules.stage(t) >= 3:
				return {"action": "harvest", "id": str(t.crop), "text": "E · Thu hoạch " + crop_name.to_lower()}
			var wet := is_wet(t)
			if _equipped() == "binh_tuoi":
				return {"action": "water", "id": "binh_tuoi", "text": "E · Tưới nước" + (" (đất còn ẩm)" if wet else "")}
			return {"action": "", "id": "", "text": "%s · %d%% · %s" % [crop_name, int(float(t.progress) * 100.0), "đất ẩm" if wet else "cần tưới (cầm bình tưới)"]}
	return {"action": "", "id": "", "text": ""}


func prompt(player_pos: Vector3) -> String:
	if busy():
		return ""
	var i := nearest_tile(player_pos)
	if i < 0:
		return ""
	return str(action_for(i).text)


func busy() -> bool:
	return not _clip.is_empty()


func _can_act() -> bool:
	if game == null:
		return false
	if "movement_locked" in game and game.movement_locked:
		return false
	if "flying" in game and game.flying:
		return false
	if "climbing" in game and not game.climbing.is_empty():
		return false
	if "activity" in game and not game.activity.is_empty():
		return false
	if "stats" in game and game.stats != null and game.stats.dead:
		return false
	return true


# E near the garden. Returns true if the garden took the key press (an
# action, a hint toast, or a clip already playing).
func interact(player_pos: Vector3) -> bool:
	if busy():
		return true
	var i := nearest_tile(player_pos)
	if i < 0:
		return false
	var a := action_for(i)
	if str(a.action) == "":
		_toast(str(a.text))
		return true
	if not _can_act():
		return true
	# The action itself (bag, XP, toast, tile state) happens at the clip's
	# hit point, so a faint before it cancels everything (fix round 1).
	_start_clip(i, str(a.action), str(a.id))
	return true


# Applies one action to tile i with its bag / XP / toast side effects, but
# no clip — interact() adds the clip; tests and VerifyGame call this
# directly. `refresh_now` rebuilds the visuals immediately (otherwise the
# clip does it on the hit / at the end).
func perform(i: int, action: String, id: String, refresh_now := true) -> Dictionary:
	if i < 0 or i >= tiles.size():
		return {"ok": false, "msg": "Không có luống nào ở đây."}
	var t: Dictionary = tiles[i]
	var crop := str(t.crop)
	if action == "plant" and FarmRules.can(t, action, id):
		# the seed must really be in the bag (callers may pass any id)
		var bag = _inv()
		if bag == null or bag.count(id) <= 0 or not bag.remove(id, 1):
			var none := {"ok": false, "msg": "Không có %s trong túi." % Items.name_of(id).to_lower()}
			_toast(str(none.msg))
			return none
	var res: Dictionary = FarmRules.apply(t, action, id, now())
	if not res.ok:
		_toast(str(res.msg))
		return res
	match action:
		"plant":
			_toast("Đã gieo " + Items.name_of(id).to_lower() + ".")
		"harvest":
			var y: Dictionary = FarmRules.harvest_yield(rng)
			var n: int = y.count
			var got := n
			if game != null and game.has_method("give_item"):
				got = game.give_item(crop, n, false)
			if got > 0:
				# W1.13: some of the harvest reached the bag — note it (one door).
				AlbumActions.note(game, "hoa", crop, "vườn nhà")
				# W1.14: the harvest is a diary line (spec §3.2 harvested).
				var dsvc = game.get("service")
				if dsvc != null:
					dsvc.request("diary_note", {"key": "harvested", "args": {"n": got, "crop": crop}})
			var msg := "Thu hoạch %d %s" % [n, Items.name_of(crop).to_lower()]
			if y.seed_back:
				var seed: String = FarmRules.CROPS[crop].seed
				if game != null and game.has_method("give_item"):
					game.give_item(seed, 1, false)
				msg += " · +1 " + Items.name_of(seed).to_lower()
			if got < n:
				msg += " · Túi đầy!"
			_toast(msg)
			if game != null and "stats" in game and game.stats != null:
				game.stats.add_xp(XP_HARVEST)
			res["count"] = n
			res["seed_back"] = y.seed_back
			res["crop"] = crop
		_:
			_toast(str(res.msg))
	if refresh_now:
		_refresh(i)
	return res


func _toast(msg: String) -> void:
	if msg != "" and game != null and game.has_method("_toast"):
		game._toast(msg)


func advance_all() -> void:
	var t := now()
	for i in tiles.size():
		FarmRules.advance(tiles[i], t)
		if not (busy() and int(_clip.tile) == i):
			_refresh(i)


func _process(delta: float) -> void:
	_tick += delta
	if _tick >= ADVANCE_EVERY:
		_tick = 0.0
		advance_all()
	if busy():
		_update_clip(delta)


# --- Save ---

func to_dict() -> Dictionary:
	return {"tiles": tiles.duplicate(true)}


func from_dict(d: Dictionary) -> void:
	var saved = d.get("tiles", [])
	if saved is Array:
		for i in mini(saved.size(), tiles.size()):
			var s = saved[i]
			if not (s is Dictionary):
				continue
			var t: Dictionary = tiles[i]
			var state := str(s.get("state", "wild"))
			var crop := str(s.get("crop", ""))
			if not (state in ["wild", "tilled", "planted"]):
				state = "wild"
			if state == "planted" and not FarmRules.CROPS.has(crop):
				state = "tilled"
			t.state = state
			t.crop = crop if state == "planted" else ""
			t.planted_unix = int(s.get("planted_unix", 0))
			t.water_unix = int(s.get("water_unix", 0))
			t.progress = clampf(float(s.get("progress", 0.0)), 0.0, 1.0)
			t.last_unix = int(s.get("last_unix", now()))
	advance_all()


# Capture/test setups: "demo" = all four crops at mixed stages plus a wild
# and a tilled bed; "stage0".."stage3" = everything planted at that stage.
func demo(mode: String) -> void:
	var t := now()
	var plan: Array = []
	if mode.begins_with("stage"):
		var st := clampi(int(mode.substr(5)), 0, 3)
		plan = [["rau_muong", st, true], ["cai", st, false], ["bi_ngo", st, true], ["cai", st, true], ["rau_muong", st, false], ["bi_ngo", st, false], ["lua", st, true]]
	else:
		plan = [["cai", 3, false], ["rau_muong", 2, true], ["bi_ngo", 3, false], ["wild"], ["tilled"], ["cai", 1, true], ["lua", 3, true]]
	for i in mini(plan.size(), tiles.size()):
		var p: Array = plan[i]
		var tile: Dictionary = tiles[i]
		tile.last_unix = t
		if p[0] == "wild" or p[0] == "tilled":
			tile.state = p[0]
			tile.crop = ""
			tile.progress = 0.0
			tile.water_unix = 0
		else:
			tile.state = "planted"
			tile.crop = p[0]
			tile.planted_unix = t - 100 - i
			tile.progress = DEMO_STAGE_PROGRESS[int(p[1])]
			tile.water_unix = t if p[2] else 0
		_refresh(i)


# --- Clips: face the tile, lock movement, play the clip (driven here,
# because SceneRebuilder skips its own animate() while movement is locked). ---

func _anim_name(anim: String) -> String:
	var ap: AnimationPlayer = _anim_player()
	if ap == null:
		return anim
	if ap.has_animation(anim):
		return anim
	# Godot's importer strips the "_Loop" suffix (and sets loop mode) on import
	var short := anim.trim_suffix("_Loop")
	if ap.has_animation(short):
		return short
	return anim


func _anim_player() -> AnimationPlayer:
	if game == null or not ("player_rig" in game):
		return null
	var info: Dictionary = game.player_rig.get("realism", {})
	return info.get("anim", null)


func _start_clip(i: int, action: String, id: String) -> void:
	var spec: Array = CLIPS[action]
	var anim := _anim_name(str(spec[0]))
	_clip = {"tile": i, "action": action, "id": id, "anim": anim, "left": float(spec[1]), "total": float(spec[1]), "speed": float(spec[2]), "refreshed": false, "result": {}}
	if "movement_locked" in game:
		game.movement_locked = true
	var target := tile_world_centre(i)
	if "player" in game and game.player != null:
		var p: Vector3 = game.player.global_position
		var yaw := atan2(target.x - p.x, target.z - p.z)
		if "heading_angle" in game:
			game.heading_angle = yaw
		if "player_visual" in game and game.player_visual != null:
			game.player_visual.rotation.y = yaw
	if "player_skills" in game and game.player_skills != null:
		game.player_skills.play_clip(anim, float(spec[1]))
	if game.audio != null and {"hoe": "hoe_dig", "water": "water_can_pour", "harvest": "plant_pick"}.has(action):
		game.audio.play_sfx({"hoe": "hoe_dig", "water": "water_can_pour", "harvest": "plant_pick"}[action], target)
	_drive_anim()


func _drive_anim() -> void:
	if game != null and "realism" in game and game.realism != null and "player_rig" in game:
		game.realism.animate(game.player_rig, str(_clip.anim), float(_clip.speed))


func _update_clip(delta: float) -> void:
	if _clip.is_empty():
		return
	if game != null and "stats" in game and game.stats != null and game.stats.dead:
		cancel_clip() # belt and braces: fainted without the signal
		return
	_clip.left = float(_clip.left) - delta
	var total: float = _clip.total
	var elapsed: float = total - float(_clip.left)
	_drive_anim()
	var i: int = _clip.tile
	if _clip.action == "water":
		_update_spray(i, elapsed > total * 0.22 and elapsed < total * 0.82)
	var hit_at := 0.55 if _clip.action != "hoe" else 0.4
	if not _clip.refreshed and elapsed >= total * hit_at:
		_clip.refreshed = true
		_clip.result = perform(i, str(_clip.action), str(_clip.id), true)
	if float(_clip.left) <= 0.0:
		_end_clip()


func _end_clip() -> void:
	var i: int = _clip.tile
	if not _clip.refreshed:
		perform(i, str(_clip.action), str(_clip.id), false) # a long frame skipped the hit
	_clip = {}
	if _spray != null:
		_spray.emitting = false
	if game != null and "movement_locked" in game:
		game.movement_locked = false
	_refresh(i)


# Aborts a clip in progress with no payout: the action has not been applied
# if the hit point wasn't reached; the lock is released and the rig is no
# longer driven (Combat's faint/respawn owns it now). Safe when idle.
func cancel_clip() -> void:
	if _clip.is_empty():
		return
	var i: int = _clip.tile
	_clip = {}
	if _spray != null:
		_spray.emitting = false
	if game != null and "movement_locked" in game:
		game.movement_locked = false
	if game != null and "player_skills" in game and game.player_skills != null:
		game.player_skills.play_clip("", 0.0) # drop the forced farming clip
	_refresh(i)


# The watering can's rose, if the held can mesh is built.
func spout_position() -> Vector3:
	var can: Node3D = null
	if game != null and "held_tool_meshes" in game:
		can = game.held_tool_meshes.get("binh_tuoi", null)
	if can != null and is_instance_valid(can) and can.is_visible_in_tree():
		for c in can.get_children():
			if c is MeshInstance3D and c.mesh is CylinderMesh and absf((c.mesh as CylinderMesh).height - 0.012) < 0.001:
				return (c as MeshInstance3D).global_position
		return can.global_position
	if game != null and "player" in game and game.player != null:
		var h: float = game.heading_angle if "heading_angle" in game else 0.0
		return game.player.global_position + Vector3(sin(h), 0.0, cos(h)) * 0.4 + Vector3(0.0, 0.7, 0.0)
	return Vector3.ZERO


func _update_spray(i: int, on: bool) -> void:
	if root == null:
		return
	if _spray == null:
		_spray = _make_spray()
		root.get_parent().add_child(_spray)
	var from := spout_position()
	var target := tile_world_centre(i)
	var flat := Vector3(target.x - from.x, 0.0, target.z - from.z)
	if flat.length() < 0.01:
		flat = Vector3.FORWARD
	var dir := (flat.normalized() + Vector3(0.0, -0.35, 0.0)).normalized()
	_spray.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), from)
	_spray.emitting = on


func _make_spray() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "WaterSpray"
	p.amount = 120
	p.lifetime = 0.6
	p.local_coords = false
	p.emitting = false
	p.direction = Vector3(0.0, 0.0, -1.0)
	p.spread = 7.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 1.45
	p.gravity = Vector3(0.0, -9.8, 0.0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.012
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.2
	p.particle_flag_align_y = false
	var drop := SphereMesh.new()
	drop.radius = 0.006
	drop.height = 0.026
	drop.radial_segments = 6
	drop.rings = 3
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.82, 0.9, 0.97, 0.55)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.05
	m.metallic_specular = 0.9
	m.emission_enabled = true
	m.emission = Color(0.35, 0.42, 0.48)
	m.emission_energy_multiplier = 0.4
	drop.material = m
	p.mesh = drop
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


# --- Visuals ---

func _build() -> void:
	root = Node3D.new()
	root.name = "Farm"
	root.position = HouseBuilder.LOT_CENTRE
	root.rotation.y = -PI * 0.5
	game.scene_root.add_child(root)
	views.clear()
	for i in tiles.size():
		var c := tile_local_centre(i)
		var node := Node3D.new()
		node.name = "Paddy" if is_paddy(i) else "Bed%d" % i
		node.position = Vector3(c.x, GROUND_Y, c.y)
		root.add_child(node)
		var v := {"node": node, "crop_key": "", "soil_key": ""}
		var soil := MeshInstance3D.new()
		soil.name = "Soil"
		node.add_child(soil)
		v.soil = soil
		var crop := MeshInstance3D.new()
		crop.name = "Crop"
		# Final fix M-rice: past ~60 m a bed is a few pixels, so the crop (and
		# its shadow pass) stops drawing there; close up it keeps its shadow.
		crop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		crop.visibility_range_end = CROP_VISIBLE_RANGE
		crop.visibility_range_end_margin = 6.0
		crop.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
		node.add_child(crop)
		v.crop = crop
		if is_paddy(i):
			v.wild_mesh = _paddy_mesh(false)
			v.tilled_mesh = _paddy_mesh(true)
			var water := MeshInstance3D.new()
			water.name = "Water"
			var plane := PlaneMesh.new()
			plane.size = PADDY_SIZE - Vector2(BUND_W, BUND_W) * 1.6
			water.mesh = plane
			water.position.y = WATER_Y
			water.material_override = _water_mat()
			water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.add_child(water)
			v.water = water
			v.bund_grass = _grass(i, true)
			if v.bund_grass != null:
				node.add_child(v.bund_grass)
			crop.position.y = 0.012
		else:
			v.wild_mesh = _bed_mesh(false, i)
			v.tilled_mesh = _bed_mesh(true, i)
			crop.position.y = 0.01 + BED_H + 0.004
		v.grass = _grass(i, false)
		if v.grass != null:
			node.add_child(v.grass)
		views.append(v)
	_build_chum()


# Chum nước: a big glazed clay water jar in the plot's free corner by the
# paddy, where the watering can gets filled (decor + a small collider).
const CHUM := Vector3(3.0, 0.0, 6.1)

func _build_chum() -> void:
	var prof := [Vector2(0.0, 0.0), Vector2(0.2, 0.0), Vector2(0.29, 0.1), Vector2(0.35, 0.27), Vector2(0.345, 0.42), Vector2(0.29, 0.56), Vector2(0.235, 0.62), Vector2(0.24, 0.655), Vector2(0.265, 0.67), Vector2(0.25, 0.69), Vector2(0.215, 0.675), Vector2(0.2, 0.62), Vector2(0.0, 0.62)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 28
	for k in prof.size() - 1:
		var p0: Vector2 = prof[k]
		var p1: Vector2 = prof[k + 1]
		for j in sides:
			var a0 := TAU * float(j) / float(sides)
			var a1 := TAU * float(j + 1) / float(sides)
			var va := Vector3(cos(a0) * p0.x, p0.y, sin(a0) * p0.x)
			var vb := Vector3(cos(a1) * p0.x, p0.y, sin(a1) * p0.x)
			var vc := Vector3(cos(a1) * p1.x, p1.y, sin(a1) * p1.x)
			var vd := Vector3(cos(a0) * p1.x, p1.y, sin(a0) * p1.x)
			# outward: away from the axis on the outer wall, up/in on the rim's inner lip
			var mid := (va + vc) * 0.5
			var d := p1 - p0
			var out2 := Vector2(d.y, -d.x).normalized() # profile normal (r, y) for a bottom-to-top walk
			var outward := Vector3(cos((a0 + a1) * 0.5) * out2.x, out2.y, sin((a0 + a1) * 0.5) * out2.x)
			if outward.length_squared() < 0.001:
				outward = Vector3(mid.x, 0.0, mid.z).normalized()
			_tri(st, va, vb, vc, outward)
			_tri(st, va, vc, vd, outward)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Chum"
	mi.mesh = st.commit()
	var rl = game.realism if "realism" in game else null
	if rl != null and rl.albedo_layers != null:
		mi.material_override = rl._surface({"base": Color(0.27, 0.17, 0.11), "top": R.PAINT, "side": R.MUD, "tint": 0.85, "rough": 0.45, "spec": 0.55, "tile": 0.8, "grime": 0.6})
	mi.position = CHUM + Vector3(0.0, GROUND_Y - 0.01, 0.0)
	root.add_child(mi)
	var water := MeshInstance3D.new()
	water.name = "ChumWater"
	var disk := CylinderMesh.new()
	disk.top_radius = 0.205
	disk.bottom_radius = 0.205
	disk.height = 0.01
	disk.radial_segments = 24
	water.mesh = disk
	water.material_override = _water_mat()
	water.position = CHUM + Vector3(0.0, GROUND_Y + 0.585, 0.0)
	root.add_child(water)
	var body := StaticBody3D.new()
	body.name = "ChumCollision"
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.35
	cyl.height = 0.7
	shape.shape = cyl
	body.add_child(shape)
	body.position = CHUM + Vector3(0.0, 0.35, 0.0)
	root.add_child(body)


# Godot's front face is clockwise; Plane(a, b, c)'s normal (a - c) x (a - b)
# must point `outward` (same helper as HouseBuilder._tri).
func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
	if (a - c).cross(a - b).dot(outward) < 0.0:
		var t := b
		b = c
		c = t
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


func _refresh(i: int) -> void:
	if i < 0 or i >= views.size():
		return
	var t: Dictionary = tiles[i]
	var v: Dictionary = views[i]
	var wild: bool = t.state == "wild"
	var wet := is_wet(t)
	var soil_key := "%s|%s" % [t.state, wet]
	if soil_key != v.soil_key:
		v.soil_key = soil_key
		var soil: MeshInstance3D = v.soil
		soil.mesh = v.wild_mesh if wild else v.tilled_mesh
		if is_paddy(i):
			soil.material_override = _soil_mat("paddy")
		else:
			soil.material_override = _soil_mat("wild" if wild else ("wet" if wet else "tilled"))
		if v.get("grass") != null:
			v.grass.visible = wild
		if v.has("water"):
			v.water.visible = not wild
	var crop_key := ""
	if t.state == "planted":
		crop_key = "%s|%d|%d" % [t.crop, FarmRules.stage(t), int(t.planted_unix)]
	if crop_key != v.crop_key:
		v.crop_key = crop_key
		var mi: MeshInstance3D = v.crop
		if crop_key == "":
			mi.mesh = null
		else:
			var seed := i * 7919 + int(t.planted_unix) % 100000
			var size := PADDY_SIZE - Vector2(BUND_W, BUND_W) * 2.0 if is_paddy(i) else BED_SIZE - Vector2(0.1, 0.1)
			var mesh: ArrayMesh = _crops.build(str(t.crop), FarmRules.stage(t), size, seed)
			mi.mesh = mesh
			for s in mesh.get_surface_count():
				mi.set_surface_override_material(s, _crop_mat(mesh.surface_get_name(s)))


# Smooth hash noise for the soil surfaces.
func _n(x: float, z: float, seed: float) -> float:
	return sin(x * 23.0 + seed) * sin(z * 19.0 - seed * 0.7) * 0.5 + sin(x * 57.0 + z * 43.0 + seed * 1.3) * 0.3 + sin(x * 131.0 - z * 97.0) * 0.2


# A heightfield over a size.x x size.y footprint centred on the tile node:
# h(x, z) from `fn`, vertex colour from `cfn`. Clockwise (front) seen from
# above; SurfaceTool.generate_normals() for smooth lighting.
func _heightfield(size: Vector2, step: float, fn: Callable, cfn: Callable) -> ArrayMesh:
	var nx := int(ceil(size.x / step))
	var nz := int(ceil(size.y / step))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in nz + 1:
		for i in nx + 1:
			var x := -size.x * 0.5 + size.x * float(i) / float(nx)
			var z := -size.y * 0.5 + size.y * float(j) / float(nz)
			var h: float = fn.call(x, z)
			st.set_color(cfn.call(x, z, h))
			st.add_vertex(Vector3(x, h, z))
	for j in nz:
		for i in nx:
			var a := j * (nx + 1) + i
			var b := a + 1
			var c := a + nx + 2
			var d := a + nx + 1
			st.add_index(a)
			st.add_index(b)
			st.add_index(c)
			st.add_index(a)
			st.add_index(c)
			st.add_index(d)
	st.generate_normals()
	return st.commit()


func _bed_mesh(tilled: bool, i: int) -> ArrayMesh:
	var hs := BED_SIZE * 0.5
	var seed := float(i) * 3.7
	var fn := func(x: float, z: float) -> float:
		var e := minf(hs.x - absf(x), hs.y - absf(z))
		if tilled:
			var prof := smoothstep(0.0, 0.14, e)
			var ridge := 0.012 * (0.5 + 0.5 * cos(z * TAU / 0.233))
			var clods := 0.006 * _n(x, z, seed) + 0.004 * _n(x * 2.3, z * 2.1, seed + 5.0)
			return 0.004 + prof * (BED_H + ridge - 0.006 + clods)
		var hump := smoothstep(0.0, 0.3, e)
		return 0.004 + hump * (0.045 + 0.01 * _n(x * 0.6, z * 0.6, seed)) + 0.004 * _n(x, z, seed + 2.0)
	var cfn := func(x: float, z: float, h: float) -> Color:
		var k := 0.9 + 0.1 * _n(x * 0.7, z * 0.7, seed + 9.0)
		if tilled:
			# freshly turned earth: darker on top, drier and paler on the sides
			var top := smoothstep(0.05, BED_H, h)
			return Color(0.33, 0.24, 0.16).lerp(Color(0.24, 0.17, 0.11), top) * k
		return Color(0.4, 0.33, 0.22) * k
	return _heightfield(BED_SIZE, 0.035, fn, cfn)


func _paddy_mesh(flooded: bool) -> ArrayMesh:
	var hs := PADDY_SIZE * 0.5
	var fn := func(x: float, z: float) -> float:
		var e := minf(hs.x - absf(x), hs.y - absf(z))
		var floor_y := 0.012 + 0.006 * _n(x * 0.8, z * 0.8, 4.0) + (0.0 if flooded else 0.012)
		var up := smoothstep(0.0, 0.08, e)
		var down := 1.0 - smoothstep(BUND_W * 0.6, BUND_W, e)
		var bund := 0.004 + BUND_H * up * (0.9 + 0.1 * _n(x, z, 1.0))
		return lerpf(floor_y, bund, down) if e < BUND_W else floor_y
	var cfn := func(x: float, z: float, h: float) -> Color:
		var e := minf(hs.x - absf(x), hs.y - absf(z))
		var k := 0.9 + 0.1 * _n(x * 0.7, z * 0.7, 7.0)
		if e < BUND_W * 0.85:
			return Color(0.42, 0.36, 0.24) * k # the bờ: dry, trodden earth
		return (Color(0.22, 0.17, 0.11) if flooded else Color(0.38, 0.31, 0.2)) * k
	return _heightfield(PADDY_SIZE, 0.06, fn, cfn)


# Grass tufts: the village's own grass clumps (RealismGrass), over a wild
# tile, or along the paddy's bunds.
func _grass(i: int, bunds: bool) -> MultiMeshInstance3D:
	var rl = game.realism if "realism" in game else null
	if rl == null or rl.grass == null or rl.grass.clump_mesh == null:
		return null
	var size := tile_size(i)
	var hs := size * 0.5
	var xforms: Array[Transform3D] = []
	var r := RandomNumberGenerator.new()
	r.seed = 1000 + i * 17 + (5 if bunds else 0)
	var count := 150 if bunds else (70 if not is_paddy(i) else 120)
	for k in count:
		var x := r.randf_range(-hs.x, hs.x)
		var z := r.randf_range(-hs.y, hs.y)
		var e := minf(hs.x - absf(x), hs.y - absf(z))
		var y := 0.0
		var s := r.randf_range(0.55, 1.1)
		if bunds:
			if e > BUND_W * 0.8 or e < 0.03:
				continue
			y = BUND_H * 0.9 * smoothstep(0.0, 0.08, e) * (1.0 - smoothstep(BUND_W * 0.6, BUND_W, e))
			s *= 0.8
		elif is_paddy(i):
			if e < BUND_W:
				continue
			y = 0.02
		else:
			if e < 0.05:
				continue
			y = 0.004 + smoothstep(0.0, 0.3, e) * 0.045
			s *= lerpf(0.6, 1.0, smoothstep(0.0, 0.25, e))
		var b := Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(s, s * r.randf_range(0.7, 1.2), s))
		xforms.append(Transform3D(b, Vector3(x, y - 0.01, z)))
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = rl.grass.clump_mesh
	mm.instance_count = xforms.size()
	for k in xforms.size():
		mm.set_instance_transform(k, xforms[k])
	var holder := MultiMeshInstance3D.new()
	holder.name = "BundGrass" if bunds else "Grass"
	holder.multimesh = mm
	holder.material_override = rl.grass.material
	holder.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return holder


func _soil_mat(key: String) -> Material:
	if _mats.has(key):
		return _mats[key]
	var rl = game.realism if game != null and "realism" in game else null
	var m: Material
	if rl != null and rl.albedo_layers != null:
		var p := {"base": Color(0.3, 0.22, 0.15), "top": R.MUD, "side": R.MUD, "tint": 0.72, "tile": 1.1, "normal": 1.5, "macro": 0.18, "vertex": true, "rough": 1.6, "spec": 0.25}
		match key:
			"wild":
				p.top = R.DIRT
				p.side = R.DIRT
				p.tint = 0.6
			"paddy":
				p.tint = 0.8
			"wet":
				p.rough = 1.2
				p.spec = 0.3
		var sm: ShaderMaterial = rl._surface(p)
		if key == "wet":
			sm.set_shader_parameter("wetness", 0.4)
		m = sm
	else:
		var fm := StandardMaterial3D.new()
		fm.vertex_color_use_as_albedo = true
		fm.roughness = 0.6 if key.contains("wet") else 0.95
		m = fm
	_mats[key] = m
	return m


func _crop_mat(surface: String) -> Material:
	var key := "crop_" + surface
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/realism_crop.gdshader")
	m.set_shader_parameter("noise_tex", load("res://assets/textures/noise_rgba.png"))
	if surface == "fruit":
		m.set_shader_parameter("translucency", 0.25)
		m.set_shader_parameter("roughness_value", 0.42)
		m.set_shader_parameter("specular_value", 0.5)
		m.set_shader_parameter("vein_strength", 0.2)
	_mats[key] = m
	return m


func _water_mat() -> Material:
	var rl = game.realism if game != null and "realism" in game else null
	if rl == null or rl.water_shader == null:
		var fm := StandardMaterial3D.new()
		fm.albedo_color = Color(0.25, 0.26, 0.18, 0.6)
		fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fm.roughness = 0.05
		return fm
	var w := ShaderMaterial.new()
	w.shader = rl.water_shader
	w.set_shader_parameter("water_normal", rl.water_normal)
	# a few centimetres of muddy field water: the soil shows through
	w.set_shader_parameter("shallow_color", Color(0.3, 0.28, 0.18))
	w.set_shader_parameter("deep_color", Color(0.07, 0.06, 0.035))
	w.set_shader_parameter("absorption", 7.0)
	w.set_shader_parameter("edge_foam", 0.0) # it is all waterline: no foam band
	w.set_shader_parameter("caustic_strength", 0.25) # muddy: hardly any light patterns on the soil
	preload("res://game/world/WaterSystem.gd").register(w)
	w.set_shader_parameter("wave_scale", 1.1)
	w.set_shader_parameter("wave_strength", 0.45)
	return w

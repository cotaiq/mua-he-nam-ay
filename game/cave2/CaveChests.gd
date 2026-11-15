extends Node3D
# game/cave2/CaveChests.gd: the five locked chests of Hang Bí Mật (plan 4b M5).
#  * each chest stands at its baked anchor (anchors.chests), its front toward the
#    centre of its room, its back to the wall; built by Treasure's own chest
#    builder (Treasure.build_chest_node) with a small brass lock that glows in
#    the colour of its rarity (assets/data/rarity.json);
#  * E opens the chest's mini-game through game.puzzle_host (fire and forget);
#    F spends a Chìa vạn năng (chest_key) on a common or good chest;
#  * whatever changes a chest's state in the service (a solved puzzle, a key, a
#    wrong answer, a loaded save) is seen here: the lid swings up and the lock
#    goes out, or the clue props are made again for the new attempt;
#  * the combination lock's clues (Khóa số xoay, chest c2): the puzzle is made
#    here once more from the same seed parts as the service uses, only to place
#    its props: each true clue puts `count` props of its kind in the chest's
#    room next to a faint Roman numeral (which digit), each false clue puts its
#    props in another room. This is display; the handler checks the answer.
# Registered with game.register_interactable (prompt / interact).

const Treasure = preload("res://game/mountain/Treasure.gd")
const PuzzleRules = preload("res://game/core/PuzzleRules.gd")
const ChestActions = preload("res://game/core/actions/ChestActions.gd")
const DataStore = preload("res://game/core/DataStore.gd")
const PuzzleHost = preload("res://game/puzzle/PuzzleHost.gd")
const AlbumActions = preload("res://game/core/actions/AlbumActions.gd")
const Items = preload("res://game/life/shops/Items.gd")

const REACH := 2.0 # metres from the chest (flat)
const KEY_ITEM := "chia_van_nang"
const KEY_TIERS := ["thuong", "tot"]
const SYNC_EVERY := 0.5
const ACTIVE_RANGE := 30.0 # drips and lock lights move only this close to the player
const SHOW_RANGE := 14.0 # a chest opened this close plays its animation, else it is just open
const ROMAN := ["", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"]
const CHEST_PATH := "profile/flags/chests/"
const WALL_REACH := 3.0 # a wall marker needs rock this close to the group (m)
const CAVE_LAYER := 1 << 10 # physics layer of the cave rock (SecretCave)
const FLAT_TOL := 0.08 # floor variation allowed under anything rigid standing on the floor (m)

var game
var cave
var recs: Dictionary = {} # chest id -> record
var order: Array = [] # the ids as baked
var _builder: Node # a Treasure that only builds and animates chests
var _t := 0.0
var _sync_t := 0.0
var _drips: Array = [] # [{node, top, floor, period, phase}]
var _mats: Dictionary = {}
var _key_busy := false
var _frames := 0
var _refined := false


func setup(g) -> Node3D:
	game = g
	name = "Hòm hang bí mật"
	cave = g.get("secret_cave")
	if cave == null or not cave.ok:
		return self
	var anchors = cave.anchor("chests")
	if not (anchors is Array):
		return self
	_builder = Treasure.new()
	_builder.name = "Chest builder"
	_builder.game = g
	add_child(_builder)
	var defs: Dictionary = DataStore.table("chests").get("chests", {})
	for a in anchors:
		var id := str(a.id)
		var def: Dictionary = defs.get(id, {})
		var p: Array = a.p
		var floor_y: float = cave.floor_at(float(p[0]), float(p[2]))
		var pos := Vector3(float(p[0]), floor_y if not is_nan(floor_y) else float(p[1]), float(p[2]))
		var room := _room(str(a.room))
		var facing := Vector3.BACK
		if not room.is_empty():
			var to := Vector3(float(room.c[0]) - pos.x, 0.0, float(room.c[1]) - pos.z)
			if to.length() > 0.3:
				facing = to.normalized()
		var tier := str(def.get("tier", a.get("tier", "thuong")))
		var rec := {
			"id": id, "room": str(a.room), "tier": tier, "kind": str(def.get("puzzle", "")),
			"pos": pos, "facing": facing, "opened": false, "attempt": -1, "seed": null,
			"node": _builder.build_chest_node(pos, facing, self),
			"lock": null, "lock_body": null, "light": null, "clues": null,
		}
		recs[id] = rec
		order.append(id)
		_build_lock(rec)
	var svc = g.get("service")
	if svc != null and svc.has_signal("events_emitted"):
		svc.events_emitted.connect(_on_events)
	_sync_all(false)
	return self


func chest_ids() -> Array:
	return order.duplicate()


func chest_pos(id: String) -> Vector3:
	return recs[id].pos if recs.has(id) else Vector3.ZERO


func chest_node(id: String) -> Node3D:
	return recs[id].node if recs.has(id) else null


func lock_root(id: String) -> Node3D:
	return recs[id].lock if recs.has(id) else null


func lock_body(id: String) -> MeshInstance3D:
	return recs[id].lock_body if recs.has(id) else null


func is_opened(id: String) -> bool:
	return recs.has(id) and bool(recs[id].opened)


func _room(id: String) -> Dictionary:
	if cave == null:
		return {}
	for r in cave.meta.get("rooms", []):
		if str(r.id) == id:
			return r
	return {}


static func roman(n: int) -> String:
	return ROMAN[n] if n >= 0 and n < ROMAN.size() else str(n)


func tier_color(tier: String) -> Color:
	for t in DataStore.table("rarity").get("tiers", []):
		if str(t.id) == tier:
			return Color(str(t.color))
	return Color.WHITE


func _mat(key: String, col: Color, rough := 0.9, metal := 0.0) -> StandardMaterial3D:
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	_mats[key] = m
	return m


# ------------------------------------------------------------------ the lock

# A small brass padlock on the chest's front, glowing in the rarity colour, and
# a weak light of the same colour so the lock can be found in the dark.
func _build_lock(rec: Dictionary) -> void:
	var col := tier_color(str(rec.tier))
	var root := Node3D.new()
	root.name = "Khóa hòm"
	root.position = Vector3(0.0, 0.3, 0.235)
	(rec.node as Node3D).add_child(root)
	# the chest's own brass plate on the lid is replaced by this padlock
	for c in (rec.node.get_meta("lid") as Node3D).get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh is BoxMesh:
			c.visible = false
	var body := MeshInstance3D.new()
	body.name = "Thân khóa"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.1, 0.085, 0.04)
	body.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.62, 0.46, 0.18).lerp(col, 0.15)
	m.metallic = 0.85
	m.roughness = 0.35
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = 0.9
	body.material_override = m
	root.add_child(body)
	var shackle := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.02
	tm.outer_radius = 0.031
	tm.rings = 14
	tm.ring_segments = 8
	shackle.mesh = tm
	shackle.material_override = _mat("brass", Color(0.72, 0.55, 0.22), 0.35, 0.9)
	shackle.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	shackle.scale = Vector3(1.0, 1.0, 1.25)
	shackle.position = Vector3(0.0, 0.05, 0.0)
	root.add_child(shackle)
	var hole := MeshInstance3D.new()
	var hm := BoxMesh.new()
	hm.size = Vector3(0.014, 0.03, 0.006)
	hole.mesh = hm
	hole.material_override = _mat("dark", Color(0.03, 0.03, 0.03))
	hole.position = Vector3(0.0, -0.005, 0.021)
	root.add_child(hole)
	var light := OmniLight3D.new()
	light.name = "Ánh khóa"
	light.light_color = col
	light.light_energy = 0.5
	light.omni_range = 2.4
	light.shadow_enabled = false
	light.light_cull_mask = 0xFFFFF # the cave rock is on the dark layer too
	light.position = Vector3(0.0, 0.08, 0.16)
	root.add_child(light)
	rec.lock = root
	rec.lock_body = body
	rec.light = light


# ------------------------------------------------------------------ state

func _on_events(events: Array) -> void:
	# One call is one request's applied events. Only a batch that also wrote
	# a chest's own state is a chest opening; other systems' grants (a quest
	# reward, a shop) must not feed the album. This runs on the client, after
	# the service finished applying (the listener fires between apply and
	# return: calling request() from inside a HANDLER would recurse into the
	# running request_now, which is why this hook lives here — spec §2.2-8).
	var opened := false
	for e in events:
		if str(e.get("type", "")) == "set" and str(e.get("path", "")).begins_with(CHEST_PATH):
			opened = true
			break
	if not opened:
		return
	# W1.13: the granted things already in the bag note the album (only the
	# tab's own 8 ids pass; xu/xp and unknown ids are skipped silently).
	# W1.14: the same grants word the diary line ("nhận được ...").
	var loot: Array = []
	for e in events:
		if str(e.get("type", "")) != "grant":
			continue
		var kind := str(e.get("kind", ""))
		var id := str(e.get("id", ""))
		var n := int(e.get("n", 0))
		if n <= 0:
			continue
		if kind == "xu":
			loot.append("%d xu" % n)
		elif kind == "item":
			loot.append("%d × %s" % [n, Items.name_of(id)])
			if _album_has(id):
				AlbumActions.note(game, "vat_pham_hang", id, "hang sau thác")
		elif kind == "material":
			loot.append("%d × %s" % [n, DataStore.material_name(id)])
			if _album_has(id):
				AlbumActions.note(game, "vat_pham_hang", id, "hang sau thác")
		elif kind == "page":
			loot.append("%d trang %s" % [n, str(DataStore.table("pages").get("pages", {}).get(id, {}).get("name", id))])
			if _album_has(id):
				AlbumActions.note(game, "vat_pham_hang", id, "hang sau thác")
	var svc = game.get("service") if game != null else null
	if svc != null and not loot.is_empty():
		svc.request("diary_note", {"key": "opened_chest", "args": {"loot": " · ".join(loot)}})
	_sync_all(true) # announced by the service: this one may play the opening


# The album lookup, without naming the profile/album state path here (that
# string belongs to AlbumActions.gd alone — test_album_guards).
func _album_has(id: String) -> bool:
	var rules = load("res://game/core/AlbumRules.gd")
	return rules.has("vat_pham_hang", id)


func _process(delta: float) -> void:
	if game == null or order.is_empty():
		return
	_t += delta
	_frames += 1
	if not _refined and _frames >= 4 and is_inside_tree():
		# the cave's collision is in the physics space now: put the wall markers on the real rock
		_refined = true
		for id in order:
			recs[id].seed = null
		_sync_t = SYNC_EVERY
	_sync_t += delta
	if _sync_t >= SYNC_EVERY:
		_sync_t = 0.0
		_sync_all(false) # a loaded save and any change nobody announced: posed, never played
	var pp = _player_pos()
	if pp == null:
		return
	for id in order:
		var rec: Dictionary = recs[id]
		if Vector2(pp.x - rec.pos.x, pp.z - rec.pos.z).length() > ACTIVE_RANGE:
			continue
		if rec.light != null and not rec.opened:
			(rec.light as OmniLight3D).light_energy = 0.5 * (1.0 + 0.15 * sin(_t * 2.3 + rec.pos.x))
	for d in _drips:
		if not is_instance_valid(d.node):
			continue
		if Vector2(pp.x - d.node.position.x, pp.z - d.node.position.z).length() > ACTIVE_RANGE:
			continue
		var u: float = fposmod(_t / float(d.period) + float(d.phase), 1.0)
		var y: float = lerpf(float(d.top), float(d.floor), u * u)
		(d.node as Node3D).position.y = y
		(d.node as Node3D).visible = u < 0.94


func _player_pos():
	if game == null:
		return null
	var pl = game.get("player")
	if pl == null:
		return null
	return pl.global_position


func _sync_all(animate: bool) -> void:
	var svc = game.get("service") if game != null else null
	if svc == null:
		return
	for id in order:
		_sync(str(id), svc, animate)


func _sync(id: String, svc, animate: bool) -> void:
	var rec: Dictionary = recs[id]
	var st: Dictionary = ChestActions.chest_state(svc, id)
	if bool(st.opened) != bool(rec.opened):
		rec.opened = bool(st.opened)
		if rec.opened:
			_show_open(rec, animate)
		else:
			_builder.pose_lid(rec.node, false)
			rec.lock.visible = true
			rec.light.visible = true
	# the props follow the code the handler will check: seed and attempt (a loaded
	# save replaces the seed after setup)
	var seed = svc.state.get_at("profile/seed", 0)
	if int(st.attempt) != int(rec.attempt) or seed != rec.seed:
		rec.attempt = int(st.attempt)
		rec.seed = seed
		_build_clues(rec, svc)


func _show_open(rec: Dictionary, animate: bool) -> void:
	rec.lock.visible = false
	rec.light.visible = false
	var pp = _player_pos()
	var near: bool = animate and pp != null and Vector2(pp.x - rec.pos.x, pp.z - rec.pos.z).length() < SHOW_RANGE
	if not near:
		_builder.pose_lid(rec.node, true)
		return
	_builder.animate_lid(rec.node)
	if game.get("audio") != null:
		game.audio.play_sfx("chest_open", rec.pos)
	if game.get("fx") != null:
		game.fx.burst(rec.pos + Vector3(0.0, 0.45, 0.0), tier_color(str(rec.tier)).lerp(Color(1.0, 0.85, 0.55), 0.5), 1.4)
	if game.has_method("save_now"):
		game.save_now()


# ------------------------------------------------------------------ E and F

# The chest E and F would act on: within REACH on the flat and on the same level.
func _nearest() -> Dictionary:
	var pp = _player_pos()
	if pp == null:
		return {}
	var best := {}
	var best_d := REACH
	for id in order:
		var rec: Dictionary = recs[id]
		if absf(pp.y - rec.pos.y) > 2.2:
			continue
		var d := Vector2(pp.x - rec.pos.x, pp.z - rec.pos.z).length()
		if d < best_d:
			best_d = d
			best = rec
	return best


func _has_key(rec: Dictionary) -> bool:
	if not (str(rec.tier) in KEY_TIERS):
		return false
	var inv = game.get("inventory")
	return inv != null and inv.has(KEY_ITEM)


func prompt() -> String:
	var rec := _nearest()
	if rec.is_empty() or rec.opened:
		return ""
	var svc = game.service
	var st: Dictionary = ChestActions.chest_state(svc, str(rec.id))
	if bool(st.opened):
		return ""
	var wait: int = int(st.locked_until) - int(svc.now.call())
	var text: String
	if wait > 0:
		text = "Hòm đang khóa (%d giây)" % mini(wait, maxi(int(DataStore.table("chests").get("lock_seconds", 60)), 1))
	else:
		text = "E · Mở khóa hòm (%s)" % PuzzleHost.KIND_NAMES.get(str(rec.kind), "Hòm khóa")
	if _has_key(rec):
		text += " · F · Dùng Chìa vạn năng"
	return text


# Synchronous: the panel opens in a coroutine that is started and left running.
func interact() -> bool:
	var rec := _nearest()
	if rec.is_empty() or rec.opened:
		return false
	var host = game.get("puzzle_host")
	if host == null:
		return false
	if host.is_open():
		return true
	Callable(host, "open").call(game, str(rec.id))
	return true


# F: spend a Chìa vạn năng on the chest in reach. False (F goes on to the
# flashlight) when there is no such chest or no usable key.
func use_key() -> bool:
	var rec := _nearest()
	if rec.is_empty() or rec.opened or not _has_key(rec):
		return false
	if _key_busy:
		return true
	_key_busy = true
	Callable(self, "_key_run").call(str(rec.id))
	return true


func _key_run(id: String) -> void:
	var r: Dictionary = await game.service.request("chest_key", {"id": id})
	_key_busy = false
	if not bool(r.get("ok", false)) and game.has_method("_toast"):
		match str(r.get("error", "")):
			"key_too_weak":
				game._toast("Chìa này chỉ mở hòm Thường và Tốt.")
			"opened":
				game._toast("Hòm đã mở rồi.")
			_:
				game._toast("Không dùng được chìa ở đây.")


# ------------------------------------------------------------------ clue props

# The props of the chest's Khóa số xoay, as tagged nodes (meta "clue" = {true,
# prop, order, room}); `true_only` leaves the false clues out.
func clue_nodes(id: String, true_only := false) -> Array:
	var out: Array = []
	if not recs.has(id) or recs[id].clues == null:
		return out
	for n in (recs[id].clues as Node).find_children("*", "Node3D", true, false):
		if n.has_meta("clue") and (not true_only or bool(n.get_meta("clue")["true"])):
			out.append(n)
	return out


# The carved numerals of the chest's true clues, by digit position.
func numerals(id: String) -> Array:
	var out: Array = []
	if not recs.has(id) or recs[id].clues == null:
		return out
	var found := {}
	for n in (recs[id].clues as Node).find_children("*", "Label3D", true, false):
		if n.has_meta("order"):
			found[int(n.get_meta("order"))] = n.text
	var keys := found.keys()
	keys.sort()
	for k in keys:
		out.append(found[k])
	return out




func _build_clues(rec: Dictionary, svc) -> void:
	_drips = _drips.filter(func(d): return d.chest != rec.id)
	if rec.clues != null:
		(rec.clues as Node).free()
		rec.clues = null
	if str(rec.kind) != "khoa_so":
		return
	var full := PuzzleRules.generate(str(rec.kind), str(rec.tier), [rec.seed, rec.id, int(rec.attempt)])
	var clues: Array = full.get("_clues", [])
	if clues.is_empty():
		return
	var root := Node3D.new()
	root.name = "Manh mối %s" % rec.id
	add_child(root)
	rec.clues = root
	var room := _room(str(rec.room))
	var decoy_room := _decoy_room(rec)
	var taken: Array = [Vector2(rec.pos.x, rec.pos.z)]
	var taken_decoy: Array = []
	var used_walls: Array = [] # wall points already carved: the next marker keeps clear
	for c in clues:
		var is_true: bool = bool(c["true"])
		var r: Dictionary = room if is_true else decoy_room
		if r.is_empty():
			continue
		var list: Array = taken if is_true else taken_decoy
		var at := _place(r, str(c.text), list, rec)
		list.append(Vector2(at.x, at.z))
		var toward := Vector3(float(r.c[0]) - at.x, 0.0, float(r.c[1]) - at.z)
		var dir_c := toward.normalized() if toward.length() > 0.2 else Vector3.BACK
		var group := Node3D.new()
		group.name = "%s x%d" % [c.prop, int(c.count)]
		root.add_child(group)
		var meta := {"true": is_true, "prop": str(c.prop), "order": int(c.order), "room": str(r.id), "at": at}
		var wall := _find_wall(at, used_walls) if (is_true or str(c.prop) == "notch") else {"ok": false}
		var notch_top := 0.0
		match str(c.prop):
			"bat": _bats(group, at, dir_c, int(c.count), meta)
			"drip": _drips_group(group, at, int(c.count), meta, str(rec.id))
			"notch": notch_top = _notches(group, at, dir_c, int(c.count), meta, wall)
			_: _pebbles(group, at, dir_c, int(c.count), meta)
		if is_true:
			_numeral(group, at, dir_c, int(c.order), str(c.prop), int(c.count), wall, notch_top)


# A room other than the chest's own, off the path to the camp and the mouth; the
# same for the same chest and attempt.
func _decoy_room(rec: Dictionary) -> Dictionary:
	var eligible: Array = []
	for r in cave.meta.get("rooms", []):
		if str(r.id) in [str(rec.room), "cua_hang", "trai"]:
			continue
		eligible.append(r)
	if eligible.is_empty():
		return {}
	var h := str(rec.id).hash() + int(rec.attempt)
	return eligible[absi(h) % eligible.size()]


# Where a clue group goes: the part of the room its wording points at, moved to
# the nearest flat, roomy floor that is clear of the groups already there (first
# dead flat for anything rigid, then a little rougher if the room has none).
func _place(room: Dictionary, text: String, taken: Array, rec: Dictionary) -> Vector3:
	var c := Vector2(float(room.c[0]), float(room.c[1]))
	var half := Vector2(float(room.size[0]), float(room.size[1])) * 0.5
	var r := half * 0.6
	var zone := c
	if "đông" in text:
		zone = c + Vector2(r.x, 0.0)
	elif "cửa hang" in text or "lối vào" in text:
		zone = c + Vector2(0.0, r.y)
	elif "bên trái" in text:
		zone = c + Vector2(-r.x, 0.0)
	elif "giữa phòng" in text:
		zone = c
	elif "cạnh chiếc hòm" in text:
		var fr: Vector3 = rec.facing
		zone = Vector2(rec.pos.x, rec.pos.z) + Vector2(-fr.z, fr.x) * 1.5 + Vector2(fr.x, fr.z) * 0.6
	elif "chân vách" in text:
		zone = c + Vector2(0.0, -r.y)
	else:
		var a := float(absi(text.hash()) % 628) / 100.0
		zone = c + Vector2(cos(a) * r.x * 0.7, sin(a) * r.y * 0.7)
	var floor_ref := float(room.floor)
	var best := Vector2.INF
	for tol in [FLAT_TOL, 0.25]:
		for ring in range(0, 9):
			var rad := float(ring) * 0.4
			var steps := 1 if ring == 0 else 12
			for k in steps:
				var ang := TAU * float(k) / float(steps) + float(ring) * 0.5
				var q := zone + Vector2(cos(ang), sin(ang)) * rad
				if _fits(q, floor_ref, taken, float(tol)):
					best = q
					break
			if best != Vector2.INF:
				break
		if best != Vector2.INF:
			break
	if best == Vector2.INF:
		best = zone
	var f: float = cave.floor_at(best.x, best.y)
	return Vector3(best.x, f if not is_nan(f) else floor_ref, best.y)


# On the room's floor, roomy, clear of the other groups and flat within `tol`
# over a 0.5 m ring round the point.
func _fits(q: Vector2, floor_ref: float, taken: Array, tol: float) -> bool:
	var f: float = cave.floor_at(q.x, q.y)
	if is_nan(f) or absf(f - floor_ref) > 1.0:
		return false
	for t in taken:
		if q.distance_to(t) < 1.5:
			return false
	for k in 8:
		var a := TAU * float(k) / 8.0
		var ff: float = cave.floor_at(q.x + cos(a) * 0.5, q.y + sin(a) * 0.5)
		if is_nan(ff) or absf(ff - f) > tol:
			return false
	return true


# The lowest floor under a footprint of radius `r` round `p` (a rigid piece sits
# on it, sunk a little, so no edge hovers).
func _flat_base(p: Vector3, r: float) -> float:
	var lo := INF
	for k in 9:
		var q := p if k == 0 else p + Vector3(cos(TAU * float(k) / 8.0), 0.0, sin(TAU * float(k) / 8.0)) * r
		var f: float = cave.floor_at(q.x, q.z)
		if not is_nan(f):
			lo = minf(lo, f)
	return lo if lo != INF else p.y


# The nearest cave wall within WALL_REACH of a floor point: {ok, point (on the
# rock, at eye height), normal (horizontal, into the room)}. Found by walking
# out along 16 rays over the floor map until it ends or steps; refined with a
# physics ray on the cave rock once the tree is up.
func _find_wall(at: Vector3, used: Array) -> Dictionary:
	var best := {"ok": false}
	var best_d := WALL_REACH
	for k in 16:
		var dir := Vector3(cos(TAU * float(k) / 16.0), 0.0, sin(TAU * float(k) / 16.0))
		var d := 0.3
		var hit := -1.0
		while d <= best_d:
			var q := at + dir * d
			var f: float = cave.floor_at(q.x, q.z)
			if is_nan(f) or absf(f - at.y) > 0.6:
				hit = d
				break
			d += 0.15
		if hit > 0.0 and hit < best_d:
			best_d = hit
			best = {"ok": true, "dist": hit, "normal": -dir}
	if not bool(best.ok):
		return best
	# slide along the wall until clear of the markers already there
	var tangent: Vector3 = (best.normal as Vector3).cross(Vector3.UP)
	for off in [0.0, 1.4, -1.4, 2.8, -2.8]:
		var o: Vector3 = at + tangent * float(off)
		var fo: float = cave.floor_at(o.x, o.z)
		if is_nan(fo) or absf(fo - at.y) > 0.6:
			continue
		var pt: Vector3 = o - (best.normal as Vector3) * (float(best.dist) - 0.05) + Vector3(0.0, 1.2, 0.0)
		var nrm: Vector3 = best.normal
		if is_inside_tree():
			var from: Vector3 = o + Vector3(0.0, 1.2, 0.0)
			var q2 := PhysicsRayQueryParameters3D.create(from, from - nrm * (float(best.dist) + 0.8), CAVE_LAYER)
			var res := get_world_3d().direct_space_state.intersect_ray(q2)
			if res.is_empty() or absf((res.normal as Vector3).y) > 0.7:
				continue
			pt = res.position
			nrm = res.normal
			nrm.y = 0.0
			nrm = nrm.normalized()
		var clear := true
		for u in used:
			if (u as Vector3).distance_to(pt) < 1.25:
				clear = false
		if clear:
			used.append(pt)
			return {"ok": true, "point": pt, "normal": nrm}
	return {"ok": false}


func _tag(n: Node3D, meta: Dictionary) -> void:
	n.set_meta("clue", meta)


func _at(p: Vector3) -> Vector3:
	var f: float = cave.floor_at(p.x, p.z)
	return Vector3(p.x, f if not is_nan(f) else p.y, p.z)


# Bats: small dark bats hanging head-down in a cluster from short spurs of rock,
# their perch at most 3 m over the floor, with two tiny red eyes so a torch
# finds them.
func _bats(group: Node3D, at: Vector3, dir_c: Vector3, n: int, meta: Dictionary) -> void:
	var cols := mini(n, 3)
	var side := dir_c.cross(Vector3.UP).normalized()
	var dark := _mat("bat", Color(0.13, 0.11, 0.12), 1.0)
	var rock := _mat("rock3", Color(0.4, 0.37, 0.33), 1.0)
	var eye_mat := StandardMaterial3D.new()
	eye_mat.albedo_color = Color(1.0, 0.25, 0.12)
	eye_mat.emission_enabled = true
	eye_mat.emission = Color(1.0, 0.22, 0.1)
	eye_mat.emission_energy_multiplier = 4.0
	for i in n:
		var cx := float(i % cols) - float(cols - 1) * 0.5
		var cz := float(floori(float(i) / float(cols)))
		var p := at + side * cx * 0.42 + dir_c * cz * 0.42 + Vector3(sin(float(i) * 2.1) * 0.06, 0.0, cos(float(i) * 1.7) * 0.06)
		var f: float = cave.floor_at(p.x, p.z)
		var floor_y: float = f if not is_nan(f) else at.y
		var ceil_y: float = cave.ceil_at(p.x, p.z)
		var top: float = ceil_y if not is_nan(ceil_y) else floor_y + 4.0
		var perch := minf(top - 0.25, floor_y + 3.0 - 0.12 * float(i % 2))
		# the rock spur from the ceiling down to the perch
		if top - perch > 0.3:
			var spur := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.09
			cm.bottom_radius = 0.02
			cm.height = top + 0.1 - perch
			cm.radial_segments = 6
			spur.mesh = cm
			spur.material_override = rock
			spur.position = Vector3(p.x, perch + cm.height * 0.5, p.z)
			group.add_child(spur)
		var bat := Node3D.new()
		bat.name = "Dơi"
		bat.position = Vector3(p.x, perch, p.z)
		bat.rotation.y = atan2(dir_c.x, dir_c.z) + sin(float(i) * 1.3) * 0.5
		group.add_child(bat)
		_tag(bat, meta)
		var body := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.06
		sm.height = 0.2
		sm.radial_segments = 8
		sm.rings = 4
		body.mesh = sm
		body.material_override = dark
		body.position = Vector3(0.0, -0.11, 0.0)
		bat.add_child(body)
		for sx in [-1.0, 1.0]:
			var wing := MeshInstance3D.new()
			var pm := PrismMesh.new()
			pm.size = Vector3(0.05, 0.2, 0.012)
			wing.mesh = pm
			wing.material_override = dark
			wing.position = Vector3(sx * 0.07, -0.11, 0.0)
			wing.rotation_degrees = Vector3(0.0, 0.0, 180.0 + sx * 12.0)
			bat.add_child(wing)
			var eye := MeshInstance3D.new()
			eye.name = "Mắt trái" if sx < 0.0 else "Mắt phải"
			var em := SphereMesh.new()
			em.radius = 0.014
			em.height = 0.028
			em.radial_segments = 6
			em.rings = 3
			eye.mesh = em
			eye.material_override = eye_mat
			eye.position = Vector3(sx * 0.026, -0.17, 0.048)
			bat.add_child(eye)


# Water drops: each falls from a small stalactite into a puddle, one after the
# other, so all n are in the air at any moment.
func _drips_group(group: Node3D, at: Vector3, n: int, meta: Dictionary, chest: String) -> void:
	var cols := mini(n, 3)
	var side := Vector3.RIGHT
	var wet := _mat("puddle", Color(0.16, 0.2, 0.22), 0.25, 0.0)
	at.y = _flat_base(at, 0.5)
	var drop_mat := StandardMaterial3D.new()
	drop_mat.albedo_color = Color(0.7, 0.9, 1.0)
	drop_mat.emission_enabled = true
	drop_mat.emission = Color(0.55, 0.85, 1.0)
	drop_mat.emission_energy_multiplier = 1.8
	var puddle := MeshInstance3D.new()
	var dm := CylinderMesh.new()
	dm.top_radius = 0.34 + 0.05 * float(cols)
	dm.bottom_radius = dm.top_radius
	dm.height = 0.01
	dm.radial_segments = 14
	puddle.mesh = dm
	puddle.material_override = wet
	puddle.position = at + Vector3(0.0, 0.01, 0.0)
	group.add_child(puddle)
	for i in n:
		var cx := float(i % cols) - float(cols - 1) * 0.5
		var cz := float(floori(float(i) / float(cols))) - 0.3
		var p := at + side * cx * 0.32 + Vector3(0.0, 0.0, cz * 0.32)
		var ceil_y: float = cave.ceil_at(p.x, p.z)
		var ceil_top: float = ceil_y if not is_nan(ceil_y) else at.y + 4.0
		var tip := maxf(at.y + 2.1, ceil_top - 1.8)
		var spike := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.1
		cm.bottom_radius = 0.0
		cm.height = ceil_top + 0.15 - tip
		cm.radial_segments = 6
		spike.mesh = cm
		spike.material_override = _mat("rock3", Color(0.4, 0.37, 0.33), 1.0)
		spike.position = Vector3(p.x, tip + cm.height * 0.5, p.z)
		group.add_child(spike)
		var drop := MeshInstance3D.new()
		drop.name = "Giọt nước"
		var sm := SphereMesh.new()
		sm.radius = 0.03
		sm.height = 0.09
		sm.radial_segments = 8
		sm.rings = 4
		drop.mesh = sm
		drop.material_override = drop_mat
		drop.position = Vector3(p.x, tip - 0.1, p.z)
		group.add_child(drop)
		_tag(drop, meta)
		_drips.append({"node": drop, "top": tip - 0.06, "floor": at.y + 0.03, "period": 1.7, "phase": float(i) / float(n), "chest": chest})


# Tally grooves: dark thin strips cut into the nearest wall (a groove per count),
# at the height of a child's eyes; with no wall within reach, on a low flat stone
# sunk into the floor. Returns the height of the top of the tally over the floor.
func _notches(group: Node3D, at: Vector3, dir_c: Vector3, n: int, meta: Dictionary, wall: Dictionary) -> float:
	var groove_mat := _mat("groove", Color(0.03, 0.03, 0.03), 1.0)
	if bool(wall.ok):
		var holder := Node3D.new()
		holder.name = "Vạch khắc"
		group.add_child(holder)
		var nrm: Vector3 = wall.normal
		var pt: Vector3 = wall.point
		pt.y = at.y + 1.05
		holder.position = pt + nrm * 0.035
		holder.basis = Basis.looking_at(-nrm, Vector3.UP)
		for i in n:
			var g := MeshInstance3D.new()
			var qm := QuadMesh.new()
			qm.size = Vector2(0.028, 0.42)
			g.mesh = qm
			g.material_override = groove_mat
			g.position = Vector3((float(i) - float(n - 1) * 0.5) * 0.09, 0.0, 0.0)
			holder.add_child(g)
			_tag(g, meta)
		return 1.05 + 0.21
	var width := 0.22 + 0.09 * float(n)
	var stone := _marker_stone(group, at, Vector3(width, 0.1, 0.34), atan2(dir_c.x, dir_c.z))
	for i in n:
		var g := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(0.028, 0.26)
		g.mesh = qm
		g.material_override = groove_mat
		g.rotation_degrees.x = -90.0
		g.position = Vector3((float(i) - float(n - 1) * 0.5) * 0.09, 0.055, 0.0)
		stone.add_child(g)
		_tag(g, meta)
	return 0.0


# Round white pebbles laid in a row (rows of five).
func _pebbles(group: Node3D, at: Vector3, dir_c: Vector3, n: int, meta: Dictionary) -> void:
	var side := dir_c.cross(Vector3.UP).normalized()
	var cols := mini(n, 5)
	var white := _mat("pebble", Color(0.88, 0.87, 0.8), 0.75)
	for i in n:
		var cx := float(i % cols) - float(cols - 1) * 0.5
		var cz := float(floori(float(i) / float(cols)))
		var p := at + side * cx * 0.21 + dir_c * cz * 0.24 + Vector3(sin(float(i) * 3.1) * 0.03, 0.0, cos(float(i) * 2.3) * 0.03)
		var pb := MeshInstance3D.new()
		pb.name = "Sỏi trắng"
		var sm := SphereMesh.new()
		sm.radius = 0.065
		sm.height = 0.13
		sm.radial_segments = 10
		sm.rings = 5
		pb.mesh = sm
		pb.material_override = white
		pb.scale = Vector3(1.0, 0.68, 0.92)
		pb.rotation.y = float(i) * 1.7
		pb.position = _at(p) + Vector3(0.0, 0.045, 0.0)
		group.add_child(pb)
		_tag(pb, meta)


# A low flat marker stone sunk into the floor (no tilt, a few centimetres proud):
# `size` is width, height, depth; its +z faces `yaw`. Returns the stone node.
func _marker_stone(group: Node3D, at: Vector3, size: Vector3, yaw: float) -> Node3D:
	var base := _flat_base(at, maxf(size.x, size.z) * 0.5)
	var stone := Node3D.new()
	stone.name = "Đá đánh dấu"
	stone.position = Vector3(at.x, base - 0.05 + size.y * 0.5, at.z)
	stone.rotation.y = yaw
	group.add_child(stone)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat("rock2", Color(0.24, 0.22, 0.2), 1.0)
	stone.add_child(mi)
	return stone


# A pale round plaque with a dark rim (+z faces out): the Roman numeral sits on
# it, so it cannot be mistaken for a tally groove or for a clue of its own (plan
# 4b I2). The Label3D is added by the caller.
func _numeral_plaque(parent: Node3D) -> void:
	var disc := MeshInstance3D.new()
	disc.name = "Bảng số"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.2
	cm.bottom_radius = 0.2
	cm.height = 0.03
	cm.radial_segments = 24
	disc.mesh = cm
	disc.material_override = _mat("plaque", Color(0.8, 0.74, 0.58), 0.85)
	disc.rotation_degrees.x = 90.0 # its axis along +z, out of the wall (or up from the stone)
	parent.add_child(disc)
	var rim := MeshInstance3D.new()
	rim.name = "Viền số"
	var tm := TorusMesh.new()
	tm.inner_radius = 0.185
	tm.outer_radius = 0.225
	tm.rings = 24
	tm.ring_segments = 6
	rim.mesh = tm
	rim.material_override = _mat("plaque_rim", Color(0.16, 0.11, 0.06), 0.9)
	rim.rotation_degrees.x = 90.0
	rim.position = Vector3(0.0, 0.0, 0.004)
	parent.add_child(rim)


# The Roman numeral of a true clue: which digit the group is. Cut dark on a pale
# round plaque on the nearest wall (beside the tally for grooves, at the same
# height, never above it), or, with no wall within reach, on a low flat stone at
# the side of the group.
func _numeral(group: Node3D, at: Vector3, dir_c: Vector3, order: int, prop: String, count: int, wall: Dictionary, notch_top: float) -> void:
	var text := roman(order + 1)
	var label := Label3D.new()
	label.name = "Số %s" % text
	label.text = text
	label.font_size = 96
	label.pixel_size = 0.0034
	label.modulate = Color(0.04, 0.035, 0.03, 1.0) # dark on the pale plaque
	label.outline_size = 0
	label.shaded = true
	label.set_meta("order", order)
	if bool(wall.ok):
		var nrm: Vector3 = wall.normal
		var pt: Vector3 = wall.point
		var basis := Basis.looking_at(-nrm, Vector3.UP)
		if notch_top > 0.0:
			# beside the tally row, level with it
			pt.y = at.y + 1.05
			pt += nrm.cross(Vector3.UP).normalized() * (0.045 * float(maxi(count - 1, 0)) + 0.42)
		else:
			pt.y = at.y + 1.35
		var plaque := Node3D.new()
		plaque.name = "Bảng số %s" % text
		plaque.position = pt + nrm * 0.05
		plaque.basis = basis
		group.add_child(plaque)
		_numeral_plaque(plaque)
		label.position = Vector3(0.0, 0.0, 0.025)
		plaque.add_child(label)
		label.set_meta("wall_pos", plaque.position)
		return
	var side := dir_c.cross(Vector3.UP).normalized()
	var reach := 0.55
	match prop:
		"notch":
			reach = (0.22 + 0.09 * float(count)) * 0.5 + 0.4
		"pebble":
			reach = 0.21 * float(mini(count, 5)) * 0.5 + 0.4
		"bat", "drip":
			reach = 0.42 * float(mini(count, 3)) * 0.5 + 0.4
	var stone := _marker_stone(group, at + side * reach, Vector3(0.46, 0.1, 0.46), atan2(dir_c.x, dir_c.z))
	var plaque := Node3D.new()
	plaque.name = "Bảng số %s" % text
	plaque.position = Vector3(0.0, 0.052, 0.0)
	plaque.rotation_degrees.x = -90.0 # lying on the stone's top, upright for someone coming from the room's centre
	stone.add_child(plaque)
	_numeral_plaque(plaque)
	label.position = Vector3(0.0, 0.0, 0.025)
	plaque.add_child(label)

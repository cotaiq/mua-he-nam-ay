extends Node3D
# game/life/activities/ArcheryRange.gd — Bãi tập cung, behind the school
# beside the abandoned manor (spec: Phần 1). A bamboo shooting shelter, three
# straw targets at 10 / 20 / 30 m, a net behind them, a wind flag and a record
# board. Inside the range arrows are free (no mui_ten spent, an arrow in a
# target goes back to the quiver after 3 s) and the whole flight path shows.
#
# The board (E) offers four challenges (rules and medals in ArcheryRules +
# assets/data/archery.json, rewards through the service's archery_result):
#   tinh  10 shots at the 20 m target, ring points
#   lac   10 shots at the 20 m target sliding side to side
#   bong  8 balloons over the range, 45 s: balloons + seconds left if all popped
#   gio   10 shots at the 30 m target in a crosswind that changes every arrow
# The frame comes from assets/places.json: bai_tap_cung (the middle of the
# shooting line) and bai_tap_cung_huong (a point the range shoots toward).
# Archery asks arrow_hit() every arrow step (targets and balloons move, so the
# range answers, not the physics) and wind_at() for the drift.

signal finished(challenge: String, score: int)

const ArcheryRules = preload("res://game/core/ArcheryRules.gd")
const ArrowRules = preload("res://game/life/activities/ArrowRules.gd")
const Places = preload("res://game/Places.gd")
const UiKit = preload("res://game/life/UiKit.gd")

const LANES := [{"w": -3.2, "s": 10.0}, {"w": 0.0, "s": 20.0}, {"w": 3.2, "s": 30.0}]
const CHALLENGE_LANE := {"tinh": 1, "lac": 1, "gio": 2}
const FACE_R := 0.6
const FACE_Y := 1.25
const FACE_Z := 0.14 # the painted face, in front of the straw boss (local +Z faces the shooter)
const BALLOON_R := 0.28
const SLIDE := 2.5 # m each way, the "lac" target
const SLIDE_RATE := 0.8 # rad/s
const WIND_MAX := 3.0
const BOARD_REACH := 2.4
const LEAVE_GRACE := 1.5 # s outside the shooting box before a challenge is called off
const AREA := Rect2(-5.0, -8.0, 40.0, 16.0) # (s, w): the whole range
const ZONE := Rect2(-3.0, -5.5, 4.5, 11.0) # (s, w): the shooting box

const PROMPT := "E · Bãi tập cung (chọn bài thi)"
const PROMPT_QUIT := "E · Bỏ bài thi"

var game
var service_override = null # tests
var origin := Vector3.ZERO
var fwd := Vector2(0.0, -1.0)
var right := Vector2(1.0, 0.0)
var targets: Array = [] # {node: Node3D, base: Vector3, lane: int, marker: Label3D}
var balloons: Array = [] # {node: Node3D, base: Vector3, phase: float, alive: bool}
var board: Node3D
var board_label: Label3D
var flag_pivot: Node3D
var wind_label: Label3D
var hud_label: Label

var challenge := ""
var score := 0
var shots_left := 0
var time_left := 0.0
var popped := 0
var wind := Vector3.ZERO
var _t := 0.0
var _await_land := false
var _out_t := 0.0
var _finish_in := -1.0
var rng := RandomNumberGenerator.new()
var _face_tex: Texture2D


# The ground the range needs free of world flora: [centre, forward, half
# (along, across)], the area with a few metres of margin (SceneRebuilder
# hands it to WorldFlora.keep_clear before any cell is built).
static func clear_zone() -> Array:
	var o := Places.xz("bai_tap_cung")
	var a := Places.xz("bai_tap_cung_huong")
	var f := (a - o).normalized() if (a - o).length() > 0.01 else Vector2(0.0, -1.0)
	var c := o + f * (AREA.position.x + AREA.size.x * 0.5)
	return [c, f, Vector2(AREA.size.x * 0.5 + 4.0, AREA.size.y * 0.5 + 4.0)]


func _clear_plants() -> void:
	if game == null or not is_inside_tree():
		return
	var n := preload("res://game/world/AreaClear.gd").clear(game.get("scene_root") if game.get("scene_root") != null else get_parent(), clear_zone(), [self])
	if n > 0:
		print("ARCHERY RANGE cleared %d plants" % n)


func setup(g) -> void:
	game = g
	name = "ArcheryRange"
	rng.randomize()
	var o := Places.xz("bai_tap_cung")
	var a := Places.xz("bai_tap_cung_huong")
	setup_at(Vector3(o.x, 0.0, o.y), Vector3(a.x, 0.0, a.y))
	if game.has_method("register_interactable"):
		game.register_interactable(self)
	# the crowns and shrubs the scene grew here go (twice: the valley forest and
	# the mountain vegetation may still be coming in on the first frame)
	for wait in [0.5, 6.0]:
		get_tree().create_timer(wait).timeout.connect(_clear_plants)
	print("ARCHERY RANGE at (%.1f, %.1f), shooting toward (%.1f, %.1f)" % [o.x, o.y, a.x, a.y])


# The range's frame and everything in it (tests call this with a fake game).
func setup_at(o: Vector3, aim: Vector3) -> void:
	var d := Vector2(aim.x - o.x, aim.z - o.z)
	fwd = d.normalized() if d.length() > 0.01 else Vector2(0.0, -1.0)
	right = Vector2(-fwd.y, fwd.x)
	origin = Vector3(o.x, _ground(o.x, o.z), o.z)
	_build()


# --- frame --------------------------------------------------------------------

func _ground(x: float, z: float) -> float:
	return float(game._ground_height(x, z)) if game != null and game.has_method("_ground_height") else 0.0


func world(s: float, w: float, h := 0.0) -> Vector3:
	var x := origin.x + fwd.x * s + right.x * w
	var z := origin.z + fwd.y * s + right.y * w
	return Vector3(x, _ground(x, z) + h, z)


func local(p: Vector3) -> Vector2:
	var d := Vector2(p.x - origin.x, p.z - origin.z)
	return Vector2(d.dot(fwd), d.dot(right))


func _yaw_facing_shooter() -> float:
	return atan2(-fwd.x, -fwd.y) # local +Z toward the shooting line


func inside(p: Vector3) -> bool:
	return AREA.has_point(local(p))


func in_zone(p: Vector3) -> bool:
	return ZONE.has_point(local(p))


func free_ammo(p: Vector3) -> bool:
	return inside(p)


func running() -> String:
	return challenge


func wind_at(p: Vector3) -> Vector3:
	return wind if challenge == "gio" and inside(p) else Vector3.ZERO


# --- arrows -------------------------------------------------------------------

# The first target face or balloon the arrow step a -> b passes, as
# {t (0..1 along the step), pos, node (to stick the arrow to), score, kind,
# lane / balloon}; {} if none.
func arrow_hit(a: Vector3, b: Vector3) -> Dictionary:
	var best := {}
	var best_t := 2.0
	for i in targets.size():
		var tg: Dictionary = targets[i]
		var node: Node3D = tg.node
		var inv := node.global_transform.affine_inverse()
		var la := inv * a
		var lb := inv * b
		if la.z < FACE_Z or lb.z >= FACE_Z:
			continue
		var t := (la.z - FACE_Z) / maxf(la.z - lb.z, 0.0001)
		var lp := la.lerp(lb, t)
		var d := Vector2(lp.x, lp.y - FACE_Y).length()
		if d > FACE_R + 0.04 or t >= best_t:
			continue
		best_t = t
		best = {"t": t, "pos": a.lerp(b, t), "node": node, "score": ArcheryRules.ring_score(minf(d, FACE_R), FACE_R), "kind": "target", "lane": i}
	for j in balloons.size():
		var bl: Dictionary = balloons[j]
		if not bool(bl.alive):
			continue
		var c: Vector3 = (bl.node as Node3D).global_position
		if not ArrowRules.hits_sphere(a, b, c, BALLOON_R):
			continue
		var cp := ArrowRules.closest_on_segment(c, a, b)
		var t := a.distance_to(cp) / maxf(a.distance_to(b), 0.0001)
		if t < best_t:
			best_t = t
			best = {"t": t, "pos": cp, "node": null, "score": 0, "kind": "balloon", "balloon": j}
	return best


# Archery: an arrow struck what arrow_hit() returned. Returns {score, pop}.
func on_hit(hit: Dictionary, _arrow: Node3D, dist: float) -> Dictionary:
	_await_land = false
	if str(hit.kind) == "balloon":
		var bl: Dictionary = balloons[int(hit.balloon)]
		bl.alive = false
		(bl.node as Node3D).visible = false
		popped += 1
		if game != null and game.get("fx") != null:
			game.fx.confetti(hit.pos, 0.5)
		if game != null and game.get("audio") != null:
			game.audio.play_sfx("pop", hit.pos)
		_float_text(hit.pos, "BỤP!", Color(1.0, 0.9, 0.5))
		if challenge == "bong" and popped >= balloons.size():
			_finish_in = 0.4
		_refresh_hud()
		return {"score": 0, "pop": true}
	var pts := int(hit.score)
	var counts: bool = challenge != "" and CHALLENGE_LANE.get(challenge, -1) == int(hit.lane)
	if counts:
		score += pts
	_float_text(hit.pos + Vector3(0.0, 0.35, 0.0), (str(pts) if pts > 0 else "Trượt vòng") + ("" if dist < 1.0 else "  ·  %d m" % roundi(dist)), _score_colour(pts))
	_refresh_hud()
	return {"score": pts, "pop": false}


# Archery: an arrow left the string (free practice or a challenge).
func on_shot(from: Vector3) -> void:
	if challenge == "" or challenge == "bong" or not in_zone(from):
		return
	shots_left = maxi(0, shots_left - 1)
	_await_land = true
	_refresh_hud()


# --- challenges ---------------------------------------------------------------

func start(id: String) -> bool:
	if challenge != "" or not (id in ArcheryRules.CHALLENGES):
		return false
	var c := ArcheryRules.challenge(id)
	challenge = id
	score = 0
	popped = 0
	_out_t = 0.0
	_finish_in = -1.0
	shots_left = int(c.get("shots", 0))
	time_left = float(c.get("time", 0.0))
	wind = Vector3.ZERO
	if id == "bong":
		_spawn_balloons(int(c.get("balloons", 8)))
	if id == "gio":
		_new_wind()
	for i in targets.size():
		(targets[i].marker as Label3D).visible = CHALLENGE_LANE.get(id, -1) == i
	_toast("%s: bắt đầu!" % str(c.get("name", id)))
	_refresh_hud()
	return true


func cancel(why := "Đã bỏ bài thi.") -> void:
	if challenge == "":
		return
	_end_challenge()
	_toast(why)


func _end_challenge() -> void:
	challenge = ""
	wind = Vector3.ZERO
	_finish_in = -1.0
	for tg in targets:
		(tg.marker as Label3D).visible = false
		(tg.node as Node3D).global_position = tg.base
	for bl in balloons:
		(bl.node as Node3D).queue_free()
	balloons.clear()
	_refresh_hud()


# The final score (the balloons: one a balloon, plus the seconds left if all popped).
func final_score() -> int:
	if challenge == "bong":
		return popped + (int(time_left) if popped >= balloons.size() and balloons.size() > 0 else 0)
	return score


func _finish() -> void:
	var id := challenge
	var s := final_score()
	_end_challenge()
	finished.emit(id, s)
	var svc = service_override if service_override != null else (game.get("service") if game != null else null)
	if svc != null:
		await svc.request("archery_result", {"challenge": id, "score": s})
	if game != null and game.get("quest_tracker") != null:
		game.quest_tracker.notify({"type": "win", "target": "archery_any"})
	_refresh_board()


func _new_wind() -> void:
	var across := Vector3(right.x, 0.0, right.y)
	wind = across * rng.randf_range(-WIND_MAX, WIND_MAX)
	if wind_label != null:
		var v := wind.dot(across)
		wind_label.text = "Gió %s %.1f m/s" % ["→" if v > 0.0 else "←", absf(v)]


func _spawn_balloons(n: int) -> void:
	var colours := [Color(0.95, 0.25, 0.25), Color(0.25, 0.55, 0.95), Color(0.98, 0.8, 0.2), Color(0.4, 0.85, 0.35), Color(0.85, 0.4, 0.9)]
	for i in n:
		var s := rng.randf_range(12.0, 28.0)
		var w := rng.randf_range(-5.0, 5.0)
		var base := world(s, w, rng.randf_range(1.6, 3.4))
		var node := Node3D.new()
		node.name = "Balloon%d" % i
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = BALLOON_R
		sm.height = BALLOON_R * 2.3
		mi.mesh = sm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = colours[i % colours.size()]
		mat.roughness = 0.35
		mat.clearcoat_enabled = true
		mi.material_override = mat
		node.add_child(mi)
		var string := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.004
		cm.bottom_radius = 0.004
		cm.height = 0.7
		string.mesh = cm
		string.position = Vector3(0.0, -BALLOON_R - 0.35, 0.0)
		node.add_child(string)
		add_child(node)
		node.global_position = base
		balloons.append({"node": node, "base": base, "phase": rng.randf() * TAU, "alive": true})


# --- frame --------------------------------------------------------------------

func _process(delta: float) -> void:
	if game == null:
		return
	_t += delta
	# the flag swings to the wind (a calm flap outside the "gio" challenge)
	if flag_pivot != null:
		var w := wind.length()
		var yaw := atan2(wind.x, wind.z) if w > 0.05 else _yaw_facing_shooter() + PI * 0.5
		flag_pivot.global_rotation = Vector3(0.0, yaw - PI * 0.5, -lerpf(1.2, 0.05, clampf(w / WIND_MAX, 0.0, 1.0)) + sin(_t * 7.0) * 0.06)
	if challenge == "":
		return
	if challenge == "lac":
		var tg: Dictionary = targets[1]
		(tg.node as Node3D).global_position = (tg.base as Vector3) + Vector3(right.x, 0.0, right.y) * SLIDE * sin(_t * SLIDE_RATE)
	if challenge == "bong":
		time_left = maxf(0.0, time_left - delta)
		for bl in balloons:
			if bool(bl.alive):
				(bl.node as Node3D).global_position = (bl.base as Vector3) + Vector3(0.0, sin(_t * 1.3 + float(bl.phase)) * 0.35, 0.0)
		if time_left <= 0.0 and _finish_in < 0.0:
			_finish_in = 0.01
		_refresh_hud()
	var archery = game.get("archery")
	var in_flight: bool = archery != null and not (archery.flying as Array).is_empty()
	if challenge == "gio" and _await_land and not in_flight:
		_await_land = false
		_new_wind()
	if challenge != "bong" and shots_left <= 0 and not in_flight and _finish_in < 0.0:
		_finish_in = 0.6
	# walking off the shooting line calls the challenge off
	var p: Vector3 = game.player.global_position if game.get("player") != null else origin
	_out_t = 0.0 if in_zone(p) else _out_t + delta
	if _out_t > LEAVE_GRACE:
		cancel("Ra khỏi vạch bắn: bài thi bị hủy.")
		return
	if _finish_in >= 0.0:
		_finish_in -= delta
		if _finish_in < 0.0:
			_finish()


# --- interactable (the record board) --------------------------------------------

func priority() -> int:
	return 10


func _near_board() -> bool:
	if game == null or game.get("player") == null or board == null:
		return false
	var p: Vector3 = game.player.global_position
	return Vector2(p.x - board.global_position.x, p.z - board.global_position.z).length() < BOARD_REACH


func prompt() -> String:
	if not _near_board():
		return ""
	return PROMPT_QUIT if challenge != "" else PROMPT


func interact() -> bool:
	if not _near_board():
		return false
	if challenge != "":
		cancel()
		return true
	var panel := preload("res://game/life/activities/ArcheryRangePanel.gd").new()
	var hud = game.get_node_or_null("HUD")
	if hud != null:
		hud.root.add_child(panel)
	else:
		game.add_child(panel)
	panel.open(game, self)
	return true


# Records for the board and the panel: id -> {best, medal}.
func records() -> Dictionary:
	var out := {}
	var svc = service_override if service_override != null else (game.get("service") if game != null else null)
	for id: String in ArcheryRules.CHALLENGES:
		var r = svc.state.get_at("profile/flags/archery/" + id, {}) if svc != null and svc.get("state") != null else {}
		out[id] = r if r is Dictionary else {}
	return out


# --- HUD bits -----------------------------------------------------------------

func _toast(text: String) -> void:
	if game != null and game.has_method("_toast"):
		game._toast(text)


func _refresh_hud() -> void:
	if game == null:
		return
	if challenge == "":
		if hud_label != null:
			hud_label.visible = false
		return
	if hud_label == null:
		var hud = game.get_node_or_null("HUD")
		if hud == null:
			return
		hud_label = UiKit.label(hud, "", 20, Color(1.0, 0.95, 0.85), 600)
		hud_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		hud_label.position.y = 150.0 # under the quest compass pill
		hud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hud_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
		hud_label.add_theme_constant_override("outline_size", 6)
		hud.root.add_child(hud_label)
	var name_ := str(ArcheryRules.challenge(challenge).get("name", challenge))
	if challenge == "bong":
		hud_label.text = "%s  ·  %d/%d bóng  ·  còn %d s" % [name_, popped, balloons.size(), ceili(time_left)]
	else:
		hud_label.text = "%s  ·  %d điểm  ·  còn %d mũi" % [name_, score, shots_left]
	hud_label.visible = true


func _score_colour(pts: int) -> Color:
	match pts:
		10:
			return Color(1.0, 0.82, 0.2)
		8:
			return Color(1.0, 0.35, 0.3)
		6:
			return Color(0.4, 0.7, 1.0)
		0:
			return Color(0.8, 0.8, 0.8)
	return Color(1, 1, 1)


func _float_text(at: Vector3, text: String, colour: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 56
	l.pixel_size = 0.004
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.modulate = colour
	l.outline_size = 10
	add_child(l)
	l.global_position = at
	var tw := l.create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "global_position", at + Vector3(0.0, 0.8, 0.0), 1.1)
	tw.tween_property(l, "modulate:a", 0.0, 1.1).set_delay(0.4)
	tw.chain().tween_callback(l.queue_free)


func _refresh_board() -> void:
	if board_label == null:
		return
	var rec := records()
	var lines := ["BÃI TẬP CUNG", ""]
	for id: String in ArcheryRules.CHALLENGES:
		var r: Dictionary = rec.get(id, {})
		var medal := {"dong": "  ● Đồng", "bac": "  ● Bạc", "vang": "  ● Vàng"}.get(str(r.get("medal", "")), "") as String
		lines.append("%s: %s%s" % [str(ArcheryRules.challenge(id).get("name", id)), str(r.get("best", "—")), medal])
	board_label.text = "\n".join(lines)


# --- building -----------------------------------------------------------------

func _build() -> void:
	var wood := _mat(Color(0.45, 0.32, 0.2), 0.85)
	var bamboo := _mat(Color(0.72, 0.62, 0.36), 0.7)
	var thatch := _mat(Color(0.42, 0.34, 0.2), 1.0)
	var straw := _mat(Color(0.8, 0.66, 0.36), 1.0)
	var yaw := _yaw_facing_shooter()
	var face_basis := Basis(Vector3.UP, yaw)
	# the shooting shelter: a bamboo deck, four posts, a thatched roof
	var deck_c := world(-0.9, 0.0, 0.0)
	_box(Vector3(12.0, 0.12, 3.6), deck_c + Vector3(0.0, 0.06, 0.0), face_basis, bamboo, true)
	for sw in [-5.6, 5.6]:
		for ss in [-2.4, 0.5]:
			_box(Vector3(0.14, 2.5, 0.14), world(ss, sw, 1.25), face_basis, bamboo, true)
	var roof := _box(Vector3(12.6, 0.06, 4.2), world(-0.95, 0.0, 2.55), face_basis * Basis(Vector3.RIGHT, -0.18), thatch, false)
	roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# the shooting line, painted on the deck's edge
	_box(Vector3(11.0, 0.02, 0.08), world(0.0, 0.0, 0.13), face_basis, _mat(Color(0.95, 0.95, 0.92), 0.6), false)
	# targets
	_face_tex = _make_face_texture()
	for i in LANES.size():
		var lane: Dictionary = LANES[i]
		targets.append(_build_target(float(lane.s), float(lane.w), face_basis, wood, straw))
	# the net behind them
	var net_c := world(33.5, 0.0, 0.0)
	var net := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(12.0, 3.2)
	net.mesh = q
	var nm := StandardMaterial3D.new()
	nm.albedo_texture = _make_net_texture()
	nm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	nm.alpha_scissor_threshold = 0.4
	nm.cull_mode = BaseMaterial3D.CULL_DISABLED
	nm.uv1_scale = Vector3(24.0, 6.4, 1.0)
	nm.albedo_color = Color(0.2, 0.25, 0.2)
	net.material_override = nm
	add_child(net)
	net.global_transform = Transform3D(face_basis, net_c + Vector3(0.0, 1.6, 0.0))
	for nw in [-6.0, 0.0, 6.0]:
		_box(Vector3(0.12, 3.4, 0.12), world(33.5, nw, 1.7), face_basis, wood, true)
	_box(Vector3(12.0, 3.2, 0.2), net_c + Vector3(0.0, 1.6, 0.0), face_basis, null, true) # catches the arrows
	# the wind flag
	var pole_at := world(15.0, -6.5, 0.0)
	_box(Vector3(0.08, 4.0, 0.08), pole_at + Vector3(0.0, 2.0, 0.0), Basis.IDENTITY, _mat(Color(0.85, 0.85, 0.82), 0.4), true)
	flag_pivot = Node3D.new()
	add_child(flag_pivot)
	flag_pivot.global_position = pole_at + Vector3(0.0, 3.85, 0.0)
	var flag := MeshInstance3D.new()
	var fq := BoxMesh.new()
	fq.size = Vector3(0.9, 0.4, 0.01)
	flag.mesh = fq
	flag.material_override = _mat(Color(0.95, 0.3, 0.2), 0.8)
	flag.position = Vector3(0.45, -0.2, 0.0)
	flag_pivot.add_child(flag)
	wind_label = Label3D.new()
	wind_label.text = ""
	wind_label.font_size = 48
	wind_label.pixel_size = 0.005
	wind_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	wind_label.outline_size = 8
	add_child(wind_label)
	wind_label.global_position = pole_at + Vector3(0.0, 4.4, 0.0)
	# the record board, at the right end of the shelter
	board = Node3D.new()
	board.name = "RecordBoard"
	add_child(board)
	board.global_transform = Transform3D(face_basis.rotated(Vector3.UP, PI), world(-1.2, 7.0, 0.0))
	var post_l := _box(Vector3(0.1, 1.8, 0.1), Vector3.ZERO, Basis.IDENTITY, wood, false)
	post_l.reparent(board, false)
	post_l.position = Vector3(-0.6, 0.9, 0.0)
	var post_r := _box(Vector3(0.1, 1.8, 0.1), Vector3.ZERO, Basis.IDENTITY, wood, false)
	post_r.reparent(board, false)
	post_r.position = Vector3(0.6, 0.9, 0.0)
	var plank := _box(Vector3(1.5, 1.0, 0.06), Vector3.ZERO, Basis.IDENTITY, _mat(Color(0.55, 0.4, 0.25), 0.9), false)
	plank.reparent(board, false)
	plank.position = Vector3(0.0, 1.4, 0.0)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.5, 1.9, 0.2)
	cs.shape = bs
	body.add_child(cs)
	board.add_child(body)
	body.position = Vector3(0.0, 0.95, 0.0)
	board_label = Label3D.new()
	board_label.font_size = 40
	board_label.pixel_size = 0.0028
	board_label.modulate = Color(1.0, 0.96, 0.85)
	board_label.outline_size = 6
	board_label.position = Vector3(0.0, 1.4, 0.04)
	board.add_child(board_label)
	_refresh_board()


func _build_target(s: float, w: float, face_basis: Basis, wood: Material, straw: Material) -> Dictionary:
	var node := Node3D.new()
	node.name = "Target%dm" % int(s)
	add_child(node)
	var base := world(s, w, 0.0)
	node.global_transform = Transform3D(face_basis, base)
	# the straw boss and its painted face
	var boss := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = FACE_R + 0.06
	cm.bottom_radius = FACE_R + 0.06
	cm.height = 0.26
	boss.mesh = cm
	boss.material_override = straw
	boss.transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, FACE_Y, 0.0))
	node.add_child(boss)
	var face := MeshInstance3D.new()
	var fq := QuadMesh.new()
	fq.size = Vector2(FACE_R * 2.0, FACE_R * 2.0)
	face.mesh = fq
	var fm := StandardMaterial3D.new()
	fm.albedo_texture = _face_tex
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	fm.roughness = 0.9
	face.material_override = fm
	face.position = Vector3(0.0, FACE_Y, FACE_Z - 0.005)
	node.add_child(face)
	# an A-frame of three poles
	for leg: Array in [[-0.45, 0.25], [0.45, 0.25], [0.0, -0.45]]:
		var top := Vector3(0.0, FACE_Y + 0.2, 0.0)
		var foot := Vector3(float(leg[0]), 0.0, float(leg[1]))
		var mi := MeshInstance3D.new()
		var pc := CylinderMesh.new()
		pc.top_radius = 0.035
		pc.bottom_radius = 0.04
		pc.height = top.distance_to(foot)
		mi.mesh = pc
		mi.material_override = wood
		var up := (top - foot).normalized()
		var side := up.cross(Vector3.FORWARD).normalized() if absf(up.z) < 0.95 else Vector3.RIGHT
		mi.transform = Transform3D(Basis(side, up, side.cross(up)), (top + foot) * 0.5)
		node.add_child(mi)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.3, FACE_Y + 0.7, 0.26)
	shape.shape = bs
	body.add_child(shape)
	body.position = Vector3(0.0, (FACE_Y + 0.7) * 0.5, 0.0)
	node.add_child(body)
	# the marker over the challenge's target
	var marker := Label3D.new()
	marker.text = "▼"
	marker.font_size = 96
	marker.pixel_size = 0.005
	marker.modulate = Color(1.0, 0.82, 0.25)
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.no_depth_test = true
	marker.position = Vector3(0.0, FACE_Y + 1.0, 0.0)
	marker.visible = false
	node.add_child(marker)
	var dist := Label3D.new()
	dist.text = "%d m" % int(s)
	dist.font_size = 40
	dist.pixel_size = 0.004
	dist.position = Vector3(0.0, 0.35, 0.3)
	dist.outline_size = 6
	node.add_child(dist)
	return {"node": node, "base": base, "lane": targets.size(), "marker": marker}


func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


# A box mesh at `pos` (world) with basis `b`; with `collide` a static box too.
# A null material makes an invisible collider only.
func _box(size: Vector3, pos: Vector3, b: Basis, mat: Material, collide: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	if mat != null:
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		mi.material_override = mat
	add_child(mi)
	mi.global_transform = Transform3D(b, pos)
	if collide:
		var body := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		body.add_child(cs)
		mi.add_child(body)
	return mi


# Five rings from the rim in: white, black, blue, red, gold (2 .. 10 points).
func _make_face_texture() -> Texture2D:
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var ring_cols := [Color(0.97, 0.97, 0.95), Color(0.12, 0.12, 0.12), Color(0.2, 0.5, 0.9), Color(0.9, 0.2, 0.18), Color(1.0, 0.82, 0.18)]
	var c := (n - 1) * 0.5
	for y in n:
		for x in n:
			var d := Vector2(x - c, y - c).length() / c
			if d > 1.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var k := mini(int((1.0 - d) * 5.0), 4)
			var col: Color = ring_cols[k]
			var edge := absf(fmod(d * 5.0, 1.0))
			if edge < 0.04 or edge > 0.96:
				col = col.darkened(0.35)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _make_net_texture() -> Texture2D:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var on := x < 3 or y < 3
			img.set_pixel(x, y, Color(1, 1, 1, 1.0 if on else 0.0))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

extends Node3D
# The four traps of Hang Bí Mật (plan 4a, K3), placed by the bake's
# anchors.traps: bamboo darts (cotton-tipped, they knock back), a rolling
# boulder down the corridor, a net that drops from the roof (Space, eight
# times, to shake it off) and a swarm of bats when the torch is off. Nobody
# bleeds: a hit knocks the child back through Combat.hurt_player, costs a
# little stamina and shows a comic-book word. The rules (when, how long,
# where) are pure and live in TrapRules.gd. Never touches the inventory.

const Rules = preload("res://game/cave2/TrapRules.gd")
const WordColor := Color(1.0, 0.85, 0.3)
const DART_SPEED := 14.0
const DART_DAMAGE := 5.0
const BOULDER_WARN := 0.8
const BOULDER_FADE := 0.6
const BOULDER_R := 1.1 # the mesh is a unit ball scaled by this: rolls on a radius of 0.55 * this
const BOULDER_DAMAGE := 8.0
const NET_FALL := 0.3
const NET_SIZE := 3.0 # metres across (the brief's 3 x 3)
const NET_STAMINA := 12.0
const HIT_STAMINA := 8.0
const BATS_TIME := 6.0
const BATS_LEAVE := 1.0
const BATS_COUNT := 60
const RAY_MASK := 1

var game
var cave
var recs: Array = []
var presses := 0 # Space presses since the net came down
var _t := 0.0
var _darts: Array = [] # {node, vel, life}: the bamboo darts drawn (Combat owns the hit)
var _net: Dictionary = {} # the net that holds the player: {node, state, t, from_y}
var _sfx_known: Dictionary = {}
var _net_locked := false # this node set game.movement_locked
var _rock_mat: Material
var _net_mat: StandardMaterial3D
var _bat_mat: StandardMaterial3D
var _dart_mesh: Mesh
var _tuft_mesh: Mesh
var _dart_mat: StandardMaterial3D
var _tuft_mat: StandardMaterial3D


func setup(g, c, traps_data: Array) -> void:
	game = g
	cave = c
	name = "Traps"
	recs.clear()
	for d in traps_data:
		recs.append({"data": d, "last_fire": -1000.0, "state": "idle", "t": 0.0})


func _player_pos() -> Vector3:
	return game.player.global_position


func _dead() -> bool:
	return game.stats != null and game.stats.dead


func _v(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _word(pos: Vector3, text: String) -> void:
	if game.combat != null:
		game.combat._float_text(pos, text, WordColor)


func _toast(text: String) -> void:
	game._toast(text, true)


func _sfx(sfx_name: String, pos: Vector3) -> void:
	# a sound that is not in the audio set is skipped (AudioManager would warn)
	if not _has_sfx(sfx_name):
		return
	if game.audio != null:
		game.audio.play_sfx(sfx_name, pos)


func _has_sfx(sfx_name: String) -> bool:
	if not _sfx_known.has(sfx_name):
		_sfx_known[sfx_name] = ResourceLoader.exists("res://assets/audio/sfx/%s.mp3" % sfx_name)
	return _sfx_known[sfx_name]


func _cost_stamina(amount: float) -> void:
	if game.stats != null:
		game.stats.stamina = maxf(0.0, game.stats.stamina - amount)
		game.stats.since_stamina = 0.0 # like every drain: the regeneration pauses


# `fire` false: traps already going carry on, nothing new goes off (the
# player has left the cave).
func update(delta: float, fire := true) -> void:
	if game == null or game.player == null:
		return
	_t += delta
	if _net_locked and not game.movement_locked:
		_net_locked = false # somebody else let the player go
	var pp := _player_pos()
	var dead := _dead()
	for rec in recs:
		var kind := str(rec.data.kind)
		if rec.state == "idle":
			if fire and not dead and not _net_locked and Rules.triggered(rec.data, pp) and Rules.ready(float(rec.last_fire), _t, kind):
				if kind == "bats" and _torch_lit():
					continue # a lit torch: they stay asleep
				if kind == "net" and not _net.is_empty():
					continue # one net at a time
				rec.last_fire = _t
				rec.t = 0.0
				_start(rec)
		else:
			rec.t += delta
			match kind:
				"darts":
					_step_darts(rec)
				"boulder":
					_step_boulder(rec, delta)
				"net":
					_step_net(rec, delta)
				"bats":
					_step_bats(rec, delta)
	_step_dart_nodes(delta)


func _torch_lit() -> bool:
	return game.cave != null and game.cave.flashlight_lit()


func _start(rec: Dictionary) -> void:
	match str(rec.data.kind):
		"darts":
			rec.state = "darts"
			rec.shots = 0
			rec.times = Rules.dart_times()
		"boulder":
			rec.state = "warn"
			rec.warn_puffs = 0
			var s := _v(rec.data.start)
			_sfx("boulder_rumble", s)
			if game.fx != null:
				game.fx.dust(s, 1.4)
		"net":
			_start_net(rec)
		"bats":
			_start_bats(rec)


func _end(rec: Dictionary) -> void:
	rec.state = "idle"
	rec.t = 0.0
	# the cooldown counts from when the trap is over
	rec.last_fire = _t


# --- darts ---

func _step_darts(rec: Dictionary) -> void:
	var times: Array = rec.times
	while int(rec.shots) < times.size() and rec.t >= float(times[int(rec.shots)]):
		_fire_dart(rec.data, int(rec.shots) == 0)
		rec.shots = int(rec.shots) + 1
	if int(rec.shots) >= times.size():
		_end(rec)


func _fire_dart(d: Dictionary, first: bool) -> void:
	var wall := _v(d.wall)
	var dir := _v(d.dir).normalized()
	var from := wall + dir * 0.3
	if game.combat != null:
		game.combat.spawn_projectile(from, dir, DART_SPEED, DART_DAMAGE, false, false, Color(0.85, 0.75, 0.5), {"solid": true})
	_dart_visual(from, dir)
	_sfx("stick_swing", wall)
	if first:
		_word(wall + Vector3(0.0, 0.5, 0.0) + dir * 0.4, "VÈO!")
		if game.fx != null:
			game.fx.dust(wall, 0.6)


# A thin bamboo shaft with a cotton tip flying beside Combat's own (tiny)
# stone ball, so the dart can be seen; Combat decides the hit.
func _dart_visual(from: Vector3, dir: Vector3) -> void:
	if _dart_mesh == null:
		var cm := CylinderMesh.new()
		cm.top_radius = 0.012
		cm.bottom_radius = 0.012
		cm.height = 0.55
		cm.radial_segments = 6
		cm.rings = 1
		_dart_mesh = cm
		var sm := SphereMesh.new()
		sm.radius = 0.035
		sm.height = 0.07
		sm.radial_segments = 8
		sm.rings = 4
		_tuft_mesh = sm
		_dart_mat = StandardMaterial3D.new()
		_dart_mat.albedo_color = Color(0.72, 0.6, 0.3)
		_dart_mat.roughness = 0.7
		_tuft_mat = StandardMaterial3D.new()
		_tuft_mat.albedo_color = Color(0.96, 0.95, 0.9)
		_tuft_mat.roughness = 1.0
	var n := Node3D.new()
	var shaft := MeshInstance3D.new()
	shaft.mesh = _dart_mesh
	shaft.material_override = _dart_mat
	shaft.rotation.x = PI * 0.5 # the cylinder's axis (Y) along the node's -Z
	n.add_child(shaft)
	var tip := MeshInstance3D.new() # the cotton tip, leading
	tip.mesh = _tuft_mesh
	tip.material_override = _tuft_mat
	tip.position = Vector3(0.0, 0.0, -0.29)
	n.add_child(tip)
	add_child(n)
	n.global_position = from
	n.look_at(from + dir, Vector3.UP)
	_darts.append({"node": n, "vel": dir * DART_SPEED, "life": 2.2})


func _step_dart_nodes(delta: float) -> void:
	if _darts.is_empty():
		return
	var space := get_world_3d().direct_space_state
	for dv in _darts.duplicate():
		var n: Node3D = dv.node
		var from := n.global_position
		var to: Vector3 = from + dv.vel * delta
		dv.life -= delta
		var done: bool = dv.life <= 0.0
		var ray := PhysicsRayQueryParameters3D.create(from, to, RAY_MASK)
		ray.exclude = [game.player.get_rid()]
		if not done and not space.intersect_ray(ray).is_empty():
			done = true
		# it also goes when it reaches the child (Combat's ball is gone then)
		if (game.player.global_position + Vector3(0.0, 0.9, 0.0)).distance_to(to) < 0.7:
			done = true
		if done:
			n.queue_free()
			_darts.erase(dv)
		else:
			n.global_position = to


# --- rolling boulder ---

func _step_boulder(rec: Dictionary, delta: float) -> void:
	var d: Dictionary = rec.data
	var start := _v(d.start)
	var end := _v(d.end)
	if rec.state == "warn":
		# grit falls from the roof before it comes
		var puffs := int(rec.t / 0.2)
		if puffs > int(rec.warn_puffs) and game.fx != null:
			game.fx.dust(start + Vector3(randf_range(-0.6, 0.6), 0.6, randf_range(-0.4, 0.4)), 0.8)
		rec.warn_puffs = puffs
		game.cam_shake = maxf(game.cam_shake, 0.05 if _player_pos().distance_to(start) < 25.0 else 0.0)
		if rec.t >= BOULDER_WARN:
			rec.state = "roll"
			rec.t = 0.0
			rec.hit = false
			var mi := MeshInstance3D.new()
			mi.name = "Rolling boulder"
			mi.mesh = game.mountains._boulder_mesh(7, 0.55)
			mi.scale = Vector3.ONE * BOULDER_R
			mi.material_override = _rock_material()
			add_child(mi)
			mi.global_position = start
			rec.node = mi
			rec.dir = (end - start).normalized()
		return
	var mi: MeshInstance3D = rec.node
	if not is_instance_valid(mi):
		_end(rec)
		return
	var pp := _player_pos()
	if rec.state == "roll":
		var b := Rules.boulder_pos(start, end, rec.t)
		var dist := start.distance_to(b)
		mi.global_position = b
		# rolls about the horizontal axis across its way, the top going forward
		var axis: Vector3 = Vector3.UP.cross(rec.dir).normalized()
		mi.basis = Basis(axis, dist / (BOULDER_R * 0.55)) * Basis.from_scale(Vector3.ONE * BOULDER_R)
		if pp.distance_to(b) < 10.0:
			game.cam_shake = maxf(game.cam_shake, 0.15)
		if not rec.hit and not _dead() and Rules.boulder_hits(b, pp + Vector3(0.0, 0.7, 0.0)):
			var dealt := 0.0
			if game.combat != null:
				dealt = game.combat.hurt_player(BOULDER_DAMAGE, b, null, false)
			if dealt > 0.0: # not while the child is still shaken from the last hit
				rec.hit = true
				_cost_stamina(HIT_STAMINA)
				_word(pp + Vector3(0.0, 1.6, 0.0), "BỤP!")
				if game.fx != null:
					game.fx.dust(pp, 1.5)
		if b.distance_to(end) < 0.01:
			rec.state = "fade"
			rec.t = 0.0
			if game.fx != null:
				game.fx.dust(end, 1.5)
		return
	# fade: shrinks away where it stopped
	var k := clampf(1.0 - rec.t / BOULDER_FADE, 0.0, 1.0)
	mi.scale = Vector3.ONE * BOULDER_R * maxf(k, 0.001)
	if rec.t >= BOULDER_FADE:
		mi.queue_free()
		rec.erase("node")
		_end(rec)


func _rock_material() -> Material:
	if _rock_mat == null:
		var wf = preload("res://RealismWaterfall.gd").new(game.realism, game)
		_rock_mat = wf._scanned_rock()
		if _rock_mat == null:
			var sm := StandardMaterial3D.new()
			sm.albedo_color = Color(0.5, 0.48, 0.44)
			sm.roughness = 0.85
			_rock_mat = sm
	return _rock_mat


# --- net ---

func _net_material() -> StandardMaterial3D:
	if _net_mat != null:
		return _net_mat
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rope := Color(0.66, 0.53, 0.3, 1.0)
	for y in n:
		for x in n:
			# diamond cords, 2 px thick, tiling every 32 px
			if (x + y) % 32 < 2 or (x - y + n) % 32 < 2:
				img.set_pixel(x, y, rope)
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	m.emission_enabled = true # a little of its own light so the rope reads in the dark
	m.emission = Color(0.35, 0.28, 0.14)
	m.uv1_scale = Vector3(1.0, 1.0, 1.0)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_net_mat = m
	return m


# A square of net that sags at the edges like a cloth thrown over a child:
# a 14 x 14 grid, flat on top and drooping toward the rim.
func _net_mesh() -> ArrayMesh:
	var cells := 14
	var half := NET_SIZE * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in cells:
		for i in cells:
			var quad := []
			for c in [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]]:
				var x := (float(i + c[0]) / cells * 2.0 - 1.0) * half
				var z := (float(k + c[1]) / cells * 2.0 - 1.0) * half
				var r := clampf(Vector2(x, z).length() / half, 0.0, 1.0)
				quad.append(Vector3(x, -0.9 * r * r, z))
			for q in quad:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(q.x, q.z) / 0.5)
				st.add_vertex(q)
	return st.commit()


func _start_net(rec: Dictionary) -> void:
	var pp := _player_pos()
	var top: float = cave.ceil_at(pp.x, pp.z)
	var from_y := pp.y + 3.0
	if not is_nan(top):
		from_y = minf(top - 0.15, pp.y + 3.5)
	var mi := MeshInstance3D.new()
	mi.name = "Falling net"
	mi.mesh = _net_mesh()
	mi.material_override = _net_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.rotation.y = randf() * PI
	add_child(mi)
	mi.position = Vector3(pp.x, from_y, pp.z) # Traps sits at the world origin
	_net = {"node": mi, "from_y": from_y}
	rec.state = "fall"
	presses = 0
	_sfx("stick_swing", pp)


func _step_net(rec: Dictionary, delta: float) -> void:
	var mi: MeshInstance3D = _net.get("node")
	if mi == null or not is_instance_valid(mi):
		_release_net()
		_end(rec)
		return
	var pp := _player_pos()
	var hold_y := pp.y + 1.4
	if rec.state == "fall":
		var k := clampf(rec.t / NET_FALL, 0.0, 1.0)
		mi.position = Vector3(pp.x, lerpf(float(_net.from_y), hold_y, k * k), pp.z)
		if rec.t >= NET_FALL:
			rec.state = "held"
			rec.t = 0.0
			if _lock_player():
				_cost_stamina(NET_STAMINA)
				_word(pp + Vector3(0.0, 1.9, 0.0), "SỘT!")
				_toast("Bị lưới trùm! Bấm Space liên tục để thoát")
				if game.fx != null:
					game.fx.dust(pp, 1.0)
			# else: somebody else already holds the player (a dialog, a
			# lesson...): the next frame lets the net go, it cannot hold them
		return
	if rec.state == "held":
		mi.position = Vector3(pp.x, hold_y, pp.z)
		if _dead():
			_release_net()
			mi.queue_free()
			_net = {}
			_end(rec)
			return
		# escaped by Space, or the lock is not ours any more (never taken, or
		# another system let the player go): the net is done either way
		if Rules.net_escaped(presses) or not _net_locked:
			var shaken := _net_locked
			_release_net()
			if shaken:
				_word(pp + Vector3(0.0, 1.9, 0.0), "PHÙ!")
			rec.state = "off"
			rec.t = 0.0
			_net.from_y = mi.position.y
		return
	# off: the net flies up and goes
	var k2 := clampf(rec.t / 0.6, 0.0, 1.0)
	mi.position.y = float(_net.from_y) + k2 * 2.0
	mi.scale = Vector3.ONE * (1.0 - k2 * 0.9)
	if k2 >= 1.0:
		mi.queue_free()
		_net = {}
		_end(rec)


func _lock_player() -> bool:
	if not game.movement_locked:
		game.movement_locked = true
		_net_locked = true
	return _net_locked


func _release_net() -> void:
	if _net_locked:
		game.movement_locked = false
		_net_locked = false


# Freed (scene reload, cave torn down) while netted: never leave the player locked.
func _exit_tree() -> void:
	_teardown()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_teardown()


func _teardown() -> void:
	if game != null and is_instance_valid(game):
		_release_net()
	elif _net_locked:
		_net_locked = false
	if not _net.is_empty():
		var mi = _net.get("node")
		if mi != null and is_instance_valid(mi):
			mi.queue_free()
		_net = {}


func _unhandled_input(event: InputEvent) -> void:
	if not _net_locked:
		return
	if event.is_action_pressed("move_jump") and not event.is_echo():
		presses += 1
		if get_viewport() != null:
			get_viewport().set_input_as_handled()


# --- bats ---

func _bat_material() -> StandardMaterial3D:
	if _bat_mat != null:
		return _bat_mat
	var w := 64
	var h := 32
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in h:
		for x in w:
			var u := absf((float(x) + 0.5) / w * 2.0 - 1.0) # 0 at the body .. 1 at the wing tip
			var v := (float(y) + 0.5) / h * 2.0 - 1.0 # -1 top .. 1 bottom
			# wings sweep up to the tips, the lower edge scalloped between the finger bones
			var top := -0.1 - 0.85 * u
			var bottom := 0.4 - 0.95 * u + 0.28 * absf(sin(u * PI * 3.0)) * u
			var wing := u > 0.07 and v > top and v < bottom
			var body := u < 0.09 and v > -0.55 and v < 0.7
			var ears := u > 0.02 and u < 0.09 and v < -0.35 and v > -0.8
			if wing or body or ears:
				img.set_pixel(x, y, Color(0.17, 0.16, 0.2, 1.0))
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	_bat_mat = m
	return m


func _start_bats(rec: Dictionary) -> void:
	var p := GPUParticles3D.new()
	p.name = "Bat swarm"
	p.amount = BATS_COUNT
	p.lifetime = 3.0
	p.preprocess = 3.0 # a full swarm at once
	p.local_coords = true
	p.visibility_aabb = AABB(Vector3(-5, -4, -5), Vector3(10, 8, 10))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = 2.2
	pm.emission_ring_inner_radius = 1.6
	pm.emission_ring_height = 1.6
	pm.direction = Vector3(0.0, 0.0, 0.0)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.4
	pm.initial_velocity_max = 1.4
	pm.gravity = Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 1.4
	pm.turbulence_noise_scale = 2.0
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.25
	pm.scale_min = 0.9
	pm.scale_max = 1.5
	pm.color = Color.WHITE
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.34, 0.17)
	q.material = _bat_material()
	p.draw_pass_1 = q
	add_child(p)
	rec.node = p
	rec.puff = 0.0
	rec.state = "swarm"
	p.global_position = _swarm_centre()
	p.emitting = true
	_toast("Dơi bay ra! Bật đèn pin để đuổi chúng")
	_sfx("bat_flutter", _player_pos() + Vector3(0.0, 1.5, 0.0))


func _swarm_centre() -> Vector3:
	var c: Vector3 = game.camera.global_position if game.camera != null else _player_pos() + Vector3(0.0, 1.5, 0.0)
	return c + Vector3(0.0, -0.3, 0.0)


func _step_bats(rec: Dictionary, delta: float) -> void:
	var p: GPUParticles3D = rec.node
	if not is_instance_valid(p):
		_end(rec)
		return
	p.global_position = _swarm_centre()
	p.rotation.y += delta * 2.2 # the whole swarm circles the child
	rec.puff = float(rec.puff) + delta
	if rec.puff > 1.4 and rec.state == "swarm":
		rec.puff = 0.0
		_sfx("bat_flutter", _player_pos() + Vector3(0.0, 1.5, 0.0))
	if rec.state == "swarm":
		var lit := _torch_lit()
		if lit or rec.t >= BATS_TIME or _dead():
			rec.state = "leave"
			rec.t = 0.0
			if lit:
				_word(_player_pos() + Vector3(0.0, 1.9, 0.0), "Vù vù!")
		return
	# leave: they scatter outward and fade in a second
	var k := clampf(rec.t / BATS_LEAVE, 0.0, 1.0)
	p.scale = Vector3.ONE * (1.0 + k * 2.5)
	(p.process_material as ParticleProcessMaterial).color = Color(1, 1, 1, 1.0 - k)
	if k >= 1.0:
		p.queue_free()
		rec.erase("node")
		_end(rec)

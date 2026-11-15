extends Node
# Turns combat input into skills: resource costs, cooldowns and effects.
# SceneRebuilder keeps movement; this node decides whether an action is
# allowed and applies its damage through Combat.

# aimed weapons: the right mouse aims (no parry), the left fires (no swing); R reloads the marker
const AIMED := ["cung", "cung_sung", "sung_son"]
var game
var stats
var skills
var combat
var combo_step := 0
var combo_timer := 0.0
var q_down := false
var q_hold := 0.0
var spin_done := false
var double_jumped := false
var diving := false
var meditating := false
var _anim := ""
var _anim_left := 0.0
# a cast pose (SkillPoses) holds the feet still this long; PlayerController reads it
var cast_lock := 0.0
var _spin_left := 0.0 # Lốc gió: s left of the body's spin
var _spin_heading := 0.0
const SPIN_TIME := 0.9
const SPIN_TURNS := 2.0
var _no_stamina_toast := 0.0
var _no_swing_toast := 0.0
var flight_exhausted := false
var _sling_cool := 0.0
var _kick_hit_in := -1.0 # s until the flying kick lands its blow (-1: none pending)
const Weapons = preload("res://game/Weapons.gd")
const WaterJet = preload("res://game/vfx/WaterJet.gd")
const Whirlwind = preload("res://game/vfx/Whirlwind.gd")
const StarLeapFx = preload("res://game/vfx/StarLeapFx.gd")
const HealAuraFx = preload("res://game/vfx/HealAuraFx.gd")
const BambooShield = preload("res://game/vfx/BambooShield.gd")
const FanGust = preload("res://game/vfx/FanGust.gd")
const LEAP_BODY_Y := 0.9 # the trail rides the child's chest, not the feet
# Định thân pháp (plan 4b M6): learnt from the cave's technique pages. Key Y (G is
# the shield). It stands the nearest crook in front still and ties it on the spot.
const DINH_THAN_UNLOCK := "skill_dinh_than"
const DINH_THAN_COST := 30.0
const DINH_THAN_COOLDOWN := 20.0
const DINH_THAN_RANGE := 8.0
const DINH_THAN_HALF_ANGLE := 45.0
const FAN_ID := "quat_ba_tieu"
var dinh_than_left := 0.0 # s until Định thân pháp can be cast again
var _fan_left := 0.0 # s until the fan can be swung again
var dmg_buff := 1.0 # Hào quang hồi phục's damage multiplier, read by Combat._apply
var _leap_pending := false
var _leap_air := 0.0
var _leap_time := 0.0
var _leap_fx: Node3D = null
var _whirl_fx: Node3D = null
var _whirl_left := 0.0
var _whirl_tick := 0.0
var _aura_fx: Node3D = null
var _heal_left := 0.0
var _heal_rate := 0.0
var _buff_left := 0.0
var _fly_fx: Node3D = null
var _fly_left := 0.0
var _fly_tick := 0.0
var _shield_fx: Node3D = null


func setup(scene, s, k, c) -> void:
	game = scene
	stats = s
	skills = k
	combat = c
	name = "PlayerSkills"
	if not InputMap.has_action("act_fan"):
		InputMap.add_action("act_fan")


func _play(anim: String, seconds: float) -> void:
	_anim = anim
	_anim_left = seconds


# A cast pose: the clip plays and the feet stay planted while it does.
func _cast(anim: String, seconds: float) -> void:
	_play(anim, seconds)
	cast_lock = maxf(cast_lock, seconds)


# Lốc gió: the child turns SPIN_TURNS times on the spot with the arms out and
# ends facing the way it started.
func _tick_spin(delta: float) -> void:
	if _spin_left <= 0.0:
		return
	_spin_left = maxf(0.0, _spin_left - delta)
	var k := 1.0 - _spin_left / SPIN_TIME
	var e := k * k * (3.0 - 2.0 * k)
	game.heading_angle = wrapf(_spin_heading + TAU * SPIN_TURNS * e, -PI, PI)


# Public entry point for other controllers (Home, SceneRebuilder's use_item)
# that want to force the player's next clip without reaching into the
# private _play (Task 15).
func play_clip(anim: String, seconds: float) -> void:
	_play(anim, seconds)


func anim_override() -> String:
	if stats.dead:
		return "Death01"
	if _anim_left > 0.0:
		return _anim
	if meditating:
		return "Sitting_Idle"
	return ""


func hurt_anim() -> void:
	_play("Hit_Chest", 0.35)


func _forward() -> Vector3:
	return Vector3(sin(game.heading_angle), 0.0, cos(game.heading_angle))


func _aim() -> Vector3:
	var p: Vector3 = game.player.global_position
	var t: Node3D = combat.nearest_target(p, _forward())
	if t != null:
		var d := t.global_position - p
		game.heading_angle = atan2(d.x, d.z)
	return _forward()


func _tired() -> void:
	if _no_stamina_toast <= 0.0:
		game._toast("Hết thể lực!")
		_no_stamina_toast = 1.5


func process_input(delta: float) -> void:
	skills.tick(delta)
	combo_timer -= delta
	_anim_left -= delta
	cast_lock = maxf(0.0, cast_lock - delta)
	_tick_spin(delta)
	_no_stamina_toast -= delta
	_no_swing_toast -= delta
	_sling_cool -= delta
	_tick_dinh_than(delta)
	_tick_fan(delta)
	_tick_leap(delta)
	_tick_whirl(delta)
	_tick_heal(delta)
	_tick_fireflies(delta)
	_tick_shield_fx()
	if _kick_hit_in >= 0.0:
		_kick_hit_in -= delta
		if _kick_hit_in < 0.0:
			_kick_land()
	var moving: bool = Vector2(game.player.velocity.x, game.player.velocity.z).length() > 0.3
	var _was_meditating := meditating
	meditating = Input.is_action_pressed("act_meditate") and skills.rank("meditate") > 0 and game.player.is_on_floor() and not game.flying and not moving and not stats.dead and not game.movement_locked
	if meditating and not _was_meditating and game.audio != null:
		game.audio.play_sfx("meditate", game.player)
	stats.meditate_chi = skills.v("meditate", "chi")
	stats.meditate_hp = skills.v("meditate", "hp")
	# Airborne regen covers jumps, falls and the tired glide after flight
	# stamina runs out; flapping flight itself drains instead.
	var airborne: bool = not game.player.is_on_floor() and (not game.flying or flight_exhausted)
	stats.tick(delta, moving and not Input.is_action_pressed("move_run"), meditating, airborne)
	if game.player.is_on_floor():
		double_jumped = false
	if stats.dead:
		return
	if game.movement_locked or game.sea_swimming or (game.has_method("_bike_riding") and game._bike_riding()):
		# A farm clip / sleep fade / school seat owns the player (final fix
		# FI1): no swing, spin, parry or shield, and a Q held from before
		# the lock must not fire on release.
		q_down = false
		return
	if not game.climbing.is_empty():
		return # Q/R/G while climbing belong to the tree controls
	if Input.is_action_just_pressed("act_fan") and game.inventory.has(FAN_ID):
		game.equip(FAN_ID, false)
		if game.equipped == FAN_ID:
			fan_swing()
	# The stick swing only makes sense bare-handed or with the stick equipped
	# (Task 1 of 3b) — a rod/bow/hoe/watering can in hand can't also swing.
	# The input map keeps act_attack on Q alone (mouse events removed —
	# clicking the world must not swing); the right-mouse clause is a second
	# line of defense so a re-added mouse binding still can't swing while the
	# right mouse is dragging the camera or drawing the bow.
	var atk_just := Input.is_action_just_pressed("act_attack") and (not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))
	var atk_held := Input.is_action_pressed("act_attack") and (not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT))
	var can_swing: bool = Weapons.is_melee(game.equipped)
	if Weapons.is_ranged(game.equipped):
		if atk_just:
			_sling()
		can_swing = false
	elif atk_just and not can_swing and not (game.equipped in AIMED):
		# a rod/hoe/can/torch in hand: drop it for the stick (or bare hands)
		# and swing at once, instead of refusing mid-fight
		game.equip("gay", false)
		if game.equipped != "gay":
			game.equip("tay_khong", false)
		can_swing = Weapons.is_melee(game.equipped)
	if atk_just and not can_swing and not Weapons.is_ranged(game.equipped) and _no_swing_toast <= 0.0:
		game._toast("Cầm gậy hoặc tay không để đánh")
		_no_swing_toast = 2.0
	if atk_just and can_swing:
		q_down = true
		q_hold = 0.0
		spin_done = false
	if q_down and atk_held:
		q_hold += delta
		if not spin_done and q_hold >= 0.35 and skills.rank("spin") > 0:
			spin_done = true
			_spin()
	if q_down and not atk_held:
		q_down = false
		if not spin_done:
			if game.roll_left > 0.0 and skills.rank("launch") > 0:
				_launch()
			else:
				_combo()
	# Parry answers its R key only (mouse events removed from act_parry —
	# the right mouse must stay free for camera drag and bow_draw, which the
	# AIMED clause below still guards as insurance).
	if Input.is_action_just_pressed("act_parry") and (not (game.equipped in AIMED) or (Input.is_physical_key_pressed(KEY_R) and game.equipped != "sung_son")):
		_parry()
	if Input.is_action_just_pressed("act_shield"):
		_shield()
	if Input.is_action_just_pressed("act_quake"):
		_quake()
	if Input.is_action_just_pressed("act_kick") and game.activity.is_empty():
		_kick()
	if Input.is_action_just_pressed("act_dinh_than"):
		try_dinh_than()
	if Input.is_action_just_pressed("act_star_leap"):
		_star_leap()
	if Input.is_action_just_pressed("act_whirlwind"):
		_whirlwind()
	if Input.is_action_just_pressed("act_water"):
		_water_bridge()
	if Input.is_action_just_pressed("act_heal"):
		_heal_aura()
	if Input.is_action_just_pressed("act_fireflies"):
		_fireflies()


func _combo() -> void:
	var w: Dictionary = Weapons.of(game.equipped)
	if w.has("lift"):
		fan_swing() # Quạt Ba Tiêu: a gust, not a combo
		return
	if not stats.spend_stamina(skills.v("combo", "cost") * float(w.get("cost", 1.0))):
		_tired()
		return
	combo_step = combo_step + 1 if combo_timer > 0.0 and combo_step < 3 else 1
	combo_timer = float(w.get("combo_window", 0.8))
	var dmg: float = [16.0, 20.0, skills.v("combo", "dmg")][combo_step - 1] * float(w.get("dmg", 1.0))
	var tags := {"stick": true}
	if combo_step == 3 and skills.rank("combo") >= 3:
		tags["stagger"] = true
	var p: Vector3 = game.player.global_position
	var reach := float(w.get("reach", 2.6))
	var fwd := _aim()
	combat.hit_arc(p, fwd, reach, float(w.get("arc", 80.0)) * 0.5 + 40.0, dmg, (2.5 if combo_step == 3 else 1.0) * float(w.get("push", 1.0)), tags)
	_play(String(w.get("clip", "Sword_Attack")), 0.45)
	_trail(fwd, reach * 0.85, combo_step)
	game._stick_swing()


# The arc ribbon along a swing: alternating sides per combo step, the finisher
# a little higher and brighter.
func _trail(fwd: Vector3, reach: float, step: int) -> void:
	if game.fx == null:
		return
	var w: Dictionary = Weapons.of(game.equipped)
	if str(w.get("clip", "")).begins_with("Punch"):
		_punch_fx(fwd, step)
		return
	var yaw := atan2(fwd.x, fwd.z) + (0.35 if step % 2 == 1 else -0.35)
	var col: Color = w.get("trail", Color(1.0, 0.92, 0.72, 0.8))
	game.fx.slash(game.player.global_position + Vector3(0.0, 1.0 if step < 3 else 1.25, 0.0), yaw, reach, col)


const PUNCH_LAND := 0.12 # s from the key to the fist at full reach in Punch_Cross


# A fist punch: the impact shows at the fist, at the moment the arm is out
# (left/right hand alternate per combo step, the finisher hits harder).
func _punch_fx(fwd: Vector3, step: int) -> void:
	var f := Vector3(fwd.x, 0.0, fwd.z).normalized()
	var side := f.cross(Vector3.UP) * (0.12 if step % 2 == 1 else -0.12)
	var k := 1.35 if step == 3 else 1.0
	var land := func() -> void:
		if game.fx == null or game.player == null:
			return
		var p: Vector3 = game.player.global_position
		game.fx.punch(p + Vector3(0.0, 0.95, 0.0) + f * 0.7 + side, f, k)
	if is_inside_tree():
		get_tree().create_timer(PUNCH_LAND).timeout.connect(land)
	else:
		land.call()


func _spin() -> void:
	if not skills.is_ready("spin"):
		return
	if not stats.spend_stamina(skills.v("spin", "cost")):
		_tired()
		return
	skills.trigger("spin")
	var w: Dictionary = Weapons.of(game.equipped)
	var r := float(w.get("spin_r", 3.0))
	combat.hit_sphere(game.player.global_position, r, skills.v("spin", "dmg") * float(w.get("dmg", 1.0)), 3.0 * float(w.get("push", 1.0)), {"stick": true})
	_play("Sword_Attack", 0.6)
	if game.fx != null:
		var col: Color = w.get("trail", Color(1.0, 0.92, 0.72, 0.8))
		for k in 3:
			game.fx.slash(game.player.global_position + Vector3(0.0, 0.9, 0.0), game.heading_angle + TAU * k / 3.0, r * 0.9, col, 0.3)
	game.cam_shake = maxf(game.cam_shake, 0.15)
	game._stick_swing()


func _launch() -> void:
	if not skills.is_ready("launch") or not stats.spend_stamina(skills.v("launch", "cost")):
		return
	skills.trigger("launch")
	combat.hit_arc(game.player.global_position, _aim(), 2.4, 60.0, skills.v("launch", "dmg"), 1.0, {"stick": true, "launch": true, "stagger": true})
	_play("Punch_Cross", 0.4)


func _parry() -> void:
	if not skills.is_ready("parry"):
		return
	if not stats.spend_stamina(skills.v("parry", "cost")):
		_tired()
		return
	skills.trigger("parry")
	combat.parry_until = combat.clock + skills.v("parry", "window")
	_play("Sword_Idle", 0.35)


func _shield() -> void:
	if skills.rank("shield") <= 0:
		game._toast("Cần bí kíp Lá Chắn Tre Xanh (giải thoát Oan hồn dinh thự).")
		return
	if not skills.is_ready("shield"):
		return
	if not stats.spend_chi(skills.v("shield", "cost")):
		game._toast("Hết nội lực!")
		return
	skills.trigger("shield")
	combat.activate_shield(skills.v("shield", "absorb"))
	_cast("Skill_Guard", 0.7)
	if is_instance_valid(_shield_fx):
		_free_fx(_shield_fx)
	# bamboo culms shoot up round the child, a jade dome inside (game/vfx/BambooShield.gd)
	_shield_fx = BambooShield.start(game.scene_root, game.player)
	game._toast("Lá chắn tre xanh!")


func sprint_ok(delta: float, moving: bool) -> bool:
	if not moving:
		return false
	if stats.stamina <= 0.0:
		# Don't call drain_stamina here: it resets since_stamina every call,
		# which would hold off stamina regen forever while Shift stays held.
		_tired()
		return false
	if not stats.drain_stamina(12.0, delta):
		_tired()
		return false
	return true


func can_fly() -> bool:
	if not skills.is_ready("flight"):
		return false
	if stats.stamina < skills.FLIGHT_TAKEOFF + 2.0:
		_tired()
		return false
	return true


# Take-off: can_fly() plus the one-time stamina cost of getting airborne.
func try_take_off() -> bool:
	if not can_fly():
		return false
	stats.spend_stamina(skills.FLIGHT_TAKEOFF)
	flight_exhausted = false
	return true


# Per flying frame. False once stamina has run out: from then until the
# landing the player only glides down and nothing drains (so the regen
# delay is not reset every frame and stamina recovers on the way down).
func flight_tick(delta: float, ascending := false, boosting := false) -> bool:
	if flight_exhausted:
		return false
	if stats.stamina <= 0.0:
		flight_exhausted = true
		return false
	stats.drain_stamina(skills.flight_drain(skills.rank("flight"), ascending, boosting), delta)
	return true


func on_landed() -> void:
	flight_exhausted = false
	skills.trigger("flight")
	if diving:
		diving = false
		combat.hit_sphere(game.player.global_position, 4.0, skills.v("dive", "dmg"), 5.0, {"stagger": true})
		game.cam_shake = maxf(game.cam_shake, 0.4)


func climb_speed() -> float:
	return maxf(1.0, skills.v("climb", "speed"))


func climb_tick(delta: float) -> bool:
	return stats.drain_stamina(skills.v("climb", "drain"), delta)


func try_dash() -> bool:
	if not skills.is_ready("dash"):
		return false
	if not stats.spend_stamina(skills.v("dash", "cost")):
		_tired()
		return false
	skills.trigger("dash")
	combat.invulnerable_until = combat.clock + 0.3
	game.roll_speed = skills.v("dash", "dist") / game.ROLL_TIME
	if game.audio != null:
		game.audio.play_sfx("dash_whoosh", game.player)
	return true


func try_double_jump() -> bool:
	if double_jumped or skills.rank("double_jump") <= 0:
		return false
	if not stats.spend_stamina(skills.v("double_jump", "cost")):
		_tired()
		return false
	double_jumped = true
	game.player.velocity.y = game.JUMP_SPEED * skills.v("double_jump", "power")
	return true


func try_dive() -> bool:
	if skills.rank("dive") <= 0 or not skills.is_ready("dive"):
		return false
	var p: Vector3 = game.player.global_position
	if p.y - game._walk_ground(p.x, p.z, p.y) < 3.0:
		return false
	if not stats.spend_stamina(skills.v("dive", "cost")):
		_tired()
		return false
	skills.trigger("dive")
	diving = true
	return true


# Tap (< 0.25 s): chi ball. Held ≥ 0.4 s: Kamehameha at the reached level.
func release_kame(hold_seconds: float) -> bool:
	if stats.dead:
		return false
	if hold_seconds < 0.25:
		if skills.rank("chi_ball") <= 0:
			game._toast("Chưởng nhanh chưa mở khóa (cấp 2).")
			return false
		if not skills.is_ready("chi_ball"):
			return false
		if not stats.spend_chi(skills.v("chi_ball", "cost")):
			game._toast("Hết nội lực!")
			return false
		skills.trigger("chi_ball")
		var from: Vector3 = game.player.global_position + Vector3(0.0, 1.2, 0.0)
		combat.spawn_projectile(from + _aim() * 0.6, _forward(), 18.0, skills.v("chi_ball", "dmg"), true, skills.rank("chi_ball") >= 3)
		_play("Spell_Simple_Shoot", 0.35)
		if game.audio != null:
			game.audio.play_sfx("chi_ball", game.player)
		return true
	var level: int = skills.kame_level(hold_seconds)
	if level == 0:
		game._toast("Khí chưa đủ — giữ K lâu hơn!")
		return false
	if not skills.is_ready("kame"):
		game._toast("Chưởng đang hồi (%.0f s)" % skills.cooldown_left("kame"))
		return false
	var cost: float = skills.KAME_COST[level - 1]
	if not stats.spend_chi(cost):
		game._toast("Hết nội lực! Cần %d để bắn cấp %d." % [int(cost), level])
		return false
	skills.trigger("kame")
	_aim()
	game._fire_kame(skills.KAME_DMG[level - 1] * skills.v("kame", "mult"), skills.KAME_WIDTH[level - 1])
	return true



# ------------------------------------------------------------ weapons / new skills
# Ná cao su: Q flings a pebble (one "soi" from the bag) at the nearest target
# ahead, lofted a little so it arcs onto it.
func _sling() -> void:
	var w: Dictionary = Weapons.of("na_cao_su")
	if _sling_cool > 0.0:
		return
	var inv = game.inventory
	if inv == null or not inv.remove(String(w.ammo), 1):
		if _no_swing_toast <= 0.0:
			game._toast("Hết đạn sỏi — mua ở sạp đồ chơi chợ phố.")
			_no_swing_toast = 2.0
		return
	if not stats.spend_stamina(float(w.cost)):
		_tired()
		return
	_sling_cool = float(w.cooldown)
	var p: Vector3 = game.player.global_position
	var from := p + Vector3(0.0, 1.3, 0.0) + _forward() * 0.4
	var t: Node3D = combat.nearest_target(p, _forward(), 22.0, 40.0)
	var speed := float(w.speed)
	const GRAV := 6.0
	var vel := _forward() * speed + Vector3(0.0, 1.2, 0.0)
	if t != null:
		var aim_at := t.global_position + Vector3(0.0, 0.5, 0.0)
		game.heading_angle = atan2(aim_at.x - p.x, aim_at.z - p.z)
		var flight := from.distance_to(aim_at) / speed
		vel = (aim_at - from) / flight + Vector3(0.0, 0.5 * GRAV * flight, 0.0)
	combat.spawn_projectile(from, vel, vel.length(), float(w.dmg), true, false, Color.WHITE, {"solid": true, "grav": GRAV})
	_play("Spell_Simple_Shoot", 0.3)
	if game.audio != null:
		game.audio.play_sfx("stick_swing", game.player)


# Chấn địa (B): a chi-fuelled ground slam: shock ring, dust, everything in
# the radius staggered and thrown back.
func _quake() -> void:
	if skills.rank("quake") <= 0:
		game._toast("Chấn địa chưa mở khóa (cấp 4, trong cây Nội công).")
		return
	if not skills.is_ready("quake") or not game.player.is_on_floor():
		return
	if not stats.spend_chi(skills.v("quake", "cost")):
		game._toast("Hết nội lực!")
		return
	skills.trigger("quake")
	var p: Vector3 = game.player.global_position
	var r: float = skills.v("quake", "radius")
	combat.hit_sphere(p, r, skills.v("quake", "dmg"), 6.5, {"stagger": true, "launch": true, "energy": true})
	_play("Punch_Cross", 0.45)
	game.cam_shake = maxf(game.cam_shake, 0.45)
	if game.fx != null:
		game.fx.ring(p + Vector3(0.0, 0.25, 0.0), r, Color(0.35, 0.65, 1.0, 0.9), 0.6)
		game.fx.ring(p + Vector3(0.0, 0.27, 0.0), r * 0.6, Color(1.0, 0.75, 0.35, 0.8), 0.45)
		for k in 6:
			var a := TAU * k / 6.0
			game.fx.dust(p + Vector3(cos(a), 0.0, sin(a)) * r * 0.55, 1.0)
	if game.audio != null:
		game.audio.play_sfx("land", game.player)


# Phi cước (Z): the dash's somersault carried further, ending in a kick that
# hits an arc ahead (stagger + big push).
func _kick() -> void:
	if skills.rank("kick") <= 0:
		game._toast("Phi cước chưa mở khóa (cấp 2, trong cây Thân pháp).")
		return
	if not skills.is_ready("kick") or not game.player.is_on_floor() or game.roll_left > 0.0 or game.flying:
		return
	if not stats.spend_stamina(skills.v("kick", "cost")):
		_tired()
		return
	skills.trigger("kick")
	_aim()
	game.roll_speed = skills.v("kick", "dist") / game.ROLL_TIME
	game.roll_left = game.ROLL_TIME
	combat.invulnerable_until = combat.clock + 0.25
	_kick_hit_in = game.ROLL_TIME * 0.8
	if game.fx != null:
		game.fx.dust(game.player.global_position, 0.8)
	if game.audio != null:
		game.audio.play_sfx("dash_whoosh", game.player)


func _kick_land() -> void:
	var p: Vector3 = game.player.global_position
	var fwd := _forward()
	var n: int = combat.hit_arc(p, fwd, 2.4, 70.0, skills.v("kick", "dmg"), 6.0, {"stagger": true})
	_play("Punch_Cross", 0.3)
	if game.fx != null:
		game.fx.slash(p + Vector3(0.0, 0.8, 0.0), atan2(fwd.x, fwd.z), 2.2, Color(1.0, 0.95, 0.85, 0.9), 0.18)
		if n > 0:
			game.cam_shake = maxf(game.cam_shake, 0.25)


# ------------------------------------------------------------ Định thân pháp (Y)
func dinh_than_unlocked() -> bool:
	var core = game.get("core")
	if core == null:
		return false
	return DINH_THAN_UNLOCK in core.data.profile.unlocks


func dinh_than_ratio() -> float:
	return clampf(dinh_than_left / DINH_THAN_COOLDOWN, 0.0, 1.0)


func _tick_dinh_than(delta: float) -> void:
	dinh_than_left = maxf(0.0, dinh_than_left - delta)


# The nearest crook (an "arrest" opponent still on its feet) within
# DINH_THAN_RANGE and DINH_THAN_HALF_ANGLE of the heading. Only Combat's
# hittables are looked at: villagers, friends and pets are not in it, and
# animals, ghosts and bees are not crooks.
func _dinh_than_target():
	var p: Vector3 = game.player.global_position
	var f := Vector2(_forward().x, _forward().z).normalized()
	var best = null
	var best_d := DINH_THAN_RANGE
	for h in combat.hittables:
		if not is_instance_valid(h) or not h.is_alive() or str(h.get("outcome")) != "arrest":
			continue
		var hp: Vector3 = combat._pos_of(h)
		var rel := Vector2(hp.x - p.x, hp.z - p.z)
		var d := rel.length()
		if d > best_d:
			continue
		if d > 0.6 and absf(rad_to_deg(f.angle_to(rel))) > DINH_THAN_HALF_ANGLE:
			continue
		if not combat.melee_height_ok(hp.y - p.y, d):
			continue
		if not combat.line_clear(p + Vector3(0.0, 1.0, 0.0), hp + Vector3(0.0, 1.0, 0.0)):
			continue # behind a wall
		best = h
		best_d = d
	return best


# "" when it worked, else why not: locked, cooldown, tired, no_target. Nothing is
# spent (no stamina, no rest time) unless a crook is caught.
func try_dinh_than() -> String:
	if not dinh_than_unlocked():
		game._toast("Chưa học Định thân pháp — gom đủ 3 trang bí kíp trong hòm hang.")
		return "locked"
	if dinh_than_left > 0.0:
		game._toast("Định thân pháp đang hồi (%.0f s)" % ceilf(dinh_than_left))
		return "cooldown"
	var t = _dinh_than_target()
	if t == null:
		game._toast("Không có kẻ gian nào trước mặt (trong 8 m).")
		return "no_target"
	if not stats.spend_stamina(DINH_THAN_COST):
		_tired()
		return "tired"
	dinh_than_left = DINH_THAN_COOLDOWN
	t.stun() # frozen where it stands ...
	# ... and tied at once, the dazed wait skipped, by the very same arrest path as
	# E next to a dazed crook: tie, toast, the officer is sent (bounty, stolen coins
	# back, the spawn slot freed). Plan 4b final fix C2.
	var police = game.get("police")
	if police != null and police.has_method("arrest"):
		police.arrest(t)
	else:
		t.tie()
	var at: Vector3 = combat._pos_of(t)
	combat.award_kn(t, at + Vector3(0.0, 1.0, 0.0)) # a caught crook gives its KN like a beaten one
	if game.fx != null:
		game.fx.ring(at + Vector3(0.0, 0.14, 0.0), 2.4, Color(1.0, 0.85, 0.2, 0.95), 1.0)
		game.fx.ring(at + Vector3(0.0, 0.16, 0.0), 1.5, Color(1.0, 0.95, 0.5, 0.9), 0.75)
	combat._float_text(at + Vector3(0.0, 1.9, 0.0), "ĐỨNG IM!", Color(1.0, 0.85, 0.2), 62)
	var d: Vector3 = at - game.player.global_position
	game.heading_angle = atan2(d.x, d.z)
	_play("Spell_Simple_Shoot", 0.4)
	game.cam_shake = maxf(game.cam_shake, 0.1)
	return ""


# ------------------------------------------------------------ Quạt Ba Tiêu (Q)
func _tick_fan(delta: float) -> void:
	_fan_left = maxf(0.0, _fan_left - delta)

func fan_ratio() -> float:
	return clampf(_fan_left / float(Weapons.of(FAN_ID).get("cooldown", 1.2)), 0.0, 1.0)


# One swing of the fan: a gust in a cone that lifts crooks and wild animals
# (Combat.fan_gust). Returns how many were lifted, or -1 when it did not swing
# (too soon after the last one, or too tired).
func fan_swing() -> int:
	var w: Dictionary = Weapons.of(FAN_ID)
	if _fan_left > 0.0:
		return -1
	if not stats.spend_stamina(float(w.get("swing_cost", 14.0))):
		_tired()
		return -1
	_fan_left = float(w.get("cooldown", 1.2))
	var fwd := _aim()
	var p: Vector3 = game.player.global_position
	var n: int = combat.fan_gust(p, fwd, float(w.reach), float(w.arc) * 0.5, float(w.lift), float(w.air_time))
	if n >= 0:
		# the gust over the gameplay cone (game/vfx/FanGust.gd)
		FanGust.cast(game, p + Vector3(0.0, 0.9, 0.0) + fwd * 0.4, fwd, float(w.reach), float(w.arc), 1.0 + 0.15 * minf(float(n), 3.0))
	if game.fx != null:
		game.fx.slash(p + Vector3(0.0, 1.1, 0.0), atan2(fwd.x, fwd.z), float(w.reach) * 0.7, w.get("trail", Color(0.6, 0.9, 0.5, 0.7)), 0.4)
		game.fx.leaf_whirl(p + fwd * 1.5 + Vector3(0.0, 0.4, 0.0), fwd, 1.0)
		game.fx.dust(p + fwd * 2.5, 0.8)
	_play(String(w.get("clip", "Sword_Attack")), 0.5)
	game.cam_shake = maxf(game.cam_shake, 0.1 + 0.05 * minf(float(n), 3.0))
	if game.has_method("_stick_swing"):
		game._stick_swing()
	return n


# ------------------------------------------------------------ vfx pack skills
# Bước Nhảy Sao (J): leap high along the aim, then a meteor landing that
# knocks everything round the touch-down point back.
func _star_leap() -> void:
	if skills.rank("star_leap") <= 0:
		game._toast("Bước Nhảy Sao chưa mở khóa (cấp 3, cây Thân pháp).")
		return
	if not skills.is_ready("star_leap") or not game.player.is_on_floor() or game.flying or game.roll_left > 0.0:
		return
	if not stats.spend_stamina(skills.v("star_leap", "cost")):
		_tired()
		return
	skills.trigger("star_leap")
	var dir := _aim()
	var dist: float = skills.v("star_leap", "dist")
	# The effect is drawn from the real jump (game/vfx/StarLeapFx.gd): a take-off burst
	# here, the trail follows the player every frame, the landing is where he lands.
	if is_instance_valid(_leap_fx):
		_free_fx(_leap_fx)
	_leap_fx = StarLeapFx.start(game.scene_root, game.player.global_position, dir)
	# Flight time at GRAVITY 16 with 9 m/s up is ~1.1 s: cover `dist` in that.
	game.player.velocity = dir * (dist / 1.1) + Vector3.UP * 9.0
	_leap_pending = true
	_leap_air = 0.0
	_leap_time = 0.0
	combat.invulnerable_until = combat.clock + 0.4
	if game.audio != null:
		game.audio.play_sfx("dash_whoosh", game.player)


# True for the whole leap (incl. the launch frame, still on the floor):
# PlayerController leaves the ballistic velocity and heading alone then.
func leaping() -> bool:
	return _leap_pending


func _tick_leap(delta: float) -> void:
	if not _leap_pending:
		return
	_leap_time += delta
	if is_instance_valid(_leap_fx):
		_leap_fx.track(game.player.global_position + Vector3(0.0, LEAP_BODY_Y, 0.0), game.player.velocity, delta)
	if stats.dead or _leap_time > 2.5: # safety: never get stuck pending
		_leap_pending = false
		if is_instance_valid(_leap_fx):
			_leap_fx.end()
		return
	if not game.player.is_on_floor():
		_leap_air += delta
		if _leap_air > 1.2: # past the arc (sailing over a dip): brake, don't glide on
			game.player.velocity.x = move_toward(game.player.velocity.x, 0.0, delta * 14.0)
			game.player.velocity.z = move_toward(game.player.velocity.z, 0.0, delta * 14.0)
		return
	if _leap_air < 0.2:
		return # still on the ground, the launch hasn't lifted yet
	_leap_pending = false
	var p: Vector3 = game.player.global_position
	var radius: float = skills.v("star_leap", "radius")
	if is_instance_valid(_leap_fx):
		var n := Vector3.UP
		if game.player.has_method("get_floor_normal"):
			n = game.player.get_floor_normal()
		_leap_fx.land(p, n, radius) # the impact sits exactly where the child touched down
	combat.hit_sphere(p, radius, skills.v("star_leap", "dmg"), 7.0, {"stagger": true, "launch": true})
	if game.fx != null:
		game.fx.dust(p, 1.2)
	game.cam_shake = maxf(game.cam_shake, 0.35)
	if game.audio != null:
		game.audio.play_sfx("land", game.player)
	_cast("Skill_Slam", 0.55) # the superhero landing: fist on the ground


# Lốc Gió Đồng Quê (L): a tornado round the player that holds enemies in with
# small tugs, then hurls them when it dies down.
func _whirlwind() -> void:
	if skills.rank("whirlwind") <= 0:
		game._toast("Lốc Gió Đồng Quê chưa mở khóa (cấp 5, cây Nội công).")
		return
	if not skills.is_ready("whirlwind") or not game.player.is_on_floor():
		return
	if not stats.spend_chi(skills.v("whirlwind", "cost")):
		game._toast("Hết nội lực!")
		return
	skills.trigger("whirlwind")
	# the funnel (game/vfx/Whirlwind.gd) is welded to the player and bursts when the hurl comes
	_whirl_fx = Whirlwind.start(game, game.player, skills.v("whirlwind", "radius"), skills.v("whirlwind", "duration"))
	_whirl_left = skills.v("whirlwind", "duration")
	_whirl_tick = 0.0
	if game.fx != null and game.fx.has_method("leaf_whirl"):
		game.fx.leaf_whirl(game.player.global_position + Vector3(0.0, 0.6, 0.0), Vector3.UP, 1.2)
	_cast("Skill_Spin", SPIN_TIME)
	_spin_left = SPIN_TIME
	_spin_heading = game.heading_angle


func _tick_whirl(delta: float) -> void:
	if _whirl_left <= 0.0:
		return
	_whiral_stop_if_dead()
	if _whirl_left <= 0.0:
		return
	_whirl_left -= delta
	_whirl_tick -= delta
	var p: Vector3 = game.player.global_position
	if _whirl_left > 0.0:
		if _whirl_tick <= 0.0:
			_whirl_tick = 0.5
			combat.hit_sphere(p, skills.v("whirlwind", "radius"), skills.v("whirlwind", "dmg"), 2.0, {"stagger": true, "energy": true})
	else:
		combat.hit_sphere(p, skills.v("whirlwind", "radius") * 1.2, skills.v("whirlwind", "dmg") * 1.5, 9.0, {"launch": true, "stagger": true})
		game.cam_shake = maxf(game.cam_shake, 0.3)
		if is_instance_valid(_whirl_fx):
			_whirl_fx.burst()
			if game.fx != null:
				game.fx.dust(p, 1.6)
		_whirl_fx = null


# Dying mid-whirl: drop the loop and let the VFX free itself at once.
func _whiral_stop_if_dead() -> void:
	if not stats.dead:
		return
	_whirl_left = 0.0
	if is_instance_valid(_whirl_fx):
		_whirl_fx.stop()
	_whirl_fx = null


# Cầu Nước (U): a water jet straight ahead that pushes enemies back. Within 4 m
# of a pond, canal or the sea it hits 30% harder.
func _water_bridge() -> void:
	if skills.rank("water_bridge") <= 0:
		game._toast("Cầu Nước chưa mở khóa (cấp 3, cây Nội công).")
		return
	if not skills.is_ready("water_bridge"):
		return
	if not stats.spend_chi(skills.v("water_bridge", "cost")):
		game._toast("Hết nội lực!")
		return
	skills.trigger("water_bridge")
	var dir := _aim()
	var p: Vector3 = game.player.global_position
	# where the palms are in Kame_Push (both hands pushed out at chest height), so the
	# water leaves the hands instead of a point in the air ahead of the face
	var origin := p + Vector3(0.0, 0.82, 0.0) + dir * 0.42
	var dmg: float = skills.v("water_bridge", "dmg")
	var vd = game.get("valley_dressing")
	var near_water := false
	if vd != null and vd.has_method("is_water"):
		for k in 8:
			var a := TAU * k / 8.0
			if vd.is_water(p.x + cos(a) * 4.0, p.z + sin(a) * 4.0):
				near_water = true
				break
	if near_water:
		dmg *= 1.3
		game._toast("Nước gần — Cầu Nước mạnh hơn!")
	# the jet (game/vfx/WaterJet.gd): where it splashes is read before the hit moves anyone
	var reach: float = skills.v("water_bridge", "reach")
	var victims: Array = WaterJet.beam_hits(_beam_targets(), origin, dir, reach, 1.6)
	var jet = WaterJet.cast(game, origin, dir, reach, 1.3 if near_water else 1.0, victims)
	# Gameplay must stop at exactly the same wall as the visible stream.
	if jet != null:
		reach = float(jet.last_plan.reach)
	combat.hit_beam(origin, dir, reach, 1.6, dmg, 10.0, {"stagger": true, "energy": true, "water": true})
	game.cam_shake = maxf(game.cam_shake, 0.2)
	if game.audio != null:
		game.audio.play_sfx("water_splash_big", game.player)
	_cast("Kame_Push", 0.85) # both palms push the water out


# [position, hit radius] of everything Combat.hit_beam could hit (for the jet's splashes).
func _beam_targets() -> Array:
	var out: Array = []
	for t in combat._targets():
		out.append([t.global_position, combat._radius_of(t)])
	return out


# Hào Quang Hồi Phục (P): a warm glow that heals over 3 s and leaves a damage
# buff (dmg_buff, applied in Combat._apply) for 10 s.
func _heal_aura() -> void:
	if skills.rank("heal_aura") <= 0:
		game._toast("Hào Quang Hồi Phục chưa mở khóa (cấp 4, cây Nội công).")
		return
	if not skills.is_ready("heal_aura"):
		return
	if not stats.spend_chi(skills.v("heal_aura", "cost")):
		game._toast("Hết nội lực!")
		return
	skills.trigger("heal_aura")
	if is_instance_valid(_aura_fx):
		_free_fx(_aura_fx)
	_aura_fx = HealAuraFx.start(game.scene_root, game.player, 3.0, 10.0)
	_heal_left = 3.0
	_heal_rate = skills.v("heal_aura", "hp") / 3.0
	dmg_buff = skills.v("heal_aura", "buff")
	_buff_left = 10.0
	_cast("Skill_Raise", 1.3)
	game._toast("Hào quang hồi phục!")


# Stops a skill VFX at once and removes it (the pack's old SkillVfx.stop
# contract): some of the effects hide themselves on stop() but stay in the
# tree, so the free is part of the contract.
func _free_fx(fx: Node3D) -> void:
	if not is_instance_valid(fx):
		return
	if fx.has_method("stop"):
		fx.stop()
	fx.queue_free()


func _tick_heal(delta: float) -> void:
	if stats.dead and is_instance_valid(_aura_fx):
		_free_fx(_aura_fx) # fainted: the glow goes out with the child
		_aura_fx = null
	if _heal_left > 0.0:
		if stats.dead:
			_heal_left = 0.0
			_free_fx(_aura_fx)
			_aura_fx = null
		else:
			_heal_left -= delta
			stats.heal(_heal_rate * delta)
	if _buff_left > 0.0:
		_buff_left -= delta
		if _buff_left <= 0.0:
			dmg_buff = 1.0


# Triệu Hồi Đom Đóm (M): a swarm of fireflies that circles the child, lights the
# surroundings (night included) and, once a second, sends a firefly flying at the
# nearest enemy in range (it deals the damage when it lands, then flies back).
# It is not a guide. The visuals are procedural: game/vfx/FireflySwarm.gd.
func _fireflies() -> void:
	if skills.rank("fireflies") <= 0:
		game._toast("Triệu Hồi Đom Đóm chưa mở khóa (cấp 6, cây Nội công).")
		return
	if not skills.is_ready("fireflies"):
		return
	if not stats.spend_chi(skills.v("fireflies", "cost")):
		game._toast("Hết nội lực!")
		return
	skills.trigger("fireflies")
	var duration: float = skills.v("fireflies", "duration")
	if is_instance_valid(_fly_fx):
		_fly_fx.queue_free() # a swarm still dispersing from the last cast
	var swarm: Node3D = preload("res://game/vfx/FireflySwarm.gd").new()
	swarm.setup()
	var root = game.get("scene_root")
	if root != null:
		root.add_child(swarm)
	swarm.begin(game.player.global_position)
	swarm.struck.connect(_on_firefly_struck)
	_fly_fx = swarm
	_fly_left = duration
	_cast("Skill_Summon", 1.1)
	_fly_tick = 0.6


func _on_firefly_struck(target, _point: Vector3, lead: bool) -> void:
	if not lead or target == null or not is_instance_valid(target):
		return
	if target.has_method("is_alive") and not target.is_alive():
		return
	combat.hit_sphere(target.global_position, 0.6, skills.v("fireflies", "dmg"), 1.5, {"energy": true})


func _tick_fireflies(delta: float) -> void:
	var swarm = _fly_fx if is_instance_valid(_fly_fx) else null
	if swarm != null:
		swarm.step(delta, game.player.global_position)
	if _fly_left <= 0.0:
		return
	if stats.dead:
		_fly_left = 0.0
		if swarm != null:
			swarm.finish()
		return
	_fly_left -= delta
	if _fly_left <= 0.0:
		if swarm != null:
			swarm.finish()
		return
	_fly_tick -= delta
	if _fly_tick > 0.0 or swarm == null:
		return
	_fly_tick = 1.0
	var p: Vector3 = game.player.global_position
	var reach: float = skills.v("fireflies", "range")
	var best = null
	var best_d := reach
	for h in combat._targets():
		var d: float = h.global_position.distance_to(p)
		if d < best_d:
			best = h
			best_d = d
	if best != null:
		swarm.dart(best)


# Lá Chắn Tre Xanh's VFX follows the player for as long as the shield holds.
func _tick_shield_fx() -> void:
	if not is_instance_valid(_shield_fx):
		_shield_fx = null
		return
	var broken: bool = combat.shield_left <= 0.0
	if stats.dead or combat.clock >= combat.shield_until or broken:
		# the culms sink back into the ground, or burst into leaves when broken
		_shield_fx.stop(broken)
		if broken and game.fx != null:
			game.fx.leaf_whirl(game.player.global_position + Vector3(0.0, 0.9, 0.0), Vector3.UP, 1.6)
		_shield_fx = null
		return


# A blow the shield soaked up (Combat): a ripple runs over the dome from that side.
func shield_struck(from: Vector3) -> void:
	if is_instance_valid(_shield_fx):
		_shield_fx.struck(from)

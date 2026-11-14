extends Node
# game/world/Wind.gd — the village's wind. One state drives everything that
# moves with it: the flags (shaders/cloth_flag.gdshader reads the global
# wind_state = (direction x, direction z, strength 0..1)) and the tree
# crowns (the foliage shader's `wind` gain).
#
# Strength follows the day: a calm dawn and night, the breeze getting up
# through the morning and peaking about 14:00, easing by dusk; on top of that
# gusts (a few incommensurate slow waves) that come and go over tens of
# seconds. The direction is the summer south-easterly, swinging slowly and
# veering a little in a gust. game.wind_dir and game.wind_strength are there
# for anything else that wants to lean on it (smoke, kites, rain ...).

const PREVAILING := 2.35 # rad, atan2(x, z) of the way it blows to: north-west
var strength := 0.4
var dir := Vector2(sin(PREVAILING), cos(PREVAILING))
var game
var _t := randf() * 100.0
var _angle := PREVAILING
var _s := 0.4


func setup(g) -> Node:
	game = g
	name = "Wind"
	_push()
	return self


func _process(delta: float) -> void:
	if game == null:
		return
	_t += delta
	var minute: float = game.minute if "minute" in game else 720.0
	var hour := minute / 60.0
	# 0.16 at 03:00 .. 0.5 at 14:00
	var diurnal := 0.33 + 0.17 * cos((hour - 14.0) / 24.0 * TAU)
	var g1 := sin(_t * 0.31) + 0.6 * sin(_t * 0.83 + 1.3) + 0.35 * sin(_t * 2.1 + 4.0)
	var gust := g1 / 1.95 # -1..1
	var target := clampf(diurnal + gust * 0.34 * (0.5 + diurnal), 0.04, 1.0)
	# a gust builds faster than it dies
	_s = lerpf(_s, target, 1.0 - exp(-delta * (1.4 if target > _s else 0.6)))
	strength = _s
	var ang_target := PREVAILING + 0.55 * sin(_t * 0.045) + 0.25 * sin(_t * 0.19 + 2.0) + 0.18 * gust
	_angle = lerp_angle(_angle, ang_target, 1.0 - exp(-delta * 0.6))
	dir = Vector2(sin(_angle), cos(_angle))
	_push()


func _push() -> void:
	RenderingServer.global_shader_parameter_set("wind_state", Vector3(dir.x, dir.y, strength))
	if game != null and game.get("foliage_material") != null:
		(game.foliage_material as ShaderMaterial).set_shader_parameter("wind", 0.55 + 1.5 * strength)

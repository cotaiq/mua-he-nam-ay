extends Node
# game/world/WorldPulse.gd (game.world_pulse, systemic pass 2026-10-28): the
# scene end of the world's consequences. It owns game.stimuli (what can be
# noticed for a moment) and the villagers' eyes (Witness), and turns what
# happens into service requests that the world remembers:
#   * the child's footsteps as "step" stimuli, louder the faster they go
#     (walking past a fox is quiet, sprinting at it is not);
#   * a zone animal subdued or driven off -> world_subdue (its zone thins out
#     and grows wary; a situation there may be settled), and a pest deed;
#   * new_day -> world_new_day (zones regrow, situations rise), then quest_repair;
#   * deeds (game.stimuli.deed_done) -> Witness.
# Requests are fire and forget; nothing here writes gameplay state.

const Stimuli = preload("res://game/world/Stimuli.gd")
const Witness = preload("res://game/life/npc/Witness.gd")
const EcologyRules = preload("res://game/core/EcologyRules.gd")

const STEP_EVERY := 0.3
const TELEPORT_SPEED := 30.0 # m/s: faster than this between two checks is a jump, not a run

var game
var stimuli: Node
var witness
var _step_t := 0.0
var _last_pos := Vector3.INF


func setup(g) -> Node:
	game = g
	name = "WorldPulse"
	stimuli = Stimuli.new().setup(g)
	add_child(stimuli)
	g.set("stimuli", stimuli)
	witness = Witness.new().setup(g)
	stimuli.deed_done.connect(func(deed: String, pos: Vector3, data: Dictionary): witness.on_deed(deed, pos, data))
	var c = g.get("combat")
	if c != null and c.has_signal("enemy_killed"):
		c.enemy_killed.connect(_on_killed)
	if g.has_signal("new_day"):
		g.new_day.connect(_on_new_day)
	return self


# How far the child's movement carries at this speed (m/s): 0 = silent.
static func step_radius(speed: float) -> float:
	if speed < 0.6:
		return 0.0
	if speed < 2.6:
		return 3.5 # walking
	if speed < 4.6:
		return 8.0 # jogging
	if speed < 8.0:
		return 13.0 # sprinting
	return 10.0 # on the bike: a rattle, not running feet


func _process(delta: float) -> void:
	var p = game.get("player")
	if not (p is Node3D) or not (p as Node3D).is_inside_tree():
		return
	_step_t += delta
	if _step_t < STEP_EVERY:
		return
	var pos: Vector3 = (p as Node3D).global_position
	if _last_pos.is_finite():
		var speed := Vector2(pos.x - _last_pos.x, pos.z - _last_pos.z).length() / _step_t
		var r := step_radius(speed)
		if r > 0.0 and speed < TELEPORT_SPEED:
			stimuli.emit("step", pos, r, "player", {"speed": speed}, 0.6)
	_last_pos = pos
	_step_t = 0.0


func _on_killed(e) -> void:
	if e == null or not is_instance_valid(e):
		return
	var kind := str(e.get("kind"))
	var zone := str(e.get("zone")) if e.get("zone") != null else ""
	var svc = game.get("service")
	if svc != null and zone != "":
		svc.request("world_subdue", {"zone": zone, "kind": kind})
	if EcologyRules.PESTS.has(kind) and stimuli != null:
		stimuli.deed("pest", (e as Node3D).global_position, {"kind": kind})


func _on_new_day(_season := {}) -> void:
	var svc = game.get("service")
	if svc == null:
		return
	await svc.request("world_new_day")
	await svc.request("quest_repair")
	# W1.13: the milestone stamps re-derive once per day (spec §4.3); the
	# album opening (AlbumPanel, W1.12) calls the same action.
	await svc.request("album_tem_sync")
	# W1.14: the 6:00 rollover closes yesterday's diary line (spec §3.3).
	await svc.request("diary_write")

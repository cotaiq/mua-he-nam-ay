extends Node
# game/world/Stimuli.gd (game.stimuli): the scene's StimulusField. Systems put
# what they make into it (emit: Combat's blows, SkillForces' blasts, LooseProps'
# breaks, the player's footsteps from WorldPulse, an enemy's bark); enemies
# read what reaches their ears on their own sense tick (game/Enemy.gd _hear).
# Deeds (a villager may judge them: "vandal", "rescue", "pest") are queued and
# handed out at the next frame at most DEEDS_PER_FRAME at a time through
# `deed_done`, so a listener is never called inside the code that did the deed.
# `--stim-log` prints every stimulus (debugging what an enemy reacted to).

signal deed_done(kind: String, pos: Vector3, data: Dictionary)

const StimulusField = preload("res://game/core/StimulusField.gd")
const DEEDS_PER_FRAME := 8

var field := StimulusField.new()
var _deeds: Array = []
var _log := false


func setup(_g = null) -> Node:
	name = "Stimuli"
	_log = "--stim-log" in OS.get_cmdline_user_args()
	return self


func emit(kind: String, pos: Vector3, radius: float, src := "", data := {}, ttl := StimulusField.DEFAULT_TTL) -> int:
	var id := field.emit(kind, pos, radius, src, data, ttl)
	if _log and kind != "step":
		print("STIM %d %s r=%.1f at (%.1f, %.1f) %s %s" % [id, kind, radius, pos.x, pos.z, src, str(data)])
	return id


func sensed(pos: Vector3, since_id: int, hearing := 1.0, kinds: Array = [], skip_src := "") -> Array:
	return field.sensed(pos, since_id, hearing, kinds, skip_src)


func latest_id() -> int:
	return field.latest_id()


# A deed for the witnesses: also a stimulus (so it is heard), handed to
# deed_done listeners next frame.
func deed(kind: String, pos: Vector3, data := {}) -> void:
	emit("deed_" + kind, pos, float(data.get("r", 16.0)), str(data.get("src", "player")), data)
	_deeds.append([kind, pos, data])


func _process(delta: float) -> void:
	field.advance(delta)
	var n := 0
	while not _deeds.is_empty() and n < DEEDS_PER_FRAME:
		var d: Array = _deeds.pop_front()
		deed_done.emit(str(d[0]), d[1], d[2])
		n += 1

extends "res://tests/TestCase.gd"

const SkillsScript = preload("res://game/Skills.gd")

const NEW_IDS := ["star_leap", "whirlwind", "water_bridge", "heal_aura", "fireflies"]
# The one pack scene the game still uses: the Kamehameha blast
# (SceneRebuilder._kame_vfx_spawn). The other seven pack effects were
# replaced by the hand-written game/vfx/ scenes and deleted (2026-11-01).
const VFX := {
	"kamehameha": "res://game/vfx/kamehameha/kamehameha.tscn",
}


func test_defs_and_order() -> void:
	for id in NEW_IDS:
		check(SkillsScript.DEFS.has(id), id + " in DEFS")
		check(id in SkillsScript.ORDER, id + " in ORDER")
		check(SkillsScript.DEFS[id].get("cooldown", []).size() == 3, id + " cooldown x3")
		check(SkillsScript.DEFS[id].get("cost", []).size() == 3, id + " cost x3")


func test_new_skills_start_locked() -> void:
	var k = SkillsScript.new()
	for id in NEW_IDS:
		check(k.rank(id) == 0, id + " rank 0")
		check(not k.is_ready(id), id + " not ready")


func test_vfx_scenes_load() -> void:
	for name in VFX:
		var pack = load(VFX[name])
		check(pack != null, name + " loads")
		if pack == null:
			continue
		var node = pack.instantiate()
		check(node is Node3D, name + " is Node3D")
		check(node.has_method("play_once") and node.has_method("seek") and node.has_method("stop"), name + " has the vfx API")
		node.free()

extends SceneTree
# tools/RecordSkillPack.gd — records ONE skill demo for --write-movie runs.
# Every process frame is one movie frame (fixed-fps), so it prints the movie
# frame index of the cast moment (FIRE_FRAME) and of the end (END_FRAME);
# ffmpeg trims the avi to that window.
#   godot --write-movie out.avi --fixed-fps 30 --position -4000,-4000 \
#         --script res://tools/RecordSkillPack.gd -- --skill=star_leap
var _main: Node
var _frame := 0

const SPECS := {
	"kamehameha": {"hold": 210},   # ~7 s: blast + wavy beam lingers
	"fan": {"hold": 75},           # gust swing ~2.5 s
	"shield": {"hold": 150},       # bamboo dome ~5 s
	"star_leap": {"hold": 150},    # leap + meteor landing
	"whirlwind": {"hold": 150},    # leaf tornado
	"water_bridge": {"hold": 120}, # water jet
	"heal_aura": {"hold": 180},    # golden aura + heal numbers
	"fireflies": {"hold": 240},    # swarm orbits ~8 s
}


func _init() -> void:
	var skill := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--skill="):
			skill = a.get_slice("=", 1)
	if not SPECS.has(skill):
		print("RECORD: unknown skill '%s'" % skill)
		quit(1)
		return
	_main = load("res://Main.tscn").instantiate()
	root.add_child(_main)
	for i in range(150): # world build + ground cover bake
		await process_frame
		_frame += 1
	_main.heading_angle = 1.5708 # face east so the camera looks along the lane
	_main.skills.scrolls["shield"] = true
	for id in ["star_leap", "whirlwind", "water_bridge", "heal_aura", "fireflies", "shield"]:
		_main.skills.ranks[id] = 3 # demo at max rank
	for i in range(45): # 1.5 s of idle before the cast (trim context)
		await process_frame
		_frame += 1
	_main.stats.chi = _main.stats.max_chi()
	_main.stats.stamina = _main.stats.max_stamina()
	_main.stats.hp = _main.stats.max_hp() * (0.5 if skill == "heal_aura" else 1.0)
	_main.skills.cooldowns.clear()
	print("FIRE_FRAME %d" % _frame)
	match skill:
		"kamehameha":
			_main._fire_kame(110.0, 2.2)
		"fan":
			_main.player_skills.fan_swing()
		_:
			_main.player_skills.call("_" + skill)
	for i in range(int(SPECS[skill].hold)):
		await process_frame
		_frame += 1
	print("END_FRAME %d" % _frame)
	quit(0)

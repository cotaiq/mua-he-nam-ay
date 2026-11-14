extends "res://tools/CaptureWorld.gd"
# A short film of the kids' football game behind the school, recorded with
# Godot's Movie Maker. Prints "SHOT <first frame> <last frame>" for the part
# worth keeping (the loading before it is cut off with ffmpeg).
# Record: godot --position -4000,-4000 --path . --write-movie artifacts/field/raw.avi --fixed-fps 30 --script res://tools/FieldMovie.gd

const FPS := 30.0
var scene
var f


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/field"))
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	scene.combat.invulnerable_until = 1e9
	var today: Dictionary = Time.get_date_dict_from_system()
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": 16, "minute": 40, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1
	for n in scene.find_children("", "CanvasLayer", true, false):
		n.visible = false
	f = scene.football
	var c: Vector3 = f.centre
	# the player waits out of shot, by the brick goal's bags
	await _settle_at(scene, c.x - 17.0, c.z + 9.0)
	scene.player.global_position = Vector3(c.x - 17.0, c.y + 0.3, c.z + 10.5)
	await _frames(240) # the game gets going
	var first := Engine.get_frames_drawn()
	await _wide(c, 8.0)
	await _follow(10.0)
	await _behind_goal(c, 8.0)
	await _low_track(10.0)
	await _crane(c, 6.0)
	print("SHOT %d %d" % [first, Engine.get_frames_drawn()])
	print("FIELD goals %d" % f.goals)
	quit()


func _cam(pos: Vector3, look: Vector3) -> void:
	scene.free_cam = {"pos": pos, "look": look}
	await process_frame


# An establishing dolly in from the south-west corner, low over the weeds.
func _wide(c: Vector3, secs: float) -> void:
	var n := int(secs * FPS)
	for i in n:
		var t := float(i) / float(n)
		var e := t * t * (3.0 - 2.0 * t)
		var pos := c + Vector3(-22.0 + 8.0 * e, 1.6 + 0.8 * e, 16.0 - 5.0 * e)
		await _cam(pos, c + Vector3(3.0, 0.8, 0.0).lerp(f.ball_pos - c + Vector3(0, 0.4, 0), 0.3 * e))


# Along the touchline with the ball, a few metres off it.
func _follow(secs: float) -> void:
	var n := int(secs * FPS)
	var pos: Vector3 = f.ball_pos + Vector3(-4.0, 3.0, 9.0)
	var look: Vector3 = f.ball_pos
	for i in n:
		var b: Vector3 = f.ball_pos
		var want := Vector3(b.x - 3.0, f.centre.y + 2.6, f.centre.z + 12.0)
		pos = pos.lerp(want, 0.03)
		look = look.lerp(b + Vector3(0, 0.5, 0), 0.08)
		await _cam(pos, look)


# From behind the net, the keeper and the field beyond the fence wire.
func _behind_goal(c: Vector3, secs: float) -> void:
	var n := int(secs * FPS)
	var gl := Vector3(16.0 + 1.4, 1.45, 0.0) # outside the fence, looking in through it and the net
	var look: Vector3 = f.ball_pos
	for i in n:
		var t := float(i) / float(n)
		var pos := c + gl + Vector3(0.0, 0.0, lerpf(-1.2, 1.2, t))
		look = look.lerp(f.ball_pos + Vector3(0, 0.6, 0), 0.05)
		await _cam(pos, look)


# Child's eye height, tracking beside whoever is on the ball.
func _low_track(secs: float) -> void:
	var n := int(secs * FPS)
	var pos: Vector3 = f.ball_pos + Vector3(0, 1.0, 5.0)
	var look: Vector3 = f.ball_pos
	for i in n:
		var b: Vector3 = f.ball_pos
		var v: Vector3 = f.ball_vel
		v.y = 0.0
		var side := Vector3(0, 0, 1) if b.z < f.centre.z else Vector3(0, 0, -1)
		var want := b - v.normalized() * 2.5 * minf(v.length(), 1.0) + side * 4.5 + Vector3(0, 1.1, 0)
		want.y = f.centre.y + 1.1
		pos = pos.lerp(want, 0.04)
		look = look.lerp(b + Vector3(0, 0.45, 0), 0.1)
		await _cam(pos, look)


# Up and away over the field at the end.
func _crane(c: Vector3, secs: float) -> void:
	var n := int(secs * FPS)
	var look: Vector3 = f.ball_pos
	for i in n:
		var t := float(i) / float(n)
		var e := t * t * (3.0 - 2.0 * t)
		var a := -0.6 + 0.9 * e
		var r := 14.0 + 10.0 * e
		var pos := c + Vector3(cos(a) * -r, 3.0 + 16.0 * e, sin(a) * r)
		look = look.lerp(c + Vector3(0, 0.5, 0), 0.03)
		await _cam(pos, look)

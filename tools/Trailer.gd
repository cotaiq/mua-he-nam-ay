extends "res://tools/CaptureWorld.gd"
# Trailer footage: scripted camera moves through the game's best places,
# recorded with Godot's Movie Maker (fixed 30 fps, every frame rendered in
# full however slow the machine is). Each shot prints its frame range
# ("SHOT <name> <first> <last>") so tools/trailer_cut.py can cut the raw
# recording into clips.
#
# Record:  godot --position -4000,-4000 --path . --write-movie artifacts/trailer/raw.avi --fixed-fps 30 --script res://tools/Trailer.gd
# Preview: godot --position -4000,-4000 --path . --script res://tools/Trailer.gd -- preview
#          (no movie; saves the first and last frame of every shot to artifacts/trailer/)

const FPS := 30.0
var preview := false
var scene


func _run() -> void:
	preview = "preview" in OS.get_cmdline_user_args()
	var only := ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("only="):
			only = a.substr(5)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://artifacts/trailer"))
	scene = load("res://Main.tscn").instantiate()
	root.add_child(scene)
	current_scene = scene
	await _frames(12)
	scene.combat.invulnerable_until = 1e9
	for n in scene.find_children("", "CanvasLayer", true, false):
		n.visible = false # no HUD in the trailer
	var town = scene.world_town
	var t0 := Time.get_ticks_msec()
	while not town.plan_ready and Time.get_ticks_msec() - t0 < 60000:
		await process_frame
	var shots := ["paddies", "village", "meadow", "city", "market", "gate", "beach", "pier", "night", "finale"]
	for s: String in shots:
		if only != "" and not s in only.split(","):
			continue
		match s:
			"paddies": await _shot_paddies()
			"village": await _shot_village()
			"meadow": await _shot_meadow()
			"city": await _shot_city()
			"market": await _shot_market()
			"gate": await _shot_gate()
			"beach": await _shot_beach()
			"pier": await _shot_pier()
			"night": await _shot_night()
			"finale": await _shot_finale()
	print("TRAILER DONE")
	quit()


# ------------------------------------------------------------ helpers

func _hour(h: float) -> void:
	var today: Dictionary = Time.get_date_dict_from_system()
	var hh := int(h)
	var mm := int(round((h - float(hh)) * 60.0))
	scene.clock.override_unix = Time.get_unix_time_from_datetime_dict({"year": today.year, "month": today.month, "day": today.day, "hour": hh, "minute": mm, "second": 0}) - Time.get_time_zone_from_system().bias * 60.0
	scene.clock.preview = -1


func _h(x: float, z: float) -> float:
	return scene._ground_height(x, z)


# Park the (hidden) player where the shot happens and let the world stream in.
func _go(x: float, z: float, hour: float, extra_ms := 1500) -> void:
	_hour(hour)
	scene.player.visible = false
	await _settle_at(scene, x, z, 40000)
	# Movie Maker renders and encodes every frame (a few fps), and the town
	# attaches its meshes a small budget per FRAME: wait in frames, until the
	# streamer, the town and the flora have all been idle for 120 in a row
	var idle := 0
	var frames := 0
	while idle < 120 and frames < 4000:
		await process_frame
		frames += 1
		var ws = scene.world_streamer
		if scene.world_town.busy() or scene.world_flora.busy() or (ws != null and ws.busy()):
			idle = 0
		else:
			idle += 1
	print("GO settled after %d frames" % frames)
	var t2 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t2 < extra_ms:
		await process_frame


static func _ease(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


# One camera move: position and look-at glide from (p0, l0) to (p1, l1).
func _move(name: String, secs: float, p0: Vector3, p1: Vector3, l0: Vector3, l1: Vector3, linear := false) -> void:
	var n := int(secs * FPS)
	scene.free_cam = {"pos": p0, "look": l0}
	await _frames(3) # the camera settles on its first spot before the take
	if preview:
		await _still(name + "_a")
		scene.free_cam = {"pos": p1, "look": l1}
		await _frames(3)
		await _still(name + "_b")
		return
	var first := Engine.get_frames_drawn()
	for i in n:
		var t := float(i) / float(maxi(n - 1, 1))
		if not linear:
			t = _ease(t)
		scene.free_cam = {"pos": p0.lerp(p1, t), "look": l0.lerp(l1, t)}
		await process_frame
	print("SHOT %s %d %d" % [name, first, Engine.get_frames_drawn()])


func _still(name: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://artifacts/trailer/%s.png" % name))
	print("STILL ", name)


# ------------------------------------------------------------ shots

# Sunrise over the ripe rice beside the village lane: a low glide just
# above the heads of the rice.
func _shot_paddies() -> void:
	var sp: Vector3 = scene.spawn_point
	await _go(sp.x, sp.z - 20.0, 6.4)
	var y: float = scene._ground_height(sp.x + 10.0, sp.z - 20.0)
	await _move("paddies", 6.0, Vector3(sp.x + 9.0, y + 1.3, sp.z - 6.0), Vector3(sp.x + 12.0, y + 2.4, sp.z - 26.0),
		Vector3(sp.x + 40.0, y + 1.0, sp.z - 30.0), Vector3(sp.x + 45.0, y + 1.5, sp.z - 60.0))


# The village in the morning: a slow dolly down the lane toward the school.
func _shot_village() -> void:
	var s: Vector3 = scene.spawn_point
	await _go(s.x, s.z, 7.6)
	var y: float = scene._ground_height(s.x, s.z)
	await _move("village", 6.0, Vector3(s.x - 6.0, y + 2.4, s.z + 10.0), Vector3(s.x - 2.0, y + 2.0, s.z - 2.0),
		Vector3(s.x + 4.0, y + 1.6, s.z - 30.0), Vector3(s.x + 6.0, y + 1.8, s.z - 45.0))


# Low and fast over the meadow toward the sea.
func _shot_meadow() -> void:
	var a := Vector2(751.0, 459.0)
	var sea := Vector2(1245.0, 175.0)
	var dir := (sea - a).normalized()
	var mid := a + dir * 25.0
	await _go(mid.x, mid.y, 10.0)
	var y0 := _h(a.x, a.y)
	var b := a + dir * 55.0
	var y1 := _h(b.x, b.y)
	await _move("meadow", 6.5, Vector3(a.x, y0 + 14.0, a.y), Vector3(b.x, y1 + 30.0, b.y),
		Vector3(a.x + dir.x * 300.0, -8.0, a.y + dir.y * 300.0), Vector3(b.x + dir.x * 420.0, -12.0, b.y + dir.y * 420.0), true)


func _street_point() -> Array:
	var plan = scene.world_town.plan
	for st: Dictionary in plan.streets:
		if String(st.name) == "street_3":
			var pts: PackedVector2Array = st.pts
			var p: Vector2 = pts[pts.size() * 6 / 10]
			var q: Vector2 = pts[pts.size() * 6 / 10 + 6]
			return [p, (q - p).normalized(), float(st.w)]
	return [Vector2(-3.7, -959.3), Vector2(1, 0), 8.0]


# The city street: a low dolly along the traffic at motorbike height.
func _shot_city() -> void:
	var sp: Array = _street_point()
	var p: Vector2 = sp[0]
	var t: Vector2 = sp[1]
	var n := Vector2(-t.y, t.x)
	await _go(p.x, p.y, 9.0, 15000) # the street cells finish attaching; traffic spreads out
	var y: float = scene.world_town.surface_height(p.x, p.y)
	var c := Vector3(p.x, y, p.y)
	await _move("city", 6.0, c + Vector3(n.x * 3.2 - t.x * 4.0, 1.3, n.y * 3.2 - t.y * 4.0), c + Vector3(n.x * 2.2 + t.x * 4.0, 1.4, n.y * 2.2 + t.y * 4.0),
		c + Vector3(t.x * 40.0 - n.x * 1.0, 1.6, t.y * 40.0 - n.y * 1.0), c + Vector3(t.x * 55.0, 2.2, t.y * 55.0))


func _market_frame() -> Array:
	for l: Dictionary in scene.world_terrain.meta.get("lots", []):
		if String(l.get("kind", "")) == "market":
			return [Vector3(float(l.x), 0.0, float(l.z)), Basis(Vector3.UP, float(l.yaw))]
	return [Vector3.ZERO, Basis.IDENTITY]


# Down a market aisle between the stalls.
func _shot_market() -> void:
	var m: Array = _market_frame()
	var c: Vector3 = m[0]
	var b: Basis = m[1]
	await _go(c.x, c.z, 8.5, 3000)
	var info: Dictionary = scene.world_town.market_info
	if not info.is_empty():
		c = info.centre
	await _move("market", 5.5, c + b * Vector3(-19.0, 1.55, -8.8), c + b * Vector3(-7.0, 1.55, -8.8),
		c + b * Vector3(0.0, 1.1, -8.4), c + b * Vector3(12.0, 1.1, -8.4))


# The market gate: rising up to the name board.
func _shot_gate() -> void:
	var m: Array = _market_frame()
	var b: Basis = m[1]
	var info: Dictionary = scene.world_town.market_info
	var c: Vector3 = info.centre if not info.is_empty() else m[0]
	await _move("gate", 4.5, c + b * Vector3(-3.0, 1.4, -27.0), c + b * Vector3(-1.5, 4.2, -24.5),
		c + b * Vector3(0.0, 3.0, -14.0), c + b * Vector3(0.0, 6.0, -16.0))


func _shore(from: Vector2, dir: Vector2) -> Vector2:
	var p := from
	for i in 400:
		if _h(p.x, p.y) < 0.15:
			return p
		p += dir
	return from


# Golden hour on the east beach: along the surf line, the pier behind.
func _shot_beach() -> void:
	var sp := Vector2(1245.0, 175.0)
	await _go(sp.x, sp.y, 16.2, 3000)
	var sh := _shore(sp, Vector2(1.0, 0.0))
	var y := maxf(_h(sh.x - 3.0, sh.y), 0.3)
	await _move("beach", 6.5, Vector3(sh.x - 5.0, y + 1.0, sh.y + 40.0), Vector3(sh.x - 4.0, y + 1.6, sh.y + 12.0),
		Vector3(sh.x + 30.0, 0.5, sh.y + 10.0), Vector3(sh.x + 30.0, 1.5, sh.y - 25.0))


# Walking out along the pier at sunset.
func _shot_pier() -> void:
	var r: Array = scene.world_terrain.meta.get("resorts", [])
	var p0 := Vector2(1257.0, 150.0)
	var p1 := Vector2(1330.0, 150.0)
	for res: Dictionary in r:
		if String(res.get("name", "")) == "east" and res.has("pier"):
			var pr: Array = res.pier
			p0 = Vector2(float(pr[0][0]), float(pr[0][1]))
			p1 = Vector2(float(pr[1][0]), float(pr[1][1]))
	_hour(17.6)
	await _frames(20)
	var dir := (p1 - p0).normalized()
	var deck := maxf(_h(p0.x, p0.y), 0.4) + 0.9
	var a := p0 + dir * 6.0
	var bb := p0 + dir * 26.0
	await _move("pier", 5.5, Vector3(a.x, deck + 1.6, a.y), Vector3(bb.x, deck + 1.7, bb.y),
		Vector3(p1.x, deck + 2.0, p1.y), Vector3(p1.x + dir.x * 30.0, deck + 1.5, p1.y + dir.y * 30.0), true)


# The city at night: lamps and shop lights, a slow push down the street.
func _shot_night() -> void:
	var sp: Array = _street_point()
	var p: Vector2 = sp[0]
	var t: Vector2 = sp[1]
	var n := Vector2(-t.y, t.x)
	await _go(p.x - t.x * 30.0, p.y - t.y * 30.0, 18.55, 5000)
	var y: float = scene.world_town.surface_height(p.x, p.y)
	var c := Vector3(p.x, y, p.y) - Vector3(t.x, 0.0, t.y) * 30.0
	await _move("night", 6.0, c + Vector3(n.x * 5.0, 2.0, n.y * 5.0), c + Vector3(n.x * 4.0 + t.x * 12.0, 2.4, n.y * 4.0 + t.y * 12.0),
		c + Vector3(t.x * 45.0, 2.5, t.y * 45.0), c + Vector3(t.x * 60.0, 3.0, t.y * 60.0))


# The finale: the village at sunset, pulling up and away over the paddies.
func _shot_finale() -> void:
	var s: Vector3 = scene.spawn_point
	await _go(s.x, s.z, 17.9, 3000)
	var y: float = scene._ground_height(s.x, s.z)
	await _move("finale", 8.0, Vector3(s.x - 20.0, y + 8.0, s.z + 30.0), Vector3(s.x - 90.0, y + 75.0, s.z + 140.0),
		Vector3(s.x, y + 2.0, s.z - 20.0), Vector3(s.x + 30.0, y, s.z - 90.0))

extends Control
# game/HotbarSlot.gd — one bottom-centre skill slot (wave 4 HUD): dark
# translucent tile with a thin outline, the key letter in the top-right
# corner, the glyph centred and a small name under it. Locked skills show a
# padlock and dim; `active` (skill running or its key held) gets a subtle
# warm-gold rim. A HotbarSlotOverlay child draws the cooldown sweep. Mouse
# or touch on the tile holds the slot's input action, like its key.

const HudIcons = preload("res://game/HudIcons.gd")
const GOLD := Color(0.93, 0.8, 0.55)
signal blocked(message: String)
# Emitted after a one-shot slot is released: the page of techniques closes
# once the tap that cast the skill has ended (W1.8d).
signal used

var key_text := ""
var caption := ""
var glyph := ""
var action := ""
var locked := false
var active := false
var radial := false
var one_shot := false # the page's discs: emit `used` on release so the page closes
var wedge := {} # set_wedge(): drawn as a sector of the skill fan (c is in this control's space)
var disc_r := 0.0 # set_disc(): a round disc as in the reference HUD picture, radius = the fitted outer radius
var glyph_rect := Rect2() # the cut-out glyph's rectangle in this control (HudArt "skill_<glyph>")
var cool: Control
var _pointer := -99
var _hover := false


func setup(key: String, name_text: String, glyph_name: String, action_name: String, side: float) -> void:
	key_text = key
	caption = name_text
	glyph = glyph_name
	action = action_name
	custom_minimum_size = Vector2(side, side)
	mouse_filter = Control.MOUSE_FILTER_PASS
	tooltip_text = "%s (%s)" % [caption, key]
	mouse_entered.connect(func(): _hover = true; queue_redraw())
	mouse_exited.connect(func(): _hover = false; queue_redraw())
	cool = preload("res://game/HotbarSlotOverlay.gd").new()
	cool.draw_lock = false
	cool.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cool.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cool.offset_left = 1
	cool.offset_top = 1
	cool.offset_right = -1
	cool.offset_bottom = -1
	cool.clip_contents = true
	add_child(cool)


# A sector of the skill fan (HudRadialLayout.wedge, in cluster space); `origin`
# is this control's position in the cluster.
func set_wedge(w: Dictionary, origin: Vector2) -> void:
	wedge = w.duplicate()
	wedge.c = (w.c as Vector2) - origin
	cool.wedge = wedge
	cool.offset_left = 0
	cool.offset_top = 0
	cool.offset_right = 0
	cool.offset_bottom = 0
	queue_redraw()


# A round disc of the reference HUD (artifacts/ui/hud_ref.png): `r` is the
# disc's fitted radius in logical px, `glyph_at` the cut-out glyph's rectangle
# in this control (empty: the HudIcons glyph is drawn instead). The cooldown
# pie covers the disc face.
func set_disc(r: float, glyph_at: Rect2) -> void:
	disc_r = r
	glyph_rect = glyph_at
	radial = true
	cool.radial = true
	cool.clip_contents = false
	var inset := size.x * 0.5 - r * (EDGE_F if glyph != "stick" else ORB_EDGE_F)
	cool.offset_left = inset
	cool.offset_top = inset
	cool.offset_right = -inset
	cool.offset_bottom = -inset
	queue_redraw()


func hit_radius() -> float:
	return disc_r * (HIT_F if glyph != "stick" else ORB_EDGE_F)


func set_state(is_locked: bool, is_active: bool) -> void:
	if is_locked != locked or is_active != active:
		locked = is_locked
		active = is_active
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return
	var down := -2
	if event is InputEventScreenTouch:
		down = event.index if event.pressed else -3
		if down == -3 and event.index != _pointer:
			return
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		down = -1 if event.pressed else -3
	else:
		return
	if down >= -1 and _pointer == -99:
		if locked:
			blocked.emit(tooltip_text)
			accept_event()
			return
		_pointer = down
		Input.action_press(action)
	elif down == -3 and _pointer != -99:
		_pointer = -99
		Input.action_release(action)
		if one_shot:
			used.emit()
	accept_event()
	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		if _pointer != -99:
			_pointer = -99
			Input.action_release(action)


func _process(_delta: float) -> void:
	if _pointer != -99 and (get_tree().paused or (_pointer == -1 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))):
		_pointer = -99
		Input.action_release(action)
		if one_shot:
			used.emit()


func _has_point(point: Vector2) -> bool:
	if disc_r > 0.0:
		return point.distance_to(size * 0.5) <= hit_radius()
	if not wedge.is_empty():
		var d: Vector2 = point - (wedge.c as Vector2)
		var a := fposmod(rad_to_deg(d.angle()), 360.0)
		return d.length() >= float(wedge.r0) and d.length() <= float(wedge.r1) and a >= float(wedge.a0) and a <= float(wedge.a1)
	return point.distance_to(size * 0.5) <= size.x * 0.5 if radial else Rect2(Vector2.ZERO, size).has_point(point)


func _draw() -> void:
	if disc_r > 0.0:
		if glyph == "stick":
			_draw_ref_orb()
		else:
			_draw_disc()
		return
	if not wedge.is_empty():
		_draw_wedge()
		return
	if radial:
		_draw_radial()
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.04, 0.04, 0.58 if not _hover else 0.68)
	sb.border_color = GOLD if active else Color(1, 1, 1, 0.2 if not _hover else 0.34)
	sb.set_border_width_all(1)
	if active:
		sb.bg_color = Color(0.16, 0.13, 0.07, 0.66)
		sb.shadow_color = Color(0.93, 0.75, 0.4, 0.28)
		sb.shadow_size = 5
	sb.set_corner_radius_all(7)
	sb.anti_aliasing = true
	draw_style_box(sb, Rect2(Vector2.ZERO, size))
	var a := 0.42 if locked else 1.0
	var font := get_theme_font("font", "Label")
	var icon_px := int(size.x * 0.4)
	var t := HudIcons.tex("lock" if locked else glyph, icon_px)
	if t != null:
		var s := Vector2(icon_px, icon_px)
		var at := Vector2((size.x - s.x) * 0.5, size.y * 0.43 - s.y * 0.5)
		draw_texture_rect(t, Rect2(at, s), false, Color(1, 1, 1, 0.94 * a))
	if font == null:
		return
	var fs := 11
	var w := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, Vector2((size.x - w) * 0.5, size.y - 6.0), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.82 * a))


const TINTS := {"stick": Color("e0442a"), "kame": Color("1f8ef0"), "dash": Color("f08a1c"), "parry": Color("26b8b4"), "meditate": Color("34b86c"), "shield": Color("13a587"), "quake": Color("e09a22"), "kick": Color("ee6a2a"), "dinh_than": Color("8e55e0"), "star_leap": Color("b06ef0"), "whirlwind": Color("2fb0c8"), "water": Color("1f7fe8"), "heal": Color("4cc060"), "fireflies": Color("d8b024"), "fan": Color("4f9e48")}


func _wedge_pt(r: float, t: float) -> Vector2:
	var ins := rad_to_deg(2.2 / r) # a constant ~4 px gap between wedges
	return (wedge.c as Vector2) + Vector2.from_angle(deg_to_rad(lerpf(float(wedge.a0) + ins, float(wedge.a1) - ins, t))) * r


# A point on the wedge's edge at radius r, side 0 (a0) or 1 (a1), plus `extra`
# degrees inwards (used to start the rounded corners).
func _wedge_edge(r: float, side: int, extra := 0.0) -> Vector2:
	var ins := rad_to_deg(2.2 / r) + extra
	var a: float = (float(wedge.a0) + ins) if side == 0 else (float(wedge.a1) - ins)
	return (wedge.c as Vector2) + Vector2.from_angle(deg_to_rad(a)) * r


# The wedge outline from r_in to r_out with corners rounded by `rho` px:
# outer arc a0 -> a1, down the a1 side, inner arc a1 -> a0, up the a0 side.
# Returns [points, radius of each point] (the radius drives the gradient).
func _wedge_shape(r_in: float, r_out: float, rho: float) -> Array:
	var pts := PackedVector2Array()
	var rad := PackedFloat32Array()
	var add := func(p: Vector2) -> void:
		pts.append(p)
		rad.append(p.distance_to(wedge.c))
	var corner := func(from: Vector2, ctrl: Vector2, to: Vector2) -> void:
		for k in 5:
			var t := float(k) / 4.0
			add.call(from.lerp(ctrl, t).lerp(ctrl.lerp(to, t), t))
	var steps := 14
	var eo := rad_to_deg(rho / r_out)
	var ei := rad_to_deg(rho / r_in)
	# outer arc (side 0 -> side 1)
	corner.call(_wedge_edge(r_out - rho, 0), _wedge_edge(r_out, 0), _wedge_edge(r_out, 0, eo))
	for k in range(1, steps):
		var t := float(k) / steps
		var a0 := _wedge_edge(r_out, 0, eo)
		var a1 := _wedge_edge(r_out, 1, eo)
		var ang := lerp_angle((a0 - wedge.c).angle(), (a1 - wedge.c).angle(), t)
		add.call((wedge.c as Vector2) + Vector2.from_angle(ang) * r_out)
	corner.call(_wedge_edge(r_out, 1, eo), _wedge_edge(r_out, 1), _wedge_edge(r_out - rho, 1))
	# inner arc (side 1 -> side 0)
	corner.call(_wedge_edge(r_in + rho, 1), _wedge_edge(r_in, 1), _wedge_edge(r_in, 1, ei))
	for k in range(1, steps):
		var t := float(k) / steps
		var b1 := _wedge_edge(r_in, 1, ei)
		var b0 := _wedge_edge(r_in, 0, ei)
		var ang := lerp_angle((b1 - wedge.c).angle(), (b0 - wedge.c).angle(), t)
		add.call((wedge.c as Vector2) + Vector2.from_angle(ang) * r_in)
	corner.call(_wedge_edge(r_in, 0, ei), _wedge_edge(r_in, 0), _wedge_edge(r_in + rho, 0))
	return [pts, rad]


# One sector of the skill fan, game-UI style: a glossy saturated glass tile with
# rounded corners, light hairline edges, a deep-to-bright radial
# gradient, a glass sheen over its outer half, faint cloud swirls (the đám mây
# motif), a bevel light along the top edge and a glowing white glyph.
# Locked: its own colour faded, a dark veil and a padlock.
func _draw_wedge() -> void:
	var r0: float = float(wedge.r0) + 2.0
	var r1: float = float(wedge.r1) - 2.0
	var tint: Color = TINTS.get(glyph, Color("3aa0d8"))
	if locked:
		tint = Color.from_hsv(tint.h, tint.s * 0.35, tint.v * 0.55)
	var pressed := _pointer != -99
	var lift := 0.16 if pressed else (0.07 if _hover else 0.0)
	var sh: Array = _wedge_shape(r0, r1, 7.0)
	var pts: PackedVector2Array = sh[0]
	var rad: PackedFloat32Array = sh[1]
	var ring := pts.duplicate()
	ring.append(pts[0])
	# glow and drop shadow
	if not locked:
		draw_polyline(ring, Color(tint.lightened(0.3), 0.08), 6.0, true)
	var shadow := PackedVector2Array()
	for q in pts:
		shadow.append(q + Vector2(0, 2))
	draw_colored_polygon(shadow, Color(0, 0, 0, 0.2))
	# body: deep at the orb, saturated and bright at the rim
	var deep := tint.darkened(0.62).lightened(lift)
	var bright := tint.lightened(0.12 + lift)
	var cols := PackedColorArray()
	for k in pts.size():
		var f := clampf((rad[k] - r0) / (r1 - r0), 0.0, 1.0)
		var c := deep.lerp(bright, pow(f, 0.85))
		c.a = 0.95 if not locked else 0.82
		cols.append(c)
	draw_polygon(pts, cols)
	# cloud swirls in the glass
	var mid_r := (r0 + r1) * 0.5
	for k in 3:
		var t := 0.2 + 0.3 * k
		var cc := _wedge_pt(lerpf(r0, r1, 0.3 + 0.25 * float(k % 2)), t)
		var rr := (r1 - r0) * 0.16
		draw_arc(cc, rr, PI * 0.2, PI * 1.7, 18, Color(1, 1, 1, 0.07), 1.4, true)
		draw_arc(cc + Vector2(rr * 0.35, 0), rr * 0.5, PI * 0.9, PI * 2.2, 12, Color(1, 1, 1, 0.07), 1.2, true)
	# glass sheen over the outer half
	var gl: Array = _wedge_shape(mid_r, r1 - 1.5, 6.0)
	var gp: PackedVector2Array = gl[0]
	var gr: PackedFloat32Array = gl[1]
	var gc := PackedColorArray()
	for k in gp.size():
		var f := clampf((gr[k] - mid_r) / (r1 - mid_r), 0.0, 1.0)
		gc.append(Color(1, 1, 1, 0.2 * f * f))
	draw_polygon(gp, gc)
	# keylines: dark outside, light bevel inside, gold when the skill runs
	draw_polyline(ring, Color(0.02, 0.02, 0.03, 0.22), 1.0, true)
	var inner_line: Array = _wedge_shape(r0 + 2.0, r1 - 2.0, 5.5)
	var il: PackedVector2Array = inner_line[0]
	il.append(il[0])
	draw_polyline(il, Color(tint.lightened(0.55), 0.22 if not locked else 0.1), 1.0, true)
	var top := PackedVector2Array()
	for k in 13:
		top.append(_wedge_pt(r1 - 3.0, 0.12 + 0.76 * float(k) / 12.0))
	draw_polyline(top, Color(1, 1, 1, 0.3 if not locked else 0.12), 1.2, true)
	if active:
		draw_polyline(ring, Color(GOLD, 0.85), 1.8, true)
	# the glyph: coloured halo, drop shadow, white
	var mid := _wedge_pt(mid_r, 0.5)
	var chord := deg_to_rad(float(wedge.a1) - float(wedge.a0)) * mid_r
	var ip := clampf(minf(chord, r1 - r0) * 0.62, 20.0, 34.0)
	if not locked:
		for k in 3:
			draw_circle(mid, ip * (0.95 - 0.2 * k), Color(tint.lightened(0.6), 0.07 + 0.04 * k), true, -1.0, true)
	var icon := HudIcons.tex(glyph, int(ip))
	if icon != null:
		var rect := Rect2(mid - Vector2.ONE * ip * 0.5, Vector2.ONE * ip)
		draw_texture_rect(icon, Rect2(rect.position + Vector2(0, 2), rect.size), false, Color(0, 0, 0, 0.45))
		draw_texture_rect(icon, rect, false, Color(1, 1, 1, 0.5 if locked else 1.0))
	if locked:
		draw_polygon(pts, PackedColorArray([Color(0, 0, 0, 0.18)]))
		var lk := HudIcons.tex("lock", 14)
		var at := mid + Vector2(ip * 0.32, ip * 0.12)
		draw_circle(at + Vector2(7, 7), 9.0, Color(0.05, 0.05, 0.06, 0.85), true, -1.0, true)
		draw_texture_rect(lk, Rect2(at, Vector2(14, 14)), false, Color(1, 0.86, 0.5))


# The attack orb, game-UI style: a fiery halo, a dark bezel, deep red glass with
# a hot core, a thin soft rim, a specular highlight and a
# white glyph with a warm glow.
func _draw_orb() -> void:
	var c := size * 0.5
	var r := size.x * 0.5 - 6.0
	var pressed := _pointer != -99
	var red := Color("d8341a")
	for k in 2:
		draw_circle(c, r + 3.0 + k * 1.5, Color(1.0, 0.3, 0.1, 0.05), true, -1, true)
	draw_circle(c + Vector2(0, 3), r + 2.0, Color(0, 0, 0, 0.5), true, -1, true)
	draw_circle(c, r + 1.0, Color(0.12, 0.02, 0.01, 0.6), true, -1, true)
	for k in range(18, 0, -1):
		var f := float(k) / 18.0
		var col := red.darkened(0.82 - 0.7 * (1.0 - f)).lightened(0.12 if pressed else 0.0)
		draw_circle(c + Vector2(r * 0.05, r * 0.1) * (1.0 - f), r * f, col, true, -1, true)
	# brush-stroke rim: arcs of uneven width and reach
	draw_arc(c, r, 0, TAU, 96, Color(1.0, 0.5, 0.3, 0.45), 1.4, true)
	# specular highlight: a soft ellipse up-left
	var hl := PackedVector2Array()
	for k in 24:
		var a := TAU * k / 24.0
		hl.append(c + Vector2(-r * 0.25, -r * 0.42) + Vector2(cos(a) * r * 0.48, sin(a) * r * 0.2).rotated(-0.45))
	draw_colored_polygon(hl, Color(1, 0.85, 0.75, 0.16))
	if active:
		draw_arc(c, r + 1.0, 0, TAU, 96, GOLD, 2.5, true)
	var ip := size.x * 0.46
	for k in 3:
		draw_circle(c, ip * (0.62 - 0.12 * k), Color(1, 0.55, 0.3, 0.06 + 0.03 * k), true, -1, true)
	var icon := HudIcons.tex(glyph, int(ip))
	var rect := Rect2(c - Vector2.ONE * ip * 0.5, Vector2.ONE * ip)
	draw_texture_rect(icon, Rect2(rect.position + Vector2(0, 3), rect.size), false, Color(0.2, 0, 0, 0.6))
	draw_texture_rect(icon, rect, false, Color.WHITE)


# Round skill disc: smoked glass with the skill's colour as a soft inner glow
# and a thin coloured rim and a white glyph. No key letters or captions (the
# name and key are in the tooltip).
func _draw_radial() -> void:
	if size.x >= 80.0:
		_draw_orb()
		return
	var c := size * 0.5
	var r := size.x * 0.5 - 2.0
	var colors := {"stick": Color("e0573a"), "kame": Color("2b9cf0"), "dash": Color("f0ae2e"), "parry": Color("33c4c1"), "meditate": Color("3cc47e"), "shield": Color("37b08f"), "quake": Color("c98a55"), "kick": Color("ea8345"), "dinh_than": Color("9d76dc"), "star_leap": Color("b98ff0"), "whirlwind": Color("45bab4"), "water": Color("2aa3ea"), "heal": Color("5cc275"), "fireflies": Color("c4b23e"), "fan": Color("5ea65a")}
	var tint: Color = colors.get(glyph, Color("3aa0d8"))
	if locked:
		tint = tint.darkened(0.55)
	var pressed := _pointer != -99
	draw_circle(c + Vector2(0, 2), r + 1.5, Color(0, 0, 0, 0.35), true, -1, true)
	draw_circle(c, r, Color(0.04, 0.05, 0.06, 0.78 if not pressed else 0.9), true, -1, true)
	for ring in range(10, 0, -1):
		var k := float(ring) / 10.0
		draw_circle(c + Vector2(0, r * 0.18), r * 0.86 * k, Color(tint, 0.05 + 0.05 * (1.0 - k)), true, -1, true)
	draw_arc(c, r, 0, TAU, 72, GOLD if active else Color(tint.lightened(0.25), 0.95), 2.4 if active else 2.0, true)
	draw_arc(c, r - 4.0, deg_to_rad(200), deg_to_rad(320), 28, Color(1, 1, 1, 0.22), 1.4, true)
	var ip := size.x * (0.46 if size.x < 80 else 0.42)
	var icon := HudIcons.tex(glyph, int(ip))
	draw_texture_rect(icon, Rect2(c - Vector2.ONE * ip * 0.5, Vector2.ONE * ip), false, Color(1, 1, 1, 0.5 if locked else 1.0))
	if locked:
		draw_texture_rect(HudIcons.tex("lock", 12), Rect2(size.x - 17, 5, 12, 12), false)


# --- the reference HUD's round discs (artifacts/ui/hud_ref.png) ---------------
# Measured on the picture, in fractions of each disc's fitted radius: the face
# ends at EDGE_F with a darker rim, a coloured arc band runs from ARC_IN to
# ARC_OUT on the left, from the skill's `a0` (screen degrees, clockwise from
# +x) up to 12 o'clock: the part below 9 o'clock in `mid`, the upper quarter
# in `light`. dinh_than and whirlwind are not in the picture (shown only once
# learnt), their colours follow the same recipe.
const EDGE_F := 0.99
const ARC_IN := 0.75
const ARC_OUT := 0.935
const ORB_EDGE_F := 0.97
const HIT_F := 1.0 # W1.8c: the whole face is the touch target (45 px radius = 90 px = 45 dp)
# glyph: [face, mid arc ("" = none), light arc, a0]
const DISC := {
	"heal": ["256d57", "4cc278", "8be5b1", 95.0],
	"fireflies": ["726b32", "", "d5bb5c", 180.0],
	"fan": ["276c53", "46be6f", "7ed5a1", 60.0],
	"water": ["1c557d", "35a0ea", "5fc8fa", 90.0],
	"meditate": ["206a58", "", "80e2a8", 185.0],
	"shield": ["0f6973", "26bce0", "4ae2f4", 110.0],
	"star_leap": ["4c427a", "9a69d5", "ddadfc", 135.0],
	"parry": ["175c5e", "", "55e4c8", 185.0],
	"kick": ["64474a", "f4836b", "fbb8a6", 145.0],
	"dash": ["765531", "d8963f", "f7cb80", 130.0],
	"quake": ["6a4a30", "", "f7cb7a", 188.0],
	"kame": ["1a567c", "", "75cefb", 178.0],
	"dinh_than": ["4b3d74", "", "c9a6f5", 180.0],
	"whirlwind": ["1d6470", "", "7fe0ee", 180.0],
}


static func _dim(c: Color) -> Color:
	# a locked technique: the same disc, washed out and darker
	var g := c.get_luminance()
	return Color(g, g, g).lerp(c, 0.3).darkened(0.25)


func _band(c: Vector2, r: float, a_from: float, a_to: float, col: Color) -> void:
	if a_to <= a_from:
		return
	var w := r * (ARC_OUT - ARC_IN)
	var mid := r * (ARC_OUT + ARC_IN) * 0.5
	var n := maxi(3, int((a_to - a_from) / 4.0))
	draw_arc(c, mid, deg_to_rad(a_from), deg_to_rad(a_to), n, col, w, true)


func _draw_disc() -> void:
	var c := size * 0.5
	var r := disc_r
	var st: Array = DISC.get(glyph, ["2a5f6a", "", "7fd0e0", 180.0])
	var face := Color(str(st[0]))
	var light := Color(str(st[2]))
	var mid := Color(str(st[1])) if str(st[1]) != "" else face
	var a0 := float(st[3])
	var pressed := _pointer != -99
	if locked:
		face = _dim(face)
		light = _dim(light)
		mid = _dim(mid)
	if pressed or _hover:
		var k := 0.14 if pressed else 0.06
		face = face.lightened(k)
		light = light.lightened(k)
		mid = mid.lightened(k)
	draw_circle(c, r * EDGE_F, face, true, -1.0, true)
	# the coloured arc: mid below 9 o'clock, light up to 12 o'clock
	_band(c, r, a0, minf(180.0, 270.0), mid)
	_band(c, r, maxf(a0, 180.0), 270.0, light)
	# the rim: a darker ring round the face (gold while the skill runs)
	draw_arc(c, r * (EDGE_F - 0.025), 0.0, TAU, 64, Color(GOLD, 0.95) if active else Color(face.darkened(0.42), 0.9), r * (0.06 if active else 0.05), true)
	var a := 0.45 if locked else 1.0
	var t: Texture2D = preload("res://game/ui/HudArt.gd").tex("skill_" + glyph) if glyph_rect.size != Vector2.ZERO else null
	if t != null:
		draw_texture_rect(t, glyph_rect, false, Color(1, 1, 1, a))
	else:
		var ip := r * 1.0
		var icon := HudIcons.tex(glyph, int(ip))
		if icon != null:
			var rect := Rect2(c - Vector2.ONE * ip * 0.5, Vector2.ONE * ip)
			draw_texture_rect(icon, Rect2(rect.position + Vector2(0, 1), rect.size), false, Color(0, 0, 0, 0.5 * a))
			draw_texture_rect(icon, rect, false, Color(1, 1, 1, a))
	if locked:
		var lk := HudIcons.tex("lock", 12)
		var at := c + Vector2(r * 0.38, r * 0.3)
		draw_circle(at + Vector2(6, 6), 8.0, Color(0.04, 0.08, 0.1, 0.9), true, -1.0, true)
		draw_texture_rect(lk, Rect2(at, Vector2(12, 12)), false, Color(1, 0.86, 0.5))


# The attack disc, measured on the picture: a red face (hot orange in the
# middle, deep red at the edge) with a glossy crescent up-left, a dark ring,
# then a band: pale orange up-left (9 to 12 o'clock), bright gold at the bottom
# (1 to 5 o'clock), dark brown elsewhere.
# A disc of radius r filled with a smooth radial gradient through `stops`
# ([fraction of r, colour], ascending): one ring of quads per pair of stops.
func _radial_fill(c: Vector2, r: float, stops: Array, lift: float) -> void:
	var n := 72
	for i in range(stops.size() - 1):
		var f0 := float(stops[i][0])
		var f1 := float(stops[i + 1][0])
		var c0: Color = (stops[i][1] as Color).lightened(lift)
		var c1: Color = (stops[i + 1][1] as Color).lightened(lift)
		for k in n:
			var a0 := TAU * float(k) / n
			var a1 := TAU * float(k + 1) / n
			var d0 := Vector2.from_angle(a0)
			var d1 := Vector2.from_angle(a1)
			if f0 <= 0.0:
				draw_polygon(PackedVector2Array([c, c + d1 * r * f1, c + d0 * r * f1]), PackedColorArray([c0, c1, c1]))
			else:
				draw_polygon(PackedVector2Array([c + d0 * r * f0, c + d1 * r * f0, c + d1 * r * f1, c + d0 * r * f1]), PackedColorArray([c0, c0, c1, c1]))


func _draw_ref_orb() -> void:
	var c := size * 0.5
	var r := disc_r
	var pressed := _pointer != -99
	var lift := 0.12 if pressed else (0.05 if _hover else 0.0)
	draw_circle(c, r * ORB_EDGE_F, Color("4a1608"), true, -1.0, true)
	# band (0.865 .. 0.965 R)
	var bw := r * 0.1
	var bm := r * 0.915
	var seg := func(a_from: float, a_to: float, col: Color) -> void:
		draw_arc(c, bm, deg_to_rad(a_from), deg_to_rad(a_to), maxi(3, int((a_to - a_from) / 4.0)), col.lightened(lift), bw, true)
	seg.call(-90.0, 40.0, Color("7a3219"))
	seg.call(40.0, 125.0, Color("f2a52a"))
	seg.call(125.0, 145.0, Color("d28937"))
	seg.call(145.0, 185.0, Color("8a5c30"))
	seg.call(185.0, 250.0, Color("f8c585"))
	seg.call(250.0, 268.0, Color("f2ad68"))
	# dark ring (0.80 .. 0.865 R) and the face's smooth gradient inside it
	draw_circle(c, r * 0.865, Color("45150a"), true, -1.0, true)
	var stops := [[0.0, Color("e85a2a")], [0.10, Color("e35529")], [0.20, Color("d85320")], [0.30, Color("c34718")], [0.40, Color("b23b15")], [0.50, Color("973014")], [0.60, Color("822c0f")], [0.70, Color("722310")], [0.75, Color("621f0d")], [0.80, Color("561a09")]]
	_radial_fill(c, r, stops, lift)
	# glossy crescent up-left at 0.68 R
	draw_arc(c, r * 0.68, deg_to_rad(188.0), deg_to_rad(262.0), 24, Color(0.93, 0.56, 0.38, 0.75), r * 0.06, true)
	if active:
		draw_arc(c, r * 0.94, 0.0, TAU, 96, GOLD, 2.5, true)
	var t: Texture2D = preload("res://game/ui/HudArt.gd").tex("skill_stick") if glyph_rect.size != Vector2.ZERO else null
	if t != null:
		draw_texture_rect(t, glyph_rect, false)

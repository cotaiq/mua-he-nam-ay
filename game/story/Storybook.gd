extends CanvasLayer
# game/story/Storybook.gd (plan 6, S3): Grandma's bedtime story. A dark screen lit by
# a swaying oil lamp (a flickering vignette), one picture per page drawn in the
# style of Đông Hồ woodblock prints and shadow puppets, the words whispered under
# it at 25 characters a second, and at the end the grown-up's line (narrator_end).
#
#   var sb = preload("res://game/story/Storybook.gd").new()   # then add_child(sb)
#   sb.setup(game)                                            # optional: takes / gives back movement_locked
#   await sb.play(scene)  # scene = {"type": "storybook", "pages": [{"art", "text"}], "narrator_end"?}
#
# E / Space / Enter / click: the first press shows the whole line, the next turns
# the page; Esc skips the whole story. One story at a time; a second play() waits.
#
# ART. `art` of a page is either a dictionary {"bg": <bg>, "shapes": [[name, x, y, s], ...]}
# or a name (assets/story_art/<name>.json holding such a dictionary, else
# assets/story_art/<name>.png, else a scene drawn from the name so a page always
# has a picture). x, y are fractions of the picture (x from the left, y from the top,
# y is where a standing shape has its feet); s is the size, 1.0 = a shape 40 % of
# the picture high. Shapes are drawn in the order given, later ones in front.
#   bg:     day | dusk | dawn | night   (the paper of the print; night is a lit
#           shadow-puppet screen: deep amber paper, black cut-outs)
#   shapes: tree          a broad village tree
#           cay_gao       the tall kapok with red blossoms
#           figure_white  a gentle figure in a white robe with long dark hair
#           figure_child  a child with a red scarf
#           moon          the moon, pale with a red ring
#           house         a tiled-roof house with a lit door and a red lantern
#           lamp          an oil lamp with a red-gold flame
#           well          a village well
#           wolf          a wolf sitting in profile (drawn soft, never fierce)
#           mountain      a range of two peaks
#           water         rows of scalloped waves (s = width)
#           star          a four-pointed star
# The words are data (the story tables); the only text here is the key hint.

const VOCAB := ["tree", "cay_gao", "figure_white", "figure_child", "moon", "house", "lamp", "well", "wolf", "mountain", "water", "star"]
const BGS := ["day", "dusk", "dawn", "night"]
const ART_DIR := "res://assets/story_art/"

signal finished # a story ended (told to the end, or skipped)

const CPS := 25.0 # characters per second: a whisper
const LAYER := 38
const FADE_IN := 0.8
const PAGE_FADE := 0.6
const RELEASE_FRAMES := 2 # see Dialogue._end: the closing press must not reach the world
const FONT_NAMES := ["Segoe UI", "Inter", "Roboto", "Noto Sans", "Arial"]
const TEXT_INK := Color(0.96, 0.88, 0.7)
const HINT_INK := Color(0.96, 0.88, 0.7, 0.4)
const DARK := Color(0.035, 0.02, 0.018)

var game = null

var _root: Control
var _black: ColorRect
var _art: ArtCanvas
var _glow: TextureRect # the lamp's vignette
var _label: Label
var _hint: Label
var _font_italic: SystemFont

var _scene: Dictionary = {}
var _pages: Array = []
var _page := -1
var _ending := false
var _cur_text := ""
var _shown := 0.0
var _busy := false
var _pass_id := 0
var _closing := false
var _owns_lock := false
var _release_wait := 0
var _clock := 0.0
var _fade := 0.0 # 0..1: the whole screen coming up from black
var _page_fade := 0.0


func _init() -> void:
	name = "Storybook"
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()


func setup(g) -> void:
	game = g


# ------------------------------------------------------------ public

func play(scene: Dictionary, _cast: Dictionary = {}) -> void:
	while _busy and not _closing:
		await finished
	if _closing:
		return
	var pages: Array = []
	var raw = scene.get("pages", [])
	if raw is Array:
		for p in raw:
			if p is Dictionary and str(p.get("text", "")) != "":
				pages.append(p)
	var last := str(scene.get("narrator_end", ""))
	if pages.is_empty() and last == "":
		return
	_busy = true
	_pass_id += 1
	var mine := _pass_id
	_scene = scene
	_pages = pages
	_page = -1
	_ending = false
	_clock = 0.0
	_fade = 0.0
	_lock()
	_root.visible = true
	_next_page()
	while _busy and _pass_id == mine:
		await finished


func is_playing() -> bool:
	return _busy


func page_index() -> int:
	return _page


func page_count() -> int:
	return _pages.size()


func ending() -> bool:
	return _ending


func current_text() -> String:
	return _cur_text


func shown_chars() -> int:
	return int(floorf(_shown + 0.000001))


func current_art() -> Dictionary:
	return _art.art if _art != null else {}


# E / Space / a click: finish the line being typed, else the next page.
func press() -> void:
	if not _busy:
		return
	if _shown < float(_cur_text.length()):
		_shown = float(_cur_text.length())
		_apply_shown()
		return
	_next_page()


func skip() -> void:
	if _busy:
		_end()


func handle_input(event: InputEvent) -> bool:
	if not _busy:
		return false
	if event is InputEventKey:
		var k := event as InputEventKey
		var code: int = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
		if code == KEY_E or k.is_action("act_interact") or code == KEY_SPACE or code == KEY_ENTER or code == KEY_KP_ENTER:
			if k.pressed and not k.echo:
				press()
			return true
		if code == KEY_ESCAPE:
			if k.pressed and not k.echo:
				skip()
			return true
		return false
	if event is InputEventMouseButton:
		var m := event as InputEventMouseButton
		if m.button_index == MOUSE_BUTTON_LEFT:
			if m.pressed:
				press()
			return true
	return false


func tick(delta: float) -> void:
	if _owns_lock and not _lock_held():
		_owns_lock = false
		_release_wait = 0
	if _release_wait > 0:
		_release_wait -= 1
		if _release_wait == 0:
			_unlock()
	if not _busy:
		return
	_clock += delta
	_fade = minf(1.0, _fade + delta / FADE_IN)
	_page_fade = minf(1.0, _page_fade + delta / PAGE_FADE)
	var total := float(_cur_text.length())
	if _shown < total:
		_shown = minf(total, _shown + CPS * delta)
		_apply_shown()
	_black.color.a = _fade
	_art.modulate.a = _page_fade * _fade * (0.0 if _ending else 1.0)
	_label.modulate.a = _fade
	# the lamp: a slow sway with a quick flicker on top
	var flick := 0.78 + 0.10 * sin(_clock * 2.3) + 0.06 * sin(_clock * 7.1 + 1.3) + 0.04 * sin(_clock * 13.7)
	_glow.modulate.a = clampf(flick, 0.0, 1.0) * _fade
	_art.brightness = 0.96 + 0.04 * sin(_clock * 6.0 + 0.5)
	_art.queue_redraw()


# ------------------------------------------------------------ art

# The picture data of a page's `art` (a dictionary, a name, or nothing):
# {"bg": String, "shapes": [[name, x, y, s]], "png"?: path}. Never empty.
static func resolve_art(art) -> Dictionary:
	var d: Dictionary = {}
	if art is Dictionary:
		d = art
	elif art is String and str(art) != "":
		var name := str(art)
		var jp := ART_DIR + name + ".json"
		if FileAccess.file_exists(jp):
			var v = JSON.parse_string(FileAccess.get_file_as_string(jp))
			if v is Dictionary:
				d = v
		if d.is_empty() and ResourceLoader.exists(ART_DIR + name + ".png"):
			return {"bg": "night", "shapes": [], "png": ART_DIR + name + ".png"}
		if d.is_empty():
			d = _default_art(name)
	if d.is_empty():
		d = _default_art("")
	var bg := str(d.get("bg", "night"))
	if not (bg in BGS):
		bg = "night"
	var shapes: Array = []
	var raw = d.get("shapes", [])
	if raw is Array:
		for row in raw:
			if not (row is Array) or (row as Array).size() < 3 or not (str(row[0]) in VOCAB):
				continue
			var s := float(row[3]) if (row as Array).size() > 3 else 1.0
			shapes.append([str(row[0]), clampf(float(row[1]), -0.2, 1.2), clampf(float(row[2]), -0.2, 1.4), clampf(s, 0.1, 4.0)])
	if shapes.is_empty():
		return resolve_art(_default_art(""))
	return {"bg": bg, "shapes": shapes}


# A scene made from a name: the same name always gives the same picture.
static func _default_art(name: String) -> Dictionary:
	var h := absi(name.hash())
	var bgs := ["night", "dusk", "night", "dawn"]
	var trees := ["tree", "cay_gao", "tree"]
	var s: Array = [
		["mountain", 0.7, 0.72, 1.6],
		[trees[h % 3], 0.22 + float(h % 7) * 0.02, 0.82, 1.1],
		["house", 0.68, 0.86, 0.9],
		["moon", 0.28 + float((h >> 3) % 5) * 0.1, 0.2, 0.8],
		["lamp", 0.52, 0.9, 0.5],
	]
	return {"bg": bgs[(h >> 5) % 4], "shapes": s}


# ------------------------------------------------------------ engine hooks

func _process(delta: float) -> void:
	tick(delta)


func _input(event: InputEvent) -> void:
	if handle_input(event):
		get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	_close()


func _enter_tree() -> void:
	_closing = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_close()


func _close() -> void:
	_closing = true
	if _busy:
		_end(false)
	else:
		_unlock()


# ------------------------------------------------------------ internals

func _next_page() -> void:
	if _ending:
		_end()
		return
	_page += 1
	if _page >= _pages.size():
		var last := str(_scene.get("narrator_end", ""))
		if last == "":
			_end()
			return
		_ending = true
		_cur_text = last
		_show_text(true)
		return
	var p: Dictionary = _pages[_page]
	_cur_text = str(p.get("text", ""))
	_art.set_art(resolve_art(p.get("art")))
	_page_fade = 0.0
	_show_text(false)


func _show_text(centered: bool) -> void:
	_shown = 0.0
	_label.text = _cur_text
	_label.visible_characters = 0
	if centered:
		# the grown-up's line stands alone on the dark screen
		_label.set_anchors_preset(Control.PRESET_CENTER)
		_label.anchor_left = 0.2
		_label.anchor_right = 0.8
		_label.anchor_top = 0.42
		_label.anchor_bottom = 0.58
		_label.offset_left = 0.0
		_label.offset_right = 0.0
		_label.offset_top = 0.0
		_label.offset_bottom = 0.0
		_label.add_theme_font_size_override("font_size", 30)
	else:
		_label.anchor_left = 0.19
		_label.anchor_right = 0.81
		_label.anchor_top = 0.8
		_label.anchor_bottom = 0.94
		_label.offset_left = 0.0
		_label.offset_right = 0.0
		_label.offset_top = 0.0
		_label.offset_bottom = 0.0
		_label.add_theme_font_size_override("font_size", 25)


func _apply_shown() -> void:
	_label.visible_characters = shown_chars()


func _end(hold_lock := true) -> void:
	_busy = false
	_pages = []
	_root.visible = false
	if hold_lock and _owns_lock:
		_release_wait = RELEASE_FRAMES
	else:
		_unlock()
	finished.emit()


func _lock_held() -> bool:
	return game != null and is_instance_valid(game) and "movement_locked" in game and bool(game.movement_locked)


func _lock() -> void:
	if game == null or not is_instance_valid(game) or not ("movement_locked" in game):
		return
	if _owns_lock:
		_release_wait = 0
	elif not game.movement_locked:
		game.movement_locked = true
		_owns_lock = true


func _unlock() -> void:
	if _owns_lock:
		if game != null and is_instance_valid(game):
			game.movement_locked = false
		_owns_lock = false


func _sys_font(italic: bool) -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(FONT_NAMES)
	f.font_weight = 400
	f.font_italic = italic
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return f


func _build() -> void:
	_font_italic = _sys_font(true)
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP # a click here turns the page, not the world's
	_root.visible = false
	add_child(_root)
	_black = ColorRect.new()
	_black.color = Color(DARK.r, DARK.g, DARK.b, 0.0)
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_black)
	_art = ArtCanvas.new()
	_art.name = "Art"
	# the picture: a 4:3 print, centred in the upper part of the screen
	_art.anchor_left = 0.5
	_art.anchor_right = 0.5
	_art.anchor_top = 0.06
	_art.anchor_bottom = 0.06
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_art)
	_root.resized.connect(_fit_art)
	_glow = TextureRect.new()
	_glow.name = "LampGlow"
	_glow.texture = _radial_vignette()
	_glow.stretch_mode = TextureRect.STRETCH_SCALE
	_glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_glow)
	_label = Label.new()
	_label.name = "Words"
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", _font_italic)
	_label.add_theme_color_override("font_color", TEXT_INK)
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	_label.add_theme_constant_override("shadow_offset_y", 1)
	_label.add_theme_constant_override("shadow_outline_size", 3)
	_label.add_theme_constant_override("line_spacing", 6)
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_label)
	_hint = Label.new()
	_hint.text = "E / bấm: lật trang    Esc: bỏ qua"
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.anchor_left = 0.0
	_hint.anchor_right = 1.0
	_hint.anchor_top = 1.0
	_hint.anchor_bottom = 1.0
	_hint.offset_top = -34.0
	_hint.offset_bottom = -10.0
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override("font_size", 13)
	_hint.add_theme_color_override("font_color", HINT_INK)
	_root.add_child(_hint)
	_fit_art()


# Keep the picture 4:3 and centred whatever the window.
func _fit_art() -> void:
	if _art == null or _root == null:
		return
	var vp := _root.size
	if vp.x < 1.0 or vp.y < 1.0:
		vp = Vector2(1280.0, 720.0)
	var h := vp.y * 0.70
	var w := minf(h * 4.0 / 3.0, vp.x * 0.86)
	h = w * 3.0 / 4.0
	_art.offset_left = -w * 0.5
	_art.offset_right = w * 0.5
	_art.offset_top = 0.0
	_art.offset_bottom = h


static func _radial_vignette() -> GradientTexture2D:
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for i in 12:
		var x := float(i) / 11.0
		var e := x * x * (3.0 - 2.0 * x) # smoothstep: no visible ring
		offs.append(x)
		cols.append(Color(0.02, 0.01, 0.0, 0.94 * e))
	g.offsets = offs
	g.colors = cols
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.42)
	t.fill_to = Vector2(1.0, 0.42)
	t.width = 256
	t.height = 256
	return t


# ------------------------------------------------------------ the picture

# A Control that draws one page's picture.
class ArtCanvas:
	extends Control

	const INK := Color(0.12, 0.085, 0.075)
	const RED := Color(0.72, 0.19, 0.15)
	const CREAM := Color(0.97, 0.93, 0.8)
	const FLAME := Color(0.98, 0.74, 0.26)

	var art: Dictionary = {}
	var brightness := 1.0
	var _tex: Texture2D = null

	func _init() -> void:
		clip_contents = true # nothing is drawn outside the print

	func set_art(a: Dictionary) -> void:
		art = a
		_tex = null
		if a.has("png"):
			var t = load(str(a.png))
			_tex = t if t is Texture2D else null
		queue_redraw()

	func paper(bg: String) -> Color:
		match bg:
			"day":
				return Color(0.95, 0.89, 0.72)
			"dusk":
				return Color(0.93, 0.74, 0.5)
			"dawn":
				return Color(0.96, 0.84, 0.7)
		return Color(0.84, 0.6, 0.3) # night: the lit screen of a shadow play

	func _draw() -> void:
		var sz := size
		if sz.x < 4.0 or sz.y < 4.0 or art.is_empty():
			return
		var bg := str(art.get("bg", "night"))
		var p := paper(bg).lerp(Color.WHITE, 0.0) * brightness
		p.a = 1.0
		if _tex != null:
			draw_texture_rect(_tex, Rect2(Vector2.ZERO, sz), false, Color(brightness, brightness, brightness))
			_frame(sz)
			return
		draw_rect(Rect2(Vector2.ZERO, sz), p)
		_sky(sz, bg, p)
		_ground(sz, p)
		for s in art.get("shapes", []):
			_shape(str(s[0]), Vector2(float(s[1]) * sz.x, float(s[2]) * sz.y), float(s[3]) * sz.y * 0.4, sz, bg)
		_frame(sz)

	# --- the paper: a soft centre light, a red sun/band for dusk and dawn
	func _sky(sz: Vector2, bg: String, p: Color) -> void:
		var centre := Vector2(sz.x * 0.5, sz.y * 0.4)
		for i in 7:
			var f := float(7 - i) / 7.0
			draw_circle(centre, sz.y * (0.18 + 0.62 * f), p.lightened(0.06 * (1.0 - f)) if bg == "night" else p.darkened(0.05 * f), true)
		if bg == "dusk" or bg == "dawn":
			var r := sz.y * 0.16
			draw_circle(Vector2(sz.x * 0.5, sz.y * 0.68), r, RED.lerp(p, 0.15), true)
			for k in 3:
				var y := sz.y * (0.44 + 0.05 * k)
				draw_line(Vector2(sz.x * 0.08, y), Vector2(sz.x * 0.92, y), RED.lerp(p, 0.55), 2.0)
		# faint woodblock grain
		for k in 26:
			var y2 := sz.y * (float(k) + 0.5) / 26.0
			draw_line(Vector2(0.0, y2), Vector2(sz.x, y2), Color(INK.r, INK.g, INK.b, 0.025), 1.0)

	func _ground(sz: Vector2, p: Color) -> void:
		var top := sz.y * 0.8
		var pts := PackedVector2Array()
		var n := 24
		for i in n + 1:
			var x := sz.x * float(i) / float(n)
			pts.append(Vector2(x, top + sin(float(i) * 0.9) * sz.y * 0.012))
		var poly := pts.duplicate()
		poly.append(Vector2(sz.x, sz.y))
		poly.append(Vector2(0.0, sz.y))
		draw_colored_polygon(poly, p.darkened(0.2))
		draw_polyline(pts, INK, 2.5, true)
		for i in 9:
			var x2 := sz.x * (0.06 + 0.115 * float(i))
			draw_line(Vector2(x2, top + sz.y * 0.05), Vector2(x2 + sz.x * 0.03, top + sz.y * 0.05), Color(INK.r, INK.g, INK.b, 0.5), 2.0)

	# a double border with a red inner line, like the print's frame
	func _frame(sz: Vector2) -> void:
		draw_rect(Rect2(Vector2.ZERO, sz), INK, false, 6.0)
		draw_rect(Rect2(Vector2(9, 9), sz - Vector2(18, 18)), RED, false, 2.0)

	# --- one shape. `o` is where it stands, `k` a "unit" (a shape at scale 1 is 0.4 of the picture high)
	func _shape(name: String, o: Vector2, k: float, sz: Vector2, bg: String) -> void:
		match name:
			"tree":
				_tree(o, k)
			"cay_gao":
				_cay_gao(o, k)
			"figure_white":
				_figure_white(o, k)
			"figure_child":
				_figure_child(o, k)
			"moon":
				_moon(o, k)
			"house":
				_house(o, k)
			"lamp":
				_lamp(o, k)
			"well":
				_well(o, k)
			"wolf":
				_wolf(o, k)
			"mountain":
				_mountain(o, k, sz, bg)
			"water":
				_water(o, k)
			"star":
				_star(o, k)

	func _poly(pts: Array, col: Color) -> void:
		var v := PackedVector2Array()
		for q in pts:
			v.append(q)
		draw_colored_polygon(v, col)

	func _tree(o: Vector2, k: float) -> void:
		_poly([o + Vector2(-0.07, 0) * k, o + Vector2(-0.045, -0.5) * k, o + Vector2(0.045, -0.5) * k, o + Vector2(0.07, 0) * k], INK)
		var cs := [Vector2(0, -0.78), Vector2(-0.24, -0.62), Vector2(0.24, -0.62), Vector2(-0.12, -0.94), Vector2(0.14, -0.9)]
		var rs := [0.3, 0.22, 0.22, 0.2, 0.2]
		for i in cs.size():
			draw_circle(o + cs[i] * k, rs[i] * k, INK, true)
		# cut-out leaf dots, as in a woodblock
		for i in 9:
			var a := float(i) * 2.399
			var r := (0.06 + 0.035 * float(i % 4)) * k
			draw_circle(o + Vector2(0, -0.74) * k + Vector2(cos(a), sin(a)) * r * 1.8, 0.02 * k, paper_dot(), true)

	func paper_dot() -> Color:
		return paper(str(art.get("bg", "night"))).darkened(0.05)

	func _cay_gao(o: Vector2, k: float) -> void:
		# the kapok: a tall fluted trunk, flat spreading tiers, red blossoms
		_poly([o + Vector2(-0.16, 0) * k, o + Vector2(-0.06, -0.55) * k, o + Vector2(-0.04, -1.05) * k, o + Vector2(0.04, -1.05) * k, o + Vector2(0.06, -0.55) * k, o + Vector2(0.16, 0) * k], INK)
		for t in 3:
			var y := -0.75 - 0.2 * float(t)
			var w := 0.55 - 0.13 * float(t)
			draw_polyline(PackedVector2Array([o + Vector2(0, y) * k, o + Vector2(-w * 0.55, y - 0.06) * k, o + Vector2(-w, y - 0.03) * k]), INK, maxf(2.0, 0.035 * k), true)
			draw_polyline(PackedVector2Array([o + Vector2(0, y) * k, o + Vector2(w * 0.55, y - 0.06) * k, o + Vector2(w, y - 0.03) * k]), INK, maxf(2.0, 0.035 * k), true)
			draw_circle(o + Vector2(-w, y - 0.03) * k, 0.07 * k, INK, true)
			draw_circle(o + Vector2(w, y - 0.03) * k, 0.07 * k, INK, true)
		draw_circle(o + Vector2(0, -1.12) * k, 0.1 * k, INK, true)
		for i in 14:
			var a := float(i) * 1.7
			var q := o + Vector2(cos(a) * (0.16 + 0.07 * float(i % 5)) * 1.5, -0.78 - 0.07 * float(i % 6) + sin(a) * 0.04) * k
			draw_circle(q, 0.028 * k, RED, true)

	func _figure_white(o: Vector2, k: float) -> void:
		var robe := Color(0.98, 0.96, 0.9)
		# long dark hair behind
		_poly([o + Vector2(-0.09, -0.86) * k, o + Vector2(0.09, -0.86) * k, o + Vector2(0.13, -0.3) * k, o + Vector2(-0.13, -0.3) * k], INK)
		# the robe: a bell, ink outline
		var body := [o + Vector2(-0.07, -0.76) * k, o + Vector2(0.07, -0.76) * k, o + Vector2(0.17, 0) * k, o + Vector2(-0.17, 0) * k]
		_poly(body, robe)
		draw_polyline(PackedVector2Array([body[0], body[3], body[2], body[1]]), INK, 2.5, true)
		draw_polyline(PackedVector2Array([o + Vector2(-0.07, -0.76) * k, o + Vector2(0.07, -0.76) * k]), INK, 2.5, true)
		# sleeves resting
		_poly([o + Vector2(-0.07, -0.72) * k, o + Vector2(-0.16, -0.4) * k, o + Vector2(-0.09, -0.4) * k], robe)
		_poly([o + Vector2(0.07, -0.72) * k, o + Vector2(0.16, -0.4) * k, o + Vector2(0.09, -0.4) * k], robe)
		# the head
		draw_circle(o + Vector2(0, -0.84) * k, 0.075 * k, robe, true)
		draw_arc(o + Vector2(0, -0.84) * k, 0.075 * k, 0.0, TAU, 20, INK, 2.5, true)
		draw_arc(o + Vector2(0, -0.86) * k, 0.075 * k, PI, TAU, 12, INK, maxf(2.0, 0.05 * k), true) # hair line over the brow
		# a red sash
		draw_line(o + Vector2(-0.075, -0.5) * k, o + Vector2(0.075, -0.5) * k, RED, maxf(2.0, 0.03 * k))

	func _figure_child(o: Vector2, k: float) -> void:
		var h := 0.6 # a child is smaller
		draw_circle(o + Vector2(0, -0.53) * k * h / 0.6, 0.075 * k, INK, true)
		_poly([o + Vector2(-0.06, -0.44) * k, o + Vector2(0.06, -0.44) * k, o + Vector2(0.075, -0.2) * k, o + Vector2(-0.075, -0.2) * k], INK)
		draw_line(o + Vector2(-0.03, -0.2) * k, o + Vector2(-0.035, 0) * k, INK, maxf(2.5, 0.05 * k))
		draw_line(o + Vector2(0.03, -0.2) * k, o + Vector2(0.035, 0) * k, INK, maxf(2.5, 0.05 * k))
		draw_line(o + Vector2(-0.06, -0.42) * k, o + Vector2(-0.12, -0.28) * k, INK, maxf(2.0, 0.035 * k))
		draw_line(o + Vector2(0.06, -0.42) * k, o + Vector2(0.12, -0.3) * k, INK, maxf(2.0, 0.035 * k))
		# the red scarf and its tail
		draw_line(o + Vector2(-0.06, -0.445) * k, o + Vector2(0.06, -0.445) * k, RED, maxf(3.0, 0.04 * k))
		_poly([o + Vector2(0.04, -0.44) * k, o + Vector2(0.11, -0.36) * k, o + Vector2(0.075, -0.34) * k], RED)
		# two topknots
		draw_circle(o + Vector2(-0.055, -0.6) * k, 0.02 * k, INK, true)
		draw_circle(o + Vector2(0.055, -0.6) * k, 0.02 * k, INK, true)

	func _moon(o: Vector2, k: float) -> void:
		var r := 0.28 * k
		draw_circle(o, r * 1.12, RED, true)
		draw_circle(o, r * 1.04, paper(str(art.get("bg", "night"))).lerp(CREAM, 0.6), true)
		draw_circle(o, r, CREAM, true)
		# the shadows on the moon
		draw_circle(o + Vector2(-0.35, -0.2) * r, r * 0.16, Color(0.9, 0.84, 0.66), true)
		draw_circle(o + Vector2(0.25, 0.3) * r, r * 0.22, Color(0.9, 0.84, 0.66), true)

	func _house(o: Vector2, k: float) -> void:
		var w := 0.5
		_poly([o + Vector2(-w * 0.5, 0) * k, o + Vector2(-w * 0.5, -0.3) * k, o + Vector2(w * 0.5, -0.3) * k, o + Vector2(w * 0.5, 0) * k], INK)
		# tiled roof, eaves out
		_poly([o + Vector2(-w * 0.72, -0.28) * k, o + Vector2(-w * 0.28, -0.58) * k, o + Vector2(w * 0.28, -0.58) * k, o + Vector2(w * 0.72, -0.28) * k], INK)
		for i in 4:
			var y := -0.34 - 0.06 * float(i)
			var hw := w * (0.62 - 0.09 * float(i))
			draw_line(o + Vector2(-hw, y) * k, o + Vector2(hw, y) * k, paper_dot(), 1.5)
		# the lit door and a window
		_poly([o + Vector2(-0.06, 0) * k, o + Vector2(-0.06, -0.2) * k, o + Vector2(0.06, -0.2) * k, o + Vector2(0.06, 0) * k], FLAME)
		_poly([o + Vector2(0.14, -0.13) * k, o + Vector2(0.14, -0.22) * k, o + Vector2(0.21, -0.22) * k, o + Vector2(0.21, -0.13) * k], FLAME.darkened(0.1))
		# the red lantern by the eave
		draw_line(o + Vector2(-0.19, -0.3) * k, o + Vector2(-0.19, -0.24) * k, INK, 1.5)
		draw_circle(o + Vector2(-0.19, -0.21) * k, 0.032 * k, RED, true)

	func _lamp(o: Vector2, k: float) -> void:
		var flame := o + Vector2(0, -0.36) * k
		draw_circle(flame, 0.2 * k, Color(FLAME.r, FLAME.g, FLAME.b, 0.18), true)
		draw_circle(flame, 0.12 * k, Color(FLAME.r, FLAME.g, FLAME.b, 0.3), true)
		_poly([o + Vector2(-0.12, 0) * k, o + Vector2(-0.07, -0.14) * k, o + Vector2(0.07, -0.14) * k, o + Vector2(0.12, 0) * k], INK) # the oil reservoir
		draw_line(o + Vector2(0, -0.14) * k, o + Vector2(0, -0.2) * k, INK, maxf(2.0, 0.03 * k))
		# the glass chimney
		draw_arc(o + Vector2(0, -0.32) * k, 0.07 * k, 0.0, TAU, 16, INK, 2.0, true)
		_poly([o + Vector2(0, -0.44) * k, o + Vector2(-0.035, -0.32) * k, o + Vector2(0, -0.22) * k, o + Vector2(0.035, -0.32) * k], RED)
		_poly([o + Vector2(0, -0.4) * k, o + Vector2(-0.018, -0.32) * k, o + Vector2(0, -0.26) * k, o + Vector2(0.018, -0.32) * k], FLAME)

	func _well(o: Vector2, k: float) -> void:
		# a round brick ring seen from the side, two posts and a beam
		_poly([o + Vector2(-0.22, 0) * k, o + Vector2(-0.22, -0.2) * k, o + Vector2(0.22, -0.2) * k, o + Vector2(0.22, 0) * k], INK)
		for i in 3:
			var y := -0.05 - 0.05 * float(i)
			draw_line(o + Vector2(-0.2, y) * k, o + Vector2(0.2, y) * k, paper_dot(), 1.2)
		draw_line(o + Vector2(-0.17, -0.2) * k, o + Vector2(-0.17, -0.62) * k, INK, maxf(3.0, 0.05 * k))
		draw_line(o + Vector2(0.17, -0.2) * k, o + Vector2(0.17, -0.62) * k, INK, maxf(3.0, 0.05 * k))
		draw_line(o + Vector2(-0.24, -0.62) * k, o + Vector2(0.24, -0.62) * k, INK, maxf(3.0, 0.05 * k))
		draw_line(o + Vector2(0, -0.62) * k, o + Vector2(0, -0.4) * k, RED, 1.6)
		_poly([o + Vector2(-0.04, -0.4) * k, o + Vector2(0.04, -0.4) * k, o + Vector2(0.03, -0.32) * k, o + Vector2(-0.03, -0.32) * k], INK)

	func _wolf(o: Vector2, k: float) -> void:
		# sitting in profile, facing right, head lifted: a soft silhouette
		_poly([o + Vector2(-0.2, 0) * k, o + Vector2(-0.24, -0.12) * k, o + Vector2(-0.16, -0.32) * k, o + Vector2(0.0, -0.46) * k, o + Vector2(0.06, -0.6) * k, o + Vector2(0.07, -0.68) * k, o + Vector2(0.09, -0.8) * k, o + Vector2(0.13, -0.69) * k, o + Vector2(0.2, -0.68) * k, o + Vector2(0.3, -0.62) * k, o + Vector2(0.34, -0.6) * k, o + Vector2(0.3, -0.56) * k, o + Vector2(0.17, -0.54) * k, o + Vector2(0.14, -0.4) * k, o + Vector2(0.13, 0) * k], INK)
		draw_polyline(PackedVector2Array([o + Vector2(-0.22, -0.04) * k, o + Vector2(-0.34, -0.03) * k, o + Vector2(-0.42, -0.1) * k, o + Vector2(-0.44, -0.2) * k]), INK, maxf(4.0, 0.07 * k), true) # tail
		draw_circle(o + Vector2(0.2, -0.635) * k, maxf(1.8, 0.014 * k), FLAME, true) # a bright, calm eye

	func _mountain(o: Vector2, k: float, sz: Vector2, bg: String) -> void:
		var w := k * 0.75
		_poly([o + Vector2(-w, 0), o + Vector2(-w * 0.35, -k * 0.62), o + Vector2(-w * 0.05, -k * 0.42), o + Vector2(w * 0.25, -k * 0.85), o + Vector2(w * 1.05, 0)], INK)
		# mist rolling across the slope and a red sun-catch on the high peak
		for i in 2:
			var y := -k * (0.12 + 0.13 * float(i))
			draw_line(o + Vector2(-w * (0.5 - 0.2 * float(i)), y), o + Vector2(w * (0.4 - 0.2 * float(i)), y), Color(paper(bg).r, paper(bg).g, paper(bg).b, 0.55), 2.0)
		draw_line(o + Vector2(w * 0.25, -k * 0.85), o + Vector2(w * 0.38, -k * 0.62), RED, 2.0)

	func _water(o: Vector2, k: float) -> void:
		var w := k * 1.6
		for row in 3:
			var y := o.y + float(row) * k * 0.09
			var x := o.x - w * 0.5 + float(row % 2) * k * 0.08
			var step := k * 0.16
			var n := int(w / step)
			for i in n:
				draw_arc(Vector2(x + step * (float(i) + 0.5), y), step * 0.5, PI, TAU, 8, INK if row != 1 else RED, 2.0, true)

	func _star(o: Vector2, k: float) -> void:
		var r := 0.09 * k
		_poly([o + Vector2(0, -r * 1.6), o + Vector2(r * 0.3, -r * 0.3), o + Vector2(r * 1.6, 0), o + Vector2(r * 0.3, r * 0.3), o + Vector2(0, r * 1.6), o + Vector2(-r * 0.3, r * 0.3), o + Vector2(-r * 1.6, 0), o + Vector2(-r * 0.3, -r * 0.3)], CREAM)
		draw_polyline(PackedVector2Array([o + Vector2(0, -r * 1.6), o + Vector2(r * 0.3, -r * 0.3), o + Vector2(r * 1.6, 0), o + Vector2(r * 0.3, r * 0.3), o + Vector2(0, r * 1.6), o + Vector2(-r * 0.3, r * 0.3), o + Vector2(-r * 1.6, 0), o + Vector2(-r * 0.3, -r * 0.3), o + Vector2(0, -r * 1.6)]), INK, 1.5, true)

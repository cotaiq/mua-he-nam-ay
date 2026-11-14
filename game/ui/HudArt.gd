extends RefCounted
# game/ui/HudArt.gd — the HUD art and places cut from the reference picture
# (artifacts/ui/hud_ref.png, 1672 x 940) by tools/ui/extract_hud_art.py:
# assets/ui/hud/<name>.png (4x the logical size) and layout.json (each
# image's rectangle on the 1280 x 720 canvas and the corner it hangs from).
# `place()` anchors a Control to that corner so other window shapes keep the
# corners; `ref()` turns a reference-picture coordinate into logical px.

const DIR := "res://assets/ui/hud/"
const K := 1280.0 / 1672.0 # one reference pixel in logical px
const W := 1280.0
const H := 940.0 * K # the reference canvas' logical height (719.6)

static var _layout := {}
static var _tex := {}


static func layout() -> Dictionary:
	if _layout.is_empty():
		var f := FileAccess.open(DIR + "layout.json", FileAccess.READ)
		if f != null:
			var d = JSON.parse_string(f.get_as_text())
			if d is Dictionary:
				_layout = d
	return _layout


static func has(name: String) -> bool:
	return layout().has(name)


# The image's rectangle in logical px (top-left origin of the 1280 x 720 canvas).
static func rect(name: String) -> Rect2:
	var r: Array = layout().get(name, {}).get("rect", [0, 0, 0, 0])
	return Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))


static func anchor_of(name: String) -> String:
	return str(layout().get(name, {}).get("anchor", "tl"))


# A skill disc: Vector3(centre x, centre y, radius) in logical px.
static func disc(name: String) -> Vector3:
	var d: Array = layout().get(name, {}).get("disc", [0, 0, 0])
	return Vector3(float(d[0]), float(d[1]), float(d[2]))


# Reference-picture px -> logical px.
static func ref(v):
	return v * K


# The texture with mipmaps (drawn at a quarter of its size or less).
static func tex(name: String) -> Texture2D:
	if _tex.has(name):
		return _tex[name]
	var t: Texture2D = null
	var path := DIR + name + ".png"
	if ResourceLoader.exists(path):
		var src: Texture2D = load(path)
		var img := src.get_image() if src != null else null
		if img != null:
			if img.is_compressed():
				img.decompress()
			img.generate_mipmaps()
			t = ImageTexture.create_from_image(img)
	elif FileAccess.file_exists(path):
		var img2 := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img2 != null:
			img2.generate_mipmaps()
			t = ImageTexture.create_from_image(img2)
	_tex[name] = t
	return t


static func _anchor_xy(a: String) -> Vector2:
	match a:
		"tr":
			return Vector2(1, 0)
		"br":
			return Vector2(1, 1)
		"bl":
			return Vector2(0, 1)
		"bc":
			return Vector2(0.5, 1)
	return Vector2.ZERO


# Puts `c` at logical rectangle `r` (as on the 1280 x 720 canvas), hung from
# corner `a` (tl / tr / bl / br / bc).
static func place_rect(c: Control, r: Rect2, a: String) -> void:
	var k := _anchor_xy(a)
	c.anchor_left = k.x
	c.anchor_right = k.x
	c.anchor_top = k.y
	c.anchor_bottom = k.y
	c.offset_left = r.position.x - W * k.x
	c.offset_right = r.end.x - W * k.x
	c.offset_top = r.position.y - H * k.y
	c.offset_bottom = r.end.y - H * k.y


static func place(c: Control, name: String) -> void:
	place_rect(c, rect(name), anchor_of(name))


# A TextureRect of image `name` at its place in the picture.
static func image(name: String) -> TextureRect:
	var r := TextureRect.new()
	r.name = name.capitalize().replace(" ", "")
	r.texture = tex(name)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(r, name)
	return r


# A flat button showing image `name` at its place (the hit box is the image's rectangle).
static func button(name: String, hint: String) -> Button:
	var b := Button.new()
	b.name = name.capitalize().replace(" ", "")
	b.focus_mode = Control.FOCUS_NONE
	b.tooltip_text = hint
	b.flat = true
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]:
		b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	place(b, name)
	var img := image(name)
	img.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	b.add_child(img)
	b.mouse_entered.connect(func(): img.modulate = Color(1.08, 1.08, 1.08))
	b.mouse_exited.connect(func(): img.modulate = Color.WHITE)
	b.button_down.connect(func(): img.modulate = Color(0.85, 0.85, 0.85))
	b.button_up.connect(func(): img.modulate = Color.WHITE)
	return b

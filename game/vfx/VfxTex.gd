extends RefCounted
# Small procedural sprites shared by the skill effects (no files to import):
# a four-point sparkle star, a pointed leaf, a soft dot. Built once, cached.

static var _star: Texture2D = null
static var _leaf: Texture2D = null
static var _dot: Texture2D = null
static var _star5: Texture2D = null


# Four-ray sparkle with a hot core: white centre, thin long rays, soft halo.
static func star() -> Texture2D:
	if _star == null:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var p := Vector2((x + 0.5) / n * 2.0 - 1.0, (y + 0.5) / n * 2.0 - 1.0)
				var r := p.length()
				var core := exp(-r * r * 26.0)
				var halo := exp(-r * r * 7.0) * 0.28
				var rays := (exp(-absf(p.x) * 17.0) * exp(-absf(p.y) * 1.8) + exp(-absf(p.y) * 17.0) * exp(-absf(p.x) * 1.8)) * 0.9
				var d := Vector2(absf(p.x) + absf(p.y), absf(p.x) - absf(p.y)) * 0.7071 # diagonal rays, dimmer
				var diag := (exp(-absf(d.x) * 26.0) * exp(-absf(d.y) * 4.0) + exp(-absf(d.y) * 26.0) * exp(-absf(d.x) * 4.0)) * 0.2
				var a := clampf(core + halo + rays + diag, 0.0, 1.0)
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
		_star = ImageTexture.create_from_image(img)
	return _star


# A leaf: pointed ellipse along +Y with a centre vein a shade lighter.
static func leaf() -> Texture2D:
	if _leaf == null:
		var n := 64
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var p := Vector2((x + 0.5) / n * 2.0 - 1.0, (y + 0.5) / n * 2.0 - 1.0)
				var t := (p.y + 0.9) / 1.8 # 0 at the stalk, 1 at the tip
				var w := 0.5 * sin(clampf(t, 0.0, 1.0) * PI) * (1.0 - 0.35 * t)
				var inside := 1.0 - smoothstep(w - 0.06, w, absf(p.x))
				if t < 0.0 or t > 1.0:
					inside = 0.0
				var vein := 1.0 - 0.35 * exp(-absf(p.x) * 26.0)
				img.set_pixel(x, y, Color(vein, vein, vein, inside))
		_leaf = ImageTexture.create_from_image(img)
	return _leaf


# A five-pointed star: a hot white heart, gold body, a soft glow round it
# (the colour comes from the material / particle colour; this is luminance).
static func star5() -> Texture2D:
	if _star5 == null:
		var n := 96
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var p := Vector2((x + 0.5) / n * 2.0 - 1.0, -((y + 0.5) / n * 2.0 - 1.0))
				var r := p.length()
				var ang := atan2(p.x, p.y) # 0 = up
				# distance to the star outline in polar form
				var seg := TAU / 5.0
				var k := fposmod(ang, seg) / seg # 0..1 across one point
				var tip := 0.82
				var notch := 0.36
				var d := minf(k, 1.0 - k) * 2.0 # 0 on a point's axis .. 1 between two points
				var edge := lerpf(tip, notch, pow(d, 0.8))
				var inside := 1.0 - smoothstep(edge - 0.05, edge + 0.01, r)
				var glow := exp(-maxf(0.0, r - edge * 0.6) * 5.0) * 0.35
				var heart := exp(-r * r * 9.0)
				var a := clampf(inside * (0.75 + 0.25 * heart) + glow * (1.0 - inside), 0.0, 1.0)
				var lum := clampf(0.7 + 0.3 * heart, 0.0, 1.0)
				img.set_pixel(x, y, Color(lum, lum, lum, a))
		_star5 = ImageTexture.create_from_image(img)
	return _star5


static func dot() -> Texture2D:
	if _dot == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.35, Color(1, 1, 1, 0.5))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_dot = t
	return _dot


# Additive, unshaded, billboarded particle/sprite material.
static func sprite_material(tex: Texture2D, additive := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.vertex_color_use_as_albedo = true
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return m

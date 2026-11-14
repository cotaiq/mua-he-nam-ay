extends Control
# Vitals (HP / stamina / chi / XP), skill hotbar with cooldowns, boss bar,
# hurt flash, low-HP vignette and the faint fade.

const SLOTS := [["Q", "combo", "Gậy", "stick", "act_attack"], ["K", "kame", "Chưởng", "kame", "act_kame"], ["C", "dash", "Lướt", "dash", "act_dive"], ["R", "parry", "Đỡ", "parry", "act_parry"], ["H", "meditate", "Thiền", "meditate", "act_meditate"], ["G", "shield", "Lá chắn", "shield", "act_shield"], ["B", "quake", "Chấn địa", "quake", "act_quake"], ["Z", "kick", "Phi cước", "kick", "act_kick"], ["Y", "dinh_than", "Định thân", "dinh_than", "act_dinh_than"], ["J", "star_leap", "Nhảy sao", "star_leap", "act_star_leap"], ["L", "whirlwind", "Lốc gió", "whirlwind", "act_whirlwind"], ["U", "water_bridge", "Cầu nước", "water", "act_water"], ["P", "heal_aura", "Hồi phục", "heal", "act_heal"], ["M", "fireflies", "Đom đóm", "fireflies", "act_fireflies"], ["", "fan", "Quạt Ba Tiêu", "fan", "act_fan"]]
const HudArt = preload("res://game/ui/HudArt.gd")
# The two techniques the reference picture does not show.
const EXTRA_DISCS := {"dinh_than": true, "whirlwind": true}
# The thumb cluster (logical px), W1.8d (plan A): the attack orb keeps its
# corner place and the five everyday techniques sit on a 3 x 3 grid hung from
# the same corner — cell CELL (a 90 px disc plus a 6 px gap), EDGE off both
# edges. The orb takes the grid's corner cells, so the fan keeps the five cells
# round it, from 155 deg (down-left) to 295 deg (up-right), symmetric about
# MID_DEG 225 (screen degrees: 180 = left, 270 = up). The grid is what keeps
# every disc a 90 px (45 dp) target inside a 300 x 300 box: a true arc of five
# 90 px discs cannot fit there while the orb keeps its place.
# The other nine techniques live behind the "..." button (PAGE), each a 90 px
# disc on a panel over the middle of the screen, clear of the stick, Jump / E,
# the orb and the bottom bar.
const ORB_R := 57.4
const GAP := 12.0
const EDGE := 12.0
const MID_DEG := 225.0
const DISC_D := 90.0 # 90 logical px = 45 dp at the 0.5 touch scale
const CELL := 96.0 # disc + 6 px gap: two tap circles never touch
const ORB_OFF := 117.55 # orb centre off each edge: the place the 15-disc arc gave it
const MORE_D := 88.0 # the "..." button, 44 dp like Jump / E
const INNER := ["kame", "dash", "kick", "parry", "shield"]
# The fan's five grid cells, in angular order (bottom-left -> up-right).
const INNER_CELLS := [[2, 0], [2, 1], [2, 2], [1, 2], [0, 2]]
# The "..." button's cell: above the fan's right end, clear of Jump / E and of
# the quest card / compass that hang in the top-right corner.
const MORE_CELL := [0, 3]
# Everything the fan does not show: 14 techniques - 5 = 9 (the 15th disc is
# the attack orb, which keeps its own place).
const PAGE := ["meditate", "quake", "dinh_than", "star_leap", "whirlwind", "water", "heal", "fireflies", "fan"]
# The page: a 5 x 2 grid of the same cells over the middle of the screen.
const PAGE_RECT := Rect2(330.0, 400.0, 498.0, 236.0)
const PAGE_COLS := 5
const HudIcons = preload("res://game/HudIcons.gd")
const INK := Color(0.96, 0.97, 0.95)
const MUTED := Color(0.96, 0.97, 0.95, 0.62)
const GOLD := Color(0.93, 0.8, 0.55)
const SLOT_GAP := 6
const EDGE_GAP := 10 # hotbar sits this far above the screen bottom

var game
var hud # GameHUD, when attached through it (for its fonts)
var status_parent: Control # GameHUD's top-row status panel (set before setup)
var hp_value: Label
var hp_bar: ProgressBar
var st_bar: ProgressBar
var chi_bar: ProgressBar
var level_label: Label
var xp_label: Label
var xp_bar: ProgressBar
var points_dot: Control
var hotbar: Control
var page: Control # the "..." panel: the nine techniques the fan does not show
var more_button # the "..." disc that opens it
var slots := []
var boss_box: VBoxContainer
var boss_name: Label
var boss_bar: ProgressBar
var flash: ColorRect
var vignette: ColorRect
var fade: ColorRect
var _flash := 0.0
var _fade_target := 0.0
var crosshair: Control # bow aim (3b Task 5)


func setup(scene) -> void:
	game = scene
	if not InputMap.has_action("act_fan"):
		InputMap.add_action("act_fan")
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette = _overlay(Color(0.5, 0.0, 0.0, 0.0))
	vignette.material = _vignette_material()
	flash = _overlay(Color(0.8, 0.05, 0.02, 0.0))
	_build_status()
	xp_bar = _bar(self, Color(0.05, 0.85, 0.64), 4)
	xp_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	xp_bar.offset_top = -4
	xp_bar.offset_bottom = 0
	xp_bar.visible = false # not in the reference picture; the level badge shows the level
	# The skill discs in the bottom-right corner (W1.8d): the attack orb and the
	# five everyday techniques on the corner grid (INNER_CELLS), learnt or not
	# (locked ones are washed out with a padlock). The other nine sit on the
	# page behind the "..." button (_build_page).
	hotbar = Control.new()
	hotbar.name = "RadialSkills"
	hotbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := _disc_box()
	HudArt.place_rect(hotbar, box, "br")
	# W1.8 note: the discs ARE the touch skill ring, so touch keeps them —
	# hiding them would leave mobile with no way to cast. Keyboard still shows
	# them too.
	hotbar.visible = preload("res://game/AutoQuality.gd").is_touch_needed()
	add_child(hotbar)
	for i in range(SLOTS.size()):
		var s = SLOTS[i]
		var glyph := str(s[3])
		if glyph != "stick" and not INNER.has(glyph):
			continue # built on the page instead
		var d := _disc_of(glyph)
		var slot := _make_slot(s, Vector2(d.x, d.y) - box.position, d.z)
		hotbar.add_child(slot)
	more_button = preload("res://game/HudMoreButton.gd").new()
	more_button.name = "MoreSkills"
	more_button.position = _more_centre() - box.position - Vector2.ONE * MORE_D * 0.5
	more_button.size = Vector2.ONE * MORE_D
	more_button.tapped.connect(open_page)
	hotbar.add_child(more_button)
	_build_page()
	# boss bar: top centre, between the top-left and top-right clusters
	boss_box = VBoxContainer.new()
	boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	boss_box.add_theme_constant_override("separation", 4)
	boss_box.anchor_left = 0.5
	boss_box.anchor_right = 0.5
	boss_box.offset_left = -210
	boss_box.offset_right = 210
	boss_box.offset_top = 18
	boss_box.offset_bottom = 52
	boss_box.visible = false
	add_child(boss_box)
	boss_name = _text("", 13, INK, 600)
	boss_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boss_box.add_child(boss_name)
	boss_bar = _bar(boss_box, Color(0.62, 0.35, 0.95), 6)
	crosshair = Control.new()
	crosshair.name = "Crosshair"
	crosshair.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair.visible = false
	crosshair.draw.connect(_draw_crosshair)
	add_child(crosshair)
	fade = _overlay(Color(0, 0, 0, 0))
	game.combat.player_hurt.connect(func(_a): _flash = 0.35)
	game.combat.fainted.connect(func(): _fade_target = 1.0)
	game.combat.respawned.connect(func(): _fade_target = 0.0)


# A disc's centre and radius in logical px: the orb, or a cell of the fan.
static func _cell_centre(k: int, m: int) -> Vector2:
	var r := DISC_D * 0.5
	return Vector2(HudArt.W - EDGE - r - k * CELL, HudArt.H - EDGE - r - m * CELL)


static func _disc_of(glyph: String) -> Vector3:
	if glyph == "stick":
		var c := orb_centre()
		return Vector3(c.x, c.y, ORB_R)
	var i := INNER.find(glyph)
	if i >= 0:
		var cell: Array = INNER_CELLS[i]
		var c2 := _cell_centre(int(cell[0]), int(cell[1]))
		return Vector3(c2.x, c2.y, DISC_D * 0.5)
	return Vector3.ZERO


# The orb's centre: it keeps the corner place the 15-disc arc gave it (the
# fan and the "..." button are placed from the canvas corner, not from here).
static func orb_centre() -> Vector2:
	return Vector2(HudArt.W, HudArt.H) - Vector2.ONE * ORB_OFF


# The "..." button's centre: the fan's cell above the middle of the top row.
static func _more_centre() -> Vector2:
	return _cell_centre(int(MORE_CELL[0]), int(MORE_CELL[1]))


# The cluster's box: from the top-left of the orb, the five discs and the "..."
# button to the canvas corner (so the cluster, hung from that corner, keeps its
# places). 294 x 389 px: the fan alone is 282 x 278, the button sits above it.
func _disc_box() -> Rect2:
	var lo := Vector2(INF, INF)
	for s in SLOTS:
		var glyph := str(s[3])
		if glyph != "stick" and not INNER.has(glyph):
			continue
		var d := _disc_of(glyph)
		lo = lo.min(Vector2(d.x - d.z, d.y - d.z))
	lo = lo.min(_more_centre() - Vector2.ONE * MORE_D * 0.5)
	return Rect2(lo, Vector2(HudArt.W, HudArt.H) - lo)


# One skill disc at `centre` (parent space), radius `radius`: the picture's
# glyph kept where it sat on its own disc, the cooldown pie, the locked state
# and the toast when a locked disc is tapped.
func _make_slot(s: Array, centre: Vector2, radius: float) -> Control:
	var slot := preload("res://game/HotbarSlot.gd").new()
	slot.setup(s[0], s[2], s[3], s[4], radius * 2.0)
	var at := Rect2(centre - Vector2.ONE * radius, Vector2.ONE * radius * 2.0)
	slot.position = at.position
	slot.size = at.size
	var g := Rect2()
	if HudArt.has("skill_" + str(s[3])):
		var pic := HudArt.disc("skill_" + str(s[3]))
		var k := radius / pic.z
		g = HudArt.rect("skill_" + str(s[3]))
		g = Rect2((g.position - Vector2(pic.x, pic.y)) * k + centre - at.position, g.size * k)
	slot.set_disc(radius, g)
	slot.blocked.connect(func(message: String):
		if game.has_method("_toast"):
			game._toast(message))
	var def = preload("res://game/Skills.gd").DEFS.get(s[1])
	if def != null:
		slot.tooltip_text += "
" + str(def.desc)
	slots.append([slot, slot.cool, s[1]])
	return slot


# The page behind the "...": a scrim that closes it on an outside tap and a
# panel of the nine techniques the fan does not show. A tap on a disc casts it
# and closes the page (a hold casts for as long as it is held, so Thiền works).
func _build_page() -> void:
	page = Control.new()
	page.name = "SkillPage"
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.visible = false
	# On top of the whole HUD (CombatHUD itself sits at the bottom of GameHUD's
	# root, so a page added here would draw under the status panel and the
	# stick); the preview harness without a GameHUD keeps it local.
	var host: Control = self
	if hud != null and hud.get("root") != null:
		host = hud.root
	host.add_child(page)
	var scrim := Control.new()
	scrim.name = "Scrim"
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed) or (event is InputEventScreenTouch and event.pressed):
			close_page())
	page.add_child(scrim)
	var panel := Panel.new()
	panel.name = "PagePanel"
	panel.position = PAGE_RECT.position
	panel.size = PAGE_RECT.size
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.03, 0.035, 0.9)
	sb.border_color = Color(1, 1, 1, 0.14)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.anti_aliasing = true
	panel.add_theme_stylebox_override("panel", sb)
	page.add_child(panel)
	var title := _text("Các chiêu khác", 13, MUTED, 600)
	title.position = PAGE_RECT.position + Vector2(14, 10)
	page.add_child(title)
	var origin := PAGE_RECT.position + Vector2(12, 40)
	var n := 0
	for glyph in PAGE:
		var row := int(n / PAGE_COLS)
		var col := n % PAGE_COLS
		# the second row holds four: centre it under the five
		var shift := (PAGE_COLS - mini(PAGE.size() - row * PAGE_COLS, PAGE_COLS)) * 0.5 * CELL if row == 1 else 0.0
		var centre := origin + Vector2(DISC_D * 0.5 + shift + col * CELL, DISC_D * 0.5 + row * CELL)
		var s := _slot_of(glyph)
		var slot := _make_slot(s, centre, DISC_D * 0.5)
		slot.one_shot = true
		slot.used.connect(close_page)
		page.add_child(slot)
		n += 1


# The SLOTS row for a glyph.
static func _slot_of(glyph: String) -> Array:
	for s in SLOTS:
		if str(s[3]) == glyph:
			return s
	return []


func open_page() -> void:
	if page == null:
		return
	page.visible = true


func close_page() -> void:
	if page == null:
		return
	page.visible = false


func page_open() -> bool:
	return page != null and page.visible


func _text(value: String, font_size: int, colour: Color, weight: int = 400) -> Label:
	if hud != null:
		var keep: bool = hud.hud_text
		hud.hud_text = true
		var l: Label = hud._label(value, font_size, colour, weight)
		hud.hud_text = keep
		return l
	var l := Label.new()
	l.text = value
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", colour)
	return l


# Player status, as in the reference picture (artifacts/ui/hud_ref.png): the
# crossed swords with the level badge, the title, then the HP pill (value in
# it) and the stamina and chi pills, each with a thin dark outline over a dark
# translucent track. Coordinates are reference px (HudArt.K to logical), all
# relative to the top-left corner; the parent is GameHUD's Status box.
const HP_FILL := Color("f85f3e")
const ST_FILL := Color("fcbf48")
const CHI_FILL := Color("50defd")
const TRACK := Color(0.0, 0.33, 0.45, 0.55)
const BAR_EDGE := Color(0.07, 0.09, 0.1, 0.8)
const BADGE := Vector3(84.0, 88.0, 20.0) # centre, radius (reference px)
const BADGE_FILL := Color("133f4b")
const BADGE_RIM := Color("2b6171")
const LEVEL_GOLD := Color("f3d27a")


func _build_status() -> void:
	var parent: Control = status_parent
	if parent == null:
		var own := Control.new()
		own.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(own)
		parent = own
	var origin: Vector2 = parent.position if status_parent != null else Vector2.ZERO
	var k := HudArt.K
	var swords := HudArt.image("swords")
	swords.position -= origin
	parent.add_child(swords)
	var badge := Control.new()
	badge.name = "LevelBadge"
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.position = Vector2(BADGE.x - BADGE.z, BADGE.y - BADGE.z) * k - origin
	badge.size = Vector2.ONE * BADGE.z * 2.0 * k
	badge.draw.connect(func():
		var c := badge.size * 0.5
		badge.draw_circle(c, BADGE.z * k, BADGE_FILL, true, -1.0, true)
		badge.draw_arc(c, BADGE.z * k - 0.6, 0.0, TAU, 48, BADGE_RIM, 1.2, true))
	parent.add_child(badge)
	level_label = _text("1", 16, LEVEL_GOLD, 700)
	level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	level_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	level_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	level_label.offset_top = 2.0
	level_label.offset_bottom = 2.0
	level_label.offset_left = 2.0
	level_label.offset_right = 2.0
	level_label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)
	badge.add_child(level_label)
	var title := _text("Mùa Hè Năm Ấy", 19, INK, 600)
	title.name = "Title"
	title.position = Vector2(119.0 * k, 18.0 * k) - origin
	parent.add_child(title)
	hp_bar = _pill(parent, Rect2(Vector2(117.5, 56.5) * k - origin, Vector2(329.0, 23.0) * k), HP_FILL)
	hp_value = _text("0/0", 15, Color.WHITE, 600)
	hp_value.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hp_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hp_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# the picture centres the value 7 reference px right of the pill's middle
	hp_value.offset_left = 7.0 * k
	hp_value.offset_right = 7.0 * k
	hp_value.offset_top = -2.5
	hp_value.offset_bottom = -1.0
	hp_bar.add_child(hp_value)
	st_bar = _pill(parent, Rect2(Vector2(118.5, 84.5) * k - origin, Vector2(326.0, 12.0) * k), ST_FILL)
	chi_bar = _pill(parent, Rect2(Vector2(118.5, 101.0) * k - origin, Vector2(326.0, 12.0) * k), CHI_FILL)
	xp_label = _text("0/60 KN", 12, MUTED)
	xp_label.visible = false
	parent.add_child(xp_label)
	points_dot = Control.new()
	points_dot.visible = false
	parent.add_child(points_dot)


# A pill bar at rectangle `r` (logical px, in the parent): dark translucent
# track and the fill, both fully rounded, with a thin dark outline.
func _pill(parent: Control, r: Rect2, fill: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.show_percentage = false
	b.position = r.position
	b.size = r.size
	b.custom_minimum_size = r.size
	var rad := int(ceil(r.size.y * 0.5))
	var bg := StyleBoxFlat.new()
	bg.bg_color = TRACK
	bg.border_color = BAR_EDGE
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(rad)
	bg.anti_aliasing = true
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.border_color = BAR_EDGE
	fg.set_border_width_all(1)
	fg.set_corner_radius_all(rad)
	fg.anti_aliasing = true
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	parent.add_child(b)
	return b


func _vital(parent: Control, icon: String, fill: Color) -> ProgressBar:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 5)
	row.custom_minimum_size.y = 8
	parent.add_child(row)
	var ic := TextureRect.new()
	ic.texture = HudIcons.tex(icon, 8)
	ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ic.custom_minimum_size = Vector2(8, 8)
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(ic)
	var b := _bar(row, fill, 4)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


func _overlay(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r


func _vignette_material() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform float amount = 0.0;
void fragment() {
	float d = length(UV - 0.5) * 1.6;
	COLOR = vec4(0.45, 0.0, 0.0, smoothstep(0.55, 1.1, d) * amount);
}
"""
	m.shader = sh
	return m


func _bar(parent: Control, fill: Color, height: int) -> ProgressBar:
	var b := ProgressBar.new()
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.show_percentage = false
	b.custom_minimum_size = Vector2(0, height)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.13)
	bg.set_corner_radius_all(0)
	var fg := StyleBoxFlat.new()
	fg.bg_color = fill
	fg.set_corner_radius_all(0)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	parent.add_child(b)
	return b


func _process(delta: float) -> void:
	if game == null or game.stats == null:
		return
	var s = game.stats
	hp_bar.max_value = s.max_hp()
	hp_bar.value = s.hp
	st_bar.max_value = s.max_stamina()
	st_bar.value = s.stamina
	chi_bar.max_value = s.max_chi()
	chi_bar.value = s.chi
	var need: int = s.xp_to_next(s.level)
	level_label.text = str(s.level)
	hp_value.text = "%d/%d" % [s.hp, s.max_hp()]
	xp_label.text = "%d/%d KN" % [s.xp, need]
	xp_bar.max_value = need
	xp_bar.value = s.xp
	points_dot.visible = s.points > 0
	points_dot.tooltip_text = "%d điểm kỹ năng · Tạm dừng → Kỹ năng" % s.points
	for si in slots.size():
		var slot = slots[si]
		var tile = slot[0]
		var cool = slot[1]
		var id: String = slot[2]
		var locked: bool = game.skills.rank(id) <= 0
		var ratio: float = game.skills.cooldown_ratio(id)
		if id == "fan":
			locked = not game.inventory.has("quat_ba_tieu")
			var core = game.get("core")
			var in_mail: bool = core != null and int(core.get_at("profile/mailbox/quat_ba_tieu", 0)) > 0
			tile.tooltip_text = "Quạt Ba Tiêu" if not locked else ("Quạt Ba Tiêu đã học, đang ở hộp thư nhà. Dọn 1 ô túi rồi về nhà nhận quạt." if in_mail else "Quạt Ba Tiêu: tìm bí kíp trong Hang Bí Mật để nhận quạt.")
			var ps = game.get("player_skills")
			ratio = 0.0 if ps == null else ps.fan_ratio()
		if id == "dinh_than": # learnt from the cave's pages, not in the skill tree: PlayerSkills owns it
			var ps = game.get("player_skills")
			locked = ps == null or not ps.dinh_than_unlocked()
			ratio = 0.0 if ps == null else ps.dinh_than_ratio()
		# W1.8d: Định thân and Lốc gió live on the page now and show locked
		# with a padlock instead of being hidden.
		tile.set_state(locked, not locked and (Input.is_action_pressed(tile.action) or _skill_active(id)))
		cool.set_locked(locked)
		cool.set_ratio(ratio)
	var boss = game.enemies.active_boss() if game.enemies != null else null
	var boss_near: bool = boss != null and game.player != null and boss.global_position.distance_to(game.player.global_position) <= 30.0
	boss_box.visible = boss_near
	if boss_near:
		# wave 4 Task 5: the treasure compass pill shares the top centre (Sói
		# đầu đàn's bar shows in Hang Dơi, where the compass often points), so
		# the bar sits under it while it shows
		var tr = game.get("treasure")
		var pill = tr.compass if tr != null else null
		var drop := 46.0 if pill != null and is_instance_valid(pill) and pill.visible else 0.0
		boss_box.offset_top = 18.0 + drop
		boss_box.offset_bottom = 52.0 + drop
		boss_name.text = "%s  ·  Pha %d" % [boss.cfg.name, boss.phase]
		boss_bar.max_value = boss.max_hp
		boss_bar.value = boss.hp
	_flash = maxf(0.0, _flash - delta)
	flash.color.a = _flash * 0.9
	var low := clampf(1.0 - s.hp / (s.max_hp() * 0.3), 0.0, 1.0)
	(vignette.material as ShaderMaterial).set_shader_parameter("amount", low * (0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.006)))
	fade.color.a = move_toward(fade.color.a, _fade_target, delta * 1.2)
	var archery = game.aim_source() if game.has_method("aim_source") else game.get("archery")
	var show_cross: bool = archery != null and (archery.aim_blend > 0.05 or float(archery.hit_marker_t) > 0.0)
	crosshair.visible = show_cross
	if show_cross:
		crosshair.queue_redraw()


# Smoked-glass crosshair at the screen centre (the camera's aim ray): a dark
# translucent disc with a hairline rim, four ticks that close in as the bow
# is drawn and a warm arc filling with the draw strength.
# True while skill `id` is visibly running (the slot's warm-gold state).
func _skill_active(id: String) -> bool:
	var c = game.combat
	match id:
		"combo":
			var ps = game.get("player_skills")
			return ps != null and ps.q_down
		"kame":
			return float(game.kame_charge) > 0.0 or float(game.kame_beam_left) > 0.0
		"dash":
			return float(game.roll_left) > 0.0
		"parry":
			return c != null and c.clock < c.parry_until
		"meditate":
			var ps = game.get("player_skills")
			return ps != null and ps.meditating
		"shield":
			return c != null and c.clock < c.shield_until and c.shield_left > 0.0
	return false


func _draw_crosshair() -> void:
	var archery = game.aim_source() if game.has_method("aim_source") else game.get("archery")
	if archery == null:
		return
	var a: float = clampf(archery.aim_blend, 0.0, 1.0)
	var d: float = archery.draw
	var c := crosshair.size * 0.5
	crosshair.draw_circle(c, 17.0, Color(0.03, 0.04, 0.04, 0.34 * a))
	crosshair.draw_arc(c, 17.0, 0.0, TAU, 48, Color(1, 1, 1, 0.22 * a), 1.0, true)
	if d > 0.0:
		crosshair.draw_arc(c, 20.5, -PI * 0.5, -PI * 0.5 + TAU * d, 48, Color(0.93, 0.8, 0.55, 0.85 * a), 2.0, true)
	var gap := lerpf(11.0, 4.0, d)
	var ink := Color(1, 1, 1, 0.9 * a)
	for dir in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		crosshair.draw_line(c + dir * gap, c + dir * (gap + 6.0), Color(0, 0, 0, 0.35 * a), 3.0, true)
		crosshair.draw_line(c + dir * gap, c + dir * (gap + 6.0), ink, 1.5, true)
	crosshair.draw_circle(c, 1.6, ink)
	if d >= 0.95:
		crosshair.draw_circle(c, 2.6, Color(1.0, 0.82, 0.3, a)) # full draw: the gold dot
	var hm: float = float(archery.hit_marker_t)
	if hm > 0.0:
		# the hit mark: a white X (red for the gold), fading
		var hc := Color(1.0, 0.25, 0.2, hm / 0.45) if archery.hit_marker_gold else Color(1, 1, 1, hm / 0.45)
		for dv in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var v: Vector2 = dv.normalized()
			crosshair.draw_line(c + v * 7.0, c + v * 14.0, Color(0, 0, 0, 0.4 * hc.a), 3.5, true)
			crosshair.draw_line(c + v * 7.0, c + v * 14.0, hc, 2.0, true)

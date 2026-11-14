extends Control
# game/life/FishingHUD.gd — the reel-fight tension bar (wave 3b Task 3), in
# GameHUD's smoked-glass style: a thin track with the safe green zone
# (FightSim snaps the line after 1.2 s below 15 or above 90), a tension
# marker, and the distance still to reel in.

const UiKit = preload("res://game/life/UiKit.gd")

const ZONE_LOW := 15.0
const ZONE_HIGH := 90.0
const TRACK_W := 320.0
const TRACK_H := 12.0
const GREEN := Color(0.42, 0.78, 0.46, 0.85)
const DANGER := Color(0.92, 0.36, 0.26)
const INK := Color(0.96, 0.97, 0.95)
const ACCENT := Color(0.93, 0.8, 0.55)

var panel: PanelContainer
var track: Control
var zone: ColorRect
var fill: ColorRect
var marker: ColorRect
var distance_label: Label
var hint_label: Label
var tension := 50.0


func setup(hud) -> void:
	name = "FishingHUD"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", UiKit.glass(hud, 12, Color(0.035, 0.045, 0.045, 0.52), 16, 10))
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -TRACK_W * 0.5 - 16.0
	panel.offset_right = TRACK_W * 0.5 + 16.0
	panel.offset_top = -292
	panel.offset_bottom = -206 # clear of the prompt line (≈ -177) and the hotbar
	add_child(panel)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	var title: Label = hud._caps("KÉO CÁ", 12, ACCENT) if hud != null else UiKit.label(null, "KÉO CÁ", 12, ACCENT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	distance_label = UiKit.label(hud, "Còn 0.0 m", 13, INK, 600)
	head.add_child(distance_label)
	track = Control.new()
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.custom_minimum_size = Vector2(TRACK_W, TRACK_H)
	box.add_child(track)
	var bg := ColorRect.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.color = Color(1, 1, 1, 0.1)
	bg.size = Vector2(TRACK_W, TRACK_H)
	track.add_child(bg)
	zone = ColorRect.new()
	zone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	zone.color = Color(GREEN, 0.32)
	zone.position = Vector2(TRACK_W * ZONE_LOW / 100.0, 0.0)
	zone.size = Vector2(TRACK_W * (ZONE_HIGH - ZONE_LOW) / 100.0, TRACK_H)
	track.add_child(zone)
	fill = ColorRect.new()
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fill.color = GREEN
	fill.position = Vector2(0.0, TRACK_H * 0.25)
	fill.size = Vector2(0.0, TRACK_H * 0.5)
	track.add_child(fill)
	marker = ColorRect.new()
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.color = INK
	marker.size = Vector2(3.0, TRACK_H + 8.0)
	marker.position = Vector2(0.0, -4.0)
	track.add_child(marker)
	hint_label = UiKit.label(hud, "Giữ F để kéo · thả F khi dây căng quá", 12, Color(INK, 0.62))
	box.add_child(hint_label)
	visible = false


func show_fight(t: float, distance: float, reeling: bool) -> void:
	visible = true
	tension = t
	var x := TRACK_W * clampf(t, 0.0, 100.0) / 100.0
	var safe := t >= ZONE_LOW and t <= ZONE_HIGH
	fill.size = Vector2(x, TRACK_H * 0.5)
	fill.color = GREEN if safe else DANGER
	marker.position = Vector2(x - 1.5, -4.0)
	marker.color = INK if safe else DANGER
	distance_label.text = "Còn %.1f m" % maxf(distance, 0.0)
	if t > ZONE_HIGH:
		hint_label.text = "Dây căng quá — thả F!"
	elif t < ZONE_LOW:
		hint_label.text = "Dây chùng — giữ F để kéo!"
	else:
		hint_label.text = "Đang kéo…" if reeling else "Giữ F để kéo · thả F khi dây căng quá"


func hide_fight() -> void:
	visible = false

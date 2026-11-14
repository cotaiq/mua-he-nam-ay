extends RefCounted
# game/EnemyBar.gd: the "Lì" bar over an opponent (plan 5 P2, playful combat).
# It is a stubbornness bar, not health: when it runs out the opponent is
# dazed, scared off, caught... (game/Enemy.gd _defeat). Shared by Enemy, Wolf
# and Thief instead of three copies of the old red health bar.
#
# Two billboard Label3Ds of 12 blocks (a dark back, an orange-yellow fill on
# top) plus a small "LÌ" tag to the left. The pixel offsets are applied in
# screen space, so the bar stays centred over the host whichever way it faces.

const BLOCKS := 12
const FILL := Color(1.0, 0.72, 0.2)
const BACK := Color(0.1, 0.1, 0.1, 0.7)
const PIXEL := 0.0035
const HALF_PX := -157.0 # about half the bar's width, in label pixels


static func build(host: Node3D, y: float) -> Dictionary:
	var bar := {}
	for back in [true, false]:
		var l := Label3D.new()
		l.text = "█".repeat(BLOCKS)
		l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		l.no_depth_test = true
		l.pixel_size = PIXEL
		l.font_size = 32
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.offset = Vector2(HALF_PX, 0.0)
		l.modulate = BACK if back else FILL
		l.outline_size = 0
		l.position = Vector3(0.0, y, 0.0)
		l.visible = false
		host.add_child(l)
		if back:
			bar["back"] = l
		else:
			l.render_priority = 1
			bar["fill"] = l
	# the tag rides on the back label, so hiding the bar hides it too
	var tag := Label3D.new()
	tag.text = "LÌ"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.pixel_size = PIXEL
	tag.font_size = 20
	tag.outline_size = 5
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tag.offset = Vector2(HALF_PX - 6.0, 0.0)
	tag.modulate = Color(1.0, 0.9, 0.6)
	tag.render_priority = 1
	(bar["back"] as Label3D).add_child(tag)
	bar["tag"] = tag
	return bar


static func update(bar: Dictionary, ratio: float, visible: bool) -> void:
	var back: Label3D = bar.get("back")
	var fill: Label3D = bar.get("fill")
	if back == null or fill == null:
		return
	back.visible = visible
	fill.visible = visible
	if visible:
		fill.text = "█".repeat(int(ceil(float(BLOCKS) * clampf(ratio, 0.0, 1.0))))

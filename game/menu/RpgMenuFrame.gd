extends PanelContainer
## Parchment, etched flowers, and a double gilt frame, drawn at any size.

func _init() -> void:
	var margin := StyleBoxEmpty.new()
	margin.content_margin_left = 24
	margin.content_margin_right = 24
	margin.content_margin_top = 18
	margin.content_margin_bottom = 18
	add_theme_stylebox_override("panel", margin)
	resized.connect(queue_redraw)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("21180f"))
	var page := Rect2(Vector2(8, 8), size - Vector2(16, 16))
	draw_rect(page, Color("b79860"))
	# A quiet floral engraving instead of a flat yellow sheet.
	for x in range(60, int(size.x), 170):
		for y in range(108, int(size.y) - 40, 170):
			var origin := Vector2(x, y)
			for petal in 8:
				var points := PackedVector2Array()
				var angle := petal * TAU / 8.0
				for step in 33:
					var t := step * TAU / 32.0
					var local := Vector2(22 + 23 * cos(t), 9 * sin(t)).rotated(angle)
					points.append(origin + local)
				draw_polyline(points, Color(0.37, 0.23, 0.11, 0.15), 1, true)
			draw_circle(origin, 5, Color(0.37, 0.23, 0.11, 0.12), false, 1, true)
	draw_rect(Rect2(8, 8, size.x - 16, 66), Color("49311a"))
	draw_rect(Rect2(8, size.y - 78, size.x - 16, 70), Color("49311a"))
	for inset in [5, 11]:
		draw_rect(Rect2(Vector2(inset, inset), size - Vector2.ONE * inset * 2), Color("caa254"), false, 1, true)
	for y in [72, size.y - 78]:
		draw_line(Vector2(12, y), Vector2(size.x - 12, y), Color("d7ae5f"), 2, true)
	for x in [16, size.x - 16]:
		for y in [16, size.y - 16]:
			var points := PackedVector2Array([Vector2(x, y - 6), Vector2(x + 6, y), Vector2(x, y + 6), Vector2(x - 6, y), Vector2(x, y - 6)])
			draw_polyline(points, Color("f0d18c"), 1.5, true)

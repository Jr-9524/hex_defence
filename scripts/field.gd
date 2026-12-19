extends Node2D
## Board visuals: grass, hex grid, bench slots.

func _draw() -> void:
	draw_rect(Balance.FIELD, Color(0.16, 0.28, 0.18))
	draw_rect(Balance.FIELD, Color(0.29, 0.43, 0.31), false, 2)
	draw_rect(Rect2(Balance.FIELD.position.x, Balance.FIELD.position.y, 14, Balance.FIELD.size.y),
		Color(0.54, 0.18, 0.18))
	for cx in Balance.COLS:
		for cy in Balance.ROWS:
			var c := Balance.hex_center(cx, cy)
			var pts := PackedVector2Array()
			for i in 6:
				var a := TAU * i / 6.0
				pts.append(c + Vector2(cos(a), sin(a)) * Balance.HEX_R)
			var front := cx == Balance.COLS - 1
			draw_colored_polygon(pts,
				Color(0.35, 0.30, 0.16, 0.85) if front else Color(0.21, 0.32, 0.22, 0.85))
			pts.append(pts[0])
			draw_polyline(pts, Color(0.94, 0.76, 0.29) if front else Color(0.29, 0.43, 0.31), 2.0)
	draw_string(ThemeDB.fallback_font,
		Balance.hex_center(Balance.COLS - 1, 0) + Vector2(-34, -Balance.HEX_R - 8),
		"FRONT LINE", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 0.89, 0.48))
	for i in Balance.BENCH_SIZE:
		var c := Balance.bench_center(i)
		draw_rect(Rect2(c - Vector2(30, 30), Vector2(60, 60)), Color(0.13, 0.18, 0.24, 0.9))
		draw_rect(Rect2(c - Vector2(30, 30), Vector2(60, 60)), Color(0.35, 0.45, 0.55), false, 2)
	draw_string(ThemeDB.fallback_font, Balance.bench_center(0) + Vector2(-30, -38),
		"BENCH", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.75, 0.85, 1))

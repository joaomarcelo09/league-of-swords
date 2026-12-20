extends Node2D


func _draw() -> void:
	draw_rect(Rect2(-12, 8, 24, 3), Color(0.08, 0.07, 0.05, 0.45))
	draw_rect(Rect2(-10, -4, 20, 12), Color(0.25, 0.24, 0.2))
	draw_rect(Rect2(-8, -7, 16, 14), Color(0.43, 0.43, 0.34))
	draw_rect(Rect2(-9, -4, 18, 8), Color(0.56, 0.55, 0.43))
	draw_rect(Rect2(-7, -6, 14, 3), Color(0.7, 0.68, 0.52))
	draw_rect(Rect2(-7, 4, 14, 2), Color(0.35, 0.35, 0.28))
	draw_rect(Rect2(-8, -3, 3, 2), Color(0.37, 0.42, 0.29))
	draw_rect(Rect2(5, 1, 3, 2), Color(0.37, 0.42, 0.29))
	draw_rect(Rect2(-4, -2, 8, 5), Color(0.31, 0.3, 0.24))
	draw_rect(Rect2(-3, -1, 6, 3), Color(0.7, 0.57, 0.3))
	draw_rect(Rect2(-1, -3, 2, 7), Color(0.87, 0.74, 0.41))
	draw_rect(Rect2(1, -1, 1, 1), Color(1.0, 0.87, 0.56))
	draw_string_outline(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: open ruin cache", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, 3, Color.BLACK)
	draw_string(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: open ruin cache", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, Color.WHITE)

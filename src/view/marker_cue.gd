extends Node2D


func _draw() -> void:
	draw_rect(Rect2(-8, 7, 17, 3), Color(0.08, 0.07, 0.05, 0.45))
	draw_rect(Rect2(-4, 5, 9, 3), Color(0.4, 0.36, 0.25))
	draw_rect(Rect2(-3, 4, 7, 2), Color(0.66, 0.61, 0.43))
	draw_rect(Rect2(-2, -10, 4, 16), Color(0.26, 0.17, 0.1))
	draw_rect(Rect2(-1, -10, 2, 15), Color(0.61, 0.42, 0.23))
	draw_rect(Rect2(1, -9, 9, 6), Color(0.46, 0.27, 0.1))
	draw_rect(Rect2(1, -10, 8, 5), Color(0.87, 0.62, 0.16))
	draw_rect(Rect2(2, -9, 5, 1), Color(1.0, 0.83, 0.38))
	draw_rect(Rect2(7, -7, 2, 2), Color(0.7, 0.43, 0.12))
	draw_rect(Rect2(-2, -11, 4, 2), Color(0.86, 0.75, 0.47))
	draw_string_outline(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: inspect marker", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, 3, Color.BLACK)
	draw_string(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: inspect marker", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, Color.WHITE)

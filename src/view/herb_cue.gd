extends Node2D


func _draw() -> void:
	draw_rect(Rect2(-9, 6, 18, 3), Color(0.08, 0.07, 0.05, 0.4))
	draw_rect(Rect2(-1, -6, 2, 13), Color(0.19, 0.34, 0.12))
	draw_rect(Rect2(-7, 0, 6, 4), Color(0.17, 0.4, 0.17))
	draw_rect(Rect2(-8, -2, 5, 4), Color(0.29, 0.58, 0.22))
	draw_rect(Rect2(-6, -3, 3, 2), Color(0.46, 0.72, 0.29))
	draw_rect(Rect2(1, -3, 6, 5), Color(0.17, 0.4, 0.17))
	draw_rect(Rect2(3, -5, 5, 4), Color(0.34, 0.64, 0.24))
	draw_rect(Rect2(4, -5, 3, 1), Color(0.57, 0.77, 0.33))
	draw_rect(Rect2(-3, -8, 6, 4), Color(0.72, 0.51, 0.18))
	draw_rect(Rect2(-2, -10, 4, 3), Color(0.95, 0.79, 0.38))
	draw_rect(Rect2(-1, -7, 2, 2), Color(1.0, 0.9, 0.57))
	draw_string_outline(ThemeDB.fallback_font, Vector2(-65, -14), "F: inspect herb", HORIZONTAL_ALIGNMENT_CENTER, 130, 12, 3, Color.BLACK)
	draw_string(ThemeDB.fallback_font, Vector2(-65, -14), "F: inspect herb", HORIZONTAL_ALIGNMENT_CENTER, 130, 12, Color.WHITE)

extends Node2D


func _draw() -> void:
	draw_rect(Rect2(-9, 6, 18, 3), Color(0.08, 0.07, 0.05, 0.45))
	draw_rect(Rect2(-7, 3, 4, 4), Color(0.25, 0.14, 0.08))
	draw_rect(Rect2(-5, 1, 4, 4), Color(0.43, 0.25, 0.12))
	draw_rect(Rect2(-3, -1, 4, 4), Color(0.57, 0.36, 0.17))
	draw_rect(Rect2(-1, -3, 4, 4), Color(0.43, 0.25, 0.12))
	draw_rect(Rect2(1, -5, 4, 4), Color(0.57, 0.36, 0.17))
	draw_rect(Rect2(-1, -7, 9, 3), Color(0.24, 0.28, 0.3))
	draw_rect(Rect2(-3, -6, 12, 3), Color(0.55, 0.63, 0.63))
	draw_rect(Rect2(-4, -5, 3, 3), Color(0.74, 0.79, 0.75))
	draw_rect(Rect2(5, -5, 4, 3), Color(0.74, 0.79, 0.75))
	draw_rect(Rect2(0, -6, 5, 1), Color(0.88, 0.89, 0.77))
	draw_string_outline(ThemeDB.fallback_font, Vector2(-65, -14), "F: inspect tool", HORIZONTAL_ALIGNMENT_CENTER, 130, 12, 3, Color.BLACK)
	draw_string(ThemeDB.fallback_font, Vector2(-65, -14), "F: inspect tool", HORIZONTAL_ALIGNMENT_CENTER, 130, 12, Color.WHITE)

extends Node2D


func _draw() -> void:
	draw_rect(Rect2(-12, 7, 24, 3), Color(0.08, 0.07, 0.05, 0.45))
	draw_rect(Rect2(-10, -6, 20, 14), Color(0.23, 0.12, 0.07))
	draw_rect(Rect2(-9, -8, 18, 13), Color(0.49, 0.27, 0.13))
	draw_rect(Rect2(-8, -7, 16, 4), Color(0.69, 0.43, 0.22))
	draw_rect(Rect2(-8, -2, 16, 6), Color(0.6, 0.35, 0.17))
	draw_rect(Rect2(-8, 0, 16, 1), Color(0.42, 0.23, 0.11))
	draw_rect(Rect2(-6, -8, 2, 13), Color(0.31, 0.27, 0.21))
	draw_rect(Rect2(4, -8, 2, 13), Color(0.31, 0.27, 0.21))
	draw_rect(Rect2(-6, -7, 1, 10), Color(0.64, 0.61, 0.47))
	draw_rect(Rect2(4, -7, 1, 10), Color(0.64, 0.61, 0.47))
	draw_rect(Rect2(-2, -4, 4, 4), Color(0.32, 0.2, 0.09))
	draw_rect(Rect2(-1, -4, 2, 3), Color(0.95, 0.76, 0.35))
	draw_string_outline(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: open supply cache", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, 3, Color.BLACK)
	draw_string(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: open supply cache", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, Color.WHITE)

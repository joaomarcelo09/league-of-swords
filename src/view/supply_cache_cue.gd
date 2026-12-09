extends Node2D


func _draw() -> void:
	draw_rect(Rect2(-10, -5, 20, 13), Color(0.25, 0.13, 0.07))
	draw_rect(Rect2(-8, -8, 16, 13), Color(0.55, 0.32, 0.14))
	draw_rect(Rect2(-8, -4, 16, 2), Color(0.8, 0.62, 0.3))
	draw_rect(Rect2(-2, -5, 4, 4), Color(0.95, 0.79, 0.38))
	draw_string_outline(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: open supply cache", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, 3, Color.BLACK)
	draw_string(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: open supply cache", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, Color.WHITE)

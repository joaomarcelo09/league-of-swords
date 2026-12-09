extends Node2D

func _draw() -> void:
	draw_line(Vector2(-6, 6), Vector2(4, -4), Color(0.45, 0.29, 0.14), 4.0)
	draw_line(Vector2(1, -6), Vector2(6, -1), Color(0.85, 0.88, 0.9), 3.0)
	draw_string_outline(ThemeDB.fallback_font, Vector2(-65, -14), "F: inspect tool", HORIZONTAL_ALIGNMENT_CENTER, 130, 12, 3, Color.BLACK)
	draw_string(ThemeDB.fallback_font, Vector2(-65, -14), "F: inspect tool", HORIZONTAL_ALIGNMENT_CENTER, 130, 12, Color.WHITE)

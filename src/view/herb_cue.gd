extends Node2D

func _draw() -> void:
	draw_line(Vector2(0, 7), Vector2(0, -5), Color(0.2, 0.45, 0.14), 2.0)
	draw_circle(Vector2(-4, 0), 4.0, Color(0.32, 0.72, 0.2))
	draw_circle(Vector2(4, -3), 4.0, Color(0.43, 0.82, 0.26))
	draw_circle(Vector2(0, -6), 3.0, Color(0.9, 0.75, 0.3))
	draw_string_outline(ThemeDB.fallback_font, Vector2(-65, -14), "F: inspect herb", HORIZONTAL_ALIGNMENT_CENTER, 130, 12, 3, Color.BLACK)
	draw_string(ThemeDB.fallback_font, Vector2(-65, -14), "F: inspect herb", HORIZONTAL_ALIGNMENT_CENTER, 130, 12, Color.WHITE)

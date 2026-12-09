extends Node2D

func _draw() -> void:
	draw_line(Vector2(0, 8), Vector2(0, -8), Color(0.68, 0.49, 0.27), 3.0)
	draw_colored_polygon(PackedVector2Array([Vector2(1, -8), Vector2(9, -5), Vector2(1, -2)]), Color(0.95, 0.72, 0.21))
	draw_circle(Vector2(0, 8), 3.0, Color(0.85, 0.76, 0.52))
	draw_string_outline(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: inspect marker", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, 3, Color.BLACK)
	draw_string(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: inspect marker", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, Color.WHITE)

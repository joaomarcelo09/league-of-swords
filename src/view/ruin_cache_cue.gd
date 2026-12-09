extends Node2D


func _draw() -> void:
	draw_colored_polygon(PackedVector2Array([Vector2(-10, 5), Vector2(-7, -5), Vector2(7, -5), Vector2(10, 5), Vector2(7, 9), Vector2(-7, 9)]), Color(0.34, 0.25, 0.16))
	draw_rect(Rect2(-7, -4, 14, 11), Color(0.64, 0.52, 0.33))
	draw_line(Vector2(-6, -2), Vector2(6, 5), Color(0.32, 0.22, 0.13), 2.0)
	draw_line(Vector2(6, -2), Vector2(-6, 5), Color(0.32, 0.22, 0.13), 2.0)
	draw_circle(Vector2(0, 1), 2.0, Color(0.88, 0.72, 0.35))
	draw_string_outline(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: open ruin cache", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, 3, Color.BLACK)
	draw_string(ThemeDB.fallback_font, Vector2(-80, -16), "Right-click: open ruin cache", HORIZONTAL_ALIGNMENT_CENTER, 160, 12, Color.WHITE)

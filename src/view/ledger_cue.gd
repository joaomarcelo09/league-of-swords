extends Node2D


func _draw() -> void:
	draw_rect(Rect2(-8, -6, 16, 12), Color(0.3, 0.16, 0.08))
	draw_rect(Rect2(-6, -5, 12, 10), Color(0.87, 0.75, 0.5))
	draw_line(Vector2(-4, -2), Vector2(4, -2), Color(0.35, 0.22, 0.12), 1.0)
	draw_line(Vector2(-4, 1), Vector2(4, 1), Color(0.35, 0.22, 0.12), 1.0)

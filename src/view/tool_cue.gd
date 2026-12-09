extends Node2D

var main_view = null


func _process(_delta: float) -> void:
	visible = main_view != null and main_view.player_input != null and main_view.player_input.tool_available()


func _draw() -> void:
	draw_line(Vector2(-6, 6), Vector2(4, -4), Color(0.45, 0.29, 0.14), 4.0)
	draw_line(Vector2(1, -6), Vector2(6, -1), Color(0.85, 0.88, 0.9), 3.0)

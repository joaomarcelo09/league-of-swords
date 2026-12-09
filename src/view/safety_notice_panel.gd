class_name SafetyNoticePanel
extends PanelContainer

const NOTICE: String = "The town streets and houses are safe areas.\n\nBeyond town, slimes and bats can appear in the outer fields, including the ruin field. Their appearances vary, so you may need to search. Stay alert."


func _init() -> void:
	name = "SafetyNoticePanel"
	add_to_group("world_input_blocker")
	custom_minimum_size = Vector2(400, 260)
	size = custom_minimum_size
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.1, 0.14, 0.95)
	style.border_color = Color(0.75, 0.62, 0.3, 0.95)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12.0)
	add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var title := Label.new()
	title.text = "Watchkeeper's safety notice"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.55))
	box.add_child(title)
	var text := Label.new()
	text.text = NOTICE
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(text)
	var button := Button.new()
	button.text = "Close"
	button.pressed.connect(close)
	box.add_child(button)
	visible = false


func open() -> void:
	visible = true


func close() -> void:
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()

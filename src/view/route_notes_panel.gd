class_name RouteNotesPanel
extends PanelContainer

const INTERFACE_THEME: Theme = preload("res://assets/ui/interface_theme.tres")

const ROUTES: String = "From town, travel east through the city to the plains.\n\nRuin entrance: Continue east across the fields, then turn south. Look for the opening among the stones.\n\nBoss gate: From the eastern edge of the city, head south across the fields. The gate stands at the southern boundary."


func _init() -> void:
	name = "RouteNotesPanel"
	add_to_group("world_input_blocker")
	custom_minimum_size = Vector2(400, 260)
	size = custom_minimum_size
	theme = INTERFACE_THEME
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var box := VBoxContainer.new()
	box.name = "Content"
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	var title := Label.new()
	title.text = "Cartographer's route notes"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.theme_type_variation = &"ReadingTitle"
	box.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	var text := Label.new()
	text.name = "Text"
	text.theme_type_variation = &"ReadingBody"
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.text = ROUTES
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(text)
	var button := Button.new()
	button.name = "CloseButton"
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

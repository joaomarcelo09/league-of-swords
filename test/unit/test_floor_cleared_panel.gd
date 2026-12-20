extends GutTest
## JGT-82: floor-cleared panel, shown by HUD on floor_cleared, dismissed by Continue.

const EVENT := {"type": "floor_cleared", "tick": 0, "to_zone": "floor2", "label": "Stairs to Floor 2", "tile": Vector2i(3, 3)}


func test_hidden_by_default() -> void:
	var panel := FloorClearedPanel.new()
	add_child_autofree(panel)
	assert_false(panel.visible)
	assert_false(panel.is_shown())


func test_show_and_dismiss() -> void:
	var panel := FloorClearedPanel.new()
	add_child_autofree(panel)
	panel.show_for_event(EVENT, "floor1")
	assert_true(panel.visible)
	assert_eq(panel.get_message(), "Floor 1 cleared, more floors coming")
	panel.continue_button.pressed.emit()
	assert_false(panel.visible, "Continue hides the panel")


func test_presentation_has_centered_hierarchy_and_preserves_content() -> void:
	var panel := FloorClearedPanel.new()
	add_child_autofree(panel)
	panel.place_center(Vector2(1280, 720))
	panel.show_for_event(EVENT, "floor1")
	assert_eq(panel.size, Vector2(FloorClearedPanel.PANEL_WIDTH, FloorClearedPanel.PANEL_HEIGHT))
	assert_eq(panel.position, (Vector2(1280, 720) - panel.size) / 2.0)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_eq(panel.size, Vector2(FloorClearedPanel.PANEL_WIDTH, FloorClearedPanel.PANEL_HEIGHT))
	assert_eq(panel.position, (Vector2(1280, 720) - panel.size) / 2.0)
	assert_eq(panel.message_label.text, "Floor 1 cleared")
	assert_eq(panel.body_label.text, "more floors coming")
	assert_gt(panel.message_label.get_theme_font_size("font_size"), panel.body_label.get_theme_font_size("font_size"))
	assert_eq(panel.message_label.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER)
	assert_eq(panel.body_label.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER)
	assert_eq(panel.continue_button.text, "Continue")
	panel.show_for_event({"to_zone": "town"}, "")
	assert_eq(panel.get_message(), "Floor cleared, more floors coming")


func test_floor_number_resolution() -> void:
	assert_eq(FloorClearedPanel.floor_number_for(EVENT, "floor3"), 3, "zone id wins")
	assert_eq(FloorClearedPanel.floor_number_for(EVENT, ""), 1, "to_zone floor2 -> cleared floor 1")
	assert_eq(FloorClearedPanel.floor_number_for({"to_zone": "town"}, "test"), 0)
	assert_eq(FloorClearedPanel.message_for(0), "Floor cleared, more floors coming")
	assert_eq(FloorClearedPanel.trailing_number("floor12"), 12)
	assert_eq(FloorClearedPanel.trailing_number(""), 0)


func test_hud_shows_panel_on_floor_cleared_event_only() -> void:
	var hud := HUD.new()
	add_child_autofree(hud)
	var panel := hud.get_floor_cleared_panel()
	assert_not_null(panel)
	assert_false(panel.visible, "hidden by default")
	hud.handle_event({"type": "exit_locked", "boss": "floor1_warden", "label": "x", "tile": Vector2i.ZERO})
	assert_false(panel.visible, "exit_locked does not show it")
	hud.handle_event(EVENT)
	assert_true(panel.visible, "floor_cleared shows it")
	assert_eq(panel.get_message(), "Floor 1 cleared, more floors coming")
	panel.dismiss()
	hud.update_view()
	assert_false(panel.visible, "dismissed stays dismissed")
	hud.handle_event(EVENT)
	assert_true(panel.visible, "next floor_cleared shows it again")


func test_repeated_presentation_updates_completion_text() -> void:
	var panel := FloorClearedPanel.new()
	add_child_autofree(panel)
	panel.place_center(Vector2(1280, 720))
	panel.show_for_event(EVENT, "floor1")
	panel.dismiss()
	panel.show_for_event(EVENT, "floor12")
	await get_tree().process_frame
	assert_true(panel.is_shown())
	assert_eq(panel.get_message(), "Floor 12 cleared, more floors coming")
	assert_lte(panel.position.x + panel.size.x, 1280.0)
	assert_lte(panel.position.y + panel.size.y, 720.0)
	panel.continue_button.pressed.emit()
	assert_false(panel.is_shown())

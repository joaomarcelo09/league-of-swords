extends GutTest

const DIR := "res://data/zones/floor1"
const CHUNK := "floor1_x1_y1"
const WATCHKEEPER := "floor1_watchkeeper"


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR + "/" + stem + ".map", DIR + "/" + stem + ".json")


func test_watchkeeper_layout_and_cues() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var outside := chunked.map.chunk_to_world(CHUNK, Vector2i(19, 18))
	var entrance := chunked.map.chunk_to_world(CHUNK, Vector2i(19, 17))
	chunked.update(outside)
	var field := ChunkedZone.new(chunked)
	assert_false(field.find_path(chunked.start_entry(), entrance).is_empty())
	assert_false(field.find_path(outside, entrance).is_empty())
	assert_true(field.is_safe(entrance))
	var door := chunked.map.transition_at(CHUNK, Vector2i(19, 17))
	assert_eq(door.get("id"), "watchkeeper_house_door")
	assert_eq(door.get("return_to_tile"), Vector2i(19, 18))
	var zone := _load_room("watchkeeper_house")
	assert_true(zone.is_valid(), str(zone.errors))
	assert_eq(zone.npcs.size(), 1)
	assert_eq(zone.npcs[0].get("id"), WATCHKEEPER)
	assert_true(zone.spawns.is_empty())
	for y in range(zone.height):
		for x in range(zone.width):
			assert_true(zone.is_safe(Vector2i(x, y)))
	assert_eq(zone.decor_at(Vector2i(7, 0)), "watchkeeper_notice")
	assert_false(zone.is_walkable(Vector2i(7, 0)))
	assert_false(zone.find_path(zone.entry, Vector2i(7, 1)).is_empty())
	assert_false(zone.find_path(zone.entry, Vector2i(5, 3)).is_empty())
	assert_false(zone.find_path(zone.entry, Vector2i(5, 6)).is_empty())
	var view: ZoneView = autofree(ZoneView.new())
	var shop := _load_room("chunk_x1_y1")
	assert_eq(shop.decor_at(Vector2i(18, 17)), "house_b_wall_watchkeeper")
	assert_false(shop.is_walkable(Vector2i(18, 17)))
	assert_true(shop.is_walkable(Vector2i(19, 17)))
	view.build(shop)
	var architecture := view.decor_layer.get_node("Architecture") as TileMapLayer
	var wall_tile := Vector2i(18, 17)
	assert_eq(architecture.get_cell_atlas_coords(wall_tile), view.tileset.decor_coords("house_b_wall"))
	assert_eq(architecture.get_cell_source_id(wall_tile), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(view.decor_layer.get_cell_source_id(wall_tile), -1)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(18, 17)), ZoneView.WATCHKEEPER_CUE_SOURCE_ID)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(19, 17)), -1)
	var door_tile := Vector2i(19, 17)
	assert_eq(architecture.get_cell_atlas_coords(door_tile), view.tileset.decor_coords("house_b_door"))
	assert_eq(architecture.get_cell_source_id(door_tile), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(view.decor_layer.get_cell_source_id(door_tile), -1)
	view.build(zone)
	assert_eq(view.decor_layer.get_cell_source_id(Vector2i(7, 0)), ZoneView.SAFETY_NOTICE_SOURCE_ID)
	assert_eq(view.decor_layer.get_cell_source_id(Vector2i(5, 6)), ZoneView.WATCHKEEPER_CUE_SOURCE_ID)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(18, 17)), -1)


func test_bounded_entry_interaction_and_exit() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var inventory := Inventory.new(db)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var outside := chunked.map.chunk_to_world(CHUNK, Vector2i(19, 18))
	var entrance := chunked.map.chunk_to_world(CHUNK, Vector2i(19, 17))
	chunked.update(outside)
	var session := GameSession.new(ChunkedZone.new(chunked), registry, inventory, db)
	session.zone_loader = Callable(self, "_load_room")
	session.spawn_player(outside)
	for crossing in range(2):
		session.world.submit(Commands.move_to(session.player.id, entrance))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.zone_id == "watchkeeper_house":
				break
		assert_true(session.take_travel().get("ok", false))
		assert_eq(session.zone_id, "watchkeeper_house")
		session.world.submit(Commands.move_to(session.player.id, Vector2i(5, 3)))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.world.npc_in_range(session.player.id, WATCHKEEPER):
				break
		assert_true(session.world.npc_in_range(session.player.id, WATCHKEEPER))
		assert_eq(PlayerInput.npc_to_interact(session.world, session.player.id, WorldSim.npc_center(session.world.get_npc(WATCHKEEPER)), 1.0), WATCHKEEPER)
		session.world.submit(Commands.move_to(session.player.id, Vector2i(5, 6)))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.in_chunked_world():
				break
		assert_true(session.take_travel().get("ok", false))
		assert_eq(session.player.tile(), outside)


func test_notice_matches_safety_and_spawn_data() -> void:
	var town := _load_room("chunk_x1_y1")
	assert_true(town.is_safe(Vector2i(19, 17)))
	for room: String in ["watchkeeper_house", "cartographer_house", "tavi_house", "orrin_workshop", "apothecary_house"]:
		var zone := _load_room(room)
		assert_true(zone.is_safe(zone.entry), room)
	for field_name: String in ["chunk_x6_y1", "chunk_x7_y2"]:
		var field := _load_room(field_name)
		assert_true(field.is_valid(), str(field.errors))
		var area: Dictionary = field.spawn_areas[0]
		assert_has(area["enemies"], "bog_slime")
		assert_has(area["enemies"], "cinder_bat")
		for coordinates: Array in area["tiles"]:
			var tile := Vector2i(int(coordinates[0]), int(coordinates[1]))
			assert_true(field.is_walkable(tile), str(tile))
			assert_false(field.is_safe(tile), str(tile))
	assert_string_contains(SafetyNoticePanel.NOTICE, "safe areas")
	assert_string_contains(SafetyNoticePanel.NOTICE, "slimes and bats can appear")
	assert_string_contains(SafetyNoticePanel.NOTICE, "ruin field")
	assert_string_contains(SafetyNoticePanel.NOTICE, "appearances vary")


func test_notice_input_priority_and_range() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var sim := WorldSim.new(_load_room("watchkeeper_house"), registry)
	var player := sim.spawn("player", Vector2i(7, 1), 0.0, 100.0, Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0))
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(player.id, sim, null, registry)
	watch_signals(input)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	input.attack_target_mode = true
	input.handle_input(click, Vector2(7.5, 0.5))
	assert_signal_not_emitted(input, "safety_notice_interact")
	player.pos = WorldSim.tile_center(Vector2i(5, 3))
	input.handle_input(click, Vector2(7.5, 0.5))
	assert_signal_not_emitted(input, "safety_notice_interact")
	input.handle_input(click, WorldSim.npc_center(sim.get_npc(WATCHKEEPER)))
	assert_signal_emitted_with_parameters(input, "npc_interact", [WATCHKEEPER])
	player.pos = WorldSim.tile_center(Vector2i(7, 1))
	input.handle_input(click, Vector2(7.5, 0.5))
	assert_signal_emitted(input, "safety_notice_interact")
	assert_false(input.is_holding_right)


func test_safety_notice_reading_surface_and_close() -> void:
	var panel := SafetyNoticePanel.new()
	add_child_autofree(panel)
	panel.open()
	var scroll := panel.get_node("Content/Scroll") as ScrollContainer
	var text := scroll.get_node("Text") as Label
	var button := panel.get_node("Content/CloseButton") as Button
	assert_true(panel.is_in_group("world_input_blocker"))
	assert_eq(text.text, SafetyNoticePanel.NOTICE)
	assert_eq(text.theme_type_variation, &"ReadingBody")
	assert_true(scroll.follow_focus)
	button.pressed.emit()
	assert_false(panel.visible)
	panel.open()
	var cancel := InputEventAction.new()
	cancel.action = "ui_cancel"
	cancel.pressed = true
	panel._unhandled_input(cancel)
	assert_false(panel.visible)

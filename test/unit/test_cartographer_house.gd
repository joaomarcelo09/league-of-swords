extends GutTest

const DIR := "res://data/zones/floor1"
const CHUNK := "floor1_x1_y1"
const CARTOGRAPHER := "floor1_cartographer"
const BASELINE_MAP := "res://test/fixtures/floor1_x1_y1_baseline.map"


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR + "/" + stem + ".map", DIR + "/" + stem + ".json")


func test_northwest_court_preserves_baseline_and_connects_streets() -> void:
	var baseline := Zone.load_files(BASELINE_MAP, DIR + "/chunk_x1_y1.json")
	var zone := _load_room("chunk_x1_y1")
	assert_true(baseline.is_valid(), str(baseline.errors))
	assert_true(zone.is_valid(), str(zone.errors))
	var opened := 0
	for y in range(32):
		for x in range(32):
			var tile := Vector2i(x, y)
			if baseline.is_walkable(tile):
				assert_true(zone.is_walkable(tile), str(tile))
				assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(tile))
			elif zone.is_walkable(tile):
				opened += 1
				assert_true(zone.is_safe(tile), str(tile))
				assert_eq(zone.tile_type(tile), "court_floor", str(tile))
	assert_eq(opened, 47)
	assert_eq(zone.entry, Vector2i(16, 16))
	assert_true(zone.spawns.is_empty())
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var court_layer := view.get_node("Terrain_court_floor") as TileMapLayer
	for y in range(20, 26):
		for x in range(17, 25):
			var tile := Vector2i(x, y)
			assert_true(zone.is_walkable(tile), str(tile))
			assert_eq(zone.decor_at(tile), "", str(tile))
			assert_eq(court_layer.get_cell_atlas_coords(tile), Vector2i(5, 1), str(tile))
			assert_eq(court_layer.get_cell_source_id(tile), ZoneView.ATLAS_SOURCE_ID, str(tile))
			assert_eq(view.get_cell_source_id(tile), -1, str(tile))
	for tile: Vector2i in [Vector2i(19, 18), Vector2i(20, 18), Vector2i(21, 18), Vector2i(22, 18), Vector2i(23, 18), Vector2i(24, 18), Vector2i(25, 18), Vector2i(26, 18), Vector2i(27, 18), Vector2i(28, 18), Vector2i(20, 19), Vector2i(21, 19)]:
		assert_true(zone.is_walkable(tile), str(tile))
		assert_true(zone.is_safe(tile), str(tile))
		assert_eq(zone.tile_type(tile), "court_floor", str(tile))
		assert_eq(zone.decor_at(tile), "", str(tile))
		assert_eq(court_layer.get_cell_atlas_coords(tile), Vector2i(5, 1), str(tile))
		assert_eq(court_layer.get_cell_source_id(tile), ZoneView.ATLAS_SOURCE_ID, str(tile))
		assert_eq(view.get_cell_source_id(tile), -1, str(tile))
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(chunked.start_entry())
	var field := ChunkedZone.new(chunked)
	var court := chunked.map.chunk_to_world(CHUNK, Vector2i(20, 22))
	var points: Array[Vector2i] = [chunked.start_entry()]
	for tile: Vector2i in [Vector2i(16, 16), Vector2i(16, 22), Vector2i(25, 22), Vector2i(19, 18), Vector2i(28, 18), Vector2i(19, 17), Vector2i(28, 17), Vector2i(31, 18)]:
		points.append(chunked.map.chunk_to_world(CHUNK, tile))
	for point: Vector2i in points:
		assert_false(field.find_path(point, court).is_empty(), str(point))
		assert_false(field.find_path(court, point).is_empty(), str(point))
	for point: Vector2i in [Vector2i(64, 50), Vector2i(63, 50)]:
		assert_false(field.find_path(point, court).is_empty(), str(point))
		assert_false(field.find_path(court, point).is_empty(), str(point))


func test_northwest_lane_old_positions_keep_precision() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for tile: Vector2i in [Vector2i(16, 16), Vector2i(19, 18), Vector2i(28, 18), Vector2i(20, 22)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = CHUNK
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		assert_eq(character.version, 1)
		var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(chunked.map.chunk_to_world(CHUNK, tile)) + Vector2(0.25, 0.75))


func test_northwest_court_visits_both_houses_and_returns() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var inventory := Inventory.new(db)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(chunked.start_entry())
	var session := GameSession.new(ChunkedZone.new(chunked), registry, inventory, db)
	session.zone_loader = Callable(self, "_load_room")
	session.spawn_player(chunked.start_entry())
	var court := chunked.map.chunk_to_world(CHUNK, Vector2i(20, 22))
	for house: Dictionary in [
		{"door": Vector2i(19, 17), "outside": Vector2i(19, 18), "zone": "watchkeeper_house"},
		{"door": Vector2i(28, 17), "outside": Vector2i(28, 18), "zone": "cartographer_house"},
	]:
		session.world.submit(Commands.move_to(session.player.id, court))
		for tick in range(600):
			session.step(session.world.tick_length)
			if session.player.tile() == court:
				break
		assert_eq(session.player.tile(), court)
		var outside := chunked.map.chunk_to_world(CHUNK, house["outside"])
		session.world.submit(Commands.move_to(session.player.id, outside))
		for tick in range(600):
			session.step(session.world.tick_length)
			if session.player.tile() == outside:
				break
		assert_eq(session.player.tile(), outside)
		var door := chunked.map.chunk_to_world(CHUNK, house["door"])
		session.world.submit(Commands.move_to(session.player.id, door))
		for tick in range(600):
			session.step(session.world.tick_length)
			if session.zone_id == house["zone"]:
				break
		assert_true(session.take_travel().get("ok", false))
		assert_eq(session.zone_id, house["zone"])
		session.world.submit(Commands.move_to(session.player.id, Vector2i(5, 6)))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.in_chunked_world():
				break
		assert_true(session.take_travel().get("ok", false))
		assert_eq(session.player.tile(), chunked.map.chunk_to_world(CHUNK, house["outside"]))
	session.world.submit(Commands.move_to(session.player.id, court))
	for tick in range(600):
		session.step(session.world.tick_length)
		if session.player.tile() == court:
			break
	assert_eq(session.player.tile(), court)


func test_cartographer_layout_and_cues() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var outside := chunked.map.chunk_to_world(CHUNK, Vector2i(28, 18))
	var entrance := chunked.map.chunk_to_world(CHUNK, Vector2i(28, 17))
	chunked.update(outside)
	var field := ChunkedZone.new(chunked)
	assert_false(field.find_path(chunked.start_entry(), entrance).is_empty())
	assert_false(field.find_path(outside, entrance).is_empty())
	assert_true(field.is_safe(entrance))
	var door := chunked.map.transition_at(CHUNK, Vector2i(28, 17))
	assert_eq(door.get("id"), "cartographer_house_door")
	assert_eq(door.get("return_to_tile"), Vector2i(28, 18))
	for other: Dictionary in [
		{"tile": Vector2i(19, 17), "id": "watchkeeper_house_door"},
		{"tile": Vector2i(30, 25), "id": "tavi_house_door"},
	]:
		var tile: Vector2i = other["tile"]
		assert_eq(chunked.map.transition_at(CHUNK, tile).get("id"), other["id"])
		assert_false(field.find_path(entrance, chunked.map.chunk_to_world(CHUNK, tile)).is_empty())
	var zone := _load_room("cartographer_house")
	assert_true(zone.is_valid(), str(zone.errors))
	assert_eq(zone.npcs.size(), 1)
	assert_eq(zone.npcs[0].get("id"), CARTOGRAPHER)
	assert_true(zone.spawns.is_empty())
	for y in range(zone.height):
		for x in range(zone.width):
			assert_true(zone.is_safe(Vector2i(x, y)))
	assert_eq(zone.decor_at(Vector2i(3, 1)), "cartographer_route_notes")
	assert_false(zone.is_walkable(Vector2i(3, 1)))
	assert_false(zone.find_path(zone.entry, Vector2i(3, 2)).is_empty())
	assert_false(zone.find_path(zone.entry, Vector2i(5, 3)).is_empty())
	assert_false(zone.find_path(zone.entry, Vector2i(5, 6)).is_empty())
	var view: ZoneView = autofree(ZoneView.new())
	var shop := _load_room("chunk_x1_y1")
	assert_eq(shop.decor_at(Vector2i(27, 17)), "house_a_wall_cartographer")
	assert_false(shop.is_walkable(Vector2i(27, 17)))
	assert_true(shop.is_walkable(Vector2i(28, 17)))
	view.build(shop)
	var architecture := view.decor_layer.get_node("Architecture") as TileMapLayer
	var wall_tile := Vector2i(27, 17)
	assert_eq(architecture.get_cell_atlas_coords(wall_tile), view.tileset.decor_coords("house_a_wall"))
	assert_eq(architecture.get_cell_source_id(wall_tile), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(view.decor_layer.get_cell_source_id(wall_tile), -1)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(27, 17)), ZoneView.CARTOGRAPHER_CUE_SOURCE_ID)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(28, 17)), -1)
	var door_tile := Vector2i(28, 17)
	assert_eq(architecture.get_cell_atlas_coords(door_tile), view.tileset.decor_coords("house_a_door"))
	assert_eq(architecture.get_cell_source_id(door_tile), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(view.decor_layer.get_cell_source_id(door_tile), -1)
	view.build(zone)
	assert_eq(view.decor_layer.get_cell_source_id(Vector2i(3, 1)), ZoneView.ROUTE_NOTES_SOURCE_ID)
	assert_eq(view.decor_layer.get_cell_source_id(Vector2i(5, 6)), ZoneView.CARTOGRAPHER_CUE_SOURCE_ID)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(27, 17)), -1)


func test_bounded_entry_interaction_and_exit() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var inventory := Inventory.new(db)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var outside := chunked.map.chunk_to_world(CHUNK, Vector2i(28, 18))
	var entrance := chunked.map.chunk_to_world(CHUNK, Vector2i(28, 17))
	chunked.update(outside)
	var session := GameSession.new(ChunkedZone.new(chunked), registry, inventory, db)
	session.zone_loader = Callable(self, "_load_room")
	session.spawn_player(outside)
	for crossing in range(2):
		session.world.submit(Commands.move_to(session.player.id, entrance))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.zone_id == "cartographer_house":
				break
		assert_true(session.take_travel().get("ok", false))
		assert_eq(session.zone_id, "cartographer_house")
		session.world.submit(Commands.move_to(session.player.id, Vector2i(5, 3)))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.world.npc_in_range(session.player.id, CARTOGRAPHER):
				break
		assert_true(session.world.npc_in_range(session.player.id, CARTOGRAPHER))
		assert_eq(PlayerInput.npc_to_interact(session.world, session.player.id, WorldSim.npc_center(session.world.get_npc(CARTOGRAPHER)), 1.0), CARTOGRAPHER)
		session.world.submit(Commands.move_to(session.player.id, Vector2i(5, 6)))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.in_chunked_world():
				break
		assert_true(session.take_travel().get("ok", false))
		assert_eq(session.player.tile(), outside)


func test_route_notes_match_reachable_world_destinations() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var start := chunked.map.chunk_to_world(CHUNK, Vector2i(28, 18))
	chunked.update(start)
	var field := ChunkedZone.new(chunked)
	var plains := chunked.map.chunk_to_world("floor1_x5_y1", Vector2i(0, 28))
	var eastern_fields := chunked.map.chunk_to_world("floor1_x7_y1", Vector2i(13, 28))
	var ruin := chunked.map.chunk_to_world("floor1_x7_y2", Vector2i(15, 14))
	var gate := chunked.map.chunk_to_world("floor1_x5_y3", Vector2i(2, 31))
	assert_eq(chunked.map.transition_at("floor1_x7_y2", Vector2i(15, 14)).get("id"), "guardian_hole")
	assert_eq(chunked.map.transition_at("floor1_x5_y3", Vector2i(2, 31)).get("id"), "boss_gate_0")
	for segment: Array in [[start, plains], [plains, eastern_fields], [eastern_fields, ruin], [plains, gate]]:
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
	assert_string_contains(RouteNotesPanel.ROUTES, "east through the city")
	assert_string_contains(RouteNotesPanel.ROUTES, "turn south")
	assert_string_contains(RouteNotesPanel.ROUTES, "southern boundary")


func test_route_notes_input_priority_and_range() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var zone := _load_room("cartographer_house")
	var sim := WorldSim.new(zone, registry)
	var player := sim.spawn("player", Vector2i(3, 2), 0.0, 100.0, Stats.new(100.0, 10.0, 2.0, 1.5, 1.0, 5.0))
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(player.id, sim, null, registry)
	watch_signals(input)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	input.attack_target_mode = true
	input.handle_input(click, Vector2(3.5, 1.5))
	assert_signal_not_emitted(input, "route_notes_interact")
	input.handle_input(click, WorldSim.npc_center(sim.get_npc(CARTOGRAPHER)))
	assert_signal_emitted_with_parameters(input, "npc_interact", [CARTOGRAPHER])
	input.handle_input(click, Vector2(3.5, 1.5))
	assert_signal_emitted(input, "route_notes_interact")
	assert_false(input.is_holding_right)


func test_route_notes_reading_surface_and_close() -> void:
	var panel := RouteNotesPanel.new()
	add_child_autofree(panel)
	panel.open()
	var scroll := panel.get_node("Content/Scroll") as ScrollContainer
	var text := scroll.get_node("Text") as Label
	var button := panel.get_node("Content/CloseButton") as Button
	assert_true(panel.is_in_group("world_input_blocker"))
	assert_eq(text.text, RouteNotesPanel.ROUTES)
	assert_eq(text.theme_type_variation, &"ReadingBody")
	assert_true(scroll.follow_focus)
	button.pressed.emit()
	assert_false(panel.visible)

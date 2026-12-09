extends GutTest

const DIR := "res://data/zones/floor1"
const CHUNK := "floor1_x1_y1"
const CARTOGRAPHER := "floor1_cartographer"


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR + "/" + stem + ".map", DIR + "/" + stem + ".json")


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
	assert_false(zone.find_path(zone.entry, Vector2i(5, 3)).is_empty())
	assert_false(zone.find_path(zone.entry, Vector2i(5, 6)).is_empty())
	var view: ZoneView = autofree(ZoneView.new())
	var shop := _load_room("chunk_x1_y1")
	assert_eq(shop.decor_at(Vector2i(27, 17)), "house_a_wall_cartographer")
	assert_false(shop.is_walkable(Vector2i(27, 17)))
	assert_true(shop.is_walkable(Vector2i(28, 17)))
	view.build(shop)
	assert_eq(view.decor_layer.get_cell_atlas_coords(Vector2i(27, 17)), view.tileset.decor_coords("house_a_wall"))
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(27, 17)), ZoneView.CARTOGRAPHER_CUE_SOURCE_ID)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(28, 17)), -1)
	assert_eq(view.decor_layer.get_cell_atlas_coords(Vector2i(28, 17)), view.tileset.decor_coords("house_a_door"))
	view.build(zone)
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

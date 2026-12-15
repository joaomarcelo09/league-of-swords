extends GutTest

const DIR := "res://data/zones/floor1"
const CHUNK := "floor1_x2_y1"
const SMITH := "floor1_smith"


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR + "/" + stem + ".map", DIR + "/" + stem + ".json")


func _character() -> CharacterState:
	var character := CharacterState.new()
	character.id = "player"
	character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
	character.zone = "floor1"
	return character


func test_workshop_layout_and_cues() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var outside := chunked.map.chunk_to_world(CHUNK, Vector2i(14, 10))
	var entrance := chunked.map.chunk_to_world(CHUNK, Vector2i(14, 9))
	chunked.update(outside)
	var field := ChunkedZone.new(chunked)
	assert_false(field.find_path(chunked.start_entry(), entrance).is_empty())
	assert_false(field.find_path(outside, entrance).is_empty())
	assert_true(field.is_safe(entrance))
	var door := chunked.map.transition_at(CHUNK, Vector2i(14, 9))
	assert_eq(door.get("id"), "orrin_workshop_door")
	assert_eq(door.get("return_to_tile"), Vector2i(14, 10))
	var zone := _load_room("orrin_workshop")
	assert_true(zone.is_valid(), str(zone.errors))
	assert_eq(zone.npcs.size(), 1)
	assert_eq(zone.npcs[0].get("id"), SMITH)
	assert_true(zone.spawns.is_empty())
	for y in range(zone.height):
		for x in range(zone.width):
			assert_true(zone.is_safe(Vector2i(x, y)))
	assert_false(zone.find_path(zone.entry, Vector2i(5, 3)).is_empty())
	assert_false(zone.find_path(zone.entry, Vector2i(5, 6)).is_empty())
	var view: ZoneView = autofree(ZoneView.new())
	var shop := _load_room("chunk_x2_y1")
	assert_eq(shop.decor_at(Vector2i(13, 8)), "shop_wall_smith")
	assert_false(shop.is_walkable(Vector2i(13, 8)))
	assert_true(shop.is_walkable(Vector2i(14, 9)))
	view.build(shop)
	var architecture := view.decor_layer.get_node("Architecture") as TileMapLayer
	var wall_tile := Vector2i(13, 8)
	assert_eq(architecture.get_cell_atlas_coords(wall_tile), view.tileset.decor_coords("shop_wall"))
	assert_eq(architecture.get_cell_source_id(wall_tile), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(view.decor_layer.get_cell_source_id(wall_tile), -1)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(13, 8)), ZoneView.SMITH_CUE_SOURCE_ID)
	view.build(zone)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(5, 6)), ZoneView.SMITH_CUE_SOURCE_ID)
	assert_eq(view.shop_cue_layer.get_cell_source_id(Vector2i(13, 8)), -1)


func test_entry_stock_save_resume_and_exit() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var inventory := Inventory.new(db)
	var uid := inventory.create("iron_sword", "merchant:floor1_smith")
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var outside := chunked.map.chunk_to_world(CHUNK, Vector2i(14, 10))
	var entrance := chunked.map.chunk_to_world(CHUNK, Vector2i(14, 9))
	chunked.update(outside)
	var session := GameSession.new(ChunkedZone.new(chunked), registry, inventory, db)
	session.zone_loader = Callable(self, "_load_room")
	session.spawn_player(outside)
	for crossing in range(2):
		session.world.submit(Commands.move_to(session.player.id, entrance))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.zone_id == "orrin_workshop":
				break
		assert_true(session.take_travel().get("ok", false))
		assert_eq(session.zone_id, "orrin_workshop")
		assert_eq(session.zone.npcs.size(), 1)
		assert_eq(session.player.tile(), Vector2i(5, 5))
		session.world.submit(Commands.move_to(session.player.id, Vector2i(5, 3)))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.world.npc_in_range(session.player.id, SMITH):
				break
		assert_true(session.world.npc_in_range(session.player.id, SMITH))
		var hud := HUD.new()
		add_child_autofree(hud)
		hud.setup(null, session.world, session.player, inventory, db, registry)
		assert_true(hud.open_merchant(SMITH))
		assert_true(hud.get_merchant_panel().is_shown())
		assert_eq(hud.get_merchant_panel().merchant_id, SMITH)
		assert_eq(inventory.items_of("merchant:floor1_smith"), [uid])
		var character := _character()
		assert_true(ChunkResume.capture_door_return(chunked.map, character, session.active_door).get("ok", false))
		character = CharacterState.from_dict(character.to_dict())
		assert_eq(character.version, 1)
		assert_eq(ChunkResume.resume(chunked.map, chunked.loader, character).get("world_tile"), outside)
		session.world.submit(Commands.move_to(session.player.id, Vector2i(5, 6)))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.in_chunked_world():
				break
		assert_true(session.take_travel().get("ok", false))
		assert_eq(session.player.tile(), outside)
		assert_true(session.world.get_npc(SMITH).is_empty())
	var legacy := _load_room("floor1")
	assert_eq(legacy.npcs.size(), 1)
	assert_eq(legacy.npcs[0].get("id"), SMITH)
	assert_eq(MerchantPanel.stock_rows(inventory, db, str(legacy.npcs[0].get("id"))).size(), 1)
	assert_true(MerchantPanel.take_item(inventory, SMITH, uid, "character:1"))
	assert_true(MerchantPanel.stock_rows(inventory, db, SMITH).is_empty())


func test_old_door_save_resumes_outside_and_other_positions_stay_put() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for tile: Vector2i in [Vector2i(14, 9), Vector2i(14, 10), Vector2i(15, 10)]:
		var character := _character()
		character.chunk = CHUNK
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		var expected := Vector2i(14, 10) if tile == Vector2i(14, 9) else tile
		assert_eq(ChunkResume.resume(chunked.map, chunked.loader, character).get("world_tile"), chunked.map.chunk_to_world(CHUNK, expected))

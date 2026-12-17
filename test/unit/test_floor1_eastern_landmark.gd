extends GutTest

const DIR := "res://data/zones/floor1"
const STEM := "chunk_x8_y2"
const BASELINE := "res://test/fixtures/eastern_landmark_baseline/chunk_x8_y2.map"


func _on_route(tile: Vector2i) -> bool:
	return (tile.x >= 264 and tile.x <= 278 and tile.y in [70, 71, 78, 79]) or (tile.x in [277, 278] and tile.y >= 70 and tile.y <= 79)


func test_landmark_preserves_tiles_and_spawns() -> void:
	var json := DIR.path_join(STEM + ".json")
	var zone := Zone.load_files(DIR.path_join(STEM + ".map"), json)
	var baseline := Zone.load_files(BASELINE, json)
	assert_true(zone.is_valid(), str(zone.errors))
	assert_true(baseline.is_valid(), str(baseline.errors))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var path_layer := view.get_node("Terrain_path") as TileMapLayer
	var beacon_source := view.tile_set.get_source(15) as TileSetAtlasSource
	assert_eq(beacon_source.texture.resource_path, ZoneView.EASTERN_BEACON_TEXTURE_PATH)
	assert_eq(beacon_source.get_tiles_count(), 1)
	assert_eq(beacon_source.get_tile_data(Vector2i.ZERO, 0).modulate.a, 1.0)
	assert_eq(beacon_source.texture.get_size(), Vector2(64, 96))
	assert_eq(beacon_source.texture_region_size, Vector2i(64, 96))
	assert_eq(beacon_source.get_tile_data(Vector2i.ZERO, 0).texture_origin, Vector2i(0, 32))
	for y: int in range(32):
		for x: int in range(32):
			var tile := Vector2i(x, y)
			var world_tile := tile + Vector2i(256, 64)
			assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str(tile))
			assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(tile))
			if _on_route(world_tile):
				assert_eq(zone.tile_type(tile), "path", str(tile))
				assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str(tile))
			elif world_tile == Vector2i(280, 75):
				assert_eq(zone.decor_at(tile), "eastern_beacon")
				assert_true(zone.is_walkable(tile))
				assert_false(zone.is_safe(tile))
				assert_eq(view.decor_layer.get_cell_source_id(tile), 15)
			else:
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
	var beacon := Vector2i(24, 11)
	var approach := Vector2i(22, 11)
	var silhouette_tiles: Array[Vector2i] = []
	for y: int in range(9, 12):
		for x: int in range(23, 26):
			silhouette_tiles.append(Vector2i(x, y))
			assert_eq(zone.tile_type(Vector2i(x, y)), baseline.tile_type(Vector2i(x, y)))
			assert_true(zone.is_walkable(Vector2i(x, y)))
	assert_false(zone.find_path(zone.entry, approach).is_empty())
	assert_false(zone.find_path(approach, beacon).is_empty())
	assert_false(zone.find_path(beacon, approach).is_empty())
	for area: Dictionary in zone.spawn_areas:
		for spawn: Array in area["tiles"]:
			var tile := Vector2i(int(spawn[0]), int(spawn[1]))
			assert_ne(tile, beacon, str(tile))
			assert_false(silhouette_tiles.has(tile), str(tile))
			assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
			assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
			assert_true(zone.is_walkable(tile), str(tile))
			assert_false(zone.is_safe(tile), str(tile))
			assert_false(zone.find_path(zone.entry, tile).is_empty(), str(tile))


func test_route_seam_and_return_both_directions() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var segments: Array[Array] = [
		[Vector2i(229, 79), Vector2i(232, 70)],
		[Vector2i(232, 70), Vector2i(255, 70)],
		[Vector2i(255, 70), Vector2i(256, 70)],
		[Vector2i(256, 70), Vector2i(278, 70)],
		[Vector2i(278, 70), Vector2i(278, 78)],
		[Vector2i(278, 78), Vector2i(264, 78)],
		[Vector2i(264, 78), Vector2i(256, 90)],
		[Vector2i(256, 90), Vector2i(255, 90)],
		[Vector2i(255, 90), Vector2i(232, 90)],
		[Vector2i(232, 90), Vector2i(237, 79)],
		[Vector2i(229, 79), Vector2i(218, 64)],
	]
	for segment: Array in segments:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))


func test_bounded_landmark_loop_and_return() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(Vector2i(229, 79))
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.spawn_player(Vector2i(229, 79))
	for target: Vector2i in [Vector2i(232, 70), Vector2i(255, 70), Vector2i(256, 70), Vector2i(278, 70), Vector2i(278, 78), Vector2i(264, 78), Vector2i(264, 90), Vector2i(256, 90), Vector2i(255, 90), Vector2i(232, 90), Vector2i(229, 79), Vector2i(237, 79)]:
		session.world.submit(Commands.move_to(session.player.id, target))
		for tick in range(600):
			session.step(session.world.tick_length)
			if session.player.tile() == target:
				break
		assert_eq(session.player.tile(), target, str(target))


func test_old_position_and_spawn_exclusion() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunk := "floor1_x8_y2"
	var tile := Vector2i(16, 16)
	var character := CharacterState.new()
	character.id = "player"
	character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
	character.chunk = chunk
	character.position = [16.25, 16.75]
	character = CharacterState.from_dict(character.to_dict())
	assert_eq(character.version, 1)
	var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
	assert_eq(resumed.get("world_pos"), Vector2(chunked.map.chunk_to_world(chunk, tile)) + Vector2(0.25, 0.75))
	chunked.update(chunked.map.chunk_to_world(chunk, tile))
	var sim := WorldSim.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db, RandomNumberGenerator.new(), "floor1")
	var player := sim.spawn("player", chunked.map.chunk_to_world(chunk, tile), 4.0)
	var zone := chunked.zone_for(chunk)
	for area: Dictionary in zone.spawn_areas:
		for spawn: Array in area["tiles"]:
			var spawn_tile := chunked.map.chunk_to_world(chunk, Vector2i(int(spawn[0]), int(spawn[1])))
			player.pos = WorldSim.tile_center(spawn_tile)
			assert_false(sim._area_tile_available(spawn_tile, float(area["player_exclusion_tiles"])))

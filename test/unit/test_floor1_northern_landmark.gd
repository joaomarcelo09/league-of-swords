extends GutTest

const DIR := "res://data/zones/floor1"
const BASELINE := "res://test/fixtures/northern_landmark_baseline"
const CHUNKS := [Vector2i(7, 0), Vector2i(7, 1)]
const MARKERS := [Vector2i(225, 17), Vector2i(233, 17), Vector2i(225, 21), Vector2i(233, 21)]


func _on_route(tile: Vector2i) -> bool:
	return (tile.x in [228, 229] and tile.y >= 21 and tile.y <= 51) or (tile.y >= 17 and tile.y <= 21 and absi(tile.x - 229) + absi(tile.y - 19) <= 3)


func test_landmark_preserves_collision_art_entries_and_spawns() -> void:
	var world := WorldMap.load_file(DIR + "/world.json")
	for cell: Vector2i in CHUNKS:
		var stem := "chunk_x%d_y%d" % [cell.x, cell.y]
		var chunk := "floor1_x%d_y%d" % [cell.x, cell.y]
		var zone := Zone.load_files(DIR.path_join(stem + ".map"), DIR.path_join(stem + ".json"))
		var baseline := Zone.load_files(BASELINE.path_join(stem + ".map"), BASELINE.path_join(stem + ".json"))
		assert_true(zone.is_valid(), str(zone.errors))
		assert_true(baseline.is_valid(), str(baseline.errors))
		assert_eq(zone.entry, baseline.entry)
		assert_eq(zone.spawn_areas, baseline.spawn_areas)
		var view: ZoneView = autofree(ZoneView.new())
		view.build(zone)
		var path_layer := view.get_node("Terrain_path") as TileMapLayer
		var props := view.get_node("DecorLayer/LandmarkProps") as TileMapLayer
		for y: int in range(32):
			for x: int in range(32):
				var tile := Vector2i(x, y)
				var world_tile := cell * 32 + tile
				assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str(world_tile))
				assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(world_tile))
				if _on_route(world_tile):
					assert_eq(zone.tile_type(tile), "path", str(world_tile))
					assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str(world_tile))
					assert_false(zone.is_safe(tile), str(world_tile))
					assert_true(world.transition_at(chunk, tile).is_empty(), str(world_tile))
				elif world_tile in MARKERS:
					assert_eq(zone.decor_at(tile), "rubble", str(world_tile))
					assert_eq(props.get_cell_source_id(tile), ZoneView.ATLAS_SOURCE_ID, str(world_tile))
					assert_eq(props.get_cell_atlas_coords(tile), Vector2i(7, 2), str(world_tile))
					assert_eq(view.decor_layer.get_cell_source_id(tile), -1, str(world_tile))
					assert_true(zone.is_walkable(tile), str(world_tile))
					assert_false(zone.is_safe(tile), str(world_tile))
					assert_false(zone.find_path(tile, Vector2i(5, 19)).is_empty(), str(world_tile))
					assert_false(zone.find_path(Vector2i(5, 19), tile).is_empty(), str(world_tile))
					assert_true(world.transition_at(chunk, tile).is_empty(), str(world_tile))
				else:
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(world_tile))
					assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(world_tile))
		var anchor := Vector2i(5, 24)
		assert_false(zone.find_path(zone.entry, anchor).is_empty(), stem)
		for area: Dictionary in zone.spawn_areas:
			for spawn: Array in area.get("tiles", []):
				var tile := Vector2i(int(spawn[0]), int(spawn[1]))
				var world_tile := cell * 32 + tile
				assert_false(_on_route(world_tile), str(world_tile))
				assert_false(world_tile in MARKERS, str(world_tile))
				assert_true(zone.is_walkable(tile), str(world_tile))
				assert_false(zone.is_safe(tile), str(world_tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(world_tile))
				assert_false(zone.find_path(anchor, tile).is_empty(), str(world_tile))


func test_route_seams_and_road_in_both_directions() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var segments: Array[Array] = [[Vector2i(229, 19), Vector2i(229, 31)], [Vector2i(229, 31), Vector2i(229, 32)], [Vector2i(229, 32), Vector2i(229, 52)], [Vector2i(229, 52), Vector2i(229, 63)], [Vector2i(229, 63), Vector2i(229, 64)], [Vector2i(229, 64), Vector2i(218, 64)]]
	for segment: Array in segments:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))
	for x: int in [228, 229]:
		chunked.update(Vector2i(x, 31))
		var field := ChunkedZone.new(chunked)
		assert_eq(field.tile_type(Vector2i(x, 31)), "path")
		assert_eq(field.tile_type(Vector2i(x, 32)), "path")


func test_old_positions_and_spawn_exclusion() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	for cell: Vector2i in CHUNKS:
		var chunk := "floor1_x%d_y%d" % [cell.x, cell.y]
		var tile := Vector2i(16, 16)
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = chunk
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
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


func test_bounded_movement_from_road_to_landmark_and_back() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(Vector2i(218, 64))
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.spawn_player(Vector2i(218, 64))
	var targets: Array[Vector2i] = [Vector2i(229, 64), Vector2i(229, 52), Vector2i(229, 32), Vector2i(229, 19), Vector2i(229, 32), Vector2i(229, 52), Vector2i(229, 64), Vector2i(218, 64)]
	for target: Vector2i in targets:
		session.world.submit(Commands.move_to(session.player.id, target))
		for tick in range(600):
			session.step(session.world.tick_length)
			if session.player.tile() == target:
				break
		assert_eq(session.player.tile(), target, str(target))

extends GutTest

const DIR := "res://data/zones/floor1"
const BASELINE := "res://test/fixtures/eastern_circuit_baseline"
const CHUNKS := [Vector2i(7, 2), Vector2i(8, 2)]


func _on_circuit(tile: Vector2i) -> bool:
	return (tile.x >= 232 and tile.x <= 265 and tile.y in [70, 71, 90, 91]) or (tile.x in [232, 233, 264, 265] and tile.y >= 70 and tile.y <= 91)


func test_circuit_preserves_collision_art_entries_and_spawns() -> void:
	var world := WorldMap.load_file(DIR + "/world.json")
	for cell: Vector2i in CHUNKS:
		var stem := "chunk_x%d_y%d" % [cell.x, cell.y]
		var chunk := "floor1_x%d_y%d" % [cell.x, cell.y]
		var json := DIR.path_join(stem + ".json")
		var zone := Zone.load_files(DIR.path_join(stem + ".map"), json)
		var baseline := Zone.load_files(BASELINE.path_join(stem + ".map"), json)
		assert_true(zone.is_valid(), str(zone.errors))
		assert_true(baseline.is_valid(), str(baseline.errors))
		var view: ZoneView = autofree(ZoneView.new())
		view.build(zone)
		var path_layer := view.get_node("Terrain_path") as TileMapLayer
		for y: int in range(32):
			for x: int in range(32):
				var tile := Vector2i(x, y)
				var world_tile := cell * 32 + tile
				assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str(world_tile))
				assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(world_tile))
				var clearing := cell == Vector2i(7, 2) and ((x >= 11 and x <= 20 and y in [19, 20]) or (x in [11, 12] and y >= 16 and y <= 20) or (x in [18, 19] and y >= 15 and y <= 20)) and tile not in [Vector2i(12, 18), Vector2i(19, 18), Vector2i(20, 16)]
				var landmark_route := cell == Vector2i(8, 2) and (((world_tile.x >= 264 and world_tile.x <= 278) and world_tile.y in [70, 71, 78, 79]) or (world_tile.x in [277, 278] and world_tile.y >= 70 and world_tile.y <= 79))
				var beacon := world_tile == Vector2i(280, 75)
				if _on_circuit(world_tile) or clearing or landmark_route:
					assert_eq(zone.tile_type(tile), "path", str(world_tile))
					assert_false(zone.is_safe(tile), str(world_tile))
					assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str(world_tile))
					assert_true(world.transition_at(chunk, tile).is_empty(), str(world_tile))
				elif beacon:
					assert_eq(zone.decor_at(tile), "eastern_beacon")
				else:
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(world_tile))
					assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(world_tile))
		var anchor := Vector2i(8, 6)
		assert_false(zone.find_path(zone.entry, anchor).is_empty(), stem)
		for area: Dictionary in zone.spawn_areas:
			for spawn: Array in area.get("tiles", []):
				var tile := Vector2i(int(spawn[0]), int(spawn[1]))
				assert_false(_on_circuit(cell * 32 + tile), str(tile))
				assert_true(zone.is_walkable(tile), str(tile))
				assert_false(zone.is_safe(tile), str(tile))
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
				assert_false(zone.find_path(anchor, tile).is_empty(), str(tile))


func test_circuit_seams_and_ruin_approach_both_directions() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for segment: Array in [[Vector2i(229, 79), Vector2i(232, 79)], [Vector2i(232, 79), Vector2i(232, 70)], [Vector2i(232, 70), Vector2i(255, 70)], [Vector2i(255, 70), Vector2i(256, 70)], [Vector2i(256, 70), Vector2i(264, 70)], [Vector2i(264, 70), Vector2i(264, 90)], [Vector2i(264, 90), Vector2i(256, 90)], [Vector2i(256, 90), Vector2i(255, 90)], [Vector2i(255, 90), Vector2i(232, 90)], [Vector2i(232, 90), Vector2i(232, 79)], [Vector2i(232, 79), Vector2i(239, 78)]]:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))
	for y: int in [70, 71, 90, 91]:
		chunked.update(Vector2i(255, y))
		var field := ChunkedZone.new(chunked)
		assert_eq(field.tile_type(Vector2i(255, y)), "path")
		assert_eq(field.tile_type(Vector2i(256, y)), "path")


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


func test_bounded_movement_around_circuit_and_back() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(Vector2i(229, 79))
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.spawn_player(Vector2i(229, 79))
	for target: Vector2i in [Vector2i(232, 79), Vector2i(232, 70), Vector2i(255, 70), Vector2i(256, 70), Vector2i(264, 70), Vector2i(264, 90), Vector2i(256, 90), Vector2i(255, 90), Vector2i(232, 90), Vector2i(232, 79), Vector2i(229, 79), Vector2i(237, 79)]:
		session.world.submit(Commands.move_to(session.player.id, target))
		for tick in range(600):
			session.step(session.world.tick_length)
			if session.player.tile() == target:
				break
		assert_eq(session.player.tile(), target, str(target))


func test_south_marker_uses_directional_wayfinding_source() -> void:
	var zone := Zone.load_files(DIR.path_join("chunk_x7_y2.map"), DIR.path_join("chunk_x7_y2.json"))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var tile := Vector2i(7, 2)
	assert_eq(zone.decor_at(tile), "ruin_way_south")
	assert_eq(view.decor_layer.get_cell_source_id(tile), ZoneView.RUIN_WAYFINDING_SOURCE_ID)
	assert_eq(view.decor_layer.get_cell_atlas_coords(tile), Vector2i(1, 0))
	assert_eq((view.decor_layer.get_node("Foliage") as TileMapLayer).get_cell_atlas_coords(tile), Vector2i(1, 0))
	assert_true(zone.is_walkable(tile))

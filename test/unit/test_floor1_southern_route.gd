extends GutTest

const DIR := "res://data/zones/floor1"
const BASELINE := "res://test/fixtures/southern_route_baseline"
const CHUNKS := [Vector2i(6, 2), Vector2i(6, 3), Vector2i(5, 3)]


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR.path_join(stem + ".map"), DIR.path_join(stem + ".json"))


func _on_route(tile: Vector2i) -> bool:
	return (tile.x in [202, 203] and tile.y >= 65 and tile.y <= 109) or (tile.x >= 174 and tile.x <= 203 and tile.y in [108, 109])


func test_route_markers_are_outside_the_city_and_next_to_the_route() -> void:
	var zone := _load_room("chunk_x5_y3")
	for world_tile: Vector2i in [Vector2i(175, 107), Vector2i(176, 107)]:
		var tile := world_tile - Vector2i(5, 3) * 32
		assert_gt(Vector2(world_tile).distance_to(Vector2(96, 64)), 61.0, str(world_tile))
		assert_eq(zone.decor_at(tile), "bones", str(world_tile))
		assert_true(zone.is_walkable(tile), str(world_tile))
		assert_false(zone.is_safe(tile), str(world_tile))
		assert_eq(zone.tile_type(tile + Vector2i.DOWN), "path", str(world_tile))


func test_collision_art_entries_and_encounters() -> void:
	for cell: Vector2i in CHUNKS:
		var stem := "chunk_x%d_y%d" % [cell.x, cell.y]
		var zone := _load_room(stem)
		var baseline := Zone.load_files(BASELINE.path_join(stem + ".map"), DIR.path_join(stem + ".json"))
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
				if _on_route(world_tile):
					assert_eq(zone.tile_type(tile), "path", str(world_tile))
					assert_false(zone.is_safe(tile), str(world_tile))
					assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str(world_tile))
				elif world_tile.y == 107 and world_tile.x in [175, 176]:
					assert_eq(zone.decor_at(tile), "bones", str(world_tile))
				elif (world_tile.x >= 166 and world_tile.x <= 173 and world_tile.y in [108, 109]) or (world_tile.x in [166, 167] and world_tile.y >= 110 and world_tile.y <= 126):
					assert_eq(zone.tile_type(tile), "path", str(world_tile))
				elif world_tile == Vector2i(201, 66):
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(world_tile))
					assert_eq(zone.decor_at(tile), "eastern_fork", str(world_tile))
				elif world_tile == Vector2i(216, 66):
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(world_tile))
					assert_eq(zone.decor_at(tile), "ruin_way_north", str(world_tile))
				else:
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(world_tile))
					assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(world_tile))
		var anchor := Vector2i(10, 10) if cell.x == 6 else Vector2i(14, 12)
		assert_false(zone.find_path(zone.entry, anchor).is_empty(), stem)
		for area: Dictionary in zone.spawn_areas:
			for spawn: Array in area.get("tiles", []):
				var tile := Vector2i(int(spawn[0]), int(spawn[1]))
				assert_true(zone.is_walkable(tile), str(tile))
				assert_false(zone.is_safe(tile), str(tile))
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_false(zone.find_path(anchor, tile).is_empty(), str(tile))


func test_route_seams_and_gate_in_both_directions() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for segment: Array in [[Vector2i(202, 64), Vector2i(202, 95)], [Vector2i(202, 95), Vector2i(202, 96)], [Vector2i(202, 96), Vector2i(202, 108)], [Vector2i(202, 108), Vector2i(192, 108)], [Vector2i(192, 108), Vector2i(191, 108)], [Vector2i(191, 108), Vector2i(174, 108)], [Vector2i(174, 108), Vector2i(166, 127)]]:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))


func test_final_boss_approach_preserves_terrain_and_reaches_every_gate_return() -> void:
	var stem := "chunk_x5_y3"
	var zone := _load_room(stem)
	var baseline := Zone.load_files("res://test/fixtures/boss_approach_baseline/chunk_x5_y3.map", DIR.path_join(stem + ".json"))
	assert_true(zone.is_valid(), str(zone.errors))
	assert_true(baseline.is_valid(), str(baseline.errors))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var path_layer := view.get_node("Terrain_path") as TileMapLayer
	for y: int in range(32):
		for x: int in range(32):
			var tile := Vector2i(x, y)
			var world_tile := tile + Vector2i(160, 96)
			assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str(world_tile))
			assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(world_tile))
			var approach := (world_tile.x >= 166 and world_tile.x <= 174 and world_tile.y in [108, 109]) or (world_tile.x in [166, 167] and world_tile.y >= 110 and world_tile.y <= 126)
			if approach:
				assert_eq(zone.tile_type(tile), "path", str(world_tile))
				assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str(world_tile))
			else:
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(world_tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(world_tile))
	for x: int in [166, 167]:
		for y: int in range(108, 127):
			var tile := Vector2i(x - 160, y - 96)
			assert_eq(zone.tile_type(tile), "path", str(Vector2i(x, y)))
			assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str(Vector2i(x, y)))
		var gate := Vector2i(x - 160, 31)
		assert_eq(zone.tile_type(gate), "gate", str(gate))
		assert_eq(zone.tile_type(gate), baseline.tile_type(gate), str(gate))
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(Vector2i(174, 108))
	var field := ChunkedZone.new(chunked)
	for x: int in range(162, 172):
		for target: Vector2i in [Vector2i(x, 125), Vector2i(x, 127)]:
			assert_false(field.find_path(Vector2i(174, 108), target).is_empty(), str(target))
			assert_false(field.find_path(target, Vector2i(174, 108)).is_empty(), str(target))
	assert_false(zone.find_path(zone.entry, Vector2i(6, 12)).is_empty())
	for area: Dictionary in zone.spawn_areas:
		for spawn: Array in area["tiles"]:
			var tile := Vector2i(int(spawn[0]), int(spawn[1]))
			assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
			assert_false(zone.find_path(zone.entry, tile).is_empty(), str(tile))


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


func test_boss_gate_round_trip_from_southern_route() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(Vector2i(174, 108))
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.zone_loader = Callable(self, "_load_room")
	session.spawn_player(Vector2i(174, 108))
	session.world.submit(Commands.move_to(session.player.id, Vector2i(166, 127)))
	for tick in range(2400):
		session.step(session.world.tick_length)
		if not session.in_chunked_world():
			break
	assert_true(session.take_travel().get("ok", false))
	assert_eq(session.zone_id, "floor1")
	session.world.submit(Commands.move_to(session.player.id, Vector2i(20, 8)))
	for tick in range(120):
		session.step(session.world.tick_length)
		if session.player.tile() == Vector2i(20, 8):
			break
	session.world.submit(Commands.move_to(session.player.id, Vector2i(20, 7)))
	for tick in range(120):
		session.step(session.world.tick_length)
		if session.in_chunked_world():
			break
	assert_true(session.take_travel().get("ok", false))
	assert_eq(session.player.tile(), Vector2i(166, 125))

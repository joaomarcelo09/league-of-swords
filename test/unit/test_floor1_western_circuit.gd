extends GutTest

const DIR := "res://data/zones/floor1"
const BASELINE := "res://test/fixtures/western_circuit_baseline"
const CHUNKS := [Vector2i(0, 2), Vector2i(1, 2)]
const MARKERS := [Vector2i(9, 67), Vector2i(12, 67), Vector2i(9, 71), Vector2i(12, 71), Vector2i(32, 70), Vector2i(35, 72)]


func _on_circuit(tile: Vector2i) -> bool:
	return (tile.x >= 10 and tile.x <= 34 and tile.y in [64, 65, 72, 73]) or (tile.x in [10, 11, 33, 34] and tile.y >= 64 and tile.y <= 73)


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
		var props := view.get_node("DecorLayer/LandmarkProps") as TileMapLayer
		for y: int in range(32):
			for x: int in range(32):
				var tile := Vector2i(x, y)
				var world_tile := cell * 32 + tile
				assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str(world_tile))
				assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(world_tile))
				if _on_circuit(world_tile):
					assert_eq(zone.tile_type(tile), "path", str(world_tile))
					assert_false(zone.is_safe(tile), str(world_tile))
					assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str(world_tile))
					assert_eq(zone.decor_at(tile), "", str(world_tile))
					assert_true(world.transition_at(chunk, tile).is_empty(), str(world_tile))
				elif world_tile in MARKERS:
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(world_tile))
					assert_true(zone.is_walkable(tile), str(world_tile))
					assert_false(zone.is_safe(tile), str(world_tile))
					assert_eq(zone.decor_at(tile), "rubble", str(world_tile))
					assert_eq(props.get_cell_source_id(tile), ZoneView.ATLAS_SOURCE_ID, str(world_tile))
					assert_eq(props.get_cell_atlas_coords(tile), view.tileset.decor_coords("rubble"), str(world_tile))
					assert_eq(view.decor_layer.get_cell_source_id(tile), -1, str(world_tile))
					assert_true(world.transition_at(chunk, tile).is_empty(), str(world_tile))
				else:
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(world_tile))
					assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(world_tile))
		var anchor := Vector2i(10, 0) if cell.x == 0 else Vector2i(2, 0)
		assert_false(zone.find_path(zone.entry, anchor).is_empty(), stem)
		for area: Dictionary in zone.spawn_areas:
			for spawn: Array in area.get("tiles", []):
				var tile := Vector2i(int(spawn[0]), int(spawn[1]))
				assert_false(_on_circuit(cell * 32 + tile), str(tile))
				assert_false(cell * 32 + tile in MARKERS, str(tile))
				assert_true(zone.is_walkable(tile), str(tile))
				assert_false(zone.is_safe(tile), str(tile))
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
				assert_false(zone.find_path(anchor, tile).is_empty(), str(tile))


func test_circuit_seams_and_gate_approach_both_directions() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for segment: Array in [[Vector2i(40, 64), Vector2i(34, 64)], [Vector2i(34, 64), Vector2i(31, 64)], [Vector2i(31, 64), Vector2i(10, 64)], [Vector2i(10, 64), Vector2i(10, 72)], [Vector2i(10, 72), Vector2i(31, 72)], [Vector2i(31, 72), Vector2i(32, 72)], [Vector2i(32, 72), Vector2i(34, 72)], [Vector2i(34, 72), Vector2i(34, 64)]]:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))
	for y: int in [64, 65, 72, 73]:
		chunked.update(Vector2i(31, y))
		var field := ChunkedZone.new(chunked)
		assert_eq(field.tile_type(Vector2i(31, y)), "path")
		assert_eq(field.tile_type(Vector2i(32, y)), "path")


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
	chunked.update(Vector2i(40, 64))
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.spawn_player(Vector2i(40, 64))
	for target: Vector2i in [Vector2i(34, 64), Vector2i(31, 64), Vector2i(10, 64), Vector2i(10, 72), Vector2i(31, 72), Vector2i(32, 72), Vector2i(34, 72), Vector2i(34, 64), Vector2i(34, 72), Vector2i(32, 72), Vector2i(31, 72), Vector2i(10, 72), Vector2i(10, 64), Vector2i(31, 64), Vector2i(34, 64), Vector2i(40, 64)]:
		session.world.submit(Commands.move_to(session.player.id, target))
		for tick in range(1200):
			session.step(session.world.tick_length)
			if session.player.tile() == target:
				break
		assert_eq(session.player.tile(), target, str(target))

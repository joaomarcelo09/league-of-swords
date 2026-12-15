extends GutTest

const DIR := "res://data/zones/floor1"
const BASELINE := "res://test/fixtures/western_route_baseline"
const CIRCUIT_MARKERS := [Vector2i(9, 67), Vector2i(12, 67), Vector2i(9, 71), Vector2i(12, 71), Vector2i(32, 70), Vector2i(35, 72)]


func test_route_preserves_collision_and_draws_walkable_field() -> void:
	for x: int in range(2):
		var stem := "chunk_x%d_y2" % x
		var zone := Zone.load_files(DIR.path_join(stem + ".map"), DIR.path_join(stem + ".json"))
		var baseline := Zone.load_files(BASELINE.path_join(stem + ".map"), DIR.path_join(stem + ".json"))
		assert_true(zone.is_valid(), str(zone.errors))
		assert_true(baseline.is_valid(), str(baseline.errors))
		var view: ZoneView = autofree(ZoneView.new())
		view.build(zone)
		var path_layer := view.get_node("Terrain_path") as TileMapLayer
		for y: int in range(32):
			for local_x: int in range(32):
				var tile := Vector2i(local_x, y)
				var world_x := x * 32 + local_x
				assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str([x, tile]))
				assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str([x, tile]))
				if world_x >= 10 and world_x <= 34 and y <= 1:
					assert_true(baseline.is_walkable(tile), str([x, tile]))
					assert_false(zone.is_safe(tile), str([x, tile]))
					assert_eq(zone.tile_type(tile), "path", str([x, tile]))
					assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str([x, tile]))
				elif not (world_x >= 10 and world_x <= 34 and y in [8, 9]) and not (world_x in [10, 11, 33, 34] and y >= 2 and y <= 9):
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str([x, tile]))
					if Vector2i(world_x, y + 64) in CIRCUIT_MARKERS:
						assert_eq(zone.decor_at(tile), "rubble", str([x, tile]))
					else:
						assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str([x, tile]))
		var anchor := Vector2i(10, 0) if x == 0 else Vector2i(2, 0)
		assert_false(zone.find_path(zone.entry, anchor).is_empty(), stem)
		assert_false(zone.find_path(anchor, zone.entry).is_empty(), stem)
		for area: Dictionary in zone.spawn_areas:
			for spawn: Array in area.get("tiles", []):
				var tile := Vector2i(int(spawn[0]), int(spawn[1]))
				assert_true(zone.is_walkable(tile), str(tile))
				assert_false(zone.is_safe(tile), str(tile))
				assert_false(zone.find_path(anchor, tile).is_empty(), str(tile))
				assert_false(zone.find_path(tile, anchor).is_empty(), str(tile))


func test_route_seam_and_gate_in_both_directions() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for segment: Array in [[Vector2i(40, 64), Vector2i(34, 64)], [Vector2i(34, 64), Vector2i(32, 64)], [Vector2i(32, 64), Vector2i(31, 64)], [Vector2i(31, 64), Vector2i(10, 64)], [Vector2i(10, 64), Vector2i(10, 65)]]:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))


func test_bounded_movement_out_and_back() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(Vector2i(40, 64))
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.spawn_player(Vector2i(40, 64))
	for target: Vector2i in [Vector2i(32, 64), Vector2i(10, 64), Vector2i(32, 64), Vector2i(40, 64)]:
		session.world.submit(Commands.move_to(session.player.id, target))
		for tick in range(1200):
			session.step(session.world.tick_length)
			if session.player.tile() == target:
				break
		assert_eq(session.player.tile(), target, str(target))


func test_old_positions_and_spawn_exclusion() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	for x: int in range(2):
		var chunk := "floor1_x%d_y2" % x
		for tile: Vector2i in [Vector2i(16, 16), Vector2i(12, 0) if x == 0 else Vector2i(2, 0)]:
			var character := CharacterState.new()
			character.id = "player"
			character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
			character.chunk = chunk
			character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
			character = CharacterState.from_dict(character.to_dict())
			assert_eq(character.version, 1)
			var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
			assert_eq(resumed.get("world_pos"), Vector2(chunked.map.chunk_to_world(chunk, tile)) + Vector2(0.25, 0.75))
		chunked.update(chunked.map.chunk_to_world(chunk, Vector2i(16, 16)))
		var sim := WorldSim.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db, RandomNumberGenerator.new(), "floor1")
		var player := sim.spawn("player", chunked.map.chunk_to_world(chunk, Vector2i(16, 16)), 4.0)
		var zone := chunked.zone_for(chunk)
		for area: Dictionary in zone.spawn_areas:
			for spawn: Array in area["tiles"]:
				var spawn_tile := chunked.map.chunk_to_world(chunk, Vector2i(int(spawn[0]), int(spawn[1])))
				player.pos = WorldSim.tile_center(spawn_tile)
				assert_false(sim._area_tile_available(spawn_tile, float(area["player_exclusion_tiles"])))

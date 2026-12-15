extends GutTest

const DIR := "res://data/zones/floor1"
const BASELINE := "res://test/fixtures/northern_route_baseline"
const CHUNKS := [Vector2i(6, 1), Vector2i(7, 1)]


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR.path_join(stem + ".map"), DIR.path_join(stem + ".json"))


func _on_route(tile: Vector2i) -> bool:
	return (tile.x in [218, 219, 229, 230] and tile.y >= 52 and tile.y <= 63) or (tile.x >= 218 and tile.x <= 230 and tile.y in [52, 53])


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
				elif world_tile in [Vector2i(222, 51), Vector2i(227, 51)]:
					assert_eq(zone.decor_at(tile), "rubble", str(world_tile))
					assert_eq(zone.tile_type(tile + Vector2i.DOWN), "path", str(world_tile))
				elif world_tile.x in [228, 229] and world_tile.y >= 32 and world_tile.y <= 51:
					assert_eq(zone.tile_type(tile), "path", str(world_tile))
					assert_false(zone.is_safe(tile), str(world_tile))
				else:
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(world_tile))
					assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(world_tile))
		var anchor := Vector2i(26, 20) if cell.x == 6 else Vector2i(5, 20)
		assert_false(zone.find_path(zone.entry, anchor).is_empty(), stem)
		for area: Dictionary in zone.spawn_areas:
			for spawn: Array in area.get("tiles", []):
				var tile := Vector2i(int(spawn[0]), int(spawn[1]))
				assert_true(zone.is_walkable(tile), str(tile))
				assert_false(zone.is_safe(tile), str(tile))
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
				assert_false(zone.find_path(anchor, tile).is_empty(), str(tile))


func test_route_seams_and_approach_in_both_directions() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for segment: Array in [[Vector2i(218, 64), Vector2i(218, 63)], [Vector2i(218, 63), Vector2i(218, 52)], [Vector2i(218, 52), Vector2i(223, 52)], [Vector2i(223, 52), Vector2i(224, 52)], [Vector2i(224, 52), Vector2i(229, 52)], [Vector2i(229, 52), Vector2i(229, 63)], [Vector2i(229, 63), Vector2i(229, 64)], [Vector2i(229, 64), Vector2i(237, 79)], [Vector2i(237, 79), Vector2i(239, 78)]]:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))
	for x: int in [218, 219, 229, 230]:
		chunked.update(Vector2i(x, 63))
		var field := ChunkedZone.new(chunked)
		assert_eq(field.tile_type(Vector2i(x, 63)), "path")
		assert_eq(field.tile_type(Vector2i(x, 64)), "path")
	for y: int in [52, 53]:
		chunked.update(Vector2i(223, y))
		var field := ChunkedZone.new(chunked)
		assert_eq(field.tile_type(Vector2i(223, y)), "path")
		assert_eq(field.tile_type(Vector2i(224, y)), "path")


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


func test_bounded_movement_to_ruin_approach_and_back() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(Vector2i(218, 64))
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.spawn_player(Vector2i(218, 64))
	for target: Vector2i in [Vector2i(218, 52), Vector2i(223, 52), Vector2i(229, 52), Vector2i(229, 64), Vector2i(229, 79), Vector2i(237, 79), Vector2i(229, 79), Vector2i(229, 64), Vector2i(229, 52), Vector2i(223, 52), Vector2i(218, 52), Vector2i(218, 64)]:
		session.world.submit(Commands.move_to(session.player.id, target))
		for tick in range(600):
			session.step(session.world.tick_length)
			if session.player.tile() == target:
				break
		assert_eq(session.player.tile(), target, str(target))


func test_junction_wayfinding_faces_ruin_and_keeps_approaches_clear() -> void:
	var fixtures: Array[Dictionary] = [
		{"chunk": Vector2i(6, 2), "sign": Vector2i(24, 2), "decor": "ruin_way_north", "atlas": Vector2i(0, 0), "junction": Vector2i(26, 0), "branch": Vector2i(26, -1)},
		{"chunk": Vector2i(7, 2), "sign": Vector2i(7, 2), "decor": "ruin_way_south", "atlas": Vector2i(1, 0), "junction": Vector2i(5, 0), "branch": Vector2i(5, 3)},
	]
	var world := WorldMap.load_file(DIR + "/world.json")
	for fixture: Dictionary in fixtures:
		var cell: Vector2i = fixture["chunk"]
		var tile: Vector2i = fixture["sign"]
		var junction: Vector2i = fixture["junction"]
		var branch: Vector2i = fixture["branch"]
		var stem := "chunk_x%d_y%d" % [cell.x, cell.y]
		var zone := _load_room(stem)
		var baseline := Zone.load_files("res://test/fixtures/east_road_baseline".path_join(stem + ".map"), DIR.path_join(stem + ".json"))
		var view: ZoneView = autofree(ZoneView.new())
		view.build(zone)
		assert_eq(zone.decor_at(tile), fixture["decor"])
		assert_eq(view.decor_layer.get_cell_source_id(tile), ZoneView.RUIN_WAYFINDING_SOURCE_ID)
		assert_eq(view.decor_layer.get_cell_atlas_coords(tile), fixture["atlas"])
		assert_true(zone.is_walkable(tile))
		assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile))
		assert_eq(zone.is_safe(tile), baseline.is_safe(tile))
		assert_true(world.transition_at("floor1_x%d_y%d" % [cell.x, cell.y], tile).is_empty())
		assert_false(zone.find_path(tile, junction).is_empty())
		assert_true(zone.is_walkable(junction))
		assert_eq(branch.x, junction.x)
		assert_eq(signi(branch.y - junction.y), -1 if fixture["decor"] == "ruin_way_north" else 1)
		for area: Dictionary in zone.spawn_areas:
			for spawn: Array in area.get("tiles", []):
				assert_ne(tile, Vector2i(int(spawn[0]), int(spawn[1])))

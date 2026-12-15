extends GutTest

const DIR := "res://data/zones/floor1"
const BASELINE := "res://test/fixtures/east_town_route_baseline"


func _on_route(chunk_x: int, tile: Vector2i) -> bool:
	if chunk_x == 3:
		return (tile.x == 30 and tile.y >= 4 and tile.y < 28) or tile == Vector2i(31, 5)
	return (tile.y == 5 and tile.x <= 24) or tile == Vector2i(24, 4)


func test_route_preserves_collision_and_shows_paving() -> void:
	for chunk_x: int in [3, 4]:
		var stem := "chunk_x%d_y2" % chunk_x
		var zone := Zone.load_files(DIR.path_join(stem + ".map"), DIR.path_join(stem + ".json"))
		var baseline := Zone.load_files(BASELINE.path_join(stem + ".map"), DIR.path_join(stem + ".json"))
		assert_true(zone.is_valid(), str(zone.errors))
		assert_true(baseline.is_valid(), str(baseline.errors))
		var view: ZoneView = autofree(ZoneView.new())
		view.build(zone)
		var court_layer := view.get_node("Terrain_court_floor") as TileMapLayer
		for y: int in range(32):
			for x: int in range(32):
				var tile := Vector2i(x, y)
				assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str([chunk_x, tile]))
				assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str([chunk_x, tile]))
				if _on_route(chunk_x, tile):
					assert_true(zone.is_walkable(tile), str(tile))
					assert_true(zone.is_safe(tile), str(tile))
					assert_eq(zone.tile_type(tile), "court_floor", str(tile))
					assert_eq(court_layer.get_cell_atlas_coords(tile), Vector2i(5, 1), str(tile))
					assert_eq(court_layer.get_cell_source_id(tile), ZoneView.ATLAS_SOURCE_ID, str(tile))
					assert_eq(view.get_cell_source_id(tile), -1, str(tile))
					assert_eq(zone.decor_at(tile), "", str(tile))
				else:
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
					assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
		assert_true(zone.spawns.is_empty())
		assert_true(zone.spawn_areas.is_empty())
		assert_true(zone.npcs.is_empty())
		assert_true(zone.exits.is_empty())
		assert_false(zone.find_path(zone.entry, Vector2i(30, 5) if chunk_x == 3 else Vector2i(24, 5)).is_empty())


func test_route_seam_and_gate_in_both_directions() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for segment: Array in [[Vector2i(121, 88), Vector2i(126, 88)], [Vector2i(126, 88), Vector2i(126, 69)], [Vector2i(126, 69), Vector2i(129, 69)], [Vector2i(129, 69), Vector2i(152, 69)], [Vector2i(152, 69), Vector2i(152, 64)], [Vector2i(152, 64), Vector2i(161, 64)]]:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))


func test_old_positions_keep_precision() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for sample: Array in [["floor1_x3_y2", Vector2i(30, 24)], ["floor1_x3_y2", Vector2i(31, 5)], ["floor1_x4_y2", Vector2i(0, 5)], ["floor1_x4_y2", Vector2i(24, 5)], ["floor1_x4_y2", Vector2i(16, 16)]]:
		var chunk: String = sample[0]
		var tile: Vector2i = sample[1]
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = chunk
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		assert_eq(character.version, 1)
		var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(chunked.map.chunk_to_world(chunk, tile)) + Vector2(0.25, 0.75))


func test_walk_route_and_gate_round_trip() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var start := Vector2i(121, 88)
	chunked.update(start)
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.spawn_player(start)
	for target: Vector2i in [Vector2i(126, 88), Vector2i(126, 69), Vector2i(129, 69), Vector2i(152, 69), Vector2i(152, 64), Vector2i(161, 64), Vector2i(152, 64), Vector2i(152, 69), Vector2i(129, 69), Vector2i(126, 69), Vector2i(126, 88), start]:
		session.world.submit(Commands.move_to(session.player.id, target))
		for tick in range(2400):
			session.step(session.world.tick_length)
			if session.player.tile() == target:
				break
		assert_eq(session.player.tile(), target, str(target))

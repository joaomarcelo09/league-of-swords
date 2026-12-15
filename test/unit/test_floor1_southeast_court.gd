extends GutTest

const DIR := "res://data/zones/floor1"
const STEM := "chunk_x3_y2"
const BASELINE := "res://test/fixtures/southeast_court_baseline/chunk_x3_y2.map"
const CHUNK := "floor1_x3_y2"


func test_court_preserves_baseline_collision_and_opens_paving() -> void:
	var zone := Zone.load_files(DIR.path_join(STEM + ".map"), DIR.path_join(STEM + ".json"))
	var baseline := Zone.load_files(BASELINE, DIR.path_join(STEM + ".json"))
	assert_true(zone.is_valid(), str(zone.errors))
	assert_true(baseline.is_valid(), str(baseline.errors))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var props := view.get_node("DecorLayer/LandmarkProps") as TileMapLayer
	var opened := 0
	for y: int in range(32):
		for x: int in range(32):
			var tile := Vector2i(x, y)
			var court := x >= 22 and x < 30 and y >= 22 and y < 28
			if baseline.is_walkable(tile):
				assert_true(zone.is_walkable(tile), str(tile))
				assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(tile))
			elif zone.is_walkable(tile):
				opened += 1
				assert_true(court, str(tile))
			if court:
				assert_true(zone.is_walkable(tile), str(tile))
				assert_true(zone.is_safe(tile), str(tile))
				assert_eq(zone.tile_type(tile), "town_floor", str(tile))
				assert_eq(zone.decor_at(tile), "", str(tile))
				assert_eq(view.decor_layer.get_cell_source_id(tile), -1, str(tile))
				assert_eq(props.get_cell_source_id(tile), -1, str(tile))
			elif x == 30 and y >= 4 and y < 28 or (x == 31 and y == 5):
				assert_eq(zone.tile_type(tile), "court_floor", str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
			else:
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
	var torch := Vector2i(3, 1)
	assert_eq(zone.decor_at(torch), "torch")
	assert_false(zone.is_walkable(torch))
	assert_true(zone.is_safe(torch))
	assert_eq(props.get_cell_source_id(torch), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(props.get_cell_atlas_coords(torch), Vector2i(3, 2))
	assert_eq(props.map_to_local(torch) * props.scale, view.tile_to_world(torch))

	assert_eq(opened, 47)
	assert_true(zone.spawns.is_empty())
	assert_true(zone.spawn_areas.is_empty())
	assert_true(zone.npcs.is_empty())
	assert_true(zone.exits.is_empty())
	assert_false(zone.find_path(zone.entry, Vector2i(25, 24)).is_empty())


func test_court_approaches_and_east_gate_in_both_directions() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for segment: Array in [[Vector2i(121, 88), Vector2i(121, 85)], [Vector2i(121, 88), Vector2i(121, 92)], [Vector2i(121, 88), Vector2i(117, 88)], [Vector2i(121, 88), Vector2i(126, 88)], [Vector2i(121, 85), Vector2i(124, 64)], [Vector2i(124, 64), Vector2i(130, 64)], [Vector2i(130, 64), Vector2i(157, 64)], [Vector2i(157, 64), Vector2i(161, 64)]]:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))


func test_old_positions_keep_precision() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for tile: Vector2i in [Vector2i(26, 27), Vector2i(15, 18), Vector2i(21, 28)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = CHUNK
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		assert_eq(character.version, 1)
		var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(chunked.map.chunk_to_world(CHUNK, tile)) + Vector2(0.25, 0.75))


func test_walk_court_and_east_gate_round_trip() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var court := Vector2i(121, 88)
	chunked.update(court)
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.spawn_player(court)
	for target: Vector2i in [Vector2i(121, 85), Vector2i(124, 64), Vector2i(130, 64), Vector2i(157, 64), Vector2i(161, 64), Vector2i(157, 64), Vector2i(130, 64), Vector2i(124, 64), Vector2i(121, 92), court]:
		session.world.submit(Commands.move_to(session.player.id, target))
		for tick in range(2400):
			session.step(session.world.tick_length)
			if session.player.tile() == target:
				break
		assert_eq(session.player.tile(), target, str(target))

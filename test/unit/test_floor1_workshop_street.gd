extends GutTest

const DIR := "res://data/zones/floor1"
const STEM := "chunk_x2_y1"
const BASELINE := "res://test/fixtures/workshop_street_baseline/chunk_x2_y1.map"
const CHUNK := "floor1_x2_y1"


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR.path_join(stem + ".map"), DIR.path_join(stem + ".json"))


func test_street_preserves_collision_and_opens_paving() -> void:
	var zone := _load_room(STEM)
	var baseline := Zone.load_files(BASELINE, DIR.path_join(STEM + ".json"))
	assert_true(zone.is_valid(), str(zone.errors))
	assert_true(baseline.is_valid(), str(baseline.errors))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var opened := 0
	for y: int in range(32):
		for x: int in range(32):
			var tile := Vector2i(x, y)
			var plaza := x >= 2 and x < 10 and y >= 4 and y < 10
			var street := (y == 10 and x >= 2 and x < 10) or (y >= 11 and y <= 12 and x >= 2 and x < 28)
			if baseline.is_walkable(tile):
				assert_true(zone.is_walkable(tile), str(tile))
				assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(tile))
			elif zone.is_walkable(tile):
				opened += 1
				assert_true(plaza, str(tile))
			if plaza or street:
				assert_true(zone.is_walkable(tile), str(tile))
				assert_true(zone.is_safe(tile), str(tile))
				assert_eq(zone.tile_type(tile), "court_floor", str(tile))
				assert_eq(zone.decor_at(tile), "", str(tile))
				assert_eq(view.decor_layer.get_cell_source_id(tile), -1, str(tile))
			else:
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
	assert_eq(opened, 47)


func test_street_approaches_and_doors() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var plaza := Vector2i(69, 38)
	chunked.update(plaza)
	var field := ChunkedZone.new(chunked)
	for target: Vector2i in [Vector2i(65, 38), Vector2i(69, 43), Vector2i(92, 43), Vector2i(78, 41), Vector2i(78, 42), Vector2i(84, 41), Vector2i(84, 42), Vector2i(93, 58)]:
		assert_true(field.is_walkable(target), str(target))
		assert_false(field.find_path(plaza, target).is_empty(), str(target))
		assert_false(field.find_path(target, plaza).is_empty(), str(target))
	var zone := _load_room(STEM)
	assert_false(zone.find_path(zone.entry, Vector2i(5, 6)).is_empty())
	assert_true(zone.spawns.is_empty())


func test_old_positions_keep_precision() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for tile: Vector2i in [Vector2i(5, 9), Vector2i(14, 10), Vector2i(20, 10), Vector2i(29, 26)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = CHUNK
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		assert_eq(character.version, 1)
		var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(chunked.map.chunk_to_world(CHUNK, tile)) + Vector2(0.25, 0.75))

	for tile: Vector2i in [Vector2i(14, 9), Vector2i(20, 9)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = CHUNK
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(chunked.map.chunk_to_world(CHUNK, tile + Vector2i.DOWN)) + Vector2(0.5, 0.5))


func test_street_to_both_interiors_and_back() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var plaza := Vector2i(69, 38)
	chunked.update(plaza)
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.zone_loader = Callable(self, "_load_room")
	session.spawn_player(plaza)
	for destination: Dictionary in [{"door": Vector2i(78, 41), "room": "orrin_workshop", "return": Vector2i(78, 42)}, {"door": Vector2i(84, 41), "room": "apothecary_house", "return": Vector2i(84, 42)}]:
		session.world.submit(Commands.move_to(session.player.id, destination.door))
		for tick in range(2400):
			session.step(session.world.tick_length)
			if session.zone_id == destination.room:
				break
		assert_true(session.take_travel().get("ok", false))
		assert_eq(session.zone_id, destination.room)
		session.world.submit(Commands.move_to(session.player.id, Vector2i(5, 6)))
		for tick in range(120):
			session.step(session.world.tick_length)
			if session.in_chunked_world():
				break
		assert_true(session.take_travel().get("ok", false))
		assert_eq(session.player.tile(), destination.return)
		session.world.submit(Commands.move_to(session.player.id, plaza))
		for tick in range(2400):
			session.step(session.world.tick_length)
			if session.player.tile() == plaza:
				break
		assert_eq(session.player.tile(), plaza)

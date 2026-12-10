extends GutTest

const DIR := "res://data/zones/floor1"
const STEM := "chunk_x2_y2"
const BASELINE := "res://test/fixtures/southwest_court_baseline/chunk_x2_y2.map"
const CHUNK := "floor1_x2_y2"


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR.path_join(stem + ".map"), DIR.path_join(stem + ".json"))


func test_court_preserves_baseline_collision_and_opens_paving() -> void:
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
			var court := x >= 2 and x < 10 and y >= 22 and y < 28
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
			else:
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
	assert_eq(opened, 47)


func test_court_approaches_seam_and_active_doors() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var court := Vector2i(69, 88)
	chunked.update(court)
	var field := ChunkedZone.new(chunked)
	for target: Vector2i in [Vector2i(65, 88), Vector2i(74, 88), Vector2i(69, 85), Vector2i(69, 92), Vector2i(63, 92), Vector2i(94, 90)]:
		assert_true(field.is_walkable(target), str(target))
		assert_false(field.find_path(court, target).is_empty(), str(target))
		assert_false(field.find_path(target, court).is_empty(), str(target))
	var zone := _load_room(STEM)
	assert_false(zone.find_path(zone.entry, Vector2i(5, 24)).is_empty())
	assert_true(zone.spawns.is_empty())


func test_old_positions_keep_precision() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for tile: Vector2i in [Vector2i(5, 27), Vector2i(18, 19), Vector2i(10, 28)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = CHUNK
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		assert_eq(character.version, 1)
		var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(chunked.map.chunk_to_world(CHUNK, tile)) + Vector2(0.25, 0.75))


func test_court_to_tavi_and_back() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var court := Vector2i(69, 88)
	chunked.update(court)
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.zone_loader = Callable(self, "_load_room")
	session.spawn_player(court)
	for destination: Dictionary in [{"door": Vector2i(62, 57), "room": "tavi_house", "return": Vector2i(62, 58)}]:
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
		session.world.submit(Commands.move_to(session.player.id, court))
		for tick in range(2400):
			session.step(session.world.tick_length)
			if session.player.tile() == court:
				break
		assert_eq(session.player.tile(), court)

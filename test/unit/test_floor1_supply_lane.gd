extends GutTest

const DIR := "res://data/zones/floor1"
const STEM := "chunk_x1_y1"
const BASELINE := "res://test/fixtures/supply_lane_baseline/chunk_x1_y1.map"
const CHUNK := "floor1_x1_y1"


func _load_room(stem: String) -> Zone:
	return Zone.load_files(DIR.path_join(stem + ".map"), DIR.path_join(stem + ".json"))


func test_lane_preserves_collision_and_activity_tiles() -> void:
	var zone := _load_room(STEM)
	var baseline := Zone.load_files(BASELINE, DIR.path_join(STEM + ".json"))
	assert_true(zone.is_valid(), str(zone.errors))
	assert_true(baseline.is_valid(), str(baseline.errors))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var props := view.get_node("DecorLayer/LandmarkProps") as TileMapLayer
	for y: int in range(32):
		for x: int in range(32):
			var tile := Vector2i(x, y)
			var lane := (y == 26 and x >= 13 and x < 30) or (y == 27 and x >= 12 and x < 18) or (y == 27 and x >= 29 and x < 31)
			assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str(tile))
			assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(tile))
			if lane:
				assert_true(zone.is_walkable(tile), str(tile))
				assert_true(zone.is_safe(tile), str(tile))
				assert_eq(zone.tile_type(tile), "court_floor", str(tile))
				assert_eq(zone.decor_at(tile), "", str(tile))
				assert_eq(view.decor_layer.get_cell_source_id(tile), -1, str(tile))
				assert_eq(props.get_cell_source_id(tile), -1, str(tile))
			else:
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
	for cell: Vector2i in [Vector2i(17, 5), Vector2i(18, 27), Vector2i(25, 27)]:
		assert_false(zone.is_walkable(cell))
		assert_true(zone.is_safe(cell))
		assert_eq(props.get_cell_source_id(cell), ZoneView.ATLAS_SOURCE_ID)
		assert_eq(props.get_cell_atlas_coords(cell), Vector2i(6, 2) if cell.x == 18 else Vector2i(3, 2))

	assert_true(zone.spawns.is_empty())


func test_lane_approaches_and_seams() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var street := Vector2i(45, 60)
	chunked.update(street)
	var field := ChunkedZone.new(chunked)
	for target: Vector2i in [Vector2i(44, 59), Vector2i(45, 58), Vector2i(61, 58), Vector2i(62, 58), Vector2i(62, 57), Vector2i(51, 49), Vector2i(60, 49), Vector2i(63, 60), Vector2i(64, 60), Vector2i(44, 63), Vector2i(44, 64)]:
		assert_true(field.is_walkable(target), str(target))
		assert_false(field.find_path(street, target).is_empty(), str(target))
		assert_false(field.find_path(target, street).is_empty(), str(target))
	var zone := _load_room(STEM)
	assert_false(zone.find_path(zone.entry, Vector2i(13, 26)).is_empty())


func test_old_positions_and_door_resume() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for tile: Vector2i in [Vector2i(12, 27), Vector2i(13, 26), Vector2i(30, 26), Vector2i(12, 28)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = CHUNK
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		assert_eq(character.version, 1)
		var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(chunked.map.chunk_to_world(CHUNK, tile)) + Vector2(0.25, 0.75))
	var character := CharacterState.new()
	character.id = "player"
	character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
	character.chunk = CHUNK
	character.position = [30.25, 25.75]
	character = CharacterState.from_dict(character.to_dict())
	var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
	assert_eq(resumed.get("world_pos"), Vector2(62.5, 58.5))


func test_separate_cache_and_ledger_approaches() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(Vector2i(44, 59))
	var sim := WorldSim.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	var player := sim.spawn("player", Vector2i(44, 59), 0.0)
	var input := PlayerInput.new()
	add_child_autofree(input)
	input.setup(player.id, sim, null, registry)
	var cache_calls: Array[int] = []
	var ledger_calls: Array[int] = []
	input.supply_cache_interact.connect(func() -> void: cache_calls.append(1))
	input.ledger_interact.connect(func() -> void: ledger_calls.append(1))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	player.pos = WorldSim.tile_center(Vector2i(44, 59))
	input.handle_input(click, WorldSim.tile_center(Vector2i(44, 58)))
	assert_eq(cache_calls.size(), 1)
	assert_eq(ledger_calls.size(), 0)
	sim.quest_flags["q03_ledger.state"] = "active"
	player.pos = WorldSim.tile_center(Vector2i(45, 60))
	input.handle_input(click, WorldSim.tile_center(Vector2i(44, 60)))
	assert_eq(cache_calls.size(), 1)
	assert_eq(ledger_calls.size(), 1)


func test_lane_to_tavi_and_back() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var street := Vector2i(45, 60)
	chunked.update(street)
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.zone_loader = Callable(self, "_load_room")
	session.spawn_player(street)
	session.world.submit(Commands.move_to(session.player.id, Vector2i(62, 57)))
	for tick in range(2400):
		session.step(session.world.tick_length)
		if session.zone_id == "tavi_house":
			break
	assert_true(session.take_travel().get("ok", false))
	assert_eq(session.zone_id, "tavi_house")
	session.world.submit(Commands.move_to(session.player.id, Vector2i(5, 6)))
	for tick in range(120):
		session.step(session.world.tick_length)
		if session.in_chunked_world():
			break
	assert_true(session.take_travel().get("ok", false))
	assert_eq(session.player.tile(), Vector2i(62, 58))
	for target: Vector2i in [Vector2i(45, 58), Vector2i(44, 59), street]:
		session.world.submit(Commands.move_to(session.player.id, target))
		for tick in range(2400):
			session.step(session.world.tick_length)
			if session.player.tile() == target:
				break
		assert_eq(session.player.tile(), target)

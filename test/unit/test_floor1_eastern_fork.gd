extends GutTest

const DIR := "res://data/zones/floor1"
const STEM := "chunk_x6_y2"
const SIGN := Vector2i(9, 2)


func test_fork_preserves_chunk_and_renders_wayfinding() -> void:
	var zone := Zone.load_files(DIR.path_join(STEM + ".map"), DIR.path_join(STEM + ".json"))
	var baseline := Zone.load_files("res://test/fixtures/eastern_fork_baseline/" + STEM + ".map", DIR.path_join(STEM + ".json"))
	assert_true(zone.is_valid(), str(zone.errors))
	assert_true(baseline.is_valid(), str(baseline.errors))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	for y: int in range(32):
		for x: int in range(32):
			var tile := Vector2i(x, y)
			assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str(tile))
			assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(tile))
			assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
			if tile != SIGN:
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))
	assert_eq(zone.decor_at(SIGN), "eastern_fork")
	assert_eq(view.decor_layer.get_cell_source_id(SIGN), ZoneView.RUIN_WAYFINDING_SOURCE_ID)
	assert_eq(view.decor_layer.get_cell_atlas_coords(SIGN), Vector2i(2, 0))
	assert_eq(view.fork_labels.size(), 1)
	var source := view.tile_set.get_source(ZoneView.RUIN_WAYFINDING_SOURCE_ID) as TileSetAtlasSource
	assert_eq(source.texture.resource_path, ZoneView.RUIN_WAYFINDING_TEXTURE_PATH)
	assert_eq(source.get_tiles_count(), 3)
	assert_eq(source.texture_region_size, Vector2i(64, 64))
	assert_eq((view.decor_layer.get_node("Foliage") as TileMapLayer).get_cell_atlas_coords(SIGN), Vector2i(2, 0))
	assert_eq((view.decor_layer.get_node("Foliage") as TileMapLayer).get_cell_atlas_coords(Vector2i(24, 2)), Vector2i.ZERO)
	var label: Label = view.fork_labels[0]
	assert_eq(label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(label.get_parent(), view.decor_layer)
	assert_eq(label.text, "< CITY\nRUIN >\nBOSS v")
	assert_eq(label.get_theme_font_size("font_size"), 12)
	assert_eq(label.get_theme_constant("outline_size"), 2)
	assert_eq(label.position, Vector2(SIGN * view.tile_px) + Vector2(minf(-34.0, 6.0 - label.get_combined_minimum_size().x), 36))
	assert_eq(view.decor_layer.get_cell_atlas_coords(Vector2i(24, 2)), Vector2i(0, 0))
	assert_true(zone.is_walkable(SIGN))
	assert_false(zone.is_safe(SIGN))
	assert_eq(zone.tile_type(Vector2i(10, 2)), "path")
	assert_eq(zone.tile_type(Vector2i(11, 2)), "path")
	assert_false(zone.find_path(zone.entry, SIGN).is_empty())
	for area: Dictionary in zone.spawn_areas:
		for spawn: Array in area.get("tiles", []):
			var tile := Vector2i(int(spawn[0]), int(spawn[1]))
			assert_ne(tile, SIGN)
			assert_true(zone.is_walkable(tile))
			assert_false(zone.is_safe(tile))
			assert_false(zone.find_path(SIGN, tile).is_empty())
	var world := WorldMap.load_file(DIR + "/world.json")
	assert_true(world.transition_at("floor1_x6_y2", SIGN).is_empty())
	view.build(zone)
	assert_eq(view.fork_labels.size(), 1)
	assert_false(is_instance_valid(label))
	label = view.fork_labels[0]
	view.build(null)
	assert_true(view.fork_labels.is_empty())
	assert_false(is_instance_valid(label))
	assert_null(view.decor_layer.get_node_or_null("EasternForkLabel"))


func test_gate_fork_and_branches_are_reachable_both_ways() -> void:
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	var segments: Array[Array] = [
		[Vector2i(156, 64), Vector2i(180, 64)],
		[Vector2i(180, 64), Vector2i(202, 64)],
		[Vector2i(202, 64), Vector2i(218, 64)],
		[Vector2i(218, 64), Vector2i(218, 63)],
		[Vector2i(218, 63), Vector2i(218, 52)],
		[Vector2i(202, 64), Vector2i(202, 95)],
		[Vector2i(202, 95), Vector2i(202, 96)],
		[Vector2i(202, 96), Vector2i(202, 108)],
		[Vector2i(202, 108), Vector2i(191, 108)],
		[Vector2i(191, 108), Vector2i(174, 108)],
	]
	for segment: Array in segments:
		chunked.update(segment[0])
		var field := ChunkedZone.new(chunked)
		assert_false(field.find_path(segment[0], segment[1]).is_empty(), str(segment))
		assert_false(field.find_path(segment[1], segment[0]).is_empty(), str(segment))


func test_bounded_movement_visits_each_branch_and_returns() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var db := ItemDB.new(registry)
	var chunked := ChunkedWorld.load_file(DIR + "/world.json", DIR)
	chunked.update(Vector2i(156, 64))
	var session := GameSession.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db)
	session.spawn_player(Vector2i(156, 64))
	var targets: Array[Vector2i] = [Vector2i(180, 64), Vector2i(202, 64), Vector2i(218, 64), Vector2i(218, 52), Vector2i(218, 64), Vector2i(202, 64), Vector2i(202, 95), Vector2i(202, 108), Vector2i(191, 108), Vector2i(174, 108), Vector2i(191, 108), Vector2i(202, 108), Vector2i(202, 95), Vector2i(202, 64), Vector2i(180, 64), Vector2i(156, 64)]
	for target: Vector2i in targets:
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
	for tile: Vector2i in [SIGN, Vector2i(16, 16)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = "floor1_x6_y2"
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		assert_eq(character.version, 1)
		var resumed := ChunkResume.resume(chunked.map, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(tile + Vector2i(192, 64)) + Vector2(0.25, 0.75))
	chunked.update(Vector2i(202, 64))
	var sim := WorldSim.new(ChunkedZone.new(chunked), registry, Inventory.new(db), db, RandomNumberGenerator.new(), "floor1")
	var player := sim.spawn("player", Vector2i(202, 64), 4.0)
	var zone := chunked.zone_for("floor1_x6_y2")
	for area: Dictionary in zone.spawn_areas:
		for spawn: Array in area["tiles"]:
			var spawn_tile := Vector2i(int(spawn[0]) + 192, int(spawn[1]) + 64)
			player.pos = WorldSim.tile_center(spawn_tile)
			assert_false(sim._area_tile_available(spawn_tile, float(area["player_exclusion_tiles"])))

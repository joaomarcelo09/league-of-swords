extends GutTest

const DIR := "res://data/zones/floor1"
const BASELINE := "res://test/fixtures/east_road_baseline"
const Y := 2

var world: WorldMap
var chunked: ChunkedWorld
var zones: Dictionary = {}


func _on_eastern_circuit(tile: Vector2i) -> bool:
	return (tile.x >= 232 and tile.x <= 265 and tile.y in [70, 71, 90, 91]) or (tile.x in [232, 233, 264, 265] and tile.y >= 70 and tile.y <= 91)


func _on_ruin_clearing(tile: Vector2i) -> bool:
	if tile in [Vector2i(12, 18), Vector2i(19, 18), Vector2i(20, 16)]:
		return false
	return (tile.x >= 11 and tile.x <= 20 and tile.y in [19, 20]) or (tile.x in [11, 12] and tile.y >= 16 and tile.y <= 20) or (tile.x in [18, 19] and tile.y >= 15 and tile.y <= 20)


func before_all() -> void:
	world = WorldMap.load_file(DIR + "/world.json")
	chunked = ChunkedWorld.load_file(DIR + "/world.json", DIR)
	for x: int in range(4, 8):
		var stem := "chunk_x%d_y%d" % [x, Y]
		zones[x] = Zone.load_files(DIR.path_join(stem + ".map"), DIR.path_join(stem + ".json"))


func test_baseline_collision_safe_status_and_road_art() -> void:
	for x: int in range(4, 8):
		var stem := "chunk_x%d_y%d" % [x, Y]
		var zone: Zone = zones[x]
		var baseline := Zone.load_files(BASELINE.path_join(stem + ".map"), DIR.path_join(stem + ".json"))
		assert_true(zone.is_valid(), str(zone.errors))
		assert_true(baseline.is_valid(), str(baseline.errors))
		var view: ZoneView = autofree(ZoneView.new())
		view.build(zone)
		var path_layer := view.get_node("Terrain_path") as TileMapLayer
		for y: int in range(32):
			for local_x: int in range(32):
				var tile := Vector2i(local_x, y)
				var on_road := x * 32 + local_x >= 157 and x * 32 + local_x <= 230 and y <= 1
				assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str([x, tile]))
				assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str([x, tile]))
				var southern_route := x == 6 and local_x in [10, 11] and y >= 2
				var guardian_approach := x == 7 and ((local_x in [5, 6] and y >= 1 and y <= 16) or (local_x >= 5 and local_x <= 13 and y in [15, 16]))
				var wayfinding := (x == 6 and tile == Vector2i(24, 2)) or (x == 7 and tile == Vector2i(7, 2))
				var guardian_marker := x == 7 and tile in [Vector2i(8, 3), Vector2i(11, 14)]
				var clearing := x == 7 and _on_ruin_clearing(tile)
				if on_road or southern_route or guardian_approach or clearing or _on_eastern_circuit(Vector2i(x * 32 + local_x, y + 64)):
					assert_eq(zone.tile_type(tile), "path", str([x, tile]))
					assert_false(zone.is_safe(tile), str([x, tile]))
					assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str([x, tile]))
				elif x == 4 and ((y == 5 and local_x <= 24) or (y == 4 and local_x == 24)):
					assert_eq(zone.tile_type(tile), "court_floor", str([x, tile]))
					assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str([x, tile]))
				elif wayfinding:
					assert_eq(zone.decor_at(tile), "ruin_way_north" if x == 6 else "ruin_way_south", str([x, tile]))
				elif x == 6 and tile == Vector2i(9, 2):
					assert_eq(zone.decor_at(tile), "eastern_fork")
				elif guardian_marker:
					assert_eq(zone.decor_at(tile), "rubble", str([x, tile]))
				else:
					assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str([x, tile]))
					assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str([x, tile]))


func test_east_exit_layers_register_across_live_chunk_views() -> void:
	var main: MainView = autofree(MainView.new())
	main.zone_view = ZoneView.new()
	main.add_child(main.zone_view)
	main.chunked_world = ChunkedWorld.load_file(DIR + "/world.json", DIR, "floor1_x4_y2")
	main._ensure_chunks_root()
	main._sync_chunk_views()
	var north := main.chunk_views.get("floor1_x4_y1") as ZoneView
	var south := main.chunk_views.get("floor1_x4_y2") as ZoneView
	var east := main.chunk_views.get("floor1_x5_y2") as ZoneView
	assert_not_null(north)
	assert_not_null(south)
	assert_not_null(east)
	if north == null or south == null or east == null:
		return
	var corner := Vector2i(28, 31)
	assert_eq(north.current_zone.tile_type(corner), "road")
	assert_eq(north.current_zone.tile_type(corner + Vector2i.RIGHT), "grass")
	assert_eq(south.current_zone.tile_type(Vector2i(28, 0)), "road")
	assert_eq(south.current_zone.tile_type(Vector2i(29, 0)), "path")
	var edge := north.road_edge_layers[1]
	assert_not_null(edge)
	if edge == null:
		return
	assert_eq(edge.get_cell_atlas_coords(corner), Vector2i(1, 0))
	var south_facing := north.road_edge_layers[2]
	assert_true(south_facing == null or south_facing.get_cell_source_id(corner) == -1)
	assert_not_null(south.road_edge_layers[1])
	assert_eq(south.road_edge_layers[1].get_cell_source_id(Vector2i(28, 0)), -1)
	var north_road := north.get_node("Terrain_road") as TileMapLayer
	var south_road := south.get_node("Terrain_road") as TileMapLayer
	var south_path := south.get_node("Terrain_path") as TileMapLayer
	var east_path := east.get_node("Terrain_path") as TileMapLayer
	var corner_center := north.position + north_road.transform * north_road.map_to_local(corner)
	assert_eq(north.position + edge.transform * edge.map_to_local(corner), corner_center)
	var road_center := south.position + south_road.transform * south_road.map_to_local(Vector2i(28, 0))
	assert_eq(road_center - corner_center, Vector2(0, 32))
	assert_eq(south_path.get_cell_atlas_coords(Vector2i(31, 0)), Vector2i(1 + TilesetData.variant_index(Vector2i(159, 64), 4), 0))
	assert_eq(east_path.get_cell_atlas_coords(Vector2i.ZERO), Vector2i(1 + TilesetData.variant_index(Vector2i(160, 64), 4), 0))
	var east_center := east.position + east_path.transform * east_path.map_to_local(Vector2i.ZERO)
	var west_center := south.position + south_path.transform * south_path.map_to_local(Vector2i(31, 0))
	assert_eq(east_center - west_center, Vector2(32, 0))


func test_route_seams_entries_and_encounters() -> void:
	for x: int in range(4, 8):
		var zone: Zone = zones[x]
		var start := Vector2i(maxi(157 - x * 32, 0), 0)
		var finish := Vector2i(mini(230 - x * 32, 31), 0)
		assert_false(zone.find_path(start, finish).is_empty(), "east through chunk %d" % x)
		assert_false(zone.find_path(finish, start).is_empty(), "west through chunk %d" % x)
		assert_false(zone.find_path(zone.entry, start).is_empty(), "entry in chunk %d" % x)
		for area: Dictionary in zone.spawn_areas:
			for spawn: Array in area.get("tiles", []):
				var tile := Vector2i(int(spawn[0]), int(spawn[1]))
				assert_true(zone.is_walkable(tile), str(tile))
				assert_false(zone.is_safe(tile), str(tile))
				assert_false(zone.find_path(start, tile).is_empty(), str(tile))
	for x: int in range(4, 7):
		for y: int in range(2):
			assert_true((zones[x] as Zone).is_walkable(Vector2i(31, y)))
			assert_true((zones[x + 1] as Zone).is_walkable(Vector2i(0, y)))
	assert_true((zones[4] as Zone).is_walkable(Vector2i(28, 0)))
	assert_eq((zones[4] as Zone).tile_type(Vector2i(28, 0)), "road")
	assert_true((zones[7] as Zone).is_walkable(Vector2i(7, 0)))


func test_old_chunk_local_positions_keep_precision() -> void:
	for x: int in range(4, 8):
		var chunk := "floor1_x%d_y2" % x
		var tile: Vector2i = (zones[x] as Zone).entry
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = chunk
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		var resumed := ChunkResume.resume(world, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(world.chunk_to_world(chunk, tile)) + Vector2(0.25, 0.75))


func test_guardian_approach_preserves_field_and_draws_route() -> void:
	var zone: Zone = zones[7]
	var baseline := Zone.load_files("res://test/fixtures/guardian_approach_baseline/chunk_x7_y2.map", DIR.path_join("chunk_x7_y2.json"))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var path_layer := view.get_node("Terrain_path") as TileMapLayer
	assert_true(baseline.is_valid(), str(baseline.errors))
	for y: int in range(32):
		for x: int in range(32):
			var tile := Vector2i(x, y)
			var route := (x in [5, 6] and y >= 1 and y <= 16) or (x >= 5 and x <= 13 and y in [15, 16])
			var marker := tile in [Vector2i(8, 3), Vector2i(11, 14)]
			assert_eq(zone.is_walkable(tile), baseline.is_walkable(tile), str(tile))
			assert_eq(zone.is_safe(tile), baseline.is_safe(tile), str(tile))
			var clearing := _on_ruin_clearing(tile)
			if route or clearing or _on_eastern_circuit(Vector2i(x + 224, y + 64)):
				assert_eq(zone.tile_type(tile), "path", str(tile))
				assert_eq(path_layer.get_cell_atlas_coords(tile), Vector2i(1 + TilesetData.variant_index(tile, 4), 0), str(tile))
				assert_true(world.transition_at("floor1_x7_y2", tile).is_empty(), str(tile))
			elif tile == Vector2i(7, 2):
				assert_eq(zone.decor_at(tile), "ruin_way_south")
			elif marker:
				assert_eq(zone.decor_at(tile), "rubble", str(tile))
			else:
				assert_eq(zone.tile_type(tile), baseline.tile_type(tile), str(tile))
				assert_eq(zone.decor_at(tile), baseline.decor_at(tile), str(tile))


func test_guardian_markers_are_outside_city_and_near_route() -> void:
	var zone: Zone = zones[7]
	for pair: Array in [[Vector2i(8, 3), Vector2i(6, 3)], [Vector2i(11, 14), Vector2i(11, 15)]]:
		var tile: Vector2i = pair[0]
		var route: Vector2i = pair[1]
		var world_tile := world.chunk_to_world("floor1_x7_y2", tile)
		assert_gt((Vector2(world_tile) + Vector2(0.5, 0.5)).distance_to(Vector2(96, 64)), 61.0, str(world_tile))
		assert_eq(zone.decor_at(tile), "rubble", str(tile))
		assert_true(zone.is_walkable(tile), str(tile))
		assert_false(zone.is_safe(tile), str(tile))
		assert_eq(zone.tile_type(route), "path", str(route))
		assert_false(zone.find_path(tile, route).is_empty(), str(tile))


func test_guardian_approach_connects_road_return_and_activities() -> void:
	var zone: Zone = zones[7]
	var road := Vector2i(5, 0)
	var bend := Vector2i(5, 15)
	var approach := Vector2i(13, 15)
	var outside := Vector2i(15, 16)
	var entrance := Vector2i(15, 14)
	for pair: Array in [[road, bend], [bend, approach], [approach, outside], [outside, entrance]]:
		assert_false(zone.find_path(pair[0], pair[1]).is_empty(), str(pair))
		assert_false(zone.find_path(pair[1], pair[0]).is_empty(), str(pair))
	for tile: Vector2i in [zone.entry, Vector2i(20, 16), Vector2i(19, 16), Vector2i(20, 17), Vector2i(19, 18), Vector2i(12, 18)]:
		assert_true(zone.is_walkable(tile), str(tile))
		assert_false(zone.find_path(approach, tile).is_empty(), str(tile))
		assert_false(zone.find_path(tile, approach).is_empty(), str(tile))
	for area: Dictionary in zone.spawn_areas:
		for spawn: Array in area.get("tiles", []):
			var tile := Vector2i(int(spawn[0]), int(spawn[1]))
			assert_true(zone.is_walkable(tile), str(tile))
			assert_false(zone.is_safe(tile), str(tile))
			assert_false(zone.find_path(approach, tile).is_empty(), str(tile))
	var door := world.transition_at("floor1_x7_y2", entrance)
	assert_eq(door.get("id"), "guardian_hole")
	assert_eq(door.get("return_to_tile"), outside)


func test_guardian_approach_old_positions_keep_precision() -> void:
	for tile: Vector2i in [Vector2i(5, 8), Vector2i(10, 15), Vector2i(15, 16), Vector2i(12, 18)]:
		var character := CharacterState.new()
		character.id = "player"
		character.stats = Stats.new(100.0, 1.0, 1.0, 1.0, 1.0, 1.0)
		character.chunk = "floor1_x7_y2"
		character.position = [float(tile.x) + 0.25, float(tile.y) + 0.75]
		character = CharacterState.from_dict(character.to_dict())
		var resumed := ChunkResume.resume(world, chunked.loader, character)
		assert_eq(resumed.get("world_pos"), Vector2(world.chunk_to_world(character.chunk, tile)) + Vector2(0.25, 0.75))

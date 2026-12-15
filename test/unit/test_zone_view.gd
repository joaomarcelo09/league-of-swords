extends GutTest

const MAP_PATH: String = "res://data/zones/floor1/test_small.map"
const JSON_PATH: String = "res://data/zones/floor1/test_small.json"
const DATA_DIR: String = "res://data"
const FLOOR1_MAP_PATH: String = "res://data/zones/floor1/floor1.map"
const FLOOR1_JSON_PATH: String = "res://data/zones/floor1/floor1.json"


func test_tile_to_world_and_world_to_tile_round_trip() -> void:
	var zv: ZoneView = autofree(ZoneView.new())
	zv.tile_px = 32

	var test_tiles: Array[Vector2i] = [
		Vector2i(0, 0),
		Vector2i(1, 1),
		Vector2i(11, 7),
		Vector2i(100, 200),
		Vector2i(-1, -1),
		Vector2i(-10, 5),
	]

	for t: Vector2i in test_tiles:
		var world_center: Vector2 = zv.tile_to_world(t)
		# Centre must be (t + 0.5) * 32
		var expected_center := Vector2((float(t.x) + 0.5) * 32.0, (float(t.y) + 0.5) * 32.0)
		assert_eq(world_center, expected_center, "Tile center mismatch for tile %s" % str(t))

		var round_trip_tile: Vector2i = zv.world_to_tile(world_center)
		assert_eq(round_trip_tile, t, "Round trip failed for tile %s (got %s)" % [str(t), str(round_trip_tile)])

		# Edges of the tile should also map back to t
		var top_left := Vector2(float(t.x) * 32.0, float(t.y) * 32.0)
		assert_eq(zv.world_to_tile(top_left), t, "Top-left mapping failed for tile %s" % str(t))

		var near_bottom_right := Vector2(float(t.x + 1) * 32.0 - 0.01, float(t.y + 1) * 32.0 - 0.01)
		assert_eq(zv.world_to_tile(near_bottom_right), t, "Near bottom-right mapping failed for tile %s" % str(t))


func test_entity_and_world_coordinate_helpers() -> void:
	var zv: ZoneView = autofree(ZoneView.new())
	zv.tile_px = 32

	# Entity at tile coordinates (1.5, 2.5) -> world pixels (48.0, 80.0)
	var entity_pos := Vector2(1.5, 2.5)
	var world_px: Vector2 = zv.entity_to_world(entity_pos)
	assert_eq(world_px, Vector2(48.0, 80.0))
	assert_eq(zv.world_to_entity(world_px), entity_pos)

	# Static helper tests
	assert_eq(ZoneView.tile_to_world_coords(Vector2i(2, 3), 32), Vector2(80.0, 112.0))
	assert_eq(ZoneView.world_to_tile_coords(Vector2(80.0, 112.0), 32), Vector2i(2, 3))


func test_build_from_zone_sets_expected_cells() -> void:
	var registry := DataRegistry.new()
	registry.load_dir(DATA_DIR)

	var zone: Zone = Zone.load_files(MAP_PATH, JSON_PATH)
	assert_true(zone.is_valid(), "Zone should be valid")

	var zv: ZoneView = autofree(ZoneView.new())
	zv.setup(registry)
	zv.build(zone)

	var used_cells: Array[Vector2i] = zv.get_used_cells()
	var meadow := zv.get_node("Terrain_grass") as TileMapLayer
	used_cells.append_array(meadow.get_used_cells())
	assert_eq(zv.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_eq(meadow.texture_filter, CanvasItem.TEXTURE_FILTER_PARENT_NODE)
	assert_null(zv.material)
	assert_not_null(meadow.material)
	var atlas := meadow.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
	assert_true(atlas.use_texture_padding)
	var expected_total: int = zone.width * zone.height
	assert_eq(used_cells.size(), expected_total, "Used cell count should match total zone tiles (%d)" % expected_total)

	var ts: TilesetData = zv.tileset
	var wall_count := 0
	var floor_count := 0
	var grass_count := 0

	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var t := Vector2i(x, y)
			var expected_type: String = zone.tile_type(t)
			if expected_type == "grass":
				grass_count += 1
				var coords: Array[Vector2i] = ts.terrain_sources["grass"]["variants"]
				assert_eq(meadow.get_cell_atlas_coords(t), coords[TilesetData.variant_index(t, coords.size())])
				assert_eq(meadow.get_cell_source_id(t), ZoneView.ATLAS_SOURCE_ID)
				assert_eq(zv.get_cell_source_id(t), -1)
				continue
			var atlas_coords: Vector2i = zv.get_cell_atlas_coords(t)
			assert_eq(zv.get_cell_source_id(t), ZoneView.ATLAS_SOURCE_ID)
			assert_eq(meadow.get_cell_source_id(t), -1)
			# Cells use the type's base coord or one of its listed variants (JGT-80).
			var allowed: Array = ts.variants.get(expected_type, [ts.tiles.get(expected_type, ts.fallback)])
			assert_true(allowed.has(atlas_coords), "Tile %s (%s) got unlisted coords %s" % [str(t), expected_type, str(atlas_coords)])
			assert_eq(atlas_coords, ts.coords_for(expected_type, t))

			match expected_type:
				"wall":
					wall_count += 1
				"floor":
					floor_count += 1
				_:
					fail_test("Unexpected tile type %s at %s" % [expected_type, str(t)])

	assert_gt(wall_count, 0, "Should have walls")
	assert_gt(floor_count, 0, "Should have floors")
	assert_eq(grass_count, 1, "test_small has exactly 1 grass tile")
	assert_eq(wall_count + floor_count + grass_count, expected_total)


func test_unknown_tile_type_gets_fallback_colour() -> void:
	var custom_map: String = "###\n#?#\n###"
	var custom_json: Dictionary = {
		"legend": {
			"#": {"type": "wall", "walkable": false},
			"?": {"type": "mystery_biome", "walkable": true}
		},
		"entry": [1, 1]
	}
	var zone: Zone = Zone.load_from_strings(custom_map, custom_json)
	assert_true(zone.is_valid())

	var zv: ZoneView = autofree(ZoneView.new())
	zv.build(zone)

	var fallback_coords: Vector2i = zv.get_cell_atlas_coords(Vector2i(1, 1))
	assert_eq(fallback_coords, Vector2i(3, 0), "Unknown tile type must receive fallback atlas coords (3, 0)")


func _floor1_zone() -> Zone:
	var zone: Zone = Zone.load_files(FLOOR1_MAP_PATH, FLOOR1_JSON_PATH)
	assert_true(zone.is_valid(), "floor1 must be valid: %s" % str(zone.errors))
	return zone


func test_gorvak_arena_ground_is_framed_without_covering_walls_or_decor() -> void:
	var zone := _floor1_zone()
	var zv: ZoneView = autofree(ZoneView.new())
	zv.build(zone)
	assert_eq(zv.get_cell_source_id(Vector2i(52, 33)), ZoneView.ARENA_SOURCE_ID)
	assert_eq(zv.get_cell_atlas_coords(Vector2i(52, 33)), Vector2i.ZERO)
	assert_eq(zv.get_cell_atlas_coords(Vector2i(45, 29)), Vector2i(1, 0))
	assert_eq(zv.get_cell_atlas_coords(Vector2i(40, 33)), Vector2i(2, 0))
	assert_eq(zv.get_cell_atlas_coords(Vector2i(40, 29)), Vector2i(3, 0))
	assert_eq(zv.get_cell_source_id(Vector2i(48, 33)), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(zv.get_cell_source_id(Vector2i(56, 29)), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(zv.get_cell_source_id(Vector2i(39, 33)), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(zv.decor_layer.get_cell_atlas_coords(Vector2i(42, 30)), zv.tileset.decor_coords("bones"))
	zv.build(Zone.load_files(MAP_PATH, JSON_PATH))
	assert_eq(zv.get_cell_source_id(Vector2i(52, 33)), -1)


func test_variants_are_deterministic_for_same_coord() -> void:
	var zone := _floor1_zone()
	var a: ZoneView = autofree(ZoneView.new())
	var b: ZoneView = autofree(ZoneView.new())
	a.build(zone)
	b.build(zone)
	var meadow := a.get_node("Terrain_grass") as TileMapLayer
	a.build(zone)  # rebuilding the same view must not change the picture either
	assert_eq(a.get_node("Terrain_grass"), meadow)
	var other_meadow := b.get_node("Terrain_grass") as TileMapLayer
	var seen: Dictionary = {}
	assert_eq(meadow.get_used_cells().size(), other_meadow.get_used_cells().size())
	for t: Vector2i in meadow.get_used_cells():
		var coord := meadow.get_cell_atlas_coords(t)
		assert_eq(coord, other_meadow.get_cell_atlas_coords(t), str(t))
		assert_eq(meadow.get_cell_source_id(t), other_meadow.get_cell_source_id(t), str(t))
		seen[["meadow", coord]] = true
	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var t := Vector2i(x, y)
			var coord := a.get_cell_atlas_coords(t)
			assert_eq(coord, b.get_cell_atlas_coords(t), "cell %s differs between builds" % str(t))
			var source := a.get_cell_source_id(t)
			assert_eq(source, b.get_cell_source_id(t), str(t))
			assert_ne(source >= 0, meadow.get_cell_source_id(t) >= 0, "one ground cell at %s" % str(t))
			if source >= 0:
				seen[[source, coord]] = true
	# floor1 really shows variety: more ground coords than the 4 base types.
	assert_gt(seen.size(), 4, "floor1 should use tile variants")


func test_decor_layer_gets_cells_for_decor_legend_tiles() -> void:
	var zone := _floor1_zone()
	var zv: ZoneView = autofree(ZoneView.new())
	zv.build(zone)
	assert_not_null(zv.decor_layer)
	assert_eq(zv.decor_layer.get_parent(), zv, "decor layer is a child of ZoneView (drawn above ground)")
	assert_eq(zv.decor_layer.tile_set, zv.tile_set, "decor layer shares the ground TileSet")

	var foliage := zv.get_node("DecorLayer/Foliage") as TileMapLayer
	assert_eq(foliage.get_parent(), zv.decor_layer)
	assert_eq(foliage.tile_set.tile_size, Vector2i(64, 64))
	assert_eq(foliage.scale, Vector2(0.5, 0.5))
	assert_eq(foliage.map_to_local(Vector2i.ONE) * foliage.scale, zv.tile_to_world(Vector2i.ONE))
	assert_true(foliage.show_behind_parent)
	var decor_tiles := 0
	var ids: Dictionary = {}
	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var t := Vector2i(x, y)
			var decor_id := zone.decor_at(t)
			if decor_id.is_empty():
				assert_eq(zv.decor_layer.get_cell_source_id(t), -1, "no decor expected at %s" % str(t))
				assert_eq(foliage.get_cell_source_id(t), -1, "no foliage expected at %s" % str(t))
				continue
			decor_tiles += 1
			ids[decor_id] = true
			if ZoneView.FOLIAGE_COORDS.has(decor_id):
				assert_eq(foliage.get_cell_source_id(t), ZoneView.FOLIAGE_SOURCE_ID)
				var expected: Vector2i = ZoneView.FOLIAGE_COORDS[decor_id]
				assert_eq(foliage.get_cell_atlas_coords(t), expected)
			else:
				assert_eq(zv.decor_layer.get_cell_source_id(t), ZoneView.ATLAS_SOURCE_ID)
				assert_eq(zv.decor_layer.get_cell_atlas_coords(t), zv.tileset.decor_coords(decor_id), "decor %s at %s" % [decor_id, str(t)])
	assert_eq(zv.decor_layer.get_used_cells().size() + foliage.get_used_cells().size(), decor_tiles)
	for want: String in ["grass_tuft", "house", "fountain", "torch", "bones", "crate", "barrel", "rubble"]:
		assert_true(ids.has(want), "floor1 should place decor '%s'" % want)


func test_every_floor1_decor_id_is_in_tileset() -> void:
	var zone := _floor1_zone()
	var ts := TilesetData.load_file(TilesetData.DEFAULT_PATH)
	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var decor_id := zone.decor_at(Vector2i(x, y))
			if not decor_id.is_empty():
				assert_true(ts.has_decor(decor_id), "decor '%s' missing from floor1 tileset" % decor_id)


func test_missing_decor_id_is_skipped_safely() -> void:
	var custom_map: String = "####\n#.x#\n####"
	var custom_json: Dictionary = {
		"legend": {
			"#": {"type": "wall", "walkable": false},
			".": {"type": "floor", "walkable": true, "decor": "bones"},
			"x": {"type": "floor", "walkable": true, "decor": "no_such_prop"},
		},
		"entry": [1, 1],
	}
	var zone: Zone = Zone.load_from_strings(custom_map, custom_json)
	assert_true(zone.is_valid())
	var zv: ZoneView = autofree(ZoneView.new())
	zv.build(zone)
	assert_eq(zv.decor_layer.get_cell_atlas_coords(Vector2i(1, 1)), zv.tileset.decor_coords("bones"))
	assert_eq(zv.decor_layer.get_cell_source_id(Vector2i(2, 1)), -1, "unknown decor id draws nothing")
	assert_eq(zv.get_cell_source_id(Vector2i(2, 1)), ZoneView.ATLAS_SOURCE_ID, "ground still drawn under unknown decor")
	# Decor never changes logic: both tiles stay walkable as the legend says.
	assert_true(zone.is_walkable(Vector2i(1, 1)))
	assert_true(zone.is_walkable(Vector2i(2, 1)))


func test_default_tileset_without_decor_draws_no_decor() -> void:
	var zone := _floor1_zone()
	var zv: ZoneView = autofree(ZoneView.new())
	zv.load_tileset("user://does_not_exist_tileset.json")
	zv.build(zone)
	assert_eq(zv.decor_layer.get_used_cells().size(), 0)
	var meadow := zv.get_node("Terrain_grass") as TileMapLayer
	assert_eq(zv.get_used_cells().size() + meadow.get_used_cells().size(), zone.width * zone.height, "ground fully drawn")


func test_rebuild_clears_old_decor() -> void:
	var zv: ZoneView = autofree(ZoneView.new())
	var large := _floor1_zone()
	zv.build(large)
	var meadow := zv.get_node("Terrain_grass") as TileMapLayer
	var decor := zv.decor_layer
	var foliage := decor.get_node("Foliage") as TileMapLayer
	assert_gt(decor.get_used_cells().size(), 0)
	assert_gt(foliage.get_used_cells().size(), 0)
	_assert_rebuild_decor(large, zv.tileset, decor, foliage)
	var small: Zone = Zone.load_files(MAP_PATH, JSON_PATH)
	var base_only := Zone.load_from_strings("b", {
		"legend": {"b": {"type": "grass", "walkable": true, "decor": "bones"}},
		"entry": [0, 0],
	})
	for zone: Zone in [small, base_only]:
		assert_true(zone.is_valid())
		zv.build(zone)
		assert_eq(zv.decor_layer, decor)
		assert_eq(zv.get_node("DecorLayer/Foliage"), foliage)
		assert_eq(zv.get_child_count(), 2, "ground and decor layers are reused")
		assert_eq(zv.get_node("Terrain_grass"), meadow)
		assert_eq(meadow.get_used_cells().size(), 1)
		_assert_rebuild_decor(zone, zv.tileset, decor, foliage)


func _assert_rebuild_decor(zone: Zone, tileset: TilesetData, decor: TileMapLayer, foliage: TileMapLayer) -> void:
	var foliage_coords := {"tree": Vector2i(0, 0), "grass_tuft": Vector2i(1, 0), "rock": Vector2i(2, 0)}
	var expected_decor: Dictionary = {}
	var expected_foliage: Dictionary = {}
	var expected_total := 0
	for y in range(zone.height):
		for x in range(zone.width):
			var cell := Vector2i(x, y)
			var id := zone.decor_at(cell)
			if id.is_empty():
				continue
			expected_total += 1
			if foliage_coords.has(id):
				expected_foliage[cell] = foliage_coords[id]
			else:
				expected_decor[cell] = tileset.decor_coords(id)
	_assert_rebuild_decor_cells(decor, expected_decor, ZoneView.ATLAS_SOURCE_ID)
	_assert_rebuild_decor_cells(foliage, expected_foliage, ZoneView.FOLIAGE_SOURCE_ID)
	assert_eq(decor.get_used_cells().size() + foliage.get_used_cells().size(), expected_total)


func _assert_rebuild_decor_cells(layer: TileMapLayer, expected: Dictionary, source_id: int) -> void:
	assert_eq(layer.get_used_cells().size(), expected.size(), str(layer.name))
	for cell: Vector2i in expected:
		var label := "%s cell %s" % [layer.name, cell]
		assert_eq(layer.get_cell_source_id(cell), source_id, label)
		assert_eq(layer.get_cell_atlas_coords(cell), expected[cell], label)


func test_rebuild_removes_unused_road_edges() -> void:
	var legend: Dictionary = {
		"g": {"type": "grass", "walkable": true, "decor": "grass_tuft"},
		"r": {"type": "road", "walkable": true},
	}
	var data: Dictionary = {"legend": legend, "entry": [0, 0]}
	var large := Zone.load_from_strings("ggg\ngrg\nggg", data)
	var small := Zone.load_from_strings("rg", data)
	var grass := Zone.load_from_strings("g", data)
	assert_true(large.is_valid())
	assert_true(small.is_valid())
	assert_true(grass.is_valid())
	var zv: ZoneView = autofree(ZoneView.new())
	zv.build(large)
	var decor := zv.decor_layer
	var foliage := decor.get_node("Foliage") as TileMapLayer
	var road := zv.get_node("Terrain_road") as TileMapLayer
	for index in range(ZoneView.ROAD_EDGE_DIRECTIONS.size()):
		var layer: TileMapLayer = zv.road_edge_layers[index]
		assert_not_null(layer)
		assert_eq(layer.get_cell_source_id(Vector2i(1, 1)), ZoneView.ROAD_EDGE_SOURCE_ID)
		assert_eq(layer.get_cell_atlas_coords(Vector2i(1, 1)), Vector2i(index, 0))
		assert_eq(layer.tile_set.tile_size, Vector2i(64, 64))
		assert_eq(layer.scale, Vector2(0.5, 0.5))
		assert_eq(layer.map_to_local(Vector2i(1, 1)) * layer.scale, zv.map_to_local(Vector2i(1, 1)))
		assert_eq(layer.material, road.material)
		assert_lt(layer.get_index(), decor.get_index())

	zv.build(small)
	assert_eq(zv.decor_layer, decor)
	assert_eq(zv.get_child_count(), 4)
	for index in range(ZoneView.ROAD_EDGE_DIRECTIONS.size()):
		var layer: TileMapLayer = zv.road_edge_layers[index]
		if index == 1:
			assert_not_null(layer)
			assert_eq(layer.get_used_cells().size(), 1)
			assert_eq(layer.get_cell_source_id(Vector2i.ZERO), ZoneView.ROAD_EDGE_SOURCE_ID)
			assert_eq(layer.get_cell_source_id(Vector2i(1, 1)), -1)
		else:
			assert_null(layer)
	assert_eq(zv.get_cell_source_id(Vector2i(2, 2)), -1)
	assert_eq(decor.get_used_cells().size(), 0)
	assert_eq(foliage.get_used_cells().size(), 1)
	assert_eq(foliage.get_cell_source_id(Vector2i(1, 0)), ZoneView.FOLIAGE_SOURCE_ID)

	zv.build(grass)
	assert_eq(zv.decor_layer, decor)
	assert_eq(zv.get_child_count(), 2)
	for layer: TileMapLayer in zv.road_edge_layers:
		assert_null(layer)
	zv.build(null)
	assert_eq(zv.get_child_count(), 1)
	assert_false(zv.has_node("Terrain_grass"))
	assert_false(zv.has_node("Terrain_road"))
	assert_eq(decor.get_used_cells().size(), 0)
	assert_eq(foliage.get_used_cells().size(), 0)


func test_route_sources_and_edges_with_external_neighbors() -> void:
	var data := {"legend": {
		"r": {"type": "road", "walkable": true},
		"p": {"type": "path", "walkable": true},
	}, "entry": [0, 0]}
	var zone := Zone.load_from_strings("rp", data)
	var seam := Zone.load_from_strings("r", data)
	for fallback: bool in [false, true]:
		var view: ZoneView = autofree(ZoneView.new())
		if fallback:
			view.tileset = TilesetData.make_default()
		var calls: Array[Vector2i] = []
		var neighbors := {
			Vector2i.UP: "grass",
			Vector2i.DOWN: "road",
			Vector2i.LEFT: "town_floor",
		}
		var neighbor_type := func(cell: Vector2i) -> String:
			calls.append(cell)
			return neighbors.get(cell, "")
		view.build(zone, neighbor_type, Vector2i(32, 64))
		assert_eq(calls.slice(0, 3), [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT])
		assert_eq(calls.slice(3), [Vector2i(1, -1), Vector2i(2, 0), Vector2i(1, 1)])
		assert_eq(view.road_edge_layers[0].get_used_cells(), [Vector2i.ZERO])
		for direction in range(1, 4):
			assert_null(view.road_edge_layers[direction])
		var road := view.get_node("Terrain_road") as TileMapLayer
		var path := view.get_node("Terrain_path") as TileMapLayer
		assert_eq(road.get_cell_atlas_coords(Vector2i.ZERO), Vector2i.ZERO)
		assert_eq(path.get_cell_atlas_coords(Vector2i.RIGHT), Vector2i(1 + TilesetData.variant_index(Vector2i(33, 64), 4), 0))
		assert_eq(road.get_used_cells(), [Vector2i.ZERO])
		assert_eq(path.get_used_cells(), [Vector2i.RIGHT])
		assert_eq(view.tileset.atlas_path, TilesetData.DEFAULT_ATLAS if fallback else "res://assets/tiles/floor1_tiles.png")
		for layer: TileMapLayer in [road, path]:
			var atlas := layer.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
			assert_eq(atlas.texture.resource_path, "res://assets/tiles/routes.png")
			assert_eq(atlas.texture_region_size, Vector2i(64, 64))
			assert_eq(layer.scale, Vector2(0.5, 0.5))
		calls.clear()
		view.build(seam, func(cell: Vector2i) -> String:
			calls.append(cell)
			return "grass"
		)
		assert_eq(calls, ZoneView.ROAD_EDGE_DIRECTIONS)
		for index in range(ZoneView.ROAD_EDGE_DIRECTIONS.size()):
			var edge := view.road_edge_layers[index]
			assert_eq(edge.get_used_cells(), [Vector2i.ZERO])
			assert_eq(edge.get_cell_atlas_coords(Vector2i.ZERO), Vector2i(index, 0))
		view.tileset.terrain_sources.clear()
		view.tile_set = null
		view.build(zone)
		assert_eq(view.get_cell_atlas_coords(Vector2i.ZERO), Vector2i(3, 3))
		assert_eq(view.get_cell_atlas_coords(Vector2i.RIGHT), Vector2i(5, 1))
		assert_false(view.has_node("Terrain_road"))
		assert_false(view.has_node("Terrain_path"))


func test_path_shoulders_match_whole_and_split_zones() -> void:
	var data := {"legend": {
		"g": {"type": "grass", "walkable": true},
		"p": {"type": "path", "walkable": true},
		"r": {"type": "road", "walkable": true},
		"t": {"type": "town_floor", "walkable": true},
	}, "entry": [0, 0]}
	var whole := Zone.load_from_strings("gggg\ngppg\ngppg\ngrtg", data)
	var origin := Vector2i(190, 62)
	var chunks := {
		Vector2i(0, 0): ["gg\ngp", Vector2i(1, 1), 9],
		Vector2i(2, 0): ["gg\npg", Vector2i(0, 1), 3],
		Vector2i(0, 2): ["gp\ngr", Vector2i(1, 0), 8],
		Vector2i(2, 2): ["pg\ntg", Vector2i(0, 0), 2],
	}
	for fallback: bool in [false, true]:
		var full: ZoneView = autofree(ZoneView.new())
		if fallback:
			full.tileset = TilesetData.make_default()
		full.build(whole, Callable(), origin)
		assert_eq(full.path_shoulder_layer.get_used_cells().size(), 4)
		assert_lt(full.path_shoulder_layer.get_index(), full.decor_layer.get_index())
		var full_path := full.get_node("Terrain_path") as TileMapLayer
		var split: ZoneView = autofree(ZoneView.new())
		if fallback:
			split.tileset = TilesetData.make_default()
		for offset: Vector2i in chunks:
			var fixture: Array = chunks[offset]
			var piece := Zone.load_from_strings(fixture[0], data)
			var cell: Vector2i = fixture[1]
			var full_cell := offset + cell
			var variant := TilesetData.variant_index(origin + full_cell, 4)
			var shoulder_coord := Vector2i(int(fixture[2]) - 1, variant + 1)
			var neighbor_type := func(outside: Vector2i) -> String:
				return whole.tile_type(offset + outside)
			split.build(piece, neighbor_type, origin + offset)
			var shoulder := split.path_shoulder_layer
			var path := split.get_node("Terrain_path") as TileMapLayer
			assert_eq(path.get_cell_atlas_coords(cell), Vector2i(variant + 1, 0))
			assert_eq(path.get_cell_atlas_coords(cell), full_path.get_cell_atlas_coords(full_cell))
			assert_eq(shoulder.get_used_cells(), [cell])
			assert_eq(shoulder.get_cell_atlas_coords(cell), shoulder_coord)
			assert_eq(shoulder.get_cell_atlas_coords(cell), full.path_shoulder_layer.get_cell_atlas_coords(full_cell))
			assert_eq(shoulder.tile_set.tile_size, Vector2i(64, 64))
			assert_eq(shoulder.material, path.material)
			assert_eq(Vector2(offset * 32) + shoulder.transform * shoulder.map_to_local(cell),
				full.path_shoulder_layer.transform * full.path_shoulder_layer.map_to_local(full_cell))
		var isolated := Zone.load_from_strings("p", data)
		var calls: Array[Vector2i] = []
		split.build(isolated, func(outside: Vector2i) -> String:
			calls.append(outside)
			return "grass"
		)
		assert_eq(calls, ZoneView.ROAD_EDGE_DIRECTIONS)
		assert_eq(split.path_shoulder_layer.get_cell_atlas_coords(Vector2i.ZERO), Vector2i(14, 1))
		var without_grass := Zone.load_from_strings("pp\npp", data)
		split.build(without_grass)
		assert_null(split.path_shoulder_layer)
		assert_false(split.has_node("PathShoulders"))
		full.build(null)
		assert_false(full.has_node("PathShoulders"))


func test_camera_follow_centres_on_target() -> void:
	var registry := DataRegistry.new()
	registry.load_dir(DATA_DIR)

	var cam: GameCamera = autofree(GameCamera.new())
	cam.setup(registry)

	var target := Vector2(250.0, 180.0)
	cam.follow(target)

	assert_eq(cam.global_position, target, "Camera global_position should equal target")
	assert_eq(cam.position, target, "Camera position should equal target")

	# Follow a different point
	var target2 := Vector2(48.0, 48.0)
	cam.follow(target2)
	assert_eq(cam.global_position, target2)
	assert_eq(cam.position, target2)


func test_camera_loads_balance_configuration() -> void:
	var registry := DataRegistry.new()
	registry.load_dir(DATA_DIR)

	var cam: GameCamera = autofree(GameCamera.new())
	cam.setup(registry)

	# Balance has zoom: [1.0, 1.0] and offset: [0.0, 0.0]
	assert_eq(cam.zoom, Vector2(1.0, 1.0), "Camera zoom should match balance.json")
	assert_eq(cam.offset, Vector2(0.0, 0.0), "Camera offset should match balance.json")
	assert_eq(cam.follow_offset, Vector2(0.0, 0.0))


func test_main_view_clamp_frame_dt() -> void:
	# Large delta is capped to max_dt
	assert_eq(MainView.clamp_frame_dt(1.0, 0.1), 0.1)
	assert_eq(MainView.clamp_frame_dt(10.0, 0.1), 0.1)
	assert_eq(MainView.clamp_frame_dt(INF, 0.1), 0.1)

	# Small delta unchanged
	assert_eq(MainView.clamp_frame_dt(0.016, 0.1), 0.016)
	assert_eq(MainView.clamp_frame_dt(0.05, 0.1), 0.05)
	assert_eq(MainView.clamp_frame_dt(0.1, 0.1), 0.1)
	assert_eq(MainView.clamp_frame_dt(0.0, 0.1), 0.0)

	# Negative and NaN delta gives 0
	assert_eq(MainView.clamp_frame_dt(-0.016, 0.1), 0.0)
	assert_eq(MainView.clamp_frame_dt(-10.0, 0.1), 0.0)
	assert_eq(MainView.clamp_frame_dt(-INF, 0.1), 0.0)
	assert_eq(MainView.clamp_frame_dt(NAN, 0.1), 0.0)

	# Edge cases with invalid or non-positive max_dt
	assert_eq(MainView.clamp_frame_dt(0.016, 0.0), 0.0)
	assert_eq(MainView.clamp_frame_dt(0.016, -0.1), 0.0)
	assert_eq(MainView.clamp_frame_dt(0.016, NAN), 0.0)


func test_main_view_balance_configuration() -> void:
	var registry := DataRegistry.new()
	registry.load_dir(DATA_DIR)
	var max_dt: Variant = registry.get_balance("sim.max_frame_dt_s")
	assert_not_null(max_dt, "sim.max_frame_dt_s must be defined in balance.json")
	assert_gt(float(max_dt), 0.0, "sim.max_frame_dt_s must be positive")


func test_meadow_variants_follow_world_cells_across_chunk_layouts() -> void:
	var data := {"legend": {".": {"type": "grass", "walkable": true}}, "entry": [0, 0]}
	var full := Zone.load_from_strings("................", data)
	var slice := Zone.load_from_strings("........", data)
	var configured: ZoneView = autofree(ZoneView.new())
	var fallback: ZoneView = autofree(ZoneView.new())
	fallback.tileset = TilesetData.make_default()
	var origin := Vector2i(192, 80)
	configured.build(full, Callable(), origin)
	fallback.build(slice, Callable(), origin + Vector2i(8, 0))
	var meadow := configured.get_node("Terrain_grass") as TileMapLayer
	var other := fallback.get_node("Terrain_grass") as TileMapLayer
	var variants: Array[Vector2i] = configured.tileset.terrain_sources["grass"]["variants"]
	for x in range(8):
		var cell := Vector2i(x, 0)
		var expected := variants[TilesetData.variant_index(origin + cell + Vector2i(8, 0), variants.size())]
		assert_eq(meadow.get_cell_atlas_coords(cell + Vector2i(8, 0)), expected)
		assert_eq(other.get_cell_atlas_coords(cell), expected)

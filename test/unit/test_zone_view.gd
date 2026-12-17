extends GutTest


class CorruptAnimationZoneView extends ZoneView:
	var animation_texture: Texture2D

	func _load_atlas(path: String, source_px: int, coords: Array[Vector2i]) -> TileSetAtlasSource:
		if path == PROP_ANIMATION_PATH:
			return _make_atlas(animation_texture, source_px, coords)
		return super._load_atlas(path, source_px, coords)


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


func _ground_layers(view: ZoneView) -> Array[TileMapLayer]:
	var layers: Array[TileMapLayer] = [view]
	for child: Node in view.get_children():
		if child is TileMapLayer and (str(child.name).begins_with("Terrain") or child.name == "AtlasGround"):
			layers.append(child as TileMapLayer)
	return layers


func _assert_ground_cell(layers: Array[TileMapLayer], owner: TileMapLayer, t: Vector2i, coord: Vector2i, source_id: int = ZoneView.ATLAS_SOURCE_ID) -> void:
	assert_not_null(owner, "ground owner at %s" % str(t))
	for layer: TileMapLayer in layers:
		assert_eq(layer.get_cell_source_id(t), source_id if layer == owner else -1, "%s at %s" % [layer.name, t])
	if owner != null:
		assert_eq(owner.get_cell_atlas_coords(t), coord, "%s at %s" % [owner.name, t])


func test_build_from_zone_sets_expected_cells() -> void:
	var registry := DataRegistry.new()
	registry.load_dir(DATA_DIR)
	var zone := Zone.load_files(MAP_PATH, JSON_PATH)
	assert_true(zone.is_valid(), "Zone should be valid")

	var zv: ZoneView = autofree(ZoneView.new())
	zv.setup(registry)
	zv.build(zone)
	var layers := _ground_layers(zv)
	var expected_counts := {"wall": 41, "floor": 54, "grass": 1}
	var used_count := 0
	for layer: TileMapLayer in layers:
		used_count += layer.get_used_cells().size()
	assert_eq(used_count, zone.width * zone.height)
	assert_eq(layers.size(), expected_counts.size() + 1)
	assert_eq(zv.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
	assert_null(zv.material)
	for type_name: String in expected_counts:
		var layer := zv.get_node("Terrain_" + type_name) as TileMapLayer
		assert_eq(layer.get_used_cells().size(), expected_counts[type_name])
		assert_eq(layer.texture_filter, CanvasItem.TEXTURE_FILTER_PARENT_NODE)
		assert_not_null(layer.material)
		var atlas := layer.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
		assert_true(atlas.use_texture_padding)
		assert_eq(atlas.texture_region_size, Vector2i(64, 64))
		assert_eq(layer.scale, Vector2(0.5, 0.5))

	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var t := Vector2i(x, y)
			var type_name := zone.tile_type(t)
			assert_true(expected_counts.has(type_name), "Unexpected tile type %s at %s" % [type_name, t])
			var layer := zv.get_node("Terrain_" + type_name) as TileMapLayer
			var coords: Array[Vector2i] = zv.tileset.terrain_sources[type_name]["variants"]
			assert_true(coords.has(layer.get_cell_atlas_coords(t)), "Unlisted %s variant at %s" % [type_name, t])
			_assert_ground_cell(layers, layer, t, coords[TilesetData.variant_index(t, coords.size())])
			assert_eq(layer.transform * layer.map_to_local(t), zv.tile_to_world(t))
			assert_eq(zone.is_walkable(t), type_name != "wall")


func test_unknown_tile_type_gets_fallback_colour() -> void:
	var custom_map: String = "###\n#?#\n###"
	var custom_json: Dictionary = {
		"legend": {
			"#": {"type": "wall", "walkable": false},
			"?": {"type": "mystery_biome", "walkable": true}
		},
		"entry": [1, 1]
	}
	var zone := Zone.load_from_strings(custom_map, custom_json)
	assert_true(zone.is_valid())

	for fallback: bool in [false, true]:
		var zv: ZoneView = autofree(ZoneView.new())
		if fallback:
			zv.tileset = TilesetData.make_default()
		zv.build(zone)

		var cell := Vector2i(1, 1)
		var layer := zv.get_node("TerrainFallback") as TileMapLayer
		assert_eq(layer.get_used_cells(), [cell])
		_assert_ground_cell(_ground_layers(zv), layer, cell, Vector2i(3, 0))
		var atlas := layer.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
		assert_eq(atlas.texture.resource_path, "res://assets/tiles/stonework.png")
		assert_eq(layer.transform * layer.map_to_local(cell), Vector2(48, 48))
		assert_eq(zone.tile_type(cell), "mystery_biome")
		assert_true(zone.is_walkable(cell))
		zv.tileset.terrain_sources.erase(TilesetData.FALLBACK_TERRAIN)
		zv.tile_set = null
		zv.build(zone)
		assert_false(zv.has_node("TerrainFallback"))
		_assert_ground_cell(_ground_layers(zv), zv, cell, Vector2i(3, 0))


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
	for cell: Vector2i in [Vector2i(48, 33), Vector2i(56, 29), Vector2i(39, 33)]:
		var type_name := zone.tile_type(cell)
		var layer := zv.get_node("Terrain_" + type_name) as TileMapLayer
		var coords: Array[Vector2i] = zv.tileset.terrain_sources[type_name]["variants"]
		_assert_ground_cell(_ground_layers(zv), layer, cell, coords[TilesetData.variant_index(cell, coords.size())])
	var bones := Vector2i(42, 30)
	var props := zv.get_node("DecorLayer/LandmarkProps") as TileMapLayer
	assert_eq(zv.get_cell_source_id(bones), ZoneView.ARENA_SOURCE_ID)
	assert_eq(zv.get_cell_atlas_coords(bones), Vector2i.ZERO)
	assert_eq(zv.decor_layer.get_cell_source_id(bones), -1)
	assert_eq(props.get_cell_source_id(bones), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(props.get_cell_atlas_coords(bones), Vector2i(4, 2))
	assert_eq(props.get_parent(), zv.decor_layer)
	assert_true(props.show_behind_parent)
	assert_false(zv.decor_layer.show_behind_parent)
	assert_eq(props.map_to_local(bones) * props.scale, zv.tile_to_world(bones))
	zv.build(Zone.load_files(MAP_PATH, JSON_PATH))
	assert_eq(zv.get_cell_source_id(Vector2i(52, 33)), -1)
	assert_eq(props.get_cell_source_id(bones), -1)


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
	var layers := _ground_layers(a)
	assert_eq(layers.size(), _ground_layers(b).size())
	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var t := Vector2i(x, y)
			var owners := 0
			for layer: TileMapLayer in layers:
				var other: TileMapLayer = b if layer == a else b.get_node(NodePath(str(layer.name)))
				var source := layer.get_cell_source_id(t)
				var coord := layer.get_cell_atlas_coords(t)
				assert_eq(source, other.get_cell_source_id(t), str(t))
				assert_eq(coord, other.get_cell_atlas_coords(t), str(t))
				if source >= 0:
					owners += 1
					seen[[layer.name, source, coord]] = true
			assert_eq(owners, 1, "one ground cell at %s" % str(t))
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
	var architecture := zv.get_node("DecorLayer/Architecture") as TileMapLayer
	var props := zv.get_node("DecorLayer/LandmarkProps") as TileMapLayer
	assert_eq(props.get_parent(), zv.decor_layer)
	assert_true(props.show_behind_parent)
	var layer_name := func(layer: Node) -> StringName: return layer.name
	assert_eq(zv.decor_layer.get_children().map(layer_name),
		[&"ShopCueLayer", &"GenericShopCues", &"Architecture", &"LandmarkProps", &"Foliage"])
	assert_eq(props.scale, Vector2(0.5, 0.5))
	var atlas := props.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
	assert_eq(atlas.texture.resource_path, "res://assets/tiles/landmark_props.png")
	assert_eq(atlas.texture_region_size, Vector2i(64, 64))
	assert_true(atlas.use_texture_padding)
	var decor_tiles := 0
	var ids: Dictionary = {}
	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var t := Vector2i(x, y)
			var decor_id := zone.decor_at(t)
			if decor_id.is_empty():
				assert_eq(zv.decor_layer.get_cell_source_id(t), -1, "no decor expected at %s" % str(t))
				assert_eq(foliage.get_cell_source_id(t), -1, "no foliage expected at %s" % str(t))
				assert_eq(props.get_cell_source_id(t), -1, "no prop expected at %s" % str(t))
				continue
			decor_tiles += 1
			ids[decor_id] = true
			if ZoneView.FOLIAGE_COORDS.has(decor_id):
				assert_eq(foliage.get_cell_source_id(t), ZoneView.FOLIAGE_SOURCE_ID)
				var expected: Vector2i = ZoneView.FOLIAGE_COORDS[decor_id]
				assert_eq(foliage.get_cell_atlas_coords(t), expected)
			elif ZoneView.is_architecture_decor(decor_id):
				assert_eq(architecture.get_cell_source_id(t), ZoneView.ATLAS_SOURCE_ID)
				assert_eq(architecture.get_cell_atlas_coords(t), zv.tileset.decor_coords(decor_id))
			else:
				assert_eq(props.get_cell_source_id(t), ZoneView.ATLAS_SOURCE_ID)
				var coord := Vector2i(6, 4) + t - Vector2i(8, 7) if decor_id == "fountain" else zv.tileset.decor_coords(decor_id)
				assert_eq(props.get_cell_atlas_coords(t), coord, "decor %s at %s" % [decor_id, str(t)])
				assert_eq(zv.decor_layer.get_cell_source_id(t), -1)
	assert_eq(zv.decor_layer.get_used_cells().size() + foliage.get_used_cells().size() + architecture.get_used_cells().size() + props.get_used_cells().size(), decor_tiles)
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
	var props := zv.get_node("DecorLayer/LandmarkProps") as TileMapLayer
	_assert_rebuild_decor_cells(props, {Vector2i(1, 1): Vector2i(4, 2)}, ZoneView.ATLAS_SOURCE_ID)
	assert_eq(zv.decor_layer.get_cell_source_id(Vector2i(1, 1)), -1)
	assert_eq(zv.decor_layer.get_cell_source_id(Vector2i(2, 1)), -1, "unknown decor id draws nothing")
	assert_eq((zv.get_node("Terrain_floor") as TileMapLayer).get_cell_source_id(Vector2i(2, 1)), ZoneView.ATLAS_SOURCE_ID, "ground still drawn under unknown decor")
	# Decor never changes logic: both tiles stay walkable as the legend says.
	assert_true(zone.is_walkable(Vector2i(1, 1)))
	assert_true(zone.is_walkable(Vector2i(2, 1)))


func test_default_tileset_without_decor_draws_no_decor() -> void:
	var zone := _floor1_zone()
	var zv: ZoneView = autofree(ZoneView.new())
	zv.load_tileset("user://does_not_exist_tileset.json")
	zv.build(zone)
	assert_eq(zv.decor_layer.get_used_cells().size(), 0)
	var layers := _ground_layers(zv)
	var covered: Dictionary = {}
	for layer: TileMapLayer in layers:
		for cell: Vector2i in layer.get_used_cells():
			assert_true(zone.is_in_bounds(cell), str(cell))
			assert_false(covered.has(cell), "one ground owner at %s" % str(cell))
			covered[cell] = true
	assert_eq(covered.size(), zone.width * zone.height, "ground fully drawn")


func test_rebuild_clears_old_decor() -> void:
	var zv: ZoneView = autofree(ZoneView.new())
	var large := _floor1_zone()
	zv.build(large)
	var meadow := zv.get_node("Terrain_grass") as TileMapLayer
	var decor := zv.decor_layer
	var foliage := decor.get_node("Foliage") as TileMapLayer
	var architecture := decor.get_node("Architecture") as TileMapLayer
	var generic := decor.get_node("GenericShopCues") as TileMapLayer
	var props := decor.get_node("LandmarkProps") as TileMapLayer
	var professions := zv.shop_cue_layer
	assert_eq(decor.get_used_cells().size(), 0)
	assert_eq(props.get_used_cells().size(), 37)
	assert_eq(architecture.get_used_cells().size(), 44)
	assert_gt(foliage.get_used_cells().size(), 0)
	_assert_rebuild_decor(large, zv, decor, architecture, foliage)
	var small: Zone = Zone.load_files(MAP_PATH, JSON_PATH)
	var base_only := Zone.load_from_strings("b", {
		"legend": {"b": {"type": "grass", "walkable": true, "decor": "bones"}},
		"entry": [0, 0],
	})
	var storefront := Zone.load_from_strings("pas.", {
		"legend": {
			"p": {"type": "grass", "walkable": false, "decor": "shop_parapet_l"},
			"a": {"type": "grass", "walkable": false, "decor": "shop_awning_m"},
			"s": {"type": "grass", "walkable": false, "decor": "shop_wall_smith"},
			".": {"type": "grass", "walkable": true},
		},
		"entry": [3, 0],
	})
	for zone: Zone in [small, base_only]:
		assert_true(zone.is_valid())
		if zone == base_only:
			zv.build(storefront)
			_assert_rebuild_decor_cells(generic, {
				Vector2i.ZERO: Vector2i.ZERO, Vector2i.RIGHT: Vector2i.RIGHT,
			}, ZoneView.SHOP_CUE_SOURCE_ID)
			_assert_rebuild_decor_cells(professions, {Vector2i(2, 0): Vector2i.ZERO}, ZoneView.SMITH_CUE_SOURCE_ID)
		zv.build(zone)
		assert_eq(zv.decor_layer, decor)
		assert_eq(decor.get_node("Foliage"), foliage)
		assert_eq(decor.get_node("Architecture"), architecture)
		assert_eq(decor.get_node("GenericShopCues"), generic)
		assert_eq(decor.get_node("LandmarkProps"), props)
		assert_eq(zv.shop_cue_layer, professions)
		assert_true(architecture.get_used_cells().is_empty())
		var expected_children := 4 if zone == small else 2
		assert_eq(zv.get_child_count(), expected_children, "only current ground layers and decor remain")
		assert_eq(zv.get_node("Terrain_grass"), meadow)
		assert_eq(meadow.get_used_cells().size(), 1)
		_assert_rebuild_decor(zone, zv, decor, architecture, foliage)


func _assert_rebuild_decor(zone: Zone, view: ZoneView, decor: TileMapLayer, architecture: TileMapLayer, foliage: TileMapLayer) -> void:
	var foliage_coords := {"tree": Vector2i(0, 0), "grass_tuft": Vector2i(1, 0), "rock": Vector2i(2, 0)}
	var expected_props: Dictionary = {}
	var expected_architecture: Dictionary = {}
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
			elif id == "house" or id.begins_with("house_") or id.begins_with("shop_"):
				expected_architecture[cell] = view.tileset.decor_coords(id)
			else:
				var coord := Vector2i(6, 4) + cell - Vector2i(8, 7) if id == "fountain" else view.tileset.decor_coords(id)
				expected_props[cell] = coord
	var props := decor.get_node("LandmarkProps") as TileMapLayer
	_assert_rebuild_decor_cells(decor, {}, ZoneView.ATLAS_SOURCE_ID)
	_assert_rebuild_decor_cells(props, expected_props, ZoneView.ATLAS_SOURCE_ID)
	_assert_rebuild_decor_cells(architecture, expected_architecture, ZoneView.ATLAS_SOURCE_ID)
	_assert_rebuild_decor_cells(foliage, expected_foliage, ZoneView.FOLIAGE_SOURCE_ID)
	assert_eq(decor.get_used_cells().size() + architecture.get_used_cells().size() + foliage.get_used_cells().size() + props.get_used_cells().size(), expected_total)
	assert_true((decor.get_node("GenericShopCues") as TileMapLayer).get_used_cells().is_empty())
	assert_true(view.shop_cue_layer.get_used_cells().is_empty())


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


func test_stonework_variants_and_aliases_keep_world_alignment() -> void:
	var legend := {
		"#": {"type": "wall", "walkable": false},
		"f": {"type": "floor", "walkable": true},
		"t": {"type": "town_floor", "walkable": true},
		"h": {"type": "hub_floor", "walkable": true},
		"c": {"type": "court_floor", "walkable": true},
		"r": {"type": "road", "walkable": true},
	}
	var whole := Zone.load_from_strings("f#f#\nttth\ncrch", {"legend": legend, "entry": [0, 0]})
	var split := Zone.load_from_strings("f#\nth\nch", {"legend": legend, "entry": [0, 0]})
	assert_true(whole.is_valid())
	assert_true(split.is_valid())
	for fallback: bool in [false, true]:
		var full_view: ZoneView = autofree(ZoneView.new())
		var split_view: ZoneView = autofree(ZoneView.new())
		if fallback:
			full_view.tileset = TilesetData.make_default()
			split_view.tileset = TilesetData.make_default()
		var origin := Vector2i(30, 62)
		full_view.build(whole, Callable(), origin)
		split_view.build(split, Callable(), origin + Vector2i(2, 0))
		var full_layers := _ground_layers(full_view)
		var split_layers := _ground_layers(split_view)
		for y in range(whole.height):
			for x in range(whole.width):
				var cell := Vector2i(x, y)
				var type_name := whole.tile_type(cell)
				var layer := full_view.get_node("Terrain_" + type_name) as TileMapLayer
				var coords: Array[Vector2i] = full_view.tileset.terrain_sources[type_name]["variants"]
				var coord := coords[TilesetData.variant_index(origin + cell, coords.size())]
				_assert_ground_cell(full_layers, layer, cell, coord)
				assert_eq(whole.is_walkable(cell), type_name != "wall")
				if x >= 2:
					var local := Vector2i(x - 2, y)
					var other := split_view.get_node("Terrain_" + type_name) as TileMapLayer
					_assert_ground_cell(split_layers, other, local, coord)
					assert_eq(split.is_walkable(local), whole.is_walkable(cell))
					assert_eq(other.transform * other.map_to_local(local) + Vector2(64, 0), full_view.tile_to_world(cell))
		assert_eq(full_view.tileset.coords_for("road", Vector2i.ZERO), Vector2i(3, 3))
		assert_eq(full_view.tileset.coords_for("court_floor", Vector2i.ZERO), Vector2i(3, 3))
		var court := full_view.get_node("Terrain_court_floor") as TileMapLayer
		var road := full_view.get_node("Terrain_road") as TileMapLayer
		assert_eq(court.get_cell_atlas_coords(Vector2i(0, 2)), Vector2i(5, 1))
		assert_eq(road.get_cell_atlas_coords(Vector2i(1, 2)), Vector2i.ZERO)


func test_wayfinding_and_profession_layers_rebuild_in_both_atlas_modes() -> void:
	var markers := Zone.load_from_strings("nfs", {"legend": {
		"n": {"type": "grass", "walkable": true, "decor": "ruin_way_north"},
		"f": {"type": "grass", "walkable": true, "decor": "eastern_fork"},
		"s": {"type": "grass", "walkable": true, "decor": "ruin_way_south"},
	}, "entry": [0, 0]})
	var shop := Zone.load_from_strings("s", {"legend": {
		"s": {"type": "grass", "walkable": true, "decor": "workshop_exit"},
	}, "entry": [0, 0]})
	var empty := Zone.load_from_strings(".", {"legend": {
		".": {"type": "grass", "walkable": true},
	}, "entry": [0, 0]})
	var main: MainView = autofree(load("res://scenes/main.tscn").instantiate())
	main._ensure_chunks_root()
	assert_lt(main.get_node("Chunks").get_index(), main.get_node("Entities").get_index())
	assert_eq((main.get_node("Chunks") as CanvasItem).z_index, 0)
	assert_eq((main.get_node("Entities") as CanvasItem).z_index, 0)
	for fallback: bool in [false, true]:
		var view: ZoneView = autofree(ZoneView.new())
		if fallback:
			view.tileset = TilesetData.make_default()
		view.build(markers)
		var source := view.tile_set.get_source(ZoneView.RUIN_WAYFINDING_SOURCE_ID) as TileSetAtlasSource
		var visual := view.decor_layer.get_node("Foliage") as TileMapLayer
		var visual_source := visual.tile_set.get_source(ZoneView.RUIN_WAYFINDING_SOURCE_ID) as TileSetAtlasSource
		assert_eq(source.texture_region_size, Vector2i(64, 64))
		assert_eq(source.texture.get_size(), Vector2(192, 64))
		assert_eq(visual.scale, Vector2(0.5, 0.5))
		assert_eq(visual.get_used_cells().size(), 3)
		for x in range(3):
			var tile := Vector2i(x, 0)
			var coord := Vector2i([0, 2, 1][x], 0)
			assert_eq(view.decor_layer.get_cell_source_id(tile), ZoneView.RUIN_WAYFINDING_SOURCE_ID)
			assert_eq(view.decor_layer.get_cell_atlas_coords(tile), coord)
			assert_eq(visual.get_cell_atlas_coords(tile), coord)
			assert_eq(source.get_tile_data(coord, 0).modulate.a, 0.0)
			assert_eq(visual_source.get_tile_data(coord, 0).modulate.a, 1.0)
		var label := view.fork_labels[0]
		assert_eq(label.mouse_filter, Control.MOUSE_FILTER_IGNORE)
		var sign_origin := Vector2(view.tile_px, 0)
		var label_rect := Rect2(label.position, label.get_combined_minimum_size())
		assert_eq(label.position.y, sign_origin.y + 36.0)
		assert_lte(label.position.x, sign_origin.x - 34.0)
		assert_gte(label_rect.end.x, sign_origin.x)
		assert_lte(label_rect.end.x, sign_origin.x + 6.0)
		assert_eq(label.z_index, 0)
		assert_eq(view.z_index, 0)
		assert_eq(view.decor_layer.z_index, 0)
		for row in [-2, 0]:
			for x in range(-4, 5):
				var feet := Vector2((1.0 + float(x) * 0.5) * view.tile_px, (float(row) + 0.5) * view.tile_px)
				var hero_rect := Rect2(feet + Vector2(-40, -75), Vector2(80, 80))
				assert_false(label_rect.intersects(hero_rect), "row %d, step %d" % [row, x])
		for step in range(13):
			var feet := sign_origin + Vector2(48, 16 + step * 16)
			var hero_rect := Rect2(feet + Vector2(-40, -75), Vector2(80, 80))
			assert_false(label_rect.intersects(hero_rect), "southbound step %d" % step)
		view.build(shop)
		assert_false(is_instance_valid(label))
		assert_true(view.fork_labels.is_empty())
		assert_true(visual.get_used_cells().is_empty())
		assert_eq(view.profession_sign_layer.get_cell_source_id(Vector2i.ZERO), ZoneView.SMITH_CUE_SOURCE_ID)
		view.build(empty)
		assert_true(visual.get_used_cells().is_empty())
		assert_null(view.profession_sign_layer.get_parent())
		assert_null(view.decor_layer.get_node_or_null("EasternForkLabel"))
		view.build(markers)
		assert_eq(view.fork_labels.size(), 1)
		assert_eq(visual.get_used_cells().size(), 3)
		view.build(null)
		assert_true(view.fork_labels.is_empty())
		assert_true(visual.get_used_cells().is_empty())


func test_arena_source_geometry_and_rebuild_in_both_atlas_modes() -> void:
	var zone := _floor1_zone()
	var bounds := Rect2i(40, 29, 17, 9)
	for path: String in ["res://assets/tiles/floor1_tiles.png", TilesetData.DEFAULT_ATLAS]:
		var view: ZoneView = autofree(ZoneView.new())
		view.load_tileset().atlas_path = path
		for iteration in range(2):
			view.build(zone)
			assert_eq(view._arena_bounds(zone), bounds)
			var visual := view.arena_layer
			assert_not_null(visual)
			var source := visual.tile_set.get_source(ZoneView.ARENA_SOURCE_ID) as TileSetAtlasSource
			var marker := view.tile_set.get_source(ZoneView.ARENA_SOURCE_ID) as TileSetAtlasSource
			assert_eq(source.texture_region_size, Vector2i(64, 64))
			assert_eq(source.texture.get_size(), Vector2(256, 64))
			assert_eq(visual.scale, Vector2(0.5, 0.5))
			assert_eq(visual.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)
			assert_lt(visual.get_index(), view.decor_layer.get_index())
			for x in range(4):
				var coord := Vector2i(x, 0)
				assert_true(source.has_tile(coord))
				assert_eq(source.get_tile_data(coord, 0).modulate.a, 1.0)
				assert_eq(marker.get_tile_data(coord, 0).modulate.a, 0.0)
			var expected_count := 0
			for y in range(zone.height):
				for x in range(zone.width):
					var cell := Vector2i(x, y)
					var expected := bounds.has_point(cell) and zone.is_walkable(cell)
					assert_eq(visual.get_cell_source_id(cell), ZoneView.ARENA_SOURCE_ID if expected else -1, str(cell))
					if expected:
						expected_count += 1
						var horizontal := y == 29 or y == 37
						var vertical := x == 40 or x == 56
						var index := 0
						if horizontal and vertical:
							index = 3
						elif horizontal:
							index = 1
						elif vertical:
							index = 2
						assert_eq(visual.get_cell_atlas_coords(cell), Vector2i(index, 0), str(cell))
						assert_eq(view.get_cell_atlas_coords(cell), Vector2i(index, 0), str(cell))
						assert_eq(visual.map_to_local(cell) * visual.scale, view.tile_to_world(cell), str(cell))
						for layer: TileMapLayer in _ground_layers(view):
							if layer != view:
								assert_eq(layer.get_cell_source_id(cell), -1, str(cell))
			assert_eq(visual.get_used_cells().size(), expected_count)
		view.build(Zone.load_files(MAP_PATH, JSON_PATH))
		assert_null(view.arena_layer)
		view.build(null)
		assert_null(view.arena_layer)


func test_arena_corners_and_nonwalkable_interruptions() -> void:
	var zone := Zone.load_from_strings(".....\n..#..\n.....\n.....\n.....\n", {
		"legend": {".": {"type": "floor", "walkable": true}, "#": {"type": "wall", "walkable": false}},
		"entry": [0, 0],
		"spawns": [{"id": "boss", "enemy": "thornback_warden", "tile": [1, 1], "boss": true, "arena_visual_bounds": [0, 1, 5, 3]}],
	})
	assert_true(zone.is_valid(), str(zone.errors))
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	for cell: Vector2i in [Vector2i(0, 1), Vector2i(4, 1), Vector2i(0, 3), Vector2i(4, 3)]:
		assert_eq(view.arena_layer.get_cell_atlas_coords(cell), Vector2i(3, 0))
	assert_eq(view.arena_layer.get_cell_source_id(Vector2i(2, 1)), -1)
	assert_eq(view.arena_layer.get_used_cells().size(), 14)


func test_prop_animation_phase_and_static_fallback() -> void:
	var zone := Zone.load_from_strings("ff.t\nff..", {
		"legend": {
			"f": {"type": "floor", "walkable": false, "decor": "fountain"},
			"t": {"type": "floor", "walkable": false, "decor": "torch"},
			".": {"type": "floor", "walkable": true},
		},
		"entry": [2, 1],
	})
	for fallback: bool in [false, true]:
		var view: ZoneView = autofree(ZoneView.new())
		if fallback:
			view.tileset = TilesetData.load_file(TilesetData.DEFAULT_PATH)
			view.tileset.atlas_path = TilesetData.DEFAULT_ATLAS
		view.build(zone, Callable(), Vector2i(32, 64))
		var props := view.get_node("DecorLayer/LandmarkProps") as TileMapLayer
		assert_eq(view._animated_props.size(), 5)
		for tick in range(3):
			view._update_prop_animation(tick)
			var first := props.get_cell_atlas_coords(Vector2i.ZERO)
			assert_eq(props.get_cell_atlas_coords(Vector2i(1, 0)), first + Vector2i.RIGHT)
			assert_eq(props.get_cell_atlas_coords(Vector2i(0, 1)), first + Vector2i.DOWN)
			assert_eq(props.get_cell_atlas_coords(Vector2i(1, 1)), first + Vector2i.ONE)
			assert_eq(props.get_cell_source_id(Vector2i(3, 0)), ZoneView.PROP_ANIMATION_SOURCE_ID)
		view._update_prop_animation(1)
		var expected := props.get_cell_atlas_coords(Vector2i.ZERO)
		view.build(zone, Callable(), Vector2i(32, 64))
		view._update_prop_animation(1)
		assert_eq(props.get_cell_atlas_coords(Vector2i.ZERO), expected)
		view.build(null)
		assert_eq(view._animated_props.size(), 0)
		assert_eq(props.get_used_cells().size(), 0)
		for path: String in ["res://missing_prop_animation.png", ZoneView.PROP_TEXTURE_PATH]:
			var static_view: ZoneView = autofree(ZoneView.new())
			static_view.prop_animation_path = path
			if fallback:
				static_view.tileset = TilesetData.load_file(TilesetData.DEFAULT_PATH)
				static_view.tileset.atlas_path = TilesetData.DEFAULT_ATLAS
			static_view.build(zone)
			var static_props := static_view.get_node("DecorLayer/LandmarkProps") as TileMapLayer
			assert_eq(static_view._animated_props.size(), 0)
			assert_eq(static_props.get_cell_source_id(Vector2i.ZERO), ZoneView.ATLAS_SOURCE_ID)
			assert_eq(static_props.get_cell_atlas_coords(Vector2i.ZERO), Vector2i(6, 4))


func test_empty_animation_cells_use_visible_static_props() -> void:
	var zone := Zone.load_from_strings("ff.t.f\nff....", {
		"legend": {
			"f": {"type": "floor", "walkable": false, "decor": "fountain"},
			"t": {"type": "floor", "walkable": false, "decor": "torch"},
			".": {"type": "floor", "walkable": true},
		},
		"entry": [2, 1],
	})
	var texture := load(ZoneView.PROP_ANIMATION_PATH) as Texture2D
	for fallback: bool in [false, true]:
		for y in range(3):
			for x in range(6):
				var image := texture.get_image()
				image.fill_rect(Rect2i(x * 64, y * 64, 64, 64), Color.TRANSPARENT)
				var view := CorruptAnimationZoneView.new()
				view.animation_texture = ImageTexture.create_from_image(image)
				if fallback:
					view.tileset = TilesetData.load_file(TilesetData.DEFAULT_PATH)
					view.tileset.atlas_path = TilesetData.DEFAULT_ATLAS
				view.build(zone)
				var props := view.get_node("DecorLayer/LandmarkProps") as TileMapLayer
				var context := "atlas fallback %s, empty cell (%d, %d)" % [fallback, x, y]
				assert_eq(view._animated_props.size(), 0, context)
				assert_false(props.tile_set.has_source(ZoneView.PROP_ANIMATION_SOURCE_ID), context)
				var source := props.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
				var static_image := source.texture.get_image()
				for cell: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE, Vector2i(3, 0), Vector2i(5, 0)]:
					var coord := props.get_cell_atlas_coords(cell)
					assert_eq(props.get_cell_source_id(cell), ZoneView.ATLAS_SOURCE_ID, context)
					var expected := Vector2i(6, 4) + cell
					if cell.x == 3:
						expected = ZoneView.PROP_COORDS["torch"]
					elif cell.x == 5:
						expected = ZoneView.PROP_COORDS["fountain"]
					assert_eq(coord, expected, context)
					assert_ne(static_image.get_region(Rect2i(coord * 64, Vector2i(64, 64))).get_used_rect().size, Vector2i.ZERO, context)
				view.free()

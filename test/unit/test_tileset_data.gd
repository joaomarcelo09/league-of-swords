extends GutTest
## JGT-75: tileset atlas/coords/fallback/variants come from data/tilesets/*.json.

const MAP_PATH: String = "res://data/zones/floor1/test_small.map"
const JSON_PATH: String = "res://data/zones/floor1/test_small.json"
const ARENA_MAP_PATH: String = "res://data/zones/floor1/test_arena.map"
const ARENA_JSON_PATH: String = "res://data/zones/floor1/test_arena.json"
const TMP_PATH: String = "user://test_tileset_data_tmp.json"


func after_each() -> void:
	if FileAccess.file_exists(TMP_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TMP_PATH))


func _write_tmp(text: String) -> void:
	var f := FileAccess.open(TMP_PATH, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _base_dict() -> Dictionary:
	return {
		"atlas": "res://assets/tiles/world_tiles.png",
		"tile_px": 32,
		"tiles": {"wall": [0, 0], "floor": [1, 0], "grass": [2, 0]},
		"fallback": [3, 0],
	}


func _mixed_zone() -> Zone:
	var custom_map: String = "#####\n#..?#\n#.,.#\n#####"
	var custom_json: Dictionary = {
		"legend": {
			"#": {"type": "wall", "walkable": false},
			".": {"type": "floor", "walkable": true},
			",": {"type": "grass", "walkable": true},
			"?": {"type": "mystery_biome", "walkable": true},
		},
		"entry": [1, 1],
	}
	return Zone.load_from_strings(custom_map, custom_json)


func test_default_json_matches_original_coords() -> void:
	var ts := TilesetData.load_file(TilesetData.DEFAULT_PATH)
	assert_false(ts.is_default, "floor1.json should load (not the built-in default)")
	assert_eq(ts.atlas_path, "res://assets/tiles/floor1_tiles.png")
	assert_eq(ts.tile_px, 32)
	assert_eq(ts.source_tile_px, 32)
	assert_eq(ts.terrain_sources["grass"]["source_tile_px"], 64)
	# Base coords of the original 4 tiles stay put (JGT-80 only adds variants/decor).
	assert_eq(ts.tiles["wall"], Vector2i(0, 0))
	assert_eq(ts.tiles["floor"], Vector2i(1, 0))
	assert_eq(ts.tiles["grass"], Vector2i(2, 0))
	assert_eq(ts.fallback, Vector2i(3, 0))
	assert_eq(ts.coords_for("unknown", Vector2i(1, 1)), Vector2i(3, 0))
	# Every variant list still contains the original base tile.
	for type_name: String in ["wall", "floor", "grass"]:
		assert_true((ts.variants[type_name] as Array).has(ts.tiles[type_name]), "%s variants keep base" % type_name)


func test_default_tileset_renders_test_arena_as_before() -> void:
	var zone: Zone = Zone.load_files(ARENA_MAP_PATH, ARENA_JSON_PATH)
	assert_true(zone.is_valid())
	var zv: ZoneView = autofree(ZoneView.new())
	zv.build(zone)
	var ts: TilesetData = zv.tileset
	var meadow := zv.get_node("Terrain_grass") as TileMapLayer
	assert_eq(zv.get_used_cells().size() + meadow.get_used_cells().size(), zone.width * zone.height)
	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var t := Vector2i(x, y)
			var type_name := zone.tile_type(t)
			if type_name == "grass":
				var coords: Array[Vector2i] = ts.terrain_sources["grass"]["variants"]
				assert_eq(meadow.get_cell_atlas_coords(t), coords[TilesetData.variant_index(t, coords.size())])
				assert_eq(meadow.get_cell_source_id(t), ZoneView.ATLAS_SOURCE_ID)
				assert_eq(zv.get_cell_source_id(t), -1)
				continue
			var allowed: Array = ts.variants.get(type_name, [ts.tiles.get(type_name, ts.fallback)])
			assert_true(allowed.has(zv.get_cell_atlas_coords(t)), "cell %s" % str(t))
			assert_eq(zv.get_cell_atlas_coords(t), ts.coords_for(type_name, t))
			assert_eq(zv.get_cell_source_id(t), ZoneView.ATLAS_SOURCE_ID)
			assert_eq(meadow.get_cell_source_id(t), -1)
	var src := zv.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
	assert_eq(src.get_tiles_count(), ts.all_coords().size(), "one atlas tile per referenced coord")


func test_changed_coord_in_user_json_changes_cell() -> void:
	var d := _base_dict()
	d["tiles"]["wall"] = [3, 0]
	_write_tmp(JSON.stringify(d))

	var zone: Zone = Zone.load_files(MAP_PATH, JSON_PATH)
	var zv: ZoneView = autofree(ZoneView.new())
	zv.load_tileset(TMP_PATH)
	zv.build(zone)
	assert_eq(zv.get_cell_atlas_coords(Vector2i(0, 0)), Vector2i(3, 0), "wall now uses [3,0]")


func test_load_tileset_after_build_rebuilds_tiles() -> void:
	var zone: Zone = Zone.load_files(MAP_PATH, JSON_PATH)
	var zv: ZoneView = autofree(ZoneView.new())
	zv.build(zone)
	assert_eq(zv.get_cell_atlas_coords(Vector2i(0, 0)), zv.tileset.coords_for("wall", Vector2i(0, 0)))

	var d := _base_dict()
	d["tiles"]["wall"] = [2, 0]
	_write_tmp(JSON.stringify(d))
	zv.load_tileset(TMP_PATH)
	zv.build(zone)
	assert_eq(zv.get_cell_atlas_coords(Vector2i(0, 0)), Vector2i(2, 0))


func test_tiles_created_for_every_referenced_coord() -> void:
	var d := _base_dict()
	d["tiles"] = {"wall": [0, 0], "floor": [1, 0]}
	d["fallback"] = [1, 0]
	d["variants"] = {"wall": [[0, 0], [1, 0], [0, 0]]}
	d["decor"] = {"torch": [1, 0]}
	_write_tmp(JSON.stringify(d))
	var zv: ZoneView = autofree(ZoneView.new())
	zv.load_tileset(TMP_PATH)
	zv.build(_mixed_zone())
	var src := zv.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
	assert_eq(src.get_tiles_count(), 2)
	assert_true(src.has_tile(Vector2i(0, 0)))
	assert_true(src.has_tile(Vector2i(1, 0)))


func test_unknown_type_gets_json_fallback() -> void:
	var d := _base_dict()
	d["fallback"] = [2, 0]
	_write_tmp(JSON.stringify(d))
	var zv: ZoneView = autofree(ZoneView.new())
	zv.load_tileset(TMP_PATH)
	zv.build(_mixed_zone())
	assert_eq(zv.get_cell_atlas_coords(Vector2i(3, 1)), Vector2i(2, 0), "mystery_biome -> fallback")
	assert_eq(zv.get_cell_source_id(Vector2i(3, 1)), ZoneView.ATLAS_SOURCE_ID)
	assert_false(zv.has_node("Terrain_grass"))


func test_variants_pick_deterministically_from_listed_coords() -> void:
	var d := _base_dict()
	var listed: Array[Vector2i] = [Vector2i(1, 0), Vector2i(3, 0)]
	d["variants"] = {"wall": [[1, 0], [3, 0]]}
	_write_tmp(JSON.stringify(d))

	var zone: Zone = Zone.load_files(MAP_PATH, JSON_PATH)
	var zv1: ZoneView = autofree(ZoneView.new())
	zv1.load_tileset(TMP_PATH)
	zv1.build(zone)
	var zv2: ZoneView = autofree(ZoneView.new())
	zv2.load_tileset(TMP_PATH)
	zv2.build(zone)

	var seen: Dictionary = {}
	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var t := Vector2i(x, y)
			var c1: Vector2i = zv1.get_cell_atlas_coords(t)
			assert_eq(c1, zv2.get_cell_atlas_coords(t), "same pick across builds at %s" % str(t))
			match zone.tile_type(t):
				"wall":
					assert_true(listed.has(c1), "wall variant %s must be listed" % str(c1))
					seen[c1] = true
				"floor":
					assert_eq(c1, Vector2i(1, 0), "types without variants keep their coord")
	assert_eq(seen.size(), 2, "walls should use both listed variants")


func test_variant_index_is_stable_and_in_range() -> void:
	for y: int in range(-5, 6):
		for x: int in range(-5, 6):
			var i := TilesetData.variant_index(Vector2i(x, y), 3)
			assert_between(i, 0, 2)
			assert_eq(i, TilesetData.variant_index(Vector2i(x, y), 3))
	assert_eq(TilesetData.variant_index(Vector2i(7, 7), 1), 0)
	assert_eq(TilesetData.variant_index(Vector2i(7, 7), 0), 0)


func test_missing_file_falls_back_to_default() -> void:
	var ts := TilesetData.load_file("user://does_not_exist_tileset.json")
	assert_true(ts.is_default)
	assert_eq(ts.atlas_path, TilesetData.DEFAULT_ATLAS)
	var zv: ZoneView = autofree(ZoneView.new())
	zv.load_tileset("user://does_not_exist_tileset.json")
	zv.build(_mixed_zone())
	assert_eq(zv.get_cell_atlas_coords(Vector2i(0, 0)), Vector2i(0, 0))
	assert_eq(zv.get_cell_atlas_coords(Vector2i(1, 1)), Vector2i(1, 0))
	var meadow := zv.get_node("Terrain_grass") as TileMapLayer
	var coords: Array[Vector2i] = ts.terrain_sources["grass"]["variants"]
	assert_eq(meadow.get_cell_source_id(Vector2i(2, 2)), ZoneView.ATLAS_SOURCE_ID)
	assert_eq(meadow.get_cell_atlas_coords(Vector2i(2, 2)), coords[TilesetData.variant_index(Vector2i(2, 2), coords.size())])
	assert_eq(meadow.get_used_cells().size(), 1)
	assert_eq(zv.get_cell_source_id(Vector2i(2, 2)), -1)
	assert_eq(zv.get_cell_atlas_coords(Vector2i(3, 1)), Vector2i(3, 0))


func test_invalid_json_falls_back_to_default() -> void:
	_write_tmp("{ not valid json")
	var ts := TilesetData.load_file(TMP_PATH)
	assert_true(ts.is_default)
	assert_eq(ts.coords_for("wall", Vector2i.ZERO), Vector2i(0, 0))
	assert_eq(ts.coords_for("nope", Vector2i.ZERO), Vector2i(3, 0))


func test_invalid_fields_fall_back_to_default() -> void:
	var bad_cases: Array = [
		{"tile_px": 32, "tiles": {}, "fallback": [3, 0]},
		{"atlas": "res://x.png", "tile_px": 0, "tiles": {}, "fallback": [3, 0]},
		{"atlas": "res://x.png", "tile_px": 32, "tiles": {"wall": "oops"}, "fallback": [3, 0]},
		{"atlas": "res://x.png", "tile_px": 32, "tiles": {}, "fallback": [3]},
		{"atlas": "res://x.png", "tile_px": 32, "tiles": {}, "fallback": [3, 0], "variants": {"wall": [[1]]}},
		{"atlas": "res://x.png", "tile_px": 32, "tiles": {}, "fallback": [3, 0], "decor": {"torch": [1]}},
		{"atlas": "res://x.png", "tile_px": 32, "tiles": {}, "fallback": [3, 0], "decor": [[1, 0]]},
	]
	for d: Dictionary in bad_cases:
		_write_tmp(JSON.stringify(d))
		assert_true(TilesetData.load_file(TMP_PATH).is_default, "should reject %s" % JSON.stringify(d))


func test_missing_atlas_texture_uses_grey_image() -> void:
	var d := _base_dict()
	d["atlas"] = "res://assets/tiles/does_not_exist.png"
	_write_tmp(JSON.stringify(d))
	var zv: ZoneView = autofree(ZoneView.new())
	zv.load_tileset(TMP_PATH)
	zv.build(_mixed_zone())
	var src := zv.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
	assert_not_null(src.texture)
	assert_eq(src.texture.get_width(), 128)
	assert_eq(src.texture.get_height(), 32)
	assert_eq(src.get_tiles_count(), 4)
	assert_eq(zv.get_cell_atlas_coords(Vector2i(0, 0)), Vector2i(0, 0))


func test_tileset_tile_px_used_unless_balance_sets_it() -> void:
	var d := _base_dict()
	d["tile_px"] = 16
	d["atlas"] = "res://assets/tiles/does_not_exist.png"
	_write_tmp(JSON.stringify(d))

	var zv: ZoneView = autofree(ZoneView.new())
	zv.load_tileset(TMP_PATH)
	assert_eq(zv.tile_px, 16, "no balance: tileset tile_px applies")

	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var zv2: ZoneView = autofree(ZoneView.new())
	zv2.setup(registry)
	zv2.load_tileset(TMP_PATH)
	assert_eq(zv2.tile_px, 32, "balance view.tile_px wins")


func test_explicit_source_size_keeps_logical_size_and_legacy_overlays() -> void:
	var d := _base_dict()
	d["atlas"] = "res://assets/tiles/jgt1_meadow.png"
	d["source_tile_px"] = 64
	d["decor"] = {"bones": [4, 0]}
	_write_tmp(JSON.stringify(d))
	var zv: ZoneView = autofree(ZoneView.new())
	zv.load_tileset(TMP_PATH)
	zv.build(Zone.load_from_strings(".f", {
		"legend": {
			".": {"type": "floor", "walkable": true, "decor": "bones"},
			"f": {"type": "floor", "walkable": true, "decor": "workshop_forge"},
		},
		"entry": [0, 0],
	}))
	var ground := zv.get_node("AtlasGround") as TileMapLayer
	var decor := zv.decor_layer.get_node("AtlasDecor") as TileMapLayer
	assert_eq(zv.tile_set.tile_size, Vector2i(32, 32))
	assert_eq(ground.tile_set.tile_size, Vector2i(64, 64))
	assert_eq(ground.scale, Vector2(0.5, 0.5))
	assert_eq(ground.get_cell_atlas_coords(Vector2i.ZERO), Vector2i(1, 0))
	assert_eq(decor.get_cell_atlas_coords(Vector2i.ZERO), Vector2i(4, 0))
	assert_eq(decor.scale, ground.scale)
	assert_not_null(ground.material)
	assert_eq(decor.material, ground.material)
	assert_null(zv.material)
	assert_null(zv.decor_layer.material)
	assert_eq(zv.decor_layer.get_cell_source_id(Vector2i.RIGHT), ZoneView.SMITH_CUE_SOURCE_ID)
	assert_eq(zv.decor_layer.map_to_local(Vector2i.RIGHT), ground.transform * ground.map_to_local(Vector2i.RIGHT))
	var zone := zv.current_zone
	d["tile_px"] = 16
	_write_tmp(JSON.stringify(d))
	zv.load_tileset(TMP_PATH)
	zv.build(zone)
	ground = zv.get_node("AtlasGround") as TileMapLayer
	assert_eq(ground.scale, Vector2(0.25, 0.25))
	assert_null(ground.material)


func test_invalid_migration_uses_legacy_ground_per_family() -> void:
	var paths := [
		["res://assets/tiles/does_not_exist.png", 64, [[0, 0]]],
		["res://assets/tiles/jgt1_meadow.png", 63.5, [[0, 0]]],
		["res://assets/tiles/jgt1_meadow.png", 64, [[0, 0], [16, 0]]],
	]
	var zv: ZoneView = autofree(ZoneView.new())
	for entry: Array in paths:
		var d := _base_dict()
		d["terrain_sources"] = {
			"grass": {"atlas": entry[0], "source_tile_px": entry[1], "variants": entry[2]},
			"floor": {"atlas": "res://assets/tiles/jgt1_meadow.png", "source_tile_px": 64, "variants": [[0, 0]]},
		}
		_write_tmp(JSON.stringify(d))
		zv.load_tileset(TMP_PATH)
		zv.build(_mixed_zone())
		assert_false(zv.has_node("Terrain_grass"))
		assert_eq(zv.get_cell_atlas_coords(Vector2i(2, 2)), Vector2i(2, 0))
		var migrated := zv.get_node("Terrain_floor") as TileMapLayer
		assert_eq(migrated.get_cell_atlas_coords(Vector2i(1, 1)), Vector2i.ZERO)


func test_out_of_bounds_base_coord_draws_a_safe_tile() -> void:
	var d := _base_dict()
	d["tiles"]["grass"] = [2147483647, 0]
	_write_tmp(JSON.stringify(d))
	var zv: ZoneView = autofree(ZoneView.new())
	zv.load_tileset(TMP_PATH)
	zv.build(_mixed_zone())
	assert_eq(zv.get_cell_atlas_coords(Vector2i(2, 2)), Vector2i(3, 0))
	d["atlas"] = "res://assets/tiles/does_not_exist.png"
	_write_tmp(JSON.stringify(d))
	zv.load_tileset(TMP_PATH)
	zv.build(_mixed_zone())
	assert_eq(zv.get_cell_atlas_coords(Vector2i(2, 2)), Vector2i.ZERO)
	var atlas := zv.tile_set.get_source(ZoneView.ATLAS_SOURCE_ID) as TileSetAtlasSource
	assert_eq(atlas.texture.get_size(), Vector2(32, 32))


func test_decor_section_parsed() -> void:
	var d := _base_dict()
	d["decor"] = {"torch": [1, 2], "crate": [0, 2]}
	var ts := TilesetData.from_dict(d)
	assert_not_null(ts)
	assert_true(ts.has_decor("torch"))
	assert_eq(ts.decor_coords("torch"), Vector2i(1, 2))
	assert_false(ts.has_decor("nope"))
	assert_eq(ts.decor_coords("nope"), ts.fallback, "unknown decor -> fallback coords")
	assert_true(ts.all_coords().has(Vector2i(1, 2)), "decor coords get atlas tiles")
	assert_true(ts.all_coords().has(Vector2i(0, 2)))


func test_decor_section_optional() -> void:
	var ts := TilesetData.from_dict(_base_dict())
	assert_not_null(ts)
	assert_true(ts.decor.is_empty())
	assert_true(TilesetData.make_default().decor.is_empty())


func test_variant_index_is_not_a_checkerboard() -> void:
	# A raw x^y hash puts x+y parity in bit 0: two variants would checkerboard.
	var same_as_parity := 0
	for y: int in range(8):
		for x: int in range(8):
			if TilesetData.variant_index(Vector2i(x, y), 2) == (x + y) % 2:
				same_as_parity += 1
	assert_between(same_as_parity, 1, 63, "two-variant pick should not follow x+y parity")


func test_dungeon_presentation_preserves_arena_walkability() -> void:
	var zone: Zone = Zone.load_files(ARENA_MAP_PATH, ARENA_JSON_PATH)
	assert_true(zone.is_valid())
	var before: Dictionary = {}
	for y: int in range(zone.height):
		for x: int in range(zone.width):
			var cell := Vector2i(x, y)
			before[cell] = zone.is_walkable(cell)
	var zv: ZoneView = autofree(ZoneView.new())
	zv.build(zone)
	var meadow := zv.get_node("Terrain_grass") as TileMapLayer
	var grass_coords: Array[Vector2i] = zv.tileset.terrain_sources["grass"]["variants"]
	assert_eq(zv.get_used_cells().size() + meadow.get_used_cells().size(), before.size())
	for cell: Vector2i in before:
		var label := str(cell)
		assert_eq(zone.is_walkable(cell), before[cell], "walkability at " + label)
		var type_name := zone.tile_type(cell)
		if type_name == "grass":
			var expected := grass_coords[TilesetData.variant_index(cell, grass_coords.size())]
			assert_eq(meadow.get_cell_source_id(cell), ZoneView.ATLAS_SOURCE_ID, label)
			assert_eq(meadow.get_cell_atlas_coords(cell), expected, label)
			assert_eq(zv.get_cell_source_id(cell), -1, label)
		else:
			assert_eq(zv.get_cell_source_id(cell), ZoneView.ATLAS_SOURCE_ID, label)
			assert_eq(zv.get_cell_atlas_coords(cell), zv.tileset.coords_for(type_name, cell), label)
			assert_eq(meadow.get_cell_source_id(cell), -1, label)

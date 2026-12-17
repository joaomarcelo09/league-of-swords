extends GutTest
## JGT-115: the generated city/plains atlas (assets/tiles/world_tiles.png) backs
## data/tilesets/floor1.json. Guards the data/art contract: every referenced cell is
## inside the atlas, ground cells are opaque, decor cells are transparent props.

const TILESET_PATH: String = "res://data/tilesets/floor1.json"
const ATLAS_PATH: String = "res://assets/tiles/floor1_tiles.png"
const TILE_PX: int = 32
const ATLAS_COLS: int = 8
const ATLAS_ROWS: int = 7


func _tileset() -> TilesetData:
	var ts := TilesetData.load_file(TILESET_PATH)
	assert_false(ts.is_default, "floor1.json must load its own tileset")
	return ts


func _atlas_image() -> Image:
	var tex: Texture2D = load(ATLAS_PATH) as Texture2D
	assert_not_null(tex, "world_tiles.png must import as a Texture2D")
	if tex == null:
		return null
	var img := tex.get_image()
	assert_not_null(img, "world_tiles.png must decode to an Image")
	return img


func _ground_coords(ts: TilesetData) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c: Vector2i in ts.tiles.values():
		if not out.has(c):
			out.append(c)
	for list: Array in ts.variants.values():
		for c: Vector2i in list:
			if not out.has(c):
				out.append(c)
	return out


func _opaque_pixel_count(img: Image, cell: Vector2i, tile_px: int) -> int:
	var count := 0
	for y: int in range(tile_px):
		for x: int in range(tile_px):
			if img.get_pixel(cell.x * tile_px + x, cell.y * tile_px + y).a > 0.0:
				count += 1
	return count


func test_atlas_file_loads_with_expected_grid() -> void:
	var ts := _tileset()
	assert_eq(ts.atlas_path, ATLAS_PATH)
	assert_eq(ts.tile_px, TILE_PX)
	assert_true(FileAccess.file_exists(ATLAS_PATH), "atlas PNG must exist")

	var img := _atlas_image()
	assert_not_null(img)
	if img == null:
		return
	assert_eq(img.get_width(), ATLAS_COLS * TILE_PX, "atlas keeps the 8x7 grid")
	assert_eq(img.get_height(), ATLAS_ROWS * TILE_PX, "atlas keeps the 8x7 grid")


func test_both_base_atlases_use_the_same_opaque_meadow_cells() -> void:
	var configured := _tileset()
	var fallback := TilesetData.make_default()
	assert_ne(configured.atlas_path, fallback.atlas_path)
	assert_eq(configured.terrain_sources, fallback.terrain_sources)
	var meadow: Dictionary = configured.terrain_sources["grass"]
	var image := CharacterAppearance.load_image(meadow["atlas"])
	assert_not_null(image)
	if image == null:
		return
	var source_px: int = meadow["source_tile_px"]
	assert_eq(source_px, 64)
	var distinct: Dictionary = {}
	for coord: Vector2i in meadow["variants"]:
		if distinct.has(coord):
			continue
		var cell := Rect2i(coord * source_px, Vector2i.ONE * source_px)
		assert_true(Rect2i(Vector2i.ZERO, image.get_size()).encloses(cell))
		if not Rect2i(Vector2i.ZERO, image.get_size()).encloses(cell):
			continue
		assert_eq(_opaque_pixel_count(image, coord, source_px), source_px * source_px)
		distinct[coord] = image.get_region(cell).get_data()
		var edge_delta := 0.0
		var base := image.get_pixel(0, 0).get_luminance()
		for i in range(source_px):
			for edge: Vector2i in [Vector2i(i, 0), Vector2i(i, source_px - 1),
					Vector2i(0, i), Vector2i(source_px - 1, i)]:
				edge_delta = maxf(edge_delta, absf(image.get_pixelv(cell.position + edge).get_luminance() - base))
		assert_lt(edge_delta, 0.04, "meadow boundaries use a shared value range")
	assert_eq(distinct.size(), 5)
	for first: Vector2i in distinct:
		for second: Vector2i in distinct:
			if first.x < second.x:
				assert_ne(distinct[first], distinct[second])


func test_every_referenced_coord_is_inside_atlas() -> void:
	var ts := _tileset()
	var img := _atlas_image()
	assert_not_null(img)
	if img == null:
		return
	var coords: Array[Vector2i] = ts.all_coords()
	assert_gt(coords.size(), 0)
	for c: Vector2i in coords:
		assert_between(c.x, 0, ATLAS_COLS - 1, "coord %s is inside the atlas grid" % str(c))
		assert_between(c.y, 0, ATLAS_ROWS - 1, "coord %s is inside the atlas grid" % str(c))
		assert_true((c.x + 1) * ts.tile_px <= img.get_width(), "coord %s inside width" % str(c))
		assert_true((c.y + 1) * ts.tile_px <= img.get_height(), "coord %s inside height" % str(c))


func test_ground_cells_are_fully_opaque() -> void:
	var ts := _tileset()
	var img := _atlas_image()
	assert_not_null(img)
	if img == null:
		return
	for c: Vector2i in _ground_coords(ts):
		assert_eq(
			_opaque_pixel_count(img, c, ts.tile_px),
			ts.tile_px * ts.tile_px,
			"ground cell %s must have no transparent pixels" % str(c)
		)


func test_decor_cells_are_visible_with_transparent_background() -> void:
	var ts := _tileset()
	var img := _atlas_image()
	assert_not_null(img)
	if img == null:
		return
	assert_gt(ts.decor.size(), 0, "floor1 tileset defines decor cells")
	for decor_id: String in ts.decor.keys():
		var c: Vector2i = ts.decor_coords(decor_id)
		var opaque := _opaque_pixel_count(img, c, ts.tile_px)
		assert_gt(opaque, 20, "decor '%s' at %s must draw something" % [decor_id, str(c)])
		for corner: Vector2i in [Vector2i(0, 0), Vector2i(ts.tile_px - 1, 0), Vector2i(0, ts.tile_px - 1), Vector2i(ts.tile_px - 1, ts.tile_px - 1)]:
			var px := c * ts.tile_px + corner
			assert_eq(img.get_pixel(px.x, px.y).a, 0.0, "decor '%s' background must stay transparent at %s" % [decor_id, str(corner)])


func test_city_and_plains_additions_exist() -> void:
	var ts := _tileset()
	assert_true(ts.has_decor("tree"), "plains tree decor is defined")
	assert_true(ts.has_decor("rock"), "plains rock decor is defined")
	assert_eq(ts.decor_coords("tree"), Vector2i(6, 1))
	assert_eq(ts.decor_coords("rock"), Vector2i(7, 1))

	assert_true(ts.variants.has("path"), "dirt path tile variants are defined")
	var path_coords: Array = ts.variants["path"]
	assert_true(path_coords.has(Vector2i(5, 1)), "dirt path uses the new atlas cell")


func test_foliage_art_is_bounded_and_keeps_a_dark_trunk() -> void:
	var texture := load(ZoneView.FOLIAGE_TEXTURE_PATH) as Texture2D
	assert_not_null(texture)
	if texture == null:
		return
	var img := texture.get_image()
	const SOURCE_PX := 64
	assert_eq(texture.resource_path, "res://assets/tiles/foliage.png")
	assert_eq(img.get_size(), Vector2i(192, 64))
	var legacy := _atlas_image()
	var legacy_cells := [Vector2i(6, 1), Vector2i(0, 2), Vector2i(7, 1)]
	for cell in range(3):
		assert_gt(_opaque_pixel_count(img, Vector2i(cell, 0), SOURCE_PX), 80)
		var left := cell * SOURCE_PX
		for y in range(SOURCE_PX):
			assert_eq(img.get_pixel(left, y).a, 0.0)
			assert_eq(img.get_pixel(left + SOURCE_PX - 1, y).a, 0.0)
		for x in range(SOURCE_PX):
			assert_eq(img.get_pixel(left + x, 0).a, 0.0)
			assert_eq(img.get_pixel(left + x, SOURCE_PX - 1).a, 0.0)
		var legacy_origin: Vector2i = legacy_cells[cell] * TILE_PX
		for y in range(TILE_PX):
			for x in range(TILE_PX):
				var native := img.get_pixel(left + x * 2 + 1, y * 2 + 1)
				var sampled := legacy.get_pixelv(legacy_origin + Vector2i(x, y))
				if native.a != sampled.a or (native.a > 0.0 and native != sampled):
					fail_test("Native and legacy foliage differ at cell %d pixel %s" % [cell, Vector2i(x, y)])
					return
	var trunk := img.get_pixel(29, 51)
	var canopy := img.get_pixel(29, 21)
	assert_eq(trunk.a, 1.0)
	assert_eq(canopy.a, 1.0)
	assert_lt(trunk.get_luminance(), canopy.get_luminance())
	assert_eq(img.get_pixel(97, 21).a, 0.0)


func test_house_parts_are_defined() -> void:
	var ts := _tileset()
	assert_true(ts.has_decor("house"), "the old single-tile house decor stays valid")
	assert_eq(ts.decor_coords("house"), Vector2i(1, 2))
	for decor_id: String in ["house_a_ridge_l", "house_a_roof_m", "house_a_wall", "house_a_window", "house_a_door"]:
		assert_true(ts.has_decor(decor_id), "%s decor is defined" % decor_id)
	for decor_id: String in ["house_b_ridge_r", "house_b_roof_m", "house_b_wall", "house_b_window", "house_b_door"]:
		assert_true(ts.has_decor(decor_id), "%s decor is defined" % decor_id)
	assert_eq(ts.decor_coords("house_a_ridge_l"), Vector2i(0, 4))
	assert_eq(ts.decor_coords("house_a_door"), Vector2i(0, 5))
	assert_eq(ts.decor_coords("house_b_door"), Vector2i(1, 6))


func test_house_doors_have_wider_taller_centered_openings() -> void:
	var ts := _tileset()
	var img := _atlas_image()
	if img == null:
		return
	for decor_id: String in ["house_a_door", "house_b_door"]:
		var origin := ts.decor_coords(decor_id) * TILE_PX
		var frame := img.get_pixel(origin.x + 6, origin.y + 3)
		for x: int in range(6, 26):
			assert_eq(img.get_pixel(origin.x + x, origin.y + 3), frame, "%s has a 20-pixel lintel" % decor_id)
		for y: int in range(3, 29):
			assert_eq(img.get_pixel(origin.x + 6, origin.y + y), frame, "%s has a left jamb" % decor_id)
			assert_eq(img.get_pixel(origin.x + 25, origin.y + y), frame, "%s has a right jamb" % decor_id)
		assert_ne(img.get_pixel(origin.x + 24, origin.y + 10), frame, "%s opening reaches the right jamb" % decor_id)
		assert_eq(img.get_pixel(origin.x + 16, origin.y + 29), Color8(180, 174, 160), "%s keeps its centered threshold" % decor_id)


func test_ground_and_decor_cells_do_not_overlap() -> void:
	var ts := _tileset()
	var ground: Dictionary = {}
	for c: Vector2i in _ground_coords(ts):
		ground[c] = true
	for decor_id: String in ts.decor.keys():
		assert_false(
			ground.has(ts.decor_coords(decor_id)),
			"decor '%s' must not reuse a ground cell" % decor_id
		)


func test_grass_has_three_distinct_variants() -> void:
	var ts := _tileset()
	assert_true(ts.variants.has("grass"))
	var distinct: Dictionary = {}
	for c: Vector2i in ts.variants["grass"]:
		distinct[c] = true
	assert_true(distinct.size() >= 3, "plains grass needs at least 3 distinct variants")


func test_road_edge_texture_stays_within_each_tile() -> void:
	const SOURCE_PX := 64
	const CENTER_PX := 32
	var texture: Texture2D = load(ZoneView.ROAD_EDGE_TEXTURE_PATH) as Texture2D
	assert_not_null(texture)
	if texture == null:
		return
	var img := texture.get_image()
	assert_eq(img.get_width(), 4 * SOURCE_PX)
	assert_eq(img.get_height(), SOURCE_PX)
	for direction in range(4):
		var visible := 0
		var boundary := 0
		for y in range(SOURCE_PX):
			for x in range(SOURCE_PX):
				var alpha := img.get_pixel(direction * SOURCE_PX + x, y).a
				if alpha > 0.0:
					visible += 1
					var distance: int = [y, SOURCE_PX - 1 - x, SOURCE_PX - 1 - y, x][direction]
					assert_lt(distance, 8, "stone remains at the road edge")
					if distance == 0 and is_equal_approx(alpha, 1.0):
						boundary += 1
		assert_gt(visible, 0, "each side has stone texture")
		assert_eq(boundary, SOURCE_PX, "each strip covers its full outer edge")
		assert_eq(img.get_pixel(direction * SOURCE_PX + CENTER_PX, CENTER_PX).a, 0.0, "road centre remains clear")


func test_native_path_variants_and_shoulder_masks() -> void:
	const SOURCE_PX := 64
	const CENTER_PX := 32
	var texture := load(ZoneView.ROUTE_TEXTURE_PATH) as Texture2D
	assert_not_null(texture)
	if texture == null:
		return
	var img := texture.get_image()
	assert_eq(img.get_size(), Vector2i(15 * SOURCE_PX, 5 * SOURCE_PX))
	var interiors: Array[PackedByteArray] = []
	var boundary: Array[Vector2i] = [Vector2i(CENTER_PX, 0), Vector2i(63, CENTER_PX),
		Vector2i(CENTER_PX, 63), Vector2i(0, CENTER_PX)]
	for variant in range(4):
		var bounds := Rect2i((variant + 1) * SOURCE_PX, 0, SOURCE_PX, SOURCE_PX)
		var interior := img.get_region(bounds)
		assert_eq(interior.get_used_rect(), Rect2i(0, 0, SOURCE_PX, SOURCE_PX))
		assert_false(interiors.has(interior.get_data()))
		interiors.append(interior.get_data())
		for mask in range(1, 16):
			var origin := Vector2i((mask - 1) * SOURCE_PX, (variant + 1) * SOURCE_PX)
			var shoulder := img.get_region(Rect2i(origin, Vector2i(SOURCE_PX, SOURCE_PX)))
			assert_eq(shoulder.get_pixel(CENTER_PX, CENTER_PX).a, 0.0)
			for side in range(4):
				var exposed := (mask & (1 << side)) != 0
				assert_eq(shoulder.get_pixelv(boundary[side]).a > 0.0, exposed)
				var inside := boundary[side] - ZoneView.ROAD_EDGE_DIRECTIONS[side] * 8
				assert_eq(shoulder.get_pixelv(inside).a, 0.0)


func test_native_stonework_cells_are_opaque_and_inside_the_atlas() -> void:
	var configured := _tileset()
	var fallback := TilesetData.make_default()
	var expected := {
		"wall": [Vector2i(0, 0), Vector2i(4, 0), Vector2i(5, 0)],
		"floor": [Vector2i(1, 0), Vector2i(6, 0), Vector2i(7, 0)],
		"town_floor": [Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1)],
		"hub_floor": [Vector2i(2, 3)],
		"court_floor": [Vector2i(5, 1)],
		TilesetData.FALLBACK_TERRAIN: [Vector2i(3, 0)],
	}
	var image := CharacterAppearance.load_image("res://assets/tiles/stonework.png")
	assert_not_null(image)
	if image == null:
		return
	assert_eq(image.get_size(), Vector2i(512, 256))
	var bounds := Rect2i(Vector2i.ZERO, image.get_size())
	var seen: Array[PackedByteArray] = []
	for family: String in expected:
		var entry: Dictionary = configured.terrain_sources[family]
		assert_eq(entry, fallback.terrain_sources[family])
		assert_eq(entry["atlas"], "res://assets/tiles/stonework.png")
		assert_eq(entry["source_tile_px"], 64)
		var coords: Array[Vector2i] = entry["variants"]
		assert_eq(coords.size(), {"wall": 9, "floor": 9, "town_floor": 4}.get(family, 1))
		for coord: Vector2i in coords:
			assert_true(expected[family].has(coord))
		for coord: Vector2i in expected[family]:
			assert_true(coords.has(coord))
			var cell := Rect2i(coord * 64, Vector2i(64, 64))
			assert_true(bounds.encloses(cell))
			if bounds.encloses(cell):
				var art := image.get_region(cell)
				assert_eq(art.detect_alpha(), Image.ALPHA_NONE, "Fully opaque tile %s" % str(coord))
				assert_false(seen.has(art.get_data()), "Distinct art at %s" % str(coord))
				seen.append(art.get_data())
	for family: String in ["wall", "floor", "town_floor"]:
		assert_eq(configured.terrain_sources[family]["variants"], configured.variants[family])
	for ts: TilesetData in [configured, fallback]:
		assert_eq(ts.tiles["court_floor"], Vector2i(3, 3))
		assert_eq(ts.tiles["road"], Vector2i(3, 3))
		assert_eq(ts.terrain_sources["road"]["atlas"], "res://assets/tiles/routes.png")
		assert_eq(ts.fallback, Vector2i(3, 0))


func _tile_luminance(img: Image, cell: Vector2i) -> float:
	var total := 0.0
	for y: int in range(TILE_PX):
		for x: int in range(TILE_PX):
			total += img.get_pixel(cell.x * TILE_PX + x, cell.y * TILE_PX + y).get_luminance()
	return total / float(TILE_PX * TILE_PX)


func test_dungeon_variants_keep_wall_floor_contrast_and_wall_bevel() -> void:
	var ts := _tileset()
	var img := _atlas_image()
	if img == null:
		return
	for wall: Vector2i in ts.variants["wall"]:
		for floor: Vector2i in ts.variants["floor"]:
			assert_gt(_tile_luminance(img, floor) - _tile_luminance(img, wall), 0.15, "wall %s contrasts with floor %s" % [wall, floor])
		var origin := wall * TILE_PX
		assert_gt(img.get_pixel(origin.x + 5, origin.y + 1).get_luminance(), img.get_pixel(origin.x + 5, origin.y + 28).get_luminance(), "wall has a raised bevel")


func test_other_atlas_cells_preserve_original_art() -> void:
	var original := load("res://assets/tiles/world_tiles.png") as Texture2D
	var img := _atlas_image()
	assert_not_null(original)
	if original == null or img == null:
		return
	var original_image := original.get_image()
	var source_original := Image.new()
	var source_new := Image.new()
	var original_error := source_original.load_png_from_buffer(FileAccess.get_file_as_bytes("res://assets/tiles/world_tiles.png"))
	var new_error := source_new.load_png_from_buffer(FileAccess.get_file_as_bytes(ATLAS_PATH))
	assert_eq(original_error, OK)
	assert_eq(new_error, OK)
	if original_error != OK or new_error != OK:
		return
	var changed: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(4, 0), Vector2i(5, 0), Vector2i(6, 0), Vector2i(7, 0)]
	for y: int in range(img.get_height()):
		for x: int in range(img.get_width()):
			if not changed.has(Vector2i(x / TILE_PX, y / TILE_PX)):
				var original_pixel := original_image.get_pixel(x, y)
				var pixel := img.get_pixel(x, y)
				if source_new.get_pixel(x, y) != source_original.get_pixel(x, y):
					fail_test("original source atlas changed at %s" % str(Vector2i(x, y)))
					return
				if pixel.a != original_pixel.a or (pixel.a > 0.0 and pixel != original_pixel):
					fail_test("original visible atlas changed at %s" % str(Vector2i(x, y)))
					return


func test_native_architecture_modules_and_legacy_samples() -> void:
	var ts := _tileset()
	var native := _read_atlas_png(ZoneView.ARCHITECTURE_TEXTURE_PATH)
	var world_atlas := _read_atlas_png(TilesetData.DEFAULT_ATLAS)
	var floor_atlas := _read_atlas_png(ATLAS_PATH)
	if native.is_empty() or world_atlas.is_empty() or floor_atlas.is_empty():
		return
	assert_eq(native.get_size(), Vector2i(512, 448))
	assert_eq(world_atlas.get_size(), Vector2i(256, 224))
	assert_eq(floor_atlas.get_size(), world_atlas.get_size())
	var cells := {}
	var roles: Array[String] = []
	for decor: String in ts.decor:
		if ZoneView.is_architecture_decor(decor):
			roles.append(decor)
			cells[ts.decor_coords(decor)] = true
	assert_eq(roles.size(), 32)
	assert_eq(cells.size(), 28)
	for path: String in [TilesetData.DEFAULT_ATLAS, ATLAS_PATH]:
		_assert_architecture_layer(path, roles)
	for pair: Array in [
		["house_a_wall_cartographer", "house_a_wall"],
		["house_b_wall_watchkeeper", "house_b_wall"],
		["shop_wall_smith", "shop_wall"],
		["shop_wall_apothecary", "shop_wall"],
	]:
		assert_eq(ts.decor_coords(pair[0]), ts.decor_coords(pair[1]))
	var art := {}
	var corners := [Vector2i.ZERO, Vector2i(31, 0), Vector2i(0, 31), Vector2i(31, 31)]
	for cell: Vector2i in cells:
		var region := native.get_region(Rect2i(cell * 64, Vector2i(64, 64)))
		var samples_match := true
		for y in range(32):
			for x in range(32):
				var pixel := Vector2i(x, y)
				var expected := Color.TRANSPARENT if pixel in corners else region.get_pixelv(pixel * 2 + Vector2i.ONE)
				var atlas_pixel := cell * 32 + pixel
				for atlas: Image in [world_atlas, floor_atlas]:
					var actual := atlas.get_pixelv(atlas_pixel)
					if actual.a != expected.a or (actual.a > 0.0 and actual != expected):
						samples_match = false
		assert_true(samples_match, "Both legacy atlases sample the native artwork at %s" % cell)
		assert_gt(_opaque_pixel_count(native, cell, 64), 500)
		var bytes := region.get_data()
		assert_false(bytes in art.values(), "Architecture module at %s is distinct" % cell)
		art[cell] = bytes

	var miniature := native.get_region(Rect2i(ts.decor_coords("house") * 64, Vector2i(64, 64)))
	assert_eq(miniature.get_pixel(0, 30).a, 0.0)
	assert_eq(miniature.get_pixel(63, 30).a, 0.0)
	var cue_texture := load(ZoneView.SHOP_CUE_TEXTURE_PATH) as Texture2D
	assert_not_null(cue_texture)
	if cue_texture == null:
		return
	var cues := cue_texture.get_image()
	assert_eq(cues.get_size(), Vector2i(128, 64))
	for y in range(64):
		assert_eq(cues.get_pixel(64, y).a, cues.get_pixel(127, y).a, "Awning cue joins at y=%d" % y)
		if cues.get_pixel(64, y).a > 0.0:
			assert_eq(cues.get_pixel(64, y), cues.get_pixel(127, y))
	assert_eq(cues.get_pixel(0, 32).a, 0.0)
	assert_eq(cues.get_pixel(63, 32).a, 0.0)
	assert_eq(cues.get_pixel(31, 32).a, 1.0)


func _assert_architecture_layer(path: String, roles: Array[String]) -> void:
	var symbols := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdef"
	var legend := {}
	for i in range(roles.size()):
		legend[symbols.substr(i, 1)] = {"type": "town_floor", "walkable": true, "decor": roles[i]}
	var zone := Zone.load_from_strings(symbols, {"entry": [0, 0], "legend": legend})
	var view: ZoneView = autofree(ZoneView.new())
	var ts := view.load_tileset()
	ts.atlas_path = path
	view.build(zone)
	var layer := view.get_node_or_null("DecorLayer/Architecture") as TileMapLayer
	assert_not_null(layer, path)
	if layer == null:
		return
	assert_eq(layer.tile_set.tile_size, Vector2i(64, 64))
	assert_eq(layer.scale, Vector2(0.5, 0.5))
	for i in range(roles.size()):
		var tile := Vector2i(i, 0)
		assert_eq(layer.get_cell_atlas_coords(tile), view.tileset.decor_coords(roles[i]), roles[i])
		assert_eq(layer.map_to_local(tile) * layer.scale, view.tile_to_world(tile))
		assert_eq(view.decor_layer.get_cell_source_id(tile), -1)


func _read_atlas_png(path: String) -> Image:
	var image := Image.new()
	assert_eq(image.load_png_from_buffer(FileAccess.get_file_as_bytes(path)), OK, path)
	return image


func test_landmark_props_keep_native_silhouettes_and_legacy_samples() -> void:
	var path := "res://assets/tiles/landmark_props.png"
	var native := _read_atlas_png(path)
	var texture := load(path) as Texture2D
	assert_not_null(texture)
	if native.is_empty() or texture == null:
		return
	var runtime := texture.get_image()
	assert_eq(native.get_size(), Vector2i(512, 640))
	assert_eq(runtime.get_size(), native.get_size())
	var ground := [Vector2i(0, 3), Vector2i(1, 3)]
	var cells := ground + [Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 2), Vector2i(5, 2),
		Vector2i(6, 2), Vector2i(7, 2), Vector2i(4, 3)]
	for legacy_path: String in [ATLAS_PATH, TilesetData.DEFAULT_ATLAS]:
		var legacy := _read_atlas_png(legacy_path)
		if legacy.is_empty():
			continue
		for cell: Vector2i in cells:
			var art := native.get_region(Rect2i(cell * 64, Vector2i(64, 64)))
			var visible := runtime.get_region(Rect2i(cell * 64, Vector2i(64, 64)))
			if cell in ground:
				assert_eq(visible.detect_alpha(), Image.ALPHA_NONE, str(cell))
			else:
				var bounds := visible.get_used_rect()
				assert_true(Rect2i(1, 1, 62, 62).encloses(bounds), str(cell))
				assert_between(bounds.end.y, 52, 63, "Prop contact near the baseline at %s" % str(cell))
				assert_gt(_opaque_pixel_count(runtime, cell, 64), 100, str(cell))
			var samples_match := true
			for y in range(32):
				for x in range(32):
					var pixel := Vector2i(x, y)
					samples_match = samples_match and legacy.get_pixelv(cell * 32 + pixel) == art.get_pixelv(pixel * 2 + Vector2i.ONE)
			assert_true(samples_match, "%s samples native prop %s" % [legacy_path, cell])
	assert_ne(native.get_region(Rect2i(0, 192, 64, 64)).get_data(), native.get_region(Rect2i(64, 192, 64, 64)).get_data())


func test_fountain_quadrants_join_and_isolated_landmarks_have_their_own_cells() -> void:
	var path := "res://assets/tiles/landmark_props.png"
	var native := _read_atlas_png(path)
	if native.is_empty():
		return
	var basin := native.get_region(Rect2i(384, 256, 128, 128))
	for point: Vector2i in [Vector2i(63, 78), Vector2i(64, 78), Vector2i(49, 63), Vector2i(49, 64)]:
		assert_eq(basin.get_pixelv(point).a, 1.0, str(point))
	assert_true(Rect2i(1, 1, 126, 126).encloses(basin.get_used_rect()))
	assert_gt(basin.get_used_rect().size.x, 110)
	var zone := Zone.load_from_strings("f.t", {
		"legend": {
			"f": {"type": "floor", "walkable": false, "decor": "fountain"},
			"t": {"type": "floor", "walkable": false, "decor": "tower"},
			".": {"type": "floor", "walkable": true},
		},
		"entry": [1, 0],
	})
	for base_path: String in [ATLAS_PATH, TilesetData.DEFAULT_ATLAS]:
		var view: ZoneView = autofree(ZoneView.new())
		view.load_tileset().atlas_path = base_path
		view.build(zone)
		var layer := view.get_node("DecorLayer/LandmarkProps") as TileMapLayer
		assert_eq(layer.get_used_cells().size(), 2)
		for cell: Vector2i in [Vector2i.ZERO, Vector2i(2, 0)]:
			var expected := Vector2i(2, 2) if cell == Vector2i.ZERO else Vector2i(4, 3)
			assert_eq(layer.get_cell_source_id(cell), ZoneView.ATLAS_SOURCE_ID)
			assert_eq(layer.get_cell_atlas_coords(cell), expected)
			assert_eq(view.decor_layer.get_cell_source_id(cell), -1)
		view.tileset_path = "res://data/tilesets/isolated_fixture.json"
		view.tile_set = null
		view.build(zone)
		assert_false(is_instance_valid(layer))
		for cell: Vector2i in [Vector2i.ZERO, Vector2i(2, 0)]:
			var expected := Vector2i(2, 2) if cell == Vector2i.ZERO else Vector2i(4, 3)
			assert_eq(view.decor_layer.get_cell_source_id(cell), ZoneView.ATLAS_SOURCE_ID)
			assert_eq(view.decor_layer.get_cell_atlas_coords(cell), expected)
		view.build(null)
		assert_eq(view.decor_layer.get_used_cells().size(), 0)


func test_prop_animation_frames_keep_contact_and_change_original_art() -> void:
	var image := _read_atlas_png(ZoneView.PROP_ANIMATION_PATH)
	assert_eq(image.get_size(), Vector2i(384, 192))
	if image.get_size() != Vector2i(384, 192):
		return
	for kind in range(3):
		var width := 128 if kind == 0 else 64
		var height := 128 if kind == 0 else 64
		var row := 0 if kind == 0 else 128
		var start_x := 192 if kind == 2 else 0
		var bottom := 40
		if kind == 0:
			bottom = 100
		elif kind == 2:
			bottom = 46
		for first in range(3):
			for second in range(first + 1, 3):
				var base := image.get_region(Rect2i(start_x + first * width, row, width, height))
				var next := image.get_region(Rect2i(start_x + second * width, row, width, height))
				assert_ne(base.get_data(), next.get_data())
				for y in range(bottom, height):
					for x in range(width):
						assert_eq(base.get_pixel(x, y), next.get_pixel(x, y))

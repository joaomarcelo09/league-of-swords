extends GutTest

## JGT-136/JGT-137: Floor 1 shops are a distinct 8x5 / 7x5 decor set (flat
## parapet with a hanging sign band, striped awning, display window, warm timber
## wall and a door). These tests drive the generator's place_shop() on a scratch
## grid and guard the tileset/legend contract; test_floor1_houses.gd checks the
## shops placed in the generated city.

const TILESET_PATH := "res://data/tilesets/floor1.json"
const ATLAS_PATH := "res://assets/tiles/world_tiles.png"
const TILE_PX := 32
const ATLAS_COLS := 8
const ATLAS_ROWS := 7

const SHOP_DECORS := {
	"shop_parapet_l": Vector2i(5, 3),
	"shop_parapet_m": Vector2i(6, 3),
	"shop_parapet_r": Vector2i(7, 3),
	"shop_awning_l": Vector2i(2, 6),
	"shop_awning_m": Vector2i(3, 6),
	"shop_awning_r": Vector2i(4, 6),
	"shop_wall": Vector2i(5, 6),
	"shop_window": Vector2i(6, 6),
	"shop_door": Vector2i(7, 6),
}

const SHOP_ROWS := [
	"jkkkkkkl",
	"mnnnnnnp",
	"qqqqqqqq",
	"qqqrqqqq",
	"qqsqqqqq",
]

var _sample: Dictionary = {}


func test_storefront_cues_cover_existing_shops_without_covering_doors() -> void:
	var zones_dir := "res://data/zones/floor1"
	var world := WorldMap.load_file(zones_dir + "/world.json")
	var signs := 0
	var awnings := 0
	var doors := 0
	var profession_shops := 0
	var watchkeeper_signs := 0
	var cartographer_signs := 0
	for chunk_id: String in world.chunk_ids():
		var stem := world.zone_stem(chunk_id)
		var zone := Zone.load_files(zones_dir.path_join(stem + ".map"), zones_dir.path_join(stem + ".json"))
		var view := ZoneView.new()
		view.build(zone)
		var generic := view.get_node("DecorLayer/GenericShopCues") as TileMapLayer
		var architecture := view.get_node("DecorLayer/Architecture") as TileMapLayer
		for y in range(zone.height):
			for x in range(zone.width):
				var tile := Vector2i(x, y)
				var decor := zone.decor_at(tile)
				var source := view.shop_cue_layer.get_cell_source_id(tile)
				if decor == "shop_parapet_l":
					signs += 1
					assert_eq(generic.get_cell_source_id(tile), ZoneView.SHOP_CUE_SOURCE_ID)
					assert_eq(generic.get_cell_atlas_coords(tile), Vector2i.ZERO)
				elif decor.begins_with("shop_awning_"):
					awnings += 1
					assert_eq(generic.get_cell_source_id(tile), ZoneView.SHOP_CUE_SOURCE_ID)
					assert_eq(generic.get_cell_atlas_coords(tile), Vector2i(1, 0))
				if decor == "shop_door":
					doors += 1
					assert_eq(source, -1)
					assert_true(zone.is_walkable(tile))
					assert_eq(generic.get_cell_source_id(tile), -1)
					assert_eq(architecture.get_cell_atlas_coords(tile), view.tileset.decor_coords(decor))
				elif decor in ["shop_wall_smith", "shop_wall_apothecary"]:
					profession_shops += 1
					var expected := ZoneView.SMITH_CUE_SOURCE_ID if decor == "shop_wall_smith" else ZoneView.APOTHECARY_CUE_SOURCE_ID
					assert_eq(source, expected)
					assert_eq(view.shop_cue_layer.get_cell_atlas_coords(tile), Vector2i.ZERO)
					assert_eq(generic.get_cell_source_id(tile), -1)
				elif decor == "house_b_wall_watchkeeper":
					watchkeeper_signs += 1
					assert_eq(chunk_id, "floor1_x1_y1")
					assert_eq(tile, Vector2i(18, 17))
					assert_false(zone.is_walkable(tile))
					assert_eq(source, ZoneView.WATCHKEEPER_CUE_SOURCE_ID)
					assert_eq(view.shop_cue_layer.get_cell_atlas_coords(tile), Vector2i.ZERO)
				elif decor == "house_a_wall_cartographer":
					cartographer_signs += 1
					assert_eq(chunk_id, "floor1_x1_y1")
					assert_eq(tile, Vector2i(27, 17))
					assert_false(zone.is_walkable(tile))
					assert_eq(source, ZoneView.CARTOGRAPHER_CUE_SOURCE_ID)
					assert_eq(view.shop_cue_layer.get_cell_atlas_coords(tile), Vector2i.ZERO)
				elif decor.begins_with("house_"):
					assert_eq(source, -1)
		view.free()
	assert_eq(profession_shops, 2)
	assert_eq(watchkeeper_signs, 1)
	assert_eq(cartographer_signs, 1)
	assert_gt(signs, 0)
	assert_eq(signs, doors)
	assert_gt(awnings, signs)


func test_storefront_cues_clear_when_view_is_rebuilt() -> void:
	var zone := Zone.load_from_strings("pAd", {
		"entry": [2, 0],
		"legend": {
			"p": {"type": "town_floor", "walkable": false, "decor": "shop_parapet_l"},
			"A": {"type": "town_floor", "walkable": false, "decor": "shop_awning_m"},
			"d": {"type": "town_floor", "walkable": true, "decor": "shop_door"},
		},
	})
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var generic := view.get_node("DecorLayer/GenericShopCues") as TileMapLayer
	var architecture := view.get_node("DecorLayer/Architecture") as TileMapLayer
	assert_eq(generic.get_used_cells().size(), 2)
	assert_eq(architecture.get_used_cells().size(), 3)
	view.build(null)
	assert_true(generic.get_used_cells().is_empty())
	assert_true(architecture.get_used_cells().is_empty())
	assert_true(view.shop_cue_layer.get_used_cells().is_empty())


func test_profession_cues_and_rebuild_on_both_atlases() -> void:
	var cases := [
		["tavi_house", Vector2i(1, 1), ZoneView.TAVI_CUE_SOURCE_ID, 2, Vector2i(9, 1), ZoneView.TAVI_CUE_SOURCE_ID, 3],
		["orrin_workshop", Vector2i(2, 2), ZoneView.SMITH_CUE_SOURCE_ID, 2, Vector2i(8, 2), ZoneView.SMITH_CUE_SOURCE_ID, 3],
		["apothecary_house", Vector2i(1, 1), ZoneView.APOTHECARY_CUE_SOURCE_ID, 2, Vector2i(4, 1), ZoneView.APOTHECARY_CUE_SOURCE_ID, 3],
		["watchkeeper_house", Vector2i(7, 0), ZoneView.SAFETY_NOTICE_SOURCE_ID, 0, Vector2i(4, 1), ZoneView.WATCHKEEPER_CUE_SOURCE_ID, 1],
		["cartographer_house", Vector2i(3, 1), ZoneView.ROUTE_NOTES_SOURCE_ID, 0, Vector2i(7, 1), ZoneView.CARTOGRAPHER_CUE_SOURCE_ID, 2],
	]
	for atlas: String in ["res://assets/tiles/floor1_tiles.png", "res://assets/tiles/world_tiles.png"]:
		var view: ZoneView = autofree(ZoneView.new())
		var ts := view.load_tileset()
		ts.atlas_path = atlas
		for item: Array in cases:
			var stem: String = item[0]
			var zone := Zone.load_files("res://data/zones/floor1/%s.map" % stem, "res://data/zones/floor1/%s.json" % stem)
			view.build(zone)
			var cells := view.profession_decor_layer.get_used_cells().duplicate()
			for offset: int in [1, 4]:
				assert_eq(view.profession_decor_layer.get_cell_source_id(item[offset]), item[offset + 1], stem)
				assert_eq(view.profession_decor_layer.get_cell_atlas_coords(item[offset]), Vector2i(item[offset + 2], 0), stem)
			var exit_layer := view.profession_sign_layer if stem == "orrin_workshop" else view.profession_decor_layer
			assert_ne(exit_layer.get_cell_source_id(Vector2i(5, 6)), -1, stem)
			view.build(null)
			assert_true(view.profession_decor_layer.get_used_cells().is_empty(), stem)
			assert_true(view.profession_sign_layer.get_used_cells().is_empty(), stem)
			view.build(zone)
			assert_eq(view.profession_decor_layer.get_used_cells(), cells, stem)
			for offset: int in [1, 4]:
				assert_eq(view.profession_decor_layer.get_cell_source_id(item[offset]), item[offset + 1], stem)
				assert_eq(view.profession_decor_layer.get_cell_atlas_coords(item[offset]), Vector2i(item[offset + 2], 0), stem)
			assert_eq(view.profession_decor_layer.tile_set.tile_size, Vector2i(64, 64), atlas)
			assert_eq(view.profession_decor_layer.scale, Vector2(0.5, 0.5), atlas)


func test_all_profession_selectors_have_exact_indices() -> void:
	var items := [
		["shop_wall_smith", ZoneView.SMITH_CUE_SOURCE_ID, 0, true],
		["shop_wall_apothecary", ZoneView.APOTHECARY_CUE_SOURCE_ID, 0, true],
		["house_b_wall_watchkeeper", ZoneView.WATCHKEEPER_CUE_SOURCE_ID, 0, true],
		["house_a_wall_cartographer", ZoneView.CARTOGRAPHER_CUE_SOURCE_ID, 0, true],
		["workshop_exit", ZoneView.SMITH_CUE_SOURCE_ID, 1, true],
		["workshop_forge", ZoneView.SMITH_CUE_SOURCE_ID, 2, false],
		["workshop_anvil", ZoneView.SMITH_CUE_SOURCE_ID, 3, false],
		["apothecary_exit", ZoneView.APOTHECARY_CUE_SOURCE_ID, 1, false],
		["apothecary_shelf", ZoneView.APOTHECARY_CUE_SOURCE_ID, 2, false],
		["apothecary_herbs", ZoneView.APOTHECARY_CUE_SOURCE_ID, 3, false],
		["watchkeeper_map", ZoneView.WATCHKEEPER_CUE_SOURCE_ID, 1, false],
		["watchkeeper_exit", ZoneView.WATCHKEEPER_CUE_SOURCE_ID, 2, false],
		["watchkeeper_notice", ZoneView.SAFETY_NOTICE_SOURCE_ID, 0, false],
		["cartographer_map", ZoneView.CARTOGRAPHER_CUE_SOURCE_ID, 1, false],
		["cartographer_scrolls", ZoneView.CARTOGRAPHER_CUE_SOURCE_ID, 2, false],
		["cartographer_exit", ZoneView.CARTOGRAPHER_CUE_SOURCE_ID, 3, false],
		["cartographer_route_notes", ZoneView.ROUTE_NOTES_SOURCE_ID, 0, false],
	]
	for atlas: String in ["res://assets/tiles/floor1_tiles.png", "res://assets/tiles/world_tiles.png"]:
		var view: ZoneView = autofree(ZoneView.new())
		var ts := view.load_tileset()
		ts.atlas_path = atlas
		for item: Array in items:
			var zone := Zone.load_from_strings("x", {"entry": [0, 0], "legend": {"x": {"type": "town_floor", "walkable": true, "decor": item[0]}}})
			view.build(zone)
			var layer := view.profession_sign_layer if item[3] else view.profession_decor_layer
			assert_eq(layer.get_cell_source_id(Vector2i.ZERO), item[1], str(item[0]))
			assert_eq(layer.get_cell_atlas_coords(Vector2i.ZERO), Vector2i(item[2], 0), str(item[0]))
			var source := layer.tile_set.get_source(item[1]) as TileSetAtlasSource
			assert_eq(source.texture_region_size, Vector2i(64, 64), str(item[0]))
			assert_true(source.has_tile(Vector2i(item[2], 0)), str(item[0]))
			view.build(null)
			assert_true(view.profession_sign_layer.get_used_cells().is_empty())
			assert_true(view.profession_decor_layer.get_used_cells().is_empty())


func test_tavi_sign_preserves_the_original_wall_selector() -> void:
	var zone := Zone.load_files("res://data/zones/floor1/chunk_x1_y1.map", "res://data/zones/floor1/chunk_x1_y1.json")
	var view: ZoneView = autofree(ZoneView.new())
	view.build(zone)
	var tile := Vector2i(29, 25)
	assert_eq(zone.decor_at(tile), "house_b_wall")
	assert_eq(view.profession_sign_layer.get_cell_source_id(tile), ZoneView.TAVI_CUE_SOURCE_ID)
	assert_eq(view.profession_sign_layer.get_cell_atlas_coords(tile), Vector2i.ZERO)
	view.build(null)
	assert_true(view.profession_sign_layer.get_used_cells().is_empty())


func test_merchant_panel_requires_a_new_click_after_walking() -> void:
	var registry := DataRegistry.new()
	registry.load_dir("res://data")
	var zone := Zone.load_from_strings("#########\n#.......#\n#########", {
		"entry": [1, 1],
		"legend": {"#": {"type": "wall", "walkable": false}, ".": {"type": "floor", "walkable": true}},
		"npcs": [{"id": "merchant", "kind": "merchant", "tile": [6, 1]}],
	})
	var sim := WorldSim.new(zone, registry)
	var player := sim.spawn("player", zone.entry, 4.0)
	var item_db := ItemDB.new(registry)
	var hud := HUD.new()
	add_child_autofree(hud)
	hud.setup(null, sim, player, Inventory.new(item_db), item_db, registry)
	var main := MainView.new()
	autofree(main)
	main.hud = hud
	var input: PlayerInput = autofree(PlayerInput.new(player.id, sim, null, registry))
	input.npc_interact.connect(main._on_npc_interact)
	var interactions: Array[String] = []
	input.npc_interact.connect(func(id: String) -> void: interactions.append(id))
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	var target := Vector2(6.5, 1.5)
	assert_true(input.handle_input(click, target) is Commands.MoveTo)
	for i in range(100):
		sim.step(sim.tick_length)
	assert_true(interactions.is_empty())
	assert_false(hud.get_merchant_panel().is_shown())
	assert_true(sim.npc_in_range(player.id, "merchant"))
	assert_null(input.handle_input(click, target))
	assert_eq(interactions, ["merchant"])
	assert_true(hud.get_merchant_panel().is_shown())
	hud.get_merchant_panel().close()
	var stopped := player.pos
	sim.step(sim.tick_length)
	assert_eq(player.pos, stopped)
	assert_null(player.command)


func before_all() -> void:
	_sample = _run_generator_check()


func _run_generator_check() -> Dictionary:
	var tools_path := ProjectSettings.globalize_path("res://tools").c_escape().replace("'", "\\'")
	var lines := PackedStringArray([
		"import json, sys",
		"sys.path.insert(0, '%s')" % tools_path,
		"import gen_floor1_layout as g",
		"",
		"def blank():",
		"    return [['T'] * g.WIDTH for _ in range(g.HEIGHT)]",
		"",
		"def raises(fn):",
		"    try:",
		"        fn()",
		"    except AssertionError:",
		"        return True",
		"    return False",
		"",
		"grid = blank()",
		"shop = g.place_shop(grid, 90, 55, 8, 5, 2, 'm')",
		"overlap = blank()",
		"overlap[56][92] = '#'",
		"blocked = blank()",
		"blocked[60][92] = '.'",
		"print(json.dumps({",
		"    'shop': shop,",
		"    'approach': [90 + shop['door_i'], 55 + shop['h']],",
		"    'parts': g.SHOP_PART_CHARS,",
		"    'legend': {ch: g.LEGEND[ch] for ch in 'jklmnprqs'},",
		"    'rows': [''.join(row[88:100]) for row in grid[53:62]],",
		"    'overlap_raises': raises(lambda: g.place_shop(overlap, 90, 55, 8, 5, 2, 'm')),",
		"    'blocked_raises': raises(lambda: g.place_shop(blocked, 90, 55, 8, 5, 2, 'm')),",
		"}))",
	])
	var output: Array = []
	var exit_code := OS.execute("python3", PackedStringArray(["-B", "-c", "\n".join(lines)]), output, true)
	assert_eq(exit_code, 0, "the generator shop check must run; output: %s" % str(output))
	if exit_code != 0 or output.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(str(output[0]))
	assert_true(parsed is Dictionary, "the generator check must print JSON; output: %s" % str(output))
	if not (parsed is Dictionary):
		return {}
	return parsed as Dictionary


func _cell_data(img: Image, cell: Vector2i) -> PackedByteArray:
	var region := Rect2i(cell.x * TILE_PX, cell.y * TILE_PX, TILE_PX, TILE_PX)
	return img.get_region(region).get_data()


func test_shop_parts_are_defined_and_distinct_from_houses() -> void:
	var ts := TilesetData.load_file(TILESET_PATH)
	var tex: Texture2D = load(ATLAS_PATH) as Texture2D
	assert_not_null(tex, "world_tiles.png must import as a Texture2D")
	if tex == null:
		return
	var img := tex.get_image()

	var house_cells: Array[Vector2i] = []
	for decor_id: String in ts.decor.keys():
		if decor_id.begins_with("house_"):
			house_cells.append(ts.decor_coords(decor_id))

	var seen := {}
	for decor_id: String in SHOP_DECORS.keys():
		assert_true(ts.has_decor(decor_id), "%s decor is defined" % decor_id)
		if not ts.has_decor(decor_id):
			continue
		var cell: Vector2i = ts.decor_coords(decor_id)
		assert_eq(cell, SHOP_DECORS[decor_id], "%s keeps its atlas cell" % decor_id)
		assert_between(cell.x, 0, ATLAS_COLS - 1, "%s x inside the atlas" % decor_id)
		assert_between(cell.y, 0, ATLAS_ROWS - 1, "%s y inside the atlas" % decor_id)
		assert_false(seen.has(cell), "%s reuses another shop cell" % decor_id)
		seen[cell] = true
		for house_cell: Vector2i in house_cells:
			assert_ne(cell, house_cell, "%s must not reuse a house cell" % decor_id)
			assert_ne(
				_cell_data(img, cell),
				_cell_data(img, house_cell),
				"%s art must differ from every house part" % decor_id
			)


func test_shop_legend_entries_and_only_door_walkable() -> void:
	assert_false(_sample.is_empty(), "generator check returned no data")
	if _sample.is_empty():
		return
	var parts: Dictionary = _sample.get("parts", {})
	var legend: Dictionary = _sample.get("legend", {})
	assert_gt(parts.size(), 0, "shop part chars are defined")
	var walkable: Array[String] = []
	for variant: Variant in parts.keys():
		var variant_parts: Dictionary = parts[variant]
		for part: Variant in variant_parts.keys():
			var ch := str(variant_parts[part])
			assert_true(legend.has(ch), "shop part '%s' has a legend entry" % str(part))
			if not legend.has(ch):
				continue
			var entry: Dictionary = legend[ch]
			assert_eq(str(entry.get("type", "")), "town_floor", "shop part '%s' sits on town floor" % str(part))
			assert_eq(bool(entry.get("safe", false)), true, "shop part '%s' is safe" % str(part))
			assert_eq(str(entry.get("decor", "")), "shop_" + str(part), "shop part '%s' decor id" % str(part))
			assert_eq(
				bool(entry.get("walkable", false)),
				str(part) == "door",
				"only the shop door is walkable, not '%s'" % str(part)
			)
			if str(part) == "door":
				walkable.append(ch)
	assert_eq(walkable.size(), 1, "exactly one shop part is walkable")


func test_place_shop_scratch_grid_writes_parts_and_door_approach() -> void:
	assert_false(_sample.is_empty(), "generator check returned no data")
	if _sample.is_empty():
		return
	var shop: Dictionary = _sample.get("shop", {})
	assert_eq(Vector2i(int(shop.get("x", -1)), int(shop.get("y", -1))), Vector2i(90, 55))
	assert_eq(int(shop.get("w", 0)), 8, "scratch shop is 8 wide")
	assert_eq(int(shop.get("h", 0)), 5, "scratch shop is 5 tall")
	assert_eq(int(shop.get("door_i", -1)), 2, "scratch shop door column")

	var rows: Array = _sample.get("rows", [])
	assert_eq(rows.size(), 9, "scratch window rows")
	for j in SHOP_ROWS.size():
		var actual := str(rows[j + 2]).substr(2, 8)
		assert_eq(actual, SHOP_ROWS[j], "shop row %d parts" % j)

	var approach: Array = _sample.get("approach", [])
	assert_eq(approach.size(), 2, "door approach is reported")
	if approach.size() != 2:
		return
	var ax := int(approach[0]) - 88
	var ay := int(approach[1]) - 53
	assert_eq(str(rows[ay]).substr(ax, 1), "T", "door approach stays walkable town floor")
	assert_true(bool(_sample.get("overlap_raises", false)), "place_shop rejects a non-town-floor footprint tile")
	assert_true(bool(_sample.get("blocked_raises", false)), "place_shop rejects a door facing grass")

	var seen := {Vector2i(0, 0): true}
	var queue: Array[Vector2i] = [Vector2i(0, 0)]
	var head := 0
	while head < queue.size():
		var tile := queue[head]
		head += 1
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n := tile + step
			if n.x < 0 or n.y < 0 or n.x >= 12 or n.y >= 9 or seen.has(n):
				continue
			if str(rows[n.y]).substr(n.x, 1) != "T" and str(rows[n.y]).substr(n.x, 1) != "s":
				continue
			seen[n] = true
			queue.append(n)
	assert_true(seen.has(Vector2i(ax, ay)), "door approach %s is reachable" % str(Vector2i(ax, ay)))
	assert_true(seen.has(Vector2i(ax, ay - 1)), "shop door cell is reachable")
